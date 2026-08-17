-- CR-0110-AF: route consignment and reward-bearing check-in writes through RPCs.

CREATE OR REPLACE FUNCTION public.create_manual_consignment(
  p_card_name text,
  p_card_name_en text DEFAULT NULL,
  p_card_image text DEFAULT NULL,
  p_series text DEFAULT NULL,
  p_rarity text DEFAULT NULL,
  p_card_category text DEFAULT 'pokemon',
  p_condition text DEFAULT 'NM',
  p_asking_price numeric DEFAULT NULL,
  p_shipping_fee numeric DEFAULT 0,
  p_description text DEFAULT '',
  p_tags text[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_id uuid;
  v_name text;
  v_price numeric(12,2);
  v_shipping numeric(12,2);
  v_fee_pct numeric := 8;
  v_fee numeric(12,2);
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED' USING ERRCODE = '42501';
  END IF;

  v_name := left(btrim(coalesce(p_card_name, '')), 200);
  v_price := round(p_asking_price, 2);
  v_shipping := round(coalesce(p_shipping_fee, 0), 2);
  IF v_name = '' OR v_price IS NULL OR v_price <= 0 OR v_price > 10000000
     OR v_shipping < 0 OR v_shipping > 100000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'INVALID_LISTING_INPUT');
  END IF;

  SELECT greatest(0, least(100, coalesce(nullif(value, ''), '8')::numeric))
  INTO v_fee_pct
  FROM public.platform_config
  WHERE key = 'fee_transaction_pct';
  v_fee_pct := coalesce(v_fee_pct, 8);
  v_fee := round(v_price * v_fee_pct / 100, 2);

  INSERT INTO public.consignments (
    seller_id, card_name, card_name_en, card_image, series, rarity,
    card_category, condition, asking_price, currency, platform_fee_pct,
    platform_fee, seller_earnings, shipping_fee, description, tags,
    status, quantity, is_platform_sale, market_tier
  ) VALUES (
    v_user_id, v_name, left(btrim(coalesce(p_card_name_en, '')), 200),
    nullif(left(btrim(coalesce(p_card_image, '')), 2000), ''),
    nullif(left(btrim(coalesce(p_series, '')), 200), ''),
    nullif(left(btrim(coalesce(p_rarity, '')), 100), ''),
    left(btrim(coalesce(p_card_category, 'pokemon')), 50),
    left(btrim(coalesce(p_condition, 'NM')), 20),
    v_price, 'CNY', v_fee_pct, v_fee, v_price - v_fee, v_shipping,
    left(coalesce(p_description, ''), 2000), p_tags,
    'active', 1, false, 'secondary'
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'success', true,
    'consignment_id', v_id,
    'platform_fee', v_fee,
    'seller_earnings', v_price - v_fee,
    'fee_pct', v_fee_pct
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_manual_consignment(text,text,text,text,text,text,text,numeric,numeric,text,text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_manual_consignment(text,text,text,text,text,text,text,numeric,numeric,text,text[]) TO authenticated, service_role;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.consignments FROM anon, authenticated;
DROP POLICY IF EXISTS consignments_owner_write ON public.consignments;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.daily_checkins FROM anon, authenticated;
DROP POLICY IF EXISTS "Users insert own checkins" ON public.daily_checkins;
