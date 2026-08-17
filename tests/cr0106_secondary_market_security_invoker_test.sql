-- Security and compatibility regression for secondary_market_list.
BEGIN;

DO $test$
DECLARE
  v_options text[];
  v_profile_dependency_count bigint;
BEGIN
  SELECT reloptions INTO v_options
  FROM pg_class
  WHERE oid = 'public.secondary_market_list'::regclass;

  IF NOT ('security_invoker=true' = ANY(coalesce(v_options, ARRAY[]::text[]))) THEN
    RAISE EXCEPTION 'FAIL: secondary_market_list is not SECURITY INVOKER';
  END IF;

  SELECT count(*) INTO v_profile_dependency_count
  FROM pg_rewrite rw
  JOIN pg_depend d ON d.objid = rw.oid
  WHERE rw.ev_class = 'public.secondary_market_list'::regclass
    AND d.refobjid = 'public.profiles'::regclass;

  IF v_profile_dependency_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: secondary_market_list still depends on profiles';
  END IF;

  IF NOT has_table_privilege('anon', 'public.secondary_market_list', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.secondary_market_list', 'SELECT')
     OR has_table_privilege('anon', 'public.secondary_market_list', 'INSERT')
     OR has_table_privilege('authenticated', 'public.secondary_market_list', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.secondary_market_list', 'DELETE') THEN
    RAISE EXCEPTION 'FAIL: secondary_market_list grants are not read-only';
  END IF;

  IF NOT has_column_privilege('anon', 'public.card_market', 'card_name', 'SELECT')
     OR NOT has_column_privilege('authenticated', 'public.card_market', 'mark_price', 'SELECT') THEN
    RAISE EXCEPTION 'FAIL: required card_market column grants are missing';
  END IF;
END
$test$;

SET LOCAL ROLE anon;
SELECT count(*) AS anon_visible_rows FROM public.secondary_market_list;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT count(*) AS authenticated_visible_rows FROM public.secondary_market_list;
RESET ROLE;

ROLLBACK;
