# CR-0110-AA Internal AI/Risk RPC Lockdown

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Scope

Fifteen internal AI cache, budget, rate-limit, risk, trade-frequency, snapshot, price-explanation and maintenance functions currently expose privileged `SECURITY DEFINER` execution to anonymous callers. This migration revokes `PUBLIC`, `anon`, and `authenticated`, while preserving `service_role`.

## Dependency evidence

- `ai-scan` calls cache, rate-limit, budget, cost-recording and risk functions using its trusted service client.
- `price-updater` calls `refresh_all_portfolios` using `SERVICE_ROLE_KEY`.
- Repository scanning found no browser HTML/JS invocation of the 15 functions.
- Internal database function-to-function calls remain executable by the function owner and do not require browser grants.

## Explicit exclusions

Public catalog and market-read functions are not included. User order, pre-order, live-session and merchandise functions require separate owner/role wrappers and are also excluded.

## Validation

- Static contract test: **PASS (15/15)**.
- Remote transaction rollback dry-run: **PASS (15/15)** — every target denied `anon` and `authenticated` while retaining `service_role` inside the transaction.
- Rollback integrity: **PASS** — all 15 deployed functions retained their original anonymous grants after rollback.
- Remote deployment: **PASS** — `20260809125221_internal_ai_risk_rpc_lockdown` is present in migration history.
- Remote ACL verification: **PASS (15/15 service-only)**.
- Edge dependency status: **PASS (status/static)** — `ai-scan` v32 and `price-updater` v24 are `ACTIVE`, and repository source uses `SERVICE_ROLE_KEY` for the affected calls.
- Live mutating invocation: **NOT VERIFIED** — no cache, cost, risk, snapshot, portfolio or market maintenance RPC was manually invoked.
- Security Advisor: **PASS for intended reduction** — anonymous-executable `SECURITY DEFINER` functions decreased from 50 to 35, exactly matching this batch.

## Release status

This batch is deployed and verified. CardRealm remains **NO-GO** until the remaining user/admin RPCs are hardened or explicitly accepted as public APIs.
