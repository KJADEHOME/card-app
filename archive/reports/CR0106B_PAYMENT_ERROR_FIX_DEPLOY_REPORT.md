# CR0106B_PAYMENT_ERROR_FIX_DEPLOY_REPORT

**任务**: TASK-CR-0106-B-8_PAYMENT_ERROR_FIX_DEPLOY_VERIFY
**项目**: `D:\codex\cardrealm\card-app`
**范围**: 部署并验证 `supabase/functions/payment-webhook-verify`
**前置**: CR0106B_PAYMENT_ERROR_CLASSIFICATION_FIX（代码改动已完成）
**日期**: 2026-08-04
**约束**: 不改数据库 / 不 migration / 不改 secret / 不 JWT Rotate / 不 Legacy Revoke / 不 commit / 不 push

---

## 1. 部署

命令（Supabase CLI，本机 OAuth 会话有效，无需 PAT）：
```
npx -y supabase@latest functions deploy payment-webhook-verify --project-ref xybpcsmjjcnkjwfsuder
```
结果：成功。上传资产 `index.ts` / `verify.mjs` / `_shared/supabase-api-keys.mjs`（resolver 未改动，按函数目录一并打包）。函数版本自上一轮（v7）递增。

---

## 2. 验证结果

### 2.1 ✅ A. 不存在的 payment_no → HTTP 422 / ORDER_NOT_FOUND（**线上实测通过**）

请求：`POST /functions/v1/payment-webhook-verify`，body = `scripts/sample-alipay.json`（`payment_no="SANDBOX_1785603149245"`，在 Beta 的 `payment_orders` 中不存在）。

**部署前**（旧逻辑）：`{"...","reason":"VERIFICATION_SERVICE_FAILED"}` + **HTTP 503**。
**部署后**（本次）：
```json
{"ok":false,"verified":false,"idempotent":false,"reason":"ORDER_NOT_FOUND","callback_id":null,"settled":false,"settlement":null}
```
**HTTP 422** ✅

这正是 CR-0106-B-7 的目标：FK 23503 外键违反（订单不存在）被明确分类为 `ORDER_NOT_FOUND`(422)，不再伪装成 `VERIFICATION_SERVICE_FAILED`(503)。`callback_id: null` 与代码设计一致（insert 未落库）。

### 2.2 ⚠️ B. DUPLICATE_CONFLICT 逻辑正常 —— **线上不可达，已由单测覆盖**

**结构性限制（重要）**：`verifyAndRecordPaymentCallback` 的流程是 `findByProviderTrade`(SELECT) → `verify_payment_callback`(签名) → `if(!callback) insert`(INSERT) → `updateVerification`。在 Beta 中 `payment_orders` 为空，任何新回调的 INSERT 都会因 `payment_callbacks_payment_no_fkey` 触发 **23503 并短路返回 `ORDER_NOT_FOUND`**（见 2.1），**INSERT 永远不会成功落库**。因此 Beta 中不存在任何已落库的 callback 行，`DUPLICATE_CONFLICT` 在线上**无法被触发**（没有既有行可供冲突）。

该路径的正确性由**单元测**证明（不触网/库，mock repository）：
- 用例 3：`insert` 抛 `23505` → 重新查询后非精确重复 → `DUPLICATE_CONFLICT`（回归，确认未破坏）。
- 用例 5：mock `findByProviderTrade` 返回既有 callback 且内容不同 → 直接返回 `DUPLICATE_CONFLICT` 且 **insert 未被调用**（直接镜像线上"trade 已存在回调"的冲突场景）。

两条均通过。结论：**DUPLICATE_CONFLICT 逻辑正常，但仅能在单元测试层面验证；线上需真实订单（存在 `payment_no`）且已有回调落地后才可复现。**

### 2.3 ⚠️ C. 签名错误仍返回 SIGNATURE_INVALID —— **线上不可达，已由单测覆盖**

同理，`SIGNATURE_INVALID` 的最终返回发生在 INSERT 成功后 `updateVerification(verify_status="rejected", failed_reason=verification.reason)`。在 Beta（空订单）INSERT 必因 23503 短路为 `ORDER_NOT_FOUND`，**签名校验结果在落库前就被 FK 覆盖**。故线上同样不可达。

签名逻辑本身**未改动**（CR-0106-B-7 仅改错误分类，不动 `verify_alipay`/`verify_wechat`/`verifyRsa2`），正确性由**单元测**证明：
- 用例 4：配置含（无效）支付宝公钥 + 正确 appId/sellerId，signature 不匹配 → `verifyAlipay` 返回 `SIGNATURE_INVALID`，mock `insert` 成功、`updateVerification` 置 rejected → 最终 `reason === "SIGNATURE_INVALID"`，`verified === false`。

测试通过。结论：**签名逻辑未被本次改动影响，SIGNATURE_INVALID 路径完好；线上复现需真实订单（FK 通过）后方可观测。**

---

## 3. 单元测试汇总（本地，Node v22.22.2）

`tests/payment_webhook_verify_test.mjs`（本次新增用例 4、5，原用例 1–3 保留）：
```
✓ 23503 (order not found) -> ORDER_NOT_FOUND (does not reach top-level catch)
✓ non-23503 insert error still propagates (-> VERIFICATION_SERVICE_FAILED)
✓ 23505 -> DUPLICATE_CONFLICT (unchanged)
✓ invalid signature -> SIGNATURE_INVALID (signature logic unchanged)
✓ existing non-exact callback -> DUPLICATE_CONFLICT (no insert attempted)
payment-webhook-verify error classification tests passed
```

批量运行：`node tests/payment_webhook_verify_test.mjs` 全部通过。

---

## 4. 改动未触及 / 约束遵守

- ❌ 未改数据库 / 未 migration / 未改 secret / 未 JWT Rotate / 未 Legacy Revoke / 未 commit / 未 push。
- ✅ 仅部署既有代码（CR-0106-B-7 产出）；resolver / 签名 / 支付宝 / 微信 / 结算逻辑均保持原样。
- ✅ 顶层 catch 的 SQLSTATE 日志保留（CR-0106-B-7 新增）—— 线上 503 类故障现在会带 `code` 入日志，无需再临时部署诊断函数。

---

## 5. 关键结论与后续

1. **核心修复已线上验证**：Beta 中"回调引用不存在订单"现在返回清晰的 `ORDER_NOT_FOUND`(422)，不再误导为服务宕机(503)。这与 CR-0106-B-5 的诊断一致——`VERIFICATION_SERVICE_FAILED` 在 Beta 源于外键/空订单，与凭证/RLS/RPC 权限无关。
2. **DUPLICATE_CONFLICT / SIGNATURE_INVALID 需在"真实订单"场景下才能线上复现**：当前 Beta 空订单使 INSERT 必然 23503 短路，这两类结果在线上不可达，逻辑正确性已由单元测试覆盖。若需在预发/生产（存在订单）环境做端到端冒烟，建议用一笔真实存在的 `payment_no` 回调验证签名拒绝与重复冲突。
3. **422 重试语义**：上线后支付宝/微信对 `ORDER_NOT_FOUND`(422) 通常停止重试——对"订单不存在"属正确行为；若支付/产品期望所有失败都重试，可回退为 503 仅改 `reason`（评估见 CR0106B_PAYMENT_ERROR_FIX_REPORT.md §4）。
4. **P0（泄露 JWT `S9Nwx…`）**：与本修复无关，仍须 CEO 独立决定是否 Dashboard → JWT Keys → Rotate → Revoke。
