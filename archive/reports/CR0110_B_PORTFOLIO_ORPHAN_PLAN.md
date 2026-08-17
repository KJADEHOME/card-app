# CR-0110-B 方案：portfolio_items identity orphan 清理设计

> 状态：**方案文档（仅输出，未修改任何代码）** · WAITING CEO REVIEW
> 关联：DH-1（CR-0107-04F-U 冒烟测试发现）；CR-0110-A（同批 SF-1 owner-check 修复）
> 项目：`D:\codex\cardrealm\card-app`（分支 `release-beta-preparation`，Beta ref `xybpcsmjjcnkjwfsuder`）

---

## 1. 背景与问题定义（DH-1）

冒烟测试 TC-3.3 暴露：`sync_collections_to_portfolio()` 与 `auto_sync_collection_to_portfolio()` 触发器**只做 upsert（INSERT … ON CONFLICT DO UPDATE），从不删除**因 identity 列变化而失效的 `portfolio_items` 行。

实测例证（04F-U，已清理）：UA 将 `Solo-Card` 由 `UNKNOWN` 改为 `JP` 后，`portfolio_items` 中残留一条 `Solo-Card / UNKNOWN = 5` 的孤儿行，sync 后总数变为 5 行（应为 4 行），`items_synced=4` 但孤儿未被清除。

**identity 元组（唯一键 `portfolio_items_identity_key`）**：
`(user_id, card_name, series, rarity, product_code, region, edition, packaging_type)`
**COALESCE 映射（必须与唯一键、GROUP BY、清理条件三处完全一致）**：
`series→''`、`rarity→'N'`、`product_code→''`、`region→'UNKNOWN'`、`edition→'Unknown'`、`packaging_type→'card'`。

---

## 2. 现状代码分析

### 2.1 `auto_sync_collection_to_portfolio()`（触发器函数）
文件：`supabase/migrations/20260802113000_card_collection_quantity_upsert.sql` L90-129
- 触发：`AFTER INSERT OR UPDATE OF quantity, purchase_price, current_price, product_code, region, edition, packaging_type`（L132-134），**不含 DELETE**。
- 流程：
  1. `PERFORM pg_advisory_xact_lock(hashtextextended(NEW.user_id::text,0))`（按 user_id 加事务级咨询锁，防止同用户并发 sync 竞争）。
  2. `PERFORM sync_collections_to_portfolio(NEW.user_id)` → upsert **新** identity 元组。
  3. 校验新 identity 的 `portfolio_items.quantity` 是否等于 `user_collections` SUM；若不匹配进入分支。
  4. 分支内：`IF TG_OP='UPDATE' AND identity 列 IS DISTINCT` → 删除 **旧** identity 的 `portfolio_items`（L109-123），**随后 `RAISE EXCEPTION 'portfolio quantity sync failed'`**（L125）。
- **缺陷**：第 4 步的 orphan-DELETE 位于"sync 失败"错误路径，**且紧接着 RAISE**。正常业务下 sync 成功 → 校验通过 → 直接 `RETURN NEW`，**DELETE 分支永不执行**；旧 identity 孤儿因此长期留存。

### 2.2 `sync_collections_to_portfolio(p_user_id UUID DEFAULT NULL)`
同一文件 L30-88
- CTE `totals` 按 8 列 identity 元组聚合 `user_collections`；`INSERT INTO portfolio_items … ON CONFLICT … DO UPDATE`（L68-84）。
- **无 DELETE**：聚合结果只 upsert 存在的元组，历史失效元组不被触碰。
- `p_user_id IS NULL` 时全量 sync（运维/回填用）；`GET DIAGNOSTICS v_count` 返回 upsert 行数。

### 2.3 identity change 流程
- 主入口 `complete_card_entry_with_quantity()`（L136-172）：`UPDATE user_collections SET quantity, product_code, region, edition, is_first_edition, packaging_type …`（L164-167）。
  - 改 `product_code/region/edition/packaging_type` 触发触发器 → sync upsert 新元组；**旧元组孤儿**（见 2.1 缺陷）。
  - 函数含 `auth.uid()` owner-check（L151），与本次修复解耦。
- 其他潜在入口：App/API 直接 `UPDATE`/`DELETE` `user_collections` 的 identity 列或整行。
  - `UPDATE` identity 列 → 同 2.1。
  - **`DELETE` 整行 → 触发器不触发**（触发器无 DELETE 事件）→ 对应 `portfolio_items` 行成孤儿，无任何清理路径。

### 2.4 其他相关约束（影响方案安全性）
- `portfolio_items` **唯一写入方** = `sync_collections_to_portfolio`（三处 INSERT 均在 sync 函数内；已 grep 全仓 js/ts/html 无直接 `INSERT INTO portfolio_items`）。⇒ 任意 `portfolio_items` 行若无 `user_collections` 对应 identity 元组，即定义为孤儿，可安全删除。
- `trg_portfolio_auto_refresh`（`2024010100000021` L316-321，`AFTER INSERT OR UPDATE OR DELETE ON portfolio_items`）：删除孤儿会触发 `auto_refresh_user_portfolio()` → `refresh_user_portfolio()`，自动同步 `user_portfolio` 总览。**清理孤儿反而会顺带修正总览，无递归风险**（refresh 不回写 `user_collections`）。
- 索引：`portfolio_items(user_id)`、`user_collections(user_id)`、`portfolio_items_identity_key` 唯一约束均存在 ⇒ 清理 DELETE 的 NOT EXISTS 子查询有索引支撑，性能可控。

---

## 3. 孤儿产生源分类

| 源 | 触发场景 | 当前是否被清理 | 严重度 |
|----|----------|----------------|--------|
| **A** | `user_collections` 整行被 `DELETE`（删卡/清收藏） | ❌ 触发器无 DELETE 事件 | HIGH（常见操作） |
| **B** | identity 列 `UPDATE` 变更（region/edition/product_code/packaging_type） | ❌ 旧元组 DELETE 在错误分支，正常路径不执行 | HIGH（AI 扫描/编辑常用） |
| **C** | 存量历史孤儿（修复前已存在的脏数据） | ❌ 无回填 | MED（影响既有用户展示） |

> 注：源 A 是 04F-U 之外**最易被忽视**的孤儿源——用户"删除一张收藏"后，其 portfolio 持仓数字不会归零/消失。

---

## 4. 修复方案

### 4.1 策略一：写入即清理（per-write，权威机制）

**① 改造 `sync_collections_to_portfolio()`——upsert 后追加 orphan DELETE（核心修复，覆盖源 B/C）**
- 在 `ON CONFLICT DO UPDATE` 之后，按 `p_user_id` 作用域删除"无 `user_collections` 对应元组"的 `portfolio_items` 行：
  - DELETE 条件：`pi.user_id = COALESCE(p_user_id, pi.user_id)` AND `NOT EXISTS (user_collections 同 8 列 identity 元组)`。
  - **必须复用与 GROUP BY / 唯一键完全一致的 COALESCE 映射**（见 §1），否则会因 `NULL`/`''` 映射错位误删/漏删。
  - `p_user_id IS NULL`（全量）时：为避免全表长锁，建议改为 **按 distinct user_id 循环 + 每用户 `pg_advisory_xact_lock`**（与触发器同锁机制），分批提交。
  - 该 DELETE 运行在原 sync 事务内，受触发器已持有的 user_id 锁保护；`trg_portfolio_auto_refresh` 会随后刷新 `user_portfolio`。

**② 新增 `user_collections` 的 `AFTER DELETE` 触发器（覆盖源 A）**
- 事件：`AFTER DELETE`（建议 STATEMENT 级，收集 distinct `user_id` 后逐用户 `sync_collections_to_portfolio(uid)`）；或 `FOR EACH ROW` 直接 `PERFORM sync_collections_to_portfolio(OLD.user_id)`（幂等、已加锁，简单可行）。
- 副作用：删除收藏 → 触发 sync → ① 的 orphan DELETE 清除该 identity 的 portfolio 行 → `trg_portfolio_auto_refresh` 刷新总览。无递归（sync 不写 `user_collections`）。
- 若采用 ① 已含全量清理逻辑，② 是"删卡即时生效"的关键补强。

**③（可选）整理既有触发器错误分支**
- 现有 2.1 第 4 步的 orphan-DELETE 在 ① 落地后**功能冗余**且位于 RAISE 前易致混淆。建议：保留 `RAISE` 作为 fail-closed 守卫，但将其前置的 orphan-DELETE 移除或标注为冗余（低优先级，不影响正确性）。

### 4.2 策略二：定期 / 回填清理（catch-up，纵深防御）

**④ 一次性回填（覆盖源 C，部署后立即执行）**
- 部署 ① 后，运维低峰期执行一次 `SELECT sync_collections_to_portfolio(NULL);`（或专用 `cleanup_portfolio_orphans()`），清除全部存量孤儿。
- 注意：全量 sync 会刷新大量 `user_portfolio`，选低峰并观察 `trg_portfolio_auto_refresh` 负载。

**⑤ 周期性清理任务（防御新增孤儿 + 兜底手动绕过 sync 的写入）**
- 方案 X — **pg_cron**（项目 `2024010100000013` 已有注释示例，但未启用）：
  `cron.schedule('cleanup-portfolio-orphans','0 4 * * *','SELECT sync_collections_to_portfolio(NULL)')`。
  风险：依赖 Supabase 付费版启用 `pg_cron` 扩展；全量锁表。
- 方案 Y（**推荐**）— **Supabase 定时 Edge Function + 分批清理函数**：
  新增 `cleanup_portfolio_orphans(p_batch_size, p_cursor)`：按 user_id 游标分批 DELETE 孤儿并返回续传游标；由 Supabase Dashboard「Cron / Scheduled Functions」或 GitHub Actions 每日调用，避免长锁、无扩展依赖、可观测。
- ⑤ 为可选增强；**若 ①+② 落地且回填 ④ 执行，⑤ 可暂缓**，但建议保留作为长期卫生保障。

---

## 5. 风险评估

| ID | 风险 | 等级 | 缓解 |
|----|------|------|------|
| R1 | 误删"合法但无对应收藏"的 portfolio 行 | HIGH→已缓解 | 已确认 `portfolio_items` **仅**由 sync 写入（全仓 grep 无直接 INSERT）；孤儿定义严格（无 user_collections 同元组即孤儿）。DELETE 条件复用唯一键 COALESCE 映射。 |
| R2 | 并发 / 锁竞争 | MED | 复用 `pg_advisory_xact_lock(user_id)`；全量调用改逐用户循环锁，避免全表长锁。 |
| R3 | 破坏触发器既有 `RAISE` fail-closed 守卫 | LOW | ① 不改变触发器校验/RAISE 语义；仅补充 sync 内 DELETE。建议保留 RAISE 不动。 |
| R4 | 删除孤儿触发 `trg_portfolio_auto_refresh` 级联刷新过载 | LOW | 该刷新为预期收益（修正总览）；回填 ④ 选低峰执行。 |
| R5 | `p_user_id IS NULL` 全量 sync 大表锁 / 超时 | MED | ④ 用分批（方案 Y）或低峰单次；⑤ 默认用分批函数。 |
| R6 | pg_cron 不可用（计划/扩展限制） | LOW | 周期任务默认走方案 Y（Edge Function），不依赖扩展。 |
| R7 | COALESCE 映射三处不一致导致错位 | MED | 建立单一映射清单（见 §1），迁移内联注释，部署前静态 diff 比对三处一致。 |

---

## 6. 推荐实施方案组合

**最小可行（MVP，建议优先）**：① + ② + ④
- 写入即清理（源 A/B）+ 一次性回填（源 C），覆盖全部已知孤儿源，改动局限于 1 个迁移（替换 20260802113000 中两个函数 + 新增 1 个 DELETE 触发器）。
- 不引入新扩展/调度依赖，评审与回滚简单。

**完整防御（生产长期）**：MVP + ⑤（方案 Y 分批定时清理）
- 适用于用户量大、手动绕过 sync 的写入路径不可控时。

---

## 7. 验证方案（待 CEO 批准部署后执行，本任务不执行）

1. **单元级（源 A）**：建测试收藏 → `DELETE` 整行 → 断言对应 `portfolio_items` 行归零且 `user_portfolio` 总览同步下降。
2. **单元级（源 B）**：建 `Solo-Card/UNKNOWN=5` → `UPDATE` 改为 `JP` → 断言仅剩 `Solo-Card/JP` 行，无 `UNKNOWN` 孤儿。
3. **存量级（源 C）**：部署前 `SELECT count(*)` 统计孤儿（`portfolio_items` 左联 `user_collections` 同元组无匹配）；回填 ④ 后复测 = 0。
4. **回归**：重跑 04F-U 的 TC-1.1~1.6、TC-3.3，断言 `items_synced` 与 portfolio 行数一致，无孤儿。
5. **负荷**：④ 全量回填观察 `trg_portfolio_auto_refresh` 与 DB 负载，确认无长事务/锁等待。

---

## 8. 待 CEO 决策点

1. 采纳 **MVP（①+②+④）** 还是 **完整防御（含 ⑤）**？
2. 周期清理若采用，选 **pg_cron（X）** 还是 **Edge Function 分批（Y，推荐）**？
3. 是否同意将现有触发器的错误分支 orphan-DELETE（③）标记为冗余并清理？
4. 全量回填 ④ 的执行窗口（低峰时段）与回滚预案确认。

> 本方案**未对代码做任何修改**，仅输出设计。批准后由后续任务（建议 CR-0110-C 实施 / CR-0110-D 部署验证）落地。
