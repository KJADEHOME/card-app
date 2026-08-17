# CR-0106-B-4 Resolver 优先级修复报告

- **项目**: Cardrealm Beta (`xybpcsmjjcnkjwfsuder`)
- **任务**: 调整 `resolveSecretApiKey()` 优先级，使平台内置 `SUPABASE_SERVICE_ROLE_KEY` 优先于保留项 `SUPABASE_SECRET_KEYS`，避免无效值覆盖有效平台密钥
- **日期**: 2026-08-04
- **状态**: ✅ **代码修复完成并通过本地测试（未部署，待 CEO 授权部署 / 无需再删保留 Secret）**
- **约束遵守**: 仅改 resolver 逻辑 / 未部署 / 未改 Supabase Secret / 未 JWT Rotate / 未 Legacy Revoke / 未 commit / 未 push

---

## 0. 执行摘要

| 项 | 结果 |
|---|---|
| 修改 `resolveSecretApiKey()` 优先级 | ✅ 完成（仅该函数） |
| 内置 `SUPABASE_SERVICE_ROLE_KEY` 优先于 `SUPABASE_SECRET_KEYS` | ✅ 已达成 |
| 保留项 `SUPABASE_SECRET_KEYS` 是否仍需 Dashboard 删除 | 🟢 **不再需要** —— 已被降级为“最后兜底”，在有效平台密钥存在时永不命中 |
| 本地单元测试（含回归用例） | ✅ 全部通过 |
| 部署到 Beta | ⛔ 本任务禁止部署 —— 修复已就绪，待授权部署后 RPC 即恢复 |
| P0（泄露 JWT `S9Nwx…` 仍在线有效） | ⚠️ **未关闭** —— 与本代码修复相互独立，仍需 Dashboard JWT Rotate → Revoke |

**结论**：上一任务 CR-0106-B-3 因 `SUPABASE_SECRET_KEYS` 为 Supabase 保留项、CLI/API/Dashboard 均无法删除而阻断。本任务改用**代码层解法**：重排 resolver 优先级，使保留项不再能覆盖有效平台密钥。这样即便保留项维持原样（不可删），函数也会直接使用平台内置有效密钥，RPC 即可恢复，**彻底解除对“删除保留 Secret”的依赖**。

---

## 1. 根因回顾（为何要改优先级）

`SUPABASE_SECRET_KEYS` 是 Supabase **Default Reserved Secret**：

- 部署源码（`supabase/functions/_shared/supabase-api-keys.mjs`）原优先级：

```
1. SB_SECRET_KEY                         → 空
2. SUPABASE_SECRET_KEYS["default"]       → 当前为「无效值」(digest 499424d2)  ← 命中此处，短路
3. SB_SERVICE_ROLE_KEY                   → 已删除（空）
4. SUPABASE_SERVICE_ROLE_KEY             → 平台内置有效 ← 目标回退项（原永远到不了）
```

- `readNamedKey()` 在 `SUPABASE_SECRET_KEYS` 为非空 JSON 且 `default` 有值时**直接返回并短路**，导致第 4 项（有效平台密钥）永远无法命中。
- 前序任务已删除 `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` 两个泄露凭据，但保留项 `SUPABASE_SECRET_KEYS` 不可经由任何自动化通道删除，遂阻断。

**本任务解法**：不依赖删除保留项，而是把“有效平台密钥”提到保留项**之前**。

---

## 2. 代码变更（仅 `resolveSecretApiKey`，其余业务不变）

文件：`supabase/functions/_shared/supabase-api-keys.mjs`

### 2.1 新优先级链

```
1. SB_SECRET_KEY                              → 显式直覆（最高优先级，管理员有意设置）
2. SUPABASE_SERVICE_ROLE_KEY                  → 平台内置有效密钥  ← 提前到此处
   || SB_SERVICE_ROLE_KEY                     → 自定义覆盖（已删除，空）
3. SUPABASE_SECRET_KEYS["<name>"]             → 保留项，降级为“最后兜底”
4. ""
```

要点：

- 第 1 项 `SB_SECRET_KEY` 仍保留为最高优先级（显式管理员覆盖意图，符合原设计）。
- 第 2 项将平台内置 `SUPABASE_SERVICE_ROLE_KEY`（Edge 运行时由 Supabase 自动注入、始终有效）提前到保留项之前 —— **这是本修复的核心**。
- 第 3 项 `SUPABASE_SECRET_KEYS` 降级为最后兜底：当且仅当没有显式覆盖、且没有有效平台/自定义 service-role 密钥时才会被读取，因此即便其值无效，也**不会再覆盖**有效密钥。
- `readNamedKey()`、`adminApiHeaders()`、`resolvePublishableApiKey()` **均未改动**，保持其他业务不变。

### 2.2 为何保留项可“留着不动”

在 Beta Edge 运行时，`SUPABASE_SERVICE_ROLE_KEY` 由平台自动注入且始终有效，因此新优先级链在第 2 项即返回，根本不会走到第 3 项。保留项 `SUPABASE_SECRET_KEYS` 无论内容如何（无效值 / `{}` / 空），都不再影响解析结果。故 **CR-0106-B-3 的“Dashboard 删除保留项”不再是恢复 RPC 的前置条件**。

---

## 3. 测试更新（新增回归用例）

文件：`tests/supabase_api_keys_test.mjs`（Node `node:assert/strict`，直接 `node` 运行）

新增用例覆盖新优先级与向后兼容：

| 用例 | 输入 | 期望 |
|---|---|---|
| 核心回归 | `SUPABASE_SERVICE_ROLE_KEY`(有效) + `SUPABASE_SECRET_KEYS`(无效值) | 返回**平台密钥**（非无效保留值） |
| 自定义覆盖 | `SB_SERVICE_ROLE_KEY`(legacy) + `SUPABASE_SECRET_KEYS`(无效值) | 返回 legacy |
| 显式最高 | `SB_SECRET_KEY` + 平台密钥 + 保留项(无效) | 返回 `SB_SECRET_KEY` |
| 向后兼容 | 仅 `SUPABASE_SECRET_KEYS`(无效值) | 仍返回该值（最后兜底语义保留） |
| 命名解析 | `SB_SECRET_KEY_NAME=payments` + `SUPABASE_SECRET_KEYS={payments:...}` | 返回命名值 |

既有用例（含 `SUPABASE_SECRET_KEYS: "not-json"` 抛 `SUPABASE_SECRET_KEYS_INVALID`、publishable 解析、`adminApiHeaders` 等）**全部保留并通过**，未破坏原有行为。

---

## 4. 测试结果

```bash
$ node --version
v22.22.2
$ node tests/supabase_api_keys_test.mjs
Supabase API key compatibility tests passed
```

✅ 全部断言通过（既有 + 新增回归用例）。

---

## 5. 约束与合规核对

| 约束 | 遵守 |
|---|---|
| 仅修改 resolver 逻辑 | ✅ 只改 `resolveSecretApiKey()`；`readNamedKey`/`adminApiHeaders`/`resolvePublishableApiKey` 未动 |
| 保持其他业务不变 | ✅ 未触及任何 `.ts` 函数体、未改数据库、未 migration |
| 不部署 | ✅ 未执行 `supabase functions deploy` / 未 redeploy |
| 不修改 Supabase Secret | ✅ 未改任何线上 Secret（保留项维持原样即可） |
| 不 JWT Rotate | ✅ 未执行（仅分析） |
| 不 Legacy Revoke | ✅ 未执行 |
| 不 commit / push | ✅ 未做 git 操作 |

---

## 6. 部署后验证（待 CEO 授权部署后由我/你运行）

> RPC 恢复**仅取决于部署本代码变更**，不再依赖 Dashboard 删除保留项。

### 6.1 payment-webhook-verify（RPC 恢复决定性证据）
```bash
curl -s -X POST "https://xybpcsmjjcnkjwfsuder.supabase.co/functions/v1/payment-webhook-verify" \
  -H "apikey: sb_publishable_DqgJ_yvf_q8IpAJ8xlMbYQ_a0sotaD7" \
  -H "Content-Type: application/json" \
  --data @scripts/sample-alipay.json -w "\n[HTTP %{http_code}]\n"
```
- **预期**：`reason` ≠ `VERIFICATION_SERVICE_FAILED`（如 `ALIPAY_CONFIG_MISSING` 或 `SIGNATURE_INVALID`）—— 证明 DB 查询已成功（key 有效）。
- ⚠️ 此调用会向 `payment_callbacks` 写入 1 行自拒绝测试记录（幂等），属良性产物。

### 6.2 price-updater（无 config 错误）
```bash
curl -s -X POST "https://xybpcsmjjcnkjwfsuder.supabase.co/functions/v1/price-updater" \
  -H "apikey: sb_publishable_DqgJ_yvf_q8IpAJ8xlMbYQ_a0sotaD7" \
  -H "Content-Type: application/json" \
  -H "X-Price-Updater-Secret: <PRICE_UPDATER_SECRET>" \
  -d '{"action":"fluctuate"}' -w "\n[HTTP %{http_code}]\n"
```
- **预期**：非 500 配置错误、非 `VERIFICATION_SERVICE_FAILED`。

### 6.3 ai-scan（人工核验）
- 平台管理员登录后对卡图发起识别，确认 `status:"success"` 且分类正常，无 service_role 401/500。

---

## 7. 与 P0 的关系（重要区分）

- **本修复**：确保三个 Edge Function **不再使用**无效/泄露覆盖项，改用平台内置有效密钥。恢复函数可用性。
- **P0（泄露遗留 JWT `S9Nwx…` 仍 HTTP 200 在线）**：该凭据本身仍有效，与“函数用哪个密钥”是两件事。即便本修复上线，泄露 JWT 仍是潜在有效凭证。
- **关闭 P0 仍需**：Supabase Dashboard → Settings → JWT Keys → Rotate → **Revoke** 遗留签名密钥。此动作独立于本任务，且本任务明确禁止执行，需你另行授权。

---

## 8. 下一步

1. **CEO 授权部署**：`supabase functions deploy`（需重新部署引用该 `_shared` 模块的三个函数：`ai-scan` / `price-updater` / `payment-webhook-verify`），使新优先级生效。
   - 由于修复已解除对“删除保留项”的依赖，**此步无需再动 `SUPABASE_SECRET_KEYS`**。
2. **部署后**：我立即运行 §6.1/§6.2 验证 RPC 恢复、无 `VERIFICATION_SERVICE_FAILED`、无 service_role 401。
3. **（独立，建议）**：Dashboard → JWT Keys → Rotate → **Revoke** 遗留 `S9Nwx…`，关闭 P0。

---

## 9. 文件与引用

- 改动：`supabase/functions/_shared/supabase-api-keys.mjs`（`resolveSecretApiKey` 优先级重排）
- 测试：`tests/supabase_api_keys_test.mjs`（新增 5 条回归/兼容用例）
- 前序任务：`CR0106B_INVALID_SECRET_REMOVAL_REPORT.md`（本任务的前置阻断）、`CR0106B_SECRET_REWIRE_EXECUTE_REPORT.md`、`CR0106B_DEPLOY_SOURCE_VERIFY_REPORT.md`
- 本任务产出：`CR0106B_RESOLVER_PRIORITY_FIX_REPORT.md`
