# CR0107_RELEASE_REMEDIATION_ROADMAP

- 任务：TASK-CR-0107-A_RELEASE_READINESS_REMEDIATION_PLAN
- 日期：2026-08-04（Asia/Shanghai）
- 范围：仅对 CR-0106-A Beta Release Audit 的 NO-GO 剩余项做**重新分类 + 优先级规划**
- 性质：**纯规划报告，不改代码 / 不生成 migration / 不部署 / 不 commit / 不 push**

---

## 0. 前提与边界

### 0.1 CR-0106 状态对齐
- ✅ **CR-0106-B 凭据安全专项已关闭**（按本任务背景描述：Secret Audit、硬编码清理、Resolver 审查、Edge 验证、支付错误分类、JWT Rotate、Previous Key Revoke、Legacy JWT Revoke 均完成）。泄露 legacy JWT `S9Nwx…` 的凭据类 P0 已闭环。
- ⛔ **CR-0106-A Beta Release Audit 仍 NO-GO**：A 审计的绝大多数发布阻断项不在 B 范围内，截至目前未处理。

### 0.2 本路线图与 CR-0106-A 的映射
CR-0106-A §9 原 P0/P1/P2 在本路线图中按"上线风险 + 修改范围 + 依赖关系"重新编排为：
- **P0（发布阻断）**：目录污染 + 远程未验证 —— 任何一项未消，自动化发布即不可信。
- **P1（发布前必修）**：search_path、payment_orders 权限、前端财务/市场直写，以及原 A 审计的 rollback 覆盖、支付闭环编排、并发事务测试。
- **P2（可延期登记）**：AI timeout 回归、文档卫生、git 历史清理、管理通知直写、CI 门禁、专用 DB 角色。

### 0.3 现场新发现（影响 P1 现状判定）
`supabase/migrations/` 中自 2026-08-01/02 新增了一批 **timestamped 锁定迁移**（本地已写入但未部署、未远程验证）：
- `20260801122058_transaction_write_surface_lockdown.sql`
- `20260801123516_product_catalog_write_surface_lockdown.sql`
- `20260802024426_enforce_payment_callback_failed_reason.sql`
- `20260802040335_secondary_market_security_invoker.sql`
- `20260802074652_consignments_read_surface_lockdown.sql`
- `20260802100000_recognition_product_identity.sql`
- `20260802113000_card_collection_quantity_upsert.sql`

这意味着 P1-3/P1-4（前端直写）**可能已在本地部分收敛**，但：
1. 它们仍只是本地文件，**远程未验证** → 落入 P0-2 的核验范围；
2. 它们与原有数字编号迁移混在同一目录，进一步加剧 P0-1 的"两套编号体系"混乱；
3. 不能在未核验远程前假设它们已生效。

---

## 1. 当前 Beta 发布阻断清单（P0 / P1 / P2 重新分类）

### P0 — 发布阻断（任一未消即 NO-GO）

#### P0-1. Migration 目录污染
目录内混入非 forward 发布 SQL，自动化迁移工具若按文件名全量执行，会**回滚安全修复 / 写入测试数据 / 删除真实数据**。

**Rollback（危险）：**
- `0044_financial_fk_safety_rollback.sql`
- `0048_profiles_rls_security_fix_rollback.sql` —— 明确会**恢复 profiles 全表 SELECT + 向 authenticated 授予 CRUD**，直接推翻 0048 forward 的安全修复。

**Test / Check / Cleanup / Fix（危险）：**
- `test_simulate_payment_flow.sql` —— 创建 SECURITY DEFINER 函数、search_path=public、绕过发货/escrow 授权、**向真实表写测试数据并向卖家余额入账**。
- `cleanup_test_payment_data.sql` —— 直接 DELETE `notifications / wallet_transactions / escrow_records / payment_orders / orders`。
- `check_0035_critical.sql` / `check_0035_status.sql` / `fix_0035_field_mismatch.sql` / `test_0038_sh003c_phase1.sql` / `test_0044_financial_fk_safety.sql`。

**编号体系混乱（加剧 P0-1）：**
- 0034 四个同号（`_fix_batch1/_fix_batch2/_fix_public_prefix/_tiered_market_system`）；
- 编号缺口 0046 / 0047；
- 新 timestamped 迁移与数字编号混放（见 §0.3）。

#### P0-2. 远程 Supabase 状态未验证（NOT VERIFIED REMOTE）
无当前授权管理通道（或通道已过期），**不能证明远程与本地一致**：
- 0051–0061 是否已部署、hash 是否与本地一致；
- 远程 RLS 实际状态（尤其 0048 profiles、payment_callbacks FORCE RLS）；
- ACL / `pg_proc` / `pg_policy` / `pg_class` / trigger / `pg_depend`；
- **orphan objects**：`public.test_simulate_payment_flow()` 若中途失败可能残留；
- 旧高危 `process_payment_success(text,text,text,jsonb)` 是否仍存在且对 PUBLIC/anon/authenticated 可执行（A 审计 §7.2 列为 P0 blocker）；
- 新 timestamped 锁定迁移是否已在远程生效。

---

### P1 — 发布前必须修复

**下方 P1-1~P1-4 为本任务要求的四项；P1-5~P1-7 为 A 审计 §9 延伸必修项，纳入本路线图以免遗漏。**

#### P1-1. 61 处 SECURITY DEFINER 缺固定 search_path
167 处 SECURITY DEFINER 中，61 处正式 migration 定义未固化 `search_path`。集中分布在 0009–0032（充值审核、AI 限流、市场定价、交易、Portfolio、管理员、直播交易）。必须以**远程最终 catalog** 逐项核对实际生效 overload / prosecdef / proconfig / proacl。

#### P1-2. payment_orders 更新权限收敛
0036 "Users can update own payment orders" 用 `auth.uid()=user_id` 作为 USING/WITH CHECK，但**未限制可更新列**。authenticated 用户理论上可直接改 `status / provider / trade_no / callback_raw` 等服务端字段，破坏支付审计状态或制造 DoS。须收口为只读或专用 RPC。

#### P1-3. wallet.html 财务直写
- `wallet.html` 直接 INSERT `wallets`；
- `wallet.html` 直接 INSERT `wallet_transactions` 作为充值申请（财务流水，不应由浏览器写入）。
- 现状：本地已有 `20260801123516_product_catalog_write_surface_lockdown.sql` 等，可能部分收敛，但**远程未验证**。

#### P1-4. marketplace 前端直写
- `collection.html` 直接 INSERT/UPDATE `market_listings`；
- `publish.html` 直接 INSERT `market_listings`；
- `sell.html` 直接 INSERT `consignments`；
- 风险：market_listings 与 consignments 双客户端写模型，易绕过库存/定价/状态/审计规则。
- 现状：本地已有 `consignments_read_surface_lockdown.sql` 等，可能部分收敛，但**远程未验证**。

#### P1-5. 0001–0050 缺 rollback（可审计恢复方案）
A 审计 §9 P1.5：至少须为 Beta 实际发布集合提供可审计的回滚/恢复方案，否则发布不可回退。

#### P1-6. 支付闭环可信编排未集成
A 审计 §7.2 / §9 P1.6：verification Edge Function 成功后，由哪个可信组件调用 0061（`process_payment_success(uuid)`）尚未形成经验证的可信调用编排；官方支付宝/微信 sandbox E2E 未跑。

#### P1-7. 远程并发 / 重复事务测试未执行
A 审计 §9 P1.7：callback/payment/escrow 数据库并发与重复回调事务测试未运行。

---

### P2 — 可延期但需登记（owner + 截止日期 + 风险接受）

#### P2-1. AI scan timeout abort 回归
A 审计 §8：本地回归 FAIL，`ai-scan/index.ts` 不含 `controller.abort()`，Gemini fetch 无受验证的超时中止路径。须修复实现或经审核更新测试契约后重跑。

#### P2-2. 文档卫生 / migration 编号规范
0034 重复编号、0046/0047 缺号、数字编号与 timestamped 混放。不能在未知远程历史上直接重命名，须先对账。

#### P2-3. git 历史清理
泄露 JWT 残留在历史提交 `8a2c264` / `d1c0fb9`（已不在工作树）。轮换+Revoke 后凭据变 inert，但历史擦除为可选加固；另须补 `.gitignore`（`env*` 排除 `.env.example`，当前全仓库无解 → `.env.local` 被跟踪）。

#### P2-4. 管理通知浏览器直写
`admin-orders.html` 由前端直接 INSERT `notifications`，审计/幂等不足，应迁移至 admin RPC。

#### P2-5. 自动检查 CI 门禁
migration allowlist、禁止 rollback/test/cleanup、SECURITY DEFINER search_path、PUBLIC EXECUTE、secret scan、远程 drift 门禁。

#### P2-6. 专用 DB 角色替代 service_role
webhook 使用比 service_role 更小权限的专用角色。

---

## 2. 推荐执行顺序

排序维度：**风险优先级 → 上线影响 → 修改范围**。

| 序 | TASK | 优先级 | 理由 |
|---|---|---|---|
| 1 | CR-0107-02 远程核验（建通道 + 导出 catalog） | P0 | **所有后续判断的先决条件**；把"未知"变"已知"，否则后面每项都靠猜。建通道不改动任何对象。 |
| 2 | CR-0107-01 migration 目录污染清理 | P0 | 纯文件移动（移出发布目录 / 建 allowlist），**零运行风险**，立即消除自动部署误执行危险。可立即做。 |
| 3 | CR-0107-05 / 06 前端财务/市场直写收口 | P1 | 修改范围中等（前端 + 可能 RLS migration）；直接影响资金安全，先于底层 search_path。 |
| 4 | CR-0107-04 payment_orders 列级限制 | P1 | 单表 RLS migration，范围小但资金相关。 |
| 5 | CR-0107-03 61 处 search_path 收口 | P1 | 需结合 CR-0107-02 的远程 catalog 逐项核对，范围大，放核验后。 |
| 6 | CR-0107-07 rollback 覆盖 + 支付闭环编排 + 并发测试 | P1 | 依赖前序对象落地与远程核验，是 GO 前最后一道资金链路验证。 |
| 7 | CR-0107-08 / 09 / 10 / 11 / 12 | P2 | 可并行或延期，须登记 owner 与风险接受。 |

**关键依赖**：CR-0107-02 必须在 CR-0107-03 / 04 / 05 / 06 的"远程验证"步骤之前完成；CR-0107-01 与 CR-0107-02 互不阻塞，可并行启动。

---

## 3. 整改任务拆分

### TASK-CR-0107-01 — Migration 目录污染清理（P0-1）
- **目标**：将 rollback / test / check / cleanup / fix SQL 移出 `supabase/migrations/` 发布目录，建立明确的部署 allowlist；解决 0034 同号与编号缺口（仅登记，不重命名）。
- **风险**：低（纯文件移动，不触库）。中（若 allowlist 配置错，可能漏部署 forward）。
- **修改文件范围**：`supabase/migrations/`（移出 9 个非 forward 文件到 `supabase/migrations/_quarantine/` 或独立 `scripts/`）；新增部署 allowlist 清单文件。
- **是否 migration**：否（仅移动既有文件，不新建 SQL）。
- **是否部署**：否（部署工具配置调整，不部署新对象）。
- **验证方式**：① `ls supabase/migrations/` 仅剩 forward + timestamped；② 用 `--include` allowlist 模拟 `supabase db push --dry-run` 确认不执行被 quarantined 文件；③ grep 确认无 `rollback`/`test_simulate`/`cleanup` 在发布目录。

### TASK-CR-0107-02 — 远程 Supabase 状态核验（P0-2）
- **目标**：通过授权管理通道导出远程 catalog，与本地对账，明确"已部署 / 未执行 / 漂移 / orphan"。
- **风险**：中（需 CEO 提供有效 PAT 或 Dashboard 导出；不改对象）。
- **修改文件范围**：无代码改动；产出 `remote_audit_<date>.json` 证据文件。
- **是否 migration**：否。
- **是否部署**：否。
- **验证方式**：① `supabase migration list` 比对 0051–0061 状态与 hash；② SQL 导出 `pg_proc`(prosecdef/proconfig/proacl)、`pg_policy`、`pg_class` ACL、`pg_depend`；③ 确认 `process_payment_success(text,text,text,jsonb)` 不存在且无 PUBLIC/anon/authenticated execute；④ 确认 `public.test_simulate_payment_flow()` 无残留；⑤ 确认 0048 profiles RLS 与 payment_callbacks FORCE RLS 远程生效。

### TASK-CR-0107-03 — 61 处 SECURITY DEFINER search_path 收口（P1-1）
- **目标**：为 61 处缺 `search_path` 的 SECURITY DEFINER 函数补 `SET search_path = ''`（或显式 schema），消除 search_path 注入面。
- **风险**：中（函数定义变更，需先在 Beta 验证行为不变；错改可能破坏函数逻辑）。
- **修改文件范围**：集中在 0009–0032 相关 migration（追加 `ALTER FUNCTION ... SET search_path = ''` 补丁 migration）；结合 CR-0107-02 远程逐项核对。
- **是否 migration**：是（新增补丁 migration）。
- **是否部署**：是（部署到 Beta 后验证）。
- **验证方式**：① 本地 `pg_get_functiondef` 静态扫描 0 遗漏；② 远程 `proconfig` 复核；③ 关键函数（充值审核/AI 限流/市场定价）冒烟调用。

### TASK-CR-0107-04 — payment_orders 更新权限收敛（P1-2）
- **目标**：将 0036 authenticated UPDATE 策略收敛为列级 WITH CHECK，禁止改 `status/provider/trade_no/callback_raw` 等服务端字段；或改为只读 + 专用 RPC。
- **风险**：中（RLS 变更可能影响现有合法前端更新路径，需回归）。
- **修改文件范围**：payment_orders RLS 策略（新增补丁 migration）。
- **是否 migration**：是。
- **是否部署**：是。
- **验证方式**：① authenticated 尝试 UPDATE `status` 应被 RLS 拒绝（测试用非特权会话）；② 合法更新路径（如取消/退款状态由 RPC 写）不受影响；③ 远程 RLS 复核。

### TASK-CR-0107-05 — wallet.html 财务直写收口（P1-3）
- **目标**：移除 `wallet.html` 对 `wallets` / `wallet_transactions` 的浏览器直写，改为受控 RPC（初始化 + 充值申请）。
- **风险**：中（前端改动 + 新/改 RPC + 可能 RLS；影响充值链路）。
- **修改文件范围**：`wallet.html`（及关联 JS）；新增/改 `wallet_init` / `create_recharge_request` RPC；wallet 表 RLS 收敛。注：本地 `20260801123516_product_catalog_write_surface_lockdown.sql` 可能已部分覆盖，须先 CR-0107-02 确认远程。
- **是否 migration**：可能（取决于 RLS 收敛是否需补丁）。
- **是否部署**：是（前端 + 函数）。
- **验证方式**：① 浏览器网络面板确认无直写 `wallets`/`wallet_transactions`；② 充值申请走 RPC 且服务端校验；③ 财务流水不可由客户端伪造。

### TASK-CR-0107-06 — marketplace 前端直写收口（P1-4）
- **目标**：移除 `collection.html`/`publish.html`/`sell.html` 对 `market_listings`/`consignments` 的浏览器直写，统一走 RPC；理顺市场产品模型。
- **风险**：中（多页面改动 + RPC；双模型合并需谨慎）。
- **修改文件范围**：上述 3 个 HTML/JS；market_listings/consignments 写入 RPC（已存在 create_marketplace_order 等可作为基准）；相关 RLS。注：本地 `consignments_read_surface_lockdown.sql` 等可能已部分覆盖，须先 CR-0107-02 确认。
- **是否 migration**：可能。
- **是否部署**：是。
- **验证方式**：① 浏览器确认无直写 market_listings/consignments；② 发布/寄售走 RPC 且服务端校验库存/定价/状态；③ 远程 RLS 复核。

### TASK-CR-0107-07 — rollback 覆盖 + 支付闭环编排 + 并发测试（P1-5/6/7）
- **目标**：① 为 Beta 实际发布集合补可审计 rollback；② 集成 verification → 0061 可信调用编排；③ 在 Beta 跑 callback/payment/escrow 并发与重复回调事务测试 + 支付宝/微信官方 sandbox E2E。
- **风险**：高（资金链路，须隔离环境 + 充分回退）。
- **修改文件范围**：`supabase/rollbacks/`（补全）；EDge Function / 调度编排（若需可信组件调用 0061）；测试脚本。
- **是否 migration**：部分（rollback 补全）。
- **是否部署**：是（Beta 隔离环境）。
- **验证方式**：① rollback 演练可恢复；② 模拟重复 callback 幂等（第二次被拒）；③ 并发 escrow 冻结一致；④ 官方 sandbox E2E 全链路 paid→frozen escrow。

### TASK-CR-0107-08 — AI scan timeout abort 回归（P2-1）
- **目标**：为 `ai-scan/index.ts` 的 Gemini fetch 增加受验证的 `AbortController` 超时中止；或经审核更新测试契约后重跑。
- **风险**：低（单函数改动）。
- **修改文件范围**：`supabase/functions/ai-scan/index.ts`；对应测试。
- **是否 migration**：否。
- **是否部署**：是（函数）。
- **验证方式**：① 本地单测断言 `controller.abort()` 存在且超时路径可达；② 模拟 Gemini 超时返回优雅失败而非挂起；③ 真实 JPEG 冒烟仍成功。

### TASK-CR-0107-09 — 文档卫生 / migration 编号规范（P2-2）
- **目标**：登记 0034 同号、0046/0047 缺号、数字与 timestamped 混放问题；在远程对账后制定规范化方案（不盲目重命名）。
- **风险**：低。
- **修改文件范围**：文档 + 可能的迁移归档（需先 CR-0107-02）。
- **是否 migration**：谨慎（避免重命名导致 drift）。
- **是否部署**：否（先文档化）。
- **验证方式**：① 编号冲突清单；② 规范化方案经 review 通过。

### TASK-CR-0107-10 — git 历史清理（P2-3）
- **目标**：擦除历史提交 `8a2c264`/`d1c0fb9` 中的泄露 JWT 残留；补 `.gitignore` 排除 `.env.local`（保留 `.env.example`）。
- **风险**：中（改写历史需协调协作者；`.gitignore` 改动安全）。
- **修改文件范围**：`.gitignore`；git filter-repo / BFG 操作（需 CEO 授权且不在本任务执行）。
- **是否 migration**：否。
- **是否部署**：否。
- **验证方式**：① `git log -S 'S9Nwx'` 无命中；② `.env.local` 不再被跟踪；③ 协作者重新 clone 验证。

### TASK-CR-0107-11 — 自动检查 CI 门禁（P2-5）【可选】
- **目标**：建 CI 检查 migration allowlist、禁止 rollback/test/cleanup、search_path、PUBLIC EXECUTE、secret scan、远程 drift。
- **风险**：低。
- **修改文件范围**：CI 配置 + 检查脚本。
- **是否 migration**：否。
- **是否部署**：否（CI）。
- **验证方式**：① 故意提交污染 SQL 被 CI 拦截；② secret pattern 命中拦截。

### TASK-CR-0107-12 — 专用 DB 角色替代 service_role（P2-6）【可选】
- **目标**：webhook 使用更小权限专用角色。
- **风险**：中（权限模型重构）。
- **修改文件范围**：DB 角色 + Edge Function 连接配置。
- **是否 migration**：是。
- **是否部署**：是。
- **验证方式**：① 专用角色仅具 payment_callbacks 必要权限；② webhook 正常。

---

## 4. Beta Release Gate（NO-GO → GO 判定条件）

以下**全部**满足，且重新执行 CR-0106-A 审计达到 GO，方可将 Beta 发布状态由 NO-GO 翻转为 GO。任一 P0/P1 未关闭，维持 NO-GO。

### Gate 准入清单
| # | 条件 | 对应 TASK | 关闭证据 |
|---|---|---|---|
| G1 | migration 发布目录仅含 forward + 已核验 timestamped，allowlist 生效 | CR-0107-01 | 目录清单 + dry-run |
| G2 | 远程 catalog 已导出并与本地对账，无未执行/漂移/orphan | CR-0107-02 | remote_audit JSON |
| G3 | 旧 `process_payment_success(text,text,text,jsonb)` 确认不存在且无 PUBLIC/anon/authenticated exec | CR-0107-02 | pg_proc 复核 |
| G4 | 61 处 search_path 全部固化且远程复核通过 | CR-0107-03 | proconfig 复核 |
| G5 | payment_orders 列级限制生效，服务端字段不可被客户端改 | CR-0107-04 | RLS 测试 |
| G6 | wallet.html 无财务直写，充值走受控 RPC | CR-0107-05 | 网络面板 + RPC 测试 |
| G7 | marketplace 无前端直写，统一走 RPC | CR-0107-06 | 网络面板 + RPC 测试 |
| G8 | Beta 发布集合具备可审计 rollback | CR-0107-07 | rollback 演练 |
| G9 | verification → 0061 编排集成且官方 sandbox E2E 通过 | CR-0107-07 | E2E 报告 |
| G10 | 并发/重复 callback/payment/escrow 事务测试通过 | CR-0107-07 | 事务测试报告 |
| G11 | P2 项已登记 owner + 截止日期 + 风险接受（或已关闭） | CR-0107-08~12 | 登记记录 |

### 翻转动决流程
1. 所有 G1–G10 绿 + G11 登记完成 → 重新执行 CR-0106-A 全量审计。
2. 审计产出 GO → CEO/安全负责人 sign-off → Beta 发布状态翻 GO。
3. 任一 G 项红 → 维持 NO-GO，回到对应 TASK。

### 不计入 Gate 的已关闭项（来自 CR-0106-B）
硬编码 service_role JWT 清除、resolver 加固、Edge Function 验证、支付错误分类（23503→ORDER_NOT_FOUND 422）、JWT Rotate + Previous Key Revoke + Legacy JWT Revoke —— 这些**不阻塞** Beta Gate，但作为 B 专项已关闭记录在案。

---

## 5. 约束遵守声明

本报告仅做分类与规划：**未修改代码 / 未生成 migration / 未部署 / 未 commit / 未 push**。所有整改动作（CR-0107-xx）均列为待执行 TASK，需 CEO 逐项授权后由后续任务实施。

WAITING CEO REVIEW
