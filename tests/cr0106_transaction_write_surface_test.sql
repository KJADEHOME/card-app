-- Read-only production verification for transaction write-surface lockdown.
-- Expected result: one row with every boolean equal to true.

SELECT
  NOT has_table_privilege('anon', 'public.orders', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_orders,
  NOT has_table_privilege('authenticated', 'public.orders', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_orders,
  NOT has_table_privilege('anon', 'public.payment_orders', 'INSERT,UPDATE,DELETE,TRUNCATE') AS anon_cannot_write_payment_orders,
  NOT has_table_privilege('authenticated', 'public.payment_orders', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_payment_orders,
  NOT has_table_privilege('authenticated', 'public.escrow_records', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_escrow_records,
  NOT has_table_privilege('authenticated', 'public.escrow_transactions', 'INSERT,UPDATE,DELETE,TRUNCATE') AS authenticated_cannot_write_escrow_transactions,
  has_table_privilege('authenticated', 'public.orders', 'SELECT') AS authenticated_can_read_orders,
  has_table_privilege('authenticated', 'public.payment_orders', 'SELECT') AS authenticated_can_read_payment_orders,
  has_function_privilege('authenticated', 'public.create_marketplace_order(uuid,text)', 'EXECUTE') AS authenticated_can_create_via_rpc,
  has_function_privilege('authenticated', 'public.pay_with_balance(uuid)', 'EXECUTE') AS authenticated_can_pay_via_rpc,
  has_function_privilege('authenticated', 'public.cancel_order(uuid)', 'EXECUTE') AS authenticated_can_cancel_via_rpc,
  NOT has_function_privilege('authenticated', 'public.process_payment_success(uuid)', 'EXECUTE') AS settlement_is_internal,
  has_function_privilege('service_role', 'public.process_payment_success(uuid)', 'EXECUTE') AS service_role_can_settle,
  (SELECT relrowsecurity AND relforcerowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname='price_activity_stats') AS price_activity_stats_rls_forced,
  NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='orders' AND policyname IN ('Buyers and sellers update orders','Buyers can create orders')) AS unsafe_order_policies_removed,
  NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='payment_orders' AND policyname IN ('Users can update own payment orders','payment_orders_insert_own')) AS unsafe_payment_policies_removed;