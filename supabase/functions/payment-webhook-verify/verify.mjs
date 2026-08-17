const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

function result(ok, reason, normalized) {
  return { ok, verified: ok, reason: reason || null, normalized: normalized || null };
}

function cleanText(value, field) {
  if (typeof value !== "string" || !value.trim()) throw new Error("INVALID_" + field.toUpperCase());
  return value.trim();
}

function normalizeAmount(value) {
  const raw = typeof value === "number" ? String(value) : String(value || "").trim();
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(raw)) throw new Error("INVALID_AMOUNT");
  const [whole, fraction = ""] = raw.split(".");
  const minor = BigInt(whole) * 100n + BigInt((fraction + "00").slice(0, 2));
  if (minor <= 0n) throw new Error("INVALID_AMOUNT");
  return { decimal: `${whole}.${(fraction + "00").slice(0, 2)}`, minor };
}

function decodeBase64(value) {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function pemToDer(pem) {
  const base64 = cleanText(pem, "public_key")
    .replace(/-----BEGIN PUBLIC KEY-----/g, "")
    .replace(/-----END PUBLIC KEY-----/g, "")
    .replace(/\s+/g, "");
  return decodeBase64(base64);
}

async function importRsaPublicKey(pem) {
  return crypto.subtle.importKey(
    "spki", pemToDer(pem),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"],
  );
}

async function verifyRsa2(publicKeyPem, message, signature) {
  try {
    const key = await importRsaPublicKey(publicKeyPem);
    return crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5", key, decodeBase64(signature), textEncoder.encode(message),
    );
  } catch {
    return false;
  }
}

export function canonicalizeAlipayPayload(payload) {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) throw new Error("INVALID_PAYLOAD");
  return Object.keys(payload)
    .filter((key) => key !== "sign" && key !== "sign_type" && payload[key] !== null && payload[key] !== "")
    .sort()
    .map((key) => `${key}=${String(payload[key])}`)
    .join("&");
}

function stableJson(value) {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map(stableJson).join(",")}]`;
  return `{${Object.keys(value).sort().map((key) => `${JSON.stringify(key)}:${stableJson(value[key])}`).join(",")}}`;
}

function compareCommon(input, signed) {
  const expectedAmount = normalizeAmount(input.amount);
  const signedAmount = normalizeAmount(signed.amount);
  if (signed.payment_no !== input.payment_no) return "PAYMENT_NO_MISMATCH";
  if (signed.trade_no !== input.trade_no) return "TRADE_NO_MISMATCH";
  if (signedAmount.minor !== expectedAmount.minor) return "AMOUNT_MISMATCH";
  if (signed.currency !== input.currency) return "CURRENCY_MISMATCH";
  return null;
}

async function verifyAlipay(input, config) {
  if (!config.alipayPublicKeyPem || !config.alipayAppId || !config.alipaySellerId) {
    return result(false, "ALIPAY_CONFIG_MISSING");
  }
  const payload = input.payload;
  let canonical;
  try { canonical = canonicalizeAlipayPayload(payload); } catch { return result(false, "PAYLOAD_INVALID"); }
  if (!await verifyRsa2(config.alipayPublicKeyPem, canonical, input.signature)) {
    return result(false, "SIGNATURE_INVALID");
  }
  if (payload.app_id !== config.alipayAppId) return result(false, "MERCHANT_APP_MISMATCH");
  if (payload.seller_id !== config.alipaySellerId) return result(false, "MERCHANT_ID_MISMATCH");
  if (!new Set(["TRADE_SUCCESS", "TRADE_FINISHED"]).has(payload.trade_status)) {
    return result(false, "PAYMENT_NOT_SUCCESSFUL");
  }
  const signed = {
    payment_no: String(payload.out_trade_no || ""),
    trade_no: String(payload.trade_no || ""),
    amount: String(payload.total_amount || ""),
    currency: String(payload.currency || "CNY"),
  };
  let mismatch;
  try { mismatch = compareCommon(input, signed); } catch { return result(false, "SIGNED_AMOUNT_INVALID"); }
  if (mismatch) return result(false, mismatch);
  return result(true, null, { ...signed, provider: "alipay", provider_status: payload.trade_status });
}

async function decryptWechatResource(resource, apiV3Key) {
  if (!resource || resource.algorithm !== "AEAD_AES_256_GCM") throw new Error("WECHAT_RESOURCE_INVALID");
  const keyBytes = textEncoder.encode(cleanText(apiV3Key, "wechat_api_v3_key"));
  if (keyBytes.length !== 32) throw new Error("WECHAT_API_V3_KEY_INVALID");
  const key = await crypto.subtle.importKey("raw", keyBytes, "AES-GCM", false, ["decrypt"]);
  const plaintext = await crypto.subtle.decrypt({
    name: "AES-GCM",
    iv: textEncoder.encode(cleanText(resource.nonce, "resource_nonce")),
    additionalData: textEncoder.encode(String(resource.associated_data || "")),
    tagLength: 128,
  }, key, decodeBase64(cleanText(resource.ciphertext, "resource_ciphertext")));
  return JSON.parse(textDecoder.decode(plaintext));
}

async function verifyWechat(input, config) {
  const payload = input.payload;
  if (!payload || typeof payload !== "object" || typeof payload.body !== "string") return result(false, "PAYLOAD_INVALID");
  const timestamp = Number(payload.timestamp);
  const nonce = String(payload.nonce || "");
  const serial = String(payload.serial || "");
  if (!Number.isInteger(timestamp) || !nonce || !serial) return result(false, "WECHAT_HEADERS_INVALID");
  const now = Number(config.nowEpochSeconds ?? Math.floor(Date.now() / 1000));
  const maxSkew = Number(config.maxTimestampSkewSeconds ?? 300);
  if (Math.abs(now - timestamp) > maxSkew) return result(false, "TIMESTAMP_EXPIRED");
  const publicKeyPem = config.wechatPublicKeysBySerial?.[serial];
  if (!publicKeyPem || !config.wechatApiV3Key || !config.wechatMchId || !config.wechatAppId) return result(false, "WECHAT_CONFIG_MISSING");
  const message = `${timestamp}\n${nonce}\n${payload.body}\n`;
  if (!await verifyRsa2(publicKeyPem, message, input.signature)) return result(false, "SIGNATURE_INVALID");
  let transaction;
  try {
    const body = JSON.parse(payload.body);
    transaction = await decryptWechatResource(body.resource, config.wechatApiV3Key);
  } catch {
    return result(false, "WECHAT_DECRYPT_FAILED");
  }
  if (transaction.mchid !== config.wechatMchId) return result(false, "MERCHANT_ID_MISMATCH");
  if (transaction.appid !== config.wechatAppId) return result(false, "MERCHANT_APP_MISMATCH");
  if (transaction.trade_state !== "SUCCESS") return result(false, "PAYMENT_NOT_SUCCESSFUL");
  let minor;
  try { minor = BigInt(transaction.amount?.total); } catch { return result(false, "SIGNED_AMOUNT_INVALID"); }
  if (minor <= 0n) return result(false, "SIGNED_AMOUNT_INVALID");
  const signed = {
    payment_no: String(transaction.out_trade_no || ""),
    trade_no: String(transaction.transaction_id || ""),
    amount: `${minor / 100n}.${String(minor % 100n).padStart(2, "0")}`,
    currency: String(transaction.amount?.currency || ""),
  };
  let mismatch;
  try { mismatch = compareCommon(input, signed); } catch { return result(false, "SIGNED_AMOUNT_INVALID"); }
  if (mismatch) return result(false, mismatch);
  return result(true, null, { ...signed, provider: "wechat", provider_status: transaction.trade_state, serial });
}

export async function verify_payment_callback(input, config = {}) {
  try {
    const provider = cleanText(input?.provider, "provider").toLowerCase();
    const normalizedInput = { ...input, provider,
      trade_no: cleanText(input.trade_no, "trade_no"),
      payment_no: cleanText(input.payment_no, "payment_no"),
      currency: cleanText(input.currency, "currency").toUpperCase(),
      signature: cleanText(input.signature, "signature") };
    normalizeAmount(normalizedInput.amount);
    if (!normalizedInput.payload || typeof normalizedInput.payload !== "object") return result(false, "PAYLOAD_INVALID");
    if (provider === "alipay") return verifyAlipay(normalizedInput, config);
    if (provider === "wechat") return verifyWechat(normalizedInput, config);
    return result(false, "PROVIDER_UNSUPPORTED");
  } catch (error) {
    return result(false, error?.message || "INPUT_INVALID");
  }
}

function exactDuplicate(existing, input) {
  return existing.payment_no === input.payment_no
    && normalizeAmount(existing.amount).minor === normalizeAmount(input.amount).minor
    && existing.currency === input.currency.toUpperCase()
    && existing.signature === input.signature
    && stableJson(existing.raw_payload) === stableJson(input.payload);
}

export async function verifyAndRecordPaymentCallback(input, config, repository) {
  let normalizedInput;
  try {
    normalizedInput = {
      ...input,
      provider: cleanText(input?.provider, "provider").toLowerCase(),
      trade_no: cleanText(input?.trade_no, "trade_no"),
      payment_no: cleanText(input?.payment_no, "payment_no"),
      amount: normalizeAmount(input?.amount).decimal,
      currency: cleanText(input?.currency, "currency").toUpperCase(),
      signature: cleanText(input?.signature, "signature"),
    };
  } catch (error) {
    return { ...result(false, error?.message || "INPUT_INVALID"), idempotent: false, callback_id: null };
  }

  let callback = await repository.findByProviderTrade(normalizedInput.provider, normalizedInput.trade_no);

  if (callback && !exactDuplicate(callback, normalizedInput)) {
    return { ok: false, verified: false, idempotent: false, reason: "DUPLICATE_CONFLICT", callback_id: callback.id };
  }

  if (callback && (callback.verify_status === "verified" || callback.verify_status === "rejected")) {
    const verified = callback.verify_status === "verified";
    return {
      ok: verified,
      verified,
      idempotent: true,
      reason: verified ? null : callback.failed_reason,
      callback_id: callback.id,
      normalized: null,
    };
  }

  const verification = await verify_payment_callback(normalizedInput, config);

  if (!callback) {
    const received = {
      provider: normalizedInput.provider,
      trade_no: normalizedInput.trade_no,
      payment_no: normalizedInput.payment_no,
      order_id: normalizedInput.order_id || null,
      amount: normalizedInput.amount,
      currency: normalizedInput.currency,
      raw_payload: normalizedInput.payload,
      signature: normalizedInput.signature,
      verify_status: "received",
      callback_status: "pending",
      verified_at: null,
      failed_reason: null,
    };
    try {
      callback = await repository.insert(received);
    } catch (error) {
      const code = error?.code || null;
      // Foreign-key violation (SQLSTATE 23503): the referenced payment order does not exist.
      // This is a *deterministic business error*, not an infrastructure outage — so it must NOT
      // collapse into the opaque VERIFICATION_SERVICE_FAILED (HTTP 503) at the top-level catch.
      if (code === "23503") {
        console.error("[payment-webhook-verify] insert FK violation (order not found)", {
          code,
          provider: normalizedInput.provider,
          payment_no: normalizedInput.payment_no,
          trade_no: normalizedInput.trade_no,
        });
        return { ok: false, verified: false, idempotent: false, reason: "ORDER_NOT_FOUND", callback_id: null };
      }
      if (code !== "23505") throw error;
      callback = await repository.findByProviderTrade(normalizedInput.provider, normalizedInput.trade_no);
      if (!callback || !exactDuplicate(callback, normalizedInput)) {
        return { ok: false, verified: false, idempotent: false, reason: "DUPLICATE_CONFLICT", callback_id: callback?.id || null };
      }
    }
  }

  const wasTerminal = callback.verify_status === "verified" || callback.verify_status === "rejected";
  if (!wasTerminal) {
    const patch = verification.ok
      ? { verify_status: "verified", callback_status: "pending", verified_at: new Date().toISOString(), failed_reason: null }
      : { verify_status: "rejected", callback_status: "failed", verified_at: null, failed_reason: verification.reason };
    const updated = await repository.updateVerification(callback.id, patch);
    callback = updated || await repository.findByProviderTrade(normalizedInput.provider, normalizedInput.trade_no);
  }

  const verified = verification.ok && callback?.verify_status === "verified";
  return {
    ok: verified,
    verified,
    idempotent: wasTerminal,
    reason: verified ? null : verification.reason,
    callback_id: callback?.id || null,
    normalized: verification.normalized,
  };
}

export async function verifyRecordAndSettlePaymentCallback(input, config, repository) {
  const verification = await verifyAndRecordPaymentCallback(input, config, repository);
  if (!verification.verified) {
    return { ...verification, settled: false, settlement: null };
  }
  if (!verification.callback_id || typeof repository.settleVerifiedCallback !== "function") {
    return {
      ...verification,
      ok: false,
      settled: false,
      settlement: null,
      reason: "SETTLEMENT_SERVICE_MISSING",
    };
  }

  const settlement = await repository.settleVerifiedCallback(verification.callback_id);
  const settled = settlement?.success === true;
  return {
    ...verification,
    ok: settled,
    settled,
    settlement: settlement || null,
    reason: settled ? null : String(settlement?.code || "SETTLEMENT_FAILED"),
  };
}
