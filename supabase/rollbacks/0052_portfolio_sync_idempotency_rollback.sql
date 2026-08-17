-- Roll back TASK-CR-0104-N to the 0021 sync function and 0051 trigger wrapper.
-- Existing portfolio and collection rows are preserved.

BEGIN;

CREATE OR REPLACE FUNCTION public.sync_collections_to_portfolio(
  p_user_id UUID DEFAULT NULL
) RETURNS TABLE(items_synced INTEGER) AS $$
DECLARE
  v_count INTEGER := 0;
BEGIN
  INSERT INTO public.portfolio_items (
    user_id, collection_id, card_name, series, rarity, card_image,
    quantity, avg_buy_price, total_cost, current_price,
    profit_loss, profit_percent
  )
  SELECT
    uc.user_id,
    uc.id,
    uc.card_name,
    COALESCE(uc.series, ''),
    COALESCE(uc.rarity, 'N'),
    uc.card_image,
    GREATEST(COALESCE(uc.quantity, 1) - COALESCE(uc.reserved_quantity, 0), 1),
    COALESCE(uc.purchase_price, 0),
    COALESCE(uc.purchase_price, 0)
      * GREATEST(COALESCE(uc.quantity, 1) - COALESCE(uc.reserved_quantity, 0), 1),
    COALESCE(cm.final_price, uc.current_price, 0),
    (COALESCE(cm.final_price, uc.current_price, 0) - COALESCE(uc.purchase_price, 0))
      * GREATEST(COALESCE(uc.quantity, 1) - COALESCE(uc.reserved_quantity, 0), 1),
    CASE WHEN COALESCE(uc.purchase_price, 0) > 0
      THEN ROUND(
        (COALESCE(cm.final_price, uc.current_price, 0) - uc.purchase_price)
        / uc.purchase_price * 100,
        2
      )
      ELSE 0
    END
  FROM public.user_collections AS uc
  LEFT JOIN public.card_market AS cm
    ON cm.card_name = uc.card_name
    AND cm.series = COALESCE(uc.series, '')
    AND cm.rarity = COALESCE(uc.rarity, 'N')
    AND cm.market = 'CN'
  WHERE (p_user_id IS NULL OR uc.user_id = p_user_id)
    AND NOT EXISTS (
      SELECT 1
      FROM public.portfolio_items AS pi
      WHERE pi.collection_id = uc.id
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;
  items_synced := v_count;
  RETURN NEXT;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.auto_sync_collection_to_portfolio()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(NEW.user_id::text, 0)
  );

  IF EXISTS (
    SELECT 1
    FROM public.portfolio_items AS pi
    WHERE pi.collection_id = NEW.id
      OR (
        pi.user_id = NEW.user_id
        AND pi.card_name = NEW.card_name
        AND pi.series = COALESCE(NEW.series, '')
        AND pi.rarity = COALESCE(NEW.rarity, 'N')
      )
  ) THEN
    RETURN NEW;
  END IF;

  PERFORM public.sync_collections_to_portfolio(NEW.user_id);

  IF NOT EXISTS (
    SELECT 1
    FROM public.portfolio_items AS pi
    WHERE pi.collection_id = NEW.id
      OR (
        pi.user_id = NEW.user_id
        AND pi.card_name = NEW.card_name
        AND pi.series = COALESCE(NEW.series, '')
        AND pi.rarity = COALESCE(NEW.rarity, 'N')
      )
  ) THEN
    RAISE EXCEPTION '0051 portfolio auto-sync produced no asset for collection %', NEW.id;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.auto_sync_collection_to_portfolio() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.auto_sync_collection_to_portfolio() FROM anon;
REVOKE ALL ON FUNCTION public.auto_sync_collection_to_portfolio() FROM authenticated;

DROP TRIGGER IF EXISTS trg_collection_auto_sync_portfolio ON public.user_collections;
CREATE TRIGGER trg_collection_auto_sync_portfolio
  AFTER INSERT ON public.user_collections
  FOR EACH ROW
  EXECUTE FUNCTION public.auto_sync_collection_to_portfolio();

COMMENT ON FUNCTION public.sync_collections_to_portfolio(UUID) IS
  'Restored 0021 collection-to-portfolio synchronization behavior.';
COMMENT ON FUNCTION public.auto_sync_collection_to_portfolio() IS
  'CR-0104-L: idempotent trusted wrapper that syncs a new collection into portfolio assets.';
COMMENT ON TRIGGER trg_collection_auto_sync_portfolio ON public.user_collections IS
  'CR-0104-L: AFTER INSERT collection-to-portfolio synchronization.';

COMMIT;
