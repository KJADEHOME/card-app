# CR-0110-W Release Closeout Review

- Date: 2026-08-09 (Asia/Shanghai)
- Branch: `beta-cr0110-release`
- HEAD: `13d0acf`
- Decision: **NO-GO / WAITING CEO REVIEW**
- Scope: read-only remote audit, local test repair, one pending security migration; no deploy, commit, or push.

## Verified current state

- Local Node/static suites: **17/17 PASS**.
- Local production HTML assets: **0 missing references** in the current working tree.
- Supabase migrations before deployment: remote **70**, local **71**. Versions 1-70 matched; the pending migration was deployed as `20260809043752_core_rpc_anon_lockdown.sql`.
- Edge Functions active remotely: `ai-scan` v32, `card-price` v19, `price-updater` v24, `payment-webhook-verify` v10.
- Publishable API key: connector reports the single `sb_publishable_*` key as enabled; `/auth/v1/settings` returned HTTP 200. Earlier reports that classified it as stale from a REST-root 401 probe are superseded.
- Current local HTML files use one consistent publishable-key fingerprint and no legacy JWT key.

## WorkBuddy reconciliation

1. Migration filenames were normalized to complete unique numeric versions such as `2024010100000038`; the remote migration history confirms these exact versions. The normalization is valid for this project.
2. Several tests still referenced pre-normalization names and the old migration/test directory layout. These paths were updated.
3. The order UI is now balance-only, but the XSS test still required Alipay/WeChat `selectPay()` handlers. The assertion was updated to require the absence of dynamic provider onclick handlers.
4. `supabase/MIGRATION_DEPLOY_ALLOWLIST.md` is stale: it lists 69 old filenames while the authoritative local/remote baseline contains 70 applied versions plus one pending migration. It must not be used for deployment until regenerated.
5. The working tree remains broad and dirty. Production dependencies such as `js/auth-security.js`, Edge Function shared modules, recognition modules, price-query module, and payment webhook verification sources are untracked and must be included in the final release allowlist before any push.
6. `origin/beta-cr0110-release` is gone. HEAD is 21 commits ahead of `origin/master`; pushing requires an explicit branch publication decision.

## Security Advisor result

- Total notices: 286
- ERROR: 0
- WARN: 276
- INFO: 10
- `anon` executable `SECURITY DEFINER`: 90
- authenticated executable `SECURITY DEFINER`: 108
- mutable function `search_path`: 77

Core payment/order RPCs already correctly restricted:

- `create_marketplace_order`
- `pay_with_balance`
- `cancel_order`
- `seller_ship_order`
- `escrow_release_to_seller`
- `process_payment_success`
- `complete_card_entry_with_quantity`

Confirmed core gaps:

- `create_shop_order` and `pay_shop_order` accepted client-supplied user IDs without binding them to `auth.uid()` and were executable by anon.
- `sync_collections_to_portfolio(NULL)` was executable by anon and can run full portfolio synchronization/orphan cleanup.
- `create_payment_order`, `create_sealed_product_order`, and three admin order/refund RPCs retained anon execute privileges.

## Local remediation prepared

`20260809043752_core_rpc_anon_lockdown.sql`:

- moves the unsafe shop implementations behind service-role-only internal functions;
- adds authenticated wrappers enforcing `auth.uid() = p_user_id`;
- revokes anon/PUBLIC execute from core payment, sealed-product, portfolio-sync and admin RPCs;
- preserves authenticated access only where required by the frontend.

Validation:

- Static contract: **PASS**.
- Remote transaction rollback dry-run: **PASS**.
- Dry-run ACL assertions: **PASS**.
- Remote state after dry-run: unchanged due to `ROLLBACK`.
- Formal deployment: **PASS** on 2026-08-09; remote migration count is now **71**.
- Post-deploy ACL verification: **PASS**; all eight targeted anon surfaces are closed.
- Owner mismatch negative tests for shop create/pay wrappers: **PASS**.
- Security Advisor anon `SECURITY DEFINER` notices reduced from **90 to 82**.

## Release gates

### Must complete before GO

1. Review remaining anon `SECURITY DEFINER` functions and classify intentional public reads versus unsafe legacy write/admin RPCs.
2. Regenerate the migration deployment allowlist from the actual 71-file directory.
3. Freeze the working tree and include every referenced production dependency; do not use `git add .`.
4. Run browser smoke tests for login, AI scan, collection quantity aggregation, marketplace balance payment, cancel, fulfillment and escrow release.
5. Explicitly choose whether to publish `beta-cr0110-release` or merge its reviewed commits to `master`.

### Current status

**NO-GO — the application should not be pushed or released while core anon RPC exposure remains and the final worktree allowlist is not frozen.**

WAITING CEO REVIEW
