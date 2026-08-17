# CR-0104-K Portfolio Generation Diagnosis Report

Date: 2026-07-30
Scope: Read-only repository and observed Beta-state diagnosis
Status: **DIAGNOSIS COMPLETE**

## Executive conclusion

`user_collections` rows do not automatically generate `portfolio_items` because there is no trigger, frontend call, Edge Function call, or scheduled task connecting the two stages.

The repository defines `sync_collections_to_portfolio(UUID)` as an explicit migration/synchronization function. Migration 0021 even instructs an operator to run it after deployment. It is not invoked by `complete_card_entry`, the AI frontend, or `ai-scan`.

Once a `portfolio_items` row exists, `trg_portfolio_auto_refresh` is designed to refresh `user_portfolio`. Because the first portfolio row is never created, the downstream aggregate trigger never fires.

Primary failure classification: **A + B + D**.

- A: collection-to-portfolio trigger is missing.
- B: neither Edge Function nor the save RPC invokes portfolio synchronization.
- D: no asynchronous job/worker supplies the missing synchronization.
- C: current saved fields are sufficient for the existing sync function and are not the primary blocker.

## 1. Database structure

### `user_collections`

Defined as the card-ownership source table.

Relevant fields include:

- `id` primary key
- `user_id` FK to `auth.users(id)` with cascade delete
- optional external `card_id`
- `card_name`, `series`, `rarity`, `card_image`
- `purchase_price`, `current_price`, `quantity`

Its checked-in triggers cover timestamp maintenance and platform-stock marking. No checked-in trigger inserts or upserts `portfolio_items` after a collection INSERT.

### `portfolio_items`

Defined by migration 0021.

- `user_id` is an FK to `auth.users(id)`.
- `collection_id` is a UUID association column, but the checked-in definition does **not** declare an FK to `user_collections(id)`.
- Uniqueness is based on `(user_id, card_name, series, rarity)`.
- Valuation fields are `avg_buy_price`, `total_cost`, `current_price`, `profit_loss`, and `profit_percent`.

`trg_market_to_portfolio` updates prices of portfolio rows that already exist. It does not create missing holdings.

### `user_portfolio`

Defined as the aggregate table.

- `user_id` is unique and references `auth.users(id)`.
- It stores total value, total cost, profit, profit percentage and card/quantity counts.
- `trg_portfolio_auto_refresh` runs after INSERT/UPDATE/DELETE on `portfolio_items` and calls `refresh_user_portfolio(user_id)`.

The aggregate layer therefore depends on a preceding `portfolio_items` write.

## 2. Functions, triggers and RPCs

| Object | Source | Purpose | Creates first portfolio row? |
|---|---|---|---|
| `complete_card_entry(...)` | 0020 | Writes collection, price, scan history/log and points data | No |
| `sync_collections_to_portfolio(UUID)` | 0021 | Explicitly copies missing collections into portfolio items | Yes, only when called |
| `sync_market_to_portfolio()` | 0021/0026 | Updates valuations for existing portfolio rows | No |
| `trg_market_to_portfolio` | 0021 | Runs after market price update | No |
| `refresh_user_portfolio(UUID)` | 0021/0026 | Aggregates portfolio items into user portfolio | No |
| `trg_portfolio_auto_refresh` | 0021 | Refreshes aggregate after portfolio-item changes | No; downstream only |
| `refresh_all_portfolios()` | 0021 | Refreshes aggregates for users already present in portfolio items | No |

Migration 0021 ends with operational notices instructing manual execution of:

1. `seed_card_market('CN')`
2. `sync_collections_to_portfolio()`
3. `refresh_all_portfolios()`

This confirms the original implementation treated collection backfill/synchronization as an explicit operational step rather than an automatic collection-write lifecycle.

## 3. Application and AI flow scan

The successful card path is:

1. Frontend calls `ai-scan`.
2. Frontend calls `complete_card_entry`.
3. `complete_card_entry` inserts `user_collections` and related scan/price records.
4. Function returns success and collection ID.

No checked-in frontend call to `sync_collections_to_portfolio` was found. No direct `portfolio_items` insert was found in the AI save path.

The `ai-scan` Edge Function performs authentication, image validation, Gemini classification, caching, cost logging and risk evaluation. It does not create collection or portfolio records and does not call the portfolio sync function.

## 4. Portfolio field dependencies

| Candidate dependency | Required by existing sync? | Assessment |
|---|---|---|
| `card_id` | No | The sync uses collection ID plus name/series/rarity. Missing external card ID does not block insertion. |
| `market_price` | No direct requirement | Sync left-joins `card_market`; it falls back to `user_collections.current_price`, then zero. |
| `rarity` | Used for market matching and uniqueness | Missing value is normalized to `N`; CR-0104-J saved `N`, so it is not the current blocker. |
| valuation | Computed during sync | Current price, purchase price and quantity are sufficient to calculate cost/profit values. |
| `collection_id` FK | Not present | The UUID is copied for association and duplicate prevention, but database referential integrity is absent. |

The CR-0104-J Black Lotus collection contained card name, series, rarity, current/purchase price and quantity-compatible defaults. Those fields are sufficient for the checked-in sync query.

## 5. Failure-position assessment

### A. Database trigger missing — CONFIRMED

No trigger connects `user_collections` INSERT to portfolio creation. The existing collection trigger is unrelated, and the existing portfolio trigger only runs after a portfolio row already exists.

### B. Edge Function/save path not calling synchronization — CONFIRMED

Neither `ai-scan` nor the frontend calls the synchronization function. `complete_card_entry` also ends without calling it.

### C. Insufficient fields — NOT PRIMARY

The existing sync function can create a portfolio row from the fields already saved in CR-0104-J. Market data is optional because current-price/zero fallbacks exist.

Data-quality weaknesses remain:

- `series` currently carries game/franchise rather than edition.
- `rarity` is fixed to `N` by ai-scan compatibility output.
- `collection_id` lacks an FK.

These affect valuation/matching quality but do not explain zero generated rows.

### D. Asynchronous task missing — CONFIRMED

No frontend scheduler, Edge invocation, queue consumer, cron job or worker was found that calls `sync_collections_to_portfolio` after collection creation.

## 6. Runtime evidence

CR-0104-J created and read back a valid AI_SCAN collection:

- collection ID: `c07cb5f1-c5d5-4af8-b593-5eed65f66d9e`
- card: Black Lotus
- collection query: one row
- portfolio query: HTTP 200, zero rows

This behavior matches the checked-in control flow exactly: collection persistence succeeds, but no portfolio-generation action follows it.

Remote system-catalog access was not available, so trigger/function presence in the live catalog was not independently enumerated. However, the observed absence of a portfolio row proves that no effective automatic collection-to-portfolio mechanism handled the test record.

## 7. Risk assessment

| Finding | Severity |
|---|---:|
| Core collection-to-asset lifecycle has no automatic invocation | P1 |
| `user_portfolio` remains absent because upstream item is absent | P1 |
| Manual sync function can drift indefinitely if not scheduled/called | P1 |
| `collection_id` lacks database FK integrity | P2 |
| Game/series and fixed rarity reduce market-price match quality | P2 |

## 8. Repair options for a future authorized task

No repair was performed. The narrow options are:

1. Extend the trusted save transaction to invoke the existing sync/insert logic for the newly created collection.
2. Add a narrowly scoped `user_collections AFTER INSERT` trigger that creates the portfolio item.
3. Add a reliable asynchronous worker with idempotent retries and monitoring.

Any repair should preserve one atomic ownership record, enforce a real FK on `collection_id` in a separately reviewed schema task, and keep `trg_portfolio_auto_refresh` as the downstream aggregate mechanism.

## Boundaries

No code, database, trigger, RPC, migration, Edge Function or data was modified. No write-capable RPC was invoked. No commit or push was performed.
