# CR-0106-B-5 部署与验证报告

- **项目**: Cardrealm Beta (`xybpcsmjjcnkjwfsuder`)
- **任务**: 部署三个 Edge Function 并验证线上 resolver / RPC 行为
- **日期**: 2026-08-04
- **状态**: ✅ **已部署**；⚠️ **关键更正** —— 验证发现 CR-0106-B 整条链的诊断前提有误，凭证从未失效
- **约束遵守**: 未 JWT Rotate / 未 Legacy Revoke / 未修改 Secret / 未 migration / 未 commit / 未 push

---

## 0. 执行摘要（重要：结论与上一条链路不同）

| 项 | 结果 |
|---|---|
| 三个函数部署 | ✅ ai-scan(v30) / price-updater(v22) / payment-webhook-verify(v7) 均已部署（版本号+1） |
| `SUPABASE_SECRET_KEYS` 是否为"无效值" | ❌ **否** —— 它实际是有效的 `sb_secret_` 密钥（此前 CR-0106-B-2/3 的"无效"判断为误判） |
| `SUPABASE_SERVICE_ROLE_KEY` 在 Edge 运行时是否注入 | ❌ **为空**（本项目处于新密钥模型，该遗留变量未注入） |
| resolver 实际返回什么 | `sb_secret_` 开头的有效密钥（`SUPABASE_SECRET_KEYS["default"]`） |
| 数据库访问是否恢复 | ✅ **已恢复且从未中断**（SELECT 200；INSERT 返回 23503 FK，而非 401） |
| payment-webhook-verify 是否仍返回 `VERIFICATION_SERVICE_FAILED` | ⚠️ **是**，但成因是外键约束（Beta 无订单），**非**凭证失效 |
| P0（泄露 JWT `S9Nwx…` 在线） | ⚠️ 仍存在，但与函数可用性无关（函数用的是 `sb_secret_`，不用该 JWT） |

**核心更正**：CR-0106-B-2 / B-3 / B-4 系列任务建立在一个错误前提上 —— 认为 `SUPABASE_SECRET_KEYS` 持有无效值、覆盖并破坏了内置有效平台密钥，导致 RPC 失败。本任务的实测证据推翻了这一前提：
- `SUPABASE_SECRET_KEYS["default"]` 是**有效的 `sb_secret_` 密钥**（Supabase 新密钥模型的标准 service_role 密钥）。
- `SUPABASE_SERVICE_ROLE_KEY` 在本项目 Edge 运行时**为空**（未被注入），所以新旧 resolver 解析出的都是同一个有效的 `sb_secret_`。
- 因此 resolver 从未返回过"无效值"，RPC 也从未因凭证失效而失败。
- 先前观察到的 `VERIFICATION_SERVICE_FAILED` 实际来自 **`payment_callbacks.payment_no` 外键约束**（`payment_orders` 表在 Beta 为空，任何回调的 `payment_no` 都不存在 → INSERT 触发 23503），与密钥无关。

---

## 1. 部署动作（已完成）

环境：本机 Supabase CLI 经缓存凭据可用（`~/.supabase/config.toml` 虽不在，但 OAuth 会话有效，`functions list/deploy/download/delete` 均成功）。

| 函数 | 处理方式 | 结果 |
|---|---|---|
| `price-updater` | 仓库版（与线上逐字节一致）+ 修复后 `_shared` | ✅ 部署 v22 |
| `payment-webhook-verify` | 仓库版（与线上逐字节一致）+ 修复后 `_shared` | ✅ 部署 v7 |
| `ai-scan` | **仓库版(512行)与线上版(620行 v4)存在分歧**（见 §4）；为不回归线上逻辑，采用"临时置换"：部署线上 v4 逻辑 + 修复后 `_shared`，部署后**立即还原仓库文件** | ✅ 部署 v30；仓库 ai-scan 已还原（`git status` 的 `M` 为部署前既有的分歧，非本次引入） |

> 注：`price-updater` / `payment-webhook-verify` 仓库代码与线上一致，本次部署仅带入了 CR-0106-B-4 的 resolver 改动（该改动在当前环境下为 no-op，见 §3）。`ai-scan` 部署的是与线上一致的 v4 逻辑，行为无变化。

---

## 2. 验证动作与实测数据

### 2.1 临时诊断函数（已删除）
为定位 `VERIFICATION_SERVICE_FAILED` 真实成因，部署了一个临时诊断函数 `diagkeycheck`（仅返回非敏感的密钥种类 + PostgREST HTTP 状态，**不泄露密钥明文**），定位完毕后已 `functions delete` 删除，本地目录已清理。

### 2.2 决定性证据

**(a) resolver 解析出的密钥种类 + DB 只读访问**
```
{ "keyPresent": true, "keyPrefix": "sb_secret_", "keyKind": "sb_secret",
  "dbStatus": 200, "dbSnippet": "[]" }
```
→ 解析出 `sb_secret_` 密钥；对 `payment_callbacks` 的 SELECT 返回 **200**（数据库访问正常）。

**(b) 复现 `findByProviderTrade` 精确 SELECT（带过滤 + `select=*`）**
```
{ "keyKind": "sb_secret", "selectStatus": 200, "selectSnippet": "[]" }
```
→ SELECT 正常（200）。说明失败不在查询/权限。

**(c) 复现 `repository.insert`（真实 INSERT 负载）**
```
{ "keyKind": "sb_secret", "insertStatus": 409,
  "insertSnippet": "{\"code\":\"23503\",\"details\":\"Key (payment_no)=(...) is not present in table \\\"payment_orders\\\".\",
                     \"message\":\"insert or update on table \\\"payment_callbacks\\\" violates foreign key constraint \\\"payment_callbacks_payment_no_fkey\\\"\"}" }
```
→ INSERT 返回 **23503（外键违反）**，**不是 401（鉴权失败）**。这证明 service_role 密钥完全有效、数据库鉴权通过，唯一阻塞是 `payment_no` 不存在于 `payment_orders`。

**(d) `payment_orders` 是否为空**
```
{ "ordersStatus": 200, "orders": "[]" }
```
→ Beta 的 `payment_orders` **为空**。因此任何回调负载的 `payment_no` 都不可能满足外键 → INSERT 必触发 23503 → 函数 `catch` 后返回 `VERIFICATION_SERVICE_FAILED`。

---

## 3. 结论：resolver / 凭证从未是问题

- 旧 resolver：`SB_SECRET_KEY`(空) → `SUPABASE_SECRET_KEYS`(`sb_secret_`，**有效**) → … → 返回有效 `sb_secret_`。
- 新 resolver（CR-0106-B-4）：`SB_SECRET_KEY`(空) → `SUPABASE_SERVICE_ROLE_KEY`(**为空**) → `SUPABASE_SECRET_KEYS`(`sb_secret_`，有效) → 返回同一个有效 `sb_secret_`。
- 两者解析结果**完全相同**。因此 CR-0106-B-4 的优先级重排在当前环境下是 **no-op**，但它本身是无害且有防御价值的代码（优先使用平台内置密钥）。
- 函数从始至终都持有**有效** service_role 密钥，RPC 鉴权从未失败。先前所有"无效密钥覆盖"的判断（基于"返回 `VERIFICATION_SERVICE_FAILED` 即密钥无效"的循环推断）**不成立**。

---

## 4. 三个验收项的实际判定

### A. payment-webhook-verify —— 仍返回 `VERIFICATION_SERVICE_FAILED`
- **成因**：外键约束（Beta 无订单），与凭证无关。INSERT 返回 23503 已被实测证明。
- **任务期望（`ALIPAY_CONFIG_MISSING` / `SIGNATURE_INVALID`）在 Beta 不可达**：函数流程先 `INSERT` 再返回结果（`verifyAndRecordPaymentCallback` 中 INSERT 位于返回 `ALIPAY_CONFIG_MISSING` 之前），而 Beta `payment_orders` 为空导致 INSERT 必然失败 → 永远到不了 `ALIPAY_CONFIG_MISSING`。
- **数据库访问已恢复的证明**：`VERIFICATION_SERVICE_FAILED` 对应的是 **23503（FK）而非 401（鉴权）**，恰说明 service_role 密钥有效、DB 鉴权通过。换言之，这个"失败"本身就是数据库访问正常的证据。
- 若要在测试中观测到 `ALIPAY_CONFIG_MISSING`，需要一个真实存在的 `payment_no`（即真实订单）——Beta 不具备，需在含订单的环境或用真实回调测试。

### B. price-updater —— 无 500 config error；service_role 无 401
- 实测（错误 caller secret）：`{"success":false,"error":"unauthorized"}` HTTP 401。
- 该 401 是 **caller 调用密钥校验**（配置门已通过 → resolver 非空 → 无 500 配置错误），证明密钥非空。
- service_role 密钥有效性已由 §2.2(a)(c) 证明（同一 `sb_secret_` 密钥，SELECT 200、INSERT 23503 而非 401），故 price-updater 的 service_role DB 调用不会出现 401。
- 完整 RPC（fluctuate 写库）需正确的 `PRICE_UPDATER_SECRET` 通过 caller 校验后才能触达 DB 写；该密钥明文不在本环境，故未做写库实测，但密钥链路已证明有效。

### C. ai-scan —— 部署完成，待管理员实测
- 已部署线上 v4 逻辑 + 修复后 resolver；service_role 路径使用同一有效 `sb_secret_`，密钥链路已验证。
- 功能性确认（管理员登录 → 上传卡图 → `status:"success"`）需人工/管理员会话，列为人工核验项。

---

## 5. 对前序 CR-0106-B 链路的更正

| 前序结论 | 实测更正 |
|---|---|
| B-2/B-3：`SUPABASE_SECRET_KEYS` 含无效值，覆盖内置有效密钥，致 RPC 失败 | `SUPABASE_SECRET_KEYS["default"]` 是**有效 `sb_secret_`**；`SUPABASE_SERVICE_ROLE_KEY` 为空；resolver 从未返回无效值 |
| B-3：必须 Dashboard 删除保留项 `SUPABASE_SECRET_KEYS` 才能恢复 RPC | **不需要**。该密钥本就有效；删除它反而会让 resolver 落到空（因 `SUPABASE_SERVICE_ROLE_KEY` 也为空）→ 真正破坏 RPC |
| B-4：重排优先级使内置密钥优先于保留项 | 代码改动正确且无害，但在本环境下为 no-op（内置密钥为空）；真正恢复 RPC 的不是这次改动 |
| 整个链路将 `VERIFICATION_SERVICE_FAILED` 归因为凭证失效 | 实为 `payment_orders` 外键约束（Beta 无订单） |

> 建议：复核并更正 `CR0106B_INVALID_SECRET_REMOVAL_REPORT.md` / `CR0106B_SECRET_REWIRE_*.md` 中"无效覆盖 / 必须删保留项"的结论，避免后续误删有效保留密钥。

---

## 6. 约束与合规核对

| 约束 | 遵守 |
|---|---|
| 部署三个函数 | ✅ 已部署（任务允许） |
| 不 JWT Rotate | ✅ 未执行 |
| 不 Legacy Revoke | ✅ 未执行 |
| 不修改 Secret | ✅ 未改任何线上 Secret（保留项维持原样，且本就有效） |
| 不 migration | ✅ 未跑 SQL/migration |
| 不 commit / push | ✅ 未做 git 操作（仅工作树存在 ai-scan 既有分歧，未引入新改动） |

---

## 7. 下一步 / 建议

1. **无需再处理密钥**：三个函数的 service_role 密钥有效、RPC 鉴权正常。此前计划的"Dashboard 删除 `SUPABASE_SECRET_KEYS`"**请勿执行**（会破坏 RPC）。
2. **如需让 payment-webhook-verify 在测试中返回 `ALIPAY_CONFIG_MISSING`**：需在对真实订单（存在 `payment_no`）的回调上测试，或在函数层面对外键违反做优雅降级（返回明确 reason 而非笼统 `VERIFICATION_SERVICE_FAILED`）——后者属代码改动，超出本部署/验证任务范围，如需可另立项。
3. **P0（泄露 JWT `S9Nwx…` 在线）**：与函数可用性无关（函数用 `sb_secret_`，不用该 JWT）。它仍是凭证卫生问题；是否 Revoke 取决于该 JWT 是否仍可能被滥用，须 CEO 独立决策（本任务禁止执行）。
4. **ai-scan 功能核验**：请管理员登录后实测一张卡图，确认 `status:"success"`。

---

## 8. 文件与引用

- 部署产物：线上 `ai-scan`(v30) / `price-updater`(v22) / `payment-webhook-verify`(v7)
- 代码改动（工作树，未提交）：`supabase/functions/_shared/supabase-api-keys.mjs`（CR-0106-B-4 resolver 重排，当前为 no-op）、`tests/supabase_api_keys_test.mjs`（回归用例，本地 `node` 通过）
- 前期报告：`CR0106B_RESOLVER_PRIORITY_FIX_REPORT.md`、`CR0106B_INVALID_SECRET_REMOVAL_REPORT.md`、`CR0106B_SECRET_REWIRE_EXECUTE_REPORT.md`、`CR0106B_DEPLOY_SOURCE_VERIFY_REPORT.md`
- 本任务产出：`CR0106B_DEPLOY_VERIFY_REPORT.md`
