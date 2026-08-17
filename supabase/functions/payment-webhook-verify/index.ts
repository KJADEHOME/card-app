// TASK-CR-0105-E: provider-signature verification boundary.
// No production keys are embedded. Secrets must be supplied by the deployment environment.
import { verifyRecordAndSettlePaymentCallback } from "./verify.mjs";
import { adminApiHeaders, resolveSecretApiKey } from "../_shared/supabase-api-keys.mjs";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SERVICE_ROLE_KEY = resolveSecretApiKey();
const MAX_BODY_BYTES = 256 * 1024;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
  });
}

function loadConfig() {
  let wechatPublicKeysBySerial = {};
  try {
    wechatPublicKeysBySerial = JSON.parse(Deno.env.get("WECHATPAY_PUBLIC_KEYS_JSON") || "{}");
  } catch {
    throw new Error("WECHAT_PUBLIC_KEYS_CONFIG_INVALID");
  }
  return {
    alipayPublicKeyPem: Deno.env.get("ALIPAY_PUBLIC_KEY_PEM") || "",
    alipayAppId: Deno.env.get("ALIPAY_APP_ID") || "",
    alipaySellerId: Deno.env.get("ALIPAY_SELLER_ID") || "",
    wechatPublicKeysBySerial,
    wechatApiV3Key: Deno.env.get("WECHATPAY_API_V3_KEY") || "",
    wechatMchId: Deno.env.get("WECHATPAY_MCH_ID") || "",
    wechatAppId: Deno.env.get("WECHATPAY_APP_ID") || "",
    maxTimestampSkewSeconds: 300,
  };
}

function repository() {
  const headers = { ...adminApiHeaders(SERVICE_ROLE_KEY), "Content-Type": "application/json" };
  return {
    async findByProviderTrade(provider: string, tradeNo: string) {
      const url = `${SUPABASE_URL}/rest/v1/payment_callbacks?provider=eq.${encodeURIComponent(provider)}&trade_no=eq.${encodeURIComponent(tradeNo)}&select=*&limit=1`;
      const response = await fetch(url, { headers });
      if (!response.ok) throw new Error("CALLBACK_LOOKUP_FAILED");
      const rows = await response.json();
      return rows[0] || null;
    },
    async insert(row: Record<string, unknown>) {
      const response = await fetch(`${SUPABASE_URL}/rest/v1/payment_callbacks`, {
        method: "POST",
        headers: { ...headers, Prefer: "return=representation" },
        body: JSON.stringify(row),
      });
      if (!response.ok) {
        const error = await response.json().catch(() => ({}));
        const wrapped = new Error("CALLBACK_INSERT_FAILED");
        // PostgREST returns the PostgreSQL SQLSTATE as code.
        // @ts-ignore custom error metadata
        wrapped.code = error.code;
        throw wrapped;
      }
      const rows = await response.json();
      return rows[0];
    },
    async updateVerification(id: string, patch: Record<string, unknown>) {
      const url = `${SUPABASE_URL}/rest/v1/payment_callbacks?id=eq.${encodeURIComponent(id)}&verify_status=eq.received`;
      const response = await fetch(url, {
        method: "PATCH",
        headers: { ...headers, Prefer: "return=representation" },
        body: JSON.stringify(patch),
      });
      if (!response.ok) throw new Error("CALLBACK_UPDATE_FAILED");
      const rows = await response.json();
      return rows[0] || null;
    },
    async settleVerifiedCallback(id: string) {
      const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/process_payment_success`, {
        method: "POST",
        headers,
        body: JSON.stringify({ p_callback_id: id }),
      });
      if (!response.ok) throw new Error("CALLBACK_SETTLEMENT_FAILED");
      return await response.json();
    },
  };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, reason: "METHOD_NOT_ALLOWED" }, 405);
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) return json({ ok: false, reason: "SERVICE_CONFIG_MISSING" }, 503);
  const declaredLength = Number(req.headers.get("content-length") || "0");
  if (declaredLength > MAX_BODY_BYTES) return json({ ok: false, reason: "PAYLOAD_TOO_LARGE" }, 413);

  let raw = "";
  let input;
  try {
    raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_BODY_BYTES) return json({ ok: false, reason: "PAYLOAD_TOO_LARGE" }, 413);
    input = JSON.parse(raw);
  } catch {
    return json({ ok: false, reason: "JSON_INVALID" }, 400);
  }

  try {
    const outcome = await verifyRecordAndSettlePaymentCallback(input, loadConfig(), repository());
    if (outcome.reason === "DUPLICATE_CONFLICT") return json(outcome, 409);
    // Deterministic business error: referenced payment order does not exist (FK 23503).
    // Returned as 422 (Unprocessable Entity) rather than 503, so callers do not mistake it
    // for a transient service outage and do not retry indefinitely.
    if (outcome.reason === "ORDER_NOT_FOUND") return json(outcome, 422);
    if (outcome.verified && !outcome.settled) return json(outcome, 503);
    return json(outcome, outcome.verified || outcome.idempotent ? 200 : 400);
  } catch (error) {
    // Preserve the SQLSTATE code (if any) in logs for future troubleshooting — previously the
    // top-level catch discarded error.code, forcing ad-hoc diagnostic deploys to inspect it.
    const code = error instanceof Error ? (error as unknown as { code?: string }).code ?? null : null;
    console.error("[payment-webhook-verify] fail closed", {
      message: error instanceof Error ? error.message : "unknown",
      code,
    });
    return json({ ok: false, verified: false, reason: "VERIFICATION_SERVICE_FAILED" }, 503);
  }
});
