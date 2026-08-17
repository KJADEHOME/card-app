# CR-0104-J Real Card AI Validation Report

Date: 2026-07-30
Environment: Cardrealm Beta Supabase
Overall result: **FAIL**

## Executive conclusion

Real-card AI recognition works when supplied with a clear single-card JPEG matching the deployed input contract.

The final validation used a Scryfall Black Lotus front image and achieved:

- Storage upload and public retrieval: PASS
- ai-scan request: HTTP 200
- Gemini business result: `success`
- card type: `TCG`
- card name: `Black Lotus`
- series/game: `Magic: The Gathering`
- confidence: `1.0`
- image hash: present
- `user_collections` save: PASS
- `portfolio_items`: zero rows, FAIL

The requested end-to-end closure therefore remains FAIL at portfolio generation, despite successful real-card recognition and collection persistence.

## Test input

Final successful AI input:

- Card: Black Lotus
- Metadata source: `https://api.scryfall.com/cards/named?exact=Black%20Lotus`
- Format: JPEG
- Content type: `image/jpeg`
- Size: 86,171 bytes
- JPEG magic bytes: PASS
- Presentation: clear, front-facing, single trading card

No QR code, logo, packaging or non-card image was used for the successful validation.

## Final successful run

- Run ID: `ms6bnxzoeaf46d`
- Test user ID: `4e670e14-9651-4877-86dd-5fd326b2508e`
- Collection ID: `c07cb5f1-c5d5-4af8-b593-5eed65f66d9e`

Credentials were generated in process memory and were not written to disk or this report.

## Validation results

| Step | Observed result | Classification |
|---|---|---|
| Image download/input validation | HTTP 200, JPEG, valid magic bytes | PASS |
| Upload to `card-scans` | HTTP 200 | PASS |
| Public image retrieval | HTTP 200 | PASS |
| Authenticated ai-scan | HTTP 200, envelope success=true | PASS |
| Gemini classification | `TCG`, business status `success` | PASS |
| Image fingerprint | Present | PASS |
| Save through `complete_card_entry` | HTTP 200, success=true | PASS |
| `user_collections` | One row, owner matched, source `AI_SCAN` | PASS |
| Saved public image URL | Matched uploaded object | PASS |
| `portfolio_items` | HTTP 200, zero rows | FAIL |

## Recognition fields

| Requested field | Returned value | Assessment |
|---|---|---|
| `card_name` | `Black Lotus` | PASS |
| `series` | `Magic: The Gathering` via the response `game` field | PASS as current compatibility mapping; this is game/franchise, not set edition |
| `rarity` | `N` | PRESENT but not AI-derived; deployed function hard-codes the compatibility value |
| `player` | absent / null | NOT SUPPORTED by current Gemini response schema |
| `confidence` | `1.0` | PASS |

The deployed Gemini schema requests `type`, `confidence`, `card_name`, `game`, `suggested_cards`, and `reason`. It does not request `series`, `rarity`, or `player`. The API later maps `game` to the compatibility `series` field and always returns `rarity=N`.

## Saved collection

The created `user_collections` row contained:

- card name: `Black Lotus`
- series: `Magic: The Gathering`
- rarity: `N`
- source: `AI_SCAN`
- owner: matched the authenticated test user
- card image: matched the uploaded Storage public URL

## Portfolio result

The authenticated `portfolio_items` query returned HTTP 200 with zero rows. Successful collection creation does not currently produce an observable portfolio item in the tested flow.

No synchronization or repair RPC was invoked; the task required validation without modifying RPC or business behavior.

## PNG contract finding

Before the successful JPEG run, the same validation used a real Pokémon Base Set Charizard PNG from `https://images.pokemontcg.io/base1/4.png`.

Two existing-contract behaviors were observed:

1. Raw PNG base64, matching current frontend behavior, returned HTTP 400 `MAGIC_MISMATCH` because no data URI prefix causes the Edge Function to assume JPEG.
2. Prefixing `data:image/png;base64,` passed MIME/magic validation, but hash computation failed because the deployed hash function attempts to decode the entire prefixed string.

This is a P1 format-compatibility defect for PNG uploads. It was diagnosed only; no code or Gemini configuration was changed.

## Risks

| Finding | Severity | Beta impact |
|---|---:|---:|
| JPEG real-card recognition works accurately | PASS | Positive evidence |
| Collection does not generate `portfolio_items` | P1 | Blocks asset closure |
| PNG frontend/Edge input contract is inconsistent | P1 | Blocks supported PNG uploads |
| `player` is absent from AI schema | P2 | Requested field unavailable |
| `rarity` is fixed to `N`, not recognized | P2 | Field quality gap |
| `series` currently represents game/franchise, not edition | P2 | Data-model ambiguity |

## Test data retained

Three isolated Beta users and related Storage/collection fixtures were created during format diagnosis and final validation. Cleanup was not performed because deletion was not authorized.

## Decision

**FAIL — real JPEG card recognition and collection persistence pass, but portfolio generation fails and PNG input remains incompatible.**

## Boundaries

No source code, Gemini prompt/configuration, Edge Function, database schema, RPC definition or secret was modified. No commit or push was performed.
