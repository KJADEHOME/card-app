# CR0106B_PAYMENT_ERROR_FIX_REPORT

**任务**: TASK-CR-0106-B-7_PAYMENT_ERROR_CLASSIFICATION_FIX
**项目**: `D:\codex\cardrealm\card-app`
**范围**: 仅 `supabase/functions/payment-webhook-verify`（`verify.mjs` + `index.ts` + 新建测试）
**前置**: CR0106B_PAYMENT_ERROR_HANDLING_REVIEW（审查结论）
**日期**: 2026-08-04
**约束**: 不部署 / 不 commit / 不 push / 不改 schema / 不改 migration / 不改 RLS / 不改 secret / 不改 resolver

---

## 1. 改动目标

把"确定性业务错误——回调引用的 `payment_orders` 不存在（Postgres SQLSTATE **23503** 外键违反）"从统一的 `VERIFICATION_SERVICE_FAILED`(HTTP 503) 中区分出来，改为明确的 `ORDER_NOT_FOUND`(HTTP **422**)，并保留 SQLSTATE 代码供后续排查。

---

## 2. 改动明细

### 2.1 `verify.mjs` — insert 错误处理识别 23503（不继续上抛）

`verifyAndRecordPaymentCallback` 的 insert `try/catch`（约第 237–258 行）：

```js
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
      if (code !== "23505") throw error;   // 其它 SQLSTATE 仍按原行为上抛 -> 顶层 503
      callback = await repository.findByProviderTrade(normalizedInput.provider, normalizedInput.trade_no);
      if (!callback || !exactDuplicate(callback, normalizedInput)) {
        return { ok: false, verified: false, idempotent: false, reason: "DUPLICATE_CONFLICT", callback_id: callback?.id || null };
      }
    }
```

- **23503**：直接返回 `ORDER_NOT_FOUND`，不再抛到顶层 catch。返回的 `callback_id` 为 `null`（因为 insert 未成功落库）。
- **23505**（唯一约束并发）：保持原逻辑不变（去重/冲突处理）—— 本次回归测试确认未受影响。
- **其它 SQLSTATE**（如 42501/42P01…）：维持原行为 `throw error`，由顶层 catch 返回 `VERIFICATION_SERVICE_FAILED`(503)，符合"真实基础设施故障仍 fail-closed"的设计。
- `console.error` 保留 `code` + `provider` + `payment_no` + `trade_no`，便于未来排查（不再像以前那样丢弃 SQLSTATE）。

### 2.2 `index.ts` — 新增 `ORDER_NOT_FOUND` → 422 映射

顶层 `try` 内（第 104–110 行）：

```ts
    if (outcome.reason === "DUPLICATE_CONFLICT") return json(outcome, 409);
    // Deterministic business error: referenced payment order does not exist (FK 23503).
    // Returned as 422 (Unprocessable Entity) rather than 503, so callers do not mistake it
    // for a transient service outage and do not retry indefinitely.
    if (outcome.reason === "ORDER_NOT_FOUND") return json(outcome, 422);
    if (outcome.verified && !outcome.settled) return json(outcome, 503);
    return json(outcome, outcome.verified || outcome.idempotent ? 200 : 400);
```

选择 **422** 而非 400 的理由：请求语法合法、但语义上引用的订单资源不存在，属"不可处理实体"语义；且 4xx 明确告诉上游（支付宝/微信）**无需重试**——缺失订单不会因重试而凭空出现。

### 2.3 `index.ts` — 顶层 catch 保留 SQLSTATE 日志

```ts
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
```

此前顶层 catch 只记 `error.message`，`error.code` 被丢弃，导致任何 DB 类 503 都必须临时部署诊断函数才能看出 SQLSTATE。现统一保留。

### 2.4 新增测试 `tests/payment_webhook_verify_test.mjs`

纯单元测（mock `repository`，**不触网/不触库**），覆盖三类 insert 错误：

| 用例 | 输入 | 期望 |
|---|---|---|
| 1. 23503 | `repository.insert` 抛 `{ code:"23503" }` | `reason === "ORDER_NOT_FOUND"`，`ok/verified === false`，`callback_id === null`（**不**到达顶层 catch） |
| 2. 非 23503 | `repository.insert` 抛 `{ code:"42501" }` | 仍 `rejects`（→ 顶层 `VERIFICATION_SERVICE_FAILED`） |
| 3. 23505 | `repository.insert` 抛 `{ code:"23505" }` | 仍 `reason === "DUPLICATE_CONFLICT"`（回归，确认未被破坏） |

**运行结果**（Node v22.22.2）：
```
✓ 23503 (order not found) -> ORDER_NOT_FOUND (does not reach top-level catch)
✓ non-23503 insert error still propagates (-> VERIFICATION_SERVICE_FAILED)
✓ 23505 -> DUPLICATE_CONFLICT (unchanged)
payment-webhook-verify error classification tests passed
```
日志亦输出保留的 SQLSTATE：
```
[payment-webhook-verify] insert FK violation (order not found) {
  code: '23503', provider: 'alipay', payment_no: 'SANDBOX_MISSING_ORDER', trade_no: 'T2024080100001'
}
```

---

## 3. 保留 / 未触及

### 3.1 保留的业务逻辑（未改动）
- 签名验证：`verifyRsa2` / `canonicalizeAlipayPayload` / `compareCommon`。
- 支付宝逻辑：`verifyAlipay`（配置缺失/签名/商户/金额/交易状态判定）。
- 微信逻辑：`verifyWechat` / `decryptWechatResource`（AES-GCM、时间戳偏移、序列号公钥）。
- 订单结算：`settleVerifiedCallback` → `rpc/process_payment_success`。
- 幂等与去重：`exactDuplicate` / 23505 并发处理 / `DUPLICATE_CONFLICT`(409)。
- fail-closed 顶层设计本身（仅让 23503 提前以明确业务错误返回，而非泄露成功）。

### 3.2 未触及（遵守约束）
- ❌ 数据库 schema / migration（FK 约束 `payment_callbacks_payment_no_fkey` → `payment_orders(payment_no)` 不变）。
- ❌ RLS。
- ❌ secret / resolver（`_shared/supabase-api-keys.mjs` 未动）。
- ❌ 部署 / commit / push。

---

## 4. 行为影响评估

- **Happy Path 不变**：`payment_no` 存在且签名通过 → `verified`/200，与改动前一致。
- **Beta 现网行为变化**：此前 mock/空订单回调返回误导性的 `VERIFICATION_SERVICE_FAILED`(503)；改动后（部署后）将返回清晰的 `ORDER_NOT_FOUND`(422)。**注意**：这同时意味着真实订单（存在 `payment_no`）才能继续走到 `ALIPAY_CONFIG_MISSING`/签名校验——与 CR-0106-B-5 的预期一致。
- **上游重试语义**：422 → 支付宝/微信通常视为"无需重试"而停止重发。对"订单不存在"这是正确的（重试无用）；但若产品期望所有失败都重试，需回退为 503 仅改 `reason`。**建议上线前与支付/产品确认回调重试策略。**
- **信息暴露**：`ORDER_NOT_FOUND` 响应体仅含 `reason`/`ok`/`verified`/`idempotent`/`callback_id`，不包含 `sqlstate`（SQLSTATE 仅记日志，不泄露给外部 webhook 调用方）。

---

## 5. 约束遵守确认

- ❌ 未部署（仅本地代码 + 本地 Node 单测）。
- ❌ 未 commit / 未 push。
- ❌ 未改 schema / migration / RLS / secret / resolver。
- ✅ 仅改 `payment-webhook-verify` 两文件 + 新增测试文件。

---

## 6. 后续动作（待 CEO 决策）

1. **批准部署后**：重部署 `payment-webhook-verify`，Beta 用 mock 测试即从 `VERIFICATION_SERVICE_FAILED` 变为 `ORDER_NOT_FOUND`；真实订单（存在 `payment_no`）可继续走签名/配置校验。
2. **关联 CR-0106-B-5**：本修复进一步坐实"`VERIFICATION_SERVICE_FAILED` 在 Beta 源于外键/空订单，与凭证/RLS/RPC 权限无关"，前序"删 `SUPABASE_SECRET_KEYS` 恢复 RPC"方案应废弃。
3. **P0（泄露 JWT `S9Nwx…`）**：与本错误处理无关，仍须 CEO 独立决定是否 Dashboard → JWT Keys → Rotate → Revoke。
4. **重试策略**：上线前确认 422 vs 503 对支付宝/微信回调重试的影响（见 §4）。
