# CR-0110-U Release Dependency Fix Report (BLOCKER-2)

**Task:** TASK-CR-0110-U_RELEASE_DEPENDENCY_FIX
**Branch:** `beta-cr0110-release`
**Date:** 2026-08-05 (continuation)
**Status:** ✅ BLOCKER-2 RESOLVED (committed tree). WAITING CEO REVIEW for BLOCKER-1 closure + push authorization.

---

## 1. Problem (from CR-0110-S Final Release Candidate Audit)

BLOCKER-2 (HIGH, runtime): the committed `index.html` referenced two local
scripts that **were never committed**:

- `index.html:456` → `js/ai-recognition.js`
- `index.html:457` → `js/image-preprocessing.js`

A clean-clone deploy would 404 on both, breaking the homepage Scan/Upload
feature. The audit noted 4 candidate `js/` modules existed on disk as untracked
WIP (`ai-recognition`, `image-preprocessing`, `auth-security`, `trading-flow`),
but only 2 were referenced by the committed tree.

---

## 2. Method (exactly what was checked)

1. Enumerated all committed HTML in tree `4832cc0` → **44 HTML files**.
2. Grepped every `<script src=...>` in committed `*.html` → 36 local+CDN references.
3. Cross-referenced local `js/` references against committed `js/` (3 files:
   `admin-auth`, `payment-client`, `risk-control`).
4. **Found exactly 2 missing local references** — both in `index.html:456/457`.
   Every other local `js/` reference resolves to a committed file.
5. Grepped committed `*.html` for the 4 candidate module names → **only 2 hits,
   both `index.html`** → `auth-security.js` / `trading-flow.js` are referenced by
   **ZERO committed HTML** → not required for the release tree.
6. Verified the 2 necessary files on disk:
   - `node --check` → **OK** (syntax valid).
   - Inter-module dependency scan (`require` / `import` / `from '...'` /
     `createElement('script')` / `.js` path references among the 4 modules) →
     **none** (self-contained globals; no dynamic load of the other 2).
   - Secret scan (`service_role` / `sb_secret_` / `sbp_` / `eyJ...` JWT /
     `SUPABASE_KEY` / `apikey`) → **no hits**.

---

## 3. Action Executed (authorized by CEO, TASK-CR-0110-U)

```bash
git add js/ai-recognition.js js/image-preprocessing.js        # specific files only
git commit --only js/ai-recognition.js js/image-preprocessing.js -m "..."
```

- **Commit:** `adebcf5` on branch `beta-cr0110-release`
- **Diff:** 2 files changed, 196 insertions(+), `create mode 100644` each
  (`ai-recognition.js` = 71 lines, `image-preprocessing.js` = 125 lines)
- **Post-commit index:** clean (no stray staged files)

---

## 4. Excluded (per task constraints)

| Constraint | Honored? |
|---|---|
| `git add .` (do not stage everything) | ✅ Only the 2 named files staged |
| Include secret fix (BLOCKER-1) | ✅ `scripts/fetch-tcgdex-prices.js` NOT touched — handled by TASK-CR-0110-T |
| `db push` | ✅ Not run |
| Migration modification | ✅ Not run |
| `git push` | ✅ Not run |

`auth-security.js` / `trading-flow.js` were **intentionally not committed** —
they are referenced by zero committed HTML (only by uncommitted WIP pages that
are out of this release's scope). Committing them would add dead weight and
broaden scope against the "only commit necessary production deps" instruction.

---

## 5. Post-Fix Verification

- Committed tree at `adebcf5` now contains `js/ai-recognition.js` +
  `js/image-preprocessing.js` → `git cat-file -e adebcf5:js/<file>` succeeds.
- `index.html:456/457` references now resolve against the tree.
- Committed `js/` = `admin-auth`, `ai-recognition`, `image-preprocessing`,
  `payment-client`, `risk-control` (5 files).
- **BLOCKER-2 status: RESOLVED (committed tree).**

---

## 6. Residual Notes

- The 2 modules are syntactically valid and self-contained, but **full
  functional/visual verification** of the homepage Scan/Upload feature requires
  a browser/runtime smoke test (out of scope for a dependency-completeness fix).
  Recommend a post-deploy smoke test on Beta.
- Benign warning: `image-preprocessing.js` triggered a Git CRLF normalization
  notice (working-tree line-ending normalization) — not an error.
- `archive/html/sh-001b-xss-test.html:24` still uses `../js/risk-control.js`
  (resolves to `archive/js/`, should be `../../js/`) — this is a LOW-severity
  archive test-page path issue flagged in CR-0110-S, **non-production**, not
  addressed here.

---

## 7. Remaining Gate

BLOCKER-1 (P0 leaked `service_role` JWT in `scripts/fetch-tcgdex-prices.js`)
is **still open** in the committed tree. It is tracked by **TASK-CR-0110-T**
(remediation plan, plan-only) and requires a separate authorized deletion
commit + Supabase Dashboard JWT revoke before `git push`.

**Push is still gated on BLOCKER-1 closure.**
