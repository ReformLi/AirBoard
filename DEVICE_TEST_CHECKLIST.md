# AVScreenCapture 真机 / 云真机验证清单

> 目标：验证 HarmonyOS 真机上的屏幕采集链路（授权、真实帧、占位降级解除），并复跑多客户端边界回归。
> 本清单不涉及 Phase 3 低延迟推流代码改动。

## 0. 构建与测试包

- 构建：`devecocli build`
- 产物（未签名）：`entry/build/default/outputs/default/entry-default-unsigned.hap`
- 说明：当前 `build-profile.json5` 未配置 `signingConfigs`，构建输出为 unsigned。真机安装前需在 DevEco Studio 配置签名（Project Structure → Signing Configs → 自动签名 / 团队证书）。
- 已签名后安装运行：`devecocli run --skip-build`
- 设备确认：`devecocli device list`（真机优先进 USB 调试；云真机选择对应实例）

## 1. 授权弹窗

1. 启动 App，点击「开始共享」。
2. 观察系统弹窗：标题「允许“AirBoard”使用你的屏幕？」，含「屏幕隐私保护」勾选项与「不允许 / 允许」按钮。
3. 点「允许」→ 应进入共享态（显示局域网地址与 6 位配对码）。
4. 异常路径：点「不允许」→ 应回退到未共享，App 不崩溃、可再次发起。

> 该弹窗由 AVScreenCapture 会话触发，`module.json5` 中无对应 `requestPermissions` 项，属正常现象。

## 2. 真实帧采集

- 成功日志（tag=`AirBoard`）：`screen capture started: <宽>x<高>`
- 失败日志：`screen capture failed to start, error=<code>`，随后出现 `screen frame source unavailable, falling back to placeholder`。
- 画面验证：在被共享设备上进行可见操作（切换页面、播放动画），浏览器画面应实时变化，而非静止占位图。

## 3. `/frame.jpg` 是否更新

端口转发（真机）：`hdc fport tcp:18080 tcp:8080`，或同局域网直接访问 `http://<手机局域网IP>:8080`。

连续抓取并比对哈希（PowerShell）：

```powershell
curl -s -o f1.jpg http://127.0.0.1:18080/frame.jpg
Start-Sleep -Milliseconds 500
curl -s -o f2.jpg http://127.0.0.1:18080/frame.jpg
Get-FileHash f1.jpg
Get-FileHash f2.jpg
```

预期：画面有变化时两帧哈希不同；文件非空且可正常打开为 JPEG。

## 4. 占位降级是否解除

- 模拟器现状（已实测）：页面显示「画面源不可用」，帧计数 = 1（占位帧）——模拟器不支持 AVScreenCapture，属预期降级。
- 真机预期：授权成功后不再显示「画面源不可用」，帧计数随浏览器轮询增长，`errorCode = none`。
- 判定：若真机仍显示「画面源不可用」，查日志中 `screen capture failed to start` 的 error code 定位原因。

## 5. 日志抓取命令

```bash
# 实时跟踪应用日志
devecocli log --bundle-name com.hpu.airboard --keyword AirBoard --level I --follow

# 仅最近错误
devecocli log --bundle-name com.hpu.airboard --level E --keyword AirBoard --tail 200
```

关键日志：`sharing started at ...`、`screen capture started:`、`ws client connected`、`failed to complete ws handshake`、`no screen frame captured in time, falling back to placeholder frame`。

## 6. 多客户端 / 边界回归（真机沿用）

```bash
hdc fport tcp:18080 tcp:8080
node tools/relay-regression.js --host 127.0.0.1 --port 18080 --code <配对码> --timeout 8000
```

预期：`ALL PASS (50 checks)`（含快照/增量竞态、橡皮擦跨端/撤销/快照一致、断线重连不重复不丢失、126/127 扩展长度大快照）。

## 7. 本次回归记录

- 设备：模拟器 `Pura 90`（HarmonyOS 6.1.1，`127.0.0.1:5555`）
- 授权弹窗：正常出现且可点「允许」。
- 帧源：模拟器降级为占位（「画面源不可用」，1 帧），符合预期。
- relay 回归：`ALL PASS (50 checks)`。

## 8. 执行步骤（端到端）

> 顺序：签名/构建 → 安装启动 → 授权弹窗 → 日志确认真实帧 → UI 帧计数增长 → `/frame.jpg` 双帧哈希不同 → relay 回归 `ALL PASS (50 checks)` → 回填第 7 节记录。

### 8.1 准备安装包与签名

1. 连接云真机/真机（DevEco Studio → Device Manager 选择云真机，或 USB 连接开启调试的真机）。
2. 确认设备可见：

   ```bash
   devecocli device list
   ```

3. 配置签名（二选一）：
   - **自动签名**：DevEco Studio → File → Project Structure → Signing Configs → 勾选 *Automatically generate signature*（需登录华为账号；云真机会自动加入调试证书）。
   - **手动签名**：准备 `.p12`（密钥库）+ `.cer`（证书）+ `.p7b`（Profile），在 Signing Configs 中填入并指定 Profile。
4. 构建：

   ```bash
   devecocli build
   ```

   - 未签名产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`
   - 配置签名后产物：`entry/build/default/outputs/default/entry-default-signed.hap`（`entry/build/` 已忽略，切勿提交仓库）。
5. 校验：云真机/真机通常**不能安装 unsigned**，请确认使用 `entry-default-signed.hap`。

### 8.2 云真机安装、授权、抓日志

1. 安装并启动：

   ```bash
   devecocli run --skip-build
   ```

   等价手动：`hdc install <signed.hap>` 后 `hdc shell aa start -a EntryAbility -b com.hpu.airboard`。
2. 首页点击「开始共享」→ 出现系统弹窗「允许“AirBoard”使用你的屏幕？」。
3. 点「允许」→ 进入共享态，记录页面的**局域网地址**与**6 位配对码**（异常路径见第 1 节）。
4. 抓日志（tag=`AirBoard`，bundle=`com.hpu.airboard`）：

   ```bash
   devecocli log --bundle-name com.hpu.airboard --keyword AirBoard --level I --follow
   # 仅错误：
   devecocli log --bundle-name com.hpu.airboard --level E --keyword AirBoard --tail 200
   ```

   关键日志：`sharing started at ...`、`screen capture started: <w>x<h>`。

### 8.3 真实帧与占位降级判定

1. **日志**：出现 `screen capture started: <宽>x<高>`；**不应**出现 `screen capture failed to start, error=...` 或 `... falling back to placeholder`。
2. **UI**：不再显示「画面源不可用」，帧计数随浏览器轮询增长（>1）。
3. **/frame.jpg 更新**（端口转发后连续抓两帧比哈希）：

   ```bash
   hdc fport tcp:18080 tcp:8080
   curl -s -o f1.jpg http://127.0.0.1:18080/frame.jpg
   Start-Sleep -Milliseconds 500
   curl -s -o f2.jpg http://127.0.0.1:18080/frame.jpg
   Get-FileHash f1.jpg; Get-FileHash f2.jpg
   ```

   预期：画面变化时哈希不同；文件非空、可打开为 JPEG；设备上操作界面时浏览器画面应实时同步变化（而非静止占位图）。
4. 若仍降级：按日志中 `error=<code>` 定位 AVScreenCapture 启动失败原因（详见第 4 节）。

### 8.4 relay-regression 运行与判定

1. 确保 App 处于共享态，拿到配对码。
2. 端口转发（真机/云真机，若云机网络隔离仍可用 `hdc fport`）：

   ```bash
   hdc fport tcp:18080 tcp:8080
   ```

   `hdc` 位置：`<DEVECO_HOME>\sdk\default\openharmony\toolchains\hdc.exe`。
3. 运行回归（Node 16+，DevEco 自带 Node 可用）：

   ```bash
   node tools/relay-regression.js --host 127.0.0.1 --port 18080 --code <配对码> --timeout 8000
   ```

4. 判定：末尾输出 **`ALL PASS (50 checks)`**，且 §12–§15 全绿（快照/增量竞态不丢不重、橡皮擦跨端/撤销/快照一致、重连不重复不丢失、126/127 大快照）。
   - 若 `fport` 不可用：在能直连设备局域网 IP 的主机上，用 `--host <手机IP> --port 8080` 运行。
5. 清理转发：`hdc fport rm tcp:18080`。

### 8.5 建议验收顺序

签名/构建 → 安装启动 → 授权弹窗 → 日志确认 `screen capture started` → UI 帧计数增长 → `/frame.jpg` 双帧哈希不同 → relay 回归 `ALL PASS (50 checks)` → 记录结果到第 7 节。
