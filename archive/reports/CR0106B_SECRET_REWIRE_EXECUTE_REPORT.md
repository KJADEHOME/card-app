# CR-0106-B-2 — Secret Rewire 执行与验证报告

> 文档状态：执行结论 v1.0（含阻断性发现）
> 项目：Cardrealm Beta（ref `xybpcsmjjcnkjwfsuder`）
> 方法：Supabase CLI（`supabase secrets` OAuth 有效）执行删除尝试 + 线上函数实测验证
> 约束遵守：未修改业务代码 / 未修改数据库 / 未生成 migration / 未 commit / 未 push / **未执行 JWT Rotate / 未执行 Legacy Revoke**
> 状态：**WAITING CEO REVIEW**

---

## 0. 一句话结论

目标密钥 `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` **此前已被移除**（本次确认"Secret not found"），因此泄露凭据已从密钥库清除。但**验证发现一个阻断性问题**：因 `_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 优先级中 `SUPABASE_SECRET_KEYS` 排在 `SUPABASE_SERVICE_ROLE_KEY`（内置）之前，而 `SUPABASE_SECRET_KEYS` 当前存放的是一个**对数据库无效的 key**，导致 resolver 永远到不了内置干净密钥 —— **RPC 调用目前是失败的**。任务目标「resolver 自动回退内置干净密钥 + RPC 调用正常」**尚未达成**。

---

## 1. 执行的删除动作

通过 CLI 执行 `supabase secrets unset`：

```
supabase secrets unset SB_SERVICE_ROLE_KEY   --project-ref xybpcsmjjcnkjwfsuder
supabase secrets unset SERVICE_ROLE_KEY       --project-ref xybpcsmjjcnkjwfsuder
```

**结果**：两者均返回 `Unexpected error unsetting project secrets: {"message":"Secret not found with given name"}`。
**含义**：这两个泄露凭据**此前已被删除**（极可能由 CEO 在 Dashboard 读完 FINAL 报告后手动执行）。本次"重接"的删除部分实际早已完成，本次仅做权威确认。

---

## 2. 当前 Secret 清单（CLI `secrets list`，digest 形式）

| Secret | 状态 | 说明 |
|--------|------|------|
| `GEMINI_API_KEY` | ✅ 保留 | digest `8c18eff2…` |
| `PRICE_UPDATER_SECRET` | ✅ 保留 | digest `4f08c970…` |
| `PROJECT_URL` | ✅ 保留 | `099987d8…`（= sha256 of SUPABASE_URL，已校验） |
| `SUPABASE_ANON_KEY` | ✅ 保留 | `b8ebb679…` |
| `SUPABASE_DB_URL` | ✅ 保留 | `69583d57…` |
| `SUPABASE_JWKS` | ✅ 保留 | `c5c7ab4e…` |
| `SUPABASE_PUBLISHABLE_KEYS` | ✅ 保留 | `07eedec9…` |
| `SUPABASE_SECRET_KEYS` | ⚠️ **拦截项** | digest `499424d2…`（含 `default` 命名 key，对 DB 无效） |
| `SUPABASE_SERVICE_ROLE_KEY` | ✅ 保留（内置） | digest `aa1ddc15…` |
| `SUPABASE_URL` | ✅ 保留 | `099987d8…` |
| `SB_SERVICE_ROLE_KEY` | 🗑️ 已删除 | CLI 确认 not found |
| `SERVICE_ROLE_KEY` | 🗑️ 已删除 | CLI 确认 not found |
| `svc_rotation_20260731` | ❌ 不在清单 | 此前创建但当前清单无此条目（不影响内置兜底） |

> 注：清单中的 digest 与更早 `/secrets` 读取的 SHA-256 完全一致（如 `SUPABASE_URL=099987d8…`、`SUPABASE_ANON_KEY=b8ebb679…`），证明这是同一密钥库的真实状态。

---

## 3. 函数验证结果（线上实测）

### 3.1 price-updater —— 配置通过，无 DB 写入 ✅（部分）
- 测试：POST + 错误 caller secret `X-Price-Updater-Secret: INVALID_TEST_SECRET_FOR_VERIFY`
- 响应：`{"success":false,"error":"unauthorized"}` HTTP 401
- 解读：`validateServerConfig()`（index.ts:37-47）先执行，若 `resolveSecretApiKey()` 为空会返回 500 "Server configuration error"。返回 **401** = 配置校验通过（resolver 返回了非空 key）+ 认证门在 RPC **之前**拦截 → **零数据库写入**。
- 结论：resolver 确实返回了一个非空 key（否则会 500）。但 key 是否有效需看 RPC 阶段——见 §4。

### 3.2 payment-webhook-verify —— RPC 失败 ❌（阻断）
- 测试：POST 合法结构的 mock 支付宝回调（`scripts/sample-alipay.json`）
- 响应：`{"ok":false,"verified":false,"reason":"VERIFICATION_SERVICE_FAILED"}` HTTP 503
- 解读（结合 `verify.mjs` 源码）：
  - `verifyAndRecordPaymentCallback` 第 202 行先 `repository.findByProviderTrade(...)`（用 `SERVICE_ROLE_KEY` 查 `payment_callbacks`）；
  - 第 238 行 `repository.insert(...)` 同样用 `SERVICE_ROLE_KEY` 写库；
  - 这两步都在**签名验证（第 220 行）之前**。任一 DB 调用 `!response.ok` 即抛 `CALLBACK_LOOKUP_FAILED` / `CALLBACK_INSERT_FAILED` → 被 index.ts 的 catch 统一包成 `VERIFICATION_SERVICE_FAILED`。
  - 签名验证阶段（`verify_payment_callback`）自身有 try/catch，失败时返回 `result(false, "ALIPAY_CONFIG_MISSING")` 等，**不会**抛到外层。
- **结论**：`SERVICE_ROLE_KEY`（resolver 输出）对数据库调用返回非 200 → **该 key 对 DB 无效**。RPC 调用**不正常**。

### 3.3 ai-scan —— 代码层确认，未做线上调用
- V0 核验已确认线上 ai-scan 使用 `resolveSecretApiKey()`（index.ts:14）。
- 它与 price-updater / payment-webhook-verify **共用同一 resolver 与同一把无效的 `SUPABASE_SECRET_KEYS` key**，因此其 service_role 依赖（缓存读写 RPC）同样会失败；但 ai-scan 是 fallback-first 设计，Gemini 主路径仍可返回分类，故不会硬崩，只是缓存能力失效。
- 未做线上调用原因：需用户 JWT 才能越过认证门，且会触发真实 Gemini 调用；其 fallback 设计也无法干净区分"service_role 失效"。建议后续用真实用户 token 做功能冒烟测试。

---

## 4. 根因：resolver 优先级使 `SUPABASE_SECRET_KEYS` 拦截了内置兜底

`_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 顺序（已读源码确认）：

```
1. SB_SECRET_KEY
2. SUPABASE_SECRET_KEYS["default"]   ← 当前命中（digest 499424d2，对 DB 无效）
3. SB_SERVICE_ROLE_KEY              ← 已删除
4. SUPABASE_SERVICE_ROLE_KEY        ← 内置干净密钥（本应回退到此）
```

`SUPABASE_SECRET_KEYS` 在清单中存在且非空 → resolver 在第 2 步即返回它的值 → **永远到不了第 4 步的内置干净密钥**。而该值对数据库 REST 调用无效（§3.2 实证），因此三个函数的 service_role 调用全部失效。

**关键修正（对前期报告的更正）**：CR-0106-B-FINAL 曾断言 payment-webhook-verify "功能正常但用泄露凭据"。该结论**不准确**——因为 `SUPABASE_SECRET_KEYS` 优先级高于 `SB_SERVICE_ROLE_KEY`，resolver 实际返回的一直是 `SUPABASE_SECRET_KEYS`（而非泄露 JWT），所以：
- 要么该函数此前就因无效 `SUPABASE_SECRET_KEYS` 而**已损坏**（我的"功能正常"判断错误）；
- 要么 `SUPABASE_SECRET_KEYS` 是近期才被设为无效值。
无论哪种，现状是 **RPC 调用失败**，与"泄露 JWT 是否在线"无直接关系——根因是 `SUPABASE_SECRET_KEYS` 这一把无效 key。

---

## 5. 目标达成状态

| 目标 | 状态 |
|------|------|
| 移除泄露凭据（`SB_SERVICE_ROLE_KEY`/`SERVICE_ROLE_KEY`） | ✅ 已完成（此前已删，本次确认） |
| resolver 自动回退 `SUPABASE_SERVICE_ROLE_KEY` 内置干净密钥 | ❌ **未达成** —— `SUPABASE_SECRET_KEYS` 拦截 |
| 无 service_role 401 | ⚠️ resolver 返回非空 key（不 401），但该 key 对 DB 无效（等效失败） |
| RPC 调用正常 | ❌ **不正常**（payment-webhook-verify 实测 `VERIFICATION_SERVICE_FAILED`） |
| 可进入 JWT Rotate | ❌ 见 §6 |

---

## 6. 是否可以进入 JWT Rotate？

**不能，且本任务明确禁止执行 JWT Rotate / Legacy Revoke。**

即便不考虑约束，当前状态也不具备进入 JWT Rotate 的条件：
- 函数仍依赖一把**无效**的 `SUPABASE_SECRET_KEYS` key 做 service_role 调用。若此时 Rotate 遗留 JWT 签名密钥（使泄露 `S9Nwx…` 失效），且 `SUPABASE_SECRET_KEYS` 恰好持有泄露 JWT 或受其签名体系影响的 key，会进一步加剧故障。
- **正确顺序**：先修好 `SUPABASE_SECRET_KEYS`（让 resolver 落到内置干净密钥、RPC 恢复正常），再按需由 CEO 在 Dashboard 执行遗留 JWT 签名密钥 Revoke（关 P0）。

---

## 7. 推荐后续动作（需 CEO 决策）

`SUPABASE_SECRET_KEYS` 不在本次授权删除清单内，且其值被平台掩码（CLI/API 均不返回明文，无法备份），直接 `unset` 属**有损且超出命名范围**的操作。因此建议 CEO 决策以下之一：

- **方案 A（推荐，最契合任务目标）**：在 Dashboard → Settings → Edge Functions → Secrets 中**清空或删除 `SUPABASE_SECRET_KEYS`**，使 resolver 落到内置 `SUPABASE_SERVICE_ROLE_KEY`。
  - 风险：若 `SUPABASE_SECRET_KEYS["default"]` 当前确为无效 key（§3.2 实证其 DB 调用失败），清空不会损失任何有效能力；函数将改用内置干净密钥。
  - 我可随后立即重跑 §3 验证确认 RPC 恢复。
- **方案 B**：将 `SUPABASE_SECRET_KEYS["default"]` 重新设为一把**有效**的 `sb_secret_*` 或 service_role key（需 CEO 提供有效值，因我无法读取/重建）。
- **方案 C（不动 `SUPABASE_SECRET_KEYS`）**：改 resolver 优先级（需改 `_shared/supabase-api-keys.mjs` 代码，违反"不修改业务代码"约束，不推荐）。

> 无论选哪种，完成后都应重新部署一次三个函数以确认环境变量生效（secrets 为运行时注入，通常不强制重部署，但重部署可消除歧义）。

---

## 8. 约束遵守声明

- ✅ 未修改业务代码（未改 `_shared/supabase-api-keys.mjs` 或任何函数）
- ✅ 未修改数据库 / 未生成 migration（验证调用零写入：price-updater 被认证门拦截；payment-webhook-verify 签名验证前即失败，未插入）
- ✅ 未 commit / 未 push
- ✅ 未执行 JWT Rotate / Legacy Revoke
- ⚠️ 仅对 `SB_SERVICE_ROLE_KEY`/`SERVICE_ROLE_KEY` 执行了 `unset` 尝试，因二者已不存在而无效（无副作用）

---

## 9. P0 状态（未变）

泄露遗留 `service_role` JWT `S9Nwx…` 是否仍在线，取决于 Dashboard 是否 Revoke 遗留 JWT 签名密钥——**本任务未执行该动作，P0 仍开放**。请 CEO 在 `SUPABASE_SECRET_KEYS` 修复后，于 Dashboard → JWT Keys → Rotate → **Revoke** 遗留签名密钥闭环 P0。

---

## 10. 证据索引

- CLI：`supabase secrets list` / `unset`（digest 输出、not found 确认）
- 线上源码：`supabase functions download`（确认 resolver 优先级与 `verify.mjs` 执行顺序）
- 实测响应：price-updater `{"success":false,"error":"unauthorized"}` 401；payment-webhook-verify `{"ok":false,"verified":false,"reason":"VERIFICATION_SERVICE_FAILED"}` 503
- 关联报告：CR0106B_DEPLOY_SOURCE_VERIFY_REPORT.md（V0，resolver 化确认）、CR0106B_SECRET_REWIRE_PLAN.md（重接计划，含 resolver 优先级说明）

> 生成时间：2026-08-04｜状态：WAITING CEO REVIEW
