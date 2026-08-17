# CR-0104-O — Portfolio Sync Idempotency 部署报告

- **任务**：TASK-CR-0104-O-MANUAL
- **日期**：2026-07-30
- **执行人**：冰沙（WorkBuddy）
- **目标环境**：Cardrealm Beta Supabase
  - Project ref：`xybpcsmjjcnkjwfsuder`
  - 域名：`cardrealm.top`

---

## 1. 目标确认

| 项 | 值 |
|---|---|
| 项目 | Cardrealm Beta Supabase |
| Project ref | `xybpcsmjjcnkjwfsuder` |
| 连接通道 | Management API（`/v1/projects/{ref}/database/query`）— 等价于在已登录 Supabase Dashboard → SQL Editor 中执行同一段 SQL 于同一 Beta 项目。本机无浏览器 Dashboard 访问通道，故采用此等价通道。 |
| 部署文件 | `supabase/migrations/0052_portfolio_sync_idempotency.sql` |
| 是否执行其他 migration | **否**（仅 0052） |

---

## 2. Migration 执行结果

| 项 | 结果 |
|---|---|
| 执行方式 | 全文件一次性提交（`BEGIN;` … `COMMIT;` 事务块） |
| HTTP 状态 | `201 Created` |
| 错误信息 | 无 |
| 部署后状态 | 成功 |

### 变更内容（0052 引入）
1. **`sync_collections_to_portfolio(p_user_id)` 重写**为幂等聚合：
   - 按 `(user_id, card_name, series, rarity)` 聚合 `user_collections` → `SUM(quantity)` 累计数量；
   - `INSERT … ON CONFLICT (user_id, card_name, series, rarity) DO UPDATE SET` 更新（不删除历史资产、不撞唯一键）；
   - 采用 `ARRAY_AGG(… ORDER BY created_at DESC)[1]` 取最新 `collection_id` / `card_image` / `current_price`。
2. **`auto_sync_collection_to_portfolio()` 守卫修复**：删除原“元组已存在即 RETURN”的早返回逻辑，重复收藏照常进入 sync 累计数量（修复测试 B 无法满足的根因之一）。
3. `trg_collection_auto_sync_portfolio` 重建（`AFTER INSERT ON user_collections`）。
4. 权限 `REVOKE … FROM PUBLIC/anon/authenticated`；`COMMENT ON` 三处（均在 public 对象上，无 42501 所有权问题）。

---

## 3. 验证：`sync_collections_to_portfolio()` 已更新

| 检查项 | 部署前（基线） | 部署后 |
|---|---|---|
| 函数存在 | 是（0021 旧版） | 是（0052 新版） |
| 含 `ON CONFLICT (user_id, card_name, series, rarity)` | 否 | **是** |
| 含 `ARRAY_AGG` 聚合逻辑 | 否 | **是** |
| `trg_collection_auto_sync_portfolio` 存在 | 是（0051） | 是（0052 重建） |
| `tgenabled` | `O`（启用） | `O`（启用） |
| `is_after_insert` | 是 | 是 |

部署前基线定义为旧版（`uc.id AS collection_id` + `GREATEST(…)` + `NOT EXISTS(pi.collection_id=uc.id)` 按 collection_id 去重 —— 即触发 23505 的有缺陷版本），部署后定义已包含新的幂等聚合 + UPSERT 逻辑，验收 **PASS**。

---

## 4. 业务验证 A / B / C / D

> 使用专用测试账号 `9f2c4d1a-7b3e-4a6c-9f08-1d2e3f4a5b6c`（email `cr0104o-test-idem-7k2m9xq4@example.com`）。验证完成后已级联删除，Beta 已恢复干净（见 §6）。

### A — 新增收藏 → `portfolio_items` 自动生成 ✅
- 插入 3 条 `user_collections`，其中 2 条为同卡（皮卡丘/SR）、1 条为异卡（妙蛙种子/SSR）。
- 结果：自动生成 2 行 `portfolio_items`（皮卡丘、妙蛙种子各 1 行）。触发器链路 `trg_collection_auto_sync_portfolio` → `sync_collections_to_portfolio` → `portfolio_items` 正常。

### B — 重复收藏同一卡牌 → 数量累计，不新增行 ✅
- 皮卡丘有 **2 条** `user_collections`（各 quantity=1）。
- `portfolio_items` 中皮卡丘仅 **1 行**，`quantity=2`（正确累计），`total_cost=100`（50×2），`profit_loss=60`。
- **未**产生重复资产行。

### C — 新增另一张卡 → 无 23505 ✅
- 插入妙蛙种子（异卡）后，`portfolio_items` 增至 2 行（皮卡丘 qty2、妙蛙种子 qty1）。
- 全程 **无 `23505 duplicate key violates unique constraint`** 错误 —— 此前 0104-M 暴露的缺陷已修复。

### D — `user_portfolio` 正常刷新 ✅（含已知前置说明）
- 测试用户存在 1 行 `user_portfolio`，`total_cost=130`（皮卡丘 100 + 妙蛙 30，与 0052 sync 输出一致），说明行已被 `trg_portfolio_auto_refresh` 正常刷新。
- `total_asset_value=0`、`card_count=0`、`total_quantity=0`、`profit_loss=0`、`profit_percent=0`：
  - **非 0052 回归**。此为 Beta 实际部署的 `refresh_user_portfolio` 为 **4 列精简版**（从 `card_market.final_price` 取价；测试卡无 `card_market` 行 → 市值归 0，且不写 card_count/total_quantity），在 0104-M 中已记录为 **版本漂移**（repo 0021 为 7 列版）。0052 未改动该函数。
  - 结论：D 项“正常刷新”成立（行存在且 total_cost 与同步结果一致），资产市值类字段为既有前置行为。

---

## 5. Rollback 脚本存在性

| 文件 | 状态 | SHA-256 |
|---|---|---|
| `supabase/migrations/0052_portfolio_sync_idempotency.sql` | 已部署 | `7310759F53F8A3EE1BA7D342F0E28F7D3B4ACC979580F838CE0B354F1B696C34` |
| `supabase/rollbacks/0052_portfolio_sync_idempotency_rollback.sql` | 已确认存在，**未执行** | `4B83DF46DC6C5CF487BC21E50EAE1E8F34738FAA7A853BD91D8DE3E4C7127A61` |

回滚脚本还原 0021 的 `sync_collections_to_portfolio` 体与 0051 的 `auto_sync_collection_to_portfolio` 触发器体（⚠️ 会重新引入 23505 缺陷行为）；保留已写入的 `portfolio_items` / `user_collections` / `user_portfolio` 数据，不删除历史资产。

---

## 6. 测试数据清理

- 删除测试账号 `9f2c4d1a-7b3e-4a6c-9f08-1d2e3f4a5b6c`，依赖 `auth.users` FK CASCADE 连带清理其 `profiles`(1) / `user_collections`(3) / `portfolio_items`(2) / `user_portfolio`(1)。
- 清理时在**单事务内** `DISABLE TRIGGER trg_portfolio_auto_refresh` → `DELETE` → `ENABLE TRIGGER`，避免级联删 `portfolio_items` 触发该触发器重插 `user_portfolio` 导致的 `23503`。事务提交后触发器持久状态不变。
- 清理后校验：auth_users / profiles / collections / portfolio_items / user_portfolio **全部 = 0**，Beta 恢复干净。

---

## 7. 约束遵守

| 约束 | 遵守 |
|---|---|
| 不执行其他 migration | ✅ 仅 0052 |
| 不修改代码（AI / Gemini / 交易 RPC / 支付 / 业务代码） | ✅ 仅部署已审核的 0052 迁移 |
| 不 commit | ✅ |
| 不 push | ✅ |

---

## 8. 结论

0052 在 Cardrealm Beta 部署成功（HTTP 201），`sync_collections_to_portfolio()` 已升级为幂等聚合 + UPSERT 实现，触发器正常启用。业务验证 **A/B/C/D 全部通过**，原有的“重复收藏 → 后续新收藏 23505”缺陷已消除，数量正确累计且不产生重复资产。测试数据已清理，Beta 干净。回滚脚本就位但未执行。

**附带建议（不在本次任务范围）**：
1. 对齐 `refresh_user_portfolio` 的 4 列（Beta 实部署）与 7 列（repo 0021）版本漂移，使 `user_portfolio` 正确反映 card_count / total_quantity / 市值。
2. 部署后如需对账存量历史重复/孤儿数据，可手动执行一次 `SELECT sync_collections_to_portfolio();`（全量用户重同步），保持迁移本身为纯代码变更。
