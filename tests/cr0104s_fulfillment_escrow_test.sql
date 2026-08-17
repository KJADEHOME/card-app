-- TASK-CR-0104-S transactional verification after migration 0056.
-- All fixture writes are rolled back.

SELECT pg_get_functiondef('public.seller_ship_order(uuid,text,text)'::regprocedure);
SELECT pg_get_functiondef('public.escrow_release_to_seller(uuid)'::regprocedure);
SELECT pg_get_functiondef('public.escrow_refund_to_buyer(uuid,text)'::regprocedure);
SELECT pg_get_functiondef('public.escrow_auto_confirm()'::regprocedure);

BEGIN;

CREATE TEMP TABLE cr0104s_fixture(
  buyer_id UUID NOT NULL,
  seller_id UUID NOT NULL,
  consignment_id UUID,
  order_id UUID,
  payment_order_id UUID
) ON COMMIT DROP;

DO $$
DECLARE v_buyer UUID:=gen_random_uuid(); v_seller UUID:=gen_random_uuid();
BEGIN
  INSERT INTO auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
    raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,
    email_change,email_change_token_new,recovery_token)
  VALUES
  ('00000000-0000-0000-0000-000000000000',v_buyer,'authenticated','authenticated',
   'cr0104s-buyer@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::jsonb,
   '{}'::jsonb,NOW(),NOW(),'','','',''),
  ('00000000-0000-0000-0000-000000000000',v_seller,'authenticated','authenticated',
   'cr0104s-seller@example.test','',NOW(),'{"provider":"email","providers":["email"]}'::jsonb,
   '{}'::jsonb,NOW(),NOW(),'','','','');
  INSERT INTO cr0104s_fixture(buyer_id,seller_id) VALUES(v_buyer,v_seller);
END; $$;

UPDATE public.wallets SET balance=890,frozen_balance=110,total_income=0,total_expense=110
WHERE user_id=(SELECT buyer_id FROM cr0104s_fixture);
UPDATE public.wallets SET balance=0,frozen_balance=0,total_income=0
WHERE user_id=(SELECT seller_id FROM cr0104s_fixture);

WITH c AS (
  INSERT INTO public.consignments(seller_id,card_name,asking_price,shipping_fee,quantity,status)
  SELECT seller_id,'CR0104S Card',100,10,1,'reserved' FROM cr0104s_fixture RETURNING id
)
UPDATE cr0104s_fixture SET consignment_id=(SELECT id FROM c);

WITH o AS (
  INSERT INTO public.orders(order_no,buyer_id,seller_id,consignment_id,item_price,shipping_fee,
    total_amount,platform_fee,seller_amount,seller_earnings,status,payment_method,payment_at,payment_no)
  SELECT 'CR0104S-ORDER',buyer_id,seller_id,consignment_id,100,10,110,3.30,106.70,106.70,
    'paid','balance',NOW(),'CR0104S-PAY' FROM cr0104s_fixture RETURNING id
)
UPDATE cr0104s_fixture SET order_id=(SELECT id FROM o);

WITH p AS (
  INSERT INTO public.payment_orders(payment_no,business_type,business_id,user_id,provider,amount,subject,status,paid_at)
  SELECT 'CR0104S-PAY','order',order_id,buyer_id,'balance',110,'CR0104S test','paid',NOW()
  FROM cr0104s_fixture RETURNING id
)
UPDATE cr0104s_fixture SET payment_order_id=(SELECT id FROM p);

INSERT INTO public.escrow_records(order_id,payment_order_id,buyer_id,seller_id,total_amount,
  platform_fee,seller_amount,payment_provider,status,frozen_at)
SELECT order_id,payment_order_id,buyer_id,seller_id,110,3.30,106.70,'balance','frozen',NOW()
FROM cr0104s_fixture;

GRANT SELECT ON cr0104s_fixture TO authenticated;

SELECT set_config('request.jwt.claims',json_build_object('sub',seller_id,'role','authenticated')::TEXT,TRUE)
FROM cr0104s_fixture;
SET LOCAL ROLE authenticated;
DO $$ DECLARE v_order UUID; v_result JSONB;
BEGIN
  SELECT order_id INTO v_order FROM cr0104s_fixture;
  SELECT public.seller_ship_order(v_order,'CR0104S-TRACK','TEST') INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE OR v_result->>'status'<>'shipped' THEN
    RAISE EXCEPTION 'FAIL SHIPMENT: %',v_result;
  END IF;
END; $$;

RESET ROLE;
SELECT set_config('request.jwt.claims',json_build_object('sub',buyer_id,'role','authenticated')::TEXT,TRUE)
FROM cr0104s_fixture;
SET LOCAL ROLE authenticated;
DO $$ DECLARE v_order UUID; v_result JSONB;
BEGIN
  SELECT order_id INTO v_order FROM cr0104s_fixture;
  SELECT public.escrow_release_to_seller(v_order) INTO v_result;
  IF COALESCE((v_result->>'success')::BOOLEAN,FALSE) IS NOT TRUE
     OR v_result->>'order_status'<>'completed' OR v_result->>'escrow_status'<>'released' THEN
    RAISE EXCEPTION 'FAIL RELEASE: %',v_result;
  END IF;
END; $$;
RESET ROLE;

DO $$
DECLARE f cr0104s_fixture%ROWTYPE; v_order_status TEXT; v_listing_status TEXT;
  v_escrow_status TEXT; v_buyer_frozen NUMERIC; v_seller_balance NUMERIC;
  v_seller_income NUMERIC; v_fee NUMERIC; v_fee_count INTEGER;
BEGIN
  SELECT * INTO f FROM cr0104s_fixture;
  SELECT status INTO v_order_status FROM public.orders WHERE id=f.order_id;
  SELECT status INTO v_listing_status FROM public.consignments WHERE id=f.consignment_id;
  SELECT status INTO v_escrow_status FROM public.escrow_records WHERE order_id=f.order_id;
  SELECT frozen_balance INTO v_buyer_frozen FROM public.wallets WHERE user_id=f.buyer_id;
  SELECT balance,total_income INTO v_seller_balance,v_seller_income FROM public.wallets WHERE user_id=f.seller_id;
  SELECT COUNT(*),COALESCE(SUM(fee_amount),0) INTO v_fee_count,v_fee
  FROM public.platform_fees WHERE order_id=f.order_id AND fee_type='transaction';
  IF v_order_status<>'completed' OR v_listing_status<>'sold' OR v_escrow_status<>'released'
     OR v_buyer_frozen<>0 OR v_seller_balance<>106.70 OR v_seller_income<>106.70
     OR v_fee_count<>1 OR v_fee<>3.30 THEN
    RAISE EXCEPTION 'FAIL CLOSURE: order %, listing %, escrow %, frozen %, seller %, income %, fee count %, fee %',
      v_order_status,v_listing_status,v_escrow_status,v_buyer_frozen,v_seller_balance,v_seller_income,v_fee_count,v_fee;
  END IF;
  RAISE NOTICE 'PASS: paid -> shipped -> completed, escrow released, seller and commission settled';
END; $$;

DO $$
BEGIN
  IF has_function_privilege('anon','public.seller_ship_order(uuid,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.escrow_release_to_seller(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.escrow_refund_to_buyer(uuid,text)','EXECUTE')
     OR has_function_privilege('authenticated','public.escrow_auto_confirm()','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL PRIVILEGES: fulfillment/timeout grants are too broad';
  END IF;
  RAISE NOTICE 'PASS: anonymous fulfillment and user-triggered timeout are blocked';
END; $$;

ROLLBACK;
