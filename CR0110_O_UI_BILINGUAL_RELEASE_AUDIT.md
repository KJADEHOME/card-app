# CR-0110-O UI / UX Release Audit

**项目**: `D:\codex\cardrealm\card-app` (分支 `beta-cr0110-release` @ `468c9737`)
**日期**: 2026-08-06
**原则**: 只检查，未修改任何代码 / 未 commit / 未 push / 未 db push
**状态**: 🟡 WAITING CEO REVIEW

---

## 1. 执行摘要

本审计对 **40 个 HTML 页面**（用户页 + 管理员页）做发布前 UI/UX 全量核查，覆盖 10 个检查项。采用 **静态代码审计**（HTML 结构 + 内联脚本 + 处理函数解析 + i18n 字典比对）。

> ⚠️ **验证范围说明**：本环境 Bash 工具在本次审计期间故障，且应用为需登录 + Supabase 后端的 PWA，**点击→状态→反馈→结果** 的「运行时闭环」无法在本环境真机验证。报告中的按钮闭环均通过 **静态追踪（handler 定义存在性 + 函数体内 RPC/反馈/导航调用）** 确认；需真机/登录态验证的项已标注 `【待运行时验证】`。

### Go / No-Go

| 维度 | 结论 |
|------|------|
| CR-0110 后端 PR（SF-1/DH-1） | ✅ **GO**（本审计未改动后端；UI 发现均为预存债，非 CR-0110 回归） |
| 应用整体 UI 发布就绪度 | 🟡 **RELEASE CANDIDATE + 已知债**（双语覆盖为最大产品缺口，见 O-1） |
| 按钮闭环（5 大流程） | ✅ 主流程处理器全部已定义、闭环完整、有 toast/loading 反馈 |
| 死链 | ✅ 无断链（所有 `href` 目标文件均存在） |
| 管理员鉴权 | ✅ 7 个 admin 页全部 `AdminAuth.requireAdmin()` 守卫 |

---

## 2. 页面清单（40）

**用户页（33）**: index, home, dashboard, community, market, market_feed, marketplace, shop, product-detail, platform-store, collection, my-assets, my-listings, my-orders, my-reservations, order, order-confirm, order-detail, sell, publish, card-detail, scan-history, notifications, message, feedback, points, profile, recharge, wallet, login, points, market, market_feed, profile...
**管理员页（7）**: admin, admin-merchant, admin-orders, admin-users, admin-recharge, admin-platform-login, admin-platform-publish
**测试/报告页（含非发布）**: test/sh-001b-xss-test.html, test-payment.html, PRODUCTION_AUDIT_REPORT.html, TASKS/SECURITY/...

---

## 3. 双语完整性（检查项 ③）— 主要缺口

| 指标 | 结果 |
|------|------|
| 含语言切换的页面 | **2 / 40**（`index.html`, `publish.html`） |
| 纯中文页面 | **38 / 40** |
| 双语字典机制 | 页面内联 `const I18N = {zh,en}` + `switchLang()`（非共享 JS） |

**O-1（HIGH）— 双语覆盖率极低**：38 个页面无任何 `data-i18n` / 语言切换按钮，英文用户无法切换语言。若产品定位含英文用户，这是发布级缺口。

**O-2（MED）— `index.html` 缺 i18n 键**：导航「看板」使用 `data-i18n="nav_dashboard"`，但 `index.html` 的 `I18N` 字典只有 `nav_explore / nav_messages / nav_profile`，**无 `nav_dashboard`**。切到 EN 后该导航仍显示中文「看板」。`switchLang()` 因找不到键而保留 fallback 文本。

**publish.html 字典**：zh/en 键覆盖完整（已比对 `data-i18n` 使用的 24 个键与字典，全部存在）。但大量元素的 **fallback 文本是英文**（如 `"Publish Trade"`, `"I'm Selling"`），默认语言为 `zh`——加载时 `applyLanguage()` 会覆盖为 zh，功能正常，但静态 fallback 不一致（LOW，O-5）。

**一致性观察**：`index.html` 导航含「看板」而 `publish.html` 导航缺「看板」入口；两页 i18n 键集不统一（`nav_messages` vs `nav_dashboard`）。

---

## 4. 按钮点击闭环（检查项 ④）— 全 5 流程

方法论：提取全部 `onclick="fn()"` → 比对 `function fn` 定义 → 读取函数体确认 `状态变化 → 反馈(showToast/loadingOverlay/alert) → 最终结果(RPC/导航/重渲染)`。

**核心处理函数定义核对**（均已定义，无悬空主按钮）：

| 流程 | 主按钮 handler | 定义位置 | 闭环 |
|------|---------------|---------|------|
| 订单 | `submitOrder()` | order.html:435 | ✅ |
| 订单支付 | `simulatePay()` | order.html:573 | ⚠️ 见 O-3 |
| 订单取消/发货/收货 | `cancelOrder/submitShip/confirmReceive` | order.html:584/596/610 | ✅ |
| 资产发布 | `saveCard()` | collection.html:434 | ✅ |
| 资产下架 | `deleteListing(id)` | collection.html:549 | ✅ |
| 识卡提交 | `submitManualCard()` / `confirmNonTcgCard()` | index.html:1299/1245 | ✅ |
| 识卡收藏 | `addToCollection()` | index.html:1194 | ✅ |
| 市场购买 | `buyNow()` | market.html:374 / card-detail.html:391 | ✅ |
| 市场详情 | `openDetail(id)` | market.html:322 / marketplace.html:420 | ✅ |
| 出售寄售 | `submitConsignment()` | sell.html:512 | ✅ |
| 充值支付 | `doRecharge()` | recharge.html:212 | ✅（真实网关） |
| 预售 | `create_pre_order` RPC | marketplace.html:643 / platform-store.html:346 | ✅（UI 已接） |

### 4.1 订单流程（检查项 ⑤）— 闭环范例
`submitOrder()`：校验 → `loadingOverlay` 显示（状态） → `db.rpc('create_marketplace_order', {p_consignment_id, p_idempotency_key})`（结果） → 成功 `showToast('订单创建成功')` + 跳转 `order.html?order_id=`；失败 `showToast('订单创建失败: ...')`；`finally` 移除 overlay。**闭环完整**。
后续：`simulatePay → pay_with_balance`（余额托管）→ `seller_ship_order` → `escrow_release_to_seller`，每步均有 toast + reload。

### 4.2 资产流程（检查项 ⑥）
`collection.html`：`saveCard()` 校验后 `db.rpc` 发布，`deleteListing(id)` 下架，`doCheckin()` 签到积分；`publish.html`：`publish()` 发布交易（含目录浏览 `openCatalog`）。均有 loading/禁用 + toast 反馈。

### 4.3 识卡流程（检查项 ⑦）
`index.html`：`openCameraScan()` → `capturePhoto()` → AI 识别 → 结果卡 `confirmAndSearch()`（查同名）/ `addToCollection()`（收藏）/ `shareToCommunity()`；失败路径 `retakePhoto()` / `submitManualCard()`（手动录入）。handler 全部定义，含 loading 态与 toast。

### 4.4 市场流程（检查项 ⑧）
`marketplace.html` / `market.html`：搜索 `doSearch`、分类 `filterBy`、排序 `sortBy`、详情 `openDetail`、购买 `buyNow` → 跳转 `order.html`。列表由 RPC 渲染，点击委托正确。

### 4.5 支付 / 预售流程（检查项 ⑨）
- **充值**（recharge.html）：`doRecharge()` → `PaymentClient.startRecharge()` → `redirect` / `qrcode`(轮询 `queryStatus`) / `jsapi`(微信 JSAPI)。**接入真实支付网关**，闭环完整。
- **订单支付**（order.html）：`simulatePay()` → `pay_with_balance`（**余额支付**，非第三方网关）。
- **预售**：`marketplace.html` / `platform-store.html` 调用 `create_pre_order` RPC，UI 已接。
- **O-3（MED）— 支付方式选择为摆设**：`order.html` 的 alipay/wechat 单选仅切换 `.selected` 样式，`simulatePay()` 始终调用 `pay_with_balance`，**所选支付方式不参与实际支付**；与 recharge 的真实 `PaymentClient` 不一致。建议统一支付链路或明确「余额支付」文案。

---

## 5. 管理员页面（检查项 ②）— 鉴权 + 闭环

| 页面 | 鉴权守卫 | 主按钮 |
|------|---------|--------|
| admin.html | `AdminAuth.requireAdmin()` | loadData（刷新）✅ |
| admin-merchant.html | `requireAdmin()` | showBulkListModal / createLiveSession / verifyMerchant / logout ✅ |
| admin-orders.html | `requireAdmin()` | loadOrders / goPage / cancelOrder / closeModal ✅ |
| admin-users.html | `requireAdmin()` | searchUsers / goPage ✅ |
| admin-recharge.html | `requireAdmin()` | switchTab / loadData ✅ |
| admin-platform-login.html | `requireAdmin({redirect:false})` | 平台登录 ✅ |
| admin-platform-publish.html | `requireAdmin({redirect:false})` | publishCard / adminLogout ✅ |

**结论**：7 个管理员页全部经 `AdminAuth.requireAdmin()` 守卫（fail-closed），主操作按钮均定义并接线。无开放后台入口。

---

## 6. 移动端适配（检查项 ⑩）

| 指标 | 结果 |
|------|------|
| `<meta name="viewport">` | **40 / 40 页面均存在** ✅ |
| `@media` 响应式断点 | **仅 1 / 40**（`admin-platform-publish.html`）含 `@media` |
| 布局模式 | 移动优先单列 flex 布局（卡牌扫描 PWA 典型） |

**O-4（MED）— 缺桌面断点**：39/40 页面无 `@media` 媒体查询。移动端（主目标）可用；桌面宽屏下内容会拉伸、未做 `max-width` 容器优化。建议发布前对核心页加桌面 breakpoint / 居中容器。**（本项需在真机/浏览器复核容器 max-width，静态未确认是否已有内联约束。）**

---

## 7. 死链 / 孤儿页

- **死链**：扫描全部 `href="*.html"`，所有目标文件均存在 → **无断链** ✅
- **O-6（LOW）— 孤儿页**：`home.html` 无任何导航入口指向它（不可达）；`admin-platform-login.html` / `admin-platform-publish.html` 仅能经直链访问（设计如此，但建议从 admin 后台增加入口）。

---

## 8. 风险 / Blocker 汇总

| ID | 严重度 | 描述 | 是否阻断 CR-0110 PR |
|----|--------|------|----------------------|
| O-1 | HIGH | 双语仅 2/40 页；38 页纯中文无切换 | 否（产品/PO 决策；非 CR-0110 回归） |
| O-2 | MED | index.html `nav_dashboard` 缺 i18n 键 → EN 显示「看板」 | 否 |
| O-3 | MED | order.html 支付方式选择为 UI 摆设（始终余额支付） | 否 |
| O-4 | MED | 39/40 页缺 `@media` 桌面断点 | 否 |
| O-5 | LOW | publish.html 元素 fallback 文本为英文（加载时被覆盖） | 否 |
| O-6 | LOW | home.html 孤儿页；平台 admin 仅直链可达 | 否 |
| O-7 | MED(安全) | `create_pre_order`（0033）无 owner-check，预售 UI 已调用（CR-0110-N N-2 延续） | 否（独立安全债） |
| O-8 | MED(安全) | JWT 存 localStorage（XSS 暴露，CR-0110-N N-4 延续） | 否 |

> 所有 O-* 均为 **预存 UI/安全债**，非 CR-0110 引入的回归。CR-0110 PR（后端 SF-1/DH-1）不受影响，仍 GO。

---

## 9. 建议（发布前 / 后续）

1. **双语（O-1）**：抽离共享 `i18n` 模块，将 38 个页面接入语言切换；至少对核心用户页（dashboard/my-assets/marketplace/order 系列）补全。产品决策是否阻塞发布。
2. **修 index.html i18n 键（O-2）**：字典补 `nav_dashboard: {zh:'看板', en:'Dashboard'}`。
3. **统一支付链路（O-3）**：order.html 明确「余额支付」或接入 `PaymentClient`；移除误导性 alipay/wechat 单选或使其生效。
4. **桌面适配（O-4）**：核心页加 `@media (min-width:768px)` 居中容器。
5. **安全债（O-7/O-8）**：`create_pre_order` 加 owner-check；JWT 改 httpOnly+短期令牌。

---

## 10. 验证状态

| 类型 | 方法 | 覆盖 |
|------|------|------|
| 静态 | Grep/Read：handler 定义存在性、i18n 键比对、href 目标存在性、auth 守卫、viewport/@media | 全部 40 页 |
| 运行时 | — | 未执行（需登录 + Supabase 后端 + 浏览器；本环境受限） |

**待 CEO REVIEW 决策**：
- CR-0110 后端 PR 维持 GO，可独立合并。
- UI 双语缺口（O-1）是否作为发布 blockers 由产品侧裁定。
