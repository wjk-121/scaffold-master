# 通用后台管理前端

Vue 3 + TypeScript + Vite + Vue Router + GSAP 的后台开发底座，使用珍珠玻璃主题和自有组件库，已接入真实 Spring Boot 后端。下拉和头像菜单使用 [Floating UI DOM](https://floating-ui.com/docs/autoUpdate) 跟随按钮位置。

## 复用公共交互

- 新页面先找本项目的控件和工具。遇到通用难题时优先评估成熟开源库，关注维护、许可证、兼容性、已知问题和额外依赖。第三方能力封装在公共组件或工具里，页面只传业务参数。
- 表单优先用 `FormDialog`。其他对话框用 `Modal` 或 `Drawer`，传入 `open` 控制显示，监听 `close` 决定是否允许关闭。危险操作走 `confirm`，不在页面额外监听全局 Esc。
- 普通选择用 `Select`，长列表开启 `filterable`（可搜索），停用项传 `disabled`。独立菜单如需跟随按钮，用 `useAnchoredMenu` 传入展开状态、触发按钮、菜单元素和最小宽度。菜单挂到 body，使用固定定位，内容区允许滚动。保留 GSAP 对变换属性的控制。
- 复用命令搜索时，在 `favorites.ts` 的 `availablePages` 获取授权菜单。最近访问沿用五条路径的上限，面板跳过当前页面，最多展示另外四条。切换账号重新读取，禁用本机存储时仍能在当前页面使用。

## 开发

```bash
npm ci
npm run dev
npm run test:unit
npm run build
```

默认地址为 `http://localhost:5173`，`/api` 代理到 `http://localhost:18081`，可通过 `VITE_API_PROXY_TARGET` 指定其他本地后端。后端与数据库准备见 [根目录 README](../README.md)。

首次使用请在本机完成超级管理员初始化。未连接后端时，可在开发服务器使用 `/login?preview=login`、`/login?preview=setup` 和 `/login?preview=waiting` 查看密码与 Bark 登录、首次设置和等待页。预览只做本地校验，示例验证码不产生会话。

前端功能完全适配现有通用后台管理脚手架模板，页面根据当前项目的实际业务自由增减，脚手架统一提供基础运行能力、组件、动画、视觉规范和交互规则，所有业务页面保持统一的设计语言，避免同一套系统混入多种风格。

密码输入使用 `PasswordField`，显隐和中文输入由 `TextInput` 处理。字段内显示示例，`Field` 的 `hint` 放常驻说明，`inline-error` 将错误放到标题旁。账号与密码规则集中于 `utils/credentials.ts`。提交失败可用 `nudgeInvalid` 聚焦并轻晃一次，系统减少动效时仅聚焦。消息统一由 `pushToast` 发出。

## 目录

| 路径 | 中文职责 |
| --- | --- |
| `src/api` | 统一 HTTP、会话存储、认证、系统管理与生成器接口 |
| `src/router/index.ts` | 静态入口、动态菜单路由、登录守卫与会话失效跳转 |
| `src/composables/auth.ts` | 当前用户、权限、动态菜单与会话版本 |
| `src/components/ui` | 按钮、输入、下拉、表格、弹窗、抽屉、提示等基础控件 |
| `src/components/business` | ListPage、SearchForm、FormDialog、PermissionButton 及字典、部门、用户选择 |
| `src/components/layout` | 外壳、侧栏、顶栏、命令搜索、外观与密码弹窗 |
| `src/composables` | 列表、字典 / 部门缓存、外观、动效、焦点与确认框 |
| `src/styles` | 令牌、基础、材质、控件、外壳、页面六层样式 |
| `src/views` | 登录、工作台、10 个管理页、无权限与未匹配页面 |
| `scripts/session-regression.py` | 真实浏览器会话、路由竞态与低权限回归 |

## 扩展约定

新列表先复用 `ListPage` 与列表 composable，新表单先复用 `FormDialog`，权限动作使用 `PermissionButton`；接口复用 `api/http.ts`。在 `auth.ts` 的 `COMPONENT_MAP` 注册页面，再通过菜单管理配置路径、组件标识与权限码。

退出和 401 均通过统一会话清理撤销动态路由与缓存；不得在页面直接修改认证存储或路由就绪标记。旧请求只能更新发起时仍有效的会话。

主题、密度和减少动效规则见 [珍珠玻璃设计规范.md](../docs/珍珠玻璃设计规范.md)，前后端链路见 [通用后台管理脚手架项目地图.md](../docs/通用后台管理脚手架项目地图.md)。

## 浏览器回归

已有 Python Playwright 与 Chromium、前后端均启动时，可运行：

```bash
python3 scripts/session-regression.py
```

建议连接独立本地校验库；脚本创建并删除自身的角色 / 用户夹具，不清空任何表。通过 `SCAFFOLD_TEST_ACCOUNT` 和 `SCAFFOLD_TEST_PASSWORD` 提供测试管理员的账号和密码，通过 `SCAFFOLD_TEST_VISITOR` 和 `SCAFFOLD_TEST_VISITOR_PASSWORD` 提供无菜单访客的账号和密码。在浏览器中手动完成每次图形验证。脚本需要 Vite 开发服务器来访问应用实际加载的 HTTP 模块。

历史原型和工作流页面已移除；历史改动见根目录更新日志。

本项目代码采用 [MIT License](../LICENSE)；GSAP 依赖遵循其 [Standard "No Charge" License](https://gsap.com/community/standard-license/)。
