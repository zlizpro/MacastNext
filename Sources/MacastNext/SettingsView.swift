import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var installer = PluginInstaller.shared
    @State private var nameDraft = ""
    @State private var mpvPathDraft = ""
    @State private var showAdvancedCast = false

    var body: some View {
        TabView {
            generalTab.tabItem { Label(L.t("通用", "General"), systemImage: "gearshape") }
            playbackTab.tabItem { Label(L.t("播放", "Playback"), systemImage: "play.rectangle") }
            protocolTab.tabItem { Label(L.t("协议", "Protocols"), systemImage: "dot.radiowaves.left.and.right") }
            aboutTab.tabItem { Label(L.t("关于", "About"), systemImage: "info.circle") }
        }
        .frame(width: 620, height: 520)
        .onAppear {
            nameDraft = model.friendlyName
            mpvPathDraft = model.settings.mpvPath
        }
    }

    // MARK: - 通用

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("设备名称", "Device name"))
                    Text(L.t("手机投屏列表里显示的名字", "Shown in the phone's cast list")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TextField("", text: $nameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                Button(L.t("应用", "Apply")) { model.applyName(nameDraft) }
                    .disabled(nameDraft.trimmingCharacters(in: .whitespaces).isEmpty || nameDraft == model.friendlyName)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("HTTP 端口", "HTTP port"))
                    Text(L.t("自动 = 系统分配；也可以固定端口", "Auto = system-assigned, or fix a port")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: portModeBinding) {
                    Text(L.t("自动", "Auto")).tag("auto")
                    Text(L.t("固定", "Fixed")).tag("fixed")
                }
                .labelsHidden().frame(width: 100)
                if model.settings.port != 0 {
                    TextField("", value: portValueBinding, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                }
            }
            Divider()
            HStack {
                Text(L.t("开机自动启动", "Launch at login"))
                Spacer()
                Toggle("", isOn: Binding(get: { model.settings.startAtLogin }, set: { model.setStartAtLogin($0) }))
                    .labelsHidden()
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("启动后自动开始投屏", "Start casting on launch"))
                    Text(L.t("关闭后只显示菜单栏图标，需要手动点「开始投屏」",
                             "Off: menu bar icon only — click “Start casting” manually"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { model.settings.autoStartCast }, set: { model.setAutoStartCast($0) }))
                    .labelsHidden()
            }
            Divider()
            HStack {
                Text(L.t("菜单栏图标", "Menu bar icon"))
                Spacer()
                Picker("", selection: Binding(get: { model.settings.menuBarIconStyle }, set: { model.setMenuBarIconStyle($0) })) {
                    Text(L.t("单色（自适应深浅）", "Monochrome (auto)")).tag("template")
                    Text(L.t("彩色（App 图标）", "Color (app icon)")).tag("color")
                }
                .labelsHidden().frame(width: 170)
            }
            Divider()
            HStack {
                Text(L.t("语言", "Language"))
                Spacer()
                Picker("", selection: Binding(get: { model.settings.language }, set: { model.setLanguage($0) })) {
                    Text(L.t("跟随系统", "System")).tag("system")
                    Text("简体中文").tag("zh")
                    Text("English").tag("en")
                }
                .labelsHidden().frame(width: 150)
            }
            Divider()
            HStack {
                Text(L.t("外观", "Appearance"))
                Spacer()
                Picker("", selection: Binding(get: { model.settings.appearance }, set: { model.setAppearance($0) })) {
                    Text(L.t("跟随系统", "System")).tag("system")
                    Text(L.t("浅色", "Light")).tag("light")
                    Text(L.t("深色", "Dark")).tag("dark")
                }
                .labelsHidden().frame(width: 150)
            }
            Divider()
            HStack {
                Text(L.t("本地网络权限", "Local network permission"))
                Spacer()
                if model.isRunning {
                    Text(L.t("已授权 ✓", "Granted ✓")).foregroundStyle(.green).font(.caption)
                } else {
                    Text(L.t("服务未运行", "Service stopped")).foregroundStyle(.secondary).font(.caption)
                }
            }
            if model.isRunning {
                HStack {
                    Text(L.t("状态", "Status"))
                    Spacer()
                    Text(model.addressText).foregroundStyle(.secondary)
                        .font(.system(.caption, design: .monospaced))
                }
            }
        }
        .padding(16)
    }

    private var portModeBinding: Binding<String> {
        Binding(
            get: { model.settings.port == 0 ? "auto" : "fixed" },
            set: { mode in
                if mode == "auto" {
                    model.setPort(0)
                } else if model.settings.port == 0 {
                    model.setPort(54687)
                }
            }
        )
    }

    private var portValueBinding: Binding<Int> {
        Binding(
            get: { Int(model.settings.port) },
            set: { v in model.setPort(UInt16(max(1024, min(60000, v == 0 ? 54687 : v)))) }
        )
    }

    // MARK: - 播放

    private var playbackTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("播放器", "Player"))
                    Text(L.t("接收投屏时用哪个内核 / 方式打开", "Which engine opens casted media")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: Binding(get: { model.playerKind }, set: { model.setPlayer($0) })) {
                    ForEach(PlayerKind.allCases, id: \.self) { k in
                        Text(k.title).tag(k)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }
            if model.playerKind == .browser {
                Divider()
                HStack {
                    Text(L.t("浏览器打开时同时复制链接", "Copy link when opening in browser"))
                    Spacer()
                    Toggle("", isOn: Binding(get: { model.settings.webAutoCopy }, set: { model.setWebAutoCopy($0) }))
                        .labelsHidden()
                }
            }
            Divider()
            HStack {
                Text(L.t("窗口大小", "Window size"))
                Spacer()
                Picker("", selection: Binding(get: { model.settings.playerWindowSize }, set: { model.setPlayerWindowSize($0) })) {
                    Text(L.t("小 (640×360)", "Small (640×360)")).tag("small")
                    Text(L.t("标准 (960×540)", "Standard (960×540)")).tag("standard")
                    Text(L.t("大 (1280×720)", "Large (1280×720)")).tag("large")
                    Text(L.t("自动 (屏幕 90%)", "Auto (90% of screen)")).tag("auto")
                    Text(L.t("全屏", "Fullscreen")).tag("fullscreen")
                }
                .labelsHidden().frame(width: 170)
            }
            Divider()
            HStack {
                Text(L.t("窗口位置", "Window position"))
                Spacer()
                Picker("", selection: Binding(get: { model.settings.playerWindowPosition }, set: { model.setPlayerWindowPosition($0) })) {
                    Text(L.t("居中", "Center")).tag("center")
                    Text(L.t("右上", "Top right")).tag("topRight")
                    Text(L.t("左上", "Top left")).tag("topLeft")
                    Text(L.t("右下", "Bottom right")).tag("bottomRight")
                    Text(L.t("左下", "Bottom left")).tag("bottomLeft")
                }
                .labelsHidden().frame(width: 150)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("默认音量", "Default volume"))
                    Text(L.t("投屏开始时的音量（可被手机端调节覆盖）", "Volume at cast start (phone can override)")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Slider(value: Binding(get: { Double(model.settings.defaultVolume) },
                                      set: { model.setDefaultVolume(Int($0)) }),
                       in: 0...100, step: 1)
                    .frame(width: 140)
                Text("\(model.settings.defaultVolume)")
                    .monospacedDigit()
                    .frame(width: 30, alignment: .trailing)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("图片轮播间隔", "Photo slideshow interval"))
                    Text(L.t("接收相册投屏时，本地自动轮播每张间隔", "Seconds per photo when auto-playing cast photos"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Stepper(value: Binding(get: { model.settings.photoInterval }, set: { model.setPhotoInterval($0) }), in: 1...30) {
                    Text("\(model.settings.photoInterval) " + L.t("秒", "s")).font(.caption)
                }
            }
            Divider()
            HStack {
                Text(L.t("窗口置顶", "Keep window on top"))
                Spacer()
                Toggle("", isOn: Binding(get: { model.settings.ontop }, set: { model.setOntop($0) }))
                    .labelsHidden()
            }
            Divider()
            HStack {
                Text(L.t("硬件解码", "Hardware decoding"))
                Spacer()
                Toggle("", isOn: Binding(get: { model.settings.hwdecEnabled }, set: { model.setHwdec($0) }))
                    .labelsHidden()
            }
            if model.settings.hwdecEnabled {
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("强制独显", "Force dedicated GPU"))
                        Text(L.t("双 GPU 机型（mpv --macos-force-dedicated-gpu）", "Dual-GPU Macs (mpv --macos-force-dedicated-gpu)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { model.settings.forceDedicatedGPU }, set: { model.setForceDedicatedGPU($0) }))
                        .labelsHidden()
                }
            }
            Divider()
            HStack(spacing: 8) {
                Text("mpv " + L.t("路径", "path"))
                Spacer()
                TextField(L.t("自动查找", "Auto-detect"), text: $mpvPathDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 230)
                    .font(.system(.caption, design: .monospaced))
                Button(L.t("应用", "Apply")) { model.setMpvPath(mpvPathDraft) }
                    .disabled(mpvPathDraft.trimmingCharacters(in: .whitespaces) == model.settings.mpvPath)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    // MARK: - 协议

    private var protocolTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DLNA / UPnP")
                Spacer()
                Text(L.t("已启用 · AVTransport / RenderingControl / ConnectionManager",
                         "Enabled · AVTransport / RenderingControl / ConnectionManager"))
                    .foregroundStyle(.green)
                    .font(.caption)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Google Cast")
                    Text(CastService.resolveBinary() == nil
                         ? L.t("此版本不包含 cast-receiver（Intel 版暂不支持 Google Cast）", "Not included in this build (no Google Cast on Intel)")
                         : L.t("外挂 Go cast-receiver（默认关；需手机端支持 Cast）", "External Go cast-receiver (off by default; needs Cast on the phone)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.castPort != 0 {
                    Text(L.t("运行中 :\(model.castPort)", "Running :\(model.castPort)"))
                        .font(.caption).foregroundStyle(.green)
                }
                Toggle("", isOn: Binding(get: { model.settings.castEnabled }, set: { model.setCast($0) }))
                    .labelsHidden()
                    .disabled(CastService.resolveBinary() == nil)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("果多 / 云视听小电视投屏", "GuoDuo / Bilibili TV cast"))
                    Text(L.t("手机果多 / 哔哩哔哩投屏列表可搜到本机并投屏；打开自动安装果多取流核心（失败不影响基础投屏）",
                             "Discoverable in 果多 / Bilibili cast lists; enabling auto-installs the GuoDuo core plugin (basic casting works even if it fails)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { model.settings.castReceiveEnabled }, set: { model.setCastReceive($0) }))
                    .labelsHidden()
            }
            if model.settings.castReceiveEnabled {
                castPluginStatusRow
            }
            DisclosureGroup(L.t("高级设置（单独开关协议）", "Advanced (individual protocols)"), isExpanded: $showAdvancedCast) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("哔哩必连（NVA）", "Bilibili NVA"))
                        Text(L.t("云视听小电视投屏 + 弹幕（B 站 API 签名 / 弹幕转字幕）",
                                 "Cast from 云视听小电视 + danmaku (signed Bilibili API, XML→ASS)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { model.settings.nvaEnabled }, set: { model.setNVA($0) }))
                        .labelsHidden()
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("果多 TV（GuoDuo）", "GuoDuo TV"))
                            Text(L.t("果多手机版发现幕投、把短剧投过来接着播；手机当遥控器（lvguo-core 插件，约 4 MB）",
                                     "The 果多 phone app discovers 幕投 and hands short dramas over; phone as remote (lvguo-core plugin, ~4 MB)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { model.settings.guoduoEnabled },
                            set: { on in
                                if on && !PluginStore.shared.isInstalled(.lvguoCore) {
                                    startInstall(.lvguoCore)
                                } else {
                                    model.setGuoduo(on)
                                }
                            }))
                            .labelsHidden()
                    }
                    pluginRow(.lvguoCore, sizeText: L.t("约 4 MB", "~4 MB"))
                    if model.settings.guoduoEnabled {
                        HStack {
                            Text(L.t("果多账号", "GuoDuo account"))
                            Spacer()
                            if model.guoduoAccountName.isEmpty {
                                Button(L.t("扫码登录…", "Sign in…")) { GuoDuoLoginController.shared.show() }
                                    .controlSize(.small)
                            } else {
                                Text(model.guoduoAccountName).foregroundStyle(.secondary)
                                Button(L.t("退出登录", "Sign out")) { Task { await model.guoduoLogout() } }
                            }
                        }
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("电视直播（Live TV）", "Live TV"))
                        Text(L.t("自动发现并验证公开 IPTV 源，按分组选台（live 插件，约 0.3 MB）",
                                 "Auto-discovers and verifies public IPTV sources, grouped channel picker (live plugin, ~0.3 MB)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.settings.liveEnabled },
                        set: { on in
                            if on && !PluginStore.shared.isInstalled(.live) {
                                startInstall(.live)
                            } else {
                                model.setLive(on)
                            }
                        }))
                        .labelsHidden()
                }
                pluginRow(.live, sizeText: L.t("约 0.3 MB", "~0.3 MB"),
                          openLabel: L.t("直播管理", "Manage"),
                          openAction: { LiveWindowController.shared.show() })
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(L.t("文件传送（LocalSend）", "File transfer (LocalSend)"))
                    Spacer()
                    if model.localSendRunning {
                        Text(":" + String(model.localSendPort)).font(.caption).foregroundStyle(.green)
                    }
                    Button(L.t("消息与文件互传…", "Messages & Files…")) { MessageWindowController.shared.show() }
                        .controlSize(.small)
                    Toggle("", isOn: Binding(get: { model.settings.localSendEnabled }, set: { model.setLocalSend($0) }))
                        .labelsHidden()
                }
                Text(L.t("手机 LocalSend / 简传 App 可发现「幕投」并发送文件；手机浏览器也可直接打开 \(model.webUploadURL) 上传。点「消息与文件互传…」可查看收到的消息、向其他设备反向发消息或发文件。文件保存到 ~/Downloads/幕投/。",
                         "Phones running LocalSend can discover 幕投 and send files; or open \(model.webUploadURL) in a phone browser to upload. Click “Messages & Files…” to view received messages and send messages or files back. Files are saved to ~/Downloads/幕投/."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Text("Miracast / " + L.t("多屏协同", "Multi-Screen"))
                Spacer()
                Text(L.t("系统级能力，不做", "System-level, not supported")).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
    }

    // MARK: - 插件行

    @ViewBuilder
    private func pluginRow(_ kind: PluginKind, sizeText: String,
                           openLabel: String? = nil, openAction: (() -> Void)? = nil) -> some View {
        if let v = installer.installed[kind] {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                Text(L.t("已安装 v\(v)", "Installed v\(v)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let openLabel, let openAction {
                    Button(openLabel) { openAction() }.controlSize(.small)
                }
                Button(L.t("移除", "Remove")) { installer.uninstall(kind) }
                    .controlSize(.small)
            }
        } else {
            switch installer.state(kind) {
            case .downloading(let p):
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(p >= 0 ? L.t("下载中 \(Int(p * 100))%", "Downloading \(Int(p * 100))%")
                                : L.t("下载中…", "Downloading…"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            case .installing:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(L.t("正在安装…", "Installing…")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            case .failed(let msg):
                HStack(spacing: 6) {
                    Text(L.t("安装失败：\(msg)", "Install failed: \(msg)"))
                        .font(.caption).foregroundStyle(.red).lineLimit(2)
                    Spacer()
                    Button(L.t("重试", "Retry")) { startInstall(kind) }.controlSize(.small)
                }
            default:
                HStack(spacing: 6) {
                    Image(systemName: "puzzlepiece.extension").foregroundStyle(.secondary)
                    Text(L.t("插件（\(sizeText)）", "Plugin (\(sizeText))"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L.t("下载并启用", "Download & Enable")) { startInstall(kind) }
                        .controlSize(.small)
                }
            }
        }
    }


    @ViewBuilder
    private var castPluginStatusRow: some View {
        switch installer.state(.lvguoCore) {
        case .downloading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L.t("正在自动安装果多取流核心插件…（基础投屏已可用）", "Installing GuoDuo core plugin… (basic casting is already available)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L.t("正在安装果多取流核心插件…（基础投屏已可用）", "Installing GuoDuo core plugin… (basic casting is already available)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        case .failed(let msg):
            HStack(spacing: 6) {
                Text(L.t("果多遥控/选剧暂不可用（基础投屏可用）：\(msg)", "GuoDuo remote/browse unavailable (basic cast works): \(msg)"))
                    .font(.caption).foregroundStyle(.orange).lineLimit(2)
                Spacer()
                Button(L.t("重试", "Retry")) { startInstall(.lvguoCore) }.controlSize(.small)
            }
        default:
            if let v = installer.installed[.lvguoCore] {
                Text(L.t("果多遥控/选剧/进度已启用 · 取流核心 v\(v)（基础投屏始终可用）",
                         "GuoDuo remote/browse/progress enabled · core v\(v) (basic cast always works)"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Text(L.t("基础投屏已可用；果多遥控/选剧需安装取流核心插件（约 4 MB）",
                             "Basic casting works; GuoDuo remote/browse needs the core plugin (~4 MB)"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L.t("安装", "Install")) { startInstall(.lvguoCore) }.controlSize(.small)
                }
            }
        }
    }

    private func startInstall(_ kind: PluginKind) {
        installer.clearFailure(kind)
        Task { @MainActor in
            await installer.install(kind)
        }
    }

    // MARK: - 关于

    private var aboutTab: some View {
        VStack(spacing: 8) {
            Image(nsImage: AppIcon.image ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 60, height: 60)
            Text(AppIdentity.name).font(.title2.bold())
            Text(L.t("版本 0.8.15 · 纯 Swift 原生 DLNA 投屏接收端（Macast 的 Swift 重写）",
                     "Version 0.8.15 · native Swift DLNA cast receiver (a Swift rewrite of Macast)"))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Link("GitHub · zlizpro", destination: URL(string: "https://github.com/zlizpro")!)
                    .font(.caption)
                Button(model.updateChecking ? L.t("检查中…", "Checking…") : L.t("检查更新", "Check for updates")) {
                    model.checkForUpdates()
                }
                .font(.caption)
                .disabled(model.updateChecking)
            }
            if let s = model.updateStatus {
                Text(s).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Toggle(L.t("启动时自动检查更新", "Check for updates at launch"),
                   isOn: Binding(get: { model.settings.autoCheckUpdate }, set: { model.setAutoCheckUpdate($0) }))
                .font(.caption)
                .toggleStyle(.checkbox)
            Divider().frame(width: 280)
            Text(L.t("开源许可：GPLv3 · 本程序是 xfangfang/Macast（GPLv3）的 Swift 原生重写",
                     "License: GPLv3 · a native Swift rewrite of xfangfang/Macast (GPLv3)"))
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Link("GNU GPL v3", destination: URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!)
                .font(.caption2)
            Spacer()
        }
        .padding(14)
    }
}
