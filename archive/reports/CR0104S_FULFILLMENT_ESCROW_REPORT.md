# CR-0104-S Fulfillment & Escrow Release Audit Report

- Project: Cardrealm Order Fulfillment & Escrow Release Audit
- Date: 2026-07-30
- Status: `FIX AUTHORED / NOT DEPLOYED / WAITING REVIEW`

## State-machine audit

Expected marketplace flow:

`pending -> paid -> shipped -> completed`

Financial lifecycle:

`payment paid -> escrow frozen -> escrow released -> seller wallet credited + platform fee recorded`

Refund lifecycle:

`paid/shipped/refund_requested/disputed + frozen escrow -> refunded order + refunded escrow + buyer funds restored`

Timeout lifecycle:

`shipped beyond auto_confirm_days + frozen escrow -> completed order + released escrow(auto_confirmed) + seller settlement`

## Findings

1. `seller_ship_order`, `escrow_release_to_seller` and `escrow_refund_to_buyer` inherit broad PUBLIC execution. Their `!= auth.uid()` patterns are NULL-unsafe; anonymous calls may bypass the intended party check.
2. `escrow_auto_confirm()` has no caller gate and is PUBLIC-executable. Any client can trigger the batch job.
3. Shipment does not require a frozen escrow record, allowing a paid-but-unfunded order to enter fulfillment if upstream data drift exists.
4. Order rows are not locked during shipment/release/refund. Settlement relies primarily on the escrow row lock and late state checks.
5. Seller earnings are credited, but normal and timeout settlement do not insert a `platform_fees` transaction record. The fee is deducted yet commission accounting is incomplete.
6. Escrow release and timeout completion do not consistently change the consignment from `reserved` to `sold`.
7. Refund restores buyer funds and marks escrow/order refunded, but its anonymous/service-role distinction is unsafe and it does not consistently reopen a reserved listing.
8. The primary `my-orders.html` receipt action calls `escrow_release_to_seller`, which is the correct trusted path. Legacy `order.html` still contains direct order updates and inserts into the older `escrow_transactions` table. That is a client-side bypass and must not be treated as authoritative settlement.
9. Pending-order cancellation remains inconsistent: repository 0045 defines `cancel_marketplace_order`, but Q intentionally restored only order creation; Beta availability of cancellation is not verified. Some clients still perform direct cancellation updates.

## Proposed 0056 repair

Migration `0056_fulfillment_escrow_hardening.sql` changes only fulfillment/settlement functions:

- authentication and NULL-safe party checks;
- order and escrow row locks;
- frozen-escrow prerequisite before shipment;
- guarded buyer frozen-balance release;
- atomic seller wallet credit and income update;
- one platform commission record per settled order;
- consignment transitions to `sold` on completion;
- refund reopens a still-reserved consignment;
- timeout execution restricted to `service_role` and uses `SKIP LOCKED`;
- function EXECUTE privileges reduced to the required roles.

It does not modify `create_marketplace_order()` or `pay_with_balance()`.

## Deliverables

- `supabase/migrations/0056_fulfillment_escrow_hardening.sql`
- `supabase/rollbacks/0056_fulfillment_escrow_hardening_rollback.sql`
- `tests/cr0104s_fulfillment_escrow_test.sql`

The rollback restores repository 0018/0035 behavior and broad historical grants. It does not delete data; rolling back knowingly reintroduces the audit findings above.

## Verification coverage

The transactional SQL test covers:

- seller-only `paid -> shipped` transition with frozen escrow;
- buyer receipt confirmation;
- `shipped -> completed` and `frozen -> released`;
- buyer frozen balance reduction;
- seller balance and total income credit;
- exactly one platform commission record;
- consignment `reserved -> sold`;
- restricted anon and timeout privileges;
- final `ROLLBACK` of fixtures.

Refund and timeout branches are statically covered by definition/grant checks but require isolated deployed-database execution before approval. Runtime status: `NOT VERIFIED`.

## Remaining client issue

`order.html` contains legacy direct-write fulfillment code. 0056 makes the canonical database RPC path correct, but this task did not authorize frontend modification. The legacy page should be separately routed to `seller_ship_order` and `escrow_release_to_seller`, and direct order/escrow writes should be removed before declaring the full UI flow closed.

## Boundaries

- AI: unchanged.
- Portfolio: unchanged.
- `create_marketplace_order`: unchanged.
- `pay_with_balance`: unchanged.
- No deployment, commit or push performed.

## Review status

`WAITING REVIEW`
