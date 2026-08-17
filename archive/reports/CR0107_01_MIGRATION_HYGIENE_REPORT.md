# CR0107_01_MIGRATION_HYGIENE_REPORT

- 任务：TASK-CR-0107-01_MIGRATION_DIRECTORY_HYGIENE
- 日期：2026-08-04（Asia/Shanghai）
- 项目：`D:\codex\cardrealm\card-app`
- 性质：仅文件整理审查 + 建立 allowlist；**未移动任何文件、未改 SQL 内容、未改数据库、未生成 migration、未部署、未 commit、未 push**

---

## 1. 执行摘要（重要更正）

**任务描述的"migrations 目录污染"在当前工作树中已不存在。**

审计（CR0106A，2026-07-31）曾报告 `supabase/migrations/` 混入 rollback / test / check / cleanup / 临时 fix SQL。本次逐项核查发现，这些文件**已被挪出 `supabase/migrations/`**，现位于 Supabase 原生约定目录：

- `supabase/rollbacks/` ← 回滚文件（13 个）
- `supabase/tests/` ← 测试/诊断/清理 SQL（7 个）+ 文档（2 个）

因此 **`supabase/migrations/` 当前仅含 69 个合法 forward migration，无任何 rollback/test/check/cleanup/临时 fix 混入**。本次**未执行任何文件移动**（盲目移动反而可能破坏 Supabase 的 `rollbacks/` 原生约定，且属于对已隔离文件的冗余操作）。

本任务的实际交付物为：**发布迁移白名单文档** + 本次审查发现的一个**新的、更大的残留风险**（见 §4）。

---

## 2. 当前目录状态（已核验）

### 2.1 `supabase/migrations/`（发布目录 — 干净）
- 文件数：**69**
- 构成：0001–0050 区间（含 0034 四同号批次、缺口 0046/0047）+ 0051–0061 + 7 个 2026-08-01/02 timestamped 锁定迁移。
- 全部为合法 forward migration；名称中含 `fix` 的（0028/0030/0031/0034_fix_*/0036/0048 forward/0058）均为正式 forward，非临时 fix，**保留**。
- ✅ 无 `rollback` / `test_` / `check_` / `cleanup_` / `fix_0035` 前缀文件。

### 2.2 `supabase/rollbacks/`（已隔离，Supabase 原生）
13 个：0044、0048、0051–0061 回滚文件。这些**不在** `supabase db push` 扫描范围，不会随发布执行。

### 2.3 `supabase/tests/`（已隔离）
7 个 SQL：`check_0035_critical.sql`、`check_0035_status.sql`、`cleanup_test_payment_data.sql`、`fix_0035_field_mismatch.sql`、`test_0038_sh003c_phase1.sql`、`test_0044_financial_fk_safety.sql`、`test_simulate_payment_flow.sql`；2 个 md：`0038_preflight_backup.md`、`MIGRATION_REGISTRY.md`。
- 注意：`test_simulate_payment_flow.sql` 与 `cleanup_test_payment_data.sql` 仍含**向真实表写测试数据 / DELETE 真实表**的危险 DML；现已脱离部署路径，但若有人手动对其生产库执行仍有害，建议在文件头追加⚠️警告并限定仅限本地/暂存执行。

---

## 3. 移动文件列表 / 保留 migration 列表

### 3.1 本次移动文件列表
**无。** 原污染文件早于本次任务已被隔离至 `supabase/rollbacks/` 与 `supabase/tests/`（见 §2.2/§2.3）。若坚持对齐任务建议的 `supabase/quarantine/{rollback,tests,checks}` 布局，**不建议**执行——`supabase/rollbacks/` 是 Supabase CLI 识别的原生回滚目录，迁入 `quarantine/` 会使其脱离工具约定，反而增加回退难度。

### 3.2 保留 migration 列表（69 个，见白名单文档）
`supabase/MIGRATION_DEPLOY_ALLOWLIST.md` 已逐行列出并附重新生成命令。概要：0001–0050 区段（51 个，含 0034 四件）、0051–0061（11 个）、timestamped 锁定迁移（7 个）。

---

## 4. 新发现的残留风险（超出原任务描述）

除已隔离的 migration 污染外，全仓库扫描发现**另一类部署误执行风险**——这些 `.sql` 不在 `supabase/migrations/` 内，故 Supabase 原生部署不会碰它们；但若团队使用**自定义递归 `**/*.sql` glob 部署脚本**，它们会被误扫并执行，后果远重于已被隔离的 migration 污染：

| 位置 | 文件 | 风险 |
|---|---|---|
| 仓库根目录 | `supabase-setup.sql`、`supabase-setup-fixed.sql`、`supabase-full-setup.sql`、`supabase-orders.sql`、`checkins.sql` | 单体全量建库脚本；一旦误执行会整体重建/覆盖数据库 |
| `scripts/sql_parts/` | `part3_require_admin.sql`、`part4_5_functions.sql`、`part6_trigger.sql`、`part7_8_rls_update.sql`、`part9_10_set_role.sql`、`part9_set_user_role.sql`、`part11_admins_deprecated.sql` 等 9 件 | migration 源码拆解件；`part11_admins_deprecated.sql` 为**已弃用管理员函数**，误执行会复活高危定义 |
| 仓库根 `tests/` | 20 个 `*_test.sql` | 单元测试 SQL，非发布单元 |
| `release/cr0103-deploy/` | 含 `rollback/0048_profiles_rls_security_fix_rollback.sql` **陈旧副本** | 历史快照；若任一部署流程误用 `release/` 而非 `supabase/migrations/`，会重新引入推翻 profiles RLS 的安全回归 |

**建议（单独立项 CR-0107-01-ext，不在本任务移动范围）**：
1. 将上述根目录单体脚本与 `scripts/sql_parts/` 迁移至明确非部署目录（如 `scripts/sql-archive/` 或 `docs/db/`），或在其构建/文档引用处确认无部署副作用；
2. 部署流程强制以 `supabase/MIGRATION_DEPLOY_ALLOWLIST.md` 为唯一白名单，禁止递归 glob；
3. `release/cr0103-deploy/` 快照明确标注"deprecated / 不得作为实时部署源"，或删除。

---

## 5. 风险说明

- **已消除（原任务目标）**：`supabase/migrations/` 不再含会被自动部署误执行的 rollback/test/check/cleanup/临时 fix。
- **残余（新增）**：根目录单体建库脚本 + `scripts/sql_parts/` 拆解件 + `release/` 陈旧快照，对非 Supabase 原生部署脚本构成高危。见 §4。
- **低风险**：`supabase/tests/` 内危险 DML 已脱离部署路径，仅需人工误执行防护（加文件头警告）。

---

## 6. 发布前检查方法

1. **目录纯净 CI 校验**（建议固化）：
   ```bash
   ls supabase/migrations/ | grep -iE 'rollback|test_|check_|cleanup|fix_0035' \
     && echo "FAIL: pollution in migrations/" || echo "PASS: migrations clean"
   ```
2. **部署 dry-run**：
   ```bash
   supabase db push --dry-run --project-ref xybpcsmjjcnkjwfsuder
   # 确认仅应用 migrations/ 内缺失 forward，不触及 rollbacks/tests/根脚本
   ```
3. **远程对账**：`supabase migration list` 比对本地 69 个与远程已执行集合，确认无漂移、无 orphan、旧四参数 `process_payment_success` 不存在（CR-0107-02 范围）。
4. **自定义部署脚本禁令**：任何部署脚本不得以 `**/*.sql` 递归方式执行；若必须，须以 `supabase/MIGRATION_DEPLOY_ALLOWLIST.md` 白名单过滤。

---

## 7. 交付物

- `supabase/MIGRATION_DEPLOY_ALLOWLIST.md` — 发布迁移白名单（69 个允许 + 显式排除清单 + 检查命令）。
- 本报告 `CR0107_01_MIGRATION_HYGIENE_REPORT.md`。

## 8. 约束遵守

未移动文件 / 未修改 SQL 内容 / 未修改数据库 / 未生成 migration / 未部署 / 未 commit / 未 push。所有"建议移动"项（§4）均列为待 CEO 授权另案处理，不在本次执行。

WAITING CEO REVIEW
