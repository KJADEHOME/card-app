# CR-0110-AD Public Read RPC Invoker Lockdown

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Classification

Ten catalog/market RPCs were temporarily switched to `SECURITY INVOKER` in independent remote transactions and successfully executed as the real `anon` role. They retain anonymous browsing while no longer bypassing RLS/table privileges.

Three functions are not legitimate public reads and become service-only:

- `get_daily_growth_stats` reads `auth.users`, platform-wide activity/assets/retention and writes `daily_growth_stats`.
- `get_market_dashboard` exposes AI estimates and aggregated user holdings/holder counts.
- `get_locked_cards` exposes internal price-lock reasons and control timestamps.

## Remote compatibility evidence

- Invoker + anon PASS: 10/10.
- Invoker blocked as designed by underlying permissions: `get_locked_cards`, `get_market_dashboard`.
- Post-test rollback integrity: 13/13 remained `SECURITY DEFINER` with anon execution before this migration is deployed.

## Frontend follow-up

`dashboard.html` no longer invokes `get_daily_growth_stats`; the internal growth section is hidden from the public dashboard. A static regression test prevents reintroducing the privileged RPC call.

## Expected result

Anonymous-executable `SECURITY DEFINER` findings should decrease from 13 to 0 without losing approved public catalog and market reads.

## Validation

- Static contract test: **PASS** — ten invoker and three service-only targets.
- Combined remote rollback dry-run: **PASS** — 10/10 invoker ACLs, 3/3 service-only ACLs and all ten real-anon calls passed in one transaction.
- Rollback integrity: **PASS** — transaction reported `rolled_back=true`; deployed state remains unchanged pending authorization.
- Deployment: **PASS** — `20260811090605_public_read_rpc_invoker_lockdown` exists in remote migration history.
- Post-deployment verification: **PASS** — 10/10 invoker functions, 3/3 service-only functions and all ten real-anon compatibility calls.
- Security Advisor: **PASS** — anonymous-executable `SECURITY DEFINER` findings decreased from 13 to **0**.

## Release status

This RPC program is deployed and verified. CardRealm remains **NO-GO** pending dashboard cleanup, payment proof and full release regression.
