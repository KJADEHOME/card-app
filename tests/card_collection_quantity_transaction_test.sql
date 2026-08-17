-- Run only after 20260802113000_card_collection_quantity_upsert.sql is deployed.
-- Isolated verification: all fixture writes are rolled back.
BEGIN;

CREATE TEMP TABLE cr_quantity_test_context(user_id UUID) ON COMMIT DROP;
INSERT INTO cr_quantity_test_context
SELECT id FROM auth.users ORDER BY created_at LIMIT 1;

DO $$
DECLARE
  v_user UUID;
  v_other UUID := '00000000-0000-4000-8000-000000000099';
  v_result RECORD;
  v_quantity INTEGER;
  v_avg NUMERIC;
  v_rejected BOOLEAN := false;
BEGIN
  SELECT user_id INTO v_user FROM cr_quantity_test_context;
  IF v_user IS NULL THEN RAISE EXCEPTION 'test requires one existing auth user'; END IF;
  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT * INTO v_result FROM public.complete_card_entry_with_quantity(
    p_user_id=>v_user, p_card_name=>'CR-QTY-FIXTURE', p_series=>'TEST', p_rarity=>'R',
    p_purchase_price=>10, p_current_price=>15, p_image_hash=>'cr-qty-fixture-1-'||clock_timestamp(),
    p_card_type=>'TCG', p_game=>'TEST', p_ai_failed=>true, p_quantity=>3,
    p_product_code=>'TEST-001', p_region=>'JP', p_edition=>'First Print',
    p_is_first_edition=>true, p_packaging_type=>'card');
  IF NOT v_result.success THEN RAISE EXCEPTION 'first intake failed: %', v_result.error; END IF;

  SELECT * INTO v_result FROM public.complete_card_entry_with_quantity(
    p_user_id=>v_user, p_card_name=>'CR-QTY-FIXTURE', p_series=>'TEST', p_rarity=>'R',
    p_purchase_price=>20, p_current_price=>15, p_image_hash=>'cr-qty-fixture-2-'||clock_timestamp(),
    p_card_type=>'TCG', p_game=>'TEST', p_ai_failed=>true, p_quantity=>2,
    p_product_code=>'TEST-001', p_region=>'JP', p_edition=>'First Print',
    p_is_first_edition=>true, p_packaging_type=>'card');
  IF NOT v_result.success THEN RAISE EXCEPTION 'second intake failed: %', v_result.error; END IF;

  SELECT quantity, avg_buy_price INTO v_quantity, v_avg
  FROM public.portfolio_items
  WHERE user_id=v_user AND card_name='CR-QTY-FIXTURE' AND product_code='TEST-001'
    AND region='JP' AND edition='First Print';
  IF v_quantity <> 5 OR ROUND(v_avg,2) <> 14.00 THEN
    RAISE EXCEPTION 'portfolio mismatch quantity %, avg %', v_quantity, v_avg;
  END IF;
  IF EXISTS (SELECT 1 FROM public.portfolio_items WHERE user_id=v_user
    AND card_name='CR-QTY-FIXTURE' AND region='UNKNOWN') THEN
    RAISE EXCEPTION 'stale UNKNOWN portfolio identity remains';
  END IF;

  BEGIN
    PERFORM * FROM public.complete_card_entry_with_quantity(p_user_id=>v_other,
      p_card_name=>'FORBIDDEN', p_ai_failed=>true, p_quantity=>1);
  EXCEPTION WHEN insufficient_privilege THEN v_rejected := true;
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'cross-user intake was not rejected'; END IF;
END;
$$;

ROLLBACK;
