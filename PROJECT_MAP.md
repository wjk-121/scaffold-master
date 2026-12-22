# 通用后台管理脚手架项目地图

> 2026-12-21 更新。新增等待、导出进度和重试路径。历史核对结果保留在变更记录。新增认证路径已做编译、隔离测试和浏览器模拟检查，真实库与手机推送待联调。

## 一、项目总览

| 端 | 路径 | 技术栈 | 本地入口 | 来源 |
| --- | --- | --- | --- | --- |
| 后端 | `scaffold-system` | Java 17+、Spring Boot 3.5、MyBatis、MySQL、Redis、JWT | `18081`，接口前缀 `/api` | 已确认 |
| 管理后台 | `scaffold-vue` | Vue 3、TypeScript、Vite、Vue Router、GSAP、Floating UI，自有组件 | `5173`，开发代理 `/api` | 已确认 |

- Maven 模块：`scaffold-common`、`scaffold-framework`、`scaffold-system`、`scaffold-generator`、`scaffold-admin`。
- 包名前缀：`com.scaffold`；启动类：`scaffold-system/scaffold-admin/src/main/java/com/scaffold/admin/ScaffoldAdminApplication.java`。
- 配置：`scaffold-system/scaffold-admin/src/main/resources/application.yml`、`application-dev.yml`；前端代理：`scaffold-vue/vite.config.ts`。
- 数据库初始化依次使用 `scaffold-system/sql/V1__init_schema.sql`、`V2__system_defaults.sql`、`V3__access.sql`、`V4__auth_factor.sql`。开发工具为 `scaffold-admin/src/main/java/com/scaffold/admin/util/DbInit.java`。
- 本机 Redis 由 `启动.bat` → `scripts/redis.ps1` → `config/redis.local.conf` 启动。默认回环端口 16379，运行文件在 `runtime/redis`。指定外部 Redis 连接变量时跳过本机托管。
- 入口规范：`README.md`、`AGENTS.md`、`DESIGN.md`；建筑与工作流已移除。

## 二、业务术语词典

| 业务说法 | 代码 / 表 | 字段及中文含义 | 来源 |
| --- | --- | --- | --- |
| 后台账号 | `AuthUserRow`、`sys_user` | `username` 登录账号；`nickname` 姓名；`status` 启用状态；`deleted` 删除标记 | 已确认 |
| 角色 | `sys_role`、`sys_user_role` | `role_code` 角色编码；`builtin` 内置标记；`data_scope` 数据范围 | 已确认 |
| 菜单 / 按钮 | `MenuRow`、`sys_menu`、`sys_role_menu` | `menu_type` 为 `dir` 目录 / `menu` 页面 / `btn` 操作；`permission` 权限码 | 已确认 |
| 组织与岗位 | `sys_dept`、`sys_post`、`sys_user_post` | `parent_id` 上级部门；`ancestors` 上级链；`post_code` 岗位编码 | 已确认 |
| 字典 | `sys_dict_type`、`sys_dict_data` | `dict_type` 字典类型；`dict_label` 显示名称；`dict_value` 存储值 | 已确认 |
| 参数 | `sys_config` | `config_key` 参数键；`config_value` 参数值；`builtin` 内置标记 | 已确认 |
| 登录 / 操作审计 | `sys_login_log`、`sys_oper_log` | `login_time` 登录事件时间；`oper_time` 操作时间；`request_params` 脱敏参数 | 已确认 |
| 生成配置 | `gen_table`、`gen_table_column` | `table_name` 表名；`java_field` 属性名；`synced` 配置确认标记 | 已确认 |
| 审计字段 | 业务表公共列 | `create_by` 创建人；`update_by` 更新人；`create_time` 创建时间；`update_time` 更新时间 | 已确认 |

## 三、模块文件地图

下列后端业务路径均相对于 `scaffold-system`，前端路径均相对于 `scaffold-vue/src`。

| 后端模块                           | Controller                                                   | Service                                                      | Mapper / 表                                                  | 来源   |
| ---------------------------------- | ------------------------------------------------------------ | ------------------------------------------------------------ | ------------------------------------------------------------ | ------ |
| 认证与路由                         | `scaffold-system/src/main/java/com/scaffold/system/controller/AuthController.java` | 同包域 `service/AuthService.java`、`SystemPermissionResolver.java` | `mapper/AuthMapper.java`；用户、角色、菜单及关联表、登录日志 | 已确认 |
| 用户、角色、组织、菜单、字典、参数 | `scaffold-system/src/main/java/com/scaffold/system/controller/SystemManagementController.java` | `service/SystemManagementService.java`                       | `mapper/SystemManagementMapper.java`；各 `sys_*` 管理表      | 已确认 |
| 工作台                             | `scaffold-system/src/main/java/com/scaffold/system/controller/DashboardController.java` | `service/DashboardService.java`                              | `mapper/DashboardMapper.java`；用户、角色、两类日志          | 已确认 |
| 日志查询、导出与清理               | `scaffold-system/src/main/java/com/scaffold/system/controller/MonitorController.java` | `service/SystemManagementService.java`                       | `mapper/SystemManagementMapper.java`；两类日志               | 已确认 |
| 日志统计与当日泳道                 | 同上                                                         | `service/MonitorStatsService.java`                           | `mapper/MonitorStatsMapper.java`；两类日志（只读）           | 已确认 |
| 代码生成                           | `scaffold-generator/src/main/java/com/scaffold/generator/controller/GeneratorController.java` | `service/GeneratorService.java`                              | `mapper/GeneratorMapper.java`；`information_schema`、两张生成配置表 | 已确认 |
| 健康检查                           | `scaffold-admin/src/main/java/com/scaffold/admin/controller/HealthController.java` | 无独立业务服务                                               | 无数据库写入                                                 | 已确认 |

| 前端功能 | 路由 | 页面文件 | API 文件 / 后端模块 | 来源 |
| --- | --- | --- | --- | --- |
| 登录（全幅画布、神经网络背景、时钟、服务健康） | `/login` | `views/Login.vue` + `components/NeuralNet.vue` | `api/auth.ts`、`portal.ts` 的 `health`；认证 | 已确认 |
| 工作台（主次布局 + 会话首次开场 + 模块网络卡） | `/dashboard` | `views/Dashboard.vue` | `api/portal.ts`；工作台；有日志权限时加载当日泳道 | 已确认 |
| 用户（列表 / 看板） | `/system/user` | `views/system/Users.vue` | `api/system.ts`；系统管理 | 已确认 |
| 角色（列表 / 权限矩阵 / 溯源·图谱舞台） | `/system/role` | `views/system/Roles.vue` + `components/business/PermissionTrace.vue` | 同上 + `permissions/graph` | 已确认 |
| 菜单（表格 / 导航星系·图谱舞台 + 侧栏预览） | `/system/menu` | `views/system/Menus.vue` + `components/business/MenuStarMap.vue` | 同上 | 已确认 |
| 部门（组织画布 / 表格，选中路径脉冲） | `/system/dept` | `views/system/Depts.vue` | 同上 | 已确认 |
| 岗位（列表 / 阶梯·图谱舞台） | `/system/post` | `views/system/Posts.vue` + `components/business/PostLadder.vue` | 同上；阶梯成员经 `users?postId=` | 已确认 |
| 字典（表格 / 样本册） | `/system/dict` | `views/system/Dict.vue` + `components/business/DictSwatchbook.vue` | 同上 | 已确认 |
| 参数（设置面板 / 表格） | `/system/config` | `views/system/Configs.vue` | 同上 | 已确认 |
| 操作日志（横带：概览 / 趋势或泳道 / 明细，抽屉级联） | `/monitor/oper-log` | `views/monitor/OperLog.vue` | `api/system.ts`；日志与统计 | 已确认 |
| 登录日志（横带：概览 / 趋势或热力 / 异常 / 明细） | `/monitor/login-log` | `views/monitor/LoginLog.vue` | 同上 + `login-logs/heatmap` | 已确认 |
| 代码生成（三步流水线抽屉） | `/tool/generator` | `views/tool/Generator.vue` + `components/business/GeneratorPipeline.vue` | `api/portal.ts`；生成器 | 已确认 |
| 无菜单 / 无匹配页面 | `/no-access` / 通配路径 | `views/NoAccess.vue`、`views/NotFound.vue` | 路由与会话状态 | 已确认 |

| 公共能力 | 文件入口 | 用途 |
| --- | --- | --- |
| 列表模板与数据状态 | `components/business/ListPage.vue`、`composables/list.ts` | 查询、重置、分页、导出、勾选、底部批量浮条及树列表；`altView` + `#alt` 换成画布 / 看板 / 矩阵 |
| 等待与恢复 | `composables/task.ts`、`components/ui/TaskStatus.vue`、`ContentSkeleton.vue`、`ProgressBar.vue`、`utils/progress.ts` | `useTask` 管理等待、停止、重试与上次成功时间。`useResource` 按查询对象管理数据。表格、图表和弹窗按区域显示结果 |
| 版式组件 | `components/business/OrgCanvas.vue`、`BoardView.vue`、`PermissionMatrix.vue`、`PostLadder.vue`、`PermissionTrace.vue`、`MenuStarMap.vue`、`DictSwatchbook.vue`、`GeneratorPipeline.vue`、`composables/view.ts` | 组织画布、看板分列（拖拽 + 键盘移动）、角色权限矩阵、岗位阶梯、权限溯源（三层下钻）、导航星系（三层下钻）、字典样本册、生成流水线、按页面记忆视图 |
| 图谱与问答 | `components/charts/RelationGraph.vue`、`composables/neural.ts`、`components/business/InsightPanel.vue`、`AskDock.vue`、`composables/ask.ts`、`composables/viewport.ts`、`components/NeuralNet.vue` | 通用关系图（弹簧布局变形、脉冲、扇形触须；`variant="stage"` 为珍珠玻璃图谱舞台）、舞台 Canvas 绘制件（珍珠球、玻璃刻度表盘、连线与脉冲、背景网络、轨道、台阶光柱）、分析栏、问答坞、本地规则问答引擎、共享视口平移缩放、登录神经网络背景 |
| 仪器化组件 | `components/ui/Metric.vue`、`Odometer.vue`、`SectionLabel.vue`、`SpecPlate.vue`、`DeltaPill.vue`、`Ruler.vue`、`HoverCard.vue` | 显示级读数、逐位滚动、编号眉标、规格铭牌、环比、刻度尺、悬停名片 |
| 补充信息 | `directives/hint.ts`、`components/ui/HintHost.vue`、`composables/inspection.ts`、`utils/inspection.ts` | 按钮说明、按需展开长文字和名片。与图表共用关闭逻辑，浮层跟随弹窗层级并避开屏幕边缘 |
| 图表 | `components/charts/TrendChart.vue`、`BarChart.vue`、`ChartReadout.vue`、`HeatGrid.vue`、`TickRing.vue`、`Swimlane.vue`、`composables/chartCursor.ts` | 折线与柱状图共用键盘操作和读数。热力格支持方向键，时间轴保留点击筛选和长按说明。工作台数据权限使用页内占比条 |
| 表单与引用选项 | `components/business/FormDialog.vue`、`DictSelect.vue`、`DeptTree.vue`、`DeptSelect.vue`、`UserSelect.vue` | 统一表单、字典、部门、用户选择 |
| 权限 | `components/business/PermissionButton.vue`、`directives/permission.ts` | 以当前用户权限控制操作显示 |
| 外壳 | `components/layout/AppShell.vue`、`Sidebar.vue`、`Topbar.vue`、`CommandPalette.vue` | 导航、移动侧栏、滚动凝结顶栏、命令面板（最近访问 / 页面 / 用户 / 动作）与账号操作 |
| 请求与会话 | `api/http.ts`、`api/session.ts`、`composables/auth.ts`、`router/index.ts` | 响应解包、存储、401 处理、动态路由与会话清理 |
| 外观与动效 | `composables/appearance.ts`、`motion.ts`、`focus.ts` | 主题、密度、GSAP、浮层层级与焦点 |
| 样式 | `styles/tokens.css`、`base.css`、`materials.css`、`components.css`、`instruments.css`、`layout.css`、`pages.css` | 顺序加载的七层样式 |

## 四、场景剧本

**品牌文案**　`src/data/index.ts` 的 `APP` → `vite.config.ts` 填充初始 HTML 标题 → `router/index.ts` 补充当前页面名。登录展示区与侧栏分别读取 `Login.vue` 和 `Sidebar.vue` 中使用的同一份配置。

**键盘与浮层**　`Modal.vue`、`Drawer.vue`、`CommandPalette.vue` → `composables/focus.ts` 管理焦点、层级和关闭顺序。`Select.vue` 和 `Topbar.vue` → `composables/anchoredMenu.ts` → `@floating-ui/dom` 处理定位和监听释放。菜单按键由各控件处理，动画沿用 `motion.ts`。

**命令搜索**　`AppShell.vue` 快捷键或顶栏 → `CommandPalette.vue` → `favorites.ts` 的可见菜单、收藏及最近访问。最近访问用 `scaffold.recent.<账号编号>`，只保存路径。用户查询复用 `systemApi.users.list`，问答调用 `ask.ts`。切换关键词、关闭和卸载时让旧结果失效。

**交互题**　`Login.vue` → `composables/access.ts` → `HumanChallenge.vue` → `authApi.challenge` → `AuthController` → `CaptchaService` 与 `PictureChallenge`。题面字段包括 `id` 题号、`mode` 题型、`prompt` 提示、`image` 图片与 `piece` 拼图片。题目在 Redis 保留 120 秒且核对一次。通过结果与 `username` 登录标识、`purpose` 操作用途绑定，90 秒内只用一次，分别由密码登录或 Bark 发码入口消费。字符码仍走原接口。

**验证器设置**　`PersonalCenter.vue` → `FactorSettings.vue` → `FactorController` → `FactorService` → `FactorMapper`。绑定分为核对当前密码、核对动态码、确认已保存恢复码。设置草稿按账号与当前登录隔离，每一步保留 5 分钟，取消后清理。状态字段为 `installed` 表就绪、`configured` 密钥就绪、`bound` 本人已绑定、`remaining` 可用恢复码数。绑定阶段的 `qr` 二维码、`secret` 手工密钥和恢复码仅在对应步骤显示。

**登录二次验证**　密码、Bark → `AuthService.signIn`。未绑定用户按原流程登录，已绑定用户先收到 `factorTicket`（2 分钟临时申请编号），没有可用登录凭证。前端 `FactorPrompt.vue` 核对六位动态码或单枚恢复码 → `FactorService.complete` 复查账号、绑定版本及使用状态 → `finishLogin` 签发正式登录。退出第二步后前端丢弃申请，未使用的申请自动过期。

**验证器存储**　V4 新增 `sys_auth_factor`（账号验证器绑定）。`user_id` 账号编号为主键，`revision` 是本次绑定编号，`sealed_secret` 是加密后的密钥，`recovery_hashes` 是未使用恢复码的摘要，`last_step` 是最近已接受的动态码时段。保留创建人、更新人、创建时间和更新时间。绑定资料不进入用户列表或导出。

**个人中心**　顶栏 `Topbar.vue` 或命令搜索 `CommandPalette.vue` → `AppShell.vue` → `PersonalCenter.vue` → `authApi.profile` → `ProfileController`。资料读取和显示名称修改由 `ProfileService` 根据当前登录人查 `AuthMapper`。只写本人 `nickname`（显示名称）及更新人、更新时间。账号编号取 `/auth/me` 的 `userId`，旧数据兼容 `id`，资料页用字符串 `number` 复制完整编号。

**头像与偏好**　`AvatarEditor.vue` 本机裁图 → 服务端验证尺寸并重新编码 → `scaffold:profile:<账号编号>`（个人设置）→ 顶栏及 `Avatar.vue`。同一个 Redis 散列还存 `popup`（自动弹窗）、`banners`（横幅）、`moving`（滚动）、`badge`（未读角标）。`NoticeCenter.vue` 首次读取资料后再判断是否自动弹窗。收藏由 `composables/favorites.ts` 从本机读取，按当前授权菜单过滤。

**登录设备**　密码和 Bark 登录共用 `AuthService.signIn` → `JwtService.issue` → `TokenStore.register`。查询和退出操作按当前登录身份限定范围。`id` 为一次登录的编号，`label` 为浏览器及平台，`signedInAt` 为登录毫秒时间，`current` 表示当前登录。退出其他登录后该登录的下一次请求失效，不影响当前登录或 Bark 设备。

**公告发布与撤回**　参数配置 `Configs.vue` → 原有 `systemApi.configs` → 参数增改删接口。沿用 `system:config:add`（发布）、`system:config:edit`（修改）、`system:config:remove`（撤回）及操作日志。保留键名格式 `notice.public.<方式>.<13位时间编号>`，仅非内置且严格符合格式的行对全体登录账号公开。方式为 `static`（静态）、`scroll`（滚动）、`popup`（弹窗）。`config_name` 为标题，`config_value` 为正文，`update_time` 为更新时间。发布后展示方式固定，撤回会删除该行。

**阅读公告**　`AppShell.vue` → `Topbar.vue` 铃铛与 `NoticeCenter.vue` → `NoticeBanner.vue`、公共抽屉与弹窗 → `portalApi.notices` → `NoticeController` → `NoticeService` → `NoticeMapper` 只读查询。登录后、打开中心、切回窗口及本机修改公告后刷新。接口只接受当前会话，不接收用户编号。响应字段为 `id`（公告编号）、`version`（版本）、`mode`（展示方式）、`title`（标题）、`body`（正文）、`updated`（更新时间）、`read`（本人是否已读）。

**确认阅读**　按登录账号编号使用 Redis 散列 `scaffold:notice:read:<账号编号>`，公告编号对应最近确认的内容版本。确认时只提交 `version`（用户看到的版本），服务端重查后才记录。撤回后不再查询该公告的阅读记录。读取端不定时轮询。已读跨设备共享，保留时间取决于 Redis 数据保留策略，清空 Redis 会丢失已读状态。

**分级确认**　业务页调用 `composables/confirm.ts` 的 `confirm` → `components/ui/ConfirmHost.vue` → `Modal.vue`。原有 `danger`（危险操作标记）继续有效。`level` 指定确认等级，`targets` 固定影响对象，`phrase` 指定需要输入的核对文字。只有最终确认返回真值才执行原接口。路由切换和会话清理取消待确认操作。

**修改核对**　`utils/review.ts` 的 `changesOf` 过滤未变字段并隐藏敏感值，`permissionChanges` 对比菜单授权。用户编辑、角色编辑、权限抽屉、权限矩阵、参数配置面板和表单在原保存逻辑之前核对变化。`reviewSelection` 核对用户批量操作对象，`removeReviewed` 统一岗位与两类日志的删除反馈。

**本地撤销**　`ListPage.vue` 的取消选择和 `Configs.vue` 的放弃草稿 → `composables/toast.ts` 中的 `useUndo` → `ToastHost.vue`。只保留当前有效操作，依赖项发生变化或组件卸载时清除入口。不会对已写入数据库的内容自动补发请求。

**页面与局部等待**　`router/index.ts` 跟踪正在打开的页面 → `App.vue` 显示顶部进度条。导航完成、失败或取消时收起。各区域再由 `useTask` 或 `useResource` 单独计时。流动条复用 `composables/motion.ts` 中的动画循环。

**列表重试**　`ListPage` → `useListPage` / `useTreeListPage` 固定本次条件 → `api/system.ts` 或 `api/portal.ts` → `api/http.ts`。可选参数 `signal` 是浏览器的停止信号，不进查询字段。共用表格数据的画布沿用列表状态，独立查询的视图通过 `altTask` 传入自己的等待状态。字典抽屉、生成器候选表和代码预览也按各自的请求恢复。

**列表导出**　导出按钮 → `list.exportData` → 各模块原有导出接口 → `httpClient.download` 逐块接收文件 → `downloadBlob` 交给浏览器保存。`onProgress` 是接收进度回调，`received` 是已接收字节数，`total` 是可信的文件总字节数。停止接收或文件不完整时不会交付残缺文件。后端接口和数据库结构未调整。

**首次进入**　`Login.vue` → `composables/access.ts` → `AccessController` → `InstallationService` → `InstallationMapper`。安装记录与唯一管理员由 `sys_installation` 维护，普通用户接口禁止修改。预览入口不调用后端。

**手机登录与推送设置**　`Login.vue` 或 `Topbar.vue` → `BarkDialog.vue` → `api/auth.ts` → `AccessController` → `BarkService`。设备绑定保存于 `sys_bark_binding`，一次性验证码使用 Redis，`BarkGateway` 负责发送。

**登录与切换账号**：`Login.vue` → `authApi.login` → `AuthController.login` → `AuthService.login` → `AuthMapper` 校验账号、写登录日志 → `JwtService` 生成独立 token、`TokenStore` 写 Redis → `/auth/me` 取角色和权限 → `/auth/routes` 取菜单 → `router/index.ts` 注册页面；退出同步清除会话、菜单、路由和引用缓存，旧请求以会话版本判定是否仍可写回。

**表单校验**　账号入口使用 `utils/credentials.ts` 和 `composables/access.ts`。管理弹窗通过 `composables/formValidation.ts` 调用 `utils/validate.ts`，将错误交给 `Field` 和 `TextInput` 显示。`FormDialog` 在提交后定位第一项错误。

**后台复核**　`AccountRules` 检查账号、姓名、联系方式和密码。`ManagementRules` 检查后台管理表单，`SortNumberReader` 防止排序小数被截断。通用文本检查由 `scaffold-common` 中的 `FormText` 提供，供系统管理和代码生成模块复用。

**新增用户**：`Users.vue` → `/system/users/options` 取引用选项 → `FormDialog` 校验 → `systemApi.users.create` → `SystemManagementController.createUser` → `SystemManagementService.createUser` → 用户表与角色、岗位关联表 → 列表重载；操作日志由公共切面记录。

**分配权限**：`Roles.vue` → 菜单树与角色菜单接口 → `PermissionTree` 勾选菜单 / 按钮、选择数据范围 → `PUT /system/roles/{id}` → 更新角色及关联表 → 重新登录加载新权限；停用或删除角色不能提供菜单与操作权限。

**泳道定位明细**：`Dashboard.vue` / `OperLog.vue` 的 `Swimlane` → `GET /monitor/oper-logs/timeline` → `MonitorStatsService.operTimeline` 按模块聚合 → 点击时间块以模块名写入操作日志关键词并滚到明细；工作台跳转通过 `pathOf('monitor/operlog/index')` 取当前账号可访问路径。

**看板改状态 / 矩阵改授权**：`BoardView` 拖到「停用」列 → 确认 → `PUT /system/users/{id}/status` → 重载；`PermissionMatrix` 本地累计改动 → 浮条「保存变更」→ 逐个角色 `PUT /system/roles/{id}`（仅带 `menuIds`）→ 重载矩阵；内置角色只读。

**字典维护**：`Dict.vue` → 类型表单 / 数据抽屉 → 类型与数据 CRUD → 两张字典表 → `invalidateDict` 更新公共下拉缓存；业务下拉仅请求启用选项接口。

**代码生成**：`Generator.vue` → 查询当前库 `information_schema` → 导入表与列信息 → 保存说明 / 确认标记 → 预览 7 个文件 → 生成并下载 ZIP；业务 CRUD 实现与代码接入仍由开发者完成。

## 五、API 快速索引

所有路径都以前缀 `/api` 开始；`{id}` 表示记录 ID，`{dictType}` 表示字典类型。

| 功能 | 方法与路径 | Controller | 来源 |
| --- | --- | --- | --- |
| 健康检查 | `GET /health` | `HealthController` | 已确认 |
| 交互题出题和核验 | `GET /auth/challenge`、`POST /auth/challenge` | `AuthController` | 登录前可用 |
| 登录第二步 | `POST /auth/factor/login` | `FactorController` | 第一阶段临时申请与验证码 |
| 查看绑定、开始、核对、启用、取消、关闭 | `GET /auth/factor`、`POST /auth/factor/start`、`POST /auth/factor/check`、`POST /auth/factor/enable`、`DELETE /auth/factor/setup/{id}`、`POST /auth/factor/remove` | `FactorController` | 仅本人 |
| 本人资料、显示名称、头像和通知偏好 | `GET /auth/profile`、`PUT /auth/profile/name`、`PUT /auth/profile/avatar`、`PUT /auth/profile/preferences` | `ProfileController` | 仅本人，头像传空字符串移除 |
| 本人登录设备和退出其他登录 | `GET /auth/profile/devices`、`DELETE /auth/profile/devices/{id}` | `ProfileController` | 不能退出当前登录 |
| 登录账号公告与确认阅读 | `GET /notices`、`PUT /notices/{id}/read` | `NoticeController` | 所有登录账号，限本人阅读状态 |
| 安装状态、首次创建 | `GET /auth/setup`、`POST /auth/setup` | `AccessController` | 仅本机可创建 |
| 手机登录、推送设置 | `POST /auth/bark/code`、`POST /auth/bark/login`、`GET /auth/bark`、`PUT /auth/bark` | `AccessController` | 设置须登录，修改限本机 |
| 验证码 / 登录 / 退出 | `GET /auth/captcha`、`POST /auth/login`、`POST /auth/logout` | `AuthController` | 已确认 |
| 用户、路由、修改密码 | `GET /auth/me`、`GET /auth/routes`、`PUT /auth/password` | 同上 | 已确认 |
| 工作台 | `GET /dashboard/summary`（含 `trendPrev`、`dailyOps`；`stats` 含 `menus` 菜单项、`depts` 部门数） | `DashboardController` | 已确认 |
| 权限溯源图 | `GET /system/permissions/graph` | `SystemManagementController`（`system:role:list`） | 已确认 |
| 用户 | `GET/POST /system/users`（列表支持 `postId` 岗位过滤）、`PUT/DELETE /system/users/{id}` | `SystemManagementController` | 已确认 |
| 用户引用 / 导出 / 状态 / 密码 | `GET /system/users/options`、`GET /system/users/export`、`PUT /system/users/{id}/status`、`PUT /system/users/{id}/password` | 同上 | 已确认 |
| 角色 | `GET/POST /system/roles`、`PUT/DELETE /system/roles/{id}`、`GET /system/roles/{id}/menus`、`GET /system/roles/export` | 同上 | 已确认 |
| 菜单 | `GET /system/menus/tree`、`POST /system/menus`、`PUT/DELETE /system/menus/{id}`、`GET /system/menus/export` | 同上 | 已确认 |
| 部门 | `GET /system/depts/tree`、`POST /system/depts`、`PUT/DELETE /system/depts/{id}`、`GET /system/depts/export` | 同上 | 已确认 |
| 岗位 / 参数 / 字典类型 | `GET/POST /system/posts`、`/system/configs`、`/system/dict/types`；各资源支持 `PUT/DELETE /{id}` 和 `GET /export` | 同上 | 已确认 |
| 字典数据 / 业务选项 | `GET /system/dict/data/{dictType}`、`POST /system/dict/data`、`PUT/DELETE /system/dict/data/{id}`、`GET /system/dict/options/{dictType}` | 同上 | 已确认 |
| 两类日志 | `GET /monitor/oper-logs`、`/monitor/login-logs`；各支持 `GET /export`、`DELETE /{id}`、`DELETE` 清空 | `MonitorController` | 已确认 |
| 登录热力 | `GET /monitor/login-logs/heatmap?days=7|30`（`cells` 星期×小时、`anomalies` 连续失败聚合） | 同上（`monitor:loginlog:list`） | 已确认 |
| 日志统计 / 泳道 | `GET /monitor/oper-logs/stats`、`GET /monitor/oper-logs/timeline`、`GET /monitor/login-logs/stats` | 同上 | 已确认 |
| 生成器表与导入 | `GET /tool/generator/tables`、`GET /tool/generator/importable-tables`、`POST /tool/generator/import` | `GeneratorController` | 已确认 |
| 生成器配置与输出 | `PUT /tool/generator/tables/{id}`；其后追加 `GET /columns`、`GET /preview`、`POST /generate`、`GET /download` | 同上 | 已确认 |

## 六、改动影响链

| 变更 | 必查位置 |
| --- | --- |
| 新增业务页面 | 业务表 / DTO → Mapper → Service → Controller → `src/api` → `ListPage` / `FormDialog` → `COMPONENT_MAP` → 菜单及角色授权 |
| 改权限 | `sys_role` / `sys_menu` / 关联表 → `AuthMapper`、`SystemPermissionResolver` → `@RequiresPermission` → `auth.ts`、`PermissionButton` → 低权限浏览器 / 接口回归 |
| 改数据范围 | `SystemDataScopeResolver` → `DataScopeCriteria` → 查询与导出 SQL → 用户筛选 / 分页；新增业务必须显式接入 |
| 改字段 | 初始化或后续迁移 SQL → Mapper 字段别名 → DTO 校验 / Service → API 类型 → 页面表单、表格与导出 |
| 改外观 / 公共交互 | 样式令牌或公共组件 → 代表性页面 → 浅色 / 深色 / 窄宽度 / 键盘 / 减少动效 |
| 改认证 | `JwtService`、`TokenStore`、认证过滤器 → `AuthService` → `session.ts`、`http.ts`、`auth.ts`、路由守卫 → 会话回归脚本 |
| 改生成模板 | `GeneratorService.renderFiles` → 全文件预览 → ZIP 内容 → 菜单 SQL 与当前 schema；骨架接口需业务开发者接入 |

## 七、症状定位表

| 症状 | 第一现场 | 排查重点 | 来源 |
| --- | --- | --- | --- |
| 切换账号后停留登录页 / 旧菜单仍可见 | `router/index.ts`、`composables/auth.ts`、`AppShell.vue` | 会话同步清理、旧请求版本、路由初始化取消、失效跳转 | 已确认 |
| 登录成功但没有菜单 | `AuthService.routes`、`AuthMapper`、`NoAccess.vue` | 角色启用状态、菜单授权、组件是否注册 | 已确认 |
| 菜单可见但接口返回 403 | `PermissionAspect`、`SystemPermissionResolver` | 当前角色 / 按钮权限、用户状态；引用选项使用专用接口 | 已确认 |
| 部门筛选漏掉下级 / 数据范围错误 | `SystemManagementMapper`、`SystemDataScopeResolver` | `ancestors`、部门范围、分页和导出是否同口径 | 已确认 |
| 时间差 8 小时 / 连接时区异常 | `application-dev.yml`、`DbInit` | Hikari 连接属性、`DB_TIMEZONE`、MySQL 会话 `NOW()` | 已确认 |
| 页面过渡空白 / 后台浮层未关闭 | `composables/motion.ts` | Vue 过渡完成回调、后台状态与减少动效终态 | 已确认 |
| 读数停在 0 / 动画停在中途 | `Odometer.vue`、`motion.ts` | 后台标签页 rAF 不触发：读数用定时器兜底，GSAP 补间在切到后台时走完 | 已确认 |
| 登录成功后停在对勾圆环 | `Login.vue` | 进入外壳的导航被取消（会话过期等）时须恢复登录按钮 | 已确认 |
| 抽屉内确认框被挡 / Escape 连带关闭 | `focus.ts`、`Modal.vue`、`Drawer.vue`、`Select.vue` | 打开顺序、公共层级、最上层焦点与事件 | 已确认 |
| 预览其他文件无代码 / 菜单 SQL 不匹配 | `GeneratorService`、`Generator.vue` | 每份文件的 `code`、当前菜单字段和类型 | 已确认 |

## 八、权限标识速查

| 模块 | 权限码 | 用途 |
| --- | --- | --- |
| 用户 | `system:user:list/add/edit/remove/resetPwd` | 查询导出 / 新增 / 编辑状态 / 删除 / 重置密码 |
| 角色、菜单、部门、岗位、字典、参数 | `system:role`、`system:menu`、`system:dept`、`system:post`、`system:dict`、`system:config`，后缀 `list/add/edit/remove` | 各模块查询导出与写入操作 |
| 日志 | `monitor:operlog:list/remove`、`monitor:loginlog:list/remove` | 查询导出 / 删除清理 |
| 代码生成 | `tool:gen:list` | 当前生成器全部接口 |

- 超级管理员角色编码为 `super_admin`，后端操作权限直接放行，菜单按启用和显示状态读取。
- 业务字典选项仅需已登录；字典管理数据和写入仍使用对应权限。
- 用户引用选项要求 `system:user:list`；只读用户不接收角色、岗位选项和部门联系人信息，所有用户均不接收初始密码。
- 数据范围：`ALL` 全部、`DEPT_AND_CHILD` 本部门及下级、`DEPT` 本部门、`SELF` 本人、`CUSTOM` 自选部门。

## 九、特殊机制备忘

- 新登录按账号和独立登录编号保存在 Redis 的 `auth:login:` 下，`auth:devices:` 按到期时间索引本人的登录。升级前的 `auth:token:` 记录继续兼容到主动退出或过期，旧登录不补写设备历史。
- JWT 签名密钥读取必填环境变量 `JWT_SECRET`，UTF-8 编码至少 32 字节且不能全为空白；缺失或长度不足时阻止启动。
- 验证码保存在 Redis、验证时消费；接口仅返回图片与题目标识。
- `session.ts` 统一管理 localStorage / sessionStorage；会话清理两处都清，外观设置独立保留。
- `sessionVersion` 阻止旧菜单 / 用户请求写回；旧 token 的 401 不能清除新账号会话。
- 字典、部门缓存随账号切换清除。列表在新查询开始时中止上一次读取，并在接收结果时再次核对请求，防止晚到结果覆盖新查询。
- MySQL 时区以连接属性传递并强制到会话；不修改实例全局时区。
- 初始化 SQL 是新项目起点，不是旧库的自动升级迁移；`DbInit fix` 会删除整个目标库。
- 日志表、关联表、生成字段表不强制使用全部四个业务审计字段；`sys_file` 为保留表，当前没有上传业务接口。
- `composables/ask.ts` 是本地规则问答引擎：各模块注册 `intent{patterns, run}`，按 `hasPermission` 过滤不可用意图；命令面板输入 `?` 进入同一引擎。
- 视口平移缩放集中在 `composables/viewport.ts`（`useViewportPan`）：组织画布与关系图共用；`firstTimeInSession` 控制工作台开场等“每会话一次”的编排。
- 用户按岗位过滤走 `sys_user_post` 关联条件，分页、统计、导出一致生效并沿用 `@DataScope`。

<!-- MANUAL-NOTES-START -->
## 十、人工维护备注

后续项目的业务规则、特殊权限和人工定位说明可补充在此区域。
<!-- MANUAL-NOTES-END -->

## 十一、待核实与开发边界

| 项目 | 当前事实 | 后续处理 |
| --- | --- | --- |
| 生成业务 CRUD | 生成器输出文件骨架，尚未实现生成模块的完整 CRUD | 新业务接入时实现并单独验证 |
| 新业务数据权限 | 当前接入用户列表与导出，其他新增业务不会自动具备数据范围 | 按业务表的部门 / 创建人字段接入公共能力 |
| 文件业务与防重复提交 | 文件表已保留，统一上传及防重复提交能力未提供完整业务闭环 | 有实际需求时扩展公共能力 |
| 历史能力边界 | 早期版本包含当前已删除的建筑与工作流模块 | 历史变更见 `changelog.md`，当前范围查本地图与 README |
