# CR-0104-T Transaction Frontend Path Audit

- Project: Cardrealm Transaction Frontend Path Hardening
- Date: 2026-07-30
- Status: `CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW`

## Audit result

### Canonical Marketplace

`marketplace.html` already creates orders through `create_marketplace_order` with the reviewed parameter names. No direct transaction-state write was found in its purchase path.

### `order.html`

The legacy page contained direct writes for every stage:

- direct `orders` insert plus `consignments` reservation;
- direct paid-state update plus old `escrow_transactions` insert;
- direct cancellation and listing reopen;
- direct shipped-state update;
- direct completed-state update, consignment update, escrow release record and platform fee insert.

All five action functions are now routed to canonical RPCs:

- create: `create_marketplace_order`
- pay: `pay_with_balance`
- cancel: `cancel_order`
- ship: `seller_ship_order`
- confirm receipt: `escrow_release_to_seller`

### `my-orders.html`

The visible payment and receipt actions already called secure RPCs but returned before large blocks of obsolete direct-write code. Those unreachable blocks still represented a regression hazard and were removed. Marketplace and shop cancellation now both call `cancel_order`.

### `order-confirm.html`

This page uses the obsolete `market_listings` order model and directly inserted orders, changed listing status and sent notifications. It cannot safely call the consignment-based canonical create RPC without a verified listing-to-consignment mapping. Its submit action is disabled and redirects to `marketplace.html` rather than creating a parallel order model.

### Related JavaScript and other pages

- `js/trading-flow.js` contains validation/helpers but no transaction table mutation.
- Read-only order, wallet and consignment queries remain allowed.
- Listing publication/editing and admin notification writes are not order/escrow state transitions.

## `cancel_order(UUID)` design

0057 adds the missing canonical cancellation boundary:

- requires an authenticated buyer or seller;
- locks the order and any escrow row;
- idempotently accepts an already-cancelled order;
- only cancels `pending`/`pending_payment` orders;
- rejects paid, shipped, disputed, refund-requested or frozen-escrow orders with `REFUND_REQUIRED`;
- closes still-pending external payment orders;
- restores marketplace consignment/listing availability;
- reuses the existing shop-stock release RPC for shop orders;
- grants execution only to `authenticated`.

It does not modify `create_marketplace_order`, `pay_with_balance` or any 0056 function.

## Deliverables

- `supabase/migrations/0057_cancel_order_rpc.sql`
- `supabase/rollbacks/0057_cancel_order_rpc_rollback.sql`
- `tests/cr0104t_cancel_order_test.sql`
- hardened `order.html`, `my-orders.html`, `order-confirm.html`

## Validation

Static acceptance checks verify that the three hardened pages contain no direct mutations of `orders`, `consignments`, `market_listings`, wallets, escrow tables or platform fees. Existing trading-flow tests are also run.

The transactional SQL validates outsider rejection, buyer cancellation, cancelled order state, active listing restoration and anon privilege denial. It was not run against Beta because deployment is prohibited. Runtime result: `NOT VERIFIED`.

## Boundaries

- AI: unchanged.
- Portfolio: unchanged.
- `create_marketplace_order`: unchanged.
- `pay_with_balance`: unchanged.
- 0056 functions: unchanged.
- No deployment, commit or push performed.

## Review status

`WAITING REVIEW`
