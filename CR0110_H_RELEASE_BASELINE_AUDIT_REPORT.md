# CR-0110-H Beta Release Baseline Audit Report

**日期**: 2026-08-05  
**分支**: `release-beta-preparation`  
**目标**: 在推送 CR-0110 Beta 基线前，对两条修复链（DH-1 / SF-1）的最终发布状态、版本库态、Beta 部署态做一次性核对，并给出「是否允许 push」的结论与风险清单。

**执行性质**: 纯只读审计。未修改任何代码/migration、未 `db push`、未 `git push`。所有 Beta 核对均经 `supabase db query --linked` 只读探针完成。

---

## 1. Git 状态

| 项 | 结果 |
|----|------|
| 当前分支 | `release-beta-preparation` ✅ |
| 上游 (upstream) | **未配置**（`fatal: no upstream configured`）⚠️ |
| 远程 `origin` | `git@github.com:KJADEHOME/card-app.git` |
| 远程是否存在 `release-beta-preparation` 分支 | **否**（`git ls-remote --heads` 返回空）⚠️ |
| 本地分支提交总数 | **155 commits**（根提交 `022c4f4`）⚠️ |

> ⚠️ 关键结构风险见 §5。

---

## 2. Commit 列表（CR-0110 基线）

| 链 | Commit (short) | Commit (full) | Message | Parent |
|----|----------------|---------------|---------|--------|
| DH-1（portfolio orphan） | `3ed4636` | `3ed4636f1b3523ac84709caa939ca7c47621a30a` | `CR-0110: Fix portfolio identity orphan cleanup` | `ec51f30` |
| SF-1（owner check） | `468c973` | `468c9737f48b5087649c12a1dcb96677cbbf81a5` | `CR-0110: Freeze sealed product owner check baseline` | `3ed4636` |

- 两个 commit **均存在** ✅（均位于 `release-beta-preparation` 顶端，HEAD = `468c973`）。
- 父子关系正确：`468c973`(SF-1) → `3ed4636`(DH-1) → `ec51f30`(CR-0107) ✅。

---

## 3. Tag 列表（CR-0110 基线）

| Tag | 指向 commit | 指向是否正确 | 类型 |
|-----|-------------|--------------|------|
| `beta-cr0110-portfolio-orphan-fix` | `3ed4636f1b3523ac84709caa939ca7c47621a30a` | ✅ = DH-1 `3ed4636` | lightweight（本地） |
| `beta-cr0110-owner-check-fix` | `468c9737f48b5087649c12a1dcb96677cbbf81a5` | ✅ = SF-1 `468c973` | lightweight（本地） |

- 两个 tag **均存在**且**指向正确 commit** ✅。
- 两个 tag 均**未 push**（本地创建）。

---

## 4. Migration 状态

| 链 | Migration 文件 | 版本时间戳 | 顺序 | 磁盘存在 |
|----|----------------|-----------|------|----------|
| SF-1 | `supabase/migrations/20260805170000_create_sealed_product_order_owner_check.sql` | `20260805170000`（17:00） | 先 | ✅ |
| DH-1 | `supabase/migrations/20260805213000_portfolio_identity_orphan_cleanup.sql` | `20260805213000`（21:30） | 后 | ✅ |

- 顺序正确：`20260805170000`（SF-1）< `20260805213000`（DH-1），与时间部署顺序一致（CR-0110-C 先部署 SF-1，CR-0110-E 后部署 DH-1）✅。
- 两文件已分别纳入 commit `468c973`（SF-1）与 `3ed4636`（DH-1），与 git 提交态一致 ✅。

### 4.1 Beta `schema_migrations` 一致性（只读探针）

经 `npx supabase db query --linked` 查询 Beta（ref `xybpcsmjjcnkjwfsuder`）`supabase_migrations.schema_migrations`：

| version | 是否记录于 Beta |
|---------|----------------|
| `20260805170000` | ✅ 已记录 |
| `20260805213000` | ✅ 已记录 |

→ 本地两 migration 文件 **==** Beta 已部署态，完全一致 ✅。

---

## 5. 风险

### R1 — 推送范围风险（结构性，HIGH）
- **现象**：`release-beta-preparation` 在远程 `origin` **不存在**；本地该分支含 **155 commits**（根 `022c4f4` 起）。
- **后果**：若执行 `git push -u origin release-beta-preparation`，将**一次性创建远程分支并发布全部 155 个提交**，其中除 CR-0110 两条基线（2 commits）外，还包含 CR-0107 迁移基线修复链（`29bd63f`/`ec51f30` 等）及更早的全部历史。
- **影响**：这些祖先提交此前均处于「WAITING CEO REVIEW 未 push」状态。本次 push 会把**未经单独复核批准的整段历史**一并推上远程。
- **缓解**：推送前须由 CEO 明确「整条 `release-beta-preparation` 分支即为 Beta 发布内容」的意图；或改用**仅搬运 CR-0110 两提交**的策略（见 §6 选项 B）。

### R2 — 未跟踪的 CR-0110 工作产物（LOW，信息性）
- 当前 3 个 CR-0110 相关未提交文件均为**任务报告/方案**（不在 F/G 基线提交内，属工作产物）：
  - `CR0110_B_PORTFOLIO_ORPHAN_PLAN.md`（方案，未纳入基线）
  - `CR0110_F_GIT_BASELINE_REPORT.md`（F 任务报告）
  - `CR0110_G_OWNER_CHECK_BASELINE_REPORT.md`（G 任务报告）
- 这些为 `??`（untracked），**不会被 push 带入基线**，符合「仅提交 SF-1/DH-1 修复文件」的冻结约定。仅作记录，无功能风险。

### R3 — 其他历史修改未提交（INFO）
- 工作区另有 **200 个其他未提交条目**（前端 HTML 改动、其他 CR 报告、Edge Function 清理、测试等），与 CR-0110 无关。
- 均为未跟踪/已修改状态，**不在本基线 commit 内**，push 分支时不会随 CR-0110 两提交进入版本库（它们未 `git add`）。仅留本地，对基线零污染。

---

## 6. 是否允许 push

**结论：CR-0110 基线内容本身已通过审计，允许推送；但推送命令必须「刻意而审慎」，受 R1 约束。**

基线（2 commits + 2 tags）内部一致、与 Beta 部署态对齐、无 DH-1/其他文件泄漏进基线 commit，技术层面 **CLEARED for push**。

**推送前 CEO 须先决策采用哪种范围：**

- **选项 A — 整分支发布（若整条 `release-beta-preparation` 即 Beta 发布内容）**
  ```bash
  git push -u origin release-beta-preparation
  git push origin --tags          # 或 git push origin beta-cr0110-portfolio-orphan-fix beta-cr0110-owner-check-fix
  ```
  → 将发布全部 155 commits + 2 tags。

- **选项 B — 仅搬运 CR-0110 两提交（若远程已有独立发布分支，如 `master`/`main`，且只想要这两修复）**
  ```bash
  # 在目标发布分支上 cherry-pick 两提交（保持 DH-1 先于 SF-1）
  git checkout <release-branch>
  git cherry-pick 3ed4636 468c973
  git push origin <release-branch>
  git push origin beta-cr0110-portfolio-orphan-fix beta-cr0110-owner-check-fix
  ```
  → 不连带 CR-0107 等 153 个祖先提交。**注意**：当前本地无 upstream，且远程无 `release-beta-preparation`，选项 B 需先确认目标远程分支名。

> 无论选 A 或 B，本审计任务**未执行任何 push**；实际推送动作须由 CEO 在 REVIEW 后显式授权执行。

---

## 7. 审计核对清单（总结）

| 检查项 | 期望 | 实际 | 通过 |
|--------|------|------|------|
| 当前分支 | `release-beta-preparation` | `release-beta-preparation` | ✅ |
| DH-1 commit 存在 | `3ed4636` | `3ed4636f…21a30a` | ✅ |
| SF-1 commit 存在 | `468c973` | `468c9737…b81a5` | ✅ |
| `beta-cr0110-portfolio-orphan-fix` tag 存在且指向 DH-1 | → `3ed4636` | → `3ed4636f…` | ✅ |
| `beta-cr0110-owner-check-fix` tag 存在且指向 SF-1 | → `468c973` | → `468c9737…` | ✅ |
| SF-1 migration 文件存在 | `20260805170000_*` | ✅ | ✅ |
| DH-1 migration 文件存在 | `20260805213000_*` | ✅ | ✅ |
| migration 顺序正确 | SF-1 < DH-1 | 17:00 < 21:30 | ✅ |
| Beta `schema_migrations` 含 `20260805170000` | recorded | ✅ | ✅ |
| Beta `schema_migrations` 含 `20260805213000` | recorded | ✅ | ✅ |
| CR-0110 相关未提交文件 | 报告级产物，可接受 | 3 个（`??`） | ✅ |
| 其他历史修改 | 不混入基线 | 200 个，未纳入 | ✅ |

---

**状态：WAITING CEO REVIEW** —— 基线内容审计通过（CLEARED for push）；推送前须就 R1 选择选项 A 或 B，并显式授权执行 push / push --tags。本任务未执行任何写操作（代码/migration/db/git 均只读）。
