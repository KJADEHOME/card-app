# CR-0104-R Payment Escrow Flow Audit Report

- Project: Cardrealm Payment Escrow Flow Audit
- Date: 2026-07-30
- Status: `FIX AUTHORED / NOT DEPLOYED / WAITING REVIEW`

## Audited flow

The existing repository design is:

`pending order -> pay_with_balance(uuid) -> paid payment_order -> frozen escrow_record -> paid order`

Escrow release/refund remains handled by the existing downstream escrow RPCs. Marketplace order creation is not part of this change.

## Findings

### Critical: anonymous authorization bypass

The 0035 function has default function privileges and no explicit revoke, so PostgreSQL grants execution to `PUBLIC`. Its ownership check is:

`v_order.buyer_id != auth.uid()`

For an unauthenticated call, `auth.uid()` is NULL and the comparison evaluates to NULL. A PL/pgSQL `IF` only enters on TRUE, so the rejection is skipped. Because the function is `SECURITY DEFINER`, an anonymous caller could potentially pay an order using its buyer's wallet.

### High: order payment is not serialized

The order is read without `FOR UPDATE`. Concurrent calls can both observe `pending`. The unique constraint on `escrow_records.order_id` normally rolls back the second transaction, preventing a durable double debit, but the caller receives a database constraint error and correctness relies on a late constraint rather than the order state gate.

### Medium: escrow is not linked to payment_order

0035 inserts a `payment_orders` row but does not capture its ID. The subsequent escrow insert leaves `payment_order_id` NULL, weakening the audit chain between payment and held funds.

### Payment failure behavior

- Insufficient balance returns before writes: safe.
- Errors after a wallet update occur inside one PostgreSQL function call/transaction and roll back atomically: safe.
- The original function does not reject zero/negative order totals: unsafe for malformed or legacy pending orders.
- A different authenticated user is rejected by the existing comparison: safe when `auth.uid()` is non-NULL.

## Proposed repair

Migration `0055_pay_with_balance_hardening.sql` changes only `pay_with_balance(uuid)`:

- requires a non-NULL authenticated actor;
- uses `IS DISTINCT FROM` for NULL-safe ownership enforcement;
- locks the order row before checking payable status;
- validates buyer/seller and positive total amount;
- retains the wallet row lock and adds a guarded debit;
- captures `payment_orders.id` and writes it to `escrow_records.payment_order_id`;
- returns stable business error codes for duplicate, failed and unauthorized attempts;
- revokes `PUBLIC` and `anon`, granting EXECUTE only to `authenticated`.

It does not modify marketplace order creation, payment tables, escrow tables, RLS, AI, Portfolio or any other RPC.

## Deliverables

- `supabase/migrations/0055_pay_with_balance_hardening.sql`
- `supabase/rollbacks/0055_pay_with_balance_hardening_rollback.sql`
- `tests/cr0104r_payment_escrow_test.sql`

The rollback restores the repository 0035 behavior and its original broad PUBLIC execution privilege. Existing financial data is never deleted. Reintroducing the old privilege and concurrency behavior is a known rollback risk.

## Validation SQL coverage

- anon has no EXECUTE privilege;
- non-buyer cannot pay another user's order;
- insufficient balance preserves pending state and creates no payment record;
- valid buyer payment updates the order to paid;
- exactly one linked paid payment order and frozen escrow record are created;
- buyer/seller/order relationships and wallet balance/frozen balance agree;
- sequential duplicate payment returns `ORDER_NOT_PAYABLE` without a second debit.

The test runs inside a transaction and ends with `ROLLBACK`. It has not been run against Beta because this task prohibits deployment. Runtime status: `NOT VERIFIED`.

## Boundaries

- AI: unchanged.
- Portfolio: unchanged.
- `create_marketplace_order`: unchanged.
- No deployment, commit or push performed.

## Review status

`WAITING REVIEW`
