-- Transactional ACL regression for the consignments read surface.
BEGIN;

DO $test$
BEGIN
  IF has_table_privilege('anon', 'public.consignments', 'SELECT')
     OR has_table_privilege('authenticated', 'public.consignments', 'SELECT') THEN
    RAISE EXCEPTION 'FAIL: table-wide consignments SELECT remains granted';
  END IF;

  IF NOT has_column_privilege('anon', 'public.consignments', 'card_name', 'SELECT')
     OR NOT has_column_privilege('authenticated', 'public.consignments', 'status', 'SELECT') THEN
    RAISE EXCEPTION 'FAIL: required public listing columns are unavailable';
  END IF;

  IF has_column_privilege('anon', 'public.consignments', 'seller_earnings', 'SELECT')
     OR has_column_privilege('authenticated', 'public.consignments', 'platform_fee', 'SELECT')
     OR has_column_privilege('authenticated', 'public.consignments', 'shipping_from', 'SELECT')
     OR has_column_privilege('authenticated', 'public.consignments', 'shipping_method', 'SELECT') THEN
    RAISE EXCEPTION 'FAIL: internal financial or fulfillment columns remain readable';
  END IF;

  IF NOT has_table_privilege('authenticated', 'public.consignments', 'INSERT,UPDATE,DELETE')
     OR has_table_privilege('anon', 'public.consignments', 'INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'FAIL: existing owner-write boundary changed';
  END IF;
END
$test$;

SET LOCAL ROLE anon;
SELECT id, card_name, asking_price, status FROM public.consignments LIMIT 1;
SELECT count(*) FROM public.secondary_market_list;
DO $anon$
BEGIN
  BEGIN
    PERFORM seller_earnings FROM public.consignments LIMIT 1;
    RAISE EXCEPTION 'FAIL: anon read seller_earnings';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$anon$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT id, seller_id, card_name, status FROM public.consignments LIMIT 1;
SELECT count(*) FROM public.secondary_market_list;
DO $authenticated$
BEGIN
  BEGIN
    PERFORM shipping_from FROM public.consignments LIMIT 1;
    RAISE EXCEPTION 'FAIL: authenticated read shipping_from';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$authenticated$;
RESET ROLE;

ROLLBACK;
