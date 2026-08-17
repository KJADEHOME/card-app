# CR-0110-P UI Critical Fix Report

**Project:** `D:\codex\cardrealm\card-app`
**Branch:** `release-beta-preparation` (source for Beta release)
**Date:** 2026-08-06
**Status:** 🟡 WAITING CEO REVIEW
**Upstream audit:** CR0110_O_UI_BILINGUAL_RELEASE_AUDIT (GO for CR-0110 PR)
**Fixes applied:** O-2 (index.html i18n key), O-3 (order.html payment-method mismatch)

---

## 1. Scope & Constraints

| Constraint | Respected |
|---|---|
| No DB / migration changes | ✅ No DB, no SQL, no migration touched |
| No `supabase db push` | ✅ Not executed |
| No `git push` | ✅ No push performed (local edits only) |
| UI text consistent with logic | ✅ Achieved |
| No new payment gateway | ✅ No PaymentClient / gateway added |
| `switchLang()` / `applyLanguage()` logic unchanged | ✅ index.html logic untouched |

---

## 2. O-2 — index.html missing i18n key `nav_dashboard`

**Problem:** The nav link used `data-i18n="nav_dashboard"` but the `I18N` dictionary had no `nav_dashboard` entry, so switching to English still rendered the hardcoded fallback `看板`.

**Fix:** Added the key to both language objects in the `I18N` dictionary (logic of `switchLang()`/`applyLanguage()` untouched).

```js
// zh:
nav_profile: '我的',
nav_dashboard: '看板',        // ← added
result_count: '共 {n} 个',

// en:
nav_profile: 'Me',
nav_dashboard: 'Dashboard',   // ← added
result_count: '{n} results',
```

**Files / lines:**
- `index.html:482` — `nav_dashboard: '看板'` (zh)
- `index.html:538` — `nav_dashboard: 'Dashboard'` (en)
- `index.html:417` — consumer `<span data-i18n="nav_dashboard">看板</span>` (unchanged)

---

## 3. O-3 — order.html payment method misleading UI

**Problem:** The order page presented two selectable methods `支付宝` / `微信支付`, but `simulatePay()` always calls the RPC `pay_with_balance`. The displayed choices were decorative and contradicted the actual payment path.

**Fix:** Replaced the two selectable method cards with a single, non-interactive **余额支付** card whose copy matches the real logic. Alipay/WeChat choice UI removed.

```html
<div class="section-title">💳 支付方式</div>
<div class="pay-methods">
    <div class="pay-method selected" style="cursor:default;">
        <div class="pay-method-icon">💰</div>
        <div class="pay-method-info">
            <div class="pay-method-name">余额支付</div>
            <div class="pay-method-desc">当前阶段仅支持账户余额支付</div>
        </div>
        <div class="pay-method-check"></div>
    </div>
</div>
```

**Unchanged (intentionally):**
- `simulatePay()` → `db.rpc('pay_with_balance', ...)` (`order.html:565-568`) — still the real path.
- `PaymentClient` — not modified (recharge.html real gateway untouched).
- `立即支付` button (`order.html:459`) — calls `simulatePay()`, consistent with balance payment.

**Note (follow-up, not in scope):** The now-unreferenced `selectPay(el, method)` function (`order.html:430`) is dead code after this change. Left in place to minimize diff risk; can be removed in a later cleanup pass.

---

## 4. Verification

### 4.1 index.html ZH → EN toggle
- `nav_dashboard` now exists in both `zh` and `en` dictionaries.
- Toggling language will render `看板` (zh) → `Dashboard` (en) via existing `applyLanguage()` `data-i18n` binding.
- Manual mapping confirmed: HTML consumer + both dict entries present and aligned.

### 4.2 order.html payment display vs logic
- UI now shows only **余额支付**.
- Actual call is `pay_with_balance` (`order.html:568`).
- ✅ Display and logic are consistent.

### 4.3 `node --check` on modified inline JS
Extracted inline `<script>` blocks and syntax-checked with managed Node 22.22.2:
```
index.html JS: OK
order.html JS: OK
```
No syntax errors introduced.

---

## 5. Files Changed

| File | Change | Lines |
|---|---|---|
| `index.html` | Added `nav_dashboard` to `I18N.zh` and `I18N.en` | 482, 538 |
| `order.html` | Replaced alipay/wechat selection with single balance-payment card | 379-388 |

No new files, no deletions of logic.

---

## 6. Risk & Notes

- **Low risk:** Pure front-end copy/markup change; no behavioral logic altered.
- **Beta consistency:** These two files are part of the static PWA bundle. After CEO review/merge, they must be deployed to Beta (the existing `beta-cr0110-release` branch or a follow-up) for the fix to be live — this task did **not** push or deploy.
- **Out of scope debts remain:** B1 (migration naming), B3 (leaked JWT), N-1~N-5, O-1/O-4/O-6 from prior audits are tracked separately and not addressed here.

---

**Sign-off:** 🟡 WAITING CEO REVIEW — changes are local, syntax-validated, and constraint-compliant. Ready to be included in the CR-0110 Beta release branch once approved.
