-- CR-0110-AA: internal AI, risk, cache and maintenance functions are not
-- browser APIs. Preserve Edge Function and trusted maintenance access only.

DO $lockdown$
DECLARE
  fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.cache_scan_result(uuid,text,jsonb,text,text,text,numeric)'::regprocedure,
    'public.check_ai_cost_budget(uuid)'::regprocedure,
    'public.check_ai_rate_limit(uuid)'::regprocedure,
    'public.check_scan_limit(uuid)'::regprocedure,
    'public.check_trade_frequency(uuid,uuid)'::regprocedure,
    'public.deduct_scan_points(uuid,integer,text,uuid)'::regprocedure,
    'public.evaluate_user_risk(uuid)'::regprocedure,
    'public.find_user_by_email(text)'::regprocedure,
    'public.generate_price_explanation(text,text,text,text)'::regprocedure,
    'public.get_cached_scan_result(text)'::regprocedure,
    'public.log_trade_frequency(uuid,uuid,uuid,uuid,text,numeric,text)'::regprocedure,
    'public.record_ai_cost(uuid,numeric,text,text,integer,integer,boolean,text)'::regprocedure,
    'public.refresh_all_portfolios()'::regprocedure,
    'public.refresh_all_price_explanations(text)'::regprocedure,
    'public.take_user_daily_snapshot(uuid)'::regprocedure
  ]
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END
$lockdown$;
