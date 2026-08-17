-- Read-only verification. Expected: every boolean is true.
SELECT
  NOT has_table_privilege('anon', 'public.card_market', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_card_market,
  NOT has_table_privilege('authenticated', 'public.card_market', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_card_market,
  NOT has_table_privilege('anon', 'public.sealed_products', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_sealed_products,
  NOT has_table_privilege('authenticated', 'public.sealed_products', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_sealed_products,
  NOT has_table_privilege('anon', 'public.platform_cards', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_platform_cards,
  NOT has_table_privilege('authenticated', 'public.platform_cards', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_platform_cards,
  NOT has_table_privilege('anon', 'public.merchandise', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_merchandise,
  NOT has_table_privilege('authenticated', 'public.merchandise', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_merchandise,
  NOT has_table_privilege('anon', 'public.consignments', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_consignments,
  has_table_privilege('authenticated', 'public.consignments', 'INSERT,UPDATE,DELETE') AS authenticated_can_manage_own_consignments,
  NOT has_table_privilege('authenticated', 'public.consignments', 'TRUNCATE') AS authenticated_cannot_truncate_consignments,
  NOT has_column_privilege('anon', 'public.sealed_products', 'cost_price', 'SELECT') AS anon_cannot_read_sealed_cost,
  NOT has_column_privilege('authenticated', 'public.platform_cards', 'initial_cost_price', 'SELECT') AS authenticated_cannot_read_platform_cost,
  NOT has_column_privilege('anon', 'public.merchandise', 'cost_price', 'SELECT') AS anon_cannot_read_merchandise_cost,
  NOT has_table_privilege('anon', 'public.v_mark_price_diagnostic', 'SELECT') AS anon_cannot_read_price_diagnostic,
  NOT has_table_privilege('anon', 'public.primary_market_store', 'SELECT') AS anon_cannot_read_primary_cost_view,
  NOT has_table_privilege('anon', 'public.three_tier_product_catalog', 'SELECT') AS anon_cannot_read_catalog_cost_view,
  (SELECT 'security_invoker=true' = ANY (coalesce(c.reloptions, ARRAY[]::text[]))
     FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'platform_store_list') AS platform_store_is_security_invoker,
  EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'consignments'
       AND policyname = 'consignments_owner_write'
       AND roles = ARRAY['authenticated']::name[]
       AND with_check LIKE '%auth.uid()%'
  ) AS consignment_owner_policy_is_scoped;
