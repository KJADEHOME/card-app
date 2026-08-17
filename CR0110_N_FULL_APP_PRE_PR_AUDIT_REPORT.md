# CR-0110-N Full App Pre-PR Audit Report

**Project:** `D:\codex\cardrealm\card-app`
**Branch in PR:** `beta-cr0110-release` → `security-hardening`
**Audit scope:** Backend/RPC · RLS · Frontend · Secrets · Migration · Build
**Principle:** Inspect only — no code/migration modification, no commit, no push, no db push.
**Date:** 2026-08-06
**Status:** 🟡 WAITING CEO REVIEW

---

## 0. Audit Summary (Verdict)

| Area | Result | Verdict |
|------|--------|---------|
| Backend/RPC (CR-0110 fixes) | SF-1 owner-check ✅ · DH-1 orphan DELETE ✅ | **PASS** for CR-0110 |
| Backend/RPC (other ownership gaps) | `sync_collections_to_portfolio`, `create_pre_order`, `cancel_pre_order` lack `auth.uid()` checks | **RISK** (pre-existing debt) |
| RLS (6 core tables, **live Beta probe**) | All 6 tables RLS **ENABLED**, owner-scoped policies live | **PASS** (live) |
| RLS (migration hygiene) | `20260804230000` header says "STAGED NOT DEPLOYED" but is live on Beta | **MED** (stale comment / untracked) |
| Frontend auth | JWT in `localStorage` (XSS exposure); uid re-derived safely | **MED** |
| Frontend error handling | Raw DB errors shown to users; some unhandled throws | **MED** |
| Frontend RPC user_id | Mostly sourced from `session.user.id` (good) | **PASS** |
| Secrets | No real secret leaked in tree; publishable key only client-side | **LOW** |
| Migration hygiene | 70 files; prefix/suffix mismatch (B1); rollbacks/ _archive out-of-path (B2) | **MED** (B1/B2) |
| Build | No `build` script (static PWA); `node --check` on all 7 JS files OK | **PASS** (N/A build) |

**Go / No-Go for the PR (CR-0110 scope):** ✅ **GO** — SF-1 + DH-1 fixes are correct, deployed, and consistent. The new findings (N-1…N-4) are **pre-existing security debt, not regressions**, and should be filed as follow-up tasks, not block this PR.

---

## 1. Backend / RPC Audit

**Method:** Scanned all `SECURITY DEFINER` functions in `supabase/migrations/*.sql` + `supabase/functions`.

### 1.1 CR-0110 fixes — confirmed ✅
- **SF-1 `create_sealed_product_order`** (`20260805170000_create_sealed_product_order_owner_check.sql:34-38`):
  ```sql
  IF p_user_id != auth.uid() THEN
    RAISE EXCEPTION 'Cannot create an order on behalf of another user'
      USING ERRCODE = '42501';
  END IF;
  ```
  Owner-check present and correct. `service_role` (NULL uid) passes via `!=`, preserving backend path. ✅
- **DH-1 `sync_collections_to_portfolio`** (`20260805213000_portfolio_identity_orphan_cleanup.sql:92-104, 111-123`): orphan `DELETE ... NOT EXISTS (user_collections ...)` with 8-column identity tuple + COALESCE mapping is present. `cleanup_portfolio_orphans()` + `AFTER DELETE` trigger also present. ✅ (live orphan = 0 on Beta, confirmed in CR-0110-K)

### 1.2 Other ownership-gap risks (pre-existing, NOT introduced by CR-0110)
| # | Function | File:line | Issue | Severity |
|---|----------|-----------|-------|----------|
| N-1 | `sync_collections_to_portfolio(p_user_id)` | `20260805213000:28-125` | Accepts arbitrary `p_user_id`; no `auth.uid()` check; default `EXECUTE TO PUBLIC`. Passing another user's UUID triggers orphan DELETE on their `portfolio_items`; `NULL` sweeps all users. | MED–HIGH |
| N-2 | `create_pre_order(p_user_id, ...)` | `0033:500-591` (`GRANT ... TO authenticated`) | No `auth.uid()` check; `INSERT ... user_id = p_user_id`. Same-class vulnerability as SF-1, **unpatched**. | HIGH (same class as SF-1) |
| N-3 | `cancel_pre_order(p_user_id, p_pre_order_id)` | `0033:596-643` | Only checks `order.user_id != p_user_id`, not caller. Cross-user pre-order cancellation. | HIGH (same class as SF-1) |

> The vast majority of other `SECURITY DEFINER` functions (pricing / risk / growth / points / market) are read-only or gated by `require_admin()` / `service_role` and were judged PASS. Admin RPCs (0038–0042) uniformly enforce `require_admin()`.

**Recommendation:** File a follow-up CR to add `auth.uid()` ownership checks to `create_pre_order` / `cancel_pre_order` (mirror SF-1) and to `REVOKE EXECUTE ... FROM PUBLIC, anon` on `sync_collections_to_portfolio` (internal-trigger-only). These are out of CR-0110 scope.

---

## 2. RLS Audit (6 core tables)

**Method:** Read migration `CREATE POLICY` / `ENABLE RLS` + **live Beta probe** (read-only) of `relrowsecurity` + `pg_policies` count.

### 2.1 Live Beta probe — ALL 6 TABLES PROTECTED ✅
```
┌───────────────────────┬─────────────┬──────────────┐
│ table_name            │ rls_enabled │ policy_count │
├───────────────────────┼─────────────┼──────────────┤
│ consignments          │ true        │ 2            │
│ favorites             │ true        │ 3            │
│ messages              │ true        │ 3            │
│ portfolio_items       │ true        │ 1            │
│ sealed_product_orders │ true        │ 2            │
│ user_collections      │ true        │ 1            │
└───────────────────────┴─────────────┴──────────────┘
```

### 2.2 Per-table verdict
| Table | RLS | Policy scope | Verdict |
|-------|-----|--------------|---------|
| `portfolio_items` | ON | `USING (auth.uid() = user_id)` (FOR ALL) | ✅ correct |
| `user_collections` | ON | `USING (auth.uid() = user_id)` | ✅ correct |
| `sealed_product_orders` | ON | SELECT owner+admin; WRITE `service_role` only (client writes via RPC) | ✅ depends on SF-1 RPC (verified) |
| `consignments` | ON | WRITE seller-scoped; **READ `status='active'` public** (exposes `seller_id` to anon) | ⚠️ MED by-design |
| `favorites` | ON | 3 owner-scoped policies (view/insert/delete) | ✅ correct (live) |
| `messages` | ON | sender/receiver-scoped select; sender-scoped insert/update | ✅ correct (live) |
| `profiles` | ON | `auth.uid() = id` (was allow-all `USING (true)` in 0036, fixed in 0048) | ✅ correct |

### 2.3 Important correction to earlier HIGH-risk flag
Prior file-based review flagged `favorites` / `messages` as "fully exposed because `20260804230000` is STAGED NOT DEPLOYED". **The live Beta probe refutes this** — both tables have RLS ENABLED with 3 owner-scoped policies each. These were applied during the CR-0107 RLS-restore remediation but the migration file header (`20260804230000:16` "Status: STAGED, NOT DEPLOYED") was **not updated**. It IS present in the pushed branch.

**Downgraded to MED (hygiene):** Stale "NOT DEPLOYED" comment + migration not tracked in Beta `schema_migrations` (part of B2). Recommend updating the comment and reconciling migration tracking (do NOT re-apply blindly — policies are already live).

---

## 3. Frontend Audit

**Method:** Read `login.html`, `js/auth-security.js`, `js/admin-auth.js`, `js/risk-control.js`, and grepped all `*.html` + `js/*.js` for `supabase.rpc(`.

### 3.1 Auth flow — ⚠️ MED
- Session/JWT stored in `localStorage` (`sb-<ref>-auth-token`) by Supabase JS default (`login.html:81,74,88`). **XSS can steal a long-lived session.** Recommend `sessionStorage` or in-memory + short TTL.
- `login.html:59` writes `localStorage.setItem('uid', data.user.id)` — only UID, re-derived from `session.user.id` every page, so tampering is not a privilege vector. ✅
- Logout clears session (`collection.html:565-567` `signOut()` + `localStorage.clear()`; `admin-auth.js:205-214`). ✅
- Redirects go through `AuthSecurity.safeRedirect` allow-list (`login.html:58`, `auth-security.js:36`) — no open-redirect; token never in URL. ✅

### 3.2 RPC calls — ✅ PASS (user_id from session)
User-state RPCs take `p_user_id/p_buyer_id/...` from `session.user.id` / `currentUser.id` (`index.html:1210`, `my-assets.html:941`, `sell.html:353`, `order.html:440`, `risk-control.js:114`). Frontend does **not** trust client input to impersonate others — good.
- Minor: `admin-merchant.html:439-448` `admin_verify_merchant` `p_user_id` from a free-text box `verifyUserId` — relies entirely on server admin-check (acceptable, but add `isValidUUID` pre-check like `admin-users.html:212`).
- Minor: `risk-control.js:255` `p_buyer_id` — confirm it derives from session.

### 3.3 Error handling — ⚠️ MED (info leak)
- `collection.html:555,652`, `admin-orders.html:490/521/545`, `admin-users.html:394/411/433`, `my-orders.html:165-185`, `my-reservations.html:298` show raw `error.message` (table/constraint/RLS detail) to users via `alert`/`showToast`.
- `index.html:1009` renders AI service raw error via `${escHTML(error.message)}`.
- Several sites `if (error) throw error;` with no try/catch (`admin-platform-publish:316/353`, `community:580/734/776`, `my-assets:548/1041`) → unhandled rejection.
- Positive: `login.html:89` uses `AuthSecurity.publicError` to sanitize; `my-assets`/`my-orders` have try/catch fallbacks.
- **Recommend:** central error sanitizer; never surface raw `error.message`.

### 3.4 Portfolio refresh / cache — ✅ LOW (current MPA)
`my-assets.html` caches `currentCollections` in memory, reloaded on each page `init()`. Cross-page mutations reload the page (MPA), so staleness is limited. `refreshPrices()` re-calls `sync_user_collections_prices` then `loadRealData()` — correct. **Latent risk:** if the app becomes SPA-based (no full reload), the cache needs an explicit invalidation hook.

---

## 4. Security / Secrets Audit

**Method:** Grep for `service_role`, `SB_SERVICE_ROLE_KEY`, `svc_rotation`, `sb_secret_`, and hardcoded `eyJ…` JWT across `js/`, `*.html`, `*.py`, `supabase/config.toml`, `supabase/functions`.

- **Real secret literals in tree: NONE.** Zero `eyJ…` matches. All `service_role` references are env-var reads (`supabase/functions/_shared/supabase-api-keys.mjs:35`, `payment-webhook-verify/index.ts:7`, `scripts/fetch-tcgdex-prices.js:10` now fail-closed).
- **Client-side key:** only the **publishable** `sb_publishable_DqgJ_..._a0sotaD7` + public project ref — correct pattern. **No `service_role` key embedded client-side.** ✅
- **`.env` handling:** `git ls-files | grep .env` → empty (none committed). `.env.example` placeholder-only. `.env.local` exists on disk but is git-ignored (`.gitignore:16-19`); contains only Clerk **test** keys, no Supabase secret. ✅
- **`supabase/config.toml`:** only Edge Function gateway policies; no hardcoded keys. ✅
- **Residual (out of tree, flagged):** Legacy leaked `service_role` JWT (`S9Nwx…`, ref `xybpcsmjjcnkjwfsuder`) was removed from code but may **still be valid online and persists in git history** (commits `8a2c264`/`d1c0fb9`). Requires Dashboard JWT key **rotation/revoke**. → This is **B3 (P0)** carried from CR-0110.

**Risk level: LOW** for current working tree.

---

## 5. Migration Hygiene Audit

**Method:** Inventory `supabase/migrations/*.sql`, inspect `supabase/rollbacks/`, `supabase/migrations/_archive/`.

- **70 top-level `.sql` files.** Naming: 59 use 16-digit pseudo-timestamp `20240101000000NN_` (fixed literal + 2-digit seq `01–61`, missing `0046`/`0047`); 11 use real 14-digit `YYYYMMDDHHMMSS_`.
- **Non-standard / out-of-path:**
  - `supabase/rollbacks/` — 13 `*_rollback.sql` (0044/0048/0051–0061) live **outside** the migrations path (should not be in a normal apply chain).
  - `supabase/migrations/_archive/0034_redundant/` — 4 redundant `0034_*` copies (non-standard 4-digit names).
  - `fix_*` files (`0028/0030/0031/0058`) are legitimate in-place fixes — OK.
- **Duplicate object:** `create_sealed_product_order` defined in `0034` then `CREATE OR REPLACE` in `20260805170000` (expected for CR-0110 SF-1). `_archive/0034_redundant/` duplicates the authoritative `0034`.
- **Prefix/suffix mismatch (B1):** Beta `schema_migrations.version` stores **timestamp prefix only**; local files carry descriptive suffixes (e.g. `20260805170000_create_sealed_product_order_owner_check`). Confirmed on 5 samples. → **Do NOT run full `db push` on this branch** (Beta is the DB authority).
- **CR-0110 order:** `20260805170000` (SF-1) < `20260805213000` (DH-1) — ✅ correct.

---

## 6. Build Audit

- `npm run build` → **`Missing script: "build"`**. This is a **static PWA** (HTML/CSS/JS served directly via Supabase Storage / GitHub Pages). There is **no transpile/bundle pipeline**, so a traditional build step is **N/A**.
- **Static verification performed (build-equivalent):** `node --check` on all 7 files in `js/`:
  `admin-auth.js`, `ai-recognition.js`, `auth-security.js`, `image-preprocessing.js`, `payment-client.js`, `risk-control.js`, `trading-flow.js` — **all PASS** (no syntax errors).
- No bundler config (`vite/webpack/rollup/esbuild`) present.
- **Recommendation:** Add a CI lint step (`node --check` on all JS + an HTML validator) since there is no build to catch errors pre-deploy.

---

## 7. Consolidated Blockers & Follow-ups

| ID | Severity | Title | Scope | Action |
|----|----------|-------|-------|--------|
| B1 | HIGH | Migration naming mismatch (prefix-only on Beta) | branch-level | Prohibit full `db push`; Beta = DB authority. **Not a CR-0110 regression.** |
| B2 | MED | 10 local migrations untracked on Beta (`rollbacks/`, `_archive/`, `20260804230000`) | branch-level | Move `rollbacks/`+`_archive/` out of apply path; reconcile tracking. |
| B3 | P0 | Leaked legacy `service_role` JWT still online + in git history | security debt | **Dashboard JWT key rotation/revoke** (CR-0106-B). Out of CR-0110. |
| N-1 | MED–HIGH | `sync_collections_to_portfolio` no `auth.uid()` + GRANT PUBLIC | backend debt | Follow-up CR: revoke PUBLIC exec, internal-trigger-only. |
| N-2 | HIGH | `create_pre_order` no `auth.uid()` (same class as SF-1) | backend debt | Follow-up CR: mirror SF-1 owner-check. |
| N-3 | HIGH | `cancel_pre_order` no caller check | backend debt | Follow-up CR: add `auth.uid()` check. |
| N-4 | MED | Frontend: JWT in `localStorage`; raw error.message leakage | frontend debt | Move to sessionStorage/in-memory; central error sanitizer. |
| N-5 | MED | Stale "STAGED NOT DEPLOYED" comment on live `20260804230000` | hygiene | Update comment; do not re-apply (policies live). |

---

## 8. Release Gate Decision

**CR-0110 PR (SF-1 + DH-1) → ✅ GO.**
- Both fixes are correct, deployed to Beta, and consistent with the pushed branch (`beta-cr0110-release` @ `468c9737`).
- All 6 core tables are RLS-protected on Beta (verified live).
- No secret leakage in tree; static JS passes syntax check.

**Conditions / notes for the merge:**
1. This PR is **code-only** (migrations already applied to Beta). **Do NOT trigger a full `db push`** post-merge (B1) — Beta is the DB authority.
2. N-1/N-2/N-3/N-4 are **pre-existing security debt**, not regressions — file as separate follow-up CRs; they should not block this release.
3. B3 (P0 leaked JWT) remains open and independent of this PR — track separately.
4. After merge, consider cleaning `rollbacks/` + `_archive/` from the migrations apply path (B2) in a separate hygiene PR.

---

*Audit performed read-only. No files modified, no commit/push/db-push executed. Findings N-1…N-5 are new observations beyond the CR-0110 scope; B1/B2/B3 carried from CR-0110-K/L.*
