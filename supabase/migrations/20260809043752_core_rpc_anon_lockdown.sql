-- Core RPC anon lockdown and owner binding.
-- Generated after remote ACL audit; deploy only after transactional review.
BEGIN;

-- Preserve legacy implementations behind service-role-only internal names.
ALTER FUNCTION public.create_shop_order(UUID,UUID,INTEGER,TEXT,TEXT,TEXT)
  RENAME TO create_shop_order_internal;
ALTER FUNCTION public.pay_shop_order(UUID,UUID)
  RENAME TO pay_shop_order_internal;

REVOKE ALL ON FUNCTION public.create_shop_order_internal(UUID,UUID,INTEGER,TEXT,TEXT,TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_shop_order_internal(UUID,UUID,INTEGER,TEXT,TEXT,TEXT)
  TO service_role;
REVOKE ALL ON FUNCTION public.pay_shop_order_internal(UUID,UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pay_shop_order_internal(UUID,UUID) TO service_role;

CREATE FUNCTION public.create_shop_order(
  p_user_id UUID,
  p_product_id UUID,
  p_quantity INTEGER DEFAULT 1,
  p_currency TEXT DEFAULT 'CNY',
  p_source TEXT DEFAULT 'shop',
  p_idempotency_key TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR (SELECT auth.uid()) <> p_user_id THEN
    RAISE EXCEPTION 'authenticated user mismatch' USING ERRCODE = '42501';
  END IF;
  RETURN public.create_shop_order_internal(
    p_user_id, p_product_id, p_quantity, p_currency, p_source, p_idempotency_key
  );
END;
$$;

CREATE FUNCTION public.pay_shop_order(p_order_id UUID, p_user_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR (SELECT auth.uid()) <> p_user_id THEN
    RAISE EXCEPTION 'authenticated user mismatch' USING ERRCODE = '42501';
  END IF;
  RETURN public.pay_shop_order_internal(p_order_id, p_user_id);
END;
$$;

REVOKE ALL ON FUNCTION public.create_shop_order(UUID,UUID,INTEGER,TEXT,TEXT,TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_shop_order(UUID,UUID,INTEGER,TEXT,TEXT,TEXT)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.pay_shop_order(UUID,UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pay_shop_order(UUID,UUID) TO authenticated, service_role;

-- User-facing functions: authenticated only. Internal sync remains service-role/trigger only.
REVOKE ALL ON FUNCTION public.create_payment_order(TEXT,UUID,TEXT,NUMERIC,TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_payment_order(TEXT,UUID,TEXT,NUMERIC,TEXT)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_sealed_product_order(UUID,UUID,INTEGER,JSONB)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_sealed_product_order(UUID,UUID,INTEGER,JSONB)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.sync_collections_to_portfolio(UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_collections_to_portfolio(UUID) TO service_role;

-- Admin RPCs retain their internal require_admin checks but are no longer anonymous surfaces.
REVOKE ALL ON FUNCTION public.admin_cancel_order(UUID,TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_process_refund(UUID,TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_resolve_dispute(UUID,TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cancel_order(UUID,TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_process_refund(UUID,TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_resolve_dispute(UUID,TEXT) TO authenticated, service_role;

COMMIT;
