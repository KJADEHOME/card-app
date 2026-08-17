-- CR-0110-AE: close client-controlled wallet, ledger and points writes.

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.wallets FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.wallet_transactions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.user_points FROM anon, authenticated;

DROP POLICY IF EXISTS "Users own wallet" ON public.wallets;
CREATE POLICY wallets_select_own
ON public.wallets FOR SELECT TO authenticated
USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users insert own transactions" ON public.wallet_transactions;

DROP POLICY IF EXISTS "Users own points" ON public.user_points;
CREATE POLICY user_points_select_own
ON public.user_points FOR SELECT TO authenticated
USING ((SELECT auth.uid()) = user_id);

-- Legacy listings remain client-managed for compatibility, but seller identity
-- must always be derived from the authenticated principal.
DROP POLICY IF EXISTS "Auth users can insert listings" ON public.market_listings;
CREATE POLICY market_listings_insert_own
ON public.market_listings FOR INSERT TO authenticated
WITH CHECK ((SELECT auth.uid()) = seller_id);
REVOKE TRUNCATE ON TABLE public.market_listings FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.ensure_my_wallet()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.wallets (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_wallet
  FROM public.wallets
  WHERE user_id = v_user_id;

  RETURN to_jsonb(v_wallet);
END;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_my_points()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_points public.user_points%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.user_points (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_points
  FROM public.user_points
  WHERE user_id = v_user_id;

  RETURN to_jsonb(v_points);
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_recharge_request(p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets%ROWTYPE;
  v_tx_id uuid;
  v_existing uuid;
  v_amount numeric(12,2);
  v_remark text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED' USING ERRCODE = '42501';
  END IF;

  v_amount := round(p_amount, 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > 100000 THEN
    RETURN jsonb_build_object('success', false, 'error', 'INVALID_RECHARGE_AMOUNT');
  END IF;

  INSERT INTO public.wallets (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_wallet
  FROM public.wallets
  WHERE user_id = v_user_id
  FOR UPDATE;

  SELECT id INTO v_existing
  FROM public.wallet_transactions
  WHERE user_id = v_user_id
    AND wallet_id = v_wallet.id
    AND type = 'deposit'
    AND status = 'pending'
    AND amount = v_amount
    AND created_at >= now() - interval '5 minutes'
  ORDER BY created_at DESC
  LIMIT 1;

  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('success', true, 'idempotent', true, 'transaction_id', v_existing);
  END IF;

  v_remark := 'CY-' || upper(right(replace(v_user_id::text, '-', ''), 6)) || '-' || trim(to_char(v_amount, 'FM999999990.00'));

  INSERT INTO public.wallet_transactions (
    wallet_id, user_id, amount, balance_after, type, status, description
  ) VALUES (
    v_wallet.id, v_user_id, v_amount, coalesce(v_wallet.balance, 0),
    'deposit', 'pending', '充值申请 ' || v_remark || '（待审核）'
  )
  RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'success', true,
    'idempotent', false,
    'transaction_id', v_tx_id,
    'remark_code', v_remark
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.ensure_my_wallet() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.ensure_my_points() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_recharge_request(numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ensure_my_wallet() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ensure_my_points() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.submit_recharge_request(numeric) TO authenticated, service_role;
