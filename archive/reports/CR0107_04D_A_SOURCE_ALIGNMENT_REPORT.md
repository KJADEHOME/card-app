# CR-0107-04D-A — Migration Source Alignment 报告

**项目**: `D:\codex\cardrealm\card-app`
**目标**: 仅做本地 migration 源对齐（恢复 `payment_refund` 源 / 核验 4 个 drift 一致性并准备改名方案）。**不修改数据库**。
**生成时间**: 2026-08-05
**状态**: WAITING CEO REVIEW

---

## 0. 执行摘要

| 项 | 结果 |
|---|---|
| `payment_refund_authorization_hardening` 源恢复 | ❌ **未恢复 / 文件未创建**（无合法源可取自 git / 仓库 / 项目记录） |
| 4 个 drift 迁移一致性核验 | ✅ **全部一致**（本地 SQL 意图 == 远程已执行状态） |
| `git mv` 改名方案 | ✅ **已准备好（未执行）** |
| 数据库写入 | ✅ **零**（全只读探针 + 只读文件操作） |

> **关键结论**：4 个 drift 文件可安全进入后续 `git mv` 改名；但 `payment_refund` 因源不可得，**本任务未创建其文件**，需 CEO 从 Supabase Dashboard SQL History 取回，或显式签核等价幂等迁移后，由后续任务补建。按"禁止凭空编写未知 SQL"约束，对此严守。

---

## 1. `payment_refund_authorization_hardening` 源恢复尝试

### 1.1 检索来源与结果（全部失败）

| 来源优先级 | 检索方式 | 结果 |
|---|---|---|
| ① Git history | `git log --all -S "payment_refund_authorization_hardening"` | 无任何提交 |
| ① Git history | `git log --all -S "payment_refund"` | 无任何提交 |
| ① Git history | `git log --all --diff-filter=A -- '*payment_refund*'` | 无文件曾以该名入库 |
| ① Git history | `git rev-list --all --objects` 全对象扫 `payment_refund` | 无匹配 blob |
| ② 仓库内既有记录 | 全仓 `grep -ri payment_refund`（含所有分支工作树） | 仅出现在 **报告文档**（04A/04B/04C），**无任何 SQL 源** |
| ② 仓库内既有记录 | `supabase-full-setup.sql`、`supabase/rollbacks/`、`supabase/tests/` 等 | 无该迁移 SQL |
| ③ Supabase SQL History | 经 CLI / Management API 只读访问 | **不可达**（SQL History 仅 Dashboard 可见；本机 PAT `sbp_6fd…` 已过期，且无对应只读端点） |

### 1.2 决定

- **未创建** `supabase/migrations/20260801142033_payment_refund_authorization_hardening.sql`。
- 理由：该迁移的**实际 SQL 内容在可访问的合法来源中完全缺失**。若凭空编写，等于伪造一项**已在 Beta 生效的支付退款授权加固**，会引入不可控语义偏差，直接违反任务"禁止凭空编写未知 SQL"与 04C 停止条件 S1。
- 远程现状（确认自 04C `migration list`）：`schema_migrations` 已追踪 `20260801142033`（1 条语句，`created_by=bonnie@kjadehome.com`）。该加固**仍在 Beta 生效**，只是**不在版本控制内**（溯源孤儿）。

### 1.3 后续建议（待 CEO 决策，非本任务范围）

- **A（推荐）**：由 `bonnie@kjadehome.com` 或具权限者在 **Supabase Dashboard → SQL History / Query History** 取回 `20260801142033` 的原始 SQL，粘贴为 `supabase/migrations/20260801142033_payment_refund_authorization_hardening.sql`（文件名时间戳须 == `20260801142033`），然后交后续任务 `git add` + commit。
- **B（兜底）**：若原始 SQL 确已不可得，由 CEO 显式签核一份**等价幂等**迁移（含 `IF NOT EXISTS` / `CREATE OR REPLACE` 守卫，仅复现已生效状态、不新增行为），再补建同名文件。

---

## 2. 4 个 drift 迁移一致性核验

### 2.1 方法（只读）

- 临时工作目录 `supabase link`（不碰仓库 `config.toml`）+ 只读 `SELECT` 探针，比对**本地 SQL 意图**与**远程当前 schema 终态**。
- 每个 drift 选取其**唯一、决定性**的副作用作为探针目标（新策略 / 约束 / 视图选项 / 授权）。
- 说明：探针验证的是"远程终态与本地 SQL 意图一致"，非逐字符比对远程曾执行的 SQL 文本。由于 `git mv` 后 `db push` 会将该版本视为"已应用"而**不重跑**，终态一致即足以安全改名。

### 2.2 核验结果（全部 ✅）

| Drift 文件（本地） | 远程配对版本 | 探针信号 | 结果 |
|---|---|---|---|
| `20260801122058_transaction_write_surface_lockdown` | `20260801122630` | `price_activity_stats` RLS+FORCE=on；`orders` auth 获 SELECT、旧策略已删；`escrow_records` auth SELECT；`price_activity_stats` 无 anon/无写授权 | **一致** |
| `20260801123516_product_catalog_write_surface_lockdown` | `20260801124633` | `consignments_owner_write` 策略存在；`card_market_read_public` 策略存在；`consignments` anon 无 INSERT；**7/7 视图 `security_invoker=true`** | **一致** |
| `20260802024426_enforce_payment_callback_failed_reason` | `20260802035915` | `payment_callbacks_failed_reason_check` 约束存在且谓词匹配（`verify_status='rejected' AND failed_reason IS NOT NULL …`） | **一致** |
| `20260802040335_secondary_market_security_invoker` | `20260802040518` | `secondary_market_list` 为视图且 `security_invoker=true`；授权 anon/authenticated/service_role 仅 SELECT、已 REVOKE PUBLIC | **一致** |

> 4 个 drift 全部"一致"。本地 SQL 即为远程所执行逻辑的源，改名不会导致重放或漂移。

---

## 3. `git mv` 改名方案（已准备，**未执行**）

将 4 个 drift 文件的时间戳改为远程已追踪版本，使 `supabase migration list` 视为"已匹配"→ `db push` 跳过（不重跑）。命令如下（待授权后由后续任务执行）：

```bash
cd D:/codex/cardrealm/card-app

git mv supabase/migrations/20260801122058_transaction_write_surface_lockdown.sql \
      supabase/migrations/20260801122630_transaction_write_surface_lockdown.sql

git mv supabase/migrations/20260801123516_product_catalog_write_surface_lockdown.sql \
      supabase/migrations/20260801124633_product_catalog_write_surface_lockdown.sql

git mv supabase/migrations/20260802024426_enforce_payment_callback_failed_reason.sql \
      supabase/migrations/20260802035915_enforce_payment_callback_failed_reason.sql

git mv supabase/migrations/20260802040335_secondary_market_security_invoker.sql \
      supabase/migrations/20260802040518_secondary_market_security_invoker.sql
```

**改名后预期**：4 个本地文件名时间戳 == 远程追踪版本 → 与 `20260801142033`（payment_refund，待补源）共同消除 5 个孤儿 → `db push` 阻塞解除，仅剩 4 个真正待部署迁移（见 04C §4）。

---

## 4. 影响与下一步

- **本任务已闭环的部分**：4 个 drift 源对齐判定（一致）+ 改名方案就绪。
- **阻塞项（须先解决）**：`payment_refund` 源缺失 → 须按 §1.3 取回/签核后补建文件，否则 `db push` 仍因"远程孤儿无本地文件"而拒绝（04C §4.1）。
- **未改动**：远程 schema、本地除本报告外无任何文件新增/改名、`config.toml` 未被触碰。

---

## 5. 约束遵守声明

✅ 未执行 `migration repair` ✅ 未执行 `git mv`（仅准备方案） ✅ 未 `db push` / 部署 ✅ 未 `commit` / `push` ✅ 未修改数据库 ✅ 未凭空编写 `payment_refund` SQL（源不可得时严守禁令，文件未创建）
仅执行：只读 `git log` / `grep` / 只读 `SELECT` 探针 / 只读 `supabase migration list`。

---

**交付物**：`CR0107_04D_A_SOURCE_ALIGNMENT_REPORT.md`
**状态**：WAITING CEO REVIEW — 建议：4 个 drift 改名方案可授权执行；`payment_refund` 须先按 §1.3 取得源后再补建。
