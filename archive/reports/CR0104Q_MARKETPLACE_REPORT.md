# CR-0104-Q Marketplace Transaction Repair Report

- Project: Cardrealm Marketplace Transaction Repair
- Date: 2026-07-30
- Status: `CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW`

## Audit conclusion

The real break is RPC deployment drift, not a frontend parameter mismatch:

- Frontend calls `create_marketplace_order` with `p_consignment_id` and `p_idempotency_key`.
- Repository migration 0045 defines the same function name and parameter names.
- The authenticated Beta probe returned HTTP 404 / `PGRST202`, specifically reporting that `public.create_marketplace_order(p_consignment_id, p_idempotency_key)` was absent from the PostgREST schema cache.
- 0045 was not part of the confirmed Beta deployment set. Marketplace browsing uses `secondary_market_list` and remains independently reachable.

Therefore the minimal repair is to restore only the missing RPC. Re-running all of 0045 would also change wallet/order policies, add a cancellation RPC and revoke legacy purchase functions; those changes exceed this task and were intentionally excluded.

## Restored design

The migration preserves the existing transaction boundary:

1. Lock one active consignment.
2. Reject unauthenticated buyers, self-purchase and invalid/unavailable listings.
3. Create one `pending` order with the authenticated user as buyer and listing owner as seller.
4. Change the listing from `active` to `reserved` in the same database transaction.
5. Return the order identifier and amounts to the frontend.
6. Do not create escrow or move funds during order creation. The existing payment RPC creates `escrow_records` and changes the order to `paid` after successful payment.

An idempotency-key replay returns the original order. The function uses `SECURITY DEFINER`, an empty search path, and grants execution only to `authenticated`.

## Deliverables

- `supabase/migrations/0054_marketplace_order_rpc_restore.sql`
- `supabase/rollbacks/0054_marketplace_order_rpc_restore_rollback.sql`
- `tests/cr0104q_marketplace_order_test.sql`

The migration fails closed if the RPC already exists or if required marketplace/order/escrow objects are absent. This makes rollback safe: because 0054 only applies when the function is absent, rollback only drops the function and does not delete orders, listings or escrow/payment data.

## Validation coverage

| Case | Check | Expected |
|---|---|---|
| A | Buyer browses active listing | One active fixture listing is visible |
| B | Buyer invokes RPC | One pending order is created; idempotent replay returns it |
| C | Order state | Order is pending, listing is reserved, escrow count is zero before payment |
| D | Relationships | buyer_id, seller_id and consignment_id match the fixture |

The SQL test runs inside a transaction and ends with `ROLLBACK`. It was not executed against Beta because deployment is prohibited in this task. Runtime result: `NOT VERIFIED`.

## Boundaries

- AI: unchanged.
- Portfolio: unchanged.
- Payment functions, tables and policies: unchanged.
- Existing Marketplace RPCs: unchanged.
- No deployment, commit or push performed.

## Review status

`WAITING REVIEW`
