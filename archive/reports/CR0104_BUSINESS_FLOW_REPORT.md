# CR-0104 Business Flow Report

Validation time: 2026-07-29 23:45:37 +08:00
Environment: Cardrealm Beta project confirmed by CR-0103-G
Overall result: **BLOCKED**

## Scope and constraint

Requested flow: registration -> login -> profile -> AI scan -> card save -> portfolio generation -> collection display -> marketplace read.

This task prohibits database modification. Registration, profile creation, card saving and portfolio generation are state-changing operations. No reusable Beta user JWT, E2E credentials or isolated pre-existing asset fixture was available. Those steps were not executed.

## Results

| Step | Evidence | Result |
|---|---|---|
| 1. User registration | Not run; would create Auth/database state | BLOCKED |
| 2. User login | No existing E2E account/session | BLOCKED |
| 3. Profile creation | Not run; database write prohibited | BLOCKED |
| 4. AI scan | Auth boundary online: no token returns 401; valid-user scan unavailable | BLOCKED |
| 5. Card save | Not run; database write prohibited | BLOCKED |
| 6. Portfolio generation | Not run; database write prohibited | BLOCKED |
| 7. Collection display | Static contract present; no authenticated fixture | BLOCKED |
| 8. Marketplace read | card_market HTTP 200; platform_store_list HTTP 200; UI view market_list_with_seller HTTP 404 | PARTIAL / FAIL |

## Read-only online evidence

| Check | Status | Data |
|---|---:|---|
| Supabase Auth health | 200 | PASS |
| ai-scan without Authorization | 401 | Auth boundary PASS |
| anonymous profiles | 401 | RLS boundary PASS |
| anonymous portfolio_items | 200 | zero rows |
| anonymous user_portfolio | 200 | zero rows |
| card_market | 200 | one-row limited probe returned |
| platform_store_list | 200 | one-row limited probe returned |
| market_list_with_seller | 404 | missing from PostgREST schema/API |
| consignment_list | 404 / PGRST205 | missing from PostgREST schema/API |

## Local regression evidence

- CR-0101 static business contracts: PASS.
- CR-0102-A authentication tests: PASS 3/3 plus ordering/service-role assertion.
- CR-0102-B source test corrected for anon insufficient_privilege.
- ai-scan repository source matches deployed v22 package hash.

## Required assertions

| Assertion | Result |
|---|---|
| Auth normal | PARTIAL PASS: health and security boundary pass; real login not tested |
| profiles RLS does not block normal user | BLOCKED: CR-0103-G verified own-row access, but no current user flow |
| ai-scan returns normally | BLOCKED: unauthenticated rejection passes; valid-user AI path not run |
| portfolio data is consistent | BLOCKED: no authenticated portfolio fixture or allowed write |
| Security fixes caused no business regression | NOT PROVEN |

## Findings

1. P1: no reusable isolated Beta test account/session and writes are prohibited, blocking the requested end-to-end flow.
2. P1: marketplace.html references market_list_with_seller, which returned HTTP 404.
3. P1: consignment_list returned PGRST205/404.
4. P2: Gemini, Storage and portfolio-generation integration were not exercised.
5. P2: collection rendering was not validated with a real owned asset.

## Decision

**BLOCKED**, not FAIL: the complete flow could not be executed within the no-database-modification boundary. Marketplace view availability is a concrete FAIL/P1 finding and requires a separate audit/fix task.