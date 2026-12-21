# 幕投（Macast Next）

原生 Swift 编写的 macOS 菜单栏 **DLNA / Google Cast 投屏接收端**：把手机、平板上的视频、音乐、图片投到 Mac 上播放。它是 [Macast](https://github.com/xfangfang/Macast) 的 Swift 重写版——纯 Swift（仅依赖 Foundation / Darwin），内置 libmpv 播放。

## 功能

- **DLNA / UPnP 接收端**：AVTransport / RenderingControl / ConnectionManager（SOAP 控制 + GENA 事件 + SSDP 发现），手机的视频投屏、图库投屏可直接发现并投送到 `幕投(主机名)`
- **Google Cast**：可选开启（内置 cast-receiver）
- **哔哩必连（NVA）**：可选开启，接收哔哩哔哩 TV 端投屏，支持弹幕、换清晰度、自动连播
- **AirPlay**：iPhone / iPad / Mac 的屏幕镜像与音频投送——macOS 12+ 可直接用系统自带的「隔空播放接收器」；另提供**可选组件 UxPlay**（在 设置 → 协议 里一键安装，独立下载不打包进 app）
- **消息与文件互传**：双向——手机 LocalSend / 另一台幕投 发文字消息 → 弹出「幕投 · 消息」窗口；窗口底部可**反向发给对方**：「发送到」选局域网 LocalSend 设备 → 输入消息发送，或 **「发送文件…」** 多选文件发过去（进度显示，幕投 ↔ 幕投 / 幕投 ↔ 手机 均可）；网页上传页还有「发消息到电脑」输入框
- **文件传送**：手机 → 电脑传文件。**LocalSend 兼容接收**（端口 53317，手机 LocalSend / 简传 App 能直接发现「幕投」并发送）+ **网页上传**（手机浏览器打开 `http://电脑IP:端口/files`，不用装 App）；文件保存到 `~/Downloads/幕投/`（设置 → 协议 或 菜单栏面板里的「文件传送（LocalSend）」开关）
- **播放方式**：内嵌 MPV（libmpv）· 外部 mpv · IINA · 系统浏览器 · 直播列表
- **照片**：原生图片视图（EXIF 自动转正、支持 HEIC、切图无延迟）；投过的照片自动缓存，可「上一张 / 下一张 / 自动轮播」
- **音频**：DLNA 音乐与 AirPlay 音频共用「音频窗口」——封面、歌名、歌手 / 专辑、进度；已投过的歌自动缓存，可「上一首 / 下一首」；封面自动从内嵌图/元数据读取
- **窗口自适应**：照片与视频窗口都按内容尺寸自动缩放，并遵循「窗口大小」「窗口位置」设置
- **直播**：可编辑的 M3U8 频道表，从菜单栏面板直接选频道播放
- **URL 请求头**：支持 `url##|Referer=http%3A%2F%2F…&User-Agent=…`（Bolan-IINA 语法）
- **其他**：设置中心（通用 / 播放 / 直播 / 协议 / 关于）、网页高级设置（`http://127.0.0.1:<端口>/`）、系统通知、自动检查更新、CLI 无头模式（`--cli`）、中英双语界面

## 下载与安装

从 [Releases](https://github.com/zlizpro/MacastNext/releases/latest) 下载：

- **Apple Silicon**：`MacastNext-<版本>-macOS-arm64.zip` / `.dmg` —— 要求 macOS 14 及以上
- **Intel（x86_64）**：`MacastNext-<版本>-macOS-x86_64.zip` / `.dmg` —— 要求 macOS 15 及以上；DLNA / 内嵌与外部 mpv / NVA / LocalSend 文件+消息 / 直播 可用；不含 Google Cast 接收器，AirPlay 用系统自带「隔空播放接收器」
- 安装：解压 zip 或打开 dmg，把 **Macast Next.app**（中文系统下显示为「幕投」）拖进「应用程序」，启动后在菜单栏看到图标即可
- 签名说明：当前为 ad-hoc 签名（未经 Apple 公证）。若首次打开提示「无法验证开发者」，请 **右键 → 打开**，或执行：
  ```bash
  xattr -dr com.apple.quarantine "/Applications/Macast Next.app"
  ```

## 使用

- **手机投屏**：手机与 Mac 连同一个 Wi-Fi，在视频 / 图库 App 的投屏列表里选 `幕投(你的 Mac)`（英文界面为 `Macast Next(你的 Mac)`）
- **直播**：设置 → 直播 里编辑 M3U8 频道表并保存（每行 `#EXTINF:-1,频道名`，下一行写播放地址）；把「播放器」设为「直播列表」，在菜单栏面板的「直播频道」下拉里选频道
- **照片轮播**：投几张照片后，在播放窗底部（或菜单栏面板）点「上一张 / 下一张 / 自动轮播」，间隔在 设置 → 播放 → 图片轮播间隔 调整
- **设置与数据**：菜单栏图标 → 设置；数据目录 `~/Library/Application Support/MacastNext/`，日志 `~/Library/Logs/MacastNext.log`
- **命令行**：`"/Applications/Macast Next.app/Contents/MacOS/MacastNext" --version` / `--help` / `--cli`（无界面模式）
- **传文件**：设置 → 协议 或菜单栏面板打开「文件传送（LocalSend）」；手机用 LocalSend / 简传 App 发（会看到 `幕投(你的 Mac)`），或手机浏览器打开面板里显示的 `http://电脑IP:端口/files` 选文件上传；收到的文件在 `~/Downloads/幕投/`

## 从源码构建

要求：macOS 14+、Swift 6 工具链（Xcode 16+）、Homebrew 安装的 `mpv`（提供 libmpv）。

```bash
./Scripts/make_app.sh          # 构建 build/Macast Next.app
./Scripts/make_app.sh --run    # 构建并启动
```

`make_app.sh` 会把 libmpv 及其依赖 dylib、mpv.app、cast-receiver 打进 `.app`，并做 ad-hoc 签名。`Scripts/` 里还有用于回归的模拟客户端（`sim_client.py`、`nva_client.py`、`align_client.py`）和媒体测试服务器（`media_server.py`）。

## 更新日志

- **0.8.2**：内嵌 MPV（libmpv）对等改造——启动不再初始化 libmpv（启动 RSS 45 MB，原 64 MB），首次投屏才初始化；停播/播完后 90 秒无新播放自动释放（mpv 实例、渲染上下文、事件线程、播放窗口对象全部销毁，下次投屏自动重建）；照片视图不初始化 mpv
- **0.8.1**：外部 mpv 改为懒启动 + 空闲回收——启动 app 不再常驻 mpv 进程，首次投屏才启动；停止/播完后 90 秒无新播放自动退出（省 ~44 MB），下次投屏自动重启；连续投屏仍复用同一进程（0 延迟）
- **0.8.0**：新增 **Intel（x86_64）版**——独立资产 `MacastNext-0.8.0-macOS-x86_64.zip/.dmg`（Apple Silicon 版不变）；Intel 版：外部 mpv（mpv 官方 x86_64 构建）、内嵌 libmpv（universal 库的 x86_64 切片）、DLNA / NVA / LocalSend 文件+消息 / 直播 全部可用；不含 Google Cast 接收器与 UxPlay 可选组件（AirPlay 用系统自带「隔空播放接收器」）；系统要求 macOS 15+（Intel mpv 要求）
- **0.7.5**：修「窗口大小 = 自动」——外部 mpv 改用 `--autofit`（90% 屏幕框）替代 `--autofit-larger`，小/中视频也会等比放大填满 90% 屏幕（原来 480×270 只显示 240×135pt、720p 只有 640×360pt）；内嵌引擎同步：自动 = 按视频尺寸等比缩放填满 90% 框
- **0.7.4**：修直播播放卡残留——关闭外部 mpv 播放窗口（mpv 退出）后状态正确落到 STOPPED、菜单栏「正在播放」卡片自动消失；关窗后引擎已 idle 时点「播放」会重新加载当前条目并调回播放窗口（不再只翻状态位）
- **0.7.3**：菜单栏面板设置区重排——四行设置统一「左标签 + 右控件（等宽 170）」对齐，「文件传送」改开关样式，「消息 / 发文件」独立成行；设置 → 通用 新增**「启动后自动开始投屏」**开关（默认开；关闭 = 开机/启动后只驻留菜单栏图标，手动点「开始投屏」）
- **0.7.2**：消息窗口的聊天记录里显示**文件卡片**——发送的文件 / 收到的文件（LocalSend、网页上传）都会出现在列表里：文件图标、文件名、大小、「打开」+「访达」按钮（原文件不在了会标橙色「文件已不在」）
- **0.7.1**：修入口——菜单栏面板「文件传送（LocalSend）」旁和 设置 → 协议 里新增「消息 / 发文件…」按钮，可随时打开「幕投 · 消息」窗口（之前只有收到消息才会自动弹出）
- **0.7.0**：新增**发送文件**——消息窗口「发送文件…」多选文件发给任意 LocalSend 设备（prepare-upload → 逐个流式 upload，带进度；PIN/拒收等错误显示在窗口里；幕投 ↔ 幕投 也可互传文件）
- **0.6.0**：消息支持**反向发送**——「幕投 · 消息」窗口底部新增「发送到」设备下拉（局域网 UDP 发现自动列出 LocalSend 设备，HTTPS 自签证书也兼容）+ 输入框 + 发送按钮；发送记录也显示在消息列表里（蓝底「我 → 设备」）
- **0.5.0**：新增**消息**——LocalSend 文字消息（`text/*` + `preview` → 204，弹「幕投 · 消息」窗口 + 系统通知，历史 100 条落盘 `messages.json`）；网页上传页新增「发消息到电脑」
- **0.4.0**：新增**文件传送**——LocalSend 协议兼容接收（UDP 53317 组播发现 + `/api/localsend/v2/*` 接口，自动接收文件到 `~/Downloads/幕投/`，校验 sha256），以及网页上传页（`http://电脑IP:端口/files`，手机浏览器选文件直接上传，大文件流式写盘）
- **0.3.4**：UxPlay 改为**可选组件**（app 不再打包，187MB 瘦身回来；设置 → 协议 可一键下载安装）；README 提示 macOS 自带「隔空播放接收器」也可收 AirPlay；修复 UxPlay 在 Dock 显示图标（helper app 内在 real_main 里设 accessory 策略）
- **0.3.3**：修复内置播放器投照片后手机断开（Stop）窗口不自动关闭；UxPlay 意外退出自动重启；检查更新改为语义版本比较
- **0.3.2**：内部标识全面更名——bundle id `com.zliz.macastnext`、数据目录 `~/Library/Application Support/MacastNext/`、日志 `MacastNext.log`、可执行文件 `MacastNext`（旧设置/缓存首次启动自动迁移；因 bundle id 变更，需在系统弹窗里重新允许「本地网络」权限）
- **0.3.1**：音频窗口新增「上一首 / 下一首」（已投曲目本地缓存，可前后切换）；GitHub 仓库更名为 **MacastNext**（更新检查地址同步）
- **0.3.0**：更名为 **幕投 / Macast Next**（中文显示「幕投」、英文显示「Macast Next」）；直播频道常驻菜单栏面板，不再占用「播放器」选项；直播流失败自动重试一次；关闭播放窗后重选同一频道可重新打开；新增统一**音频窗口**（DLNA 音频 / AirPlay 音频：封面、歌名、歌手、专辑、进度）
- **0.2.1**：修复手机断开后再次投播无反应（HTTP keep-alive）、修复重投同一张照片不显示
- **0.2.0**：首个正式版（2026-12-20）

## 许可

[GPLv3](LICENSE)。

幕投（Macast Next）是 [Macast](https://github.com/xfangfang/Macast)（xfangfang，GPLv3）的 Swift 重写；播放基于 [mpv](https://mpv.io/)；Google Cast 接收使用 Macast 的 `cast-receiver`；AirPlay 接收使用 [UxPlay](https://github.com/FDH2/UxPlay)（GPLv3）+ [GStreamer](https://gstreamer.freedesktop.org/)（LGPL）；DLNA / UPnP 的描述文件按规范 clean-room 编写。
