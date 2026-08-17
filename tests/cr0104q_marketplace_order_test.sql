-- TASK-CR-0104-Q isolated transactional verification.
-- Run only after 0054 in Beta/Staging; all fixture data is rolled back.

SELECT pg_get_functiondef('public.create_marketplace_order(uuid,text)'::regprocedure)
  AS deployed_create_marketplace_order_definition;

BEGIN;

CREATE TEMP TABLE cr0104q_fixture (
  seller_id UUID NOT NULL,
  buyer_id UUID NOT NULL,
  consignment_id UUID,
  order_id UUID,
  rpc_result JSONB
) ON COMMIT DROP;

DO $$
DECLARE
  v_seller UUID := gen_random_uuid();
  v_buyer UUID := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token,
    email_change, email_change_token_new, recovery_token
  ) VALUES
  (
    '00000000-0000-0000-0000-000000000000', v_seller,
    'authenticated', 'authenticated', 'cr0104q-seller@example.test', '', NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    '{"username":"cr0104q_seller"}'::jsonb,
    NOW(), NOW(), '', '', '', ''
  ),
  (
    '00000000-0000-0000-0000-000000000000', v_buyer,
    'authenticated', 'authenticated', 'cr0104q-buyer@example.test', '', NOW(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    '{"username":"cr0104q_buyer"}'::jsonb,
    NOW(), NOW(), '', '', '', ''
  );

  INSERT INTO cr0104q_fixture(seller_id, buyer_id) VALUES (v_seller, v_buyer);
END;
$$;

WITH inserted AS (
  INSERT INTO public.consignments (
    seller_id, card_name, series, rarity, asking_price,
    shipping_fee, quantity, status
  )
  SELECT seller_id, 'CR0104Q Test Card', 'CR0104Q Series', 'R',
         100, 10, 1, 'active'
  FROM cr0104q_fixture
  RETURNING id
)
UPDATE cr0104q_fixture SET consignment_id = (SELECT id FROM inserted);

GRANT SELECT, UPDATE ON cr0104q_fixture TO authenticated;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', buyer_id, 'role', 'authenticated')::TEXT,
  TRUE
)
FROM cr0104q_fixture;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_listing UUID;
  v_count INTEGER;
BEGIN
  SELECT consignment_id INTO v_listing FROM cr0104q_fixture;
  SELECT COUNT(*) INTO v_count
  FROM public.consignments
  WHERE id = v_listing AND status = 'active';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL A: buyer cannot browse active listing';
  END IF;
  RAISE NOTICE 'PASS A: active listing is browsable';
END;
$$;

DO $$
DECLARE
  v_listing UUID;
  v_result JSONB;
BEGIN
  SELECT consignment_id INTO v_listing FROM cr0104q_fixture;
  SELECT public.create_marketplace_order(v_listing, 'cr0104q-idempotency') INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN, FALSE) IS NOT TRUE
     OR v_result->>'order_id' IS NULL THEN
    RAISE EXCEPTION 'FAIL B: order RPC result %', v_result;
  END IF;
  UPDATE cr0104q_fixture
  SET order_id = (v_result->>'order_id')::UUID, rpc_result = v_result;
  RAISE NOTICE 'PASS B: marketplace order created';
END;
$$;

RESET ROLE;

DO $$
DECLARE
  f cr0104q_fixture%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_listing_status TEXT;
  v_escrow_count INTEGER;
  v_repeat JSONB;
BEGIN
  SELECT * INTO f FROM cr0104q_fixture;
  SELECT * INTO STRICT v_order FROM public.orders WHERE id = f.order_id;
  SELECT status INTO v_listing_status FROM public.consignments WHERE id = f.consignment_id;
  SELECT COUNT(*) INTO v_escrow_count FROM public.escrow_records WHERE order_id = f.order_id;

  IF v_order.status <> 'pending' OR v_listing_status <> 'reserved' THEN
    RAISE EXCEPTION 'FAIL C: order %, listing %', v_order.status, v_listing_status;
  END IF;
  IF v_escrow_count <> 0 THEN
    RAISE EXCEPTION 'FAIL C: escrow must not exist before payment, got %', v_escrow_count;
  END IF;
  IF v_order.buyer_id <> f.buyer_id
     OR v_order.seller_id <> f.seller_id
     OR v_order.consignment_id <> f.consignment_id
     OR f.buyer_id = f.seller_id THEN
    RAISE EXCEPTION 'FAIL D: buyer/seller/listing relationship mismatch';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', f.buyer_id, 'role', 'authenticated')::TEXT,
    TRUE
  );
  SET LOCAL ROLE authenticated;
  SELECT public.create_marketplace_order(f.consignment_id, 'cr0104q-idempotency') INTO v_repeat;
  RESET ROLE;
  IF (v_repeat->>'order_id')::UUID <> f.order_id
     OR COALESCE((v_repeat->>'idempotent')::BOOLEAN, FALSE) IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL B: idempotent replay did not return original order';
  END IF;

  RAISE NOTICE 'PASS C: pending order/reserved listing; escrow deferred to payment';
  RAISE NOTICE 'PASS D: seller, buyer and listing relationships are correct';
END;
$$;

ROLLBACK;
