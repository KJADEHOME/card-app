-- TASK-CR-0105-D transactional database-layer validation after 0059.
-- All fixture data and callback rows are rolled back.

BEGIN;

DO $$
DECLARE
  v_rls_enabled BOOLEAN;
  v_rls_forced BOOLEAN;
BEGIN
  IF to_regclass('public.payment_callbacks') IS NULL THEN
    RAISE EXCEPTION 'FAIL: public.payment_callbacks is missing';
  END IF;

  SELECT relrowsecurity, relforcerowsecurity
  INTO v_rls_enabled, v_rls_forced
  FROM pg_class
  WHERE oid = 'public.payment_callbacks'::regclass;

  IF NOT v_rls_enabled OR NOT v_rls_forced THEN
    RAISE EXCEPTION 'FAIL: payment_callbacks RLS is not enabled and forced';
  END IF;

  IF has_table_privilege('anon', 'public.payment_callbacks', 'SELECT')
     OR has_table_privilege('anon', 'public.payment_callbacks', 'INSERT')
     OR has_table_privilege('authenticated', 'public.payment_callbacks', 'SELECT')
     OR has_table_privilege('authenticated', 'public.payment_callbacks', 'INSERT')
     OR has_table_privilege('authenticated', 'public.payment_callbacks', 'UPDATE') THEN
    RAISE EXCEPTION 'FAIL: client role has payment_callbacks privileges';
  END IF;

  IF NOT has_table_privilege('service_role', 'public.payment_callbacks', 'SELECT')
     OR NOT has_table_privilege('service_role', 'public.payment_callbacks', 'INSERT')
     OR NOT has_table_privilege('service_role', 'public.payment_callbacks', 'UPDATE')
     OR has_table_privilege('service_role', 'public.payment_callbacks', 'DELETE') THEN
    RAISE EXCEPTION 'FAIL: service_role callback privileges are incorrect';
  END IF;

  IF has_function_privilege('anon', 'public.protect_payment_callback_audit()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.protect_payment_callback_audit()', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: client role can execute audit trigger function';
  END IF;
END;
$$;

CREATE TEMP TABLE cr0105d_fixture (
  user_id UUID NOT NULL,
  order_id UUID NOT NULL,
  payment_no TEXT NOT NULL,
  callback_id UUID
) ON COMMIT DROP;

DO $$
DECLARE
  v_user UUID := gen_random_uuid();
  v_seller UUID := gen_random_uuid();
  v_order UUID;
BEGIN
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token
  ) VALUES
  ('00000000-0000-0000-0000-000000000000', v_user, 'authenticated', 'authenticated',
    'cr0105d-buyer@example.test', '', NOW(), '{"provider":"email","providers":["email"]}'::JSONB,
    '{}'::JSONB, NOW(), NOW(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', v_seller, 'authenticated', 'authenticated',
    'cr0105d-seller@example.test', '', NOW(), '{"provider":"email","providers":["email"]}'::JSONB,
    '{}'::JSONB, NOW(), NOW(), '', '', '', '');

  INSERT INTO public.orders(
    order_no, buyer_id, seller_id, item_price, total_amount, status
  ) VALUES(
    'CR0105D-ORDER', v_user, v_seller, 100, 100, 'pending'
  ) RETURNING id INTO v_order;

  INSERT INTO public.payment_orders(
    payment_no, business_type, business_id, user_id, provider,
    amount, subject, status
  ) VALUES(
    'PAY-CR0105D-001', 'order', v_order, v_user, 'alipay',
    100, 'CR0105D callback test', 'pending'
  );

  INSERT INTO cr0105d_fixture(user_id, order_id, payment_no)
  VALUES(v_user, v_order, 'PAY-CR0105D-001');
END;
$$;

-- A: first callback is recorded for audit.
WITH inserted AS (
  INSERT INTO public.payment_callbacks(
    provider, trade_no, payment_no, order_id, amount, currency,
    raw_payload, signature
  )
  SELECT
    'alipay', 'ALI-CR0105D-TRADE-001', payment_no, order_id, 100, 'CNY',
    '{"trade_status":"TRADE_SUCCESS","fixture":true}'::JSONB,
    'cr0105d-fixture-signature'
  FROM cr0105d_fixture
  RETURNING id
)
UPDATE cr0105d_fixture SET callback_id = (SELECT id FROM inserted);

-- B: duplicate provider + trade_no is rejected.
DO $$
DECLARE f cr0105d_fixture%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0105d_fixture;
  BEGIN
    INSERT INTO public.payment_callbacks(
      provider, trade_no, payment_no, order_id, amount, currency,
      raw_payload, signature
    ) VALUES(
      'alipay', 'ALI-CR0105D-TRADE-001', f.payment_no, f.order_id, 100, 'CNY',
      '{"duplicate":true}'::JSONB, 'duplicate-signature'
    );
    RAISE EXCEPTION 'FAIL: duplicate provider/trade_no was accepted';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;
END;
$$;

-- C: status fields can progress while original evidence remains immutable.
DO $$
DECLARE f cr0105d_fixture%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0105d_fixture;
  UPDATE public.payment_callbacks
  SET verify_status = 'verified',
      verified_at = NOW(),
      callback_status = 'processing'
  WHERE id = f.callback_id;

  BEGIN
    UPDATE public.payment_callbacks
    SET raw_payload = '{"tampered":true}'::JSONB
    WHERE id = f.callback_id;
    RAISE EXCEPTION 'FAIL: immutable callback evidence was changed';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    NULL;
  END;

  UPDATE public.payment_callbacks
  SET callback_status = 'processed', processed_at = NOW()
  WHERE id = f.callback_id;

  BEGIN
    UPDATE public.payment_callbacks
    SET callback_status = 'failed', processed_at = NULL
    WHERE id = f.callback_id;
    RAISE EXCEPTION 'FAIL: processed terminal state was changed';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    NULL;
  END;
END;
$$;

-- D: invalid values and unknown payment_no fail closed.
DO $$
DECLARE f cr0105d_fixture%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0105d_fixture;

  BEGIN
    INSERT INTO public.payment_callbacks(
      provider, trade_no, payment_no, order_id, amount, currency,
      raw_payload, signature
    ) VALUES(
      'wechat', 'WX-CR0105D-BAD-AMOUNT', f.payment_no, f.order_id, -1, 'CNY',
      '{}'::JSONB, 'signature'
    );
    RAISE EXCEPTION 'FAIL: non-positive callback amount was accepted';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  BEGIN
    INSERT INTO public.payment_callbacks(
      provider, trade_no, payment_no, order_id, amount, currency,
      raw_payload, signature
    ) VALUES(
      'wechat', 'WX-CR0105D-BAD-FK', 'PAY-CR0105D-MISSING', f.order_id, 100, 'CNY',
      '{}'::JSONB, 'signature'
    );
    RAISE EXCEPTION 'FAIL: unknown payment_no was accepted';
  EXCEPTION WHEN foreign_key_violation THEN
    NULL;
  END;
END;
$$;

DO $$
DECLARE
  f cr0105d_fixture%ROWTYPE;
  v_callback public.payment_callbacks%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0105d_fixture;
  SELECT * INTO v_callback
  FROM public.payment_callbacks
  WHERE id = f.callback_id;

  IF v_callback.provider <> 'alipay'
     OR v_callback.trade_no <> 'ALI-CR0105D-TRADE-001'
     OR v_callback.payment_no <> f.payment_no
     OR v_callback.order_id <> f.order_id
     OR v_callback.amount <> 100
     OR v_callback.currency <> 'CNY'
     OR v_callback.verify_status <> 'verified'
     OR v_callback.callback_status <> 'processed'
     OR v_callback.verified_at IS NULL
     OR v_callback.processed_at IS NULL THEN
    RAISE EXCEPTION 'FAIL: final callback audit state is inconsistent';
  END IF;

  IF (SELECT count(*) FROM public.payment_callbacks) <> 1 THEN
    RAISE EXCEPTION 'FAIL: callback idempotency row count is not one';
  END IF;

  RAISE NOTICE 'PASS: payment callback table, ACL/RLS, FK/checks, idempotency, audit immutability';
END;
$$;

ROLLBACK;
