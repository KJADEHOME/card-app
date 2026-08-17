const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const migration = fs.readFileSync(
  path.join(root, 'supabase/migrations/20260811092140_wallet_points_write_surface_lockdown.sql'),
  'utf8'
);
const wallet = fs.readFileSync(path.join(root, 'wallet.html'), 'utf8');
const points = fs.readFileSync(path.join(root, 'points.html'), 'utf8');

function assert(value, message) {
  if (!value) throw new Error(message);
}

for (const table of ['wallets', 'wallet_transactions', 'user_points']) {
  assert(
    new RegExp(`REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public\\.${table} FROM anon, authenticated`, 'i').test(migration),
    `${table} client writes must be revoked`
  );
}

for (const fn of ['ensure_my_wallet', 'ensure_my_points', 'submit_recharge_request']) {
  assert(migration.includes(`FUNCTION public.${fn}`), `${fn} must exist`);
  assert(migration.includes('SET search_path TO \'\''), 'RPCs must pin an empty search_path');
}

assert(!wallet.includes("from('wallets').insert"), 'wallet.html must not insert wallets directly');
assert(!wallet.includes("from('wallet_transactions').insert"), 'wallet.html must not insert ledger rows directly');
assert(wallet.includes("rpc('ensure_my_wallet')"), 'wallet.html must initialize through RPC');
assert(wallet.includes("rpc('submit_recharge_request'"), 'wallet.html must submit recharge through RPC');
assert(!points.includes("from('user_points')\n            .insert"), 'points.html must not insert points directly');
assert(points.includes("rpc('ensure_my_points')"), 'points.html must initialize through RPC');

console.log('WALLET_POINTS_WRITE_SURFACE_LOCKDOWN_PASS');
