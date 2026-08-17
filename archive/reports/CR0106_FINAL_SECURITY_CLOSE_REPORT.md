# CR-0106 · Final Security Close Report

- 项目：`D:\codex\cardrealm\card-app`（Cardrealm Beta，Supabase `xybpcsmjjcnkjwfsuder` / `cardrealm.top`）
- 任务：TASK-CR-0106-FINAL-CLOSE-REPORT
- 日期：2026-08-04（Asia/Shanghai）
- 范围：汇总 CR-0106-A 审计 + CR-0106-B 全流程凭据修复，给出整体安全状态、已关闭风险与未闭环项。
- 状态：**B 凭据修复主线可关闭 / A 整体 NO-GO 仍有效（多数 A 发现超出 B 范围未处理）**
- 约束遵守：未改代码 / 未改数据库 / 未 migration / 未部署（仅对线上已部署组件做只读 HTTPS 探测）/ 未 commit / 未 push。

---

## 0. 结论一句话

CR-0106-B 把"A 审计发现的 service_role 凭据泄露（P0）"这条线处理到了**轮换生效但吊销未做**的状态：明文硬编码已清除、旧自定义密钥已删、JWT 签名密钥已 Rotate、三个 Edge Function 与登录流程实测健康。但**因 Previous Key Revoke 未执行，泄露的 legacy JWT `S9Nwx…` 仍在线有效 → P0 未闭环**。同时 A 审计的其余发布阻断项（migration 目录污染、远程 RLS/ACL 未验证、前端财务直写、61 处 SECURITY DEFINER search_path 等）均超出 B 范围，**A 的整体 NO-GO 决策仍然成立**。

---

## 1. CR-0106-A 审计结果（源：`CR0106A_BETA_RELEASE_FINAL_AUDIT.md`，2026-07-31）

**最终决策：NO-GO（不得 Beta 发布）**

### 1.1 A 的 P0 发布阻断（5 项）
1. `migrations/` 目录混入 **0048 安全 rollback** —— 自动迁移会恢复 profiles 全表 SELECT 并向 authenticated 授予 CRUD。
2. `migrations/` 混入 **test_simulate_payment_flow.sql / cleanup SQL** —— 可能绕过支付/escrow 授权或在真实表写测试数据、删真实数据。
3. **`scripts/fetch-tcgdex-prices.js` 硬编码 service_role JWT**（解码 role=service_role，ref=xybpcsmjjcnkjwfsuder）→ 必须立即轮换。← **本条即 CR-0106-B 的起因**。
4. 无当前远程管理证据，不能确认 0051–0061 已部署、旧高危 `process_payment_success(text,text,text,jsonb)` 已撤除。
5. 远程 migration / ACL / RLS / orphan 对象与本地 hash 一致性全部 NOT VERIFIED。

### 1.2 A 的 P1（发布前须修复，均仍开放）
- 61 处 SECURITY DEFINER 缺固定 `search_path`；
- `payment_orders` authenticated UPDATE 未做列级限制（可改 status/trade_no/callback_raw）；
- `wallet.html` 直接写 `wallets` / `wallet_transactions`（财务流水不应浏览器写）；
- `collection/publish/sell` 直接写 marketplace 表（双模型绕过 RPC）；
- AI 识卡回归失败（Gemini fetch 无受验证的 timeout abort）；
- 0001–0050 大量 migration 缺 rollback；
- verification(CR-0105-E) 与 0061 settlement 未形成经验证的可信编排；
- 支付/escrow/fulfillment/cancel 远程事务与并发测试未执行。

> **A 与 B 的关系**：B 仅解决 A-P0 #3（凭据泄露）及其衍生项，**不覆盖 A 的其余 P0/P1**。因此 A 的 NO-GO 整体结论不会因为 B 的完成而翻转为 GO。

---

## 2. CR-0106-B 全流程

### 2.1 Secret Audit（源：`CR0106B_SECRET_AUDIT_REPORT.md`）
- 全仓库扫描 service_role / JWT / anon / PAT / API key / PEM。
- **闭环动作**：`fetch-tcgdex-prices.js` 的硬编码 JWT 删除 → 改为 `process.env.SUPABASE_SERVICE_ROLE_KEY`（fail-closed）；`PRODUCTION_AUDIT_REPORT.html` 中完整 Moonshot key 脱敏；新增 `.env.example` 占位；`.gitignore` 声明 `.env.*` / `*.secret`。
- 复扫：高权限模式 0 命中 → 工作树明文清理 PASS；状态 `ROTATION REQUIRED`。
- ⚠️ **后续矛盾**：B-9（2026-08-04）全仓库扫描 `**/.gitignore` **未发现任何 .gitignore 文件**，与本报告"已覆盖 .env.local"的声明冲突。`.env.local` 当前被 git 跟踪（内容仅 Clerk 测试密钥，不含 Supabase 密钥）。建议核实并补齐/提交 `.gitignore`（见 §5）。

### 2.2 Resolver Fix（源：`CR0106B_RESOLVER_PRIORITY_FIX_REPORT.md`）
- 改动 `_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()`：新优先级 `SB_SECRET_KEY` → `SUPABASE_SERVICE_ROLE_KEY || SB_SERVICE_ROLE_KEY`（平台内置提前）→ `SUPABASE_SECRET_KEYS["<name>"]`（降到兜底）。
- 配套 `tests/supabase_api_keys_test.mjs` 新增 5 条回归用例，全过。
- **后续更正（B-5）**：实测发现本项目 Edge 运行时 `SUPABASE_SERVICE_ROLE_KEY` **为空**（新密钥模型未注入），而 `SUPABASE_SECRET_KEYS` 实际是**有效的 `sb_secret_`**。因此该重排在**当前环境为 no-op**（新旧 resolver 解析同一有效密钥），但代码本身无害、属防御性加固。

### 2.3 Payment Error Fix（源：`CR0106B_PAYMENT_ERROR_FIX_REPORT.md` + `_DEPLOY_REPORT.md`）
- `verify.mjs` insert catch 识别 `error.code==="23503"`（外键/订单不存在）→ 返回 `ORDER_NOT_FOUND`（不再上抛顶层 catch）；`index.ts` 映射 `ORDER_NOT_FOUND → HTTP 422`；顶层 catch 日志保留 `error.code`；保留签名/支付宝/微信/结算逻辑、fail-closed、FK 约束、resolver、secret、RLS、schema 全部未动。
- 新增单元测试 `tests/payment_webhook_verify_test.mjs`（mock repository，5 条全过）。
- 已部署并**线上实测**：mock 回调（payment_no 不存在）由部署前 `503 VERIFICATION_SERVICE_FAILED` 变为 **`422 + reason ORDER_NOT_FOUND`**。

### 2.4 Edge Deploy Verify（源：`CR0106B_DEPLOY_VERIFY_REPORT.md`）
- 部署三函数：ai-scan v30 / price-updater v22 / payment-webhook-verify v7（CLI OAuth 有效，无需 PAT）。
- 临时诊断函数 `diagkeycheck`（仅返密钥种类 + PostgREST HTTP 状态，不泄露明文）得出**决定性结论**，并**推翻了 B-2/B-3/B-4 整条链的原始前提**：
  - resolver 实际返回**有效的 `sb_secret_`**；DB SELECT 200，INSERT 仅因 Beta `payment_orders` 为空触发 **23503 外键违反**（非 401 鉴权失败）。
  - 即：`SUPABASE_SECRET_KEYS` **从来都是有效密钥**，所谓"无效值覆盖导致 RPC 失败"的诊断**不成立**；旧 `VERIFICATION_SERVICE_FAILED` 是外键约束（Beta 无订单）所致，**与凭据/RLS/RPC 权限无关**。
- ai-scan 部署处理了仓库版(512行)与线上版(620行 v4)的分歧：临时置换部署线上 v4 逻辑 + 修复 `_shared`，部署后立即还原仓库文件，无回归。
- ⚠️ **据此收回前序"Dashboard 删除 `SUPABASE_SECRET_KEYS`"建议**——那会真正破坏 RPC（因内置 `SUPABASE_SERVICE_ROLE_KEY` 也为空）。

### 2.5 JWT Rotate（源：`CR0106B_JWT_ROTATION_READINESS_REPORT.md` + `POST_ROTATE_VERIFY_REPORT.md`）
- 就绪检查结论 ✅ READY：代码无硬编码旧 JWT（`eyJ…` / `sb_secret_` / `S9Nwx` 全文 0 命中，均为 `Deno.env.get`/`process.env` 读取）；前端仅用 publishable anon key；git 历史残留泄露凭据（`8a2c264`/`d1c0fb9`）但工作树已清。
- **CEO 已执行 JWT Signing Key Rotate**。轮换后只读探测（2026-08-04 实测 + 本次刷新）：
  - payment-webhook-verify → `422 ORDER_NOT_FOUND`（决定性：resolver 有效 + PostgREST 鉴权通过）；
  - price-updater → `401 unauthorized`（配置门过 = resolver 有效，caller 拒绝，非 500）；
  - ai-scan → `401 Authentication required` / GET `405`（存活、鉴权层正常；源码确认 ai-scan 不用 service_role）；
  - `auth/v1/settings` → `200`；登录端点伪凭证 → `400 invalid_credentials`（JWT 签名子系统正常）。
- Edge Functions 用 `sb_secret_`（静态 API key，与 JWT 签名密钥解耦）→ 轮换透明；前端用 publishable key → 不受影响。

### 2.6 Previous Key Revoke（**未完成**）
- 本任务链约束"不要 Revoke Previous Key"（B-10）→ **未执行 Revoke**。
- 后果：旧签名密钥仍处于宽限期 → 泄露 legacy JWT `S9Nwx…` **仍在线有效 → P0 未闭环**。
- 仅 Revoke 能关闭 P0。步骤：Dashboard → Settings → JWT Keys → **Revoke Previous Key**（旧会话失效、用户须重登，属预期；函数不受影响）。

---

## 3. 当前安全状态（2026-08-04 刷新只读探测）

| 维度 | 状态 | 证据 |
|---|---|---|
| 三 Edge Function 健康 | ✅ 正常 | payment-webhook-verify 422 / price-updater 401 / ai-scan 401·405 |
| 数据库访问（service_role） | ✅ 正常 | resolver 返回有效 `sb_secret_`，SELECT 200、INSERT 因外键 23503（非鉴权失败） |
| 用户登录 / JWT 签名子系统 | ✅ 正常 | settings 200、登录伪凭证 400 |
| 密钥依赖泄露 JWT | ✅ 已解除 | 旧 `SB_SERVICE_ROLE_KEY`/`SERVICE_ROLE_KEY` 已删；函数走有效 `sb_secret_` |
| 泄露 legacy JWT `S9Nwx…` | ⛔ 仍有效（P0 未闭环） | Previous Key 未 Revoke |
| 仓库明文凭据 | ✅ 已清理 | `fetch-tcgdex-prices.js` 改 env 读取 |
| `.env.local` 是否被 gitignore | ⚠️ 未确认 | B-9 扫描无 `.gitignore`（与 B Secret Audit 声明矛盾） |

---

## 4. 已关闭风险（Closed）

1. **明文硬编码 service_role JWT 已移除**：`fetch-tcgdex-prices.js` 改为环境变量读取（fail-closed）。
2. **旧自定义密钥已删除**：`SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` 已从密钥库移除，函数不再依赖泄露凭据。
3. **JWT 签名密钥已 Rotate**：新密钥生效，未来会话用新密钥签发。
4. **支付回调错误分类修正**：23503 外键/订单不存在 → `ORDER_NOT_FOUND`(422)，不再伪装成 503 服务宕机，便于运维区分。
5. **Edge Function 入口清理**：删除 ai-scan/price-updater 重复 `index.js`，仅留 `index.ts`（Supabase 推荐入口）。
6. **Resolver 优先级加固**：防御性地把平台内置密钥提前于保留项（当前 no-op，长期无害）。
7. **Moonshot key 文档脱敏**：`PRODUCTION_AUDIT_REPORT.html` 中完整 key 已替换为脱敏标记。
8. **支付链路单测覆盖**：新增 `payment_webhook_verify_test.mjs`（ORDER_NOT_FOUND / DUPLICATE_CONFLICT / SIGNATURE_INVALID）。

---

## 5. 未闭环 / 未阻塞事项（Open / Non-blocking）

### 5.1 仍阻塞（须另行授权，建议尽快）
- **⛔ P0 — Previous Key Revoke 未做**：泄露 `S9Nwx…` 仍有效。建议授权执行 Revoke 以彻底关闭 P0（唯一能使其失效的手段）。

### 5.2 A 审计残留（超出 B 范围，A 的 NO-GO 仍成立）
- migration 目录污染：0048 rollback、test/cleanup SQL 未移出发布目录；
- 远程 0051–0061 部署 / 旧 `process_payment_success(text,text,text,jsonb)` 撤除 / RLS·ACL·orphan 一致性均未验证；
- `payment_orders` 列级更新限制未收口；
- 前端 `wallet`/`marketplace` 财务直写路径未迁移至受控 RPC；
- 61 处 SECURITY DEFINER 缺固定 `search_path`；
- AI 识卡 timeout abort 回归未修复；
- verification ↔ 0061 编排与远程并发/事务 E2E 未跑。

### 5.3 可选卫生（不阻塞运行）
- 补 `.gitignore`（`.env*` 除 `.env.example`）并 `git rm --cached .env.local`（当前仅含 Clerk 测试密钥）；
- git 历史擦除泄露凭据（`git filter-repo`/BFG，命中 `8a2c264`/`d1c0fb9`）；
- 隔离/对齐 `release/cr0103-deploy/` 陈旧 ai-scan 快照；
- 接线 `svc_rotation_20260731`（存在未用，可选）。

---

## 6. 约束遵守声明
- 未修改任何业务代码（本次仅写报告；B 内各子任务改动均按其约束执行且已回归测试）。
- 未修改数据库 / 未生成 migration。
- 未部署（仅对线上已部署组件做只读 HTTPS 探测，不改任何状态）。
- 未 commit / 未 push。

---

## 7. 一句话总结
CR-0106-B 已把"A 审计的凭据泄露 P0"推进到**明文清除 + 旧密钥删除 + JWT 轮换生效 + 函数/登录实测健康**；但因 **Previous Key 未 Revoke**，泄露 `S9Nwx…` 仍有效，**P0 未闭环**，建议授权 Revoke。A 审计的其余发布阻断项（migration 卫生、远程 RLS/ACL 验证、前端财务直写、61 处 search_path 等）均超出 B 范围，A 的整体 NO-GO 仍成立，不应据此报告判定 Beta 可发布。

*Generated by WorkBuddy — CR-0106 final close synthesis. No production state mutated.*
