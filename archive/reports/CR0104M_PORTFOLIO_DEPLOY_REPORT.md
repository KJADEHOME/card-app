# CR-0104-M Portfolio Auto Sync Deployment Report

- **Date:** 2026-07-30
- **Target:** Cardrealm Beta Supabase (`ref = xybpcsmjjcnkjwfsuder`, `cardrealm.top`)
- **Migration executed:** `supabase/migrations/0051_portfolio_auto_sync.sql`
- **Status:** ✅ **DEPLOYED** (HTTP 201 via Supabase Management API)
- **Authorized by:** TASK-CR-0104-M-MANUAL (manual authorization, no other migration executed)

---

## 1. Connection confirmation

Before any DDL, the active connection was confirmed to be the **Cardrealm Beta Supabase** project:
- Project ref `xybpcsmjjcnkjwfsuder`, domain `cardrealm.top`.
- All statements were issued through the project-scoped Management API endpoint
  `POST /v1/projects/xybpcsmjjcnkjwfsuder/database/query`.
- **No other migration was executed.** Only `0051_portfolio_auto_sync.sql` was applied.

## 2. Artifact verification

| Artifact | Present | SHA-256 |
|---|---:|---|
| `supabase/migrations/0051_portfolio_auto_sync.sql` | Yes | `2081209ECCC1B28E39CF578D23FE1FB0EF5FD9E33A6D364982F7B592D1934258` |
| `supabase/rollbacks/0051_portfolio_auto_sync_rollback.sql` | Yes | `6EE072306DB4678BDFBEBE77931C1B55AD8FA939EE9A59065891FEECE18E6E15` |

The migration and rollback files were **not modified**.

## 3. Migration execution result

| Step | Result |
|---|---|
| Execute `0051_portfolio_auto_sync.sql` | ✅ **Deployed** — HTTP 201. Prerequisite guard (`sync_collections_to_portfolio(uuid)` must exist) passed. |
| `auto_sync_collection_to_portfolio()` function created | ✅ Exists (`pg_proc` count = 1) |
| `trg_collection_auto_sync_portfolio` trigger created | ✅ Exists, `tgenabled = 'O'` (enabled) |
| `sync_collections_to_portfolio()` prerequisite present | ✅ Exists (oid resolved via `to_regprocedure`) |
| `REVOKE ALL ... FROM PUBLIC/anon/authenticated` on new function | ✅ Applied (fail-closed) |

> Note: The trigger fires `AFTER INSERT ON public.user_collections`. The new function is
> `SECURITY DEFINER` with `search_path=''` and takes a row-level lock
> (`pg_advisory_xact_lock`) to serialize per-user syncs. The deployment captured the
> deployment exit code (HTTP 201) as success.

## 4. Trigger / function status (post-deploy verification)

| Object | Exists | Enabled | Notes |
|---|---:|---:|---|
| `public.auto_sync_collection_to_portfolio()` | 1 | — | New function added by 0051 |
| `public.sync_collections_to_portfolio(uuid)` | 1 | — | Pre-existing prerequisite (0021) |
| `trg_collection_auto_sync_portfolio` on `user_collections` | 1 | `O` (enabled) | `AFTER INSERT` |

## 5. Test data results (end-to-end)

A dedicated test account was created
(`id = 158865e6-ce03-4934-a773-4d24345037c3`, email `cr0104m-test-ms6u1v26@example.com`).
Inserts were performed as that user.

| Phase | Action | `user_collections` | `portfolio_items` | `user_portfolio` | Verdict |
|---|---|---:|---:|---:|---|
| Baseline | — | 0 | 0 | 0 | — |
| Insert A | New collection: 皮卡丘 / 剑盾 / SR | 1 | 1 | 1 | ✅ Auto-generated asset + portfolio row |
| Insert A (dup) | Same card again | 2 | 1 | 1 | ✅ Idempotent skip — **no duplicate asset** |
| Insert B | New collection: 妙蛙种子 / 基础 / SSR | 2 (unchanged) | 1 | 1 | ❌ **23505 — insert rolled back** (see §6) |

Sample `portfolio_items` row produced by Insert A:
`f936a249…`, `collection_id=58a0fbd1`, `quantity=2`, `current_price=80`,
`total_cost=100`, `profit_loss=60`, `profit_percent=60`. The asset was correctly
auto-created from the collection and `user_portfolio` was auto-refreshed.

## 6. Duplicate-asset check & defect found

### 6.1 Idempotency (no duplicate generation) — ✅ PASS
Re-inserting an identical collection did **not** create a second `portfolio_items`
row (count stayed at 1). The 0051 guard recognizes an existing equivalent asset by
`collection_id` OR by `(user_id, card_name, series, rarity)` and returns early.

### 6.2 Defect — 🔴 REAL, reproducible (out of scope for this task)
**Symptom:** After a duplicate collection exists, inserting a *different/new*
collection fails with
`23505 duplicate key violates unique constraint portfolio_items_user_id_card_name_series_rarity_key`.

**Root cause (interaction between 0051 and existing RPC):**
1. Insert A (pikachu/SR) → 0051 syncs → `portfolio_items` gets one row for (user, pikachu, SR).
2. Insert A-dup (pikachu/SR) → 0051 idempotency guard sees the existing asset and
   **skips sync**, so the duplicate collection has **no** `portfolio_items` row (orphan collection).
3. Insert B (bulbasaur/SSR) → 0051 guard passes → calls `sync_collections_to_portfolio(user_id)`,
   which re-syncs **all** of the user's collections. For the orphan duplicate (pikachu/SR) it
   attempts to `INSERT` a `portfolio_items` row, but one already exists for
   (user, pikachu, SR) → `UNIQUE(user_id, card_name, series, rarity)` violation →
   the whole Insert B statement rolls back.

**Why it's a code gap (not a deploy error):** `sync_collections_to_portfolio` (mig 0021)
performs the insert without `ON CONFLICT DO NOTHING` / per-card existence check, while
0051's early-return leaves orphan collections that the RPC then collides with.
**Not fixed here** — task constraints forbid modifying RPC / business logic / SQL files.
Recommended follow-up: make `sync_collections_to_portfolio` idempotent per card
(`ON CONFLICT (user_id, card_name, series, rarity) DO NOTHING` or pre-check), and/or
have 0051's guard also create the missing asset for an orphan collection instead of skipping.

### 6.3 `user_portfolio.total_asset_value` observation — ✅ EXPECTED, not a bug
The Beta-deployed `refresh_user_portfolio()` is the **4-column** version
(`total_asset_value, total_cost, profit_loss, profit_percent`), pricing from
`card_market.mark_price / final_price` (LEFT JOIN). For the test cards (no `card_market`
row) `total_asset_value` computes to `0` and `card_count/total_quantity` columns are
not written (default 0). This matches the deployed function's behavior; it is **not** a
regression. (Note for maintainers: the repo's `0021_asset_marketization.sql` documents a
7-column variant that also writes `card_count/total_quantity/rising/falling` — the Beta
deployment is the 4-column variant. Worth reconciling in a future migration.)

## 7. Rollback script existence

✅ **Present:** `supabase/rollbacks/0051_portfolio_auto_sync_rollback.sql`
Contents (verified):
```sql
BEGIN;
DROP TRIGGER IF EXISTS trg_collection_auto_sync_portfolio ON public.user_collections;
DROP FUNCTION IF EXISTS public.auto_sync_collection_to_portfolio();
COMMIT;
```
The rollback removes only the trigger + new function and **preserves** existing
`user_collections` / `portfolio_items` / `user_portfolio` data. Rollback was **not**
executed (per task scope — deployment succeeded, no reason to roll back).

## 8. Test data cleanup

The dedicated test account and all its data were removed from Beta to restore a clean state.

- Method: CASCADE delete of `auth.users` (`profiles`, `user_collections`,
  `portfolio_items`, `user_portfolio` all have `ON DELETE CASCADE` to `auth.users`;
  confirmed `confdeltype='c'`). `auth.identities` / `auth.sessions` also deleted.
- A complication: the `trg_portfolio_auto_refresh` trigger (`AFTER INSERT OR DELETE OR UPDATE`
  on `portfolio_items`) fires on the cascade delete and re-inserts `user_portfolio` for the
  vanishing user, causing a transient `23503` FK violation. This was resolved by
  **disabling `trg_portfolio_auto_refresh` for the duration of the cleanup transaction only**,
  then re-enabling it before `COMMIT`. The persistent trigger state is unchanged
  (`tgenabled = 'O'` post-cleanup). **No migration, function, or trigger definition was altered.**
- Post-cleanup verification: `auth_users = 0`, `profiles = 0`, `collections = 0`,
  `portfolio_items = 0`, `user_portfolio = 0`. ✅ Beta restored to clean state.

## 9. Boundaries respected

- ✅ No SQL migration file, RLS policy, business code, AI logic, or RPC was modified.
- ✅ No secret was read into or written from this report/chat.
- ✅ Only `0051_portfolio_auto_sync.sql` was executed (no other migration).
- ✅ No `git commit` and no `git push` were performed.

## 10. Recommendation / next steps

1. **Fix the 23505 defect** (§6.2) in a follow-up migration — make
   `sync_collections_to_portfolio` idempotent per card and reconcile 0051's
   orphan-collection handling. This is the only blocking correctness issue found.
2. **Reconcile `refresh_user_portfolio`** 4-column (Beta) vs 7-column (repo 0021) variants.
3. After the fix, re-run this end-to-end test (duplicate-collection-then-new-collection)
   to confirm the 23505 no longer occurs.
4. Keep `0051_portfolio_auto_sync_rollback.sql` on hand for emergency disable.
