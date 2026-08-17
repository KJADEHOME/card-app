-- TASK-CR-0104-T transactional cancellation validation after 0057.
-- All fixture data is rolled back.

SELECT pg_get_functiondef('public.cancel_order(uuid)'::regprocedure);

BEGIN;

CREATE TEMP TABLE cr0104t_fixture(
  buyer_id UUID NOT NULL,
  seller_id UUID NOT NULL,
  outsider_id UUID NOT NULL,
  consignment_id UUID,
  order_id UUID
) ON COMMIT DROP;

DO $$
DECLARE v_buyer UUID:=gen_random_uuid(); v_seller UUID:=gen_random_uuid(); v_outsider UUID:=gen_random_uuid();
BEGIN
  INSERT INTO auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,
    email_change,email_change_token_new,recovery_token)
  VALUES
  ('00000000-0000-0000-0000-000000000000',v_buyer,'authenticated','authenticated','cr0104t-buyer@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb,NOW(),NOW(),'','','',''),
  ('00000000-0000-0000-0000-000000000000',v_seller,'authenticated','authenticated','cr0104t-seller@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb,NOW(),NOW(),'','','',''),
  ('00000000-0000-0000-0000-000000000000',v_outsider,'authenticated','authenticated','cr0104t-outsider@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::jsonb,'{}'::jsonb,NOW(),NOW(),'','','','');
  INSERT INTO cr0104t_fixture(buyer_id,seller_id,outsider_id) VALUES(v_buyer,v_seller,v_outsider);
END; $$;

WITH c AS (
  INSERT INTO public.consignments(seller_id,card_name,asking_price,quantity,status)
  SELECT seller_id,'CR0104T Cancel Card',100,1,'reserved' FROM cr0104t_fixture RETURNING id
)
UPDATE cr0104t_fixture SET consignment_id=(SELECT id FROM c);

WITH o AS (
  INSERT INTO public.orders(order_no,buyer_id,seller_id,consignment_id,item_price,total_amount,status)
  SELECT 'CR0104T-CANCEL',buyer_id,seller_id,consignment_id,100,100,'pending' FROM cr0104t_fixture RETURNING id
)
UPDATE cr0104t_fixture SET order_id=(SELECT id FROM o);

GRANT SELECT ON cr0104t_fixture TO authenticated;

SELECT set_config('request.jwt.claims',json_build_object('sub',outsider_id,'role','authenticated')::TEXT,TRUE)
FROM cr0104t_fixture;
SET LOCAL ROLE authenticated;
DO $$ DECLARE v_order UUID; v_result JSONB;
BEGIN
  SELECT order_id INTO v_order FROM cr0104t_fixture;
  SELECT public.cancel_order(v_order) INTO v_result;
  IF v_result->>'code'<>'ORDER_UNAVAILABLE' THEN RAISE EXCEPTION 'FAIL outsider cancellation: %',v_result; END IF;
END; $$;
RESET ROLE;

SELECT set_config('request.jwt.claims',json_build_object('sub',buyer_id,'role','authenticated')::TEXT,TRUE)
FROM cr0104t_fixture;
SET LOCAL ROLE authenticated;
DO $$ DECLARE v_order UUID; v_result JSONB;
BEGIN
  SELECT order_id INTO v_order FROM cr0104t_fixture;
  SELECT public.cancel_order(v_order) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE OR v_result->>'status'<>'cancelled' THEN
    RAISE EXCEPTION 'FAIL buyer cancellation: %',v_result;
  END IF;
END; $$;
RESET ROLE;

DO $$
DECLARE f cr0104t_fixture%ROWTYPE; v_order_status TEXT; v_listing_status TEXT;
BEGIN
  SELECT * INTO f FROM cr0104t_fixture;
  SELECT status INTO v_order_status FROM public.orders WHERE id=f.order_id;
  SELECT status INTO v_listing_status FROM public.consignments WHERE id=f.consignment_id;
  IF v_order_status<>'cancelled' OR v_listing_status<>'active' THEN
    RAISE EXCEPTION 'FAIL cancellation closure: order %, listing %',v_order_status,v_listing_status;
  END IF;
  IF has_function_privilege('anon','public.cancel_order(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL anon execute privilege';
  END IF;
  RAISE NOTICE 'PASS: party-only pending cancellation and listing restoration';
END; $$;

ROLLBACK;
