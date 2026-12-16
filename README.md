# 项目名称：AirBoard (隔空画板)

## 1. 项目概述

**AirBoard (隔空画板)** 是一款纯局域网环境下的**跨平台屏幕共享与实时协作工具**。
本项目致力于解决局域网内多设备间的轻量级演示与远程指导痛点。发起端（Android / HarmonyOS 手机）将屏幕画面实时推流至局域网内任意设备的浏览器中；同时，允许浏览器端在画面上进行实时画笔标注，标注数据将通过 WebSocket 同步回传，并叠加显示在发起端设备的屏幕上。

**核心特点**：

* **零安装接收**：接收端（PC/平板等）无需下载安装任何软件，使用现代浏览器输入地址即可直接观看与交互。
* **双向协作**：打破单向投屏限制，浏览器端可以圈画点指，实现跨设备的实时白板协作。
* **完全本地化**：点对点局域网通信，数据不经过任何公网服务器，保护用户隐私。
* **跨平台支持**：目标形态为基于 ArkUI-X 框架，一套核心代码同时构建 Android (.apk) 与 HarmonyOS (.hap) 应用；当前阶段以 HarmonyOS 优先落地。

## 2. 技术架构与跨平台策略

整体采用「**业务逻辑复用 + 平台能力适配**」的分层架构，**HarmonyOS 优先、Android 后接入**，通过接口隔离保证后续跨端改造不需要重写业务层。

1. **业务逻辑层（ArkTS，可跨平台复用）**：HTTP 服务、路由分发、会话状态机、帧源抽象、UI 界面。
2. **传输层（ArkTS / Native）**：
   * 当前（Phase 1）：HTTP 轮询 JPEG 帧（`/frame.jpg`），即 MJPEG 思路的简化实现。
   * 目标（Phase 2/3）：WebSocket 承载标注信令；WebRTC 或 H.264 硬编码承载画面。
3. **系统能力适配层（平台专属，通过接口隔离）**：
   * **HarmonyOS 端**：`AVScreenCapture`（Buffer 模式，C API + NAPI）采集屏幕 RGBA 帧；`@ohos.net.socket` 的 `TCPSocketServer` 提供 HTTP 服务；`@ohos.net.connection` 获取局域网 IP。
   * **Android 端（后续阶段）**：`MediaProjection` 采集屏幕，Socket/HTTP 服务通过 ArkUI-X 原生插件或自研插件提供。

**关键约束（决定实现方式）**：

* HarmonyOS 官方**未提供 HTTP 服务端接口**，因此 HTTP 服务由 `TCPSocketServer` + 手写 HTTP/1.1 协议解析实现。
* HarmonyOS **未提供 WebSocket 服务端接口**（`@ohos.net.webSocket` 仅为客户端），Phase 2 需在 `TCPSocketServer` 之上手写 RFC 6455 握手与帧编解码。
* ArkTS 运行于严格模式，禁止 `any` / `unknown` / `as` 断言 / 动态属性访问，协议解析必须使用显式接口与类型收窄。
* `AVScreenCapture` 不提供 JPEG 帧回调：采用 Buffer 模式直接获取 RGBA 原始码流，再由 `ImagePacker.packToData()` 编码为 JPEG。

## 3. 核心功能需求与实现状态

### 3.1 发起端 App (Android / HarmonyOS)

* **启动与推流**：
  * 首页提供「开始共享」按钮，点击后唤起系统级录屏授权弹窗，同意后开始采集画面。
  * 状态：✅ 已完成（HarmonyOS）。
* **局域网服务**：
  * 内置轻量级 HTTP 服务器，提供内置网页、画面帧与状态接口。
  * 在界面醒目位置展示局域网访问地址（如 `http://192.168.1.100:8080`），支持一键复制；地址右侧可在「网址 / 二维码」间切换，二维码内置编码（内容为地址 + 配对码），供接收端直接扫码进入。
  * 状态：✅ 已完成；⬜ 6 位配对码（Phase 2）。
* **推流**：
  * 定时取帧 → JPEG 编码 → 通过 `/frame.jpg` 提供给浏览器轮询显示。
  * 状态：✅ 已完成（约 2–3 fps，Phase 3 升级为 WebRTC / H.264）。
* **标注渲染层**：
  * 在屏幕上叠加透明画布层，接收 WebSocket 矢量数据并实时绘制线条、矩形、箭头等标注。
  * 标注同时会合成进推流帧（`canvas/AnnotationCompositor.ets`），任何拿到 `/frame.jpg` 的浏览器都能看到带标注的画面；屏幕采集不可用时的占位帧同样带标注。
  * 受系统限制，三方应用无法把标注层覆盖到桌面/其他应用之上（需受限权限 `ohos.permission.SYSTEM_FLOAT_WINDOW`），标注仅在 App 前台与本地区域网推流中可见。
  * 状态：✅ 已完成。
* **控制面板**：
  * 「允许浏览器标注」开关：关闭时浏览器端画笔锁定；开启时允许双向协作。
  * 「清除所有标注」按钮。
  * 状态：⬜ Phase 2。

### 3.2 接收端 Web 页面 (浏览器)

* **连接与认证**：访问 IP 地址后输入 6 位配对码完成身份验证（Phase 2）。
* **画面渲染**：当前使用 `<img>` 轮询 JPEG 帧，支持自适应缩放；全屏与 Canvas 渲染在 Phase 2/3 完善。
* **协作画板**：视频上方叠加透明 `<canvas>`，提供笔 / 擦 / 矩形 / 箭头工具、颜色、线宽、撤销、清空工具栏，支持鼠标与触摸；新加入的浏览器会收到全量笔画快照，立即看到已有标注。
* **数据通信**：绘制路径转换为 JSON 矢量数据，通过 WebSocket 实时发送给发起端。
* 状态：✅ 网页画面显示、Canvas 画板与 WebSocket 通信均已完成。

### 3.3 数据通信协议

Phase 1 已实现 **HTTP 接口**（详细字段见 [PROTOCOL.md](./PROTOCOL.md)）：

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/`、`/index.html` | 返回内置接收端网页 |
| GET | `/frame.jpg` | 返回当前最新一帧 JPEG（无帧时 503） |
| GET | `/status` | 返回运行状态、帧计数、端口、地址（JSON） |
| GET | `/placeholder.jpg` | 返回内置占位测试图（调试用） |

Phase 2 将新增 **WebSocket 标注协议**（`/ws`，JSON 文本帧），定义 `auth`、`draw_start`、`draw_move`、`draw_end`、`clear_all` 等指令，完整字段与示例见 [PROTOCOL.md](./PROTOCOL.md)。

## 4. 权限与合规说明

* **权限最小化**：仅申请网络通信（`INTERNET`）、网络信息读取（`GET_NETWORK_INFO`）与必要的录屏授权，不索取位置、通讯录等无关权限。
* **HarmonyOS 权限**：`module.json5` 中声明 `ohos.permission.INTERNET`、`ohos.permission.GET_NETWORK_INFO`；屏幕采集调用 `AVScreenCapture`，每次必须由用户主动点击并确认系统弹窗。
* **Android 权限（后续）**：声明 `FOREGROUND_SERVICE`（前台服务）、`POST_NOTIFICATIONS`，以及请求 `MediaProjection` 录屏授权。
* **审核话术**：定位为「局域网演示与协作工具」。隐私政策明确说明：「所有画面数据与标注数据仅在同一局域网内点对点传输，不经过任何外部服务器，应用不收集任何用户隐私数据。」

## 5. 开发路线图 (MVP 阶段)

### Phase 1：基础通信与画面推流 (跑通链路) —— 已完成（HarmonyOS）

* [x] HarmonyOS Stage 基础工程，可在设备/模拟器上编译运行（ArkUI-X 双端工程改造与 Android `MediaProjection` 适配顺延至后续阶段）
* [x] ArkTS 最简 HTTP 服务：`TCPSocketServer` + 手写 HTTP/1.1 解析，端口从 8080 起自动避让（8080–8090），单请求单连接、5s 读超时、16KB 请求头上限
* [x] 浏览器输入 IP 访问网页：首页展示 `http://<局域网IP>:<端口>`，支持一键复制
* [x] 推流管道：`/frame.jpg` 提供 JPEG 帧，网页每 300ms 轮询显示；`/status` 返回运行状态与帧计数；仅在有浏览器请求时取帧编码，避免空转耗电
* [x] 录屏采集：`AVScreenCapture` Buffer 模式（`OH_ORIGINAL_STREAM` + `OH_VIDEO_SOURCE_SURFACE_RGBA`）→ NAPI 回调 RGBA → `createPixelMap` + `ImagePacker.packToData` 输出 JPEG
* [x] 异常降级：8 秒内未取到画面帧时自动降级为占位帧，并在 App 首页提示「画面源不可用」
* [ ] Android 侧 `MediaProjection` 适配（后续阶段）
* 备注：模拟器不支持系统级录屏采集（官方限制），仅能验证授权弹窗与降级链路；真实屏幕帧需在真机验证

### Phase 2：实时标注与双向互动 (核心体验) —— 已完成

* [x] 手写 WebSocket 服务端（RFC 6455 握手 + 掩码帧解析 + 关闭握手），与 HTTP 共用监听端口，路径 `/ws`
* [x] 浏览器 Web 页面引入 Canvas 画板与 WebSocket 客户端（归一化坐标、16ms 批量发送、连接状态灯、重连）
* [x] 6 位配对码验证（Query `code` 或 `X-Airboard-Code` 头，握手阶段 401 拒绝）、App 首页展示配对码
* [x] App 端使用 ArkUI `Canvas` 全屏叠加层按协议实时渲染标注（pen / eraser 合成、矩形 / 箭头形状、多客户端 `draw_relay`）
* [x] 「允许浏览器标注」开关联动 `permission_update`，关闭后浏览器画笔锁定、服务端回 `READONLY`；`clear_all` 广播 `clear_ack`
* [x] 新观众画布同步：连接后下发 `state_snapshot`（有效笔画全量，不含已撤销），浏览器清空后重放，随后无缝接续增量
* [x] 完善工具栏（笔 / 擦 / 矩形 / 箭头、颜色、线宽、撤销、一键清空）与整体视觉打磨

### Phase 3：性能优化与上架准备 (产品化)

* [ ] 将 JPEG 轮询升级为 WebRTC 或 H.264 硬编码推流，降低延迟与带宽
* [ ] 静态屏幕按需推帧：画面无变化时停止编码与推送，仅在画面变化或新客户端请求时出帧，降低空闲功耗
* [ ] 编写隐私政策与应用简介，打包 `.apk` 与 `.hap` 提交应用市场

## 6. 文档索引

| 文档 | 说明 |
| --- | --- |
| [PROJECT_STRUCTURE.md](./PROJECT_STRUCTURE.md) | 项目结构规范：网络服务、UI、工具类、跨平台适配层分别放在哪里 |
| [PROTOCOL.md](./PROTOCOL.md) | 通信协议：HTTP 接口 + WebSocket 标注 JSON 格式（含字段表与示例） |
| [UI_DESIGN.md](./UI_DESIGN.md) | UI 设计规范：色彩、字体、间距、组件与页面布局基线 |
| [DEVICE_TEST_CHECKLIST.md](./DEVICE_TEST_CHECKLIST.md) | AVScreenCapture 真机/云真机验证清单与 `.hap` 打包路径 |

## 7. 开发期校验

多客户端标注互看（形状 / 撤销 / 清空）可用零依赖脚本回归，无需打开浏览器：

```bash
node tools/relay-regression.js --host 127.0.0.1 --port 18080 --code <配对码>
```

脚本会建立多个 WebSocket 客户端，覆盖 50 项断言：握手与 `clientId`、pen / rect / arrow 回放、双向互看、按 `strokeId` 撤销、`clear_ack` 修订号递增、发送方不回显，新观众 `state_snapshot`（有效笔画全量、`lineWidth` 与采样点保留、形状仅首尾两点、撤销后加入不含撤销笔画、快照后继续接收增量），以及边界回归：快照/增量竞态（连画同时加入不丢不重）、橡皮擦跨端/撤销/快照顺序一致、断线重连不重复不丢失、126/127 扩展长度（中等与 >64KB 大快照）。端口为设备 8080 经 `hdc fport` 映射后的本地端口，配对码在 App 首页查看。

## 8. 附录

* **英文名**：AirBoard
* **中文名**：隔空画板
* **slogan**：免安装的局域网投屏与实时涂鸦协作工具。
