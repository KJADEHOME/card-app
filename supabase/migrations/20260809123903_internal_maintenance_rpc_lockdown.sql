-- CR-0110-Y: remove browser execution from internal maintenance RPCs and
-- retain authenticated access only for user-bound order state transitions.

-- These functions are invoked by triggers, scheduled/admin maintenance, or
-- Edge Functions using service_role. Trigger execution does not depend on an
-- EXECUTE grant to the caller, but service_role retains explicit maintenance
-- access where direct invocation is required.
DO $lockdown$
DECLARE
  fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.check_and_auto_lock_prices(text,numeric,integer,integer,integer)'::regprocedure,
    'public.compute_card_market_price()'::regprocedure,
    'public.lock_card_price(text,text,text,text,numeric,text,integer)'::regprocedure,
    'public.protect_sensitive_profile_fields()'::regprocedure,
    'public.refresh_all_mark_prices(text)'::regprocedure,
    'public.refresh_platform_card_prices(uuid)'::regprocedure,
    'public.release_shop_order_stock(uuid,uuid,integer)'::regprocedure,
    'public.seed_card_market(text)'::regprocedure,
    'public.seed_card_prices_from_history(text)'::regprocedure,
    'public.seed_daily_snapshots(integer)'::regprocedure,
    'public.seed_market_trade_data(text)'::regprocedure,
    'public.simulate_market_fluctuation(text,numeric,numeric)'::regprocedure,
    'public.sync_market_to_portfolio()'::regprocedure,
    'public.take_asset_snapshot()'::regprocedure,
    'public.take_daily_price_snapshot(text)'::regprocedure,
    'public.unlock_card_price(text,text,text,text)'::regprocedure,
    'public.update_market_state()'::regprocedure,
    'public.upsert_card_market(text,text,text,text,numeric,numeric,numeric,text,text,text,boolean,boolean,boolean)'::regprocedure,
    'public.verify_price_truth_rule()'::regprocedure
  ]
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END
$lockdown$;

-- These order transitions already fail closed on auth.uid() and order
-- ownership/role checks. Remove anonymous execution while preserving the
-- authenticated browser flow and trusted service access.
DO $authenticated$
DECLARE
  fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.buyer_confirm_receipt(uuid)'::regprocedure,
    'public.buyer_request_refund(uuid,text,numeric)'::regprocedure,
    'public.create_order_dispute(uuid,text,text)'::regprocedure,
    'public.seller_process_refund(uuid,boolean,text)'::regprocedure
  ]
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', fn);
  END LOOP;
END
$authenticated$;
