import assert from "node:assert/strict";
import { generateKeyPairSync, sign, createCipheriv, webcrypto } from "node:crypto";

if (!globalThis.crypto) globalThis.crypto = webcrypto;
const {
  canonicalizeAlipayPayload,
  verify_payment_callback,
  verifyAndRecordPaymentCallback,
  verifyRecordAndSettlePaymentCallback,
} = await import("../supabase/functions/payment-webhook-verify/verify.mjs");

function keyPair() {
  const pair = generateKeyPairSync("rsa", { modulusLength: 2048 });
  return {
    privateKey: pair.privateKey,
    publicPem: pair.publicKey.export({ type: "spki", format: "pem" }).toString(),
  };
}

function rsa2(privateKey, message) {
  return sign("RSA-SHA256", Buffer.from(message), privateKey).toString("base64");
}

const alipayKeys = keyPair();
const alipayPayload = {
  app_id: "sandbox-app",
  seller_id: "sandbox-seller",
  out_trade_no: "PAY-CR0105E-ALI",
  trade_no: "ALI-TRADE-CR0105E",
  total_amount: "100.00",
  currency: "CNY",
  trade_status: "TRADE_SUCCESS",
};
const alipayInput = {
  provider: "alipay",
  trade_no: "ALI-TRADE-CR0105E",
  payment_no: "PAY-CR0105E-ALI",
  amount: "100.00",
  currency: "CNY",
  payload: alipayPayload,
  signature: rsa2(alipayKeys.privateKey, canonicalizeAlipayPayload(alipayPayload)),
};
const alipayConfig = {
  alipayPublicKeyPem: alipayKeys.publicPem,
  alipayAppId: "sandbox-app",
  alipaySellerId: "sandbox-seller",
};

const alipayOk = await verify_payment_callback(alipayInput, alipayConfig);
assert.equal(alipayOk.verified, true, "valid Alipay RSA2 fixture should verify");
const alipayBad = await verify_payment_callback({ ...alipayInput, signature: "invalid" }, alipayConfig);
assert.equal(alipayBad.reason, "SIGNATURE_INVALID", "bad Alipay signature must fail closed");
const alipayAmountMismatch = await verify_payment_callback({ ...alipayInput, amount: "99.00" }, alipayConfig);
assert.equal(alipayAmountMismatch.reason, "AMOUNT_MISMATCH", "signed Alipay amount must match input");

const wechatKeys = keyPair();
const wechatApiV3Key = "0123456789abcdef0123456789abcdef";
const wechatNonce = "nonce-12byte";
const associatedData = "transaction";
const transaction = {
  mchid: "sandbox-mch",
  appid: "sandbox-wx-app",
  out_trade_no: "PAY-CR0105E-WX",
  transaction_id: "WX-TRADE-CR0105E",
  trade_state: "SUCCESS",
  amount: { total: 10000, currency: "CNY" },
};
const cipher = createCipheriv("aes-256-gcm", Buffer.from(wechatApiV3Key), Buffer.from(wechatNonce));
cipher.setAAD(Buffer.from(associatedData));
const ciphertext = Buffer.concat([cipher.update(JSON.stringify(transaction)), cipher.final(), cipher.getAuthTag()]);
const wechatBody = JSON.stringify({
  resource: {
    algorithm: "AEAD_AES_256_GCM",
    nonce: wechatNonce,
    associated_data: associatedData,
    ciphertext: ciphertext.toString("base64"),
  },
});
const now = 1785400000;
const headerNonce = "callback-nonce";
const serial = "TEST_SERIAL";
const wechatInput = {
  provider: "wechat",
  trade_no: "WX-TRADE-CR0105E",
  payment_no: "PAY-CR0105E-WX",
  amount: "100.00",
  currency: "CNY",
  payload: { timestamp: now, nonce: headerNonce, serial, body: wechatBody },
  signature: rsa2(wechatKeys.privateKey, `${now}\n${headerNonce}\n${wechatBody}\n`),
};
const wechatConfig = {
  wechatPublicKeysBySerial: { [serial]: wechatKeys.publicPem },
  wechatApiV3Key,
  wechatMchId: "sandbox-mch",
  wechatAppId: "sandbox-wx-app",
  nowEpochSeconds: now,
  maxTimestampSkewSeconds: 300,
};

const wechatOk = await verify_payment_callback(wechatInput, wechatConfig);
assert.equal(wechatOk.verified, true, "valid WeChat API v3 fixture should verify and decrypt");
const wechatExpired = await verify_payment_callback(
  wechatInput,
  { ...wechatConfig, nowEpochSeconds: now + 301 },
);
assert.equal(wechatExpired.reason, "TIMESTAMP_EXPIRED", "old WeChat callback must be rejected");
const wechatTampered = await verify_payment_callback(
  { ...wechatInput, payload: { ...wechatInput.payload, body: wechatBody + " " } },
  wechatConfig,
);
assert.equal(wechatTampered.reason, "SIGNATURE_INVALID", "tampered WeChat raw body must fail signature verification");

function memoryRepository() {
  const rows = [];
  return {
    rows,
    async findByProviderTrade(provider, tradeNo) {
      return rows.find((row) => row.provider === provider && row.trade_no === tradeNo) || null;
    },
    async insert(row) {
      if (rows.some((item) => item.provider === row.provider && item.trade_no === row.trade_no)) {
        const error = new Error("duplicate"); error.code = "23505"; throw error;
      }
      const inserted = { id: `callback-${rows.length + 1}`, ...row };
      rows.push(inserted);
      return inserted;
    },
    async updateVerification(id, patch) {
      const row = rows.find((item) => item.id === id && item.verify_status === "received");
      if (!row) return null;
      Object.assign(row, patch);
      return row;
    },
  };
}

const repository = memoryRepository();
const first = await verifyAndRecordPaymentCallback(alipayInput, alipayConfig, repository);
assert.equal(first.verified, true);
assert.equal(first.idempotent, false);
assert.equal(repository.rows[0].verify_status, "verified");
const duplicate = await verifyAndRecordPaymentCallback(alipayInput, alipayConfig, repository);

let settlementCalls = 0;
repository.settleVerifiedCallback = async (callbackId) => {
  settlementCalls += 1;
  return { success: true, callback_id: callbackId, idempotent: settlementCalls > 1 };
};
const settled = await verifyRecordAndSettlePaymentCallback(alipayInput, alipayConfig, repository);
assert.equal(settled.ok, true);
assert.equal(settled.settled, true);
assert.equal(settlementCalls, 1);
const settledDuplicate = await verifyRecordAndSettlePaymentCallback(alipayInput, {}, repository);
assert.equal(settledDuplicate.ok, true);
assert.equal(settledDuplicate.idempotent, true);
assert.equal(settledDuplicate.settled, true);
assert.equal(settlementCalls, 2);

repository.settleVerifiedCallback = async () => ({ success: false, code: "ORDER_CALLBACK_MISMATCH" });
const settlementFailure = await verifyRecordAndSettlePaymentCallback(alipayInput, {}, repository);
assert.equal(settlementFailure.ok, false);
assert.equal(settlementFailure.verified, true);
assert.equal(settlementFailure.settled, false);
assert.equal(settlementFailure.reason, "ORDER_CALLBACK_MISMATCH");
assert.equal(duplicate.verified, true);
assert.equal(duplicate.idempotent, true, "exact duplicate must return idempotently");
assert.equal(repository.rows.length, 1, "duplicate must not create another callback row");
const duplicateWithoutKeys = await verifyAndRecordPaymentCallback(alipayInput, {}, repository);
assert.equal(duplicateWithoutKeys.verified, true, "terminal exact duplicate must not depend on current key availability");
assert.equal(duplicateWithoutKeys.idempotent, true);
const conflict = await verifyAndRecordPaymentCallback(
  { ...alipayInput, signature: "different-signature" }, alipayConfig, repository,
);
assert.equal(conflict.reason, "DUPLICATE_CONFLICT", "same provider/trade with different evidence must conflict");

const failedRepository = memoryRepository();
const failed = await verifyAndRecordPaymentCallback(
  { ...alipayInput, trade_no: "ALI-FAIL-CR0105E", payload: { ...alipayPayload, trade_no: "ALI-FAIL-CR0105E" }, signature: "invalid" },
  alipayConfig,
  failedRepository,
);
assert.equal(failed.verified, false);
assert.equal(failedRepository.rows[0].verify_status, "rejected");
assert.equal(failedRepository.rows[0].callback_status, "failed");
assert.equal(failedRepository.rows[0].failed_reason, "SIGNATURE_INVALID");
const failedDuplicate = await verifyAndRecordPaymentCallback(
  { ...alipayInput, trade_no: "ALI-FAIL-CR0105E", payload: { ...alipayPayload, trade_no: "ALI-FAIL-CR0105E" }, signature: "invalid" },
  {},
  failedRepository,
);
assert.equal(failedDuplicate.idempotent, true);
assert.equal(failedDuplicate.reason, "SIGNATURE_INVALID", "rejected duplicate must return the stored terminal reason");

console.log("CR-0105-E payment webhook verification tests passed");
