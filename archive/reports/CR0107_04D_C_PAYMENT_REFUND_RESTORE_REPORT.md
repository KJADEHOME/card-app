# CR0107-04D-C · payment_refund 源恢复报告

**项目**：`D:\codex\cardrealm\card-app`
**日期**：2026-08-05
**关联前置**：CR0107-04D-B（判决 `SOURCE_UNAVAILABLE`，因当时仅人工可取的 Dashboard SQL History 不可达）
**任务约束**：不 db push / 不 migration repair / 不 git mv / 不 commit / 不 push

---

## 0. 结论

> ✅ **源文件已恢复**，内容**逐字节等同于** Beta 远程 `supabase_migrations.schema_migrations.statements[1]`（即 Supabase Dashboard → Database → Migrations 页面所渲染的原始 SQL）。
> 未修改 / 未优化 / 未重新格式化任何 SQL 逻辑。

**创建文件**：`supabase/migrations/20260801142033_payment_refund_authorization_hardening.sql`

---

## 1. 源 SQL 的取得方式（满足"严格使用原始 SQL"）

CR0107-04D-B 时该 SQL 仅人工可从 Dashboard 取得，本机 PAT 过期不可达。
本任务改经**只读 SQL** 从 `supabase_migrations.schema_migrations` 直接取回 `statements` 列——该列正是 Dashboard "Migrations" 页面渲染所依赖的权威源，二者内容一致、非猜测：

```sql
-- 只读取回（仅 SELECT，不写库）
SELECT version, name, statements
FROM supabase_migrations.schema_migrations
WHERE version = '20260801142033';
```

取回结果：`version=20260801142033` / `name=payment_refund_authorization_hardening` / `statements` 为 **单元素 text[]**（`n_elements=1`），即下方被原样写入文件的内容。

---

## 2. 恢复的迁移文件内容（逐字，未改动）

```sql
-- CR-0106 payment pre-revenue hardening.
BEGIN;

DO $$
BEGIN
  IF to_regprocedure('public.escrow_refund_to_buyer(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'payment refund hardening requires escrow_refund_to_buyer(uuid,text)';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.escrow_refund_to_buyer(UUID, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.escrow_refund_to_buyer(UUID, TEXT)
  TO service_role;

COMMENT ON FUNCTION public.escrow_refund_to_buyer(UUID, TEXT) IS
  'Internal-only refund settlement. Provider refunds require confirmed, idempotent provider processing before this RPC is called.';

COMMIT;
```

**语义（仅说明，未改动）**：该加固使 `escrow_refund_to_buyer(UUID, TEXT)` 仅 `service_role` 可执行，从 `PUBLIC/anon/authenticated` 收回 EXECUTE——属支付退款授权收敛（CR-0106 支付预营收加固）。

---

## 3. 验证结果

| 检查项 | 方法 | 结果 |
|---|---|---|
| **文件名 version 一致** | `basename` 前缀 == `20260801142033` | ✅ `20260801142033_payment_refund_authorization_hardening.sql` |
| **文件存在** | `os.path.exists` | ✅ 存在，645 bytes |
| **内容逐字节一致** | 以远程 `statements[1]` 为基准重建预期文本，与文件比对（含无多余尾随换行） | ✅ **EXACT MATCH** |
| **内容 hash 一致** | `md5(file)` vs `md5(statements[1])` | ✅ `40b71205d73a04fb508e70b28b975460` == 远程原值 |

> 注：远程 `statements[1]` 末行为 `COMMIT;`、**无尾随换行**；文件同样以 `COMMIT;` 结尾、无尾随换行，故哈希完全吻合。

---

## 4. 对齐后续 baseline 流程的意义

- 该文件 version（`20260801142033`）现与远程 `schema_migrations` 追踪版本一致 → `supabase db push` 将把它识别为**已应用**而跳过（不再因"远程孤儿无本地文件"拒绝推送）。
- 该加固现已进入版本控制（待后续 `git add` + commit，本任务不执行）→ 满足 CR0107-04A 风险 R3 的修复（避免 `db reset`/重建丢失此加固）。
- 与 CR0107-04D-A 已验证一致的 4 个 drift + 本文件，构成消除全部 5 个远程孤儿 version 的源对齐基础。

---

## 5. 约束遵守确认

| 约束 | 遵守 |
|---|---|
| 不 db push | ✅ |
| 不 migration repair | ✅ |
| 不 git mv / rename | ✅ |
| 不 commit | ✅ |
| 不 push | ✅ |
| 不修改 SQL 逻辑 / 不优化 / 不格式化 | ✅ 原文照搬 |
| 不写库 | ✅ 仅只读 `SELECT` 取源 + 本地建文件 |

---

**状态：WAITING CEO REVIEW —— 源文件已恢复并逐字节校验通过，待授权后进入 baseline 流程（git add/commit → 4 drift 改名 → repair/ dry-run → db push）。**
