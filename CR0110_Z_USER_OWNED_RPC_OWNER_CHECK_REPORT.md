# CR-0110-Z User-Owned RPC Owner Check

Status: **DEPLOYED AND REMOTELY VERIFIED**

## Finding

Nine browser-facing `SECURITY DEFINER` functions trusted a client-provided `p_user_id` without comparing it to `auth.uid()`. An anonymous or signed-in caller could target another UUID, causing BOLA/IDOR exposure across points, assets, watchlists, consignments, pre-orders, and price synchronization.

## Remediation design

- Rename each deployed privileged implementation to a service-only `_internal` function.
- Recreate the original signature as an authenticated wrapper.
- Reject missing or mismatched identities with SQLSTATE `42501` before invoking the internal implementation.
- Preserve existing frontend RPC names, parameters, defaults, and result shapes.
- Use `SET search_path = ''` and schema-qualified calls in every wrapper.

## Validation status

- Repository dependency scan: complete.
- Remote deployed-definition audit: complete.
- Internal-name collision check: PASS (0/9 conflicts).
- Static contract test: **PASS (9/9)**.
- Remote transaction rollback dry-run: **PASS** — nine wrappers and nine internal ACLs verified; same-user read succeeded and a cross-user call was rejected with SQLSTATE `42501`.
- Rollback integrity: **PASS** — all nine original functions retained their pre-deployment anonymous grants and no new internal functions remained after rollback.
- Remote deployment: **PASS** — migration `20260809124623_user_owned_rpc_owner_check` is present in remote history.
- Remote ACL verification: **PASS (9/9 wrappers, 9/9 internals)**.
- Same-user authenticated compatibility: **PASS** using the read-only `get_listable_collections` path with a synthetic JWT subject.
- Cross-user denial: **PASS** using distinct synthetic JWT/target UUIDs.
- Security Advisor: **PASS for intended reduction** — anonymous-executable `SECURITY DEFINER` functions decreased from 59 to 50, exactly matching this nine-function batch. Remaining unrelated warnings are deferred.

## Release status

This batch is deployed and verified. CardRealm remains **NO-GO** while 50 anonymous-executable `SECURITY DEFINER` functions and other release gates remain unresolved.
