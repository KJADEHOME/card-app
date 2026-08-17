# CR-0110-AB User Order RPC Owner Check

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Scope

- Six user order, pre-order, merchandise and risk RPCs retain their public signatures but require `auth.uid() = p_user_id` before reaching service-only internal implementations.
- Legacy `purchase_consignment` and `purchase_consignment_safe` are removed from browser execution; the application uses `create_marketplace_order` as its transaction gate.
- `refresh_user_portfolio` becomes service-only because repository usage is limited to database/maintenance flows.

## Compatibility

Defaults, parameter names, result columns and result types are preserved for all six wrappers. Cross-user or unauthenticated calls fail with SQLSTATE `42501`.

## Validation

- Repository dependency audit: PASS.
- Internal-name collision audit: PASS (0/6).
- Static contract test: **PASS** — six wrappers and three direct service-only functions are present.
- Remote transaction rollback dry-run: **PASS** — 6/6 wrapper ACL/body checks and 9/9 internal/service-only ACL checks passed.
- Same-user read compatibility: **PASS** using `get_user_pre_orders` and a synthetic JWT subject.
- Cross-user denial: **PASS** with SQLSTATE `42501`.
- Rollback integrity: **PASS** — all nine originals retained anonymous execution and no new internal functions remained.
- Remote deployment: **PASS** — `20260809125923_user_order_rpc_owner_check` exists in migration history.
- Remote ACL verification: **PASS** — 6/6 authenticated owner wrappers and 9/9 service-only/internal functions.
- Post-deployment same-user compatibility and cross-user denial: **PASS** using the read-only pre-order path and synthetic JWT subjects.
- Security Advisor: **PASS for intended reduction** — anonymous-executable `SECURITY DEFINER` functions decreased from 35 to 26, exactly matching the nine closed public entry points.

## Release status

This batch is deployed and verified. CardRealm remains **NO-GO** pending remaining live/admin/public-read RPC classification.
