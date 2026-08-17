# CR-0110-AC Live, Developer and Legacy Admin RPC Lockdown

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Scope

- Five watch/live RPCs retain their API signatures behind `auth.uid()` owner wrappers.
- Six developer RPCs already containing `auth.uid()` authorization lose anonymous execution and retain authenticated/service access.
- Legacy token-based `admin_publish_card` and unguarded `dev_update_task_status` become service-only.
- The active admin publishing page uses the newer tokenless, authenticated `admin_publish_card` overload and is not targeted.

## Expected result

Anonymous-executable `SECURITY DEFINER` functions should decrease from 26 to 13. The remaining 13 are public market/catalog read APIs and require a separate `SECURITY INVOKER` assessment.

## Validation

- Repository dependency audit: PASS.
- Internal-name collision check: PASS (0/5).
- Static contract test: **PASS** — five wrappers, six authenticated developer functions and two service-only entry points.
- Remote rollback dry-run: **PASS** — 5/5 wrappers, 7/7 internal/service-only objects and 6/6 developer ACLs verified.
- Same-user watch query compatibility: **PASS** with a synthetic JWT subject.
- Cross-user denial: **PASS** with SQLSTATE `42501`.
- Rollback integrity: **PASS** — all 13 original public entry points retained their current anonymous grants and no new internal functions remained.
- Deployment: **PASS** — `20260811085901_live_dev_admin_rpc_lockdown` exists in remote migration history.
- Post-deployment ACL: **PASS** — 5/5 wrappers, 7/7 service-only/internal functions and 6/6 authenticated developer functions.
- Post-deployment identity tests: **PASS** — same-user watch read succeeded and cross-user access returned `42501`.
- Security Advisor: **PASS for intended reduction** — anonymous-executable `SECURITY DEFINER` functions decreased from 26 to 13.

## Release status

This batch is deployed and verified. CardRealm remains **NO-GO** until the public read surface, payment flow and full release regression are verified.
