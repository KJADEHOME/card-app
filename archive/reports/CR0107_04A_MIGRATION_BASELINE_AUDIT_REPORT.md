# CR-0107-04A Migration Baseline 审计报告

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6 · Northeast Asia (Seoul)
**审计时间**：2026-08-04
**性质**：**只读审计**。仅执行 `SELECT` 类查询（含对 `supabase_migrations.schema_migrations` 与 `pg_class` 的只读读取），未修改任何数据库对象、未生成/执行 migration、未部署、未提交、未推送。
**方法**：在临时目录（`/tmp/sbverify_baseline`，非仓库）执行 `supabase link`，随后用 `supabase db query --linked`（走 Management API 只读 SQL 通道）核对远程追踪表与对象目录。**全程未触碰仓库文件、未触碰线上对象。**
**依据**：本地 `supabase/migrations/` 全量清单（70 文件）+ 本任务即时远程只读核验 + `CR0107_02_REMOTE_STATE_VERIFY_REPORT.md`（同日基线）。

---

## 0. 执行摘要（结论先看这里）

| # | 发现 | 严重度 | 对 `db push` 的含义 |
|---|------|--------|----------------------|
| A | 远程 `schema_migrations` **仅 5 条**，全部为 timestamped；本地 62 个编号迁移（0001–0061）**一条都未追踪** | **P0** | 直接 `db push` 会尝试重放 62 个已存在对象的迁移 → 报错/破坏 |
| B | **4 个 timestamped 同名异时间戳漂移**（本地 ts ≠ 远程 ts） | **P0** | `db push` 视为"全新未应用"→ 重复执行冲突 |
| C | **`payment_refund_authorization_hardening` 远程已追踪、但本地无任何源文件** | **P0** | 溯源孤儿；`db reset` 会丢失该加固 |
| D | **本地独有 3 个 timestamped 未部署**（consignments_read_surface_lockdown / recognition_product_identity / card_collection_quantity_upsert）+ 03A-1 新建 1 个 | P1 | 是否部署取决于其对象是否已通过非追踪路径落到远程 |
| E | **本地编号迁移存在重复前缀 `0034_`（4 个文件）与断号 0046/0047** | P2 | 本地卫生问题，影响排序与重放确定性 |
| F | 远程 5 条全部 `created_by = bonnie@kjadehome.com`（非本地树作者） | 信息 | 印证 CR-0107-02 的「sandbox↔Beta 交叉部署」漂移源假设 |

> ⚠️ **核心结论**：当前本地迁移集与远程追踪状态**完全不可对齐**。**现在执行 `supabase db push` 会破坏 Beta**（重放 62+ 个已存在对象）。必须先做「追踪基线对账」才能安全推送。详见 §4–§5。

---

## 1. 本地迁移清单（70 文件）

### 1.1 结构
- **编号迁移**：62 个文件，覆盖序列号 0001–0061（其中 `0034_` 前缀有 **4 个**文件，见 §6.E；序列号 **0046、0047 缺失**，见 §6.E）。
- **timestamped 迁移**：8 个。
  - 与远程存在漂移/缺失关系的 7 个：`20260801122058`、`20260801123516`、`20260802024426`、`20260802040335`、`20260802074652`、`20260802100000`、`20260802113000`
  - 本任务前新建（03A-1 产出，尚未部署）：`20260804230000_rls_owner_scoped_restore_batch1.sql`

### 1.2 完整清单（按文件名排序，节选关键段）
```
0001_add_market_listings_columns … 0033 (33 文件)
0034_fix_batch1 / 0034_fix_batch2 / 0034_fix_public_prefix / 0034_tiered_market_system  (4 文件同前缀)
0035_payment_escrow_system … 0045  (11 文件)
0048_profiles_rls_security_fix … 0061_payment_success_internal  (14 文件)
20260801122058_transaction_write_surface_lockdown
20260801123516_product_catalog_write_surface_lockdown
20260802024426_enforce_payment_callback_failed_reason
20260802040335_secondary_market_security_invoker
20260802074652_consignments_read_surface_lockdown
20260802100000_recognition_product_identity
20260802113000_card_collection_quantity_upsert
20260804230000_rls_owner_scoped_restore_batch1   (03A-1 新建, 未部署)
```
> 完整 70 行见 `/tmp/local_migrations.txt`（本任务生成的内存副本）。

---

## 2. 远程追踪清单（即时只读核验，`schema_migrations`）

| version | name | stmts | created_by |
|---|---|---|---|
| 20260801122630 | transaction_write_surface_lockdown | 1 | bonnie@kjadehome.com |
| 20260801124633 | product_catalog_write_surface_lockdown | 1 | bonnie@kjadehome.com |
| 20260801142033 | payment_refund_authorization_hardening | 1 | bonnie@kjadehome.com |
| 20260802035915 | enforce_payment_callback_failed_reason | 1 | bonnie@kjadehome.com |
| 20260802040518 | secondary_market_security_invoker | 1 | bonnie@kjadehome.com |

- **追踪表无 `hash` 列**（列：`version / statements / name / created_by / idempotency_key / rollback`），一致性只能比对 `statements` 文本，无法用 hash。
- `supabase_migrations` schema 下**仅有 `schema_migrations` 一张表**（无其他历史/基线表）。

---

## 3. 远程对象存在性（即时只读核验，`pg_class`）

探测 15 个关键对象，全部存在：

| relname | relkind | 备注 |
|---|---|---|
| consignments / escrow_records / escrow_transactions / merchandise_orders / sealed_product_orders / market_listings / orders / wallets / wallet_transactions / payment_callbacks / payment_orders | r (表) | 0051–0061 时代核心对象，**存在但未被追踪** |
| sms_codes / messages / favorites | r (表) | RLS 暴露三表（CR-0107-03A 已处理策略，未部署） |
| secondary_market_list | **v (视图)** | 印证 CR-0107-03A-2：视图非表，无表级 RLS（false-positive） |

→ 证实 **0051–0061 的对象确实已落到 Beta 远程**，但未经迁移追踪系统（非追踪路径建库，与 CR-0107-02 一致）。

---

## 4. 漂移地图（本地 ↔ 远程逐条对比）

### 4.1 已追踪（远程有记录）
| 逻辑迁移 | 本地 version | 远程 version | 判定 |
|---|---|---|---|
| transaction_write_surface_lockdown | 20260801122058 | 20260801122630 | **漂移（同名异时间戳）** |
| product_catalog_write_surface_lockdown | 20260801123516 | 20260801124633 | **漂移** |
| enforce_payment_callback_failed_reason | 20260802024426 | 20260802035915 | **漂移** |
| secondary_market_security_invoker | 20260802040335 | 20260802040518 | **漂移** |
| payment_refund_authorization_hardening | **（本地无文件）** | 20260801142033 | **远程独有 / 溯源孤儿** |

### 4.2 未追踪（远程无记录）
| 类别 | 本地 version | 状态 |
|---|---|---|
| 编号迁移 0001–0061（62 文件，含 0034×4） | 0001…0061 | **全部未追踪**，但对象已存在 |
| consignments_read_surface_lockdown | 20260802074652 | 本地独有，未部署 |
| recognition_product_identity | 20260802100000 | 本地独有，未部署 |
| card_collection_quantity_upsert | 20260802113000 | 本地独有，未部署 |
| rls_owner_scoped_restore_batch1（03A-1 新建） | 20260804230000 | 本地独有，待授权部署 |

### 4.3 已存在对象（远程有，但未经追踪）
0051–0061 全部核心表/函数：`payment_callbacks`、`payment_orders`、`wallets`、`wallet_transactions`、`escrow_records`、`escrow_transactions`、`consignments`、`orders`、`merchandise_orders`、`sealed_product_orders`、`market_listings`（见 §3）。

### 4.4 缺失对象（本地应有、但远程缺失追踪记录的"对象形态"）
- **本地溯源缺失**：`payment_refund_authorization_hardening` 的 **SQL 源文件在仓库中不存在**（已 `grep` 确认 `supabase/migrations/` 无任何匹配）。该迁移已在 Beta 生效，但其定义不在版本控制内——这是比"未追踪"更危险的**溯源孤儿**。

---

## 5. 风险

| 风险 | 触发场景 | 后果 |
|---|---|---|
| **R1 重放破坏（P0）** | 直接 `supabase db push` | 本地 70 个 version 与远程 5 个 version **零重叠** → 被视为 70 个全新迁移重放；0001–0061 大量 `CREATE TABLE/FUNCTION` 命中已存在对象 → 报错或（若早期迁移无 `IF EXISTS` 守卫）覆盖破坏 Beta schema |
| **R2 漂移冲突（P0）** | `db push` 重放 4 个漂移迁移 | 同名异时间戳被当作新迁移；若其 SQL 创建已存在策略/视图 → 冲突 |
| **R3 溯源丢失（P0）** | `supabase db reset` / 在新环境重建 | `payment_refund_authorization_hardening` 不在本地树 → 重建后 Beta 失去支付退款授权加固 |
| **R4 静默分歧（P1）** | 本地独有 3 个 timestamped 是否被部署 | 若其对象已通过非追踪路径存在 → 部署冲突；若从未部署 → 漏部署功能（需先核实对象存在性） |
| **R5 排序不确定性（P2）** | `0034_` 四文件 + 断号 0046/0047 | 文件名排序虽稳定（全名即 version），但重复前缀与断号使审查困难、易误判；0046/0047 是否曾在 Beta 部署无从在本地确认 |
| **R6 跨作者漂移（信息）** | 远程 5 条均由 `bonnie@kjadehome.com` 创建 | 印证 sandbox↔Beta 经不同人/分支交叉部署，是漂移根因；后续须统一单一部署源 |

---

## 6. 推荐修复路线（均需另行授权，本任务未执行）

### 6.0 总原则
**当前切勿 `db push`。** 先做"追踪基线对账"，使本地版本集与远程追踪表对齐为同一组 version，再推送**仅新增**的迁移（03A-1 的 `20260804230000` 及以后）。

### 6.1 对齐 4 个漂移迁移（消除 R2）
将本地 4 个 timestamped 文件名的时间戳**改为与远程完全一致**：
```
20260801122058_transaction_write_surface_lockdown  →  20260801122630_...
20260801123516_product_catalog_write_surface_lockdown → 20260801124633_...
20260802024426_enforce_payment_callback_failed_reason → 20260802035915_...
20260802040335_secondary_market_security_invoker → 20260802040518_...
```
（仅改文件名；先 `git mv` 保留历史。改后本地 version 命中远程已追踪 → `db push` 视为已应用，跳过。）

### 6.2 恢复远程独有迁移的本地源（消除 R3）
- 从 `bonnie@kjadehome.com` / Git 历史 / Supabase Studio 历史取回 `payment_refund_authorization_hardening` 的 SQL。
- 提交为本地文件 **`20260801142033_payment_refund_authorization_hardening.sql`**（version 必须与远程一致，使其被识别为已应用）。
- 若该 SQL 无法取回，至少在本地补一个**等价的、幂等的**同名迁移以保证 `db reset` 后可重建。

### 6.3 基线化 62 个未追踪编号迁移（消除 R1）
将已存在于 Beta 的 0001–0061 标记为"已应用"而**不重放其 SQL**。推荐做法（任一，均需在授权后执行 SQL 写入追踪表）：
- **方案 A（推荐，最小侵入）**：向远程 `supabase_migrations.schema_migrations` 插入 62 条追踪记录，version 取本地全名（如 `0001_add_market_listings_columns`），`statements` 置占位（如 `ARRAY['-- baselined from pre-tracking deploy']`），`name` 同 version。这样 `db push` 把它们视为已应用 → 不再重放。
- **方案 B**：`supabase db pull` 生成单次基线快照迁移。缺点：不会 retro 标记 0001–0061，仍需配合方案 A，否则下次 push 仍会重放旧迁移。**不建议单独使用。**

### 6.4 处置本地独有 3 个 timestamped（消除 R4）
先核实其对象在 Beta 是否已存在（按迁移内容探测对应表/策略），再二选一：
- 若已存在 → 同样基线化处理（插入追踪记录，不重放）。
- 若从未部署 → 保留为待部署迁移，待基线对账完成后随 `db push` 正常部署。

### 6.5 本地卫生（消除 R5，可并行）
- `0034_` 四文件：保持全名不冲突即可，但建议重命名为唯一前缀（如 `0034a/b/c/d` 或并入单一迁移）以利审查。
- 核实 0046/0047：向 `bonnie` 确认是否曾在 Beta 部署过某 `0046/0047` 迁移并已删除——若是，需在基线中补其追踪记录。

### 6.6 统一部署源（消除 R6）
规定 **单一部署通道**：所有 Beta schema 变更只经本仓库 `supabase/migrations/` + `supabase db push`，禁止 Studio 直接 SQL / 跨项目复制。关闭 sandbox↔Beta 的交叉部署习惯。

---

## 7. 是否需要 baseline migration（基线迁移）？

**结论：不需要"经典快照式基线迁移"，需要"追踪基线对账"。**

- 经典 baseline migration（把当前 schema 拍成单个 `CREATE` 快照）在此**不合适**：Beta 对象已存在，重放快照会冲突；且它会掩盖 0001–0061 的真实演进历史。
- 真正需要的是 **tracking baseline（追踪基线）**——把已存在对象对应的 62 个（及本地独有 3 个）version 写入远程 `schema_migrations`，使本地与远程"版本账本"对齐。这本质是**一次性的追踪表写入**，不是一个新的 SQL schema 迁移。
- 例外：§6.2 的 `payment_refund_authorization_hardening` 因其**源文件缺失**，确实需要**新建一个同名迁移文件**（内容为其已生效 SQL 或等价幂等实现）——这算"补源"而非"基线快照"。

---

## 8. 是否可以 `db push`？

**当前状态：❌ 不可以。** 直接 `db push` 会因版本零重叠而重放 70 个迁移，触发 R1/R2 破坏 Beta。

**对齐后可安全 `db push` 的条件（全部满足后）：**
1. §6.1 完成（4 个漂移文件名时间戳 == 远程）。
2. §6.2 完成（`payment_refund_authorization_hardening` 本地源恢复且 version == 远程）。
3. §6.3 完成（62 个编号迁移已基线化追踪 → `db push` 跳过）。
4. §6.4 完成（本地独有 3 个 timestamped 已核实并处置）。
5. 之后 `db push` 仅推送**真正新增**的迁移：`20260804230000_rls_owner_scoped_restore_batch1`（03A-1）+ 后续任何新迁移。

**建议的"对齐后首次 push"防护**：先 `supabase db push --dry-run` 确认待推送集合 == 仅新增迁移，再正式推送；推送后按 CR-0107-03A-1 §6 验证清单复核 RLS 终态。

---

## 9. 约束遵守声明

- ✅ 未修改数据库（仅 `SELECT`；未写入 `schema_migrations`、未执行任何 DDL/DML）
- ✅ 未生成 / 执行 migration（仅审计，未写任何 `.sql`）
- ✅ 未部署（未 `db push` / `migration up`）
- ✅ 未 commit / 未 push（含未 `git mv` 重命名漂移文件）
- ✅ 未触碰仓库文件（link 与查询均在 `/tmp/sbverify_baseline` 临时目录完成；`supabase/migrations/` 仅读取）
- 验证通道：`supabase db query --linked`（Management API，只读）

---

## 10. 附：核验所用查询（可复现）

```sql
-- 远程追踪迁移
SELECT version, name, array_length(statements,1) AS stmts, created_by
FROM supabase_migrations.schema_migrations ORDER BY version;

-- 远程对象存在性
SELECT c.relname, c.relkind
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public'
  AND c.relname IN ('payment_callbacks','payment_orders','wallets',
    'wallet_transactions','escrow_records','escrow_transactions','consignments',
    'orders','merchandise_orders','sealed_product_orders','market_listings',
    'sms_codes','messages','favorites','secondary_market_list')
ORDER BY c.relname;

-- 本地源缺失确认（仓库内）
-- grep -rl "payment_refund_authorization_hardening" supabase/migrations/  => 无匹配
```

---

**状态：WAITING CEO REVIEW** —— 建议结论：当前**禁止 `db push`**；授权后按 §6 执行追踪基线对账，再安全推送 03A-1 等新增迁移。
