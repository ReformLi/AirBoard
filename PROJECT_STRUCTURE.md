# AirBoard 项目结构规范

本文档定义 AirBoard 的目录职责边界。新增文件时请严格按「**职责 → 目录**」放置，避免网络、UI、工具与平台适配代码互相污染，保证后续接入 Android / ArkUI-X 时只需替换适配层。

## 1. 顶层结构

```
AirBoard/
├── AppScope/                 # 应用级配置（bundleName、应用图标、应用名）
├── entry/                    # 唯一业务模块（Stage 模型）
├── hvigor/                   # 构建工具配置
├── build-profile.json5       # 工程级构建配置（产品、SDK、模块）
├── oh-package.json5          # 工程级依赖
├── code-linter.json5         # 代码检查规则
├── README.md                 # 需求总纲与路线图
├── PROJECT_STRUCTURE.md      # 本文档
├── PROTOCOL.md               # 通信协议
├── UI_DESIGN.md              # UI 设计规范
└── tools/                    # 开发期校验脚本（不打包进应用）
    └── relay-regression.js   # 多客户端 draw_relay / undo / clear_all 回归（零依赖）
```

## 2. entry 模块结构

```
entry/
├── build-profile.json5       # 模块构建配置（含 externalNativeOptions）
├── oh-package.json5          # 模块依赖（含本地 .so 依赖声明）
└── src/
    ├── main/
    │   ├── module.json5      # 模块与权限声明
    │   ├── ets/              # 全部 ArkTS 业务代码（见 2.1）
    │   ├── cpp/              # Native 能力封装（见 2.2）
    │   └── resources/
    │       ├── base/element/ # string.json / color.json / float.json
    │       ├── base/media/   # 图标与图片资源
    │       ├── base/profile/ # main_pages.json / backup_config.json
    │       ├── dark/element/ # 深色模式配色
    │       └── rawfile/www/  # 接收端网页与静态资源（index.html、placeholder.jpg）
    ├── test/                 # 本地单元测试（纯逻辑，不需要设备）
    ├── ohosTest/             # 设备侧集成测试
    └── mock/                 # 单元测试 mock 配置
```

### 2.1 `entry/src/main/ets/` 分层

| 目录 | 职责 | 当前文件 | 禁止放入 |
| --- | --- | --- | --- |
| `entryability/` | 应用入口与窗口生命周期 | `EntryAbility.ets` | 业务逻辑、网络逻辑 |
| `pages/` | 页面级 UI（`@Entry`），只做状态展示与用户交互分发 | `Index.ets` | 直接 `new` 系统服务、直接操作 socket / 采集句柄 |
| `service/` | 会话编排层：串联网络服务与帧源，维护运行状态并向 UI 广播 | `ShareSessionService.ets` | UI 组件、具体协议字节处理 |
| `net/` | 网络服务层：HTTP 服务、请求/响应解析、路由、静态资源、局域网地址 | `HttpServer.ets`、`HttpRequest.ets`、`HttpResponse.ets`、`Router.ets`、`StaticAssets.ets`、`LanAddress.ets` | UI、采集逻辑 |
| `capture/` | 画面帧源层：统一 `FrameSource` 接口 + 各平台/各模式实现 + JPEG 编码 | `FrameSource.ets`、`ScreenFrameSource.ets`、`StaticFrameSource.ets`、`JpegEncoder.ets` | HTTP 路由、页面状态 |
| `common/` | 无状态工具类：常量、日志、字节处理 | `Constants.ets`、`Logger.ets`、`BytesUtil.ets` | 持有业务状态、依赖 UI |
| `ws/` | WebSocket 服务端：握手、帧编解码、连接管理、信令分发 | `WsHub.ets`、`WsFrame.ets`、`WsConnection.ets`、`WsTypes.ets` | 绘制渲染、UI |
| `protocol/` | 协议模型与解析：`AirBoardStroke` 等显式模型、字段校验与裁剪 | `DrawProtocol.ets` | socket 收发 |
| `pair/` | 配对码生成与格式校验 | `PairCode.ets` | 网络字节层 |
| `canvas/` | 标注层：笔画存储与变更通知、标注渲染（页面 Canvas 与推流帧共用）、标注合成进推流帧 | `AnnotationStore.ets`、`AnnotationRenderer.ets`、`AnnotationCompositor.ets` | 网络收发、UI 布局 |
| `platform/`（跨平台适配层） | 平台差异接口与实现选择（录屏、网络服务、剪贴板等） | 待新增（见第 4 节） | 具体业务规则 |

**依赖方向（单向，禁止反向）**：

```
pages → service → { net, capture, ws, protocol, pair }
net / capture / ws / protocol → common
pages → common（仅常量/日志等无状态工具）
```

`service` 可以被 `pages` 引用；`net` / `capture` 不允许引用 `pages` 或 `service`（帧源通过 `AirBoardFrameProvider` 接口反向注入）。

### 2.2 `entry/src/main/cpp/` Native 目录

| 路径 | 职责 |
| --- | --- |
| `CMakeLists.txt` | Native 构建脚本（目标名需与 NAPI 模块名一致） |
| `napi_init.cpp` | NAPI 注册与导出（`startCapture` / `stopCapture` / `readFrame` 等） |
| `types/libairboard_capture/index.d.ts` | 供 ArkTS 引用的类型声明 |
| `types/libairboard_capture/oh-package.json5` | 本地 .so 依赖包描述 |

规则：

* ArkTS 无法直接调用 EGL / OpenGL / 部分 C API，此类能力一律封装进 `cpp/`，通过 NAPI 暴露最小接口。
* Native 只负责「拿到数据」，不做业务判断（例如不决定推流频率、不构造 HTTP 响应）。
* Native 交互必须成对释放（`start` ↔ `stop`），并在 ArkTS 侧用 `try/finally` 保证释放。
* 新增 Native 模块时：`CMakeLists.txt` 加 target → `types/<lib>.d.ts` 加声明 → `entry/oh-package.json5` 加本地依赖 → `entry/build-profile.json5` 的 `abiFilters` 覆盖目标架构（当前 `arm64-v8a`、`x86_64`）。

### 2.3 `resources/`

* **所有用户可见文案**必须写入 `base/element/string.json`，通过 `$r('app.string.xxx')` 引用，禁止在 `.ets` 中硬编码中文。
* 颜色使用 `UI_DESIGN.md` 中的色值；页面内可直接写十六进制，但同一语义色需保持一致。
* 接收端网页与静态图放 `rawfile/www/`，由 `net/StaticAssets.ets` 统一读取与缓存，页面不直接读 rawfile。
* 新增页面必须在 `base/profile/main_pages.json` 注册，且该文件只能出现一个 `@Entry`。

### 2.4 测试目录

* `src/test/`：纯逻辑单元测试（协议解析、坐标换算、配对码校验），**不得依赖设备能力**；新增测试在 `List.test.ets` 中注册。
* `src/ohosTest/`：需要真实设备能力的集成测试。
* 单测命名：`<被测对象>.test.ets`，例如 `HttpRequestParser.test.ets`。

## 3. 新增功能放置速查

| 我要新增… | 放到 |
| --- | --- |
| 页面、弹窗、列表项 | `pages/`（复杂组件可拆 `components/` 子目录，仍需页面引用） |
| 新的 HTTP 接口 | `net/Router.ets` 增加路由 + `net/HttpResponse.ets` 构造响应 |
| WebSocket 信令处理 | `ws/`（连接与编解码）+ `protocol/`（消息模型） |
| 新的标注工具（矩形/箭头） | `protocol/` 加类型枚举与字段，`canvas/` 加绘制实现，浏览器 `index.html` 加工具按钮 |
| 屏幕采集新实现（如 Android） | `capture/` 新增实现类并实现 `AirBoardFrameSource` 接口 |
| 屏幕采集底层读写 | `entry/src/main/cpp/` |
| 常量、日志、字节工具 | `common/` |
| 用户可见文案 | `resources/base/element/string.json` |
| 单元测试 | `src/test/` |

## 4. 跨平台适配层（Android / ArkUI-X）

Phase 1 为 HarmonyOS 优先实现，跨平台能力通过**接口隔离**预埋，Android 接入时按下列边界替换，不改动 `pages` / `service` / `protocol`：

| 能力 | 接口/抽象位置 | HarmonyOS 实现 | Android 实现（规划） |
| --- | --- | --- | --- |
| 画面采集 | `capture/FrameSource.ets` 的 `AirBoardFrameSource` | `capture/ScreenFrameSource.ets`（AVScreenCapture + NAPI） | `MediaProjection` NAPI 插件 |
| HTTP 服务 | `net/HttpServer.ets` 暴露的 `AirBoardRequestHandler` + `start/stop` 契约 | `TCPSocketServer` | ArkUI-X 原生 Socket 插件 |
| 局域网 IP | `net/LanAddress.ets` | `@ohos.net.connection` | Android `ConnectivityManager` 插件 |
| 剪贴板 | 页面内 `pasteboard` 调用（可抽 `platform/`） | `@kit.BasicServicesKit` | Android Clipboard 插件 |

规则：

* `service/` 只依赖接口，不出现 `if (平台 === ...)` 分支。
* 平台差异集中在 `capture/`、`net/` 的实现类或后续的 `platform/` 目录，接口签名保持稳定。
* 新增平台专属 API 前，先在接口层定义语义（启动、停止、能力查询、错误码），再写实现。

## 5. 命名约定

* 类/接口：`AirBoard` 前缀 + 语义名，例如 `AirBoardHttpServer`、`AirBoardFrameSource`，避免与 SDK 类型重名。
* 文件：与主导出类同名，PascalCase。
* 常量：集中在 `common/Constants.ets`，`static readonly`。
* 私有成员：`private` + camelCase；`@State` 成员不得使用框架保留名（`width`/`height`/`value`/`size` 等）。
* 日志：统一走 `AirBoardLogger`，禁止 `console.log`。

## 6. 构建与检查

```powershell
devecocli build              # 构建 HAP
devecocli run --skip-build   # 安装并启动到设备/模拟器
```

* 修改 `.ets` 后先跑 `arkts_check`，再跑 `devecocli build`。
* 构建产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`。
* 当前工程未配置 `signingConfigs`，真机安装需在 DevEco Studio 中手动配置签名。
