import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var installer = PluginInstaller.shared
    @ObservedObject private var castPlus = CastPlusService.shared
    @ObservedObject private var trust = CastTrustStore.shared
    @State private var nameDraft = ""
    @State private var mpvPathDraft = ""
    @State private var castPlusAdvanced = false

    var body: some View {
        TabView {
            generalTab.tabItem { Label(L.t("通用", "General"), systemImage: "gearshape") }
            playbackTab.tabItem { Label(L.t("播放", "Playback"), systemImage: "play.rectangle") }
            protocolTab.tabItem { Label(L.t("协议", "Protocols"), systemImage: "dot.radiowaves.left.and.right") }
            aboutTab.tabItem { Label(L.t("关于", "About"), systemImage: "info.circle") }
        }
        .frame(width: 680, height: 600)
        .onAppear {
            nameDraft = model.friendlyName
            mpvPathDraft = model.settings.mpvPath
            Task { await installer.checkForUpdates() }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                AnyView(dlnaCard)
                AnyView(castTrustCard)
                AnyView(phoneCastCard)
                AnyView(googleCastCard)
                AnyView(castPlusCard)
                AnyView(liveCard)
                AnyView(localSendCard)
                HStack(spacing: 6) {
                    Image(systemName: "xmark.circle")
                    Text("Miracast / " + L.t("多屏协同", "Multi-Screen") + L.t("：系统级能力，不做", ": system-level, not supported"))
                }
                .font(.caption).foregroundStyle(.tertiary).padding(.top, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func cardHeader<Accessory: View>(_ icon: String, _ tint: Color, _ title: String, _ subtitle: String,
                                             @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            accessory()
        }
    }

    private func labeledRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    private var dlnaCard: some View {
        card {
            cardHeader("dot.radiowaves.left.and.right", .green, "DLNA / UPnP",
                       L.t("AVTransport / RenderingControl / ConnectionManager，手机视频 App 可直接投到本机",
                          "AVTransport / RenderingControl / ConnectionManager; cast from video apps")) {
                Text(model.isRunning ? L.t("运行中", "Running") : L.t("已停止", "Stopped"))
                    .font(.caption).foregroundStyle(model.isRunning ? .green : .secondary)
            }
        }
    }

    private var castTrustCard: AnyView {
        let pairURL = "http://" + ((model.addressText.components(separatedBy: " · ").first ?? "").isEmpty
                                    ? "127.0.0.1:0" : (model.addressText.components(separatedBy: " · ").first ?? "")) + "/pair"
        return AnyView(card {
            cardHeader("key.fill", .orange, L.t("投屏配对", "Cast pairing"),
                       L.t("首次投屏需要配对确认；已配对设备可查看并移除", "Pair once before casting; paired devices can be viewed and removed")) {
                Toggle("", isOn: Binding(get: { trust.pairingRequired }, set: { trust.setPairingRequired($0) }))
                    .labelsHidden()
            }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if let code = trust.pairingCode {
                        Text(L.t("配对码", "Pairing code") + "  " + code)
                            .font(.system(size: 20, weight: .bold, design: .monospaced))
                        Text(L.t("在手机浏览器打开 \(pairURL) 输入配对码，5 分钟内有效", "Open \(pairURL) on the phone and enter the code (valid 5 minutes)"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L.t("未生成配对码", "No pairing code"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(L.t("Cast+ 配对成功会自动信任手机；DLNA / NVA 手机可在浏览器打开 \(pairURL) 输入配对码",
                                 "Cast+ pairing trusts the phone automatically; for DLNA / NVA open \(pairURL) in the phone browser"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(L.t("生成配对码", "New code")) { _ = trust.startPairing() }
                    .controlSize(.small)
            }
            Divider()
            if trust.devices.isEmpty {
                Text(L.t("暂无已配对设备", "No paired devices yet"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(trust.devices) { dev in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(dev.name) · \(dev.protocolName)").font(.system(size: 12, weight: .medium))
                            Text(dev.ip).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L.t("移除", "Remove")) { trust.remove(ip: dev.ip) }
                            .controlSize(.small)
                    }
                }
            }
        })
    }

    private var phoneCastCard: some View {
        card {
            cardHeader("play.tv", .blue, L.t("手机投屏（云视听小电视 / 果多）", "Phone casting (Bilibili TV / GuoDuo)"),
                       L.t("云视听小电视、哔哩哔哩、果多投屏列表可搜到本机",
                          "Discoverable in 云视听小电视 / Bilibili / 果多 cast lists")) {
                Toggle("", isOn: Binding(get: { model.settings.castReceiveEnabled }, set: { model.setCastReceive($0) })).labelsHidden()
            }
            castPluginStatusRow
            if model.settings.castReceiveEnabled {
                HStack {
                    Text(L.t("果多账号", "GuoDuo account")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if model.guoduoAccountName.isEmpty {
                        Button(L.t("扫码登录…", "Sign in…")) { GuoDuoLoginController.shared.show() }.controlSize(.small)
                    } else {
                        Text(model.guoduoAccountName).font(.caption).foregroundStyle(.secondary)
                        Button(L.t("退出登录", "Sign out")) { Task { await model.guoduoLogout() } }.controlSize(.small)
                    }
                }
            }
        }
    }

    private var googleCastCard: AnyView {
        let available = CastService.resolveBinary() != nil
        return AnyView(card {
            cardHeader("tv", .indigo, "Google Cast",
                       available ? L.t("外挂 Go cast-receiver（默认关；需手机端支持 Cast）", "External Go cast-receiver (off by default; needs Cast on the phone)")
                                 : L.t("此版本不包含 cast-receiver", "Not included in this build")) {
                Toggle("", isOn: Binding(get: { model.settings.castEnabled }, set: { model.setCast($0) }))
                    .labelsHidden().disabled(!available)
            }
            if model.castPort != 0 {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(L.t("运行中 :\(model.castPort)", "Running :\(model.castPort)")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.leading, 32)
            }
        })
    }

    private var castPlusCard: some View {
        card {
            cardHeader("iphone.radiowaves.left.and.right", .orange, L.t("Cast+（华为鸿蒙无线投屏）", "Cast+ (HarmonyOS)"),
                       L.t("鸿蒙手机「无线投屏」可搜到本机；首次输配对码后免输码重连，窗口内可反控",
                          "HarmonyOS Wireless Projection; pair once with PIN, then auto-reconnect; reverse control in window")) {
                Toggle("", isOn: Binding(
                    get: { model.settings.castPlusEnabled },
                    set: { on in
                        if on && !PluginStore.shared.isInstalled(.castplus) { startInstall(.castplus) }
                        else { model.setCastPlus(on) }
                    })).labelsHidden()
            }
            pluginRow(.castplus, sizeText: L.t("约 2.2 MB", "~2.2 MB"))
            if model.settings.castPlusEnabled { castPlusStatusView }
        }
    }

    @ViewBuilder
    private var castPlusStatusView: some View {
        HStack(spacing: 6) {
            Image(systemName: castPlus.lastError == nil ? (castPlus.isPlaying ? "play.circle.fill" : "antenna.radiowaves.left.and.right") : "exclamationmark.triangle.fill")
                .foregroundStyle(castPlus.lastError == nil ? .green : .orange)
            Text(castPlus.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if castPlus.isRunning {
                Button(L.t("重启", "Restart")) { model.castPlusPluginDidChange() }.controlSize(.small)
            }
        }
        if let code = castPlus.pin { castPlusPinRow(code) }
        DisclosureGroup(isExpanded: $castPlusAdvanced) {
            castPlusAdvancedView
        } label: {
            Text(L.t("高级设置", "Advanced")).font(.caption.weight(.medium))
        }
    }

    private func castPlusPinRow(_ code: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            Text(L.t("配对码", "PIN")).font(.caption).foregroundStyle(.secondary)
            Text(code).font(.system(size: 20, weight: .bold, design: .monospaced))
            if let ip = castPlus.pairingIP { Text(ip).font(.caption).foregroundStyle(.secondary) }
            Spacer()
        }.padding(.leading, 32)
    }

    private var castPlusAdvancedView: AnyView {
        AnyView(VStack(alignment: .leading, spacing: 8) {
            labeledRow(L.t("绑定状态", "Binding"), castPlus.bindingText)
            if !castPlus.endpointText.isEmpty { labeledRow(L.t("本机监听", "Listening"), castPlus.endpointText) }
            if !castPlus.statsText.isEmpty { labeledRow(L.t("实时统计", "Live stats"), castPlus.statsText) }
            Divider()
            Picker(L.t("画质档位（切换后重连）", "Quality (reconnect after change)"), selection: Binding(
                get: { model.settings.castPlusProfile },
                set: { model.setCastPlusProfile($0) })) {
                ForEach(CastPlusProfile.all) { p in Text(p.title).tag(p.id) }
            }
            Picker(L.t("画面比例", "Video view mode"), selection: Binding(
                get: { model.settings.castPlusViewMode },
                set: { model.setCastPlusViewMode($0) })) {
                Text(L.t("自动裁剪黑边", "Auto crop sides")).tag("auto")
                Text(L.t("裁剪黑边", "Trim sides")).tag("trim-sides")
                Text(L.t("柔化侧边", "Soften sides")).tag("soft-sides")
                Text(L.t("紧凑（单应用）", "Compact (single app)")).tag("compact")
            }
            Toggle(isOn: Binding(
                get: { model.settings.castPlusMirrorControl },
                set: { model.setCastPlusMirrorControl($0) })) {
                Text(L.t("默认开启反控（窗口内按 C 可临时开关）", "Reverse control on by default (C toggles in window)"))
            }
            HStack(spacing: 8) {
                Button(L.t("重置配对身份", "Reset device identity")) { castPlus.resetIdentity() }.controlSize(.small)
                Button(L.t("打开数据目录", "Open data folder")) { castPlus.openDataDir() }.controlSize(.small)
                Spacer()
            }
            Text(L.t("反控：左键点击/长按/拖动、滚轮、方向键、右键或 Esc 返回；C 开关反控，F 全屏，M 静音，W 切换比例。占用 UDP 5684 / TCP 62110，与 CastPlus.app 及另一宿主互斥（只能开一个）。",
                     "Reverse control: click/long-press/drag, scroll, arrows, right-click/Esc for back; C toggle, F fullscreen, M mute, W aspect. Uses UDP 5684 / TCP 62110; only one Cast+ receiver may run."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6))
    }

    private var liveCard: some View {
        card {
            cardHeader("tv.inset.filled", .indigo, L.t("电视直播（Live TV）", "Live TV"),
                       L.t("自动发现并验证公开 IPTV 源，按分组选台", "Auto-discovers and verifies public IPTV sources, grouped picker")) {
                Toggle("", isOn: Binding(
                    get: { model.settings.liveEnabled },
                    set: { on in
                        if on && !PluginStore.shared.isInstalled(.live) { startInstall(.live) }
                        else { model.setLive(on) }
                    })).labelsHidden()
            }
            pluginRow(.live, sizeText: L.t("约 0.3 MB", "~0.3 MB"),
                      openLabel: L.t("直播管理", "Manage"),
                      openAction: { LiveWindowController.shared.show() })
        }
    }

    private var localSendCard: some View {
        card {
            cardHeader("arrow.up.arrow.down.circle", .teal, L.t("文件传送（LocalSend）", "File transfer (LocalSend)"),
                       L.t("手机 LocalSend / 简传或浏览器上传到本机；文件保存到 ~/Downloads/幕投/",
                          "LocalSend or browser upload; files saved to ~/Downloads/幕投/")) {
                Toggle("", isOn: Binding(get: { model.settings.localSendEnabled }, set: { model.setLocalSend($0) })).labelsHidden()
            }
            HStack(spacing: 8) {
                if model.localSendRunning {
                    Label(":" + String(model.localSendPort), systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                }
                Spacer()
                Text(model.webUploadURL).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                Button(L.t("消息与文件互传…", "Messages & Files…")) { MessageWindowController.shared.show() }.controlSize(.small)
            }
            .padding(.leading, 32)
        }
    }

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
                Text(L.t("正在后台安装果多取流核心插件…（云视听投屏已可用）", "Installing GuoDuo core plugin… (Bilibili TV casting is already available)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L.t("正在安装果多取流核心插件…（云视听投屏已可用）", "Installing GuoDuo core plugin… (Bilibili TV casting is already available)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        case .failed(let msg):
            HStack(spacing: 6) {
                Text(L.t("果多搜索/遥控暂不可用（云视听投屏可用）：\(msg)", "GuoDuo search/remote unavailable (Bilibili TV casting works): \(msg)"))
                    .font(.caption).foregroundStyle(.orange).lineLimit(2)
                Spacer()
                Button(L.t("重试", "Retry")) { startInstall(.lvguoCore) }.controlSize(.small)
            }
        default:
            if let v = installer.installed[.lvguoCore] {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    Text(L.t("果多取流核心插件 v\(v) 已安装", "GuoDuo core plugin v\(v) installed"))
                        .font(.caption).foregroundStyle(.secondary)
                    if let newV = installer.outdated[.lvguoCore] {
                        Text(L.t("有新版本 v\(newV)", "v\(newV) available"))
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button(L.t("更新", "Update")) { startInstall(.lvguoCore) }.controlSize(.small)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "puzzlepiece.extension").foregroundStyle(.secondary)
                    Text(L.t("果多取流核心插件：未安装（约 4 MB；云视听投屏仍可用）",
                             "GuoDuo core plugin: not installed (~4 MB; Bilibili TV casting still works)"))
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
            Text(L.t("版本 0.8.29 · 纯 Swift 原生 DLNA 投屏接收端（Macast 的 Swift 重写）",
                     "Version 0.8.29 · native Swift DLNA cast receiver (a Swift rewrite of Macast)"))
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
