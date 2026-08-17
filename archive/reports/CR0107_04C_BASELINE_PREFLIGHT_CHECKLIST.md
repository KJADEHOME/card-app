# CR-0107-04C — Migration Baseline Repair 执行前最终检查清单 (Pre-flight Checklist)

**项目**: `D:\codex\cardrealm\card-app`
**目标**: 在授权执行 baseline repair + `db push` 之前，固化"当前真实状态 / 影响边界 / 预期结果 / 停止与验收条件"。
**本文档性质**: 仅检查、仅规划。**未执行任何修复动作**（未 `migration repair`、未 `git mv`、未 `db push`、未部署、未 commit/push）。
**生成时间**: 2026-08-05
**状态**: WAITING CEO REVIEW

---

## ⚠️ 0. 关键告警（执行前必读）

执行 `CR-0107-04B` 修复计划前，本预检发现 **两项与 CR-0107-04A 快照不一致、且显著影响修复路线的事实**。CEO 必须知悉后再授权执行：

| # | 发现 | 影响 |
|---|---|---|
| **A** | **远程 `schema_migrations` 追踪状态已变更**（见 §2）。当前仅有 5 条追踪记录，且版本号与 04A 文档记录的 5 条**完全不同**。表明 04A 之后有人/有流程改动了追踪基线。 | 04B 方案的"远程快照"部分已过时；修复必须以**本预检捕获的当前远程版本**为准。 |
| **B** | **本地 0001–0061 共 62 个迁移文件使用 `00XX_name.sql` 序号格式，而非 Supabase 要求的 `YYYYMMDDHHMMSS_name.sql` 14 位时间戳格式**（见 §1.3）。 | `supabase db push` **只会处理 8 个时间戳文件，`直接忽略 62 个编号文件`**。这意味着 04A 担忧的"db push 重放 62 个迁移"**实际不会发生**（格式不匹配 → 被跳过）。真正的风险点变为"5 个远程孤儿版本无本地文件 → db push 直接拒绝"（见 §4）。 |

> 结论：修复复杂度**低于 04A/04B 最初评估**，但执行顺序与停止条件必须与"当前真实远程状态"对齐，不能照搬 04B 旧快照。

---

## 1. 检查 1 — Migration 文件状态

### 1.1 4 个 timestamp drift 文件（当前本地名称 + 推断远程配对）

| 本地文件（当前时间戳） | 推断配对的远程追踪版本 | 配对依据 |
|---|---|---|
| `20260801122058_transaction_write_surface_lockdown.sql` | `20260801122630` | 本地早 ~5.5 分钟，内容一致（04A 对象存在性探针已证） |
| `20260801123516_product_catalog_write_surface_lockdown.sql` | `20260801124633` | 本地早 ~11 分钟 |
| `20260802024426_enforce_payment_callback_failed_reason.sql` | `20260802035915` | 本地早 ~11.5 分钟 |
| `20260802040335_secondary_market_security_invoker.sql` | `20260802040518` | 本地早 ~1.7 分钟 |

> **配对为工作假设**，非权威绑定。执行 `git mv` 前必须逐文件确认 SQL 内容一致（见 §5 停止条件 S4）。

### 1.2 `payment_refund_authorization_hardening`

- **本地状态**：❌ **不存在**（`ls supabase/migrations/*payment_refund*` → NOT PRESENT）。
- **远程状态**：✅ 已追踪于 `20260801142033`（无本地文件 → 孤儿）。
- **结论**：04B 第 1 步"恢复源码"**仍是强制前置项**，且恢复出的文件名时间戳**必须 = `20260801142033`** 才能消除孤儿。

### 1.3 0001–0061 文件完整性

- **总数**：62 个编号文件（`ls supabase/migrations/00[0-9][0-9]_*.sql` = 62）。
- **格式**：`00XX_name.sql`（**非时间戳格式**）→ `db push` 忽略（见告警 B）。
- **序号断点**：`0046`、`0047` 缺失（已确认）。因 0034 前缀有 4 个文件，总数仍补满，不影响计数；断点本身**不阻塞** db push。
- **0034 前缀重复**：`0034_fix_batch1` / `0034_fix_batch2` / `0034_fix_public_prefix` / `0034_tiered_market_system`（4 文件同前缀）。仅影响阅读顺序，**不阻塞** db push（编号格式本就被忽略）。

### 1.4 03A-1 RLS 迁移

- ✅ 已存在：`20260804230000_rls_owner_scoped_restore_batch1.sql`（本预检不修改它）。

---

## 2. 检查 2 — Supabase CLI 状态

| 项 | 当前值 | 说明 |
|---|---|---|
| CLI 版本 | `2.111.0` | `npx supabase --version` |
| 仓库 link 状态 | **未链接**（安全） | `supabase/config.toml` 存在但**无 `project_ref`**；仓库根**无 `.supabase` 目录** → 仓库未被改动 |
| 远程项目 | `xybpcsmjjcnkjwfsuder`（Beta） | 经临时工作目录 `--workdir /tmp/sbverify_preflight` 只读 link 确认，未触碰仓库 config |
| 当前远程追踪（`schema_migrations`） | **5 条**（见下） | `supabase migration list` 只读输出 |

**当前远程追踪的 5 个版本（权威快照，取代 04A 旧快照）**：
```
20260801122630
20260801124633
20260801142033   ← payment_refund（无本地文件，孤儿）
20260802035915
20260802040518
```
> 注意：以上 5 个版本**均不与任何本地文件名匹配**（本地时间戳各异）。即 8 个本地时间戳文件中，仅 4 个 drift 文件在内容上对应其中 4 个远程版本，1 个（`payment_refund`）完全缺失本地源。

---

## 3. 检查 3 — Baseline Repair 影响评估

### 3.1 `supabase migration repair --status applied <version>` 会修改什么 / 不会修改什么

| 维度 | 行为 |
|---|---|
| **会修改** | 仅向远程 `supabase_migrations.schema_migrations` 插入版本记录（标记"已应用"）。 |
| **不会修改** | **不执行任何 SQL**；**不创建/删除/改动任何数据库对象/表/函数/策略**；不影响数据；不触碰远程 schema。 |
| **对 db push 的影响** | 被标记版本从"待推送"变为"已应用"→ 后续 `db push` 跳过它们，不重放。 |

### 3.2 `git mv` 重命名本地文件 会修改什么 / 不会修改什么

| 维度 | 行为 |
|---|---|
| **会修改** | 仅重命名本地仓库文件（Git 工作树），**零数据库交互**。 |
| **不会修改** | 不碰远程、不碰 schema、不执行 SQL。 |
| **对 db push 的影响** | 使本地文件名时间戳 == 远程已追踪版本 → `migration list` 视为"已匹配" → db push 跳过。 |

### 3.3 综合结论

> Baseline repair 全程**零数据库写入风险**：`repair` 只写追踪表、`git mv` 只动本地文件。唯一真正的写库动作是最后一步 `supabase db push`（仅推送 4 个真正待部署迁移，见 §4）。

---

## 4. 检查 4 — `db push --dry-run` 预期结果（定义，未执行）

> 本任务**未运行** `db push --dry-run`（遵守"不要 db push"限制）。以下为**授权执行后必须看到的预期输出**，供执行者逐步核对。

### 4.1 执行前必须先消除的硬阻塞

`supabase db push` 在远程存在"无本地对应文件"的追踪版本时会**直接拒绝**（报错要求先 `migration repair`）。当前 5 个远程版本均无本地文件 → **修复前 db push 必然失败**。

→ 必须先行完成 §5 步骤 1–2（恢复 payment_refund 源 + git mv 4 个 drift 文件），使 5 个远程版本全部有本地文件，阻塞方解除。

### 4.2 dry-run 必须只看到（4 个真正待部署）

```
20260802074652  consignments_read_surface_lockdown   (04B 探针: 未部署)
20260802100000  recognition_product_identity         (04B 探针: 完全未部署)
20260802113000  card_collection_quantity_upsert      (04B 探针: 部分部署, 推一次补全)
20260804230000  rls_owner_scoped_restore_batch1      (03A-1, 从未部署)
```

### 4.3 dry-run 必须**不**看到

- ❌ **0001–0061 任意编号文件**（格式非时间戳 → 被 db push 忽略，见告警 B；若意外出现，说明 CLI 行为异常 → 停止）。
- ❌ 已配对的 4 个 drift 文件（`20260801122058` 等原时间戳，或其重命名后的 `20260801122630` 等）。
- ❌ `payment_refund_authorization_hardening`（重命名/恢复为 `20260801142033` 后应被视为已应用）。

### 4.4 dry-run 预期结果小结

修复后执行 `supabase db push --dry-run` 应报告：**仅 4 个迁移待推送**（§4.2 列表），且**无孤儿远程版本告警**。

---

## 5. 检查 5 — 风险检查（执行顺序 / 停止条件 / 验收条件）

### 5.1 推荐执行顺序（授权后，逐步 + 每步可回退）

1. **恢复 `payment_refund` 源码** → 提交为 `supabase/migrations/20260801142033_payment_refund_authorization_hardening.sql`（时间戳必须匹配远程 `20260801142033`）。来源：`bonnie@kjadehome.com` 工作流 / Studio SQL History / `git log -S`。取不回则建等价幂等同名迁移交 CEO 签核。
2. **`git mv` 4 个 drift 文件** → 时间戳改为 §1.1 推断的远程版本（`20260801122630` / `20260801124633` / `20260802035915` / `20260802040518`）。
3. **`supabase migration repair --status applied` 62 个编号版本**（0001–0061，跳过缺失的 0046/0047）。*注：因格式原因 db push 本就忽略它们，此步主要为"追踪完整性/未来 `migration list` 可读性"，非推送安全所必需；若 CLI 拒绝非时间戳版本，可跳过并记录。*
4. **`supabase db push --dry-run`** → 核对 §4.2 / §4.3。
5. **（仅当 dry-run 通过）`supabase db push`** → 推送 4 个真正待部署迁移。
6. **验证**（见 §5.3）。

### 5.2 停止条件（任一触发 → 立即中止，上报 CEO）

- **S1**：步骤 1 无法取回 `payment_refund` 源码且 CEO 未签核等价替代 → 停止（避免凭空伪造加固迁移）。
- **S2**：步骤 2 `git mv` 后某 drift 文件 SQL 内容与远程实际 schema **不一致**（内容分歧）→ 停止（防静默漂移）。
- **S3**：步骤 4 dry-run 出现 **0001–0061 任一编号文件** → 停止（CLI 异常，勿推）。
- **S4**：步骤 4 dry-run 出现**任一已配对 drift / payment_refund** 作为"待推送" → 停止（说明 git mv / 恢复时间戳不匹配，配对失败）。
- **S5**：步骤 4 dry-run 仍报"远程有本地不存在的迁移" → 停止（孤儿未消除，步骤 1–2 未完成）。
- **S6**：步骤 5 推送中报错（FK / 权限 / 对象已存在）→ 停止，勿 `--force` 重试。
- **S7**：步骤 6 验证任一失败（RLS 未生效 / 对象缺失 / anon 仍可访问）→ 停止，回滚本次推送。

### 5.3 验收条件（全部满足 = 修复成功）

- [ ] **A1** `supabase migration list` 显示 8 个时间戳迁移全部"Local + Remote"匹配；5 个远程版本均有本地文件（无孤儿）。
- [ ] **A2** `supabase db push` 报告"Remote database is up to date"或**恰好推送 4 个迁移**（§4.2 列表）。
- [ ] **A3** 03A-1 RLS 策略已生效：`sms_codes` / `messages` / `favorites` 的孤儿公开策略已删除、`auth.uid()` 门控就位（按 `CR0107_03A_1_RLS_POLICY_RESTORE_REPORT.md` §6 清单验证：anon 拒绝、A/B 用户互不可见、越权写入 403）。
- [ ] **A4** 3 个推送迁移的实体就位：
  - `consignments_read_surface_lockdown`：`consignments` 列级受限 SELECT 生效（`authenticated` 不再持全权 `arwdxtm`）。
  - `recognition_product_identity`：9 个目标对象全部存在。
  - `card_collection_quantity_upsert`：列/约束补全（原部分部署状态闭合）。
- [ ] **A5** `secondary_market_list` 仍为 `security_invoker` 视图（04A-2 已证安全，本次不受影响）。
- [ ] **A6** 全程**未发生** 0001–0061 的 SQL 重放（告警 B 已保证；A2 仅 4 个即佐证）。
- [ ] **A7** 仓库 `config.toml` 未被改动（link 仅发生在临时工作目录）。

---

## 6. 与 CR-0107-04A / 04B 的差异说明

| 项目 | 04A/04B 旧认知 | 本预检当前事实 | 处置 |
|---|---|---|---|
| 远程追踪版本 | 5 条（20260730…/20260731…/20260801 02:10/02:30/20260802 04:03） | 5 条（**20260801 12:26/12:46/14:20/20260802 03:59/04:05**） | 以本预检为准；04A 快照视为已过时 |
| 0001–0061 格式风险 | "db push 会重放 62 个迁移" | 编号格式 → **db push 直接忽略** | 风险降级；修复聚焦 5 孤儿 + 4 待推 |
| payment_refund | 远程有、本地无 | 同上（未变） | 仍需恢复源码（步骤 1） |
| dry-run 预期 | 仅 4 个待推（20260802074652/210000/211300/230000） | **仍成立** | 04B 预期有效，可沿用 |

---

## 7. 约束遵守声明

✅ 未执行 `migration repair` ✅ 未 `git mv` / 重命名文件 ✅ 未 `db push` / 部署 ✅ 未 `commit` / `push` ✅ 仓库 `config.toml` 未被改动（只读 link 于临时工作目录）
仅执行只读核对：`ls` 文件清单、`supabase --version`、`supabase migration list`（只读查询追踪状态）。

---

**交付物**：`CR0107_04C_BASELINE_PREFLIGHT_CHECKLIST.md`
**状态**：WAITING CEO REVIEW — 建议结论：当前**仍禁止 `db push`**；授权后严格按 §5.1 顺序、以 §5.2 为熔断、以 §5.3 为验收执行。
