# CR-0104-L Portfolio Auto Sync Report

Date: 2026-07-30
Status: **CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW**

## Implementation

Added `supabase/migrations/0051_portfolio_auto_sync.sql`.

The migration creates:

- `public.auto_sync_collection_to_portfolio()` as a SECURITY DEFINER trigger wrapper with an empty fixed search path.
- `trg_collection_auto_sync_portfolio` as an AFTER INSERT trigger on `public.user_collections`.

The wrapper reuses the existing `public.sync_collections_to_portfolio(UUID)` function. The existing portfolio calculation, market-price fallback and `portfolio_items -> user_portfolio` refresh trigger remain unchanged.

## Idempotency and safety

- Acquires a transaction-level advisory lock per user before checking/invoking synchronization.
- Skips an existing `collection_id` association.
- Skips an existing equivalent `(user_id, card_name, series, rarity)` asset.
- Never updates an existing collection or portfolio asset.
- Fails the collection transaction closed if synchronization returns without producing an asset or equivalent existing holding.
- Revokes direct trigger-function execution from PUBLIC, anon and authenticated.

## Validation script

Added `tests/cr0104l_portfolio_auto_sync_test.sql`.

The transactional staging test validates:

1. One AI-style collection insert creates exactly one portfolio item.
2. The existing portfolio auto-refresh trigger creates exactly one user portfolio aggregate.
3. A second equivalent collection does not create another portfolio item.
4. The duplicate insert does not overwrite the existing asset valuation.
5. All fixtures are rolled back.

The SQL test was not executed because this task does not authorize deployment or database modification.

## Rollback

Added `supabase/rollbacks/0051_portfolio_auto_sync_rollback.sql`.

Rollback removes only:

- `trg_collection_auto_sync_portfolio`
- `auto_sync_collection_to_portfolio()`

Existing collection, portfolio-item and aggregate data is intentionally preserved.

## Boundaries

No AI/Gemini logic, payment flow, trading RPC, existing collection data or production database was modified. Migration 0051 was not deployed. No commit or push was performed.
