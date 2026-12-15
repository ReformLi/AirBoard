# AirBoard 通信协议

本文档定义手机 App（服务端）与浏览器（客户端）之间的全部通信约定，分为两部分：

* **HTTP 接口**：Phase 1 已实现，用于下发接收端网页与画面帧。
* **WebSocket 标注协议**：Phase 2 设计稿，用于双向标注信令（服务端尚未实现，字段一经确定即为实现依据）。

---

## 1. 传输层总览

| 项 | 约定 |
| --- | --- |
| 传输协议 | TCP（同一端口，复用监听套接字） |
| 端口 | 首选 8080，被占用时依次尝试 8081–8090，最终端口由 App 首页展示 |
| 地址 | App 首页展示 `http://<局域网IPv4>:<端口>` |
| 字符编码 | UTF-8 |
| HTTP 版本 | HTTP/1.1，**一请求一连接**（响应固定 `Connection: close`） |
| 时间 | 毫秒级 Unix 时间戳（`Date.now()`） |
| 网络范围 | 仅局域网，无公网中转 |

---

## 2. HTTP 接口（已实现）

### 2.1 通用响应约定

* 响应头固定包含：`Content-Type`、`Content-Length`、`Cache-Control: no-store`、`Connection: close`。
* 请求头总长度上限 **16 KB**，超出返回 `431`。
* 连接建立后 **5 秒**内未收到完整请求头则直接关闭连接。
* 仅支持 `GET`（`HEAD` 按 `GET` 处理），其他方法返回 `405`。

### 2.2 路由表

| 方法 | 路径 | 成功响应 | 说明 |
| --- | --- | --- | --- |
| GET | `/`、`/index.html` | `200`，`text/html; charset=utf-8` | 内置接收端网页 |
| GET | `/frame.jpg` | `200`，`image/jpeg` | 当前最新一帧；尚无帧时 `503` |
| GET | `/status` | `200`，`application/json; charset=utf-8` | 运行状态 |
| GET | `/placeholder.jpg` | `200`，`image/jpeg` | 内置占位测试图 |
| * | 其他 | `404`，`text/plain` | 未找到 |

### 2.3 状态码

| 状态码 | 场景 |
| --- | --- |
| 200 | 正常返回 |
| 400 | 请求行/请求头格式非法 |
| 404 | 路径不存在 |
| 405 | 非 GET 请求 |
| 431 | 请求头超过 16 KB |
| 500 | 服务端处理异常 |
| 503 | 服务未运行或暂无可用画面帧 |

### 2.4 `GET /status`

响应体为单行 JSON：

```json
{"running":true,"frames":17,"port":8080,"address":"http://192.168.1.100:8080"}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `running` | boolean | 是否处于共享中 |
| `frames` | number | 已生成并推送的帧数（自本次共享开始累计） |
| `port` | number | HTTP 服务监听端口，未启动时为 `0` |
| `address` | string | 浏览器访问地址，未启动时为空字符串 |

### 2.5 画面帧语义

* 帧为完整 JPEG（非分块、非 multipart），浏览器通过 `<img>` 轮询 `/frame.jpg?t=<timestamp>` 显示。
* 轮询间隔建议 **300 ms**（约 3 fps），Phase 1 只保证链路可用，不保证流畅度。
* 服务端**按需取帧**：仅当最近 3 秒内有过帧请求时才采集与编码，避免无观众时空转耗电。
* 无帧（例如录屏授权未完成、设备不支持采集）时返回 `503`，浏览器应保留上一帧并提示「等待画面…」。

---

## 3. WebSocket 标注协议（Phase 2）

### 3.1 连接与握手

* 地址：`ws://<局域网IPv4>:<端口>/ws?code=<6位配对码>&role=browser`
* 配对码也可通过请求头 `x-airboard-code: <6位配对码>` 传递（优先级高于 Query）；两者同时存在时以请求头为准。
* 使用标准 HTTP/1.1 Upgrade 完成 RFC 6455 握手：

```
GET /ws?code=482913&role=browser HTTP/1.1
Host: 192.168.1.100:8080
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Key: <base64-rand>
Sec-WebSocket-Version: 13
```

* 服务端实现要点（HarmonyOS 无 WebSocket 服务端 API）：
  * 校验 `Upgrade: websocket`、`Sec-WebSocket-Version: 13`；
  * 计算 `Sec-WebSocket-Accept = base64(sha1(Sec-WebSocket-Key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))`；
  * 返回 `101 Switching Protocols`；
  * 之后按 RFC 6455 解析帧（客户端帧必须带掩码，服务端帧不带掩码）。
* **仅支持文本帧（opcode 0x1）承载 JSON**；二进制帧、分片帧在 Phase 2 不接受（收到直接关闭）。
* 单条消息上限 **64 KB**，超出关闭连接（`1009`）。
* 心跳：服务端每 15 秒发送 `ping`，30 秒无 `pong` 视为断线并清理连接。
* 认证失败返回 HTTP `401`（握手阶段）或关闭码 `1008`（握手后），浏览器需重新输入配对码。

### 3.2 配对码

* 6 位数字（`000000`–`999999`），由 App 在每次「开始共享」时随机生成，展示在首页。
* 一次共享周期内有效；「停止共享」后立即失效。
* 浏览器连接时通过查询参数 `code` 传入；服务端校验通过后才允许建立 WebSocket。

### 3.3 消息信封

所有 JSON 消息统一使用如下信封：

```json
{
  "v": 1,
  "type": "draw_move",
  "seq": 12,
  "ts": 1765680000123,
  "data": { }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `v` | number | 是 | 协议版本，当前固定 `1` |
| `type` | string | 是 | 消息类型，见 3.4 / 3.5 |
| `seq` | number | 是 | 客户端自增序号（每连接独立，从 1 开始），用于排序与去重 |
| `ts` | number | 是 | 发送端毫秒时间戳 |
| `data` | object | 是 | 各类型对应的负载，无负载时传 `{}` |

* 收到未知 `type` 时：忽略并可选回 `error`（`UNKNOWN_TYPE`），不得断开连接（向前兼容）。
* 收到非法 JSON 或缺字段时：回 `error`（`INVALID_PAYLOAD`），不断开连接。

### 3.4 浏览器 → App

#### 3.4.1 画笔开始 `draw_start`

```json
{
  "v": 1, "type": "draw_start", "seq": 1, "ts": 1765680000123,
  "data": {
    "strokeId": "s-1",
    "tool": "pen",
    "color": "#FF3B30",
    "lineWidth": 4,
    "refWidth": 1080,
    "point": { "x": 0.3125, "y": 0.2014 },
    "pointerId": 0
  }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `strokeId` | string | 是 | 一笔的唯一标识，客户端生成（建议 `s-<自增>`），长度 ≤ 64 |
| `tool` | string | 是 | `pen` / `eraser` / `rect` / `arrow` / `ellipse` |
| `color` | string | 是 | `#RRGGBB` 或 `#RRGGBBAA`，`eraser` 时忽略 |
| `lineWidth` | number | 是 | 线宽，单位为 **参考宽度 1080 px 下的像素**，范围 1–64 |
| `refWidth` | number | 是 | 线宽参考宽度，固定 `1080`；实际线宽 = `lineWidth × 实际画布宽 / refWidth` |
| `point` | object | 是 | 起点，`{x, y}`，见 3.7 坐标系 |
| `pointerId` | number | 否 | 触摸/鼠标指针 id，默认 `0`，用于多点触控区分 |

* 连续笔画（`pen` / `eraser`）由 `draw_move` 逐点追加；形状笔画（`rect` / `arrow` / `ellipse`）只由起点和终点决定几何，`draw_move` 每次都携带**最新终点**，服务端对该类笔画只保留首尾两点（`points[0]` 为起点，`points[points.length - 1]` 为终点），避免高频移动把点数组撑大。
* 浏览器端橡皮擦默认使用 4 倍画笔线宽（`lineWidth × 4`），App 端按收到的 `lineWidth` 原样渲染，不做特殊处理。

#### 3.4.2 画笔移动 `draw_move`

```json
{
  "v": 1, "type": "draw_move", "seq": 2, "ts": 1765680000150,
  "data": {
    "strokeId": "s-1",
    "points": [
      { "x": 0.3130, "y": 0.2010 },
      { "x": 0.3142, "y": 0.2004 }
    ]
  }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `strokeId` | string | 是 | 必须与最近的 `draw_start` 对应 |
| `points` | array | 是 | 采样点数组，1–32 个；每点 `{x, y}` |

* 采样建议：`pointermove` 中按 rAF 或 ≥16 ms 节流后批量发送，避免高频小包。
* 服务端按 `strokeId` 追加到当前笔画；未收到 `draw_start` 的 `draw_move` 丢弃并记日志。

#### 3.4.3 画笔结束 `draw_end`

```json
{
  "v": 1, "type": "draw_end", "seq": 3, "ts": 1765680000480,
  "data": { "strokeId": "s-1" }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `strokeId` | string | 是 | 结束的笔画标识；服务端随后提交该笔画 |

#### 3.4.4 清空画板 `clear_all`

```json
{
  "v": 1, "type": "clear_all", "seq": 4, "ts": 1765680001000,
  "data": { "scope": "all" }
}
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `scope` | string | 是 | 当前仅支持 `all`（清空全部笔画） |

* 服务端清空本地画布后，`rev`（画布修订号）加 1，并广播 `clear_ack`。
* 若 App 端「允许浏览器标注」关闭，服务端回 `error`（`READONLY`）且不执行。

#### 3.4.5 撤销 `undo`

```json
{ "v": 1, "type": "undo", "seq": 5, "ts": 1765680001300, "data": { "strokeId": "s-1" } }
```

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `strokeId` | string | 否 | 指定要撤销的笔画；缺省撤销该连接最近一笔 |

* 只能撤销**本连接自己**的笔画；指定 `strokeId` 不存在或不属于该连接时静默忽略。
* 服务端移除笔画后向其他浏览器广播 `draw_relay`，`origin` 为 `undo`，仅带 `from` 与 `strokeId`；发起方已在本地移除，不回显。
* 「允许浏览器标注」关闭时回 `error`（`READONLY`）。

#### 3.4.6 心跳响应 `pong`

```json
{ "v": 1, "type": "pong", "seq": 0, "ts": 1765680002000, "data": {} }
```

浏览器收到服务端 `ping` 后必须回 `pong`（`seq` 可为 `0`）。

### 3.5 App → 浏览器

#### 3.5.1 连接就绪 `hello`

```json
{
  "v": 1, "type": "hello", "seq": 1, "ts": 1765680000100,
  "data": {
    "sessionId": "ab12cd34",
    "clientId": "client-2",
    "canDraw": true,
    "rev": 0,
    "frameUrl": "/frame.jpg"
  }
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `sessionId` | string | 本次共享周期标识 |
| `clientId` | string | 服务端为本连接分配的 id，与 `draw_relay.from` 对应；客户端据它区分「自己画的笔画」与「他人笔画」 |
| `canDraw` | boolean | 当前是否允许浏览器标注 |
| `rev` | number | 画布修订号，清空时递增，用于客户端判断是否需要重置画布 |
| `frameUrl` | string | 画面帧地址（Phase 3 可替换为 WebRTC 信令地址） |

`hello` 之后服务端**立即**下发 `state_snapshot`（见 3.5.2），用于新观众同步已有画布。

#### 3.5.2 画布全量快照 `state_snapshot`

新连接鉴权通过后，服务端在 `hello` 之后立即下发一次；内容为当前**有效**笔画（已撤销的不在其中）：

```json
{
  "v": 1, "type": "state_snapshot", "seq": 0, "ts": 1765680000500,
  "data": {
    "rev": 3,
    "strokes": [
      {
        "strokeId": "s-1",
        "from": "client-2",
        "tool": "rect",
        "color": "#4D8DFF",
        "lineWidth": 4,
        "refWidth": 1080,
        "points": [ { "x": 0.2, "y": 0.3 }, { "x": 0.55, "y": 0.65 } ]
      }
    ]
  }
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `rev` | number | 快照对应的画布修订号，客户端应以其覆盖本地 `rev` |
| `strokes` | array | 有效笔画数组，字段与 `draw_start` 一致，额外带 `from`（归属客户端）；连续笔画含全部采样点，形状笔画只含首尾两点 |

* 客户端收到后先**清空本地画布**，再按数组顺序重放，然后继续处理增量 `draw_relay`。
* 归属自己（`from === clientId`）的笔画应归入本地笔画栈，「撤销」才能继续正确指向它们；其余放入远端笔画表，按 `from:strokeId` 索引以支持 `undo` 回放。
* 顺序保证：服务端在同一同步段内依次发送 `hello`、`state_snapshot`，并将该连接标记为就绪；就绪前的增量广播不会发给它，因此快照之后到达的 `draw_relay` 一定是快照之后的增量，不会漏画或重复画。
* 快照可能超过 64 KB（大量连续笔画），帧编码自动使用 126/127 扩展长度；客户端按完整帧解析即可。

#### 3.5.3 标注权限变更 `permission_update`

```json
{ "v": 1, "type": "permission_update", "seq": 2, "ts": 1765680002000, "data": { "canDraw": false } }
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `canDraw` | boolean | `false` 时浏览器应禁用画笔工具栏并提示只读 |

#### 3.5.4 清空确认 `clear_ack`

```json
{ "v": 1, "type": "clear_ack", "seq": 3, "ts": 1765680003000, "data": { "rev": 1 } }
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `rev` | number | 清空后的画布修订号 |

#### 3.5.5 远程描边回放 `draw_relay`

多浏览器同时连接时，App 将某浏览器的笔画转发给其他浏览器（发送者自己不再接收）：

```json
{
  "v": 1, "type": "draw_relay", "seq": 4, "ts": 1765680003200,
  "data": {
    "from": "client-2",
    "origin": "draw_move",
    "strokeId": "s-7",
    "points": [ { "x": 0.4, "y": 0.5 } ]
  }
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `from` | string | 来源客户端 id（服务端分配） |
| `origin` | string | 原始消息类型：`draw_start` / `draw_move` / `draw_end` / `undo` / `clear_all` |
| `strokeId` | string | 笔画标识（`clear_all` 时缺省） |
| 其他字段 | — | 与对应 `origin` 消息的 `data` 字段一致（`draw_start` 会带 `tool`/`color`/`lineWidth`/`refWidth`/`point`）；`undo` 只带 `from` 与 `strokeId`，接收方按 `from:strokeId` 删除本地笔画 |

#### 3.5.6 错误 `error`

```json
{
  "v": 1, "type": "error", "seq": 5, "ts": 1765680004000,
  "data": { "code": "READONLY", "message": "browser drawing disabled by host" }
}
```

| `code` | 含义 | 客户端处理 |
| --- | --- | --- |
| `INVALID_PAYLOAD` | JSON 非法 / 字段缺失 / 坐标越界 | 丢弃该操作，提示一次 |
| `UNKNOWN_TYPE` | 未知消息类型 | 忽略 |
| `AUTH_FAILED` | 配对码错误或已失效 | 断开并重新认证 |
| `READONLY` | 主机已关闭标注权限 | 切换只读态 |
| `TOO_LARGE` | 单条消息超过 64 KB | 降低批量点数后重试 |
| `RATE_LIMITED` | 消息频率过高 | 增大节流间隔 |

#### 3.5.7 心跳 `ping`

```json
{ "v": 1, "type": "ping", "seq": 0, "ts": 1765680005000, "data": {} }
```

### 3.6 典型交互时序

```
浏览器                                App
  |-- HTTP GET /ws?code=482913 ---------->|
  |<-- 101 Switching Protocols ----------|
  |<-- hello {canDraw, rev} -------------|
  |-- draw_start {strokeId, point} ----->|
  |-- draw_move  {points[1..32]} ------->|
  |-- draw_move  {...} ----------------->|
  |-- draw_end   {strokeId} ------------>|
  |<-- permission_update {canDraw:false}-|
  |-- clear_all ------------------------>|
  |<-- clear_ack {rev:1} ----------------|
```

### 3.7 坐标系与缩放

* 坐标使用**归一化值** `x, y ∈ [0.0, 1.0]`，相对「画面内容区域」（浏览器中 `<img>` / `<canvas>` 实际渲染的画面矩形，不含黑边）。
* 原点为内容区域**左上角**，`y` 轴向下。
* 客户端发送前必须除以自身画面矩形宽高；App 端渲染时乘以自身画布宽高：

```
screenX = x * canvasWidth
screenY = y * canvasHeight
actualLineWidth = lineWidth * canvasWidth / refWidth   // refWidth = 1080
```

* 服务端校验：`x`、`y` 必须为有限数且在 `[0, 1]` 内，越界按边界裁剪（不拒绝整条消息）。
* 多设备宽高比差异由归一化坐标自然吸收，**不做**按像素存储。

### 3.8 一致性约束

* 每条连接独立维护 `seq`，服务端按 `seq` 丢弃重复与过期消息（同一 `strokeId` 的 `draw_move` 允许乱序到达，按到达顺序追加）。
* `strokeId` 在单次 `rev` 内唯一；`clear_all` 后客户端必须重置本地笔画表并重新计数。
* 服务端同时最多接受 **4 个**浏览器连接，超出时握手后立即发送 `error`（`RATE_LIMITED`）并关闭。
* 所有画笔数据仅在内存中保留，不落盘、不上传公网。

---

## 4. 版本演进

* `v` 字段用于协议升级；新增字段必须可选且向后兼容，删除/改名字段需提升 `v`。
* Phase 3 若改用 WebRTC 传输画面，`hello.data.frameUrl` 将替换为信令地址，标注协议（第 3 章）保持不变。
