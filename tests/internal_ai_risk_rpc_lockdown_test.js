const fs = require('fs');
const path = require('path');
const assert = require('assert');

const sql = fs.readFileSync(path.join(__dirname, '..', 'supabase', 'migrations', '20260809125221_internal_ai_risk_rpc_lockdown.sql'), 'utf8');
const functions = [
  'cache_scan_result','check_ai_cost_budget','check_ai_rate_limit','check_scan_limit',
  'check_trade_frequency','deduct_scan_points','evaluate_user_risk','find_user_by_email',
  'generate_price_explanation','get_cached_scan_result','log_trade_frequency',
  'record_ai_cost','refresh_all_portfolios','refresh_all_price_explanations',
  'take_user_daily_snapshot'
];
for (const name of functions) assert(sql.includes(`public.${name}`), `missing ${name}`);
assert.strictEqual((sql.match(/::regprocedure/g) || []).length, functions.length);
assert(sql.includes('FROM PUBLIC, anon, authenticated'));
assert(sql.includes('TO service_role'));
assert(!sql.includes('CREATE OR REPLACE FUNCTION'));
assert(!sql.includes('DROP FUNCTION'));
console.log(`PASS internal AI/risk RPC lockdown: ${functions.length}/15`);
