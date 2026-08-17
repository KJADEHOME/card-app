# CR-0106 CardRealm Local Freeze Closure Report

- Audit time: 2026-08-01 (Asia/Shanghai)
- Project: Cardrealm Beta Release Preparation
- Scope: local closure and freeze evidence
- Status: **LOCAL FREEZE READY / WAITING CEO REVIEW**
- Git: no commit, no push

## 1. Executive result

The payment/order/escrow direct-write P0 is closed in production by
`20260801122630_transaction_write_surface_lockdown`.

A follow-up audit found and closed a separate production P0 on catalog and price
surfaces. `20260801124633_product_catalog_write_surface_lockdown` removes
direct client writes to platform-owned catalog and price tables, protects
internal cost data, and preserves ownership-scoped consignment CRUD.

Remote verification is 19/19 PASS and anonymous storefront/feed compatibility
is 4/4 PASS. The local release evidence is ready for CEO review.

## 2. Production evidence already closed

Migration history contains:

- Version: `20260801122630`
- Name: `transaction_write_surface_lockdown`
- Local source:
  `supabase/migrations/20260801122058_transaction_write_surface_lockdown.sql`
- SHA256:
  `72B4A6344521646CC50C46B2FE0B8E6BCCE39033FEAB0995D674430B7225FCA7`

Remote verification: 16/16 PASS.

Confirmed outcomes:

- anon/authenticated cannot directly write orders or payment_orders.
- authenticated cannot directly write escrow_records or escrow_transactions.
- process_payment_success(uuid) is service_role-only.
- create/pay/cancel RPC execute grants remain available to authenticated.
- price_activity_stats has RLS enabled and forced.

## 3. Newly discovered production P0

Current remote state before the follow-up migration:

- anon/authenticated have table write privileges on card_market.
- anon/authenticated have table write privileges on sealed_products.
- anon/authenticated have table write privileges on platform_cards.
- anon/authenticated have table write privileges on merchandise.
- anon can write consignments at the table ACL layer.
- eight postgres-owned views are readable by anon/authenticated without
  security_invoker.
- primary_market_store and three_tier_product_catalog expose cost-price fields.
- v_mark_price_diagnostic exposes internal pricing weights.

Impact:

- Direct price/catalog mutation can bypass internal admin/service RPCs.
- Internal cost and pricing-model data is exposed through the Data API.
- RLS alone does not replace least-privilege table and column grants.

## 4. Local follow-up fix

Files:

- `supabase/migrations/20260801123516_product_catalog_write_surface_lockdown.sql`
- `tests/cr0106_product_catalog_write_surface_test.sql`

The migration:

- revokes client writes to platform-owned price/catalog tables;
- removes unsafe card_market public write policies;
- removes redundant public-role service write policies;
- keeps authenticated owner-scoped consignment CRUD used by sell.html;
- removes anon consignment writes and authenticated TRUNCATE;
- revokes base-table SELECT and grants only safe storefront columns;
- hides cost and diagnostic views from clients;
- changes four public feed/storefront views to security_invoker;
- retains secondary_market_list as an intentional, limited public projection
  because it joins the non-public profiles username.

SHA256:

- Migration:
  `D79791DC33204DC5801C876CF8DFC72AF0C62B028840FB19C89C97D502F13959`
- Verification:
  `025C7BF65106CCC35B44CD28EFEC9D3D4055465D4052B5B8B682CBE927ACD640`

## 5. Verification

Static validation:

- git diff --check: PASS
- trading-flow-validation-test.js: PASS
- cr0105e_payment_webhook_verify_test.mjs: PASS
- supabase_api_keys_test.mjs: PASS

Transactional remote dry-run:

- migration executed inside BEGIN/ROLLBACK: PASS
- permission and policy assertions: 19/19 PASS
- anon storefront/feed read compatibility: 4/4 PASS
- post-rollback state restored: PASS
- deployed migration version: `20260801124633`
- persistent production migration: PASS

## 6. Supabase Advisor disposition

Resolved by the already deployed transaction migration:

- price_activity_stats RLS-disabled error is gone.
- Advisor now reports RLS enabled with no policy; this is intentional because
  anon/authenticated have no table access and service_role owns internal access.

Follow-up migration addresses seven of eight SECURITY DEFINER view findings.
`secondary_market_list` remains intentionally privileged and must stay on the
risk register until replaced by a dedicated public seller projection.

Numerous mutable-search_path warnings remain across historical functions.
Critical payment/order RPCs were individually verified as SECURITY DEFINER with
an empty search_path and least-privilege execute ACL. The remaining historical
warnings require a separate dependency-bounded hardening task and must not be
bulk rewritten during release freeze.

Advisor references:

- https://supabase.com/docs/guides/database/database-linter?lint=0010_security_definer_view
- https://supabase.com/docs/guides/database/database-linter?lint=0011_function_search_path_mutable
- https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy

## 7. Freeze gates

Completed deployment gates:

1. Follow-up production migration deployed.
2. Production permission verification: 19/19 PASS.
3. Anonymous storefront/feed smoke: 4/4 PASS.
4. Supabase Security Advisor re-run and residual findings classified.
5. Deployment version and hashes recorded.
6. Future commit allowlist prepared separately.

Not authorized or performed:

- no additional production deployment;
- no commit;
- no push;
- no production secret access;
- no payment transaction.

**WAITING CEO REVIEW**

## 8. Post-deployment closure update

- Deployed migration version: `20260801124633`
- Migration name: `product_catalog_write_surface_lockdown`
- Migration SHA256: `D79791DC33204DC5801C876CF8DFC72AF0C62B028840FB19C89C97D502F13959`
- Remote permission/policy verification: 19/19 PASS
- Anonymous storefront/feed compatibility: 4/4 PASS
- Migration history registration: PASS
- Security Advisor after deployment:
  - `rls_disabled_in_public`: 0
  - `security_definer_view`: 1 (`secondary_market_list`, registered exception)
  - `function_search_path_mutable`: 77 historical warnings
  - `rls_enabled_no_policy`: 10 information notices
- Production payment/order critical RPC search_path and execute ACL: previously verified PASS
- Git commit/push: NOT PERFORMED
