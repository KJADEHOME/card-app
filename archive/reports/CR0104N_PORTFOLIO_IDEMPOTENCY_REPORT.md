# CR-0104-N Portfolio Sync Idempotency Review Report

- 项目：Cardrealm Portfolio Sync Idempotency Fix
- 日期：2026-07-30
- 状态：`CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW`
- Migration：`supabase/migrations/0052_portfolio_sync_idempotency.sql`
- Rollback：`supabase/rollbacks/0052_portfolio_sync_idempotency_rollback.sql`

## 实现结果

### `sync_collections_to_portfolio()`

- 按 `user_id + card_name + COALESCE(series, '') + COALESCE(rarity, 'N')` 聚合。
- `quantity` 使用 `SUM(COALESCE(user_collections.quantity, 1))`。
- 使用 `ON CONFLICT (user_id, card_name, series, rarity) DO UPDATE`。
- 重复执行会把现有 `portfolio_items` 更新为收藏表的当前聚合结果，不会重复累加。
- migration 中没有 `DELETE`；历史资产行不会被删除。
- 先聚合收藏数据，再通过 `LATERAL ... LIMIT 1` 选择最新 CN 市场价格，避免多条 `card_market` 记录放大收藏数量。

### `auto_sync_collection_to_portfolio()`

- 保留 `AFTER INSERT ON public.user_collections` trigger。
- 保留按用户的 transaction advisory lock，串行化同一用户的并发同步。
- 每次 INSERT 后调用已重写的聚合同步函数；重复收藏会更新同一资产行的累计数量。
- 同步后检查对应资产 tuple 存在，且 quantity 等于相关收藏的数量合计；检查失败会抛出异常并回滚本次 INSERT，避免产生未反映在 portfolio 中的 collection。

## 范围边界

- `user_collections` 表、RLS、trigger 以外逻辑：未修改。
- AI 逻辑：未修改。
- Gemini：未修改。
- Marketplace：未修改。
- 交易 RPC：未修改。
- 没有部署、commit 或 push。

## 验证

### 静态验证

| 检查项 | 结果 | 证据 |
|---|---|---|
| tuple 聚合 | PASS | `GROUP BY user_id, card_name, series, rarity` |
| 数量累计 | PASS | `SUM(COALESCE(uc.quantity, 1))` |
| 冲突更新 | PASS | `ON CONFLICT (...) DO UPDATE` |
| 保留 AFTER INSERT | PASS | `AFTER INSERT ON public.user_collections` |
| 不删除历史资产 | PASS | migration 无 `DELETE FROM` |
| rollback 存在 | PASS | rollback 恢复 0021 sync 与 0051 wrapper，且不删除数据 |

### 数据库验收 A-D

本任务明确禁止部署；当前环境也没有本地 `psql`、Supabase CLI 或 Docker 数据库。因此没有把 migration 应用到任何数据库，以下结果必须标记为 `NOT VERIFIED`，不能由静态检查替代：

| Case | 验收场景 | 当前结果 | 部署后预期 |
|---|---|---|---|
| A | 首次收藏 -> portfolio 生成 | NOT VERIFIED | 生成一个 tuple 对应的 `portfolio_items` 行 |
| B | 重复收藏 -> quantity 累计 | NOT VERIFIED | 行数不增加，quantity 等于两次收藏数量之和 |
| C | 新增其他卡 -> 无 23505 | NOT VERIFIED | 新 tuple 插入成功，既有 tuple 通过 upsert 更新 |
| D | `user_portfolio` 刷新正常 | NOT VERIFIED | `trg_portfolio_auto_refresh` 在 INSERT/UPDATE 后刷新汇总 |

审核通过并部署到隔离的 Beta/Staging 后，应在单个事务中执行 A-D，并在末尾 `ROLLBACK` 保留环境清洁。生产部署不在本任务授权范围内。

## Rollback

rollback SQL 恢复：

1. 0021 版本的 `sync_collections_to_portfolio()`；
2. 0051 版本的 `auto_sync_collection_to_portfolio()`；
3. `trg_collection_auto_sync_portfolio` AFTER INSERT trigger。

rollback 不删除现有 `user_collections`、`portfolio_items` 或 `user_portfolio` 数据。注意：回退会重新引入 0052 所修复的重复收藏 23505 风险。

## 文件校验

| 文件 | SHA-256 |
|---|---|
| `0052_portfolio_sync_idempotency.sql` | `7310759F53F8A3EE1BA7D342F0E28F7D3B4ACC979580F838CE0B354F1B696C34` |
| `0052_portfolio_sync_idempotency_rollback.sql` | `4B83DF46DC6C5CF487BC21E50EAE1E8F34738FAA7A853BD91D8DE3E4C7127A61` |

## 审核结论

`CODE COMPLETE / RUNTIME NOT VERIFIED / NOT DEPLOYED / WAITING REVIEW`
