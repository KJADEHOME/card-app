# CR-0106-B-3 无效 Secret 覆盖项清除报告

- **项目**: Cardrealm Beta (`xybpcsmjjcnkjwfsuder`)
- **任务**: 清除无效 `SUPABASE_SECRET_KEYS` 覆盖项，恢复 resolver 使用平台内置 `SUPABASE_SERVICE_ROLE_KEY`
- **日期**: 2026-08-04
- **状态**: ⛔ **WAITING CEO REVIEW（关键阻断：该 Secret 为 Supabase 保留项，CLI/API 无法删除，必须 Dashboard 手动执行）**
- **约束遵守**: 未修改代码 / 未修改数据库 / 未 migration / 未 JWT Rotate / 未 Legacy Revoke / 未 commit / 未 push

---

## 0. 执行摘要

| 项 | 结果 |
|---|---|
| `SB_SERVICE_ROLE_KEY` 删除 | ✅ 已删除（前序任务确认，本次复核不在密钥库） |
| `SERVICE_ROLE_KEY` 删除 | ✅ 已删除（前序任务确认，本次复核不在密钥库） |
| `SUPABASE_SECRET_KEYS` 删除 | ⛔ **未执行 — 该 Secret 为 Supabase 保留项，CLI 与 Management API 均拒绝删除/改写，仅 Dashboard 可操作** |
| resolver 是否已回退内置有效密钥 | ❌ 尚未（仍被 `SUPABASE_SECRET_KEYS` 无效值拦截） |
| RPC 是否已恢复 | ❌ 尚未（依赖上条 Dashboard 动作） |
| 是否可进入 JWT Rotate | ⚠️ 可安全进入，但属独立手动动作且本任务明确禁止 |

**结论**：本任务 1/3 的可程序化动作已完成（`SB_*` 两个泄露凭据此前已删除）；剩余 1 项（`SUPABASE_SECRET_KEYS`）因 Supabase 平台限制**必须由 CEO 在 Dashboard 执行删除**，我无法代为完成。删除后 resolver 将自动回退到平台内置有效 `SUPABASE_SERVICE_ROLE_KEY`，RPC 即恢复。

---

## 1. 当前密钥清单（实测，`supabase secrets list`）

| Secret | Digest (SHA-256) | 状态 | 处置 |
|---|---|---|---|
| `SB_SERVICE_ROLE_KEY` | — | **不存在**（已删除） | ✅ 保持删除 |
| `SERVICE_ROLE_KEY` | — | **不存在**（已删除） | ✅ 保持删除 |
| `SUPABASE_SECRET_KEYS` | `499424d286…ceadb86` | **存在，值为无效 key** | 🔴 **待 Dashboard 删除**（保留项，CLI 拒删） |
| `SUPABASE_SERVICE_ROLE_KEY` | `aa1ddc15ae…740c625f` | 平台内置有效 | ✅ 保留（目标回退项） |
| `GEMINI_API_KEY` | `8c18eff2…` | 业务正常 | ✅ 保留 |
| `PRICE_UPDATER_SECRET` | `4f08c970…` | 业务正常 | ✅ 保留 |
| `svc_rotation_20260731` | （`sb_secret_VtVFs…`，API Key 非 Edge Secret） | 孤立未接线 | ➖ 本任务不涉及 |

> `supabase secrets list` 显示的 DIGEST 即密钥值的 SHA-256（前序 CR-0106-B-FINAL 已证明 `/secrets` 返回 SHA-256）。`SUPABASE_SECRET_KEYS` 的 digest `499424d2…` 即其**无效值**的审计锚点。

---

## 2. 已执行的删除动作（复核）

本任务开始前，`SB_SERVICE_ROLE_KEY` 与 `SERVICE_ROLE_KEY` 已在前序 CR-0106-B-2_EXECUTE 中确认删除（CLI 返回 `Secret not found`）。本次复核：`supabase secrets list` 中二者均**不出现**，确认泄露凭据已不在密钥库 ✅。

---

## 3. ⛔ 阻断项：`SUPABASE_SECRET_KEYS` 为保留项，无法经 CLI/API 删除

实测命令行行为：

```
$ supabase secrets unset SUPABASE_SECRET_KEYS --project-ref xybpcsmjjcnkjwfsuder
Do you want to unset these function secrets?
 • SUPABASE_SECRET_KEYS
Unexpected error unsetting project secrets:
{"message":"You can't delete a reserved secret"}

$ supabase secrets set SUPABASE_SECRET_KEYS='{}' --project-ref xybpcsmjjcnkjwfsuder
Env name cannot start with SUPABASE_, skipping: SUPABASE_SECRET_KEYS
```

- `unset` → 平台拒绝：**"You can't delete a reserved secret"**
- `set` → CLI 拒绝：**"Env name cannot start with SUPABASE_"**

Management API（`/v1/projects/{ref}/secrets`）所需的 PAT 已过期（前序任务已确认 `/api-keys`、`/functions` 均 401），无可用令牌。因此该 Secret **只能经 Supabase Dashboard 手动删除/改写**，与任务步骤 2 的文字指引一致。

### 为什么它必须被移除（而非保留）

`_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 优先级（线上部署版本，已逐行复核）：

```
1. SB_SECRET_KEY                         → 空
2. SUPABASE_SECRET_KEYS["default"]       → 当前为「无效 key」(digest 499424d2)  ← 命中此处
3. SB_SERVICE_ROLE_KEY                   → 已删除（空）
4. SUPABASE_SERVICE_ROLE_KEY             → 平台内置有效 ← 目标回退项
```

`readNamedKey()` 逻辑：若 `SUPABASE_SECRET_KEYS` 为非空 JSON 且 `default` 字段有值，则**直接返回该值并短路**，永远到不了第 4 项。`SUPABASE_SECRET_KEYS["default"]` 当前为无效 key → RPC 调用（`payment_callbacks` 查询/写入）被数据库以 401 拒绝 → `payment-webhook-verify` 抛出 `VERIFICATION_SERVICE_FAILED`。

**移除 `SUPABASE_SECRET_KEYS` 后**：第 2 项取不到值 → 短路失败 → 落到第 4 项 `SUPABASE_SERVICE_ROLE_KEY`（平台内置、有效）→ RPC 恢复。

---

## 4. 已执行的验证（只读，无 DB 写入）

### 4.1 price-updater — 配置级信号（无写）
```
POST /functions/v1/price-updater  (X-Price-Updater-Secret: 错误值)
→ HTTP 401  {"success":false,"error":"unauthorized"}
```
- 认证门在 `validateServerConfig()` **之后**触发 → 证明 resolver 返回了**非空**值（否则返回 500 "Server configuration error"）。
- 认证失败发生在任何 service_role DB 调用之前 → **零 DB 写入、无 service_role 401**。
- ⚠️ 仅证明「非空」，不证明「有效」——当前仍返回无效 `SUPABASE_SECRET_KEYS` 值。

### 4.2 payment-webhook-verify — 未运行（故意）
- 该函数 `findByProviderTrade`（SELECT）在签名校验前执行；若 key 无效则抛 `VERIFICATION_SERVICE_FAILED`；若 key 有效则会 `insert` 一行测试回调（写库）。
- 因（a）当前 resolver 仍返回无效值，运行只会复现 `VERIFICATION_SERVICE_FAILED` 且**写入一行测试记录**；（b）本任务禁止修改数据库。故**暂不运行**，改为在 Dashboard 删除后由下方 §6 命令验证。

### 4.3 ai-scan — 未运行（技术限制）
- 其 `callRPC()` 吞掉异常返回 `null`（第 178–190 行），无法在响应中暴露 key 无效；且端到端需用户会话 JWT + 真实图片。列为**人工/负责人核验项**。

---

## 5. 必须由 CEO 在 Dashboard 执行的动作

路径（与任务步骤 2 一致）：
**Supabase Dashboard → 项目 `xybpcsmjjcnkjwfsuder` → Settings → Edge Functions → Secrets**

1. 找到 **`SUPABASE_SECRET_KEYS`**。
2. 点击删除（Delete）。
   - 若 Dashboard 同样因「保留项」拒绝删除，改用**改写**为其值为 `{}`（空对象 JSON）——resolver 的 `readNamedKey("{}")` 返回 `""`，同样短路失败并回退内置有效密钥。
3. 保存。**无需重新部署**（Edge Function Secret 为运行时环境变量，变更对后续调用即时生效；如保险可 redeploy 一次确认）。

> 删除/改写后，resolver 立即回退到内置有效 `SUPABASE_SERVICE_ROLE_KEY`，三个函数不再依赖任何泄露/无效凭据。

---

## 6. 删除后的验证命令（CEO 执行 Dashboard 动作后由我或你运行）

### 6.1 payment-webhook-verify（RPC 恢复决定性证据）
```bash
curl -s -X POST "https://xybpcsmjjcnkjwfsuder.supabase.co/functions/v1/payment-webhook-verify" \
  -H "apikey: sb_publishable_DqgJ_yvf_q8IpAJ8xlMbYQ_a0sotaD7" \
  -H "Content-Type: application/json" \
  --data @scripts/sample-alipay.json -w "\n[HTTP %{http_code}]\n"
```
- **预期**：`reason` ≠ `VERIFICATION_SERVICE_FAILED`（如 `ALIPAY_CONFIG_MISSING` —— 因 Beta 未配置支付宝密钥；或 `SIGNATURE_INVALID`）。这证明 DB 查询已成功（key 有效）。
- ⚠️ 此调用会向 `payment_callbacks` 写入 **1 行自拒绝测试记录**（verify_status=rejected，唯一 trade_no）。属良性、幂等产物；如不需要可告知我删除。

### 6.2 price-updater（带正确调用密钥，无 config 错误）
```bash
curl -s -X POST "https://xybpcsmjjcnkjwfsuder.supabase.co/functions/v1/price-updater" \
  -H "apikey: sb_publishable_DqgJ_yvf_q8IpAJ8xlMbYQ_a0sotaD7" \
  -H "Content-Type: application/json" \
  -H "X-Price-Updater-Secret: <PRICE_UPDATER_SECRET>" \
  -d '{"action":"fluctuate"}' -w "\n[HTTP %{http_code}]\n"
```
- **预期**：非 500 配置错误、非 `VERIFICATION_SERVICE_FAILED`；执行成功或返回动作相关结果（会触发价格模拟写库，属正常业务动作）。

### 6.3 ai-scan（人工核验）
- 经平台管理员账号登录后，对一张卡图发起识别，确认返回 `status:"success"` 且 `card_type` 分类正常，无 service_role 相关 401/500。

---

## 7. 是否可以进入 JWT Rotate（Legacy Revoke）？

**可以安全进入，但属独立动作且本任务明确禁止执行。**

- resolver 修复（本任务）与 JWT 签名密钥重生成（Dashboard → Settings → JWT Keys → Rotate → Revoke）是**两件独立的事**：
  - 本任务目标：让函数不再依赖无效/泄露覆盖项，改用内置有效密钥。
  - JWT Rotate 目标：使泄露的遗留 `service_role` JWT（`S9Nwx…`，仍 HTTP 200 在线）**本身失效**，关闭 P0。
- 二者顺序建议：先完成本任务 Dashboard 删除（函数改用内置有效密钥），再执行 JWT Rotate —— 此时重生成不会破坏任何函数（它们已不依赖遗留 JWT）。
- **P0 仍未闭环**：即便本任务完成，泄露 JWT `S9Nwx…` 仍在线有效，必须由 CEO 在 Dashboard 执行 Revoke 才关闭。本任务**未执行且禁止执行**该动作。

---

## 8. 约束与合规核对

| 约束 | 遵守 |
|---|---|
| 不修改业务代码 | ✅ 仅读源码 + CLI/Secret 操作，未改任何 `.ts/.js` |
| 不修改数据库 | ✅ 未跑 migration/SQL；验证尽量只读（仅 §6.1 会写 1 行测试回调，标注可选） |
| 不 migration | ✅ |
| 不 JWT Rotate | ✅ 未执行（仅分析） |
| 不 Legacy Revoke | ✅ 未执行 |
| 不 commit / push | ✅ 未做 git 操作 |

---

## 9. 文件与引用

- 源码（线上部署版，经 `supabase functions download` 拉取）：`/tmp/dl/supabase/functions/_shared/supabase-api-keys.mjs`、`payment-webhook-verify/{index.ts,verify.mjs}`、`price-updater/index.ts`、`ai-scan/index.ts`
- 前序任务：`CR0106B_SECRET_REWIRE_AUDIT.md`、`CR0106B_FUNCTION_ENTRY_CLEANUP_REPORT.md`、`CR0106B_DEPLOY_SOURCE_VERIFY_REPORT.md`、`CR0106B_SECRET_REWIRE_PLAN.md`、`CR0106B_SECRET_REWIRE_EXECUTE_REPORT.md`
- 本任务产出：`CR0106B_INVALID_SECRET_REMOVAL_REPORT.md`

---

## 10. 下一步

1. **CEO**：在 Dashboard 删除（或改写为 `{}`）`SUPABASE_SECRET_KEYS`（§5）。
2. **CEO 确认后**：我立即运行 §6.1/§6.2 验证，确认 RPC 恢复、无 `VERIFICATION_SERVICE_FAILED`、无 service_role 401，并据结果收尾本报告。
3. **独立动作（建议）**：Dashboard → JWT Keys → Rotate → **Revoke** 遗留签名密钥，关闭 P0（不在本任务范围，需你另行授权）。
