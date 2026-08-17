# CR-0104-P — Portfolio Model Alignment 部署报告

- **任务**：TASK-CR-0104-P-MANUAL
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
| 部署文件 | `supabase/migrations/0053_portfolio_model_alignment.sql` |
| 是否执行其他 migration | **否**（仅 0053） |

---

## 2. 部署前检查：线上 `refresh_user_portfolio()` 定义与兼容性

### 2.1 线上当前定义（部署前基线）
```sql
CREATE OR REPLACE FUNCTION public.refresh_user_portfolio(p_user_id uuid)
 RETURNS TABLE(out_total_value numeric, out_total_cost numeric, out_profit numeric, out_profit_pct numeric)
 ...
 -- 旧版：v_total_value 来自 card_market 的 mark_price/final_price LEFT JOIN；v_total_cost 来自 avg_buy_price*quantity
 -- INSERT INTO user_portfolio (user_id, total_asset_value, total_cost, profit_loss, profit_percent, updated_at)
 -- ON CONFLICT (user_id) DO UPDATE SET (total_asset_value, total_cost, profit_loss, profit_percent, updated_at)
 -- 注意：旧版不写 card_count / total_quantity（始终为 0）
```

### 2.2 兼容性确认（0053 的三道 guard 全部满足）

| 0053 guard | 线上现状 | 结论 |
|---|---|---|
| `refresh_user_portfolio(uuid)` 必须存在 | `to_regprocedure('public.refresh_user_portfolio(uuid)')` 解析为 `refresh_user_portfolio(uuid)` | ✅ 通过 |
| `portfolio_items` / `user_portfolio` 表存在 | 两表均存在 | ✅ 通过 |
| 6 个对齐列（`card_count`/`total_quantity`/`total_cost`/`total_asset_value`/`profit_loss`/`profit_percent`）均存在 | `req_cols_present = 6` | ✅ 通过 |
| `user_portfolio` 具 `UNIQUE(user_id)`（`ON CONFLICT (user_id)` 前提） | `user_id_unique = true` | ✅ 通过 |

**结论**：线上版本与 0053 目标**完全兼容**，可安全部署。

### 2.3 行为差异说明（非不兼容，供评审知悉）
- 旧版 `total_asset_value` 从 `card_market`（mark_price/final_price）LEFT JOIN 取值 → 无市场价卡片归 0。
- 0053 改为 `v_total_value = SUM(pi.current_price * pi.quantity)`（直接取自 `portfolio_items.current_price`），并新增写入 `card_count`、`total_quantity`。
- 返回值签名（`out_total_value/out_total_cost/out_profit/out_profit_pct`）**保持不变**。

---

## 3. Migration 执行结果

| 项 | 结果 |
|---|---|
| 执行方式 | 全文件一次性提交（`BEGIN;` … `COMMIT;` 事务块） |
| HTTP 状态 | `201 Created` |
| 错误信息 | 无 |
| 部署后状态 | 成功 |

部署后函数校验：`writes_card_count=true`、`uses_current_price=true`、`has_upsert=true`（`ON CONFLICT (user_id)`），返回类型 `record`（即 4 列表格，签名不变）。

---

## 4. 业务验证：测试资产与 `user_portfolio` 字段

> 使用专用测试账号 `3a7b9c2d-5e1f-4a88-9b03-2c4d6e8f0a1b`（email `cr0104p-test-align-5n8w3xq9@example.com`）。

### 4.1 创建测试资产
直接插入 2 行 `portfolio_items`（不经过 user_collections 触发器，聚焦 `user_portfolio` 聚合）：
- 皮卡丘 / 剑盾 / SR：quantity=2，total_cost=100，current_price=80
- 妙蛙种子 / 基础 / SSR：quantity=1，total_cost=30，current_price=60

`portfolio_items` 计数 = 2。

### 4.2 调用 RPC 后的 `user_portfolio`

| 字段 | 值 | 说明 |
|---|---|---|
| card_count | **2** | ✅ 旧版恒为 0，现正确累计 |
| total_quantity | **3** | ✅ 旧版恒为 0，现正确累计（2+1） |
| total_cost | 130 | = 100 + 30 |
| total_asset_value | 220 | = 80×2 + 60×1（current_price×quantity） |
| profit_loss | 90 | = 220 − 130 |
| profit_percent | 69.23 | = 90 / 130 × 100 |

**结论**：6 个字段全部正确填充，`card_count` / `total_quantity` 的 0 值缺陷（见 0104-O 报告 D 项 caveat）已修复。

---

## 5. 验证：旧 RPC 调用签名保持

直接以旧调用方式执行：
```sql
SELECT * FROM public.refresh_user_portfolio('<test_id>');
```
返回结果（4 列，与 0053 部署前完全一致）：
```
out_total_value=220.00, out_total_cost=130.00, out_profit=90.00, out_profit_pct=69.23
```
返回列名、列数、顺序均未变化 → **旧 RPC 调用签名保持**，调用方无需改动。

---

## 6. Rollback 脚本存在性

| 文件 | 状态 | SHA-256 |
|---|---|---|
| `supabase/migrations/0053_portfolio_model_alignment.sql` | 已部署 | `FDCE930240F57AE65B05EB4FBA2CAEA53C44DF97A7874390BC7C37BC13B65B91` |
| `supabase/rollbacks/0053_portfolio_model_alignment_rollback.sql` | 已确认存在，**未执行** | `EDD6AA709B5A43B4322794FD288C226BF3D665E3345DB7B7AB40B69893E0ABFA` |

---

## 7. 测试数据清理

- 删除测试账号 `3a7b9c2d-5e1f-4a88-9b03-2c4d6e8f0a1b`，依赖 `auth.users` FK CASCADE 连带清理其 `profiles` / `user_collections` / `portfolio_items` / `user_portfolio`。
- 清理时在**单事务内** `DISABLE TRIGGER trg_portfolio_auto_refresh` → `DELETE` → `ENABLE TRIGGER`，避免级联删 `portfolio_items` 触发该触发器重插 `user_portfolio` 导致的 `23503`。事务提交后触发器持久状态不变。
- 清理后校验：auth_users / profiles / collections / portfolio_items / user_portfolio **全部 = 0**，Beta 恢复干净。

---

## 8. 约束遵守

| 约束 | 遵守 |
|---|---|
| 不修改 AI / Gemini / Marketplace RPC / 支付 | ✅ 仅部署已审核的 0053 迁移（重写 `refresh_user_portfolio` 聚合逻辑） |
| 不执行其他 migration | ✅ 仅 0053 |
| 不 commit | ✅ |
| 不 push | ✅ |

---

## 9. 结论

0053 在 Cardrealm Beta 部署成功（HTTP 201），部署前兼容性检查确认线上 `refresh_user_portfolio` 与 6 个对齐列、`UNIQUE(user_id)` 均满足 0053 前置条件。业务验证显示 `user_portfolio` 的 `card_count` / `total_quantity` 现被正确累计（此前恒为 0 的缺陷已修复），`total_asset_value` 改为基于 `portfolio_items.current_price` 计算；旧 4 列 RPC 调用签名保持不变。测试数据已清理，Beta 干净。回滚脚本就位但未执行。
