# CR0106B_PAYMENT_ERROR_HANDLING_REVIEW

**任务**: TASK-CR-0106-B-6_PAYMENT_ERROR_HANDLING_REVIEW
**项目**: `D:\codex\cardrealm\card-app`
**范围**: 仅审查 `supabase/functions/payment-webhook-verify`（`index.ts` + `verify.mjs`）错误处理逻辑
**约束**: 不修改代码 / 不修改数据库 / 不生成 migration / 不部署 / 不 commit / 不 push
**日期**: 2026-08-04

---

## 0. 结论摘要

`payment-webhook-verify` 采用 **fail-closed（失败即关闭）** 设计：在 `index.ts` 顶层 `Deno.serve` 的 `try/catch`（第 107–110 行）中，**任何未被内部显式返回的错误** 都会被统一吞掉，返回同一个不透明的 `VERIFICATION_SERVICE_FAILED`（HTTP 503）。

**是的——下列错误当前被统一包装成 `VERIFICATION_SERVICE_FAILED`：**
- 数据库查询/写入/更新/结算的所有异常（`CALLBACK_LOOKUP_FAILED` / `CALLBACK_INSERT_FAILED` / `CALLBACK_UPDATE_FAILED` / `CALLBACK_SETTLEMENT_FAILED`）
- 配置解析异常（`WECHAT_PUBLIC_KEYS_CONFIG_INVALID`）

其中包括本次真实根因 **外键 23503（订单不存在）**。这正是 Beta 中 `VERIFICATION_SERVICE_FAILED` 的来源，却与"服务宕机/凭证失效"语义完全相同，造成严重误诊（见 CR-0106-B-5 报告）。

**签名失败 / 配置缺失 / 支付未成功 / 重复冲突 这几类业务错误已被正确区分**（以 `reason` 返回，非抛出），无需改动。

**建议**：在错误封装层把"外键/订单不存在（23503）"及其它确定性业务 SQLSTATE 与"真实基础设施故障"区分开。改动仅限 `payment-webhook-verify` 两个文件 ~15–25 行，**不改变 Happy Path、不改变 schema**。

---

## 1. 当前错误链路（基于源码行号）

### 1.1 顶层 fail-closed 捕获
`index.ts` 第 86–111 行：
```
102  try {
103    const outcome = await verifyRecordAndSettlePaymentCallback(input, loadConfig(), repository());
104    if (outcome.reason === "DUPLICATE_CONFLICT") return json(outcome, 409);
105    if (outcome.verified && !outcome.settled) return json(outcome, 503);
106    return json(outcome, outcome.verified || outcome.idempotent ? 200 : 400);
107  } catch (error) {
108    console.error("[payment-webhook-verify] fail closed", error?.message ...);
109    return json({ ok:false, verified:false, reason:"VERIFICATION_SERVICE_FAILED" }, 503);
110  }
```
`loadConfig()`（第 103 行调用）抛出的异常也会落入第 107 行。

关键点：**第 107 行的 `catch` 只读取 `error.message` 写日志，响应体永远固定为 `VERIFICATION_SERVICE_FAILED`，`error.code`（PostgREST 返回的 SQLSTATE）被丢弃。**

### 1.2 数据库封装层（repository）
`index.ts` 第 36–84 行，所有 fetch 失败都 `throw new Error("CALLBACK_*_FAILED")`：
- `findByProviderTrade`（第 39–45 行）：`!response.ok` → 抛 `CALLBACK_LOOKUP_FAILED`（**不保留 code**）。
- `insert`（第 46–62 行）：`!response.ok` → 抛 `CALLBACK_INSERT_FAILED`，并把 `error.code`（SQLSTATE）挂到 `wrapped.code`；但**丢弃了 `error.message/detail/hint`**（第 53 行只取 `.code`）。
- `updateVerification`（第 63–73 行）：`!response.ok` → 抛 `CALLBACK_UPDATE_FAILED`（**不保留 code**）。
- `settleVerifiedCallback`（第 74–82 行）：`!response.ok` → 抛 `CALLBACK_SETTLEMENT_FAILED`（**不保留 code**）。

### 1.3 业务逻辑层（verify.mjs）
`verifyAndRecordPaymentCallback`（第 186–266 行）：
- 第 188–200 行：仅 `normalizeInput` 包了 `try/catch`，异常**直接 return `reason`**（不抛出）→ 不会到顶层 catch。✅
- 第 202 行：`findByProviderTrade` → 可能抛 `CALLBACK_LOOKUP_FAILED`。
- 第 220 行：`verify_payment_callback` → **返回** `reason`（签名/配置/金额等），不抛出 ✅。
- 第 237–245 行：`insert` 包了 `try/catch`，**只识别 `error.code === "23505"`（唯一约束冲突）**，其它 code 一律 `throw error` 重新抛出：
  ```
  239  } catch (error) {
  240    if (error?.code !== "23505") throw error;        // ← 23503 在此重抛！
  241    callback = await repository.findByProviderTrade(...);
  242    ...
  243  }
  ```
- 第 248–254 行：`updateVerification` → 可能抛 `CALLBACK_UPDATE_FAILED`。

`verifyRecordAndSettlePaymentCallback`（第 268–292 行）：
- 第 269 行：`verifyAndRecordPaymentCallback`（内部抛出的 DB 错误继续上抛）。
- 第 283 行：`settleVerifiedCallback` → 可能抛 `CALLBACK_SETTLEMENT_FAILED`。
- 第 273–281 行：若无 `callback_id` 或结算函数缺失 → **返回** `SETTLEMENT_SERVICE_MISSING`（不抛出）✅。

---

## 2. 真实错误来源（本次 VERIFICATION_SERVICE_FAILED 的根因）

**迁移约束**（`supabase/migrations/0059_payment_callbacks.sql` 第 64–66 行）：
```sql
CONSTRAINT payment_callbacks_payment_no_fkey
  REFERENCES public.payment_orders(payment_no)
```
即 `payment_callbacks.payment_no` 必须已存在于 `payment_orders.payment_no`。

**链路**（与 CR-0106-B-5 实测一致）：
1. 回调 payload 的 `payment_no`（如 mock 的 `SANDBOX_1785603149245`）在 Beta 的 `payment_orders` 中**不存在**（Beta `payment_orders` 为空）。
2. 第 238 行 `repository.insert(received)` 触发 INSERT。
3. PostgREST 返回 `23503`（外键违反），`insert` 抛 `CALLBACK_INSERT_FAILED` 且 `wrapped.code = "23503"`。
4. 第 240 行 `if (error?.code !== "23505") throw error;` → 23503 ≠ 23505 → **重新抛出**。
5. 异常穿透 `verifyAndRecordPaymentCallback` / `verifyRecordAndSettlePaymentCallback` → 到达 `index.ts` 第 107 行顶层 `catch`。
6. 返回 `VERIFICATION_SERVICE_FAILED`（503）。

**这是一个"确定性业务错误（引用的订单不存在）"，却被包装成"服务不可用（暗示可重试）"。**

---

## 3. 哪些错误被统一包装成 VERIFICATION_SERVICE_FAILED

| 错误类别 | 触发点 | 丢 code? | 是否该统一为 503? |
|---|---|---|---|
| `CALLBACK_LOOKUP_FAILED`（DB SELECT 非 2xx） | `findByProviderTrade` L42 | 丢 | 部分该（真实宕机才该）；权限/表缺失不该 |
| `CALLBACK_INSERT_FAILED` 且 code=`23503`（FK/订单不存在） | `insert` L54 + 重抛 L240 | 保留但未用 | **不该**——应区分 |
| `CALLBACK_INSERT_FAILED` 且其它 SQLSTATE（23502/23514/42P01…） | 同上 | 保留但未用 | 建议区分 |
| `CALLBACK_UPDATE_FAILED`（DB PATCH 非 2xx） | `updateVerification` L70 | 丢 | 同 LOOKUP |
| `CALLBACK_SETTLEMENT_FAILED`（RPC 非 2xx） | `settleVerifiedCallback` L80 | 丢 | 同 LOOKUP |
| `WECHAT_PUBLIC_KEYS_CONFIG_INVALID`（配置 JSON 非法） | `loadConfig` L22 | — | **不该**——属部署配置错误，应为 500 而非 503 |

**结论**：所有"未被显式返回"的异常都会落到顶层 `catch` → `VERIFICATION_SERVICE_FAILED`。这是 fail-closed 的副作用，但对"业务可判定错误"过于笼统。

---

## 4. 哪些错误已被正确区分（无需改动）

以下均以返回值 `reason` 形式传递，由 `index.ts` 映射为明确 HTTP 状态，**不会**变成 `VERIFICATION_SERVICE_FAILED`：

- 签名失败：`SIGNATURE_INVALID`（支付宝 L88 / 微信 L134）→ 400。
- 配置缺失：`ALIPAY_CONFIG_MISSING`（L82）/ `WECHAT_CONFIG_MISSING`（L132）→ 400。
- 支付未成功：`PAYMENT_NOT_SUCCESSFUL`（L93/L144）→ 400。
- 商户/金额不匹配：`MERCHANT_APP_MISMATCH` / `MERCHANT_ID_MISMATCH` / `AMOUNT_MISMATCH` 等 → 400。
- 重复冲突：`DUPLICATE_CONFLICT`（L205/L243）→ 409（已在顶层专门映射）。
- 唯一约束并发：`23505` → `insert` 内已捕获并按幂等/冲突处理（L240–244）。✅
- 输入非法：`INVALID_*` / `JSON_INVALID` / `PAYLOAD_INVALID` → 400。
- 结算服务缺失：`SETTLEMENT_SERVICE_MISSING` → 返回（非抛出）。

**这些分类设计是正确的，本次审查不建议触碰。**

---

## 5. 哪些错误应该区分（审查建议）

### 5.1 外键 / 订单不存在（23503）—— 最高优先级
- **现状**：被包装成 `VERIFICATION_SERVICE_FAILED` + 503，诱导"服务端故障、可重试"。
- **问题**：订单不会因重试而凭空出现；503 让上游（支付宝/微信）持续重发，制造噪声，且掩盖真实的"回调引用了不存在的订单"这一**数据/业务流程问题**（可能源于下单链路未落库、order_id/payment_no 不一致、或乱序投递/伪造回调）。
- **建议**：在 `verify.mjs` 的 `insert` catch 块中，把 `error.code === "23503"` 当作**业务错误**返回明确的 `reason`（如 `ORDER_NOT_FOUND` 或 `PAYMENT_ORDER_MISSING`），HTTP 状态用 400/422 而非 503。

### 5.2 其它确定性业务 SQLSTATE
- `23502`（NOT NULL）、`23514`（CHECK 违反）等同样属于"数据不合规"，不应与宕机等量齐观。建议：业务类代码 → 清晰 `reason` + 4xx；仅 `57P01`/`08006`/`500/503` 等基础设施类 → 保留 503。

### 5.3 配置错误不应混入 503
- `loadConfig` 抛出的 `WECHAT_PUBLIC_KEYS_CONFIG_INVALID` 属部署期配置错误，语义是 500（服务端配置错误）而非 503（暂时不可用）。建议单独捕获返回 `CONFIG_INVALID`（500）。优先级低（次要整洁度改进）。

### 5.4 诊断信息丢失（强烈建议顺带修复）
- `insert` 只取 `error.code`，丢弃 `error.detail`（PostgREST 会给出如 `Key (payment_no)=(SANDBOX_...) is not present in table payment_orders`）。顶层 `catch` 又只记 `error.message`。导致**连日志都无法直接看出是哪种 SQLSTATE**——本次定位根因被迫临时部署诊断函数。建议：顶层 `catch` 在日志与（可选的）响应中保留 `error.code`（至少日志里输出）。

---

## 6. 是否建议代码修改

**建议修改，但仅限错误分类，不改变任何业务流程、验证逻辑或 schema。**

### 修改范围评估

| 项 | 文件 | 行 | 改动 | 影响面 |
|---|---|---|---|---|
| 区分 23503 为 `ORDER_NOT_FOUND` | `verify.mjs` | L237–245（`insert` catch） | 在 `if (error?.code !== "23505")` 分支内，先判 `=== "23503"` → `return {ok:false, verified:false, idempotent:false, reason:"ORDER_NOT_FOUND"}` | 仅该函数在插入失败时的返回 |
| HTTP 状态映射 | `index.ts` | L104–106 | 对 `ORDER_NOT_FOUND` 等确定性业务 `reason` 映射为 400/422（非 503） | 仅响应状态码 |
| （可选）配置错误分流 | `index.ts` | L103/L107 | `loadConfig` 异常单独映射 `CONFIG_INVALID`(500) | 次要 |
| （可选）保留 SQLSTATE 日志 | `index.ts` | L108 | `console.error` 输出 `error.code` | 仅日志 |
| （可选）其它业务 SQLSTATE | `verify.mjs` | `insert` catch | 扩展 code→reason 映射表 | 次要 |

**不选的修改**：
- 不动 `verify_payment_callback` / `verifyAlipay` / `verifyWechat` 的签名/配置判定（已正确）。
- 不动 FK 约束本身（迁移 0059）——约束合法，问题在于错误不可读。
- 不动 resolver / secrets（CR-0106-B-4/5 已澄清凭证正常）。
- 不改 Happy Path：`payment_no` 存在且签名通过时仍 → `verified`/200。

**Blast radius**：仅 `payment-webhook-verify` 一个 Edge Function，约 15–25 行。无 DB 变更、无 migration、无其它函数受影响。

### 行为风险（需产品/你确认）
- 把"订单不存在"返回 **400/422** 后，支付宝/微信通常视 4xx 为"无需重试"而**停止重发**。这通常是正确的（缺失订单重试无用）；但若上游期望对所有失败重试，则需保留 503 仅改 `reason`。**建议在改状态码前确认回调重试策略。**
- 若未来允许"先收回调、后补订单"（托管/异步下单），则 23503 应改为"暂存待对账"而非直接拒绝。当前约束下按"订单须先验存在"处理即可。

---

## 7. 约束遵守确认

- ❌ 未修改代码（本报告仅审查 + 给出建议，未编辑任何 `.ts`/`.mjs`）。
- ❌ 未修改数据库 / 未生成 migration。
- ❌ 未部署 / 未 commit / 未 push。
- ✅ 仅读取 `index.ts`、`verify.mjs`、`0059_payment_callbacks.sql` 与上一任务诊断结论。

---

## 8. 后续动作（待 CEO 决策）

1. **若批准代码修改**：按 §6 表实施，仅改错误分类与（可选）状态码/日志；重部署 `payment-webhook-verify` 后，Beta 用 mock 测试将返回清晰的 `ORDER_NOT_FOUND`（而非误导性的 `VERIFICATION_SERVICE_FAILED`），真实订单（存在 `payment_no`）将能走到 `ALIPAY_CONFIG_MISSING`/签名校验。
2. **与 CR-0106-B-5 关联**：本审查确认 `VERIFICATION_SERVICE_FAILED` 在 Beta 是"外键/空订单"所致，与凭证/RLS/RPC 权限无关；前序"删 SUPABASE_SECRET_KEYS 恢复 RPC"的方案应废弃（见 CR-0106-B-5 报告）。
3. **P0（泄露 JWT `S9Nwx…`）**：与本次错误处理无关，仍须 CEO 独立决定是否 Dashboard → JWT Keys → Rotate → Revoke。
