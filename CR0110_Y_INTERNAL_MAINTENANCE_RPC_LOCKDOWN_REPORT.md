# CR-0110-Y Internal Maintenance RPC Lockdown

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Scope

- Removes browser execution from 19 trigger, pricing-write, seed, snapshot, and maintenance functions.
- Keeps four order-state functions available to `authenticated`; their deployed definitions already enforce `auth.uid()` and order-party checks.
- Preserves `service_role` execution for trusted Edge Function and maintenance flows.
- Does not change function bodies, database data, frontend business logic, or Edge Function code.

## Dependency evidence

Repository-wide RPC usage scan found the price updater Edge Function calls maintenance functions with `SERVICE_ROLE_KEY`. No customer HTML/JS directly calls the 19 service-only functions. The four authenticated order functions are intentionally retained for signed-in users.

## Deferred owner-check batch

The following browser-used functions accept a client-provided user UUID but do not yet provide sufficient remote evidence of an internal `auth.uid()` owner check: `daily_signin`, `get_user_recommendations`, `get_user_asset_change`, `add_to_watchlist`, `sync_user_collections_prices`, `get_listable_collections`, `create_consignment_from_collection`, `cancel_consignment`, and `create_pre_order`. They are excluded from this migration and require wrapper/body hardening before anon removal.

## Validation

- Static contract test: **PASS** — 19 service-only and four authenticated-only contracts found.
- Remote transaction rollback dry-run: **PASS** — all 23 privilege assertions passed inside one transaction and the transaction returned `rolled_back=true`.
- Remote grants after deployment: **PASS (23/23)** — 19 functions deny `anon` and `authenticated` while retaining `service_role`; four user-bound order functions deny `anon` and retain `authenticated/service_role`.
- Remote migration history: **PASS** — `20260809123903_internal_maintenance_rpc_lockdown` exists remotely and the local filename was reconciled to the same version.
- Edge Function dependency: **PASS (static/status)** — deployed `price-updater` v24 is `ACTIVE`, and its repository source invokes the affected maintenance RPCs with `SERVICE_ROLE_KEY`.
- Live scheduled invocation after deployment: **NOT VERIFIED** — no maintenance job was manually triggered because it can mutate market data.
- Security Advisor: **PASS for intended reduction** — anonymous-executable `SECURITY DEFINER` functions decreased from 82 to 59, exactly matching the 23-function batch. Unrelated legacy findings remain for subsequent batches.

## Release decision

This batch has deployment and ACL evidence, but CardRealm remains **NO-GO** until the deferred owner-check functions are closed and the remaining release gates are verified.
