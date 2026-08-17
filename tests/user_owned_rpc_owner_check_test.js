const fs = require('fs');
const path = require('path');
const assert = require('assert');

const sql = fs.readFileSync(path.join(__dirname, '..', 'supabase', 'migrations', '20260809124623_user_owned_rpc_owner_check.sql'), 'utf8');
const names = ['add_to_watchlist','cancel_consignment','create_consignment_from_collection','create_pre_order','daily_signin','get_listable_collections','get_user_asset_change','get_user_recommendations','sync_user_collections_prices'];

for (const name of names) {
  assert(sql.includes(`RENAME TO ${name}_internal`), `missing internal rename: ${name}`);
  assert(sql.includes(`public.${name}_internal`), `missing internal target: ${name}`);
}
assert.strictEqual((sql.match(/auth\.uid\(\) IS NULL OR auth\.uid\(\) <> p_user_id/g) || []).length, names.length);
assert.strictEqual((sql.match(/ERRCODE = '42501'/g) || []).length, names.length);
assert(sql.includes('FROM PUBLIC, anon, authenticated'));
assert(sql.includes('TO service_role'));
assert(sql.includes('FROM PUBLIC, anon'));
assert(sql.includes('TO authenticated'));
assert(!sql.includes('GRANT EXECUTE ON FUNCTION public.daily_signin(uuid) TO anon'));

console.log(`PASS user-owned RPC owner checks: ${names.length}/9`);
