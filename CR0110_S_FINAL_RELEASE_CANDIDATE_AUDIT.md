# CR-0110-S — Final Release Candidate Audit

- **Release branch:** `beta-cr0110-release`
- **Audited commit (what would be pushed):** `4832cc0579b1e400710dc0e69501e1d97ee62cab` (`4832cc0`)
- **Also tip of:** `release-beta-preparation` (both branches share this tip)
- **Audit date:** 2026-08-05 (Asia/Shanghai)
- **Principle:** **Inspect only — no code changes, no commit, no push, no db push, no migration modification.** All checks below were read-only (`git grep`/`git show`/`git cat-file`/`node --check` scoped to the committed tree so the 113 uncommitted WIP files are excluded).
- **Status:** 🟡 **WAITING CEO REVIEW** (CONDITIONAL — 2 blockers must be resolved before `git push`/`db push`).

---

## 0. Executive Summary

| # | Scope | Verdict | Severity |
|---|-------|---------|----------|
| 1 | Git Scope (chain purity) | ✅ PASS | — |
| 2 | Frontend Runtime (risk-control refs) | ✅ PASS | — |
| 2b | Frontend Runtime (missing `js/` modules) | ❌ **FAIL** | **HIGH (blocker)** |
| 3 | Archive Impact | ✅ PASS | — |
| 4 | Bilingual Critical Pages | ⚠️ OBSERVATION | product decision (O-1) |
| 5 | Security Scan (secret exposure) | ❌ **FAIL** | **P0-class (blocker)** |
| 6 | Validation (`node --check` + static) | ⚠️ PARTIAL | see 2b + minor |

**Verdict: CONDITIONAL GO.** The strict cleanup commit itself is clean and constraint-compliant, but the **committed tree as a whole is NOT yet safe to deploy** because of two pre-existing defects that sit in the tree to be pushed:

- **BLOCKER-1 (Security):** `scripts/fetch-tcgdex-prices.js` (committed) hardcodes the **leaked `service_role` JWT** (`role: service_role`, `ref: xybpcsmjjcnkjwfsuder`, signature prefix `S9Nwx…`) — exactly the **B3** debt. Pushing ships a live secret.
- **BLOCKER-2 (Runtime):** `index.html` (committed) `<script src>`-references `js/ai-recognition.js` and `js/image-preprocessing.js`, but **neither file is in the committed tree** (they are untracked WIP on disk, never version-controlled). A clean deploy would 404 these → homepage Scan/Upload features broken.

Both are **outside Q1–Q5 scope** and were already present at the parent `468c973`. The RC audit surfaces them because they live in the tree that `4832cc0` would push.

---

## 1. Git Scope Audit — ✅ PASS

**Method:** `git log` on `beta-cr0110-release`; `git show --stat 4832cc0`.

- The chain `4832cc0` ← `468c973` (CR-0110 baseline) ← … ← `454c542` is entirely **CR-0099 → CR-0110 security fixes + Q1–Q5 hygiene**. No CR-0106-B Edge Function changes, no migration-hygiene deletions, no unrelated WIP are present as commits.
- The single cleanup commit `4832cc0` contains only: 16 root `CR0110_*.md` reports, `archive/` relocations (html/reports/release/sql), 8 HTML `risk-control.js` repoints, and deletion of root `risk-control.js` + `service-worker.js`. **No `supabase/migrations/` or `supabase/functions/` changes** (the `archive/reports/.../ai-scan/index.ts` entry is a *copy into archive*, not a function change).
- **Out-of-scope WIP is correctly preserved unstaged** (113 files): CR-0106-B edge cleanup (`supabase/functions/*/index.ts|js`), migration hygiene (`supabase/migrations/*` deletions, `TASKS/SECURITY/*` deletions), 11 non-Q4 HTML, new `tests/`, the 4 untracked `js/` modules, `scripts/fetch-tcgdex-prices.js` deletion, and 66 untracked docs/`.env.example`. Nothing was folded in or lost.

**Conclusion:** Committed chain is pure. ✅

---

## 2. Frontend Runtime Audit

### 2a. `risk-control.js` references — ✅ PASS
- `js/risk-control.js` **exists** at `4832cc0`.
- Every runtime `<script src="…risk-control.js">` in committed HTML points to `js/risk-control.js` (or `../js/risk-control.js` for the archived test). **Zero pages reference the deleted root `risk-control.js`.** (Verified via `git grep` across all `*.html` at `4832cc0`.)

### 2b. Missing `js/` modules — ❌ FAIL (BLOCKER-2)
- Committed `js/` contains only **3** files: `admin-auth.js`, `payment-client.js`, `risk-control.js`.
- `git grep` at `4832cc0` shows committed **`index.html:456`** and **`index.html:457`** load `js/ai-recognition.js` and `js/image-preprocessing.js`.
- Those 4 modules (`ai-recognition`, `image-preprocessing`, `auth-security`, `trading-flow`) have **no git history on any ref** (`git log --all` empty) and are **untracked on disk** (`?? js/...`). They are absent from both `4832cc0` and parent `468c973`.
- `auth-security.js` / `trading-flow.js` are **not** referenced by any committed HTML (only by uncommitted WIP), so they have no committed-tree impact. But `index.html`'s 2 references are real → **homepage would 404 those scripts on a clean deploy.**
- `node --check` passed on all 3 committed `js/` files (PASS=3, FAIL=0).

**Impact:** The releasable tree is internally inconsistent — `index.html` depends on modules that are not version-controlled. Resolved only if the 4 modules are committed (scope expansion) or the 2 `index.html` references are removed before deploy.

---

## 3. Archive Impact Audit — ✅ PASS

**Method:** `git grep` for moved-path strings (`test-payment.html`, `TASK_INDEX.md`, `scripts/sql_parts`, `release/cr0103-deploy`, `PRODUCTION_*`) across all `*.html`/`*.md` at `4832cc0`.

- **No production HTML loads any moved path** as `<script src>` / `<link>` / `fetch()` / runtime `<a href>`. All matches are documentation/prose (incl. files already inside `archive/`).
- One **doc-to-doc stale reference** (harmless, non-runtime): `docs/PRODUCTION_DATABASE_STATUS.md:28` still cites `TASK_INDEX.md` (now `archive/reports/TASK_INDEX.md`). Cosmetic only.
- **Minor (LOW):** `archive/html/sh-001b-xss-test.html:24` uses `../js/risk-control.js`, which after the `test/ → archive/html/` move resolves to `archive/js/risk-control.js` (non-existent). The correct path is `../../js/risk-control.js`. This is an **archived XSS test page**, not served in production — low priority, but introduced by the Q2 move.

---

## 4. Bilingual Critical Pages Audit — ⚠️ OBSERVATION (O-1)

**Method:** `git grep -c "data-i18n"` over `*.html` at `4832cc0`; inspected the 4 critical pages.

- Bilingual hooks exist in **only 2** committed pages: `index.html` (26) and `publish.html` (27). The i18n framework (`switchLang`/`applyLanguage`) is wired inline in `index.html`.
- The 4 critical pages — **`order.html`, `marketplace.html`, `my-assets.html`, `profile.html`** — have **zero `data-i18n`** and `lang="zh-CN"` only → Chinese-only in the shipped tree.
- This matches **CR0110-O finding O-1**, which explicitly defers full 38-page bilingual coverage as a **product decision** ("UI 双语缺口（O-1）是否作为发布 blockers 由产品侧裁定") and states it is **not a CR-0110 regression**.
- The Q4 cleanup did **not** alter i18n on these pages, so no regression was introduced. Bilingual enhancements for `order`/`profile` currently live in uncommitted WIP (2 of the 11 modified HTML) and are **not** part of `4832cc0`.

**Conclusion:** Not a blocker for this strict cleanup release, but CEO/product must decide whether Chinese-only critical pages are acceptable for the Beta push. The i18n work should be landed in a follow-up commit, not folded into the strict cleanup.

---

## 5. Security Scan (secret exposure) — ❌ FAIL (BLOCKER-1)

**Method:** `git grep` for `eyJ` / `sb_secret_` / `sbp_` / `SUPABASE_SERVICE_ROLE_KEY` literals across all file types at `4832cc0`; decoded any JWT found.

### ❌ BLOCKER-1 — hardcoded `service_role` JWT
`scripts/fetch-tcgdex-prices.js:10` (committed) contains:
```
const SUPABASE_KEY = 'eyJ…S9NwxYngpSdK7Fdo8cKymv-tNOanCY6xj6iMSyX265k';
```
Decoded payload:
```json
{ "iss": "supabase", "ref": "xybpcsmjjcnkjwfsuder", "role": "service_role", "iat": 1773905633, "exp": 2089481633 }
```
Signature prefix `S9Nwx` = **exactly the leaked JWT from B3**. This secret is in the tree that `4832cc0` would push.

### ✅ Acceptable (by design)
- `home.html:1068` and `points.html:552` embed `SUPABASE_ANON_KEY` with `role: "anon"` — the **publishable anon key**, safe for client-side use.
- `supabase/functions/**` — **no** hardcoded `sb_secret_`/`sbp_`/JWT literals (all read via `Deno.env`/`process.env`).
- All other `service_role` string hits are policy docs (`SECURITY_RULES.md`, `DATABASE_RULES.md`, etc.) describing the "never embed in frontend" rule.

**Conclusion:** BLOCKER-1 must be closed before push. The WIP already deletes this file; CEO must either (a) include the deletion in the release (scope expansion), or (b) confirm the B3 Dashboard JWT **revoke/rotate** neutralizes the key and accept that the literal remains in tree history (not recommended — the literal should not ship). Note: even after Dashboard revoke, the **text** of the secret in the branch is a hygiene/leak artifact and should be removed.

---

## 6. Validation — ⚠️ PARTIAL

- **`node --check` on committed `js/`:** PASS = 3 (`admin-auth`, `payment-client`, `risk-control`), FAIL = 0. ✅
- **Static resource check (all 41 committed HTML `<script src>`):** 36 local refs checked. 33 resolve; **3 flagged**:
  1. `index.html → js/ai-recognition.js` — **missing in tree** (BLOCKER-2, §2b).
  2. `index.html → js/image-preprocessing.js` — **missing in tree** (BLOCKER-2, §2b).
  3. `archive/html/sh-001b-xss-test.html → ../js/risk-control.js` — broken relative path after archive move (LOW, §3).

---

## 7. Required Actions Before `git push` / Deploy

| ID | Action | Owner | Blocks push? |
|----|--------|-------|--------------|
| **BLOCKER-1** | Remove hardcoded `service_role` JWT from tree: commit deletion of `scripts/fetch-tcgdex-prices.js` (or the broader CR-0106-B/secret-wiring WIP). Also complete **B3** Dashboard JWT revoke. | CEO / sec | **YES** |
| **BLOCKER-2** | Resolve `index.html` missing `js/ai-recognition.js` + `js/image-preprocessing.js`: either commit the 4 untracked `js/` modules (scope expansion) or strip the 2 `<script>` tags from the committed `index.html`. | CEO / dev | **YES** |
| MINOR | Fix `package.json:5` `"main": "service-worker.js"` → dangling (file deleted in Q1). Non-runtime; npm metadata only. | later | No |
| LOW | Fix `archive/html/sh-001b-xss-test.html:24` `../js/risk-control.js` → `../../js/risk-control.js`. | later | No |
| OBS | Decide product stance on O-1 (bilingual critical pages). Land i18n work in a follow-up commit. | product | No (deferred) |

### Constraint compliance
- ✅ No code modified. ✅ No `git commit`/`git push`/`db push`. ✅ No migration altered.
- ✅ All 113 out-of-scope WIP files remain unstaged (no data loss, no scope creep).

---

## 8. Recommendation to CEO

**Do NOT push `beta-cr0110-release` / `release-beta-preparation` yet.** The strict cleanup commit is correct, but two pre-existing secrets/runtime defects sit in the pushed tree. Minimum gate before push:

1. Close **BLOCKER-1** (remove the leaked `service_role` JWT from the tree + B3 Dashboard revoke).
2. Close **BLOCKER-2** (commit the 4 `js/` modules or drop the 2 dead `<script>` tags in `index.html`).

Both can be addressed by either (a) expanding the release commit to include the relevant WIP, or (b) landing them as a tightly-scoped follow-up commit on top of `4832cc0` — your call on scope. The Q1–Q5 hygiene itself requires no further change.

**Status: 🟡 WAITING CEO REVIEW**
