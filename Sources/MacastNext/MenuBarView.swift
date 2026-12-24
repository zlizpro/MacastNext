import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var installer = PluginInstaller.shared
    @ObservedObject private var live = LiveService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: AppIcon.image ?? NSImage())
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.friendlyName).font(.headline).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.isRunning ? Color.green : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(model.isRunning ? L.t("正在接收投屏", "Receiving casts") : L.t("已停止", "Stopped"))
                            .font(.caption)
                            .foregroundStyle(model.isRunning ? Color.green : Color.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            if model.isRunning {
                Text(model.addressText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Button {
                model.toggle()
            } label: {
                Label(model.isRunning ? L.t("停止投屏", "Stop casting") : L.t("开始投屏", "Start casting"),
                      systemImage: model.isRunning ? "stop.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(model.isRunning ? Color.red : Color.accentColor)
            .keyboardShortcut("p", modifiers: .command)

            if model.isRunning {
                VStack(spacing: 8) {
                    settingRow(L.t("接收协议", "Protocol")) {
                        Picker("", selection: protocolSelection) {
                            Text("DLNA").tag("dlna")
                            Text("DLNA + Cast").tag("dlna+cast")
                            Text("DLNA + AirPlay").tag("dlna+airplay")
                            Text("DLNA + NVA").tag("dlna+nva")
                            Text("DLNA + Cast + AirPlay").tag("dlna+cast+airplay")
                            Text("DLNA + Cast + NVA").tag("dlna+cast+nva")
                            Text("DLNA + AirPlay + NVA").tag("dlna+airplay+nva")
                            Text("DLNA + Cast + AirPlay + NVA").tag("dlna+cast+airplay+nva")
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 170)
                    }
                    settingRow(L.t("文件传送", "File transfer"), subtitle: "LocalSend") {
                        Toggle("", isOn: Binding(get: { model.settings.localSendEnabled }, set: { model.setLocalSend($0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .frame(width: 170, alignment: .trailing)
                    }
                    settingRow(L.t("播放器", "Player")) {
                        Picker("", selection: Binding(get: { model.playerKind }, set: { model.setPlayer($0) })) {
                            ForEach(PlayerKind.allCases, id: \.self) { k in
                                Text(k.title).tag(k)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 170)
                    }
                    if installer.installed[.live] != nil && model.settings.liveEnabled {
                        settingRow(L.t("电视直播", "Live TV")) {
                            liveChannelMenu
                                .frame(width: 170)
                        }
                    }
                    settingRow(L.t("消息 / 发文件", "Messages / Files")) {
                        Button(L.t("打开窗口…", "Open…")) { MessageWindowController.shared.show() }
                            .controlSize(.small)
                            .frame(width: 170, alignment: .trailing)
                    }
                }
            }

            if let np = model.nowPlaying, np.transport == .playing || np.transport == .pausedPlayback {
                VStack(alignment: .leading, spacing: 7) {
                    Text(np.title).font(.callout.weight(.semibold)).lineLimit(1)
                    Text("\(np.source) · \(np.transportLabel)")
                        .font(.caption2).foregroundStyle(.secondary)
                    if model.photoMode && model.photoCount > 0 {
                        HStack(spacing: 8) {
                            Button(L.t("◀ 上一张", "◀ Prev")) { model.photoStep(-1) }
                                .buttonStyle(.bordered)
                            Button(L.t("下一张 ▶", "Next ▶")) { model.photoStep(1) }
                                .buttonStyle(.bordered)
                            Button(model.photoAuto ? L.t("⏸ 轮播中", "⏸ Slideshow") : L.t("▶ 自动轮播", "▶ Slideshow")) { model.togglePhotoAuto() }
                                .buttonStyle(.bordered)
                            Spacer(minLength: 0)
                            Text("\(model.photoIndex + 1) / \(model.photoCount)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ProgressView(value: np.duration > 0 ? min(np.position / np.duration, 1) : 0)
                        HStack {
                            Text(formatTime(np.position))
                            Spacer()
                            Text(formatTime(np.duration))
                        }
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Button {
                            model.togglePlayPause()
                        } label: {
                            Label(np.transport == .playing ? L.t("暂停", "Pause") : L.t("播放", "Play"),
                                  systemImage: np.transport == .playing ? "pause.fill" : "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            model.stopPlayback()
                        } label: {
                            Label(L.t("停止", "Stop"), systemImage: "stop.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }

            Divider()

            HStack(spacing: 12) {
                Button {
                    SettingsWindowController.shared.show()
                } label: {
                    Label(L.t("设置…", "Settings…"), systemImage: "gearshape")
                }
                Button {
                    model.openConfigDirectory()
                } label: {
                    Label(L.t("配置目录", "Config folder"), systemImage: "folder")
                }
                Button {
                    model.copyAddress()
                } label: {
                    Label(L.t("复制地址", "Copy address"), systemImage: "doc.on.doc")
                }
                Spacer()
                Button(L.t("退出", "Quit")) { model.quitNow() }
                    .keyboardShortcut("q", modifiers: .command)
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(14)
        .frame(width: 320)
    }

    /// One tidy settings row: caption label (+ optional tiny subtitle) on the left, control on the right.
    @ViewBuilder
    private func settingRow<Control: View>(_ title: String, subtitle: String? = nil,
                                           @ViewBuilder _ control: () -> Control) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if let s = subtitle {
                    Text(s).font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 6)
            control()
        }
    }

    /// Protocol picker: DLNA always on, plus any combination of Cast / AirPlay / NVA (哔哩必连).
    private var protocolSelection: Binding<String> {
        Binding(
            get: {
                var tags = ["dlna"]
                if model.settings.castEnabled { tags.append("cast") }
                if model.settings.airplayEnabled { tags.append("airplay") }
                if model.settings.nvaEnabled { tags.append("nva") }
                return tags.joined(separator: "+")
            },
            set: { v in
                model.setCast(v.contains("cast"))
                model.setAirPlay(v.contains("airplay"))
                model.setNVA(v.contains("nva"))
            }
        )
    }

    /// Selection = the URL currently *playing*; picking a channel starts it.
    /// When playback is stopped (e.g. the player window was closed) the selection reports nil
    /// again, so re-picking the same channel still changes the value and fires the setter —
    /// the old binding kept returning the last URL, and re-picking that same entry did nothing
    /// (window never popped back up).
    /// 菜单栏「电视直播」下拉：按分组（央视 / 卫视 / 地方 / 港澳台）二级菜单选台；
    /// 底部有「更新直播源」「直播管理…」。仅 live 插件已安装且启用时显示。
    private var liveChannelMenu: some View {
        let groups = live.groupList
        let byGroup = Dictionary(grouping: live.channels, by: { $0.group })
        let title = model.nowPlaying?.title ?? L.t("选择频道", "Pick channel")
        return Menu {
            if groups.isEmpty {
                Button(live.updating ? L.t("正在更新直播源…", "Updating sources…")
                                     : L.t("还没有频道，点「更新直播源」", "No channels — Update sources")) {}
                    .disabled(true)
            } else {
                ForEach(groups, id: \.self) { g in
                    Menu("\(g) (\(byGroup[g]?.count ?? 0))") {
                        ForEach(byGroup[g] ?? []) { ch in
                            Button(ch.name) { model.playLive(ch) }
                        }
                    }
                }
                Divider()
            }
            Button(L.t("更新直播源", "Update sources")) { live.runUpdate() }
                .disabled(live.updating)
            Button(L.t("直播管理…", "Manage Live TV…")) { LiveWindowController.shared.show() }
        } label: {
            Text(title).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
    }
}
