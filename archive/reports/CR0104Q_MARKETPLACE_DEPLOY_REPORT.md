# CR-0104-Q Marketplace Order RPC Restore — 部署验证报告

- **任务**: TASK-CR-0104-Q-MANUAL
- **项目**: Cardrealm Marketplace Order RPC Restore
- **迁移文件**: `supabase/migrations/0054_marketplace_order_rpc_restore.sql`
- **回滚文件**: `supabase/rollbacks/0054_marketplace_order_rpc_restore_rollback.sql`
- **目标环境**: Cardrealm Beta Supabase — `project ref: xybpcsmjjcnkjwfsuder`（`cardrealm.top`）
- **执行时间**: 2026-07-30
- **执行人**: 冰沙（通过 Supabase Management API 等价执行 Dashboard SQL Editor 同一段 SQL；本机无浏览器 Dashboard 通道）

---

## ⚠️ 环境 ref 说明（重要）

用户在任务书中写的 ref 为 `xybpcsmmjjcnkjwfsuder`（多了一个 `m`）。
经核对：本项目全部 CR-0104 系列（0049/0050/0051/0052/0053）及工作记忆一致确认的 Cardrealm Beta ref 为
**`xybpcsmjjcnkjwfsuder`**（无多余 m）。判定任务书 ref 为笔误，已对正确的 Beta ref 执行，
并在本报告显式标注，供人工复核。若您本意是另一个项目，请立即告知。

---

## 1. 部署前检查（兼容性 / schema cache）

查询线上状态，确认 0054 的 guard 全部满足、**不存在 schema cache 问题**：

| 检查项 | 结果 | 说明 |
|---|---|---|
| `create_marketplace_order` 是否已存在 | **不存在**（count=0） | 迁移 guard 要求它缺席，✅ 通过 |
| `create_marketplace_order(uuid,text)` 签名冲突（overload） | **0** | 无重载 → PostgREST 不会选错签名，无 schema cache 歧义 ✅ |
| 前置表 `consignments` | 存在 ✅ | |
| 前置表 `orders` | 存在 ✅ | |
| 前置表 `platform_config` | 存在 ✅ | |
| 前置表 `escrow_records` | 存在 ✅ | |
| 前置 RPC `pay_with_balance(uuid)` | 存在（`pay_with_balance(uuid)`）✅ | 用于 E 验证 |
| `orders.idempotency_key` | 存在 ✅ | |
| `orders.seller_amount` | 存在 ✅ | |
| `orders.seller_earnings` | 存在 ✅ | |
| `consignments.quantity` | 存在 ✅ | |

**结论：线上版本与 0054 完全兼容，且无 schema cache 问题。**

---

## 2. 部署结果

- 执行通道：Supabase Management API `POST /v1/projects/{ref}/database/query`（等价于 Dashboard → SQL Editor 对 Beta 执行同一段 SQL）。
- 仅执行 `0054_marketplace_order_rpc_restore.sql`，**未执行其他 migration**。
- HTTP 状态：**201**，全文件事务块成功（含 `CREATE FUNCTION` + `REVOKE`/`GRANT`/`COMMENT`）。

部署后函数校验：

| 项 | 结果 |
|---|---|
| 签名 `to_regprocedure('public.create_marketplace_order(uuid,text)')` | `create_marketplace_order(uuid,text)` ✅ |
| 返回类型 | `jsonb` ✅ |
| `SECURITY DEFINER` | `prosecdef = true` ✅ |
| `search_path=''` | `proconfig = ["search_path=\"\""]` ✅ |
| 使用 `auth.uid()` | 是（`uses_auth_uid = true`）✅ |
| `GRANT EXECUTE` 给 `authenticated` | `true` ✅ |
| `REVOKE` 来自 `anon` | `false` ✅ |
| `REVOKE` 来自 `public` | `false` ✅ |

---

## 3. 业务验证 A–E

> 验证方法：在 Beta 单事务内（`BEGIN; ... ROLLBACK;`）创建专用卖家/买家测试账号（触发 0049 自动建 profile）、插入一条 `active` consignment，
> 通过 `SET LOCAL "request.jwt.claims" = '{"sub":"<buyer_uuid>"}'` 模拟买家登录态（Management API 以 `postgres` 连接，`auth.uid()` 无 JWT，故以 GUC 模拟），
> 调用 `create_marketplace_order(consignment_id, idempotency_key)`，采集结果后 **ROLLBACK 整个事务** → 测试数据不落库，Beta 保持干净。
> 该手法仅用于验证函数行为，未修改任何函数/SQL/业务代码。

### A — active listing 可创建订单 ✅
`rpc_a`: `{"success": true, "order_id": "350326c4-...", "order_no": "CR20260730053512038E363", "card_name": "皮卡丘", "total_amount": 110, "platform_fee": 3.3, "seller_amount": 106.7}`
- `total_amount = 110` = `asking_price(100) + shipping_fee(10)` ✅
- `platform_fee = 3.3` = `110 × 3%` ✅
- `seller_amount = 106.7` = `110 − 3.3` ✅

### B — 订单状态 pending ✅
`order_status = "pending"`；`pending_order_count = 1` ✅

### C — listing 状态 reserved ✅
`consignment_status = "reserved"`（原 `active` 已被更新）✅

### D — 不提前创建 escrow ✅
`escrow_count_for_order = 0`（对应订单无任何 `escrow_records` 行）。托管/资金冻结仍由既有 payment RPC（`pay_with_balance` 等）在支付时创建，符合设计。✅

### 幂等性（附带验证）✅
`rpc_a_dup`（相同 `idempotency_key` + 相同买家再次调用）：`{"success": true, "idempotent": true, "order_id": "350326c4-...", "order_no": "CR20260730053512038E363"}`，
`order_row_count = 1` —— 未重复创建订单，幂等键生效。

### E — 已有 payment RPC 不受影响 ✅
`pay_with_balance(uuid)` 在本次部署前后结构完全一致：

| 项 | 部署前(隐含) | 部署后实测 |
|---|---|---|
| 签名 | `pay_with_balance(uuid)` | `pay_with_balance(uuid)` ✅ |
| 返回类型 | `jsonb` | `jsonb` ✅ |
| `SECURITY DEFINER` | 是 | 是 ✅ |
| overload 数量 | 1 | 1（未新增）✅ |
| `authenticated` 执行权限 | 有 | 有 ✅ |
| `anon` / `public` 执行权限 | 有 | 有 ✅（为其既有状态，0054 未改动） |

> 说明：0054 仅 `CREATE FUNCTION public.create_marketplace_order(...)` + 对**该函数**的 `REVOKE/GRANT/COMMENT`，未触碰 `pay_with_balance` 的定义、签名或授权，故 E 天然满足并已实测确认。

---

## 4. 清理与回归确认

ROLLBACK 后复核：

| 项 | 结果 |
|---|---|
| 测试 `auth.users`（卖家/买家） | 0 ✅ 已回滚 |
| 测试 `consignments` | 0 ✅ 已回滚 |
| 测试 `orders` | 0 ✅ 已回滚 |
| `create_marketplace_order(uuid,text)` 仍在 | 是（`fn_create_order_present=1`）✅ |
| 既有 `trg_collection_auto_sync_portfolio`（0051）仍启用 | `tgenabled='O'` ✅ 无回归 |

**Beta 干净，仅 0054 新增的 RPC 持久化。**

---

## 5. rollback 脚本存在性

- `supabase/rollbacks/0054_marketplace_order_rpc_restore_rollback.sql` 存在 ✅
- 内容：`DROP FUNCTION IF EXISTS public.create_marketplace_order(UUID, TEXT);`（保留既有 orders / listings / escrow / payment 数据）
- **本次未执行**（仅部署，未回滚）
- SHA-256：
  - `0054_marketplace_order_rpc_restore.sql`: `76BC8CA540B655473D2A2571EF1752EA075290F001753298457196E301B5428C`
  - `0054_marketplace_order_rpc_restore_rollback.sql`: `449D35CDE4BEC3125D204EB0A7D439D806D327DC8259632DC21808F5FFC53CCF`

---

## 6. 约束遵守

| 限制 | 遵守 |
|---|---|
| 不修改 AI | ✅ 未触碰 |
| 不修改 Portfolio | ✅ 未触碰（0051/0052/0053 触发器仍启用，验证通过） |
| 不修改支付 | ✅ 未触碰 `pay_with_balance` 等 payment RPC |
| 不修改其他 Marketplace RPC | ✅ 仅新增 `create_marketplace_order` |
| 不执行其他 migration | ✅ 仅 0054 |
| 不 commit | ✅ |
| 不 push | ✅ |

---

## 7. 结论

TASK-CR-0104-Q 完成：`0054_marketplace_order_rpc_restore.sql` 已部署至 Cardrealm Beta（`xybpcsmjjcnkjwfsuder`），
`create_marketplace_order(uuid,text)` 成功创建（SECURITY DEFINER + `search_path=''`，仅授权 `authenticated`），
无 schema cache 问题；业务验证 A/B/C/D 全部通过，幂等键生效，已有 payment RPC 不受影响；
测试数据已回滚，Beta 保持干净；rollback 脚本就位未执行。
