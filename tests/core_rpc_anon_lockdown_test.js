const assert = require('assert');
const fs = require('fs');
const sql = fs.readFileSync('supabase/migrations/20260809043752_core_rpc_anon_lockdown.sql', 'utf8');

for (const fn of [
  'create_shop_order', 'pay_shop_order', 'create_payment_order',
  'create_sealed_product_order', 'sync_collections_to_portfolio',
  'admin_cancel_order', 'admin_process_refund', 'admin_resolve_dispute'
]) {
  assert(sql.includes(fn), `${fn} missing from lockdown`);
}
assert((sql.match(/authenticated user mismatch/g) || []).length === 2);
assert((sql.match(/SET search_path = ''/g) || []).length === 2);
assert(sql.includes('FROM PUBLIC, anon, authenticated'));
assert(sql.includes('TO authenticated, service_role'));
assert(sql.startsWith('-- Core RPC anon lockdown'));
assert(sql.includes('BEGIN;') && sql.trim().endsWith('COMMIT;'));
console.log('Core RPC anon lockdown static tests passed');
