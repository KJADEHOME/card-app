# CR-0106-B Migration Hygiene Report

- 任务：TASK-CR-0106-B
- 日期：2026-07-31（Asia/Shanghai）
- 范围：仅目录治理，不修改 SQL 内容
- 状态：COMPLETE / NOT DEPLOYED / WAITING CEO REVIEW

## 1. 原目录问题

supabase/migrations 原本同时包含：

- 正式 forward migration；
- 2 个 rollback SQL；
- 2 个检查 SQL；
- 3 个 test SQL；
- 1 个数据 cleanup SQL；
- 1 个手工字段修复 SQL；
- 1 个 preflight backup 文档；
- 1 个 migration registry 文档。

风险：

- rollback 可能被 migration runner 当作 forward migration 执行；
- 0048 rollback 会恢复脆弱的 profiles 全表读取；
- test_simulate_payment_flow 会创建 SECURITY DEFINER 测试函数、绕过支付/escrow授权并写真实表；
- cleanup_test_payment_data 会 DELETE 财务和订单测试数据；
- check/test/文档污染 migration history 和部署审计。

## 2. 移动策略

- rollback SQL → supabase/rollbacks/
- test/check/cleanup/manual/preflight/registry → supabase/tests/
- 不删除任何历史文件。
- 不修改被移动文件内容。
- 每个文件在移动前后计算 SHA256，并要求完全一致。
- 所有 11 个原文件均为 Git tracked；审核后 Git 可按相同内容识别移动历史。

## 3. 移动清单与 SHA256

| 原路径 | 新路径 | SHA256 |
|---|---|---|
| supabase/migrations/0044_financial_fk_safety_rollback.sql | supabase/rollbacks/0044_financial_fk_safety_rollback.sql | D931CA29B367434A94C456A61AE0ADE71666B81A6962DEB26067C263A4F29E83 |
| supabase/migrations/0048_profiles_rls_security_fix_rollback.sql | supabase/rollbacks/0048_profiles_rls_security_fix_rollback.sql | 6A6283F0FF7CD20C77BBEEF88340875ADBA25D788B75932E5F7B1859A224289B |
| supabase/migrations/check_0035_critical.sql | supabase/tests/check_0035_critical.sql | 5FC3673D73FD0E6194A46ABBBF3DA570243FFC6D6282067C440A391F97D922C2 |
| supabase/migrations/check_0035_status.sql | supabase/tests/check_0035_status.sql | C8E2D7F7CB0501B017084ACEC9977201C3CE84A461BAF854A937164AB9019BB2 |
| supabase/migrations/cleanup_test_payment_data.sql | supabase/tests/cleanup_test_payment_data.sql | DDAFE39DF25A29FDD478BD71A828487249536E76F854000C60C31594229C39FF |
| supabase/migrations/fix_0035_field_mismatch.sql | supabase/tests/fix_0035_field_mismatch.sql | 740D61123F738AC7728CDDB9E357B4D35B83CC3C89B3728DA21FD63DC043F42E |
| supabase/migrations/test_0038_sh003c_phase1.sql | supabase/tests/test_0038_sh003c_phase1.sql | EB07DAB71B977F246D0F75A2DBDC9C9DBCEC7F1779F7CF9C0CA191AADC626D5F |
| supabase/migrations/test_0044_financial_fk_safety.sql | supabase/tests/test_0044_financial_fk_safety.sql | 2D7DE9733343749711C843322CF067774C35343052A8F1C41A78CA12CD133E9C |
| supabase/migrations/test_simulate_payment_flow.sql | supabase/tests/test_simulate_payment_flow.sql | 4EA6C5CCA9D6CCF5ED254B6AD6072CB122536BC6D43FEAE0A4E7C43932309626 |
| supabase/migrations/0038_preflight_backup.md | supabase/tests/0038_preflight_backup.md | 81AF732068BC40CD404598E112FDA4E633B2240024108AE60A2A1C3266B7B0D7 |
| supabase/migrations/MIGRATION_REGISTRY.md | supabase/tests/MIGRATION_REGISTRY.md | D293337375F38677521E877651A8D1B4F7E6798B981E534BB2F1AB8393CD12C9 |

结果：11/11 移动前后 SHA256 一致。

## 4. 最终目录结构

supabase/migrations/

- 62 个文件；
- 全部为 .sql；
- 全部匹配四位数字前缀；
- 无 rollback；
- 无 test；
- 无 cleanup；
- 无 check；
- 无临时验证脚本；
- 无 Markdown 文档。

supabase/rollbacks/

- 0044、0048 rollback 已归档；
- 原有 0051–0061 rollback 保留。

supabase/tests/

- 0035 check/status；
- cleanup/manual fix；
- 0038、0044 和 payment flow 测试；
- preflight backup 和 registry 历史文档。

## 5. 验证

MIGRATION_FILE_COUNT=62

MIGRATION_HYGIENE_BAD_COUNT=0

PASS — migrations 目录仅包含正式编号 SQL migration。

PASS — 所有历史文件保留。

PASS — 移动内容 SHA256 不变。

PASS — 未修改任何 migration/RPC/数据库逻辑。

## 6. 保留问题

本任务未重命名或重排正式 migration：

- 0034 仍有四个同号文件；
- 0046、0047 仍为空号；
- 0051–0061 的远程部署状态仍为 NOT VERIFIED。

这些问题需要结合远程 migration history 单独决策，不能在未知部署状态下直接改名。

## 7. 限制

- 未部署。
- 未执行 SQL。
- 未生成 migration。
- 未修改业务代码或 RPC。
- 未 commit。
- 未 push。

最终状态：MIGRATION HYGIENE COMPLETE / WAITING CEO REVIEW