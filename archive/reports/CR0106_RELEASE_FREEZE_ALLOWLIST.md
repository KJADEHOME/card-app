# CR-0106 Release Freeze Commit Allowlist

- Generated: 2026-08-01 (Asia/Shanghai)
- Repository: CardRealm card-app
- Current branch: `release-beta-preparation`
- Current HEAD: `606f1ba`
- Remote baseline: `origin/master@8a2c264`
- Status: **ALLOWLIST PREPARED / GIT RECONCILIATION REQUIRED / NO COMMIT**

## 1. Already present on origin/master

Do not recommit these changes:

- `home.html` publishable-key switch
- `scripts/fetch-tcgdex-prices.js` hardcoded service-role cleanup
- Commit `3c2d7d9`: Pages clients publishable-key switch
- Commit `8a2c264`: service-role credential cleanup

`points.html` is not byte-equivalent to origin/master because the working tree
also contains unrelated historical UI changes. It requires separate diff review
and must not be included automatically.

## 2. Freeze-critical allowlist

These files are the minimum evidence/source set for the two migrations deployed
on 2026-08-01:

- `supabase/migrations/20260801122058_transaction_write_surface_lockdown.sql`
- `tests/cr0106_transaction_write_surface_test.sql`
- `supabase/migrations/20260801123516_product_catalog_write_surface_lockdown.sql`
- `tests/cr0106_product_catalog_write_surface_test.sql`
- `CR0106_LOCAL_FREEZE_REPORT.md`

Required deployment source history, to be reviewed as a separate atomic commit
before release:

- `supabase/migrations/0045_marketplace_transaction_gate.sql`
- `supabase/migrations/0049_auth_profile_sync.sql`
- `supabase/migrations/0050_profile_backfill.sql`
- `supabase/migrations/0051_portfolio_auto_sync.sql`
- `supabase/migrations/0052_portfolio_sync_idempotency.sql`
- `supabase/migrations/0053_portfolio_model_alignment.sql`
- `supabase/migrations/0054_marketplace_order_rpc_restore.sql`
- `supabase/migrations/0055_pay_with_balance_hardening.sql`
- `supabase/migrations/0056_fulfillment_escrow_hardening.sql`
- `supabase/migrations/0057_cancel_order_rpc.sql`
- `supabase/migrations/0058_cancel_order_rpc_fix.sql`
- `supabase/migrations/0059_payment_callbacks.sql`
- `supabase/migrations/0060_payment_callback_verification.sql`
- `supabase/migrations/0061_payment_success_internal.sql`

Associated payment/security runtime and tests require their own reviewed commit:

- `supabase/functions/_shared/`
- `supabase/functions/payment-webhook-verify/`
- `tests/cr0105d_payment_callbacks_test.sql`
- `tests/cr0105e_payment_callback_verify_db_test.sql`
- `tests/cr0105e_payment_webhook_verify_test.mjs`
- `tests/cr0105f_payment_success_internal_test.sql`

## 3. Migration hygiene allowlist

The tracked deletions from `supabase/migrations/` must be committed together
with their matching additions under `supabase/rollbacks/` or
`supabase/tests/`. Do not commit only one side of a move.

Move set:

- `0038_preflight_backup.md`
- `0044_financial_fk_safety_rollback.sql`
- `0048_profiles_rls_security_fix_rollback.sql`
- `MIGRATION_REGISTRY.md`
- `check_0035_critical.sql`
- `check_0035_status.sql`
- `cleanup_test_payment_data.sql`
- `fix_0035_field_mismatch.sql`
- `test_0038_sh003c_phase1.sql`
- `test_0044_financial_fk_safety.sql`
- `test_simulate_payment_flow.sql`

Also include:

- `.gitignore`
- `.env.example`
- `CR0106B_MIGRATION_HYGIENE_REPORT.md`
- `CR0106B_SECRET_AUDIT_REPORT.md`

## 4. Explicit exclusions

Do not stage automatically:

- `CR0106B_SECRET_ROTATION_REPORT.md` and
  `CR0106B_SECRET_ROTATION_FINAL_REPORT.md` because their conclusions are
  superseded by the completed Legacy key/JWT rotation.
- bulk historical `CR0103*`, `CR0104*`, `TASK_CR*`, and HTML audit reports;
- `release/` generated artifacts;
- deployment helpers such as `deploy_*.py`, `set_secret.py`,
  `set_price_updater_secrets.py`, and `scripts/supabase_sql.py`;
- root duplicate Edge Function sources
  `supabase-function-ai-scan.ts` and
  `supabase-function-ai-scan-fixed.ts`;
- any `.env`, `.env.local`, `*.secret`, cache, generated payload, or
  production credential file;
- unrelated frontend/UI changes until reviewed file-by-file.

## 5. Verification evidence

- Strict JWT scan: PASS
- `sb_secret_` / common API-secret scan: PASS
- `.env.example`: placeholders only
- `.gitignore`: covers `.env`, `.env.*`, `.env.local`, and `*.secret`
- Transaction migration remote verification: 16/16 PASS
- Catalog/price migration remote verification: 19/19 PASS
- Anonymous storefront/feed verification: 4/4 PASS
- Local regression: 3/3 PASS
- Commit/push performed in this step: NO

## 6. Remaining Git gate

Before any commit:

1. Reconcile `release-beta-preparation@606f1ba` with
   `origin/master@8a2c264` without discarding the dirty working tree.
2. Review `points.html` and all unrelated frontend diffs separately.
3. Stage only one allowlist group at a time.
4. Inspect `git diff --cached`, rerun secret scan and relevant tests.
5. Obtain explicit CEO authorization for each commit/push scope.

**WAITING CEO REVIEW**
