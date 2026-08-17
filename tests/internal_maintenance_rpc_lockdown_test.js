const fs = require('fs');
const path = require('path');
const assert = require('assert');

const migration = fs.readFileSync(
  path.join(__dirname, '..', 'supabase', 'migrations', '20260809123903_internal_maintenance_rpc_lockdown.sql'),
  'utf8'
);

const serviceOnly = [
  'check_and_auto_lock_prices', 'compute_card_market_price', 'lock_card_price',
  'protect_sensitive_profile_fields', 'refresh_all_mark_prices',
  'refresh_platform_card_prices', 'release_shop_order_stock', 'seed_card_market',
  'seed_card_prices_from_history', 'seed_daily_snapshots', 'seed_market_trade_data',
  'simulate_market_fluctuation', 'sync_market_to_portfolio', 'take_asset_snapshot',
  'take_daily_price_snapshot', 'unlock_card_price', 'update_market_state',
  'upsert_card_market', 'verify_price_truth_rule'
];

const authenticated = [
  'buyer_confirm_receipt', 'buyer_request_refund', 'create_order_dispute',
  'seller_process_refund'
];

for (const name of [...serviceOnly, ...authenticated]) {
  assert(migration.includes(`public.${name}`), `missing ${name}`);
}

assert(migration.includes('FROM PUBLIC, anon, authenticated'));
assert(migration.includes('TO service_role'));
assert(migration.includes('FROM PUBLIC, anon'));
assert(migration.includes('TO authenticated, service_role'));
assert(!migration.includes('DROP FUNCTION'));
assert(!migration.includes('CREATE OR REPLACE FUNCTION'));

console.log(`PASS internal maintenance RPC lockdown: ${serviceOnly.length} service-only, ${authenticated.length} authenticated`);
