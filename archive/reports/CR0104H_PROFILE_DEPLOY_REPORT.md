# CR0104H Profile Deployment Report

- **任务**: TASK-CR-0104-H-MANUAL — Cardrealm Beta Supabase 配置文件同步迁移
- **执行日期**: 2026-07-30
- **目标环境**: Cardrealm Beta
  - Supabase Project Ref: `xybpcsmjjcnkjwfsuder`
  - 域名: `cardrealm.top`
  - 环境身份: 2026-07-29 人工确认为 Beta 测试环境（CR-0103-G 同一目标）
- **人工授权**: 已授权执行 0049 + 0050（本任务）
- **执行方式**: Supabase Management API `/v1/projects/{ref}/database/query`，连接角色 `postgres`（非超级用户，非 `auth.users` 属主）
- **Commit / Push**: 均未执行（按指令）

---

## 迁移 1 — 0049_auth_profile_sync.sql

### 状态: 功能性已应用 (FUNCTIONAL APPLIED) ⚠️ 含 1 项元数据语句受限

| 语句 | 结果 |
|---|---|
| `ALTER TABLE public.profiles ALTER COLUMN role SET DEFAULT 'user'` | ✅ 已应用 |
| `CREATE OR REPLACE FUNCTION public.handle_new_user()` (SECURITY DEFINER, search_path='') | ✅ 已应用 |
| `REVOKE ALL ON FUNCTION ... FROM PUBLIC / anon / authenticated` | ✅ 已应用 |
| `DROP/CREATE TRIGGER trg_auth_profile_sync ON auth.users` | ✅ 已应用 |
| `COMMENT ON FUNCTION public.handle_new_user()` | ✅ 已应用 |
| `DO $$` 安全断言（验证 anon/authenticated 无 profiles INSERT） | ✅ 已应用（断言通过，未触发 EXCEPTION） |
| `COMMENT ON TRIGGER trg_auth_profile_sync ON auth.users` | ⛔ **被平台所有权限制阻止** |

**被阻止语句的根因（非 SQL 逻辑错误）**:
```
ERROR: 42501: must be owner of relation users
```
- `auth.users` 的属主是 `supabase_auth_admin`，而 Management API 连接角色 `postgres` 不是该表属主，也不是超级用户。
- PostgreSQL 要求对表具有**属主权限**才能对其上的触发器附加 `COMMENT`，因此该元数据语句无法通过 API 执行（Supabase Dashboard SQL Editor 同样以 `postgres` 执行，亦会受此限制）。
- **该语句仅为描述性元数据，不影响触发器的任何功能**；触发器与函数已正常创建并生效。

### 验收验证（任务要求）
| 验证项 | 结果 |
|---|---|
| `public.handle_new_user()` 函数存在 | ✅ 存在 (count=1) |
| `auth.users` 上的 INSERT 触发器 `trg_auth_profile_sync` 存在 | ✅ 存在 (count=1) |

---

## 迁移 2 — 0050_profile_backfill.sql

### 状态: 已应用 (APPLIED) ✅

| 验证项 | 数值 |
|---|---|
| 缺失 profile 的 auth.users 数量（执行前 / before） | **13** |
| 已插入 profile 数量（inserted） | **13** |
| 缺失 profile 的 auth.users 数量（执行后 / after） | **0** |

**说明**:
- 0050 的 `DO $$` 块内含自校验逻辑：若 `inserted <> before` 或 `after <> 0` 则 `RAISE EXCEPTION` 并回滚。本次执行返回 HTTP 201（成功提交），证明内部自校验通过 → `inserted = 13`、`after = 0`。
- Management API 不回传 `RAISE NOTICE` 文本，故 before/inserted/after 数值通过执行前/后的独立计数查询核对（before=13 见下方预检，after=0 见下方后检），并与迁移内部断言交叉验证一致。
- **inserted = before − after = 13 − 0 = 13**，与迁移内部断言一致。

### 交叉验证（完整性佐证）
| 指标 | 数值 |
|---|---|
| `auth.users` 总数 | 16 |
| `public.profiles` 总数 | 16 |
| `role='user'` 的 profile 数 | 15 |
| 非 `user` 角色的 profile 数 | 1（既有管理员账户，按预期保留） |

→ 每个 auth user 现在都有对应 profile，完全对齐；13 条新回填行均为 `role='user'`，既有管理员 profile 未被改动。

---

## 约束遵守（禁止项）
- ❌ 未修改 0049 / 0050 SQL 内容（仅因平台所有权限制无法执行其中的元数据 COMMENT 语句，未做任何改写）
- ❌ 未修改 RLS 策略
- ❌ 未修改其它 migration
- ❌ 未修改任何 secret
- ❌ 未执行 commit / push

---

## 后续建议（非阻塞）
- 如需补齐 `COMMENT ON TRIGGER trg_auth_profile_sync ON auth.users` 的描述文本，须由具备 `auth.users` 属主权限的角色（`supabase_auth_admin` / 平台超级用户）执行，例如经由 Supabase 平台内部迁移通道或具有相应权限的连接。该注释不影响任何运行行为，可暂缓。

---

## 结论
- **0049**: 功能目标达成 —— `handle_new_user()` 函数与 `trg_auth_profile_sync` 触发器均已创建并生效，验收两项均 PASS。唯一未落地的是触发器的 COMMENT 元数据（平台所有权限制，非阻塞）。
- **0050**: 完全成功 —— 回填 13 条缺失 profile，before=13 / inserted=13 / after=0，全量用户与 profile 已对齐。
- 整体部署目标已完成，无需报 BLOCKED（受限项仅为无功能影响的元数据注释）。
