-- TASK-CR-0105-F isolated transactional verification after 0059, 0060 and 0061.
-- All fixture writes and temporary grants are rolled back.

SELECT pg_get_functiondef('public.process_payment_success(uuid)'::regprocedure)
  AS deployed_internal_payment_success_definition;

BEGIN;

DO $$
DECLARE
  v_proc RECORD;
BEGIN
  IF to_regprocedure('public.process_payment_success(text,text,text,jsonb)') IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: legacy caller-controlled process_payment_success still exists';
  END IF;
  IF EXISTS (
       SELECT 1
       FROM pg_proc p
       CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f',p.proowner))) a
       WHERE p.oid='public.process_payment_success(uuid)'::regprocedure
         AND a.grantee=0
         AND a.privilege_type='EXECUTE'
     )
     OR has_function_privilege('anon', 'public.process_payment_success(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.process_payment_success(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: PUBLIC or untrusted role retains process_payment_success EXECUTE';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.process_payment_success(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: service_role lacks process_payment_success EXECUTE';
  END IF;

  SELECT p.prosecdef, p.proconfig
  INTO v_proc
  FROM pg_proc p
  WHERE p.oid = 'public.process_payment_success(uuid)'::regprocedure;

  IF NOT v_proc.prosecdef
     OR NOT EXISTS (
       SELECT 1
       FROM unnest(v_proc.proconfig) AS setting(value)
       WHERE setting.value IN ('search_path=', 'search_path=""')
     ) THEN
    RAISE EXCEPTION 'FAIL: SECURITY DEFINER or empty search_path missing';
  END IF;
END;
$$;

CREATE TEMP TABLE cr0105f_fixture(
  buyer_id UUID NOT NULL,
  seller_id UUID NOT NULL,
  order_id UUID,
  payment_id UUID,
  verified_callback_id UUID,
  rejected_callback_id UUID
) ON COMMIT DROP;

DO $$
DECLARE
  v_buyer UUID := gen_random_uuid();
  v_seller UUID := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(
    instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at,
    confirmation_token,email_change,email_change_token_new,recovery_token
  ) VALUES
  ('00000000-0000-0000-0000-000000000000',v_buyer,'authenticated','authenticated',
   'cr0105f-buyer@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::JSONB,
   '{}'::JSONB,NOW(),NOW(),'','','',''),
  ('00000000-0000-0000-0000-000000000000',v_seller,'authenticated','authenticated',
   'cr0105f-seller@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::JSONB,
   '{}'::JSONB,NOW(),NOW(),'','','','');

  INSERT INTO cr0105f_fixture(buyer_id,seller_id) VALUES(v_buyer,v_seller);
END;
$$;

WITH listing AS (
  INSERT INTO public.consignments(
    seller_id,card_name,asking_price,shipping_fee,quantity,status
  )
  SELECT seller_id,'CR0105F Verified Payment Card',100,0,1,'reserved'
  FROM cr0105f_fixture
  RETURNING id,seller_id
), created_order AS (
  INSERT INTO public.orders(
    order_no,buyer_id,seller_id,consignment_id,
    item_price,shipping_fee,total_amount,currency,status
  )
  SELECT 'CR0105F-ORDER-001',f.buyer_id,l.seller_id,l.id,
         100,0,100,'CNY','pending'
  FROM listing l CROSS JOIN cr0105f_fixture f
  RETURNING id
)
UPDATE cr0105f_fixture SET order_id=(SELECT id FROM created_order);

WITH created_payment AS (
  INSERT INTO public.payment_orders(
    payment_no,business_type,business_id,user_id,provider,amount,subject,status
  )
  SELECT 'PAY-CR0105F-001','order',order_id,buyer_id,'alipay',100,
         'CR0105F verified payment','pending'
  FROM cr0105f_fixture
  RETURNING id
)
UPDATE cr0105f_fixture SET payment_id=(SELECT id FROM created_payment);

WITH created_callback AS (
  INSERT INTO public.payment_callbacks(
    provider,trade_no,payment_no,order_id,amount,currency,
    raw_payload,signature,verify_status,callback_status,verified_at
  )
  SELECT 'alipay','ALI-CR0105F-VERIFIED','PAY-CR0105F-001',order_id,100,'CNY',
         '{"fixture":"verified"}'::JSONB,'test-signature','verified','pending',NOW()
  FROM cr0105f_fixture
  RETURNING id
)
UPDATE cr0105f_fixture SET verified_callback_id=(SELECT id FROM created_callback);

-- A rejected callback uses a separate pending recharge payment so it cannot
-- alter the verified order fixture.
INSERT INTO public.payment_orders(
  payment_no,business_type,user_id,provider,amount,subject,status
)
SELECT 'PAY-CR0105F-REJECT','recharge',buyer_id,'alipay',50,
       'CR0105F rejected callback','pending'
FROM cr0105f_fixture;

WITH created_callback AS (
  INSERT INTO public.payment_callbacks(
    provider,trade_no,payment_no,amount,currency,raw_payload,signature,
    verify_status,callback_status,failed_reason
  )
  SELECT 'alipay','ALI-CR0105F-REJECT','PAY-CR0105F-REJECT',50,'CNY',
         '{"fixture":"rejected"}'::JSONB,'bad-signature',
         'rejected','failed','SIGNATURE_INVALID'
  FROM cr0105f_fixture
  RETURNING id
)
UPDATE cr0105f_fixture SET rejected_callback_id=(SELECT id FROM created_callback);

-- Exercise the runtime guard independently of ACL.
GRANT EXECUTE ON FUNCTION public.process_payment_success(UUID) TO authenticated;
GRANT SELECT ON cr0105f_fixture TO authenticated;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub',buyer_id,'role','authenticated')::TEXT,
  TRUE
)
FROM cr0105f_fixture;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_callback UUID;
  v_result JSONB;
BEGIN
  SELECT verified_callback_id INTO v_callback FROM cr0105f_fixture;
  SELECT public.process_payment_success(v_callback) INTO v_result;
  IF v_result->>'code' <> 'SERVICE_ROLE_REQUIRED' THEN
    RAISE EXCEPTION 'FAIL: runtime service-role guard missing: %',v_result;
  END IF;
END;
$$;

RESET ROLE;
REVOKE EXECUTE ON FUNCTION public.process_payment_success(UUID) FROM authenticated;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('role','service_role')::TEXT,
  TRUE
);

DO $$
DECLARE
  f cr0105f_fixture%ROWTYPE;
  v_rejected JSONB;
  v_first JSONB;
  v_repeat JSONB;
BEGIN
  SELECT * INTO f FROM cr0105f_fixture;

  SELECT public.process_payment_success(f.rejected_callback_id) INTO v_rejected;
  IF COALESCE((v_rejected->>'success')::BOOLEAN,FALSE)
     OR v_rejected->>'code' <> 'CALLBACK_NOT_VERIFIED' THEN
    RAISE EXCEPTION 'FAIL: rejected callback was not blocked: %',v_rejected;
  END IF;

  SELECT public.process_payment_success(f.verified_callback_id) INTO v_first;
  IF COALESCE((v_first->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_first->>'idempotent')::BOOLEAN,TRUE) IS NOT FALSE THEN
    RAISE EXCEPTION 'FAIL: verified callback did not settle: %',v_first;
  END IF;

  SELECT public.process_payment_success(f.verified_callback_id) INTO v_repeat;
  IF COALESCE((v_repeat->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR COALESCE((v_repeat->>'idempotent')::BOOLEAN,FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL: duplicate callback was not idempotent: %',v_repeat;
  END IF;
END;
$$;

DO $$
DECLARE
  f cr0105f_fixture%ROWTYPE;
  v_payment public.payment_orders%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_callback public.payment_callbacks%ROWTYPE;
  v_rejected_payment public.payment_orders%ROWTYPE;
  v_escrow_count INTEGER;
  v_seller_sales INTEGER;
BEGIN
  SELECT * INTO f FROM cr0105f_fixture;
  SELECT * INTO STRICT v_payment FROM public.payment_orders WHERE id=f.payment_id;
  SELECT * INTO STRICT v_order FROM public.orders WHERE id=f.order_id;
  SELECT * INTO STRICT v_callback FROM public.payment_callbacks WHERE id=f.verified_callback_id;
  SELECT * INTO STRICT v_rejected_payment
  FROM public.payment_orders WHERE payment_no='PAY-CR0105F-REJECT';

  SELECT COUNT(*) INTO v_escrow_count
  FROM public.escrow_records
  WHERE order_id=f.order_id
    AND payment_order_id=f.payment_id
    AND status='frozen';

  SELECT COUNT(*) INTO v_seller_sales
  FROM public.wallet_transactions
  WHERE user_id=f.seller_id AND order_id=f.order_id AND type='sale';

  IF v_payment.status <> 'paid'
     OR v_payment.trade_no <> 'ALI-CR0105F-VERIFIED'
     OR v_order.status <> 'paid'
     OR v_order.payment_no <> v_payment.payment_no
     OR v_callback.callback_status <> 'processed'
     OR v_callback.processed_at IS NULL
     OR v_escrow_count <> 1
     OR v_seller_sales <> 0 THEN
    RAISE EXCEPTION 'FAIL: payment/order/callback/escrow closure mismatch';
  END IF;

  IF v_rejected_payment.status <> 'pending' THEN
    RAISE EXCEPTION 'FAIL: unverified callback changed payment state';
  END IF;

  RAISE NOTICE 'PASS: service-role-only verified callback settles once with one frozen escrow';
END;
$$;

ROLLBACK;