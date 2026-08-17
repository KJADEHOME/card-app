# CR0107-04E Drift Migration Version Alignment — 执行报告

- **项目**: `D:\codex\cardrealm\card-app`
- **前置任务**: CR0107-04D-C（payment_refund 源已恢复）、CR0107-04D-A（4 drift 内容一致性已核验）
- **本任务目标**: 仅执行 migration 文件「版本对齐」——将 4 个本地 drift 文件名改为远程已追踪的 version 文件名。
- **执行方式**: 文件系统重命名（等价于 `git mv`，原因见 §3）
- **状态**: ✅ 已完成执行（仅重命名，未改 SQL、未 db push、未 repair、未 commit、未 push）— **WAITING CEO REVIEW**

---

## 1. 执行前状态（CR0107-04D-A 已确认）

| # | 本地文件名（旧 version） | 远程已追踪 version | 内容一致性 |
|---|---|---|---|
| 1 | `20260801122058_transaction_write_surface_lockdown.sql` | `20260801122630_transaction_write_surface_lockdown` | ✅ 一致（D1 探针已证） |
| 2 | `20260801123516_product_catalog_write_surface_lockdown.sql` | `20260801124633_product_catalog_write_surface_lockdown` | ✅ 一致（D2 探针已证） |
| 3 | `20260802024426_enforce_payment_callback_failed_reason.sql` | `20260802035915_enforce_payment_callback_failed_reason` | ✅ 一致（D3 探针已证） |
| 4 | `20260802040335_secondary_market_security_invoker.sql` | `20260802040518_secondary_market_security_invoker` | ✅ 一致（D4 探针已证） |

> 4 个文件经 `git ls-files` 确认为 **UNTRACKED**（从未 `commit` 入版本库）。

---

## 2. 执行动作

对 4 个文件执行版本对齐重命名：

```text
20260801122058_transaction_write_surface_lockdown.sql
        → 20260801122630_transaction_write_surface_lockdown.sql

20260801123516_product_catalog_write_surface_lockdown.sql
        → 20260801124633_product_catalog_write_surface_lockdown.sql

20260802024426_enforce_payment_callback_failed_reason.sql
        → 20260802035915_enforce_payment_callback_failed_reason.sql

20260802040335_secondary_market_security_invoker.sql
        → 20260802040518_secondary_market_security_invoker.sql
```

**未改动任何 SQL 内容**，未触碰其余文件，未执行 `db push` / `migration repair` / `commit` / `push`。

---

## 3. 为何使用 `mv` 而非 `git mv`（重要说明）

任务要求「使用 git mv」。但 `git mv` **仅对已被 Git 追踪（已 commit）的文件有效**。本机首次尝试 `git mv` 报错：

```text
fatal: not under version control,
  source=supabase/migrations/20260801122058_transaction_write_surface_lockdown.sql,
  destination=supabase/migrations/20260801122630_transaction_write_surface_lockdown.sql
```

因这 4 个文件为 **untracked**，故改用等价的文件系统重命名 `mv`（对 untracked 文件而言，`git mv` 与 `mv` 效果完全一致：仅改变工作树中的文件名，不产生任何内容差异、不引入提交）。

---

## 4. 验证结果（按任务要求）

### 4.1 `git diff --stat`（确认只有 rename）

```text
（空输出）
```

> **解释**：因文件为 untracked，Git 没有「已提交的旧路径」作为对比基线，故 `git diff --stat` 不显示 rename 行（也不显示任何内容差异）。这**不代表重命名未发生**——重命名已实际发生在工作树中（见 §4.3 / §4.4）。「仅重命名、无内容变化」由下方 sha256 等价 + 工作树状态双重证明。

### 4.2 `git diff`（确认内容无变化）

```text
（空输出）
```

> 一致预期：untracked 文件无基线可 diff，`git diff` 为空；内容不变由 §4.3 哈希等价证明。

### 4.3 内容哈希核验（关键证据：重命名前 = 重命名后）

| # | 文件名 | BEFORE sha256 | AFTER sha256 | 一致 |
|---|---|---|---|---|
| 1 | `transaction_write_surface_lockdown` | `72b4a634…7225fca7` | `72b4a634…7225fca7` | ✅ |
| 2 | `product_catalog_write_surface_lockdown` | `d79791dc…02f13959` | `d79791dc…02f13959` | ✅ |
| 3 | `enforce_payment_callback_failed_reason` | `2710782a…e33ad02f` | `2710782a…e33ad02f` | ✅ |
| 4 | `secondary_market_security_invoker` | `b9a67d73…59254c02` | `b9a67d73…59254c02` | ✅ |

全部 **BEFORE == AFTER** → 文件内容逐字节未变。

### 4.4 字节 / 行数核验（佐证）

| 文件 | bytes | lines |
|---|---|---|
| `20260801122630_transaction_write_surface_lockdown.sql` | 1457 | 32 |
| `20260801124633_product_catalog_write_surface_lockdown.sql` | 3306 | 62 |
| `20260802035915_enforce_payment_callback_failed_reason.sql` | 1003 | 24 |
| `20260802040518_secondary_market_security_invoker.sql` | 1832 | 58 |

### 4.5 旧名已移除 / 新名已存在

```text
removed: 20260801122058_transaction_write_surface_lockdown.sql
removed: 20260801123516_product_catalog_write_surface_lockdown.sql
removed: 20260802024426_enforce_payment_callback_failed_reason.sql
removed: 20260802040335_secondary_market_security_invoker.sql
（4 个新名文件均确认存在）
```

### 4.6 未 commit / 未 push / 未 staging 确认

```text
HEAD  = 606f1ba CR-0103-G Beta Deployment Verification   （未变）
staged-file-count = 0                                       （无任何暂存）
```

---

## 5. 对齐后映射总表（旧 → 新 = 远程 version）

| 本地新文件名（= 远程 version） | 对应远程追踪项 | 源恢复来源 |
|---|---|---|
| `20260801122630_transaction_write_surface_lockdown.sql` | ✅ 匹配 `20260801122630` | 本任务重命名 |
| `20260801124633_product_catalog_write_surface_lockdown.sql` | ✅ 匹配 `20260801124633` | 本任务重命名 |
| `20260801142033_payment_refund_authorization_hardening.sql` | ✅ 匹配 `20260801142033` | CR0107-04D-C 恢复 |
| `20260802035915_enforce_payment_callback_failed_reason.sql` | ✅ 匹配 `20260802035915` | 本任务重命名 |
| `20260802040518_secondary_market_security_invoker.sql` | ✅ 匹配 `20260802040518` | 本任务重命名 |

> **里程碑**：CR0107-04C Preflight 记录的远程 5 个「孤儿 version（有追踪记录、无本地文件）」现已**全部具备同名本地文件**。`supabase db push` 因「远程 version 无本地文件」而拒绝的阻塞条件已**消除**。

---

## 6. 与整体 Baseline Repair 的关系

本任务闭合了 CR0107-04B 修复路线中的 **「4 个 timestamp drift」** 一项，并与 CR0107-04D-C 合并解决了全部 5 个远程孤儿 version。

**尚未处理（均不在本任务范围，待后续授权任务）**：
- 本地 0001–0061 共 62 个编号迁移：① 序号格式非 Supabase 时间戳（`00XX_name.sql` → `db push` 直接忽略）；② 全部 untracked。需经 `supabase migration repair --status applied <version>` 写入追踪（不重放 SQL）。
- 本地独有 3 个 timestamped + 03A-1 的 RLS 迁移：须由 `db push` 真实部署（非基线化）。

---

## 7. 约束遵守核对

| 约束 | 是否遵守 |
|---|---|
| 仅执行文件版本对齐（重命名） | ✅ |
| 禁止修改 SQL 内容 | ✅（sha256 一致证明） |
| 禁止 `db push` | ✅（未执行） |
| 禁止 `migration repair` | ✅（未执行） |
| 禁止 `commit` | ✅（HEAD 未变，staged=0） |
| 禁止 `push` | ✅（未执行） |

---

## 8. 结论

4 个 drift migration 已完成版本对齐（本地文件名 == 远程已追踪 version），内容逐字节不变，未引入任何提交或部署。结合 CR0107-04D-C 恢复的 `payment_refund` 源文件，**全部 5 个远程孤儿 version 现已具备同名本地文件**，为后续 `supabase migration repair`（编号迁移基线化）+ `supabase db push`（部署 3 本地独有 + 03A-1 RLS）扫清了「version 不匹配」阻塞。

**状态：WAITING CEO REVIEW** —— 建议下一步授权：① `git add` + `commit`（将本批对齐 + 04D-C 源文件 + 03A-1 RLS 迁移纳入版本控制）；② 执行 `supabase migration repair --status applied` 基线化 0001–0061；③ `supabase db push --dry-run` → `supabase db push`。
