-- TASK-CR-0104-T-FIX transactional validation after 0058.
-- A-F fixture data is rolled back.

SELECT pg_get_functiondef('public.cancel_order(uuid)'::regprocedure);

DO $$
DECLARE v_def TEXT := pg_get_functiondef('public.cancel_order(uuid)'::regprocedure);
BEGIN
  IF v_def LIKE '%v_order.listing_id%' THEN
    RAISE EXCEPTION 'FAIL: deployed cancel_order still references v_order.listing_id';
  END IF;
  IF v_def NOT LIKE '%FOR UPDATE%' OR v_def NOT LIKE '%SECURITY DEFINER%' THEN
    RAISE EXCEPTION 'FAIL: lock or SECURITY DEFINER contract missing';
  END IF;
END;
$$;

BEGIN;

CREATE TEMP TABLE cr0104t_fix_fixture (
  buyer_id UUID NOT NULL,
  seller_id UUID NOT NULL,
  buyer_consignment_id UUID NOT NULL,
  seller_consignment_id UUID NOT NULL,
  buyer_order_id UUID NOT NULL,
  seller_order_id UUID NOT NULL,
  paid_order_id UUID NOT NULL,
  frozen_order_id UUID NOT NULL
) ON COMMIT DROP;

DO $$
DECLARE
  v_buyer UUID := gen_random_uuid();
  v_seller UUID := gen_random_uuid();
  v_buyer_consignment UUID;
  v_seller_consignment UUID;
  v_paid_consignment UUID;
  v_frozen_consignment UUID;
  v_buyer_order UUID;
  v_seller_order UUID;
  v_paid_order UUID;
  v_frozen_order UUID;
BEGIN
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token
  ) VALUES
  ('00000000-0000-0000-0000-000000000000', v_buyer, 'authenticated', 'authenticated',
    'cr0104t-fix-buyer@example.test', '', NOW(), '{"provider":"email","providers":["email"]}'::JSONB,
    '{}'::JSONB, NOW(), NOW(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', v_seller, 'authenticated', 'authenticated',
    'cr0104t-fix-seller@example.test', '', NOW(), '{"provider":"email","providers":["email"]}'::JSONB,
    '{}'::JSONB, NOW(), NOW(), '', '', '', '');

  INSERT INTO public.consignments(seller_id, card_name, asking_price, quantity, status)
  VALUES(v_seller, 'CR0104T Fix Buyer Cancel', 101, 1, 'reserved') RETURNING id INTO v_buyer_consignment;
  INSERT INTO public.consignments(seller_id, card_name, asking_price, quantity, status)
  VALUES(v_seller, 'CR0104T Fix Seller Cancel', 102, 1, 'reserved') RETURNING id INTO v_seller_consignment;
  INSERT INTO public.consignments(seller_id, card_name, asking_price, quantity, status)
  VALUES(v_seller, 'CR0104T Fix Paid', 103, 1, 'reserved') RETURNING id INTO v_paid_consignment;
  INSERT INTO public.consignments(seller_id, card_name, asking_price, quantity, status)
  VALUES(v_seller, 'CR0104T Fix Frozen', 104, 1, 'reserved') RETURNING id INTO v_frozen_consignment;

  INSERT INTO public.orders(order_no, buyer_id, seller_id, consignment_id, item_price, total_amount, status)
  VALUES('CR0104T-FIX-A', v_buyer, v_seller, v_buyer_consignment, 101, 101, 'pending') RETURNING id INTO v_buyer_order;
  INSERT INTO public.orders(order_no, buyer_id, seller_id, consignment_id, item_price, total_amount, status)
  VALUES('CR0104T-FIX-B', v_buyer, v_seller, v_seller_consignment, 102, 102, 'pending') RETURNING id INTO v_seller_order;
  INSERT INTO public.orders(order_no, buyer_id, seller_id, consignment_id, item_price, total_amount, status)
  VALUES('CR0104T-FIX-C', v_buyer, v_seller, v_paid_consignment, 103, 103, 'paid') RETURNING id INTO v_paid_order;
  INSERT INTO public.orders(order_no, buyer_id, seller_id, consignment_id, item_price, total_amount, status)
  VALUES('CR0104T-FIX-D', v_buyer, v_seller, v_frozen_consignment, 104, 104, 'pending') RETURNING id INTO v_frozen_order;

  INSERT INTO public.escrow_records(
    order_id, buyer_id, seller_id, total_amount, platform_fee, seller_amount, payment_provider, status
  ) VALUES(v_frozen_order, v_buyer, v_seller, 104, 8, 96, 'balance', 'frozen');

  INSERT INTO cr0104t_fix_fixture VALUES(
    v_buyer, v_seller, v_buyer_consignment, v_seller_consignment,
    v_buyer_order, v_seller_order, v_paid_order, v_frozen_order
  );
END;
$$;

GRANT SELECT ON cr0104t_fix_fixture TO authenticated;

-- A: pending buyer cancellation.
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', buyer_id, 'role', 'authenticated')::TEXT, TRUE)
FROM cr0104t_fix_fixture;
SET LOCAL ROLE authenticated;
DO $$
DECLARE f cr0104t_fix_fixture%ROWTYPE; v_result JSONB;
BEGIN
  SELECT * INTO f FROM cr0104t_fix_fixture;
  SELECT public.cancel_order(f.buyer_order_id) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE OR v_result->>'status' <> 'cancelled' THEN
    RAISE EXCEPTION 'FAIL A pending buyer cancellation: %', v_result;
  END IF;

  -- F: repeated cancellation is idempotent.
  SELECT public.cancel_order(f.buyer_order_id) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR COALESCE((v_result->>'idempotent')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL F repeated cancellation: %', v_result;
  END IF;

  -- C: paid order cannot be cancelled.
  SELECT public.cancel_order(f.paid_order_id) INTO v_result;
  IF v_result->>'code' <> 'REFUND_REQUIRED' THEN
    RAISE EXCEPTION 'FAIL C paid cancellation guard: %', v_result;
  END IF;

  -- D: pending order with frozen escrow cannot be cancelled.
  SELECT public.cancel_order(f.frozen_order_id) INTO v_result;
  IF v_result->>'code' <> 'REFUND_REQUIRED' THEN
    RAISE EXCEPTION 'FAIL D frozen escrow guard: %', v_result;
  END IF;
END;
$$;
RESET ROLE;

-- B: pending seller cancellation.
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', seller_id, 'role', 'authenticated')::TEXT, TRUE)
FROM cr0104t_fix_fixture;
SET LOCAL ROLE authenticated;
DO $$
DECLARE f cr0104t_fix_fixture%ROWTYPE; v_result JSONB;
BEGIN
  SELECT * INTO f FROM cr0104t_fix_fixture;
  SELECT public.cancel_order(f.seller_order_id) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE OR v_result->>'status' <> 'cancelled' THEN
    RAISE EXCEPTION 'FAIL B pending seller cancellation: %', v_result;
  END IF;
END;
$$;
RESET ROLE;

-- E plus state preservation for C/D.
DO $$
DECLARE f cr0104t_fix_fixture%ROWTYPE;
BEGIN
  SELECT * INTO f FROM cr0104t_fix_fixture;
  IF (SELECT status FROM public.consignments WHERE id = f.buyer_consignment_id) <> 'active'
     OR (SELECT status FROM public.consignments WHERE id = f.seller_consignment_id) <> 'active' THEN
    RAISE EXCEPTION 'FAIL E cancelled consignments were not restored to active';
  END IF;
  IF (SELECT status FROM public.orders WHERE id = f.paid_order_id) <> 'paid'
     OR (SELECT status FROM public.orders WHERE id = f.frozen_order_id) <> 'pending' THEN
    RAISE EXCEPTION 'FAIL C/D guarded order status changed';
  END IF;
  RAISE NOTICE 'PASS A-F: buyer/seller cancellation, paid/frozen guards, consignment restore, idempotency';
END;
$$;

ROLLBACK;
