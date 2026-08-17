# CR-0104-G Core Flow Revalidation Report

Date: 2026-07-30
Environment: Cardrealm Beta / staging target
Result: **BLOCKED**

## Executive conclusion

Core-flow revalidation did not start because the required profile fixes are not confirmed deployed.

- `0049_auth_profile_sync.sql`: local implementation exists; its report says **NOT DEPLOYED**.
- `0050_profile_backfill.sql`: local implementation exists; its report says **NOT EXECUTED**.
- No completed human-deployment record for either migration was found.
- Supabase CLI is unavailable locally and this worktree has no linked project reference, so remote migration history could not be independently queried through the CLI.

Creating a new Beta user before confirming 0049 would knowingly risk creating another Auth identity without a profile. No test account or test data was created.

## Prerequisite gate

| Prerequisite | Required | Evidence | Result |
|---|---|---|---|
| 0049 deployed | Yes | Local report: CODE COMPLETE / NOT DEPLOYED | BLOCKED |
| 0050 executed | Yes | Local report: CODE COMPLETE / NOT EXECUTED | BLOCKED |
| Remote migration history available | Yes | CLI unavailable; project not linked | NOT VERIFIED |
| Safe creation of a new Beta user | After 0049 | Deployment not confirmed | NOT ATTEMPTED |

## Requested flow results

| Step | Result | Evidence / reason |
|---|---|---|
| New user registration | NOT RUN | Stopped at migration prerequisite gate |
| `auth.users` row generated | NOT RUN | No test user created |
| `profiles` automatically generated | BLOCKED | 0049 deployment not confirmed |
| Login | NOT RUN | Depends on test account creation |
| AI scan | NOT RUN | Depends on authenticated test account |
| Card save | NOT RUN | Depends on successful scan/login flow |
| `user_collections` | NOT RUN | No test data written |
| `portfolio_items` | NOT RUN | No test data written |
| `user_portfolio` | NOT RUN | No test data written |
| Marketplace read | NOT REVALIDATED | Last CR-0104-E run returned HTTP 200 with an empty `secondary_market_list` result |
| `create_marketplace_order` | NOT REVALIDATED | Last CR-0104-E run returned HTTP 404; local 0045 deployment remains unconfirmed |

Historical results are included only as context and are not counted as CR-0104-G PASS evidence.

## Risks

| Risk | Severity | Beta blocking |
|---|---:|---:|
| New users may still be created without profiles | P1 | Yes |
| Existing Auth users may still lack profiles | P1 | Yes |
| AI/card/portfolio flow after profile fixes remains unverified | P1 | Yes |
| `create_marketplace_order` was previously unavailable | P1 | Yes for transaction creation |
| Marketplace catalog read was previously empty | P2 | Depends on expected Beta inventory |

## Required evidence before rerun

1. Record that 0049 was applied to the intended staging project.
2. Record 0050 `missing before`, `inserted`, and `missing after` notices, with `after = 0`.
3. Confirm remote migration history contains both versions.
4. Then create one uniquely named Beta user and execute the full flow once.

## Safety boundary

No code, database, RPC, AI logic, Auth user, test data, deployment, commit or push was changed by this task.
