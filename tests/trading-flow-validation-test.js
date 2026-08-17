const assert=require('assert'),fs=require('fs'),flow=require('../js/trading-flow');
assert.deepStrictEqual(flow.calculateCommission(100,8),{orderAmount:100,commissionRate:8,platformRevenue:8,sellerRevenue:92});
assert(flow.canTransition('pending','paid')); assert(flow.canTransition('paid','shipped')); assert(flow.canTransition('shipped','completed')); assert(!flow.canTransition('pending','completed'));
const market=fs.readFileSync('marketplace.html','utf8'),orders=fs.readFileSync('my-orders.html','utf8'),migration=fs.readFileSync('supabase/migrations/2024010100000045_marketplace_transaction_gate.sql','utf8');
assert(market.includes("db.rpc('create_marketplace_order'")); assert(orders.includes("db.rpc('pay_with_balance'")); assert(orders.includes("db.rpc('escrow_release_to_seller'"));
assert(migration.includes('auth.uid()')); assert(migration.includes('FOR UPDATE')); assert(migration.includes('DROP POLICY IF EXISTS "Buyers and sellers update orders"')); assert(migration.includes('DROP POLICY IF EXISTS "Users own wallet"')); assert(migration.includes('REVOKE ALL ON FUNCTION public.purchase_consignment_safe')); assert(migration.includes("status='reserved'")); assert(migration.includes("'pending'"));
assert(migration.includes("key='platform_fee_rate'"));
console.log('Trading flow validation tests passed');
