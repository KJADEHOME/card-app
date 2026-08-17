-- TASK-CR-0104-R isolated transactional payment/escrow verification.
-- Run only after 0055 in Beta/Staging. All fixture writes are rolled back.

SELECT pg_get_functiondef('public.pay_with_balance(uuid)'::regprocedure)
  AS deployed_pay_with_balance_definition;

BEGIN;

CREATE TEMP TABLE cr0104r_fixture (
  buyer_id UUID NOT NULL,
  seller_id UUID NOT NULL,
  outsider_id UUID NOT NULL,
  payable_order_id UUID,
  insufficient_order_id UUID
) ON COMMIT DROP;

DO $$
DECLARE
  v_buyer UUID := gen_random_uuid();
  v_seller UUID := gen_random_uuid();
  v_outsider UUID := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token,
    email_change, email_change_token_new, recovery_token
  ) VALUES
  ('00000000-0000-0000-0000-000000000000', v_buyer,
   'authenticated', 'authenticated', 'cr0104r-buyer@example.test', '', NOW(),
   '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
   NOW(), NOW(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', v_seller,
   'authenticated', 'authenticated', 'cr0104r-seller@example.test', '', NOW(),
   '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
   NOW(), NOW(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', v_outsider,
   'authenticated', 'authenticated', 'cr0104r-outsider@example.test', '', NOW(),
   '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
   NOW(), NOW(), '', '', '', '');

  INSERT INTO cr0104r_fixture VALUES (v_buyer, v_seller, v_outsider, NULL, NULL);
END;
$$;

UPDATE public.wallets
SET balance = 1000, frozen_balance = 0, total_expense = 0
WHERE user_id = (SELECT buyer_id FROM cr0104r_fixture);

WITH listing AS (
  INSERT INTO public.consignments (
    seller_id, card_name, asking_price, shipping_fee, quantity, status
  )
  SELECT seller_id, 'CR0104R Payable Card', 100, 10, 1, 'reserved'
  FROM cr0104r_fixture
  RETURNING id, seller_id, asking_price, shipping_fee
), created_order AS (
  INSERT INTO public.orders (
    order_no, buyer_id, seller_id, consignment_id,
    item_price, shipping_fee, total_amount, status
  )
  SELECT 'CR0104R-PAYABLE', f.buyer_id, l.seller_id, l.id,
         l.asking_price, l.shipping_fee, l.asking_price + l.shipping_fee, 'pending'
  FROM listing AS l CROSS JOIN cr0104r_fixture AS f
  RETURNING id
)
UPDATE cr0104r_fixture SET payable_order_id = (SELECT id FROM created_order);

WITH listing AS (
  INSERT INTO public.consignments (
    seller_id, card_name, asking_price, shipping_fee, quantity, status
  )
  SELECT seller_id, 'CR0104R Insufficient Card', 2000, 0, 1, 'reserved'
  FROM cr0104r_fixture
  RETURNING id, seller_id, asking_price
), created_order AS (
  INSERT INTO public.orders (
    order_no, buyer_id, seller_id, consignment_id,
    item_price, shipping_fee, total_amount, status
  )
  SELECT 'CR0104R-INSUFFICIENT', f.buyer_id, l.seller_id, l.id,
         l.asking_price, 0, l.asking_price, 'pending'
  FROM listing AS l CROSS JOIN cr0104r_fixture AS f
  RETURNING id
)
UPDATE cr0104r_fixture SET insufficient_order_id = (SELECT id FROM created_order);

GRANT SELECT ON cr0104r_fixture TO authenticated;

DO $$
BEGIN
  IF has_function_privilege('anon', 'public.pay_with_balance(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL AUTH: anon retains EXECUTE privilege';
  END IF;
END;
$$;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', outsider_id, 'role', 'authenticated')::TEXT,
  TRUE
)
FROM cr0104r_fixture;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_order UUID;
  v_result JSONB;
BEGIN
  SELECT payable_order_id INTO v_order FROM cr0104r_fixture;
  SELECT public.pay_with_balance(v_order) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE)
     OR v_result->>'code' <> 'ORDER_UNAVAILABLE' THEN
    RAISE EXCEPTION 'FAIL UNAUTHORIZED: %', v_result;
  END IF;
  RAISE NOTICE 'PASS: non-buyer cannot pay order';
END;
$$;

RESET ROLE;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', buyer_id, 'role', 'authenticated')::TEXT,
  TRUE
)
FROM cr0104r_fixture;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_order UUID;
  v_result JSONB;
BEGIN
  SELECT insufficient_order_id INTO v_order FROM cr0104r_fixture;
  SELECT public.pay_with_balance(v_order) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE)
     OR v_result->>'code' <> 'INSUFFICIENT_BALANCE' THEN
    RAISE EXCEPTION 'FAIL INSUFFICIENT: %', v_result;
  END IF;
  RAISE NOTICE 'PASS: insufficient balance creates no payment side effects';
END;
$$;

DO $$
DECLARE
  v_order UUID;
  v_result JSONB;
  v_repeat JSONB;
BEGIN
  SELECT payable_order_id INTO v_order FROM cr0104r_fixture;
  SELECT public.pay_with_balance(v_order) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'order_status' <> 'paid'
     OR v_result->>'escrow_status' <> 'frozen' THEN
    RAISE EXCEPTION 'FAIL PAYMENT: %', v_result;
  END IF;

  SELECT public.pay_with_balance(v_order) INTO v_repeat;
  IF COALESCE((v_repeat->>'success')::BOOLEAN, FALSE)
     OR v_repeat->>'code' <> 'ORDER_NOT_PAYABLE' THEN
    RAISE EXCEPTION 'FAIL DUPLICATE: %', v_repeat;
  END IF;
  RAISE NOTICE 'PASS: payment succeeds once and duplicate payment is rejected';
END;
$$;

RESET ROLE;

DO $$
DECLARE
  f cr0104r_fixture%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_escrow public.escrow_records%ROWTYPE;
  v_payment public.payment_orders%ROWTYPE;
  v_insufficient_status TEXT;
  v_insufficient_payments INTEGER;
BEGIN
  SELECT * INTO f FROM cr0104r_fixture;
  SELECT * INTO STRICT v_order FROM public.orders WHERE id = f.payable_order_id;
  SELECT * INTO STRICT v_wallet FROM public.wallets WHERE user_id = f.buyer_id;
  SELECT * INTO STRICT v_escrow FROM public.escrow_records WHERE order_id = f.payable_order_id;
  SELECT * INTO STRICT v_payment FROM public.payment_orders WHERE id = v_escrow.payment_order_id;

  IF v_order.status <> 'paid'
     OR v_order.buyer_id <> f.buyer_id
     OR v_order.seller_id <> f.seller_id
     OR v_escrow.status <> 'frozen'
     OR v_escrow.buyer_id <> f.buyer_id
     OR v_escrow.seller_id <> f.seller_id
     OR v_payment.business_id <> f.payable_order_id
     OR v_payment.status <> 'paid'
     OR v_wallet.balance <> 890
     OR v_wallet.frozen_balance <> 110 THEN
    RAISE EXCEPTION 'FAIL CLOSURE: order/payment/escrow/wallet mismatch';
  END IF;

  SELECT status INTO v_insufficient_status
  FROM public.orders WHERE id = f.insufficient_order_id;
  SELECT COUNT(*) INTO v_insufficient_payments
  FROM public.payment_orders WHERE business_id = f.insufficient_order_id;
  IF v_insufficient_status <> 'pending' OR v_insufficient_payments <> 0 THEN
    RAISE EXCEPTION 'FAIL ATOMICITY: insufficient payment changed persistent state';
  END IF;

  RAISE NOTICE 'PASS: pending -> paid, linked payment -> frozen escrow, balances consistent';
END;
$$;

ROLLBACK;
