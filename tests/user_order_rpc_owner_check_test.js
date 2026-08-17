const fs=require('fs');
const path=require('path');
const assert=require('assert');
const sql=fs.readFileSync(path.join(__dirname,'..','supabase','migrations','20260809125923_user_order_rpc_owner_check.sql'),'utf8');
const wrappers=['cancel_pre_order','cancel_sealed_product_order','create_merchandise_order','get_user_orders','get_user_pre_orders','get_user_risk_status'];
for(const name of wrappers){
  assert(sql.includes(`RENAME TO ${name}_internal`),`missing rename ${name}`);
  assert(sql.includes(`public.${name}_internal`),`missing internal ${name}`);
}
assert.strictEqual((sql.match(/auth\.uid\(\) IS NULL OR auth\.uid\(\)<>p_user_id/g)||[]).length,6);
for(const name of ['purchase_consignment(uuid,uuid)','purchase_consignment_safe(uuid,uuid,text,text)','refresh_user_portfolio(uuid)']) assert(sql.includes(`public.${name}`));
assert(sql.includes('FROM PUBLIC, anon, authenticated'));
assert(sql.includes('TO service_role'));
assert(sql.includes('TO authenticated'));
console.log('PASS user order RPC owner checks: 6 wrappers, 3 service-only');
