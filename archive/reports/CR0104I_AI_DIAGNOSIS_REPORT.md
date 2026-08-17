# CR-0104-I AI Scan Business Diagnosis Report

Date: 2026-07-30
Scope: Read-only diagnosis
Status: **DIAGNOSIS COMPLETE WITH LOG ACCESS BLOCKED**

## Executive conclusion

The CR-0104-G-RETRY result does not show an ai-scan infrastructure failure. The request passed authentication and image validation, reached the AI classification path, and returned a schema-compatible classification:

- HTTP 200
- response envelope `success=true`
- image hash present
- `card_type=UNKNOWN`
- `status=failed`
- confidence `0.1`

The test input was the repository fixture `platform-qrcode.jpg`, which is a platform QR-code image rather than a trading-card image. `UNKNOWN` with low confidence is consistent with the prompt's required behavior for a non-card/unrecognizable input.

The most likely cause is therefore **invalid business test input**, not upload, Gemini transport, response parsing or persistence failure.

## 1. Edge Function logs

Supabase Dashboard/Edge Function logs could not be accessed in this environment:

- no browser control session was available;
- no Supabase CLI or linked project was available;
- no Management API access token was present.

Accordingly, exact log lines for Gemini model status, latency and raw response are **NOT VERIFIED**. No secret was requested, read or modified.

### What can be inferred from the external response and deployed v22 source

| Question | Evidence-based conclusion |
|---|---|
| Did the request pass Auth? | Yes. Invalid Auth would return HTTP 401, not the observed HTTP 200 classification. |
| Did image validation pass? | Yes. Invalid MIME, magic bytes or size would return HTTP 400 and no image hash. |
| Was image hashing successful? | Yes. `image_hash` was present. |
| Did Gemini return usable classification JSON? | Very likely yes. `UNKNOWN` plus confidence `0.1` differs from both total-Gemini-error and default parse-failure paths. |
| Did Gemini time out? | No evidence of timeout. A fetch exception would set the result to `ERROR`, not the observed `UNKNOWN`. Exact latency log remains unavailable. |
| Was JSON parsing successful? | Very likely yes. The default before parsing is `UNKNOWN` with confidence `0.0`; the observed `0.1` indicates parsed model data. |

These Gemini conclusions are source-derived inference, not a substitute for the unavailable server logs.

## 2. Image input chain

The requested conceptual chain does not match the current frontend implementation.

Actual scan path:

1. Browser reads/captures an image.
2. Browser extracts base64.
3. Browser sends `{ image: base64Image }` directly to `/functions/v1/ai-scan`.
4. Edge Function validates size, MIME assumption and magic bytes.
5. Edge Function sends inline base64 image data to Gemini.

Storage path occurs later, when the user saves the scan result:

1. `uploadImageToStorage(previewUrl, userId)` uploads to the `card-scans` bucket.
2. The frontend calls `getPublicUrl(fileName)`.
3. That URL is supplied to `complete_card_entry` as `p_card_image`.

Therefore ai-scan does **not** fetch a public or signed Storage URL. Storage cannot explain the observed classification result.

The CR-0104-G-RETRY diagnostic probe also sent the image base64 directly and saved the fallback record without a Storage URL. This matched the Edge Function API contract but did not exercise Storage upload.

## 3. AI response format

The deployed source requests Gemini JSON with:

- `type`: `TCG`, `NON_TCG` or `UNKNOWN`
- `confidence`: number
- `card_name`: string
- `game`: string
- `suggested_cards`: string array
- `reason`: string

Required fields are `type`, `confidence`, `card_name`, and `game`.

The Edge Function maps Gemini `type` to API `card_type`, and derives:

- `success` for sufficiently confident TCG;
- `partial` for NON_TCG or low-confidence TCG;
- `failed` for UNKNOWN or AI errors.

Observed `UNKNOWN`, confidence `0.1`, and `failed` are internally consistent with this schema and state mapping. There is no evidence of a schema mismatch in this request.

## 4. Failure-position assessment

| Candidate | Result | Reason |
|---|---|---|
| A. Image upload/input | PASS for ai-scan | Valid JPEG bytes were accepted and hashed. Storage was not part of the scan request. |
| B. Gemini call | PASS inferred / logs unavailable | Response characteristics indicate model-produced classification data. Exact model HTTP status needs server logs. |
| C. AI response parsing | PASS inferred | Confidence changed from default `0.0` to `0.1`; output matches schema. |
| D. Data save | PASS | `complete_card_entry` created the collection successfully. |

No technical failure can be assigned to A-D from available evidence. The business test failed at the **input suitability/classification outcome boundary**: a QR-code fixture was submitted to a trading-card classifier, and the classifier returned UNKNOWN as designed.

## 5. Risks and remaining evidence gaps

| Item | Severity |
|---|---:|
| Prior test used a non-card image and cannot validate card-recognition accuracy | P1 test-coverage gap |
| Gemini server logs remain unavailable | P2 evidence gap |
| Storage upload/public URL path was not exercised by the retry probe | P2 test-coverage gap |
| Edge Function fetch has no explicit application-level timeout control in reviewed source | P2 resilience observation |

## 6. Recommended next validation

Without changing code:

1. Use a clear, front-facing, real TCG card photo in JPEG/PNG format.
2. Capture Edge logs around a single request, including primary/fallback model status and classification line.
3. Record the response fields and confirm `card_type`, confidence, card name and game.
4. Separately exercise the frontend save action to verify Storage upload and saved public URL.

## Boundaries

No code, Gemini prompt/logic, Edge Function, database, RPC, migration or secret was modified. No commit or push was performed.
