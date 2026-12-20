# Macast V2（工程名 MacastSwift）

> 2026-12-20 起应用名为 **Macast V2**（bundle：`build/Macast V2.app`，CFBundleName/DisplayName = `Macast V2`，版本 0.2.1），图标为自绘 A 版（`Assets/AppIcon.icns`），**2026-12-20 正式发布 v0.2.1**，DLNA friendlyName 默认 `Macast V2(<主机名>)`，server 头 `MacastV2/0.2`；代码/目录名仍是 MacastSwift。

纯 Swift 原生 macOS DLNA 投屏接收端（菜单栏 App）——Macast 的 Swift 重写。

## 下载安装（2026-12-20 正式发布 · v0.2.1）

- **GitHub Releases**：<https://github.com/zlizpro/MacastSwift/releases/latest>
  - 产物：`MacastV2-0.2.1-macOS-arm64.zip`、`MacastV2-0.2.1-macOS-arm64.dmg`（Apple Silicon · macOS 14+）
- **安装**：zip 解压后把 `Macast V2.app` 拖进 `/Applications`（或打开 dmg 拖进 Applications），启动后看菜单栏图标
- **签名**：ad-hoc（无 Apple Developer ID、未 notarize）→ 从网络下载首次打开若被 Gatekeeper 拦截：右键 → 打开；或 `xattr -dr com.apple.quarantine "/Applications/Macast V2.app"`
- **数据目录**：`~/Library/Application Support/MacastSwift/`（settings.json · castcache/ · watch_later/ · live.m3u8 · scripts/），日志 `~/Library/Logs/MacastSwift.log`、`cast-receiver.log`
- **许可**：GPLv3（见 `LICENSE`）；DLNA 协议为 Macast（xfangfang/Macast）的 Swift 重写，XML 描述文件 clean-room 手写
- **更新日志**
  - **v0.2.1（2026-12-20）**：内嵌 HTTP 服务器支持 HTTP/1.1 keep-alive（之前每个响应 `Connection: close` 后关连接 → 手机复用连接时断开重投的 SOAP 请求静默丢失）；照片重投同一 URL 时命中缓存文件并重新显示（之前被去重静默跳过 → 重投照片不弹窗）；检查更新改读 `releases/latest` 跳转（避开 api.github.com 限流）；解析失败连接写 `HTTP drop from …` 日志
  - v0.2.0（2026-12-20）：首个正式版

- **协议**：DLNA/UPnP（AVTransport:1 / RenderingControl:1 / ConnectionManager:1，SOAP 控制 + GENA 事件 + SSDP 发现）
- **播放器**（设置 → 播放 / 菜单栏弹层里都能切）：内嵌 MPV (libmpv) · 外部 mpv · IINA（iina-cli + mpv IPC）· 浏览器 · 直播列表
- **URL headers**：支持 `url##|Referer=http%3A%2F%2F...&User-Agent=...`（Bolan-IINA 语法）→ mpv/IINA 的 `http-header-fields`
- **直播**：可编辑的 M3U8 频道表（`~/Library/Application Support/MacastSwift/live.m3u8`），菜单栏弹层下拉选频道
- **壳**：SwiftUI `MenuBarExtra` 弹层 + `Settings` 设置窗（5 页签：通用/播放/直播/协议/关于）
- **零第三方依赖**：只有 Foundation + Darwin（自写 POSIX HTTP/1.1 服务器 + BSD socket 组播）
- **要求**：macOS 14+，swift 6.x 工具链

> 开发方案：`~/.hermes/plans/2026-12-19_1705-macastswift-dev-plan.md`
> UI 草图：`~/wiki-tech/attachments/MacastSwift-mockup-v1.html`

## 目录

```
Sources/MacastSwift/
  MacastSwiftApp.swift   @main · MenuBarExtra + Settings scene · AppDelegate（SIGTERM 清理）
  AppModel.swift         @MainActor 装配：HTTP/SSDP/引擎/DLNACore/GENA；设置变更、播放控制
  MenuBarView.swift      菜单栏弹层（状态、地址、停止/开始投屏、正在播放、设置/复制地址/退出）
  SettingsView.swift     设置窗：通用 / 播放 / 直播 / 协议 / 关于
  SSDP.swift             UDP 1900 组播（SO_REUSEPORT 共存）、M-SEARCH→200 OK、alive/byebye
  HTTPServer.swift       POSIX HTTP/1.1：GET/POST/SUBSCRIBE/UNSUBSCRIBE，一连接一请求
  Router.swift           路由：/description.xml、/dlna/*.xml、/{Svc}/action、/{Svc}/event
  SOAP.swift             SOAP 解析（XMLParser）+ Response/Fault 构造
  Descriptions.swift     description.xml + 3 份 SCPD（按 UPnP 规范手写，clean-room）
  DLNACore.swift         actor 状态机：各 action 处理、播放器事件回写、GENA 快照
  GENAEventPump.swift    订阅表、初始事件(SEQ 0)、LastChange/RCS/CM NOTIFY、续订/退订
  Playback.swift         PlaybackEngine 协议
  MPVProcessEngine.swift mpv 子进程 + JSON IPC（observe_property、loadfile -1 options 新签名）；backend=.iina 时走 iina-cli
  URLHeaderParser.swift   `url##|k=v&…` → (clean url, http-header-fields)；UA 放最后（IINA workaround）
  BrowserEngine.swift    浏览器渲染：NSWorkspace.open + 可选复制链接
  LivePlaylist.swift     直播 M3U8 解析 / 默认模板 / 文件路径
  CastService.swift      外挂 Go cast-receiver（Google Cast v2 接收，协议开关注入）
  Localization.swift     L.t(zh, en) 双语助手（settings.language: system|zh|en）
  NVA.swift              NVA/哔哩必连：NVAManager（poll 线程、ping、广播、自动下一集）+ NVAClient（二进制帧解析、命令处理）
  BiliAPI.swift          B 站 TV API：card/view_v2（标题+分集）、x/tv/playurl（appkey+ts+md5 签名）、同步 HTTP GET
  NVADanmaku.swift       弹幕：comment.bilibili.com/<cid>.xml（raw deflate 兜底）→ ASS（638×447，顶部/底部/滚动）
  LibMPVEngine.swift     内嵌引擎：libmpv 句柄 + mpv_render_context(OpenGL) + 事件线程 + 窗口/HUD 联动
  PlayerWindow.swift     播放窗：NSOpenGLView(GL) + SwiftUI HUD（标题条、进度、⏸/⏹/音量/⛶/✕）
  Models.swift / SettingsStore.swift（含 PlayerKind）/ NetworkInterfaces.swift / Log.swift
Sources/CLibMPV/         C 头模块（client.h / render.h / render_gl.h + module.modulemap），链接 Homebrew libmpv
Assets/                  AppIcon.icns（Macast 原图标）、cast-receiver（17MB Go 二进制，开发期从 ~/Macast-arm64-build 拷入）
Scripts/
  make_app.sh            swift build → build/Macast V2.app（Info.plist + AppIcon.icns + cast-receiver + mpv.app + Frameworks 里的 libmpv 50 个 dylib + ad-hoc 签名），--run 启动
  msearch_probe.py       M0 探针：M-SEARCH → 200 OK → GET description.xml 校验（按 uuid 过滤）
  sim_client.py          模拟手机全套：SOAP 控制 + GENA 订阅/收事件（31 项断言）
  nva_client.py          模拟云视听小电视 NVA 客户端：发现/SETUP/二进制命令/广播/真实 B 站播放（52 项断言，--auto-next 加 6 项）
  align_client.py        与原版 Macast 对齐验收：DLNA 新增动作 + GENA Direction + SetAVTransportURI 自动起播 + Web 管理页/API（24 项断言）
  media_server.py        支持 Range(206) 的测试媒体服务器（给 mpv 拉视频）
```

## 运行 / 验证

```bash
cd ~/dev/MacastSwift
./Scripts/make_app.sh --run          # 构建 .app 并 open 启动（自动清掉旧实例与旧 mpv）
python3 Scripts/msearch_probe.py     # SSDP 发现 + description
tail -f ~/Library/Logs/MacastSwift.log

# 模拟手机全套验收（需先起媒体源）
python3 Scripts/media_server.py --port 18080 --file build/test.mp4 &
python3 Scripts/sim_client.py --media http://127.0.0.1:18080/test.mp4

pkill -TERM -f 'Macast V2.app/Contents/MacOS/MacastSwift'   # 优雅退出（byebye + 杀 mpv）
```

- 设置文件：`~/Library/Application Support/MacastSwift/settings.json`
- 日志：`~/Library/Logs/MacastSwift.log`
- mpv 解析顺序：`Contents/Resources/mpv.app/...` → `/Applications/Macast.app/Contents/Resources/mpv.app/...` → `/opt/homebrew/bin/mpv`

## 2026-12-19 验收结果

| 里程碑 | 结果 | 证据 |
|---|---|---|
| M0 发现 | ✅ | `SO_REUSEPORT=ok` 绑定 1900；`msearch_probe`: ST=MediaRenderer:1 → spike=1、ssdp:all → spike=6；description 200/1915B；局域网真实设备（192.168.0.100）ssdp:all 被发现并全部应答（日志 17:14:11） |
| M1 SOAP+GENA | ✅ | `sim_client.py`: **31 passed, 0 failed**。SUBSCRIBE ×3 → SID + 初始 NOTIFY(SEQ 0)；SetAVTransportURI → Play → Pause → Seek(00:00:08) → Stop 全过；SetVolume 55 / SetMute 1 读回一致；GENA 收到 TransportState=PLAYING/STOPPED、Volume=55 |
| M2 mpv 真播 | ✅ | `GetPositionInfo` RelTime `0:00:02 → 0:00:05` 前进；mpv IPC 读回 `media-title=test.mp4`、`duration=30.0`、`time-pos 1.4 → 3.48`、`hwdec-current=videotoolbox`；mpv 播放窗由 mpv 自身创建 |
| 清理 | ✅ | `pkill -TERM` → 日志 `SSDP byebye sent` / `mpv shutdown` / `stopSync done`；app 与 mpv 进程均归零 |
| M3 UI | ✅ | SwiftUI MenuBarExtra + Settings 5 页签；`LSUIElement` + `NSLocalNetworkUsageDescription`；弹层新增「播放器」下拉与「直播频道」下拉 |
| M3.5 插件融合 | ✅ | **外部 mpv**：`sim_client` 31/31；**IINA**：同一套 sim 31/31（`iina-cli --no-stdin --keep-running --mpv-input-ipc-server --mpv-start=0 <url>` → IPC connected → PLAYING）；**浏览器**：日志 `browser engine: open http://127.0.0.1:18080/test.mp4 autoCopy=true` + `pbpaste` 读回同 URL；**headers**：`##|X-Test=abc123&Referer=…&User-Agent=MyUA%2F1.0` → 媒体服务器收到 `UA='MyUA/1.0' X-Test='abc123' Referer='http://example.com/'` 并 PLAYING；**直播**：`live.m3u8` 164 频道加载、`playFromUI` → mpv 播放、RelTime 3s→5s、TrackMetaData 含频道名 |
| M4 内嵌 libmpv | ✅ 2026-12-20 | `sim_client` **31/31**（libmpv 引擎）；Pause 冻结时间 `2s→2s`、恢复后 `4s`；窗口截图 OCR 出「流浪地球2.mkv — 来自 DLNA / 暂停 / 停止 / 全屏 / 关闭 / 0:00:09 / 0:00:30」；画面为 ffmpeg testsrc 彩色内容（GL 渲染成功）；AX 驱动 HUD 按钮实测：暂停→PAUSED_PLAYBACK、再按→PLAYING、全屏→`AXFullScreen=true`→再按 `false`、停止→STOPPED+窗口隐藏、✕关闭→STOPPED+隐藏、再投屏窗口重现；播放中 `osascript quit` → `applicationWillTerminate` → `libmpv shutdown` 干净退出；日志 0 ERR |

### 踩过的坑（已修）

- `readAvailable()` 必须在 `EAGAIN` 时 `break`（否则在非阻塞 socket 上死循环卡死串行队列）；socket 必须先 `fcntl(O_NONBLOCK)`。
- `sim_client` 里 `python -m http.server` 不支持 Range → mpv 报 “Cannot seek backward in linear streams”，用 `Scripts/media_server.py`（206 支持）。
- 应用被 `SIGTERM` 杀死时默认不会调用异步 `engine.shutdown()` → 残留 mpv 进程；改为 `AppDelegate` 信号源同步清理（`shutdownSync`）。
- mpv ≥0.40 `loadfile` 必须 `["loadfile", url, "replace", -1, {"start": "0"}]`。
- GENA 回调 URL 需校验 scheme/host（否则相对 URL 也能进订阅表）。
- **mpv 退出后 IPC fd 变 EOF**：DispatchSourceRead 在 EOF 的 fd 上会无限触发 → 一个核 100% CPU 卡死 mpv 队列（2026-12-20 实机复现：mpv 被关掉后 app 飙到 99% CPU、退出按钮也没反应）。修：`readAvailable` 读到 `n==0` → `connectionLostIfNeeded()` 取消 source 并关闭 fd。
- **mpv 没了要能自愈**：`Process.terminationHandler` → 上报 `.idle`、0.4s 后自动重启 mpv；`load()` 在 `fd < 0` 时把请求暂存 `pendingLoad`，连上 IPC 后补发 `loadfile`。
- **退出三路统一走 `stopSync()`**：菜单「退出」按钮 → `AppModel.quitNow()`（同步清理后 `exit(0)`，`NSApp.terminate(nil)` 在 MenuBarExtra 弹层里不可靠）；`applicationWillTerminate`（Cmd+Q / AppleScript quit）；`SIGTERM/SIGINT` 信号源（pkill）。三路都会发 ssdp:byebye、mpv quit/terminate、关 HTTP 服务。
- **IINA 启动必须带 `--no-stdin`**：由 App 拉起时 stdin 不是 tty，iina-cli 会自动进入 `--stdin` 管道模式、忽略命令行里的 URL 参数 → IINA 起来但 idle（IPC 连上了却 `idle-active=true`）。加 `--no-stdin` 后正常播放。IINA 不走 `--idle` mpv 常驻：按需在第一次 `load()` 时带 URL 启动（`--mpv-start` / `--mpv-http-header-fields` 只能启动时给）。
- **libmpv 的 `pause` 不能用 `mpv_command(["set_property","pause","no"])`**：mpv 0.42 返回 `invalid parameter`；改用 `mpv_set_property_string(h, "pause", "yes"/"no")`（mute/volume 同理）。HUD 的播放/暂停用 `mpv_command_string(h, "cycle pause")`。
- **libmpv 渲染**：`mpv_render_context_create` 传 `MPV_RENDER_API_TYPE_OPENGL` + `mpv_opengl_init_params{get_proc_address(dlsym OpenGL.framework), ctx}`；`NSOpenGLView`（3.2 core，`wantsBestResolutionOpenGLSurface`）在 `draw(_:)` 里 `mpv_render_context_render`（`MPV_RENDER_PARAM_OPENGL_FBO fbo=0`, `FLIP_Y=1`，w/h 要乘 `backingScaleFactor`）后 `flushBuffer()`；`mpv_render_context_set_update_callback` 里 dispatch main → `glView.needsDisplay = true`。mpv 事件线程 `mpv_wait_event(h, 0.25)`。
- **HUD 叠在 NSOpenGLView 上**：`container(NSView).wantsLayer=true` → 先 `addSubview(glView)` 再 `addSubview(NSHostingView(rootView: PlayerHUDView))`；macOS 27 实测可显示、AX 可读到「暂停/停止/全屏/关闭」按钮并可 AXPress 驱动。
- **HUD 不能有整条黑底条（2026-12-20 哥反馈「画面上下有两块黑边」）**：顶部标题改成纯文字+阴影（无背景），底部控制条用透明→黑的 LinearGradient scrim 取代实色 Black 0.6 底；并且 HUD 3 秒无鼠标活动自动隐藏（`hud.controlsVisible` + opacity 动画；`NSEvent.addLocalMonitorForEvents(.mouseMoved/.leftMouseDragged/.scrollWheel/.leftMouseDown)` 触发 `revealControls()`；暂停时/鼠标在底部 110pt 内保持显示；窗口重现时 reveal）。验证：cast 后 1s OCR 有按钮 → 移开鼠标 4s 后 OCR 只有标题栏（HUD 隐藏、顶部像素从暗条变回视频亮色 24→43）→ CGEvent mouseMoved 进入窗口 HUD 重现 → SOAP Pause 也会 reveal（显示「▶ 播放」）。注意 `CGWarpMouseCursorPosition` 不产生 mouseMoved，测试要用 `CGEvent(mouseEventSource:mouseType:.mouseMoved).post(tap:.cghidEventTap)`。
- **libmpv 依赖**：链接 Homebrew 的 `/opt/homebrew/opt/mpv/lib/libmpv.2.dylib`（install_name 是绝对路径，直接能用），它再依赖 `/opt/homebrew/opt/ffmpeg|libass|libplacebo|…` 等 brew 库 → 本机开发版直接可用；分发时要 bundle 这些 dylib 或静态链接（未做）。
- **URL headers 语法**：`##|` 后按 `&` 拆、`=` 拆 key/value，value 做 percent-decode（`+`→空格）；`User-Agent` 放 fields 最后（IINA 的 mpv 只有放最后才生效）；没有显式 UA 时补 bolan 的默认移动 UA；没有 `##|` 则完全不设 `http-header-fields`（保持 mpv 默认 UA）。

## 播放器切换 / 直播 / headers 用法（2026-12-20）

- **设置 → 播放 → 播放器**（或菜单栏弹层「播放器」下拉）：
  - `内嵌 MPV (libmpv)`：进程内 libmpv，画面经 `mpv_render_context(OpenGL)` 画进自建窗口；窗口顶部「标题 — 来自 DLNA」，底部 HUD：进度条+时间、⏸暂停/⏹停止、音量、⛶全屏、✕关闭（关闭 = 停止播放并隐藏窗口，不退出 App；手机 Stop/视频播完也会自动隐藏）；再投屏窗口重现
  - `外部 mpv`：mpv 子进程常驻 idle，IPC 发命令
  - `IINA`：第一次投屏时 `iina-cli --no-stdin --keep-running --mpv-input-ipc-server --mpv-start=0 <url>` 启动 IINA，之后的命令走同一个 JSON IPC
  - `浏览器`：系统默认浏览器打开 URL；「同时复制链接」开关（`webAutoCopy`，默认开）
  - `直播列表`：mpv 引擎 + 菜单栏弹层的「直播频道」下拉
- 内置引擎要求本机装了 Homebrew 的 `mpv`（提供 libmpv）；外部 mpv/IINA 路径不变。
- **设置 → 直播**：直接编辑 `live.m3u8` 文本（保存即重载）。标准写法：
  ```
  #EXTM3U
  #EXTINF:-1,频道名
  http://example.com/live.m3u8
  ```
  默认文件预填了 iptv-org 的中国频道表（164 个）；空文件时自动写入模板。
- **headers**：把 `##|k=v&k2=v2` 拼在投屏 URL 尾巴上发给设备即可，例如
  `http://host/video.mp4##|Referer=http%3A%2F%2Fexample.com%2F&User-Agent=MyUA%2F1.0`
  → mpv/IINA 设 `http-header-fields=Referer: http://example.com/,User-Agent: MyUA/1.0`。
- 新增 settings 字段：`player`（mpv/iina/browser/live）、`webAutoCopy`（旧 settings.json 缺字段也能读，`decodeIfPresent`）。
- 测试钩子：`MACASTSWIFT_DEBUG=playlive0` 启动二进制 → 1.2s 后自动播放直播列表第 0 个频道（端到端测试用）。

## 2026-12-20 方案补齐（全部实现）

- **分发打包**：`make_app.sh` 现在把 `mpv.app`（外部 mpv 引擎）拷进 Resources；把 libmpv + 它的全部 Homebrew 依赖（50 个 dylib，BFS 追踪 `/opt/homebrew/*` 与 `@rpath/*` 两种引用）拷进 `Contents/Frameworks`，`install_name_tool` 全改 `@loader_path`/`@rpath`，主程序 `-add_rpath @executable_path/../Frameworks`，逐个 ad-hoc 重签；`cast-receiver` 进 `Resources/bin/`。App 自包含（190MB），不再依赖 /opt/homebrew 运行时。
- **设置补齐**（`AppSettings` 新增字段，`decodeIfPresent` 兼容旧文件）：
  - `startAtLogin` → `SMAppService.mainApp.register()/unregister()`（通用页 Toggle）
  - `port` → 端口 Picker 自动(0)/固定（固定时带数字输入框，改后重启服务）
  - `playerWindowSize`(small 640×360 / standard 960×540 / large 1280×720) + `playerWindowPosition`(center/topRight/topLeft/bottomRight/bottomLeft) → `PlayerWindowController.applyGeometry`，即时生效
  - `menuBarIconStyle`(color/template) → 菜单栏图标彩色/单色 `isTemplate`
  - `language`(system/zh/en) → `L.t(zh,en)` 双语（菜单栏弹层/设置窗/HUD/transportLabel）
  - 通用页「本地网络权限」状态行（服务运行中显示 已授权 ✓）
  - 弹层「接收协议」下拉：DLNA / DLNA + Cast（等价切 castEnabled）
  - `mpvPath` → 播放页 mpv 路径输入框（空=自动），外部 mpv/live 引擎重建
  - 正在播放来源：`peerIP` 由 Router 传入 DLNACore → `来自 DLNA · 192.168.x.x`
- **协议细节**：`SetNextAVTransportURI` 生效（EOF 自动切到 nextURI：`startNextIfAny()`；`autoAdvancing` 标志压掉切换瞬间 mpv idle→STOPPED；重建 `ended(reason:"redirect")` 不置 STOPPED）；`Next` 切下一集、`Previous` 回到开头
- **Google Cast**：`CastService` 拉起 `cast-receiver -name <friendlyName> -id <uuid> -port 8009..8020 自动找空闲 -forward-url http://127.0.0.1:<httpPort>/cast-forward -dashboard 0`；Router 新增 `POST /cast-forward`（JSON `{action:load|stop,url,title}` → `core.playFromUI` / Stop）；协议页 Toggle + 弹层协议下拉；`castPort` 显示运行端口
- **关于页**：检查更新（GitHub releases API，失败/无发布给提示）、GPLv3 许可说明 + 链接
- **踩坑**：cast-receiver 会把 `cert.pem` 写进 **cwd**，从 app 拉起时 cwd=/（只读）→ 启动即退 1；设 `Process.currentDirectoryURL = ~/Library/Application Support/MacastSwift` 解决（日志 `~/Library/Logs/cast-receiver.log`）。libmpv 的 brew 依赖里有 `@rpath/libbrotlicommon.1.dylib` 这类非绝对路径引用，BFS 必须同时跟踪 `@rpath/*`（去 /opt/homebrew/lib 或 opt/*/lib 找同名文件）；`brew_find` 兜底。

## 2026-12-20 NVA「哔哩必连」（M5 完成）

- **设置**：`AppSettings.nvaEnabled`（默认 off，当前机器已开）；协议页「哔哩必连（NVA）」Toggle；弹层「接收协议」下拉 4 档：`DLNA` / `DLNA + Cast` / `DLNA + NVA` / `DLNA + Cast + NVA`。开启后 description.xml 变为 B 站品牌字段（manufacturer=Bilibili Inc.、modelDescription=云视听小电视、`X_brandName/hostVersion 25/ottVersion 106400/channelName/capability 254`）+ `NirvanaControl:3` 服务；关闭则与原 DLNA 描述完全一致。
- **HTTP 适配**（HTTPServer.swift）：请求行协议 token 为 `NVA/1.0` 时响应也用 `NVA/1.0`，所有响应 echo `Session`/`UUID: uuid:…`/`NvaVersion: 1`；`SETUP`/`RESTORE`/`STARTRESTORE` 任何方法响应 200 后通过 `HTTPResponse.handoff` 把原始 socket 交给 NVAManager（不再 close）。
- **二进制长连接**（NVA.swift，big-endian）：`PING e4 00 u32 counter`（1s，manager 轮询线程发）；`SEND_CMD e0 02|03 u32 01 07 "Command" u8 u8[len] [u32 u32[len]]`；`RET_CMD c0 00|01 u32 [u32 u32[len]]`。`poll()` 监听全部客户端 fd，帧解析按字节游标防半包；命令在每连接串行队列执行（不阻塞心跳）。
- **命令**：GetVolume→RET{volume}；SetVolume；Pause/Resume/Stop（RET + core.handle）；SendDanmaku（RET + OSD「暂未支持弹幕：…」）；SwitchDanmaku→`sub-visibility`；SwitchSpeed→mpv `speed`（不 RET，走 SpeedChanged 广播）；SwitchQn→按新 qn 重新 playurl 并从当前进度续播；Play（aid/cid/oid/epId/roomId/accessKey/contentType/seasonId/seekTs…→签名 playurl→nvaPlay）；PlayUrl（解析 `?nva_ext={ver,content}` 并起播）；Seek→OnProgress + engine seek。
- **广播**：OnPlayState 3(加载)/4(播放)/5(暂停)/6(无媒体)/7(停止)、PLAY_SUCCESS（每次进入播放只发一次）、OnProgress{duration,position}（DLNACore 秒级去重触发）、OnDanmakuSwitch{open}、OnEpisodeSwitch{playItem{aid,cid,contentType,epId,seasonId},qnDesc,title}、OnQnSwitch qnDesc、SpeedChanged{currSpeed,supportSpeedList:[0.5,0.75,1,1.25,1.5,2]}。NO_MEDIA_PRESENT → 自动播下一集（`playList`+`playIndex` 来自 card/view_v2）。
- **引擎扩展**：PlaybackEngine 新增可选方法 `setSpeed / setSubtitleFile(sub-add select) / setSubtitleVisibility / showText / setTitle`；LibMPVEngine 与 MPVProcessEngine 均已实现（内嵌与外挂 mpv 都验证）。
- **重连**：同 uuid 同 session 的 SETUP/RESTORE 复用原 client 对象（换 socket、counter 归零、状态保留）；同 uuid 不同 session（App 重启）丢弃旧连接新建；RESTORE 会给所有在线客户端重推 play_state。
- **弹幕**：`comment.bilibili.com/<cid>.xml`（服务器回 `Content-Encoding: deflate` raw deflate，URLSession 偶发不自动解 → 用 Compression `COMPRESSION_ZLIB` 兜底）→ 按 Macast DanmakuManager 逻辑生成 638×447 ASS（顶部 an8 / 底部 an2 / 滚动 move+fs18/fs36，颜色转 `\c&HBBGGRR&`，白字走 dark 样式）→ 写到 `~/Library/Application Support/MacastSwift/macast.ass` → `sub-add select`。
- **实测**（`Scripts/nva_client.py`）：内嵌 libmpv **52 passed, 0 failed**（含真 B 站 playurl 签名 + 真流播放 + SwitchQn 换清晰度续播 + 弹幕 1200 条转 ASS）；`--auto-next` **51 passed**（本地 30s 测试片 EOF → 自动切 3-P 视频第 2 P 真流 PLAYING）；外挂 mpv **45 passed**；`sim_client.py` DLNA 回归 **31 passed**。日志证据：`NVA manager started`、`NVA new connection`、`NVA cmd …`、`NVA broadcast …`、`NVA play url=…`、`NVA danmaku: wrote 1200 comments`、`NVA auto-next episode 2`、`NVA reconnect (same session)`。
- **踩坑**：
  1. 真 B 站 Play 时 `OnEpisodeSwitch` 的 title 先是空串（title 在 card/view_v2 才回来）→ getVideoInfo 回来后再广播一次 `updatePlayState()`；测试要等 epId≠0 的 OnEpisodeSwitch 帧。
  2. 切换 URL（SwitchQn/PlayUrl 覆盖正在播的内容）时 mpv 先发 `end-file(reason=stop)`（旧文件），会把状态打成 STOPPED → `suppressStopEnded` 标志（nvaPlay/playFromUI/startNextIfAny 置位，fileLoaded/playbackRestart/error 清零），`.ended(stop)` 与 `.idle` 在该标志下都不置 STOPPED。
  3. 自动下一集（NO_MEDIA_PRESENT 之后的异步 API + 新 loadfile）期间 mpv 的 `idle` 事件也在窗口期内 → 同样靠 `suppressStopEnded` 压住；不修会让 `episode 2 stream playing` 变 STOPPED。
  4. 番剧（`playurl_type=2`）第 2 集起免登录 APIA 返回 `6002000 没有投屏权限哦~`（第 1 集免试看可播）；UGC 多 P 视频（`playurl_type=1`）不用登录也能播——自动下一集用「考研数学最后一观」3-P 视频（aid 117799225725252）验证。
  5. NVA 帧的 JSON 里 `contentType` 为 2 时（课程）不查 card/view_v2；直播（roomId≠0）`playurl_type=4` 只设标题「直播间: roomId」、不抓弹幕。

## 2026-12-20 与原版 Macast 对齐补全（1–10）

| # | 对齐项 | 实现 | 验证 |
|---|---|---|---|
| 1 | 改播放器设置续播（原版 `reloadPlayer()` 从原进度继续） | `AppModel.softReloadEngine()`：存 `DLNACore.playbackSnapshot()`（url/title/position/transport/volume）→ 关旧引擎 → 新引擎 → `engineReloaded(resuming:)` 预置 idle/end-file 抑制 → `attach(defaultVolume: 快照音量)` → `load(start=position)`（paused 快照补 `pause()`）。置顶/硬解/强制独显/播放器切换/mpv 路径/外挂 mpv 的窗口设置都走它；名称/端口/协议开关仍需整服重启 | 钩子 `MACASTSWIFT_DEBUG=softreload8`：t+6s 重载日志 `engine reload: resume … at 6.0s state=PLAYING`，RelTime 6→7→8→9 连续、状态一直 PLAYING |
| 2 | 网络变化自动刷新 SSDP（原版 server notify 每 3s `is_ip_changed`） | `SSDP.resolveInterfaces()` + 3s `monitorTimer` → 签名变了就 `stop()`（byebye + 关 socket）再 `start()`；`generation` 计数让旧 receiveLoop 退出；`stop()` 现在真正关闭 rx/send socket | 钩子 `MACASTSWIFT_DEBUG=forceifacecheck` → `SSDP interfaces changed → restart (old: [__forced__] new: [en0=…])` → 重新 alive，`msearch_probe` 正常 |
| 3 | 固定端口被占自动换 + 写回设置（原版 AutoPortServer） | `HTTPServer.start` 失败时关 socket；`AppModel.start` 捕获后 `start(preferredPort: 0)` → `store.update { $0.port = http.port }` | 占用 51234 + `port=51234`：日志 `failed on fixed port 51234 (bind() failed errno=48) → falling back…`、`port changed 51234 → 52493 (saved)`，settings.json 已写 52493，新端口 description 200 |
| 4 | `Blocked_Interfaces` / `Additional_Interfaces` 网卡过滤 | `AppSettings.blockedInterfaces/additionalInterfaces`；`SSDP.resolveInterfaces()`（additional 可点名 utun/awdl 等隧道，`getIPv4Interfaces(includeTunnels:)`） | `blockedInterfaces=["en0"]` → 日志 `ifaces: `（空）+ `SSDP: no joined interface, discovery disabled` |
| 5 | 窗口大小 Auto / Fullscreen；HW 强制独显 | `playerWindowSize` 增 `auto`（屏幕可用区 90% 的 16:9）/`fullscreen`（进入全屏）；`forceDedicatedGPU` → libmpv `macos-force-dedicated-gpu` / 外挂 mpv `--macos-force-dedicated-gpu=yes`；外挂 mpv 参数改为按设置映射原版：`--geometry` 5 档百分位 + `--autofit=15/20/35%` / `--autofit-larger=90%` / `--fullscreen` / `--ontop-level=system` | auto：窗口 1361×793@(75,111)（1360×765 内容 ✓）；fullscreen：1512×949 全屏空间；外挂 mpv 启动参数打印核对；设置页「播放」加了两档 + 「强制独显」开关（硬解开时显示） |
| 6 | Auto Check Updates | `autoCheckUpdate`（默认 true）：启动 4s 后自动 `checkForUpdates()`；关于页加勾选框；结果写日志 `update check: …` | 日志 10:05:10 `update check: 暂无发布记录（或网络不可用）` |
| 7 | Open Config Directory | 弹层底部加「配置目录」按钮 → `AppModel.openConfigDirectory()`（Finder 打开 Application Support/MacastSwift） | 构建通过（点按钮由 NSWorkspace 打开） |
| 8 | 高级设置网页（原版 `/` = FAQ + JSON 配置编辑器 + 日志 + `/api`） | 新 `WebAdmin.swift`：`GET /` 返回「Macast V2 高级设置」页（JSON 配置编辑/保存/重载、内置播放器协议列表、日志查看、FAQ）；`GET /api?query=log|launch-param|plugin-info`；`POST /` `save-launch-param=<urlencoded JSON>` → `AppModel.applySettingsJSON`（decode→`store.replace`→整服重启；坏 JSON → `{"code":1,"message":"json format error"}`）。`HTTPRequest` 新增 `query` 字段（HTTPServer 之前把 `?query` 丢了） | align_client B：24/24（页面含高级设置/FAQ/save-launch-param；launch-param 返 settings；log 返 tail；plugin-info 8 项；invalid → code1 json format error；defaultVolume→63 保存→重启→settings.json/接口读到 63→恢复 100） |
| 9 | DLNA 细节 | SCPD：AVTransport 加 `Next`/`Previous`/`SetPlayMode` + CurrentPlayMode 5 值；RenderingControl 加 `GetVolumeDB`/`GetVolumeDBRange` + VolumeDB 状态变量。DLNACore：`SetPlayMode` 写入 currentPlayMode；`GetVolumeDB` = 256·log10(vol/100)（0→-32767）；`GetVolumeDBRange` ±32767；GENA ConnectionManager 增加 `A_ARG_TYPE_Direction`=Input；`SetAVTransportURI` 后立即 `engine?.play()`（原版 set_media_resume，不再依赖手机补 Play） | align_client A 全过：PlayMode REPEAT_ALL 回读、GetVolumeDB@50=-77、Range ±32767、GENA 初始事件含 A_ARG_TYPE_Direction=Input、只发 SetAVTransportURI 2.2s 后 PLAYING 且 RelTime 前进；sim/nva 回归无影响 |
| 10 | `--save-position-on-quit=yes`（原版开） | 外挂 mpv 参数改 yes；libmpv `save-position-on-quit=yes` + `watch-later-dir=~/Library/Application Support/MacastSwift/watch_later` + `image-display-duration=inf` | 退出时写出 watch_later/0338EC5F…（16B）；**注意**：投屏 loadfile 始终带 `start=0`（原版 set_media_url 同样传 start="0"），所以投屏仍从 0 开始、不会自动续播——与原版行为一致；要真续播只需 start 为 0 时不下发 start 选项 |

- **新设置键**：`autoCheckUpdate`（bool，默认 true）、`forceDedicatedGPU`（bool）、`blockedInterfaces`（[String]）、`additionalInterfaces`（[String]）。
- **顺带修**：`LibMPVEngine.teardown` 里先摘掉 `windowController.onWindowWillClose` 再关窗（否则引擎热切换时的关窗被当成用户点关闭 → 触发 Stop，把刚恢复的播放打成 STOPPED）；新引擎启动时的首个 `idle` 事件由 `engineReloaded(resuming: true)` 预置 `suppressStopEnded` 压掉。
- **测试钩子**：`MACASTSWIFT_DEBUG` 支持逗号分隔多条：`playlive<N>`、`opensettings`、`softreload<秒>`、`forceifacecheck`。
- **新测试**：`Scripts/align_client.py`（24 项）。本轮回归：align 24/24、sim 31/31（内嵌 & 外挂 mpv）、nva 52/52、nva --auto-next 51/51。

## 2026-12-20 与原版对齐：补齐 11–14

| # | 项 | 实现 | 验证 |
|---|---|---|---|
| 11 | CLI 无界面模式（原版 `macast-cli`） | `@main` 移到新的 `main.swift`：`--cli`/`--headless` → `CLIRunner.run()`（NSApplication accessory、不建 MenuBarExtra/设置窗；打印 banner；SIGTERM/SIGINT → stopSync + exit；`app.run()`）；`--version`/`--help`；默认 `MacastSwiftApp.main()` | `--version` → `Macast V2 0.2.0`；`--help` 正常；后台跑 `MacastSwift --cli` → 日志 `started http=53199`、`sim_client` 31/31；`pkill -TERM` → `CLI signal 15 → cleanup & exit`、`stopSync done`、进程 0、cast-receiver 无残留 |
| 12 | 用户 lua 脚本目录（原版 `<base>/scripts/*.lua` → `--script=`） | 新 `UserScripts.swift`：`~/Library/Application Support/MacastSwift/scripts/*.lua`（启动时自动建目录）；外挂 mpv：每个文件 `--script=<path>`；libmpv：`scripts` 是 string-list 选项 → `setOptionList()` 用 `MPV_FORMAT_NODE` 的 `NODE_ARRAY` 一次设置（`mpv_set_option_string` 每次都覆盖列表、逗号串不解析，踩过） | 两个测试脚本 a_marker/b_marker 写 /tmp 标记：内嵌 libmpv 两个都跑（日志 `libmpv scripts: a_marker.lua, b_marker.lua`，A/B 标记文件都在）；外挂 mpv 两个也跑（A mpv v0.42.0 / B） |
| 13 | 系统通知（原版 `app_notify`） | 新 `Notifier.swift`（UNUserNotificationCenter，首次请求授权；`NotificationDelegate` 让前台也弹 banner）；调用点：引擎/播放 `.error` → 通知、HTTP 启动失败、端口被占用已改端口、发现新版本；AppDelegate 启动时设置 delegate + 请求一次授权；钩子 `MACASTSWIFT_DEBUG=notifytest` | 钩子触发后屏幕右上角出现系统授权框「“Macast V2”通知 / 通知可能包括提醒、声音和图标标记。」（截屏 OCR 确认）；点「允许」后日志出 `notification shown: …`（未授权时记 `notification skipped (not authorized…)`） |
| 14 | 菜单快捷键 p / q | `MenuBarView`：开始/停止投屏按钮 `.keyboardShortcut("p", modifiers: .command)`；退出按钮 `.keyboardShortcut("q", modifiers: .command)` | 构建通过 |

- 回归：sim 31/31、align 24/24、nva 45/45（--skip-bili）、--auto-next 51/51。scripts 目录清空了测试脚本（保留空目录）。

## 图标（2026-12-20 换成自绘的 Macast V2 图标）

- 三版草图在 `Design/icon-a.html`（屏幕+信号弧+V2 标，**哥拍板选 A**）/`icon-b.html`（几何 M）/`icon-c.html`（深色涟漪）；1024 PNG 为 `Design/candidate-{a,b,c}.png`（Chrome 无头截 1024×1024、透明底）。
- 成品：`Design/AppIcon.icns` → 拷贝为 `Assets/AppIcon.icns`（原版 Macast 图标备份在 `Design/AppIcon-macast-original.icns`）。iconset 在 `Design/AppIcon.iconset/`（16/32/64/128/256/512/1024 全尺寸）。
- 重新生成：`sips -z N N candidate-a.png --out AppIcon.iconset/icon_<name>.png` × 10 个规格 → `iconutil -c icns AppIcon.iconset -o AppIcon.icns` → 拷到 `Assets/` → `./Scripts/make_app.sh`。
- 验证：bundle 内 `Resources/AppIcon.icns` md5 与 Assets 一致；提取 PNG 采样确认画布=新图（屏幕白/靛蓝底/青蓝弧）；`CFBundleIconFile=AppIcon`。
- 菜单栏 glyph：`AppIcon.menuBarImage(style:)` —— `color` 用 App 图标；`template` 为**代码矢量 glyph**（`templateGlyph()`，`isTemplate=true` 随深浅色自适应）——不能把彩色 App 图标套 isTemplate（会成实心方块）。钩子 `glyphtest` 把当前样式的菜单栏图写 PNG 并记 `style=… isTemplate=…`。
- **尺寸定稿（10:48，哥两次说小）**：18×18 画布**画到边**（屏幕轮廓 16.2×16、线宽 1.7、点 d3.2、弧 4.0/6.6；ink bbox 0..17×0..17，墨迹 56%）。试过 20×20（item 28pt）与 22×22（item 30pt）——这台 Mac 菜单栏一满，系统直接把较宽的 item 藏掉（实测 20/22 均不摆放），所以 18pt 画布铺满是能塞进 26pt item 的最大视觉尺寸。
- **菜单栏默认 = 单色**：`menuBarIconStyle` 默认/回退都是 `template`；设置页下拉「单色（自适应深浅）」「彩色（App 图标）」。⚠️ 调试时曾把用户 settings.json 改成 `color` 忘了改回，哥看到彩色图标 → 已改回 `template`（以后调试完检查 settings.json 里的 menuBarIconStyle）。
- **popover 开合**：`.transient` 时点图标会先被系统关掉、mouse-up 的 action 又立刻重开 → `popoverDidClose` 记 `lastCloseDate`，`togglePopover` 里 0.3s 内不重开，这样「点开-再点关」正常。
- **验证（10:49 真鼠标点击）**：投屏 → 关闭播放窗（状态 STOPPED）→ 点菜单栏图标（当时 glyph 位于 logical x≈625）→ `_NSPopoverWindow 346×263 visible=true` ✓；窗未关时点击也能开合。注意 `statusItem.button.window.frame` 日志**不能**当可见性判据（隐藏时也报 (0,0,26,0)，可见时也未必有坐标）；判可见性用截屏差分（app 开/关各一张，过滤噪声带 2200..2300 与 2700..3050）。
- **菜单栏拥挤（环境问题，非 app 能解）**：此机菜单栏常处于满载，系统会把新 status item 排到刘海左边（x≈600）甚至直接不摆放 → 同一份二进制有时可见有时不可见。已把 item 宽度收到 26pt；建议哥精简部分菜单栏图标。

## 2026-12-20 菜单栏图标失灵修复（关播放窗后点不动）

**现象**：投屏时关掉播放窗后，点菜单栏图标没反应（哥 10:26 报）。**根因**（两件事叠加）：

1. **SwiftUI `MenuBarExtra` 的 status item 不可靠**：菜单栏代理日志（`MenuBarAgent`）里我们的 scene 创建约 120ms 后就被降为 `Workspace state ... BG-Active[40] --> XX-None[0] (assertion dropped)`，状态一变（投屏开始/停止/关窗）label 重算重绘后 item 更没响应。
2. **这台 Mac 的菜单栏已塞满**：macOS 26 对挤不下的 status item 直接不摆放（连一个只有两个 item 的最小测试进程也放不上去。杀掉 5 个常驻菜单栏 App 后，临时测试 item **立刻出现**）。所以菜单项宽度一变（18→20pt 的图）或别的图标一动，我们的图标就可能被系统挤出菜单栏。
3. 附带坑：`NSPopover.show(relativeTo:of:)` 之前先弹不起（`isShown=false`）——必须先 `NSApp.activate(ignoringOtherApps: true)` 再 `popover.show`；`statustest` 钩子确认 `shown=true win=_NSPopoverWindow (769,691,346,263) visible=true` ✓。

**改法**：放弃 SwiftUI `MenuBarExtra` scene，改 `StatusBarController.swift`：手管 `NSStatusItem`（`variableLength`，18×18 填充式模板 glyph）+ `NSPopover`（`NSHostingController` 包 `MenuBarView`，contentSize 320×fit，`.transient`）；点击切换 popover；`menuBarIconStyle` 改动时直接换 `button.image`（AppModel.setMenuBarIconStyle → refreshIcon）。`main.swift` GUI 分支改为裸 `NSApplication` + `app.delegate = AppDelegate()`（不再有 SwiftUI App scene）。AppDelegate 启动时 `StatusBarController.shared.install()`。启动 1s 后日志 `statusbar window frame=...`（被挤出时是 `(0,0,26,0)`，能放下时是 `(923,949,26,33)` 这种）。
- 钩子：`MACASTSWIFT_DEBUG=statustest` 2.5s 后程序化开 popover 打日志；`glyphtest` 不变；`statusdebug`/「skip 门」临时调试钩子已删。
- 建议：哥把菜单栏里用不到的图标精简掉（macOS 26 系统设置 → 控制中心/菜单栏，或 ⌘-拖动移出），挤不下时新图标会被系统藏起来。
- 期间为验证「菜单栏是否满」临时重启过 5 个菜单栏常驻工具（AlDente、CodexBar、LemonMonitor、fluxdown-agent、macshare-helper），已全部恢复运行。回归：sim 31/31。

## 外观（2026-12-20 加「外观」开关）

- 设置键 `appearance`（`system`|`light`|`dark`，默认 `system`）：`AppModel.applyAppearance(_:)` → `NSApp.appearance = nil / .aqua / .darkAqua`，启动时（AppDelegate）与切换时调用；设置窗「通用」页语言下面是「外观」下拉（跟随系统/浅色/深色）。`setAppearance(_:)` 写 store 后即时生效，无需重启。
- 设置窗口高度 500 → 520（多了一行）。
- 验证：appearance=dark → `appearance → dark (NSApp.appearance=NSAppearanceNameDarkAqua)`、设置窗截图平均亮度 0.179；light → `Aqua`、0.628；system → `NSApp.appearance=system`。OCR 深色设置窗看到「外观 / 跟随系统 / 深色」。
- Web 高级设置页加 `@media (prefers-color-scheme: dark)` 深色样式（跟随浏览器/系统）。

## 投屏照片本地轮播（2026-12-20）

- 手机相册投屏是**一张一张推**的单次 URL（HarmonyOS 图库 `…:49152/upnp/service/local/<session>/0/<n>.jpg`，n±1/旧会话 404；手机不发 Next/Previous/SetNextAVTransportURI，ContentDirectory 控制地址 404 → Browse 拉不到列表）→ 接收端能做的「多张播放」= 缓存已投过的照片 + 本地轮播。
- `PhotoCache.swift`：每次 SetAVTransportURI（图片扩展名 或 metadata `image/`/`imageItem`）→ URLSession 下载 → 校验 mime/魔数 → 存 `~/Library/Application Support/MacastSwift/castcache/yyyyMMdd-HHmmss-SSS-<hash8>.<ext>`（文件名顺序=时间顺序，最多 200 张，自动清理）。
- `DLNACore`：新增 `onCastMedia` 回调（SetAVTransportURI 时调用）与 `playLocalPhoto(path:title:)`（复刻 playFromUI：state + load + play，日志 `local photo → 标题 (路径)`）；SetAVTransportURI 现在先 `suppressStopEnded=true`（被替换文件的 end-file "stop" 不再把新图打成 STOPPED，修了投图后状态显示 STOPPED 的问题）。
- `AppModel`：`photoMode/photoIndex/photoCount/photoAuto` + `photoStep(±1)`（队列来自 PhotoCache.files()，循环取模）、`togglePhotoAuto()`（`Timer` 间隔=`photoInterval`，设置→播放里 Stepper 1–30 秒默认 4s；切图后重置计时）、`noteCastMedia/photoCached/updateNowPlaying`；非图片 cast / stop / nowPlaying=nil 退出图片模式。测试钩子 `phototest`（+7s prev、+9s auto ON、+27s auto OFF）。
- HUD：`PlayerHUDModel` 加 photo 字段与 onPrevPhoto/onNextPhoto/onTogglePhotoAuto；`PlayerHUDView` 在 photoMode 时把进度条换成「◀ 上一张 / 下一张 ▶ / ▶ 自动轮播(⏸ 停止轮播) + x / N」，隐藏暂停按钮；`LibMPVEngine.setPhotoHUD(mode:index:count:auto:)` + onPhoto* 回调（`attachPhotoCallbacks`，软重载后重挂）。菜单栏面板 `MenuBarView` 的 nowPlaying 卡片同样加了这排控件（进度换成 x/N）。
- 验证：本地 3 张 jpg（http.server 18090）投屏 → 日志 3 条 `photo cache: saved …`；`phototest` → `local photo → 相册照片 2/3` → 自动轮播 4s 一张 3/3→1/3→2/3→3/3 → auto OFF 后停；播放窗 OCR 到「相册照片 2/3」「上一张 / 下一张 / 停止轮播 / 全屏 / 关闭」；无 Play 直接投图状态保持 PLAYING（原来 STOPPED）；sim 回归 31/31。测完已清空 castcache 测试图。

## 2026-12-20 图片切换慢的优化（单次拉图）

- 现象（哥）：手机上切图，接收端反应很慢。日志证据：手机 4 MB 的 `1.jpg` SetAVTransportURI 11:04:03.286 → `photo cache: saved` 11:04:04.058（0.77s）；`4.jpg` 14.691 → 16.685（**2.0s**）。原因：同一张图被拉了**两次**——mpv `loadfile` 直接拉远程 JPEG + `PhotoCache` URLSession 又拉一遍，手机端 UPnP HTTP 服务（Portable SDK）并发/带宽被两份 4MB 争抢。
- 改法（单次拉图）：`DLNACore` SetAVTransportURI 检测到图片（`PhotoCache.isImageLike` 且 http/https）→ **不再** `engine.load(远程)`，记 `SetAVTransportURI(image): waiting for local cache → then play` → `AppModel.noteCastMedia(uri,meta,title)` 记 `pendingPhotoURI/Title` → `PhotoCache` 下载完成 `photoCached(local)` → `core.playLocalPhoto(path:title)`（标题沿用照片 dc:title）；mpv 只加载本地文件。
- 失败兜底：`PhotoCache.enqueue(..., onFailed:)` → `AppModel.photoCacheFailed(uri)` → `core.playRemoteAsIs()`（engine 直接加载远程 URL，日志 `photo fallback: engine loads … directly`）。
- 验证：3 张小图投屏 → 日志顺序 `waiting for local cache` → `photo cache: saved` → `local photo → 测试照片1` → `libmpv load requested …/castcache/…jpg`（**不再有** `libmpv load requested http://…`），state PLAYING；投不存在图片 `no_such.jpg` → `not an image (mime=text/html)` → `photo fallback` ✓；sim 31/31。

## 2026-12-20 照片改原生图片视图 + 窗口按图片尺寸自适应

- 之前照片走 mpv（当静帧视频 + image-display-duration=inf）。现在内嵌播放器遇到图片（`PhotoCache.isImageLike`）走**原生 ImageIO 图片视图**，不再 loadfile mpv：
  - `PlayerWindow.swift` 新增 `PhotoImageView`（黑底 aspect-fit 画 CGImage）；`PlayerWindowController` 加 `photoView`（glView 之上、HUD 之下）+ `showPhoto/hidePhoto`；`showPhoto` 时隐藏 glView，`hidePhoto` 恢复。
  - `LibMPVEngine.load()`：图片 → `loadPhoto(path:title:rawURL:start:)`：后台 `decodePhoto`（`CGImageSourceCreateThumbnailAtIndex` + `kCGImageSourceCreateThumbnailWithTransform` 处理 EXIF 方向、超大图降采样到 ≤4096px、读 pixelWidth/Height 按 EXIF 5–8 换宽高）→ 主线程 `command(["stop"])` 停 mpv → `showPhoto` → `fitWindowToImage` → `showWindow`；解码失败回退 `loadViaMPV`。非图片 load 时若 `photoShowing`：`hidePhoto()` + `applyGeometry(设置里的窗口尺寸/位置)` 恢复。`stopPlayback()` 在 photoShowing 时同样 hidePhoto + 恢复窗口几何。
  - **窗口自适应**（对齐原版 Macast 的 mpv --auto-window-resize）：`fitWindowToImage(pixelSize:)` → content = 图片像素尺寸；超过屏幕可用区 90% 等比缩小；小于 480×270 等比放大到最小尺寸；非全屏才调整；保持窗口左上角不动并夹进 visibleFrame；日志 `photo window fit → content 1281×854 (image 1920×1280)`。
  - `AppModel.updateNowPlaying`：transport `.stopped` 也退出 photoMode（Stop 后 HUD 不再挂照片按钮）。
- 验证：本地投 1920×1280 / 2400×1200 / 320×240 三张 → 日志 `photo view load` → `photo window fit → content 1281×854 (image 1920×1280)` → `1361×680 (image 2400×1200)` → `480×360 (image 320×240)`；CGWindowList 窗口 480×388（480×360 内容+标题栏）；全程无 `libmpv loadfile sent` 图片；改投 test.mp4 → `libmpv load requested …`、窗口恢复 960×568、sim 31/31；状态 PLAYING。
- **视频窗口也自适应（11:16，哥要）**：`LibMPVEngine` observe `dwidth`/`dheight`（mpv 解码出的显示尺寸）→ `videoSizeChanged()`（主线程，`lastVideoFitKey` 去重，每次 loadfile 重置）→ `PlayerWindowController.fitWindowToVideo(pixelSize:)`。`fitWindowToImage`/`fitWindowToVideo` 共用 `fitWindowToContent(pixelSize:kind:)`：盒= playerWindowSize（small 640×360/standard 960×540/large 1280×720/auto 90%·visibleFrame，fullscreen 直接 return），`k=min(1, box.w/src.w, box.h/src.h)`（不放大超源尺寸），按 playerWindowPosition 摆位；`minWindowSize` 统一 160×120（竖屏视频 304×540 也能放下）。日志 `video size 480x854 → fit window` + `video window fit → content 304×540 (source 480×854, size=standard, pos=center)`。验证：test.mp4 640×360→content 640×360（std 不放大）；vert 480×854→304×540；big 1920×1080→960×540；sim 31/31。外挂 mpv/IINA 仍由 mpv 的 --autofit/--geometry 自适应。
- **外置 mpv 的盒子与内置对齐（11:19，哥要「调大对齐内置盒子」）**：`MPVProcessEngine` 的 `--autofit` 从原版百分比（15%/20%/35%）改成与内置同样的盒子：`--autofit=<box*backingScaleFactor>`（小 640×360→1280×720、标准 960×540→1920×1080、大 1280×720→2560×1440；auto 仍 `--autofit-larger=90%`；fullscreen 仍 `--fullscreen`）。原因：实测 mpv 的 autofit 像素值按 backing 像素算（2x 屏上 960×540 → 窗口 480×270 pt；1920×1080 → 窗口盒 960×540 pt）。验证（player=mpv，投 1920×1280 图）：标准 → mpv 窗口 810×540 @ (351,238)（= 内置 810×540 居中）；大 → 1080×720（= 内置）；`ps` 确认 `--autofit=1920x1080` / `2560x1440`。注意外置 mpv 会把小于盒子的视频放大填盒（640×360→960×540），内置不放大（640×360→640×360）。
- **照片也遵循「窗口位置/窗口大小」设置**（哥 11:13 提；原版 mpv --autofit + --geometry + auto-window-resize）：`fitWindowToImage` 现在把图片等比缩进「窗口大小」给的盒子（small 640×360 · standard 960×540 · large 1280×720 · auto 屏幕 90%），**不放大超过图片自身像素尺寸**，窗口按「窗口位置」（居中/右上/左上/右下/左下，边距 24）摆放；照片模式临时 `win.minSize=160×120`（`applyGeometry` 恢复 480×270）。验证：standard+topRight → content 810×540 窗口 (678,57)；small+bottomLeft → content 540×360 窗口 (24,570)。日志末带 `size=…, pos=…`。视频窗口仍按大小设置的固定尺寸（小640×360/标准960×540/大1280×720），不变。

## 未完成 / 下一步

- Developer ID 签名 + notarization（现为 ad-hoc）
- 真机验收：鸿蒙手机 华为视频 → 投屏 → 选 `Macast V2(i MacBook Pro)` → 应能播（已实测通过，2026-12-20）；NVA 尚未用真机云视听小电视 App 实测（本机无该 App；已用 nva_client.py 全流程模拟验收）
