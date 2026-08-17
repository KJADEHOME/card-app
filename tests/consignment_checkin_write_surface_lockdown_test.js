const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '..');
const migration = fs.readFileSync(path.join(root, 'supabase/migrations/20260811092735_consignment_checkin_write_surface_lockdown.sql'), 'utf8');
const sell = fs.readFileSync(path.join(root, 'sell.html'), 'utf8');
const profile = fs.readFileSync(path.join(root, 'profile.html'), 'utf8');

function assert(value, message) { if (!value) throw new Error(message); }
assert(migration.includes('FUNCTION public.create_manual_consignment'), 'manual listing RPC missing');
assert(migration.includes('SET search_path TO \'\''), 'manual listing RPC search_path not pinned');
assert(migration.includes('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.consignments FROM anon, authenticated'), 'consignment writes not revoked');
assert(migration.includes('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.daily_checkins FROM anon, authenticated'), 'check-in writes not revoked');
assert(!sell.includes("from('consignments').insert"), 'sell page still inserts consignments directly');
assert(sell.includes("rpc('create_manual_consignment'"), 'sell page does not use manual listing RPC');
assert(!profile.includes("from('daily_checkins')\n                .insert"), 'profile still inserts check-ins directly');
assert(profile.includes("rpc('daily_signin'"), 'profile does not use daily_signin RPC');
console.log('CONSIGNMENT_CHECKIN_WRITE_SURFACE_LOCKDOWN_PASS');
