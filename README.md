# 通用后台管理脚手架

用于后续后台管理系统开发的 Spring Boot + Vue 底座。包含认证、菜单与按钮权限、数据权限、组织管理、字典、参数、日志、工作台和代码生成骨架；新增项目在此基础上实现业务模块。

## 开发入口

- [项目地图](docs/通用后台管理脚手架项目地图.md)：按功能定位页面、接口、服务、SQL 和权限。
- [设计规范](docs/珍珠玻璃设计规范.md)：珍珠玻璃主题、组件复用及交互规范。
- [开发约定](docs/AGENTS.md)、[协作手册](docs/开发与人工验收协作手册.md)、[更新日志](docs/changelog.md)、[项目解读](docs/通用后台管理系统项目解读.md)。
- [后端架构](docs/后端架构说明.md)、[前后端接口约定](docs/前后端接口约定.md)、[前端架构](docs/前端组件与页面架构.md)。

## 目录与技术栈

| 目录 | 用途 | 技术栈 |
| --- | --- | --- |
| `scaffold-system` | 后端 Maven 多模块工程 | Java 17+、Spring Boot 3.5、MyBatis、MySQL、Redis、JWT |
| `scaffold-vue` | 管理后台 | Vue 3、TypeScript、Vite 6、Vue Router 4、GSAP 3、Floating UI，自有组件库 |
| `scaffold-system/sql` | 首次初始化脚本 | `V1__init_schema.sql` 建表，`V2__system_defaults.sql` 初始化角色与菜单，`V3__access.sql` 登记数据库与推送配置，`V4__auth_factor.sql` 保存验证器绑定 |
| `docs` | 当前架构说明 | 后端架构、前后端接口约定和前端组件架构 |

当前包含工作台和 10 个管理页面；建筑、工作流模块已移除。

## 本地启动

Windows 双击 `启动.bat` 使用前端端口 `5174` 和后端端口 `18081`。脚本默认查找 Anaconda 的 `scaffold_frontend` 环境，其他安装位置可用 `SCAFFOLD_NODE_ENV` 指定环境目录。Maven 可通过 Path、MAVEN_HOME 或 M2_HOME 提供。

准备 JDK 17 或更新版本、Maven、Node.js 22+、MySQL 5.7+ 和 Redis 6.2+。前后端依赖均使用项目现有配置。

### 集中管理本机配置

平时只改 `config/local.env`，保存后重启。它是本机的明文私有文件，包含数据库密码和密钥，请限制访问、单独备份，勿截图、分享或强制加入 Git。[公共示例](config/local.example.env) 提供默认值和字段说明，不能填入真实密码。每项的优先级从高到低为当前进程的非空环境变量、本机文件、公共示例。启动窗口会列出优先使用的环境变量名称。

- **已有项目**请使用原来的本机配置。迁移数据库时同时恢复对应的密钥，尤其是验证器和 Bark 的密钥。仅恢复数据库无法解开旧绑定。正常启动不会重新生成密钥。
- **全新项目、全新空库**才使用下面的第一条命令。它只创建配置和三把独立随机密钥，不会建库或覆盖已有文件。填入本机数据库账号、密码后，再执行第二条命令检查。已有配置直接使用第二条。

```powershell
# 在项目根目录执行。仅全新项目需要这一步。
powershell.exe -NoProfile -File .\scripts\runtime-config.ps1 -NewProject
# 仅检查填写格式、端口和密钥要求，不连接数据库，不启动服务。
powershell.exe -NoProfile -File .\scripts\runtime-config.ps1
```

用 UTF-8 保存，每行写 `名称=值`。第一个等号右边原样保留，不加引号，注释单独一行以 `#` 开头。改 `FRONTEND_PORT` 调整浏览器地址，改 `BACKEND_PORT` 自动同步前端代理。将 `AUTO_OPEN_BROWSER` 改为 `false` 可关闭自动打开浏览器。双击启动只监听本机，`localhost` 统一使用 `127.0.0.1`。项目名用于启动提示，页面品牌仍使用前端品牌配置。

### 独立运行后端与前端

双击启动时由脚本向 Java 传递后端配置。直接从 IDE 或终端运行 Java、DbInit 时不会读取 `local.env`，请在相应进程中设置环境变量。

| 变量 | 中文说明 | 默认值 |
| --- | --- | --- |
| `JWT_SECRET` | JWT 签名密钥，至少 32 字节且不能全为空白 | 必填，无默认值 |
| `DB_HOST` / `DB_PORT` | MySQL 地址 / 端口 | `localhost` / `3306` |
| `DB_NAME` | 数据库名称 | `scaffold_system` |
| `DB_USERNAME` / `DB_PASSWORD` | 数据库账号 / 密码 | 必填，无内置账号和密码 |
| `MFA_MASTER_KEY` / `BARK_MASTER_KEY` | 验证器 / 设备绑定保护密钥 | 本机配置各需至少 32 个字符，彼此独立且不可与 JWT 共用。仅用环境变量启动的旧项目可保留未启用状态 |
| `DB_TIMEZONE` | 数据库连接与会话时区 | `+08:00` |
| `REDIS_HOST` / `REDIS_PORT` | Redis 地址 / 端口 | `127.0.0.1` / `16379` |
| `REDIS_PASSWORD` | Redis 密码 | 双击启动时由脚本为项目专属实例生成并传给后端 |
| `SCAFFOLD_REDIS_BIN` | Windows 版 Redis 程序目录 | 同时包含 redis-server.exe 和 redis-cli.exe 的文件夹 |
| `VITE_API_PROXY_TARGET` | 前端开发代理的后端地址 | `http://localhost:18081` |

使用 IDE 时将密钥配置到运行环境。未配置或不足 32 字节时后端启动失败；保留同一密钥可让重启前的有效 token 继续验签，更换密钥会使旧 token 失效。

首次创建空的 `scaffold_system` 库后，按 V1、V2、V3、V4 顺序导入 SQL。mysql 客户端须使用 `--default-character-set=utf8mb4`，并通过 `--init-command="SET time_zone='+08:00'"` 设置会话时区。也可在 IDE 运行 `scaffold-admin` 中的 `com.scaffold.admin.util.DbInit`，该工具使用同一组 `DB_*` 变量并按版本顺序初始化。参数 `fix` 会删除整个目标库，仅在核实库名、备份且明确同意重建时使用。

```bash
# 在 scaffold-system 目录构建与启动后端
mvn -pl scaffold-admin -am package -DskipTests
java -jar scaffold-admin/target/scaffold-admin-0.1.0-SNAPSHOT.jar
```

```bash
# 在 scaffold-vue 目录启动前端；首次使用先 npm ci
npm run dev
```

浏览器访问 `http://localhost:5173`，后端本地端口为 `18081`；前端统一通过 `/api` 代理访问后端。

### 本机专属 Redis

更改专属端口前先停止旧实例，再在 `config/local.env` 中改 `LOCAL_REDIS_PORT`。手动调用 Redis 管理脚本也读取本机专属端口和工具目录，停止时自动使用原记录中的端口。

未设置 `REDIS_HOST`、`REDIS_PORT`、`REDIS_PASSWORD` 时，双击启动会在后端编译成功后调用 [Redis 管理脚本](scripts/redis.ps1)。程序位置优先使用 `SCAFFOLD_REDIS_BIN`，其次查找本机已有工具目录和 Path。项目使用 [独立配置](config/redis.local.conf)，Redis 只监听本机，默认端口 16379。端口占用且无法核对进程归属时，脚本会提示并停止。

从 PowerShell 手动启动时，在项目根目录执行 `& .\scripts\redis.ps1`，再在**同一个窗口**按上方步骤启动 Java。停止后端后，回到根目录执行 `& .\scripts\redis.ps1 -Stop` 保存并停止本项目 Redis。外部 Redis 由提供者管理。如果已经设置以上三个 Redis 连接变量中的任何一项，启动脚本将按外部服务处理，请确认连接参数确实属于本项目。

本机数据、日志、随机密码和进程记录在 `runtime/redis`。不要将这个目录复制给新项目，也不要作为缓存删除。Redis 保存部分个人资料和偏好。使用其他电脑时请重新初始化专属实例。

### 首次使用与登录

新装没有默认网页账号和密码。在服务器本机打开 [双击启动的登录页](http://127.0.0.1:5174/login) 或 [单独启动前端的登录页](http://127.0.0.1:5173/login)，填写姓名、手机号、密码和确认密码，创建唯一的超级管理员。创建成功后使用手机号和密码登录。局域网设备在初始化完成之前只显示等待提示。只有原超管记录确实被物理移除且通过安装状态检查，才可在本机重新创建。停用、软删除、缺角色、错库或查询失败均需运维核查。

旧库升级先备份并核对目标实例，单独执行 `V3__access.sql`。脚本登记现有唯一管理员，保留已有账号与密码，不能把带演示数据的旧库当作出厂库。旧版使用了不符合新规则的密码时，升级前先改成 8–16 位且不含空白的密码。原有演示账号需由负责人单独处理。新账号、重置与改密均须显式填写密码。

Bark 是可选项。在服务端设置独立的环境变量 `BARK_MASTER_KEY`（用于保护设备标识的随机密钥，至少 32 个字符，需稳定保管）后，普通用户可在服务器本机登录，通过右上角头像 → Bark 推送进行绑定、测试、换绑和关闭。仅接受设备标识或官方 HTTPS 设备地址。选择测试或申请登录码时，模板会把设备标识与推送内容发送给 Bark。未配置时仍可用密码登录。超级管理员使用密码登录。

只看界面时，在本机开发服务器访问 [登录交互](http://127.0.0.1:5173/login?preview=login)、[管理员初始化](http://127.0.0.1:5173/login?preview=setup) 和 [局域网等待页](http://127.0.0.1:5173/login?preview=waiting)。预览显示固定示例图，无法创建账号、发送推送或获得会话。正式构建忽略这些预览参数。

本地开发代理默认将请求发往同一主机上的后端，保留 Host 并为远程来源添加限制标记。若引入其他反向代理，须先核对真实连接来源和转发策略，保证远程请求不会被识别为本机。

### 人机验证与账号二次验证

登录页仍可填写原来的四位字符验证码。输入账号后可主动使用拼图、图标点选、顺序点选。填好账号密码后留空字符题点登录，也可在申请 Bark 登录码时直接点获取，交互验证通过后继续一次原操作。主动验证通过后仍需自行提交。图形核验、Bark 登录码和验证器动态码分开处理。

验证器是可选功能。未完成 V4 升级且没有配置验证器密钥的旧库仍使用原登录流程。启用时按以下顺序处理。

1. 已有 V3 库先按项目数据库规则核对目标实例、表结构及备份，仅引入 [V4__auth_factor.sql](scaffold-system/sql/V4__auth_factor.sql)。不需要重新导入种子数据或重建库。
2. 在后端进程中配置独立、稳定、至少 32 个字符的随机密钥 `MFA_MASTER_KEY`，妥善保管，勿提交仓库。先升级表再配置密钥。配置密钥但缺表会阻止登录，已有绑定时缺少原密钥也不能跳过核验。前后端一起更新。
3. 在“个人中心 → 设备 → 验证器与恢复码”核对当前密码，使用验证器应用扫码或手动输入密钥，核对六位动态码。请离线保存八枚一次性恢复码，最后确认启用。中途取消不会启用绑定。
4. 绑定后密码、Bark 登录都需要二次核验，已有登录不受影响。更换设备前用当前密码及动态码或恢复码关闭旧绑定，再绑定新设备。恢复码仅能使用一次。请勿在唯一管理员账号上试验丢失密钥或耗尽恢复码的情况。本批没有新增人工找回功能。

动态码使用 [Java TOTP](https://github.com/samdjstevens/java-totp) 的六位、30 秒配置，二维码由后端本地生成。请确保验证器与服务器时间同步。

### 系统公告

在“系统管理 → 参数配置”选择“发布公告”，可以向所有登录账号发布静态横幅、滚动横幅或弹窗。标题最多 100 字，正文为最多 500 字的单段纯文本。发布前请核对公开范围。通过表格视图搜索标题即可编辑或撤回，撤回会删除该条记录。请勿把普通参数或敏感信息放入公告保留的 `notice.public.` 键名空间。

登录后从顶栏铃铛查看全部、未读和已读公告。点击“我已阅读”后按账号和公告版本记录到 Redis。进入后台时最多自动弹出一条，其他弹窗可在公告中心查看。已在线的用户可打开公告中心刷新。该功能沿用现有参数表、参数管理权限和 Redis，不需要导入演示记录。

### 个人中心

从顶栏头像菜单或菜单搜索的“个人中心”进入。资料页支持复制本人编号、修改显示名称和裁剪头像。手机、邮箱、部门、角色与登录账号只读。头像可选不超过 2 MB 的静态 PNG、JPG、WebP，裁成 256 像素方图，移除后恢复姓名头像。

设备页按每次登录显示平台、浏览器和登录时间。可以退出自己的其他登录，对方下一次访问接口时需要重新登录。升级前的其他登录不会自动出现在新列表中，原有登录仍可正常退出或到期。Bark 推送绑定保留原本机和密码核验流程。

通知偏好控制自动弹窗、横幅、文字滚动和未读角标，不改变阅读记录。头像和偏好按账号保存在 Redis，清空 Redis 后恢复默认。收藏只保存在当前浏览器，按账号区分，菜单搜索只展示仍有权限访问的页面。使用本批功能需要同时更新前后端，无需改表。

## 换项目时调整品牌和交互

前端品牌统一在 [data/index.ts](scaffold-vue/src/data/index.ts) 维护。修改 `name`（系统全名）会同步到初始标签页标题、路由标题、登录页和版权。侧栏使用 `shortName`（简称）和 `subtitle`（副标题）。`version` 为显示版本，`login` 维护登录展示区的小标题、逐行主标题、简介及能力卡片。这里只放公开文案，后端验证器签发方等配置独立维护。

后台按 Ctrl + K（Mac 用 ⌘ + K）打开命令面板，输入问号进入问答。收藏和最近访问在本机按账号分别保存，展示前按当前可见菜单过滤。原有全浏览器共用的最近访问记录没有账号信息，保留原值并从新记录开始显示。

复用组件、接入下拉菜单和浮层时，见[前端说明](scaffold-vue/README.md)。拉取新版本后在前端目录按锁文件安装依赖，已有开发服务需在更新依赖后重新加载。

## 空白业务数据起步

新库按 V1 至 V4 顺序完整导入即可。V2 只写入内置超级管理员角色、菜单和权限关联、字典及默认外观。用户、部门、岗位和生成器配置均留空，首次通过本机页面创建管理员。已有库不要重跑初始化，更新脚本不会删除已有数据。

## 新业务模块

前端功能完全适配现有通用后台管理脚手架模板，页面根据当前项目的实际业务自由增减，脚手架统一提供基础运行能力、组件、动画、视觉规范和交互规则，所有业务页面保持统一的设计语言，避免同一套系统混入多种风格。

1. 先设计业务表与中文字段含义；默认包含 `create_by`、`update_by`、`create_time`、`update_time` 四个审计字段。
2. 复用 `scaffold-common` 的返回、分页与异常，以及 `scaffold-framework` 的权限、数据权限、操作日志能力。
3. 前端列表复用 `ListPage`、`useListPage` / `useTreeListPage`；表单复用 `FormDialog`、`Field` 和现有控件，操作复用 `PermissionButton`。
4. 在 `src/api` 接入统一 HTTP 客户端，在 `src/composables/auth.ts` 的 `COMPONENT_MAP` 注册页面，再添加菜单和按钮权限。
5. 按角色配置菜单和数据范围，验证低权限账号的真实接口拒绝行为、查询、分页、导出及表单校验。
6. 同步项目地图、相关接口说明和更新日志。

代码生成初始配置为空，按需导入当前数据库的真实表，支持字段信息查看、配置说明保存、7 个文件预览和 ZIP 下载。输出为开发骨架：Controller、Service、Mapper 的业务 CRUD 仍需实现，前端页面需按统一组件规范补齐；下载不会自动写入本工程。

## 验证

不连接数据库和 Redis 的测试与编译：

```bash
# 在 scaffold-system 目录
mvn -pl scaffold-framework -am test
mvn -Dtest=AccessRulesTest -Dsurefire.failIfNoSpecifiedTests=false test
mvn -pl scaffold-admin -am package -DskipTests
```

完整后端集成测试仍依赖专用测试账号和旧版测试数据。只对单独准备的校验库执行，出厂空库无法满足这些用例。

```bash
# 在 scaffold-system 目录；建议用独立校验库，测试会写入夹具和日志
mvn -pl scaffold-admin -am test
```

```bash
# 在 scaffold-vue 目录
npm run test:unit
npm run build
# 已安装 Python Playwright 与 Chromium 时，可验证真实浏览器会话与权限
python3 scripts/session-regression.py
```

浏览器回归脚本只创建并删除自己生成的测试角色和用户，不清空表；测试账号按[前端回归说明](scaffold-vue/README.md)配置，在可见的浏览器内完成图形验证。测试与构建成功不能代替业务页面验收。

## 许可证

本项目代码采用 [MIT License](LICENSE)，允许商用、修改和分发，使用时保留版权及许可证声明。

第三方依赖遵循各自的许可证。GSAP 使用 [Standard "No Charge" License](https://gsap.com/community/standard-license/)，不属于本项目的 MIT 授权范围；使用与再分发时须遵守其条款并保留原有声明。
