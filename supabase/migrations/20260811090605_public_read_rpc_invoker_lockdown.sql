-- CR-0110-AD: keep approved catalog/market reads public under caller
-- privileges, and remove sensitive/internal analytics from the public API.

ALTER FUNCTION public.get_card_price_trend(text,text,text,text,integer) SECURITY INVOKER;
ALTER FUNCTION public.get_dashboard_trade_stats() SECURITY INVOKER;
ALTER FUNCTION public.get_hot_rising_cards(integer,text) SECURITY INVOKER;
ALTER FUNCTION public.get_market_heat_index(text) SECURITY INVOKER;
ALTER FUNCTION public.get_market_overview(text) SECURITY INVOKER;
ALTER FUNCTION public.get_market_volatility_ranking(text,integer,integer) SECURITY INVOKER;
ALTER FUNCTION public.get_platform_card_list(text,text,integer,integer) SECURITY INVOKER;
ALTER FUNCTION public.get_price_change_events(text,text,text,text,integer) SECURITY INVOKER;
ALTER FUNCTION public.get_shop_products(text,text,text,integer,integer) SECURITY INVOKER;
ALTER FUNCTION public.get_trending_cards(text,text,integer) SECURITY INVOKER;

DO $sensitive$
DECLARE fn regprocedure;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.get_daily_growth_stats(integer)'::regprocedure,
    'public.get_locked_cards(text)'::regprocedure,
    'public.get_market_dashboard(text,integer)'::regprocedure
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role',fn);
  END LOOP;
END $sensitive$;
