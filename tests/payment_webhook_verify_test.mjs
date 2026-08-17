// Unit tests for payment-webhook-verify error classification (CR-0106-B-7).
// Exercises verifyAndRecordPaymentCallback with a mocked repository so no network/DB is touched.
// Run: node tests/payment_webhook_verify_test.mjs
import assert from "node:assert/strict";
import { verifyAndRecordPaymentCallback } from "../supabase/functions/payment-webhook-verify/verify.mjs";

function makeRepository({ insertCode = null } = {}) {
  return {
    async findByProviderTrade() {
      return null; // no pre-existing callback
    },
    async insert() {
      if (insertCode) {
        const e = new Error("CALLBACK_INSERT_FAILED");
        e.code = insertCode; // PostgREST surfaces the PostgreSQL SQLSTATE here
        throw e;
      }
      return { id: "cb-1", verify_status: "received" };
    },
    async updateVerification() {
      return { id: "cb-1", verify_status: "rejected" };
    },
    async settleVerifiedCallback() {
      return { success: true };
    },
  };
}

// Empty Alipay config => verification returns ALIPAY_CONFIG_MISSING (ok:false), but the insert
// path is still reached — which is exactly what we need to test here.
const config = { alipayPublicKeyPem: "", alipayAppId: "", alipaySellerId: "" };

const baseInput = {
  provider: "alipay",
  trade_no: "T2024080100001",
  payment_no: "SANDBOX_MISSING_ORDER",
  amount: "99.00",
  currency: "CNY",
  signature: "x",
  payload: {},
};

// 1) 23503 (FK / order not found) must map to ORDER_NOT_FOUND and must NOT propagate.
{
  const repo = makeRepository({ insertCode: "23503" });
  const outcome = await verifyAndRecordPaymentCallback(baseInput, config, repo);
  assert.equal(outcome.reason, "ORDER_NOT_FOUND", "23503 should map to ORDER_NOT_FOUND");
  assert.equal(outcome.ok, false);
  assert.equal(outcome.verified, false);
  assert.equal(outcome.callback_id, null, "no callback row was written, callback_id must be null");
  console.log("✓ 23503 (order not found) -> ORDER_NOT_FOUND (does not reach top-level catch)");
}

// 2) Non-23503 insert errors must still propagate (top-level catch -> VERIFICATION_SERVICE_FAILED).
{
  const repo = makeRepository({ insertCode: "42501" });
  await assert.rejects(
    () => verifyAndRecordPaymentCallback(baseInput, config, repo),
    /CALLBACK_INSERT_FAILED/,
    "non-23503 insert error should still propagate to the fail-closed catch",
  );
  console.log("✓ non-23503 insert error still propagates (-> VERIFICATION_SERVICE_FAILED)");
}

// 3) 23505 unique-violation path remains unchanged (handled as duplicate lookup -> DUPLICATE_CONFLICT).
{
  const repo = makeRepository({ insertCode: "23505" });
  const outcome = await verifyAndRecordPaymentCallback(baseInput, config, repo);
  assert.equal(outcome.reason, "DUPLICATE_CONFLICT", "23505 should still resolve to DUPLICATE_CONFLICT");
  console.log("✓ 23505 -> DUPLICATE_CONFLICT (unchanged)");
}

// 4) Signature mismatch still yields SIGNATURE_INVALID (insert succeeds, verification fails).
//    Mirrors the unchanged signature path; proves the 422 fix did not alter signature handling.
{
  const sigConfig = {
    alipayPublicKeyPem: "-----BEGIN PUBLIC KEY-----\nMOCK_INVALID_PEM\n-----END PUBLIC KEY-----",
    alipayAppId: "2021000000000000",
    alipaySellerId: "2088000000000000",
  };
  const repo = {
    async findByProviderTrade() { return null; },
    async insert() { return { id: "cb-2", verify_status: "received" }; },
    async updateVerification() { return { id: "cb-2", verify_status: "rejected", failed_reason: "SIGNATURE_INVALID" }; },
    async settleVerifiedCallback() { return { success: true }; },
  };
  const outcome = await verifyAndRecordPaymentCallback(baseInput, sigConfig, repo);
  assert.equal(outcome.reason, "SIGNATURE_INVALID", "invalid signature should map to SIGNATURE_INVALID");
  assert.equal(outcome.verified, false);
  console.log("✓ invalid signature -> SIGNATURE_INVALID (signature logic unchanged)");
}

// 5) Pre-existing callback whose content differs -> DUPLICATE_CONFLICT, and insert is NOT attempted.
//    This mirrors the live DUPLICATE_CONFLICT scenario (a callback row already exists for the trade).
{
  const existing = {
    id: "cb-existing",
    provider: "alipay",
    trade_no: baseInput.trade_no,
    payment_no: baseInput.payment_no,
    amount: "99.00",
    currency: "CNY",
    signature: "different-signature",
    raw_payload: {},
    verify_status: "received",
  };
  let insertCalled = false;
  const repo = {
    async findByProviderTrade() { return existing; },
    async insert() { insertCalled = true; throw new Error("insert must not be called when callback exists"); },
    async updateVerification() { return null; },
    async settleVerifiedCallback() { return { success: true }; },
  };
  const outcome = await verifyAndRecordPaymentCallback(baseInput, config, repo);
  assert.equal(outcome.reason, "DUPLICATE_CONFLICT", "existing non-exact callback should conflict");
  assert.equal(insertCalled, false, "insert must not be called when callback already exists");
  console.log("✓ existing non-exact callback -> DUPLICATE_CONFLICT (no insert attempted)");
}

console.log("payment-webhook-verify error classification tests passed");
