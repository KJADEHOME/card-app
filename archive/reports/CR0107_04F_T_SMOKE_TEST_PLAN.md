# CR-0107 04F-T Beta Smoke Test Plan

**Status:** 📋 PLAN ONLY — WAITING CEO REVIEW (NO execution performed)
**Date:** 2026-08-05 14:07 (GMT+8)
**Project:** `D:\codex\cardrealm\card-app` (branch `release-beta-preparation`)
**Prerequisites:** CR-0107 migration reconciliation complete — `68 Local = 68 Remote` (04F-S).

---

## 0. Scope & Guardrails

| Dimension | Rule |
|-----------|------|
| Goal | Verify 3 areas post-reconciliation on **Beta** (`xybpcsmjjcnkjwfsuder`): (1) collection→portfolio quantity sync, (2) RLS owner-scoped isolation, (3) key RPCs. |
| Execution | **NONE in this task.** This document is a plan only. |
| Data safety | **Do NOT touch production data.** Use dedicated Beta test accounts + ephemeral test rows tagged `[SMOKE-TEST]`. All inserts are deleted in cleanup. |
| Forbidden (per brief) | ❌ `git push` ❌ `supabase db push` ❌ `migration repair` |
| Deployment state | Already deployed (04F-S). This is verification only. |

**Run model (for when executed later):** Setup/cleanup via Dashboard SQL Editor **as `service_role`** (bypasses RLS); RLS-behavior assertions via **authenticated** sessions (test-user JWT) using the client lib or `supabase db query` with a user token.

---

## 1. Test Fixtures & Accounts

### 1.1 Dedicated Beta test accounts (create if absent)
- `smoke_a@cardrealm.top` (uuid `~ua~`) — owner of data in tests
- `smoke_b@cardrealm.top` (uuid `~ub~`) — second owner
- `smoke_c@cardrealm.top` (uuid `~uc~`) — isolation observer (should see nothing of A/B)

> Use real signup or seeded non-privileged accounts. **Never** reuse production user UUIDs.

### 1.2 Shared identity tuple (from `20260802113000`, line 27–28)
Portfolio row uniqueness key:
```
(user_id, card_name, series, rarity, product_code, region, edition, packaging_type)
```
COALESCE defaults (must match when asserting): `series=''`, `rarity='N'`, `product_code=''`, `region='UNKNOWN'`, `edition='Unknown'`, `packaging_type='card'`.

### 1.3 Test-data marker
All test `user_collections.card_name` / `portfolio_items.card_name` prefixed `[SMOKE-TEST]` for easy `DELETE ... WHERE card_name LIKE '[SMOKE-TEST]%'`.

---

## 2. Area 1 — `auto_sync_collection_to_portfolio()` (collection → portfolio quantity sync)

Source: `20260802113000` lines 90–134. Trigger `trg_collection_auto_sync_portfolio` fires
**AFTER INSERT OR UPDATE OF (quantity, purchase_price, current_price, product_code, region, edition, packaging_type)**.

### TC-1.1 Insert creates portfolio row with summed quantity
- **Given** user A has 0 portfolio rows for card `[SMOKE-TEST] Blue-Eyes`.
- **When** (as A) `INSERT INTO user_collections (user_id, card_name, quantity) VALUES (~ua~, '[SMOKE-TEST] Blue-Eyes', 3);`
- **Then** `SELECT quantity FROM portfolio_items WHERE user_id=~ua~ AND card_name='[SMOKE-TEST] Blue-Eyes' AND series='' AND rarity='N'` → **3**.
- **Assert** exactly 1 portfolio row (identity_key unique enforces no dup).

### TC-1.2 Second collection with same identity → quantity SUMs, no duplicate
- **When** (as A) insert another row same identity tuple, `quantity=2`.
- **Then** portfolio quantity for that identity → **5**; COUNT of portfolio rows for identity → **1**.

### TC-1.3 Update quantity → portfolio recomputes
- **When** (as A) `UPDATE user_collections SET quantity=10 WHERE id=<row1>` (fires trigger).
- **Then** portfolio quantity = `10 + 2` = **12**.

### TC-1.4 Identity-column change → old row deleted, new row created
- **When** (as A) `UPDATE user_collections SET region='JP' WHERE id=<row1>` (region is in trigger column list + identity key).
- **Then**
  - Old identity (`region='UNKNOWN'`) portfolio row → **deleted** (no other collection shares it).
  - New identity (`region='JP'`) portfolio row → **created**, quantity = `10 (row1) + 2 (row2)` = **12** (row2 stays UNKNOWN but row1 now JP → only row1 contributed to JP bucket... verify: row1=10 JP, row2=2 UNKNOWN → JP portfolio = 10).
  - **Assert** no exception raised; sync self-healed.

### TC-1.5 Guard self-heal (negative drift)
- **Given** manually (as `service_role`) `UPDATE portfolio_items SET quantity=999 WHERE user_id=~ua~ AND card_name='[SMOKE-TEST] Blue-Eyes' AND region='JP';` (simulate drift).
- **When** (as A) `UPDATE user_collections SET current_price=current_price WHERE id=<row1>;` — note: `current_price` IS in trigger column list, so a no-op value change still fires.
- **Then** portfolio quantity for JP identity reverts to correct computed value (**10**), not 999. Confirms `sync_collections_to_portfolio()` full recompute overrides drift.

### TC-1.6 Complete-card entry wrapper
- **When** (as A) `SELECT complete_card_entry_with_quantity(~ua~, '[SMOKE-TEST] Dark-Magician', '', 'R', NULL, 0, 0, 'other', 'AI_SCAN', 'camera', NULL, NULL, NULL, 0, '[]', NULL, false, 4, '', 'UNKNOWN', 'Unknown', false, 'card');`
- **Then** returns `success=true`; a new `[SMOKE-TEST] Dark-Magician` portfolio row exists with quantity **4**; calling with `p_user_id` ≠ `auth.uid()` raises `42501` (owner-check at line 151).

---

## 3. Area 2 — RLS owner-scoped restore (user isolation)

Source: `20260804230000` (sms_codes P0, messages P1, favorites P1). All three tables `ENABLE RLS`.

### TC-2.1 `sms_codes` — default-deny for anon/authenticated
- **Given** (as `service_role`) insert 1 test row into `sms_codes` tagged `[SMOKE-TEST]`.
- **When** (as authenticated A) `SELECT * FROM sms_codes;`
- **Then** → **0 rows** (RLS denies; only `service_role` policy exists).
- **When** (as `anon`, no token) `SELECT * FROM sms_codes;` → **0 rows**.

### TC-2.2 `messages` — sender/receiver scope
- **Given** (as `service_role`) insert message `sender=~ua~, receiver=~ub~`, body `[SMOKE-TEST]`.
- **When** (as A) `SELECT * FROM messages WHERE body LIKE '[SMOKE-TEST]%';` → **1 row** (A is sender).
- **When** (as C) same query → **0 rows** (C neither sender nor receiver).
- **When** (as A) `INSERT INTO messages (sender_id, receiver_id, body) VALUES (~uc~, ~ub~, '[SMOKE-TEST] x');` → **blocked** (WITH CHECK requires `auth.uid()=sender_id`).

### TC-2.3 `favorites` — owner scope
- **Given** (as `service_role`) insert favorite `user_id=~ua~`, `card_name='[SMOKE-TEST] fav'`.
- **When** (as A) `SELECT * FROM favorites WHERE card_name LIKE '[SMOKE-TEST]%';` → **1 row**.
- **When** (as C) same → **0 rows**.
- **When** (as C) `INSERT INTO favorites (user_id, card_name) VALUES (~ua~, '[SMOKE-TEST] fav2');` → **blocked** (WITH CHECK `auth.uid()=user_id`).

---

## 4. Area 3 — Key RPCs

### TC-3.1 `create_sealed_product_order` (from authoritative `0034`)
- **When** (as A, authenticated) call `create_sealed_product_order(<valid params>)` with `p_user_id=~ua~`.
- **Then** a new order row exists with `user_id=~ua~`; calling with `p_user_id=~ub~` while authenticated as A → **rejected** (owner-context enforced inside RPC).
- **Assert** no cross-user order creation; order appears under A's `my-orders` view.

### TC-3.2 Marketplace read surface (`secondary_market_list` view)
- **Given** (as `service_role`) insert 1 public listing tagged `[SMOKE-TEST]`.
- **When** (as `anon`) `SELECT * FROM secondary_market_list WHERE ... '[SMOKE-TEST]';` → **1 row** (public read surface intact).
- **When** (as A) same → **1 row**.
- **Assert** `security_invoker=true` (defined in 04F drift D4) → underlying table RLS respected; anon **cannot** `INSERT/UPDATE/DELETE` the base consignments table.
- **When** (as A) attempt `INSERT INTO consignments (...) VALUES (...);` → **blocked** (write surface locked down).

### TC-3.3 Portfolio sync RPC (`sync_collections_to_portfolio`)
- **When** (as A) `SELECT * FROM sync_collections_to_portfolio(~ua~);` → returns `items_synced > 0` (recomputes A's portfolio from A's collections).
- **Then** `SELECT SUM(quantity) FROM portfolio_items WHERE user_id=~ua~` equals `SELECT SUM(quantity) FROM user_collections WHERE user_id=~ua~` (aggregated over identity tuple).
- **Note (observation, not a test fail):** function is `SECURITY DEFINER` with `search_path=''` and does **not** assert `auth.uid()=p_user_id`. Any authenticated caller can sync *another* user's portfolio. Flag for separate security review; smoke test only confirms functional correctness for own id.

---

## 5. Cleanup (mandatory, `service_role`)

> Trigger does **NOT** fire on `DELETE` of `user_collections`, and `sync_collections_to_portfolio()` only upserts (never deletes orphans). Manual cleanup required:

```sql
-- as service_role
DELETE FROM public.user_collections WHERE card_name LIKE '[SMOKE-TEST]%';
DELETE FROM public.portfolio_items  WHERE card_name LIKE '[SMOKE-TEST]%';
DELETE FROM public.messages         WHERE body     LIKE '[SMOKE-TEST]%';
DELETE FROM public.favorites        WHERE card_name LIKE '[SMOKE-TEST]%';
DELETE FROM public.sms_codes        WHERE <marker col> LIKE '[SMOKE-TEST]%';
DELETE FROM public.consignments     WHERE <marker col> LIKE '[SMOKE-TEST]%';
-- drop test accounts if created solely for this run
```

Verify post-cleanup: `SELECT COUNT(*) FROM portfolio_items WHERE card_name LIKE '[SMOKE-TEST]%'` → **0**.

---

## 6. Acceptance Criteria (all must pass)

| # | Area | Pass condition |
|---|------|----------------|
| AC-1 | Sync | TC-1.1–1.6 all green; portfolio quantity == SUM of source collections per identity tuple. |
| AC-2 | RLS | TC-2.1–2.3: A/C see only own (or shared) rows; anon sees 0 sensitive rows; cross-user writes blocked. |
| AC-3 | RPC | TC-3.1 owner-context enforced; TC-3.2 public read + write lockdown; TC-3.3 sync aggregation matches. |
| AC-4 | Cleanup | All `[SMOKE-TEST]` rows removed; 0 leftover. |
| AC-5 | Safety | No production user/data modified; no forbidden command run. |

---

## 7. Risks / Notes

- **Trigger column list** (line 133): only the 7 listed columns fire sync. Updating `card_name`/`series`/`rarity` does **NOT** trigger — design limitation; if those need to change, call `sync_collections_to_portfolio()` manually.
- **No DELETE cascade**: removing collections leaves portfolio rows; always clean manually.
- **SECURITY DEFINER RPCs** (`sync_collections_to_portfolio`, `auto_sync_collection_to_portfolio`, `complete_card_entry_with_quantity`) bypass RLS by design; owner-checks inside each vary — verify per-TC rather than assuming.
- **Beta only**: run against `xybpcsmjjcnkjwfsuder`; never against any production ref.

---

## 8. Out-of-Scope (explicitly NOT covered here)

- Load/performance testing.
- `payment_refund` / financial-flow RPCs (separate CR).
- Frontend UI interaction (this is DB/RLS/RPC-level smoke only).
- Any `db push` / `repair` / `git push` (forbidden).
