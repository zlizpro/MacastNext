//
//  PluginStore.swift
//  MacastNext
//
//  插件目录/下载/校验/安装 逻辑已抽到共享包 MacPluginKit。
//  这里只做类型桥接 + 宿主配置（目录、文案、日志、安装后联动）。
//

import Foundation
@_exported import MacPluginKit

typealias PluginStore = MacPluginKit.PluginStore
typealias PluginInstaller = MacPluginKit.PluginInstaller
typealias PluginKind = MacPluginKit.PluginKind
typealias PluginManifest = MacPluginKit.PluginManifest
typealias PluginCatalogEntry = MacPluginKit.PluginCatalogEntry
typealias PluginInstallState = MacPluginKit.PluginInstallState
typealias PluginInstallError = MacPluginKit.PluginInstallError

extension PluginKind {
    var title: String { L.t(zhTitle, enTitle) }
}

/// 幕投的插件配置：共用檐雀的插件目录与 Release 资产。
func configureMacPluginKit() {
    PluginKit.shared.configure(PluginKitConfig(
        appSupportDirName: "MacastNext",
        catalogEnvVar: "MACAST_PLUGIN_CATALOG_URL",
        defaultCatalogURLString: "https://zlizpro.github.io/eaves-sparrow/plugins.json",
        localize: { zh, en in L.t(zh, en) },
        logInfo: { line in Log.shared.info(line) },
        logError: { line in Log.shared.error(line) },
        afterInstall: { kind in
            switch kind {
            case .lvguoCore:
                if AppModel.shared.settings.guoduoEnabled {
                    AppModel.shared.castPluginDidChange()
                } else {
                    AppModel.shared.setGuoduo(true)
                }
            case .live:
                AppModel.shared.setLive(true)
            case .castplus:
                if AppModel.shared.settings.castPlusEnabled { AppModel.shared.castPlusPluginDidChange() } else { AppModel.shared.setCastPlus(true) }
            default:
                break
            }
        },
        afterUpdate: { kind in
            switch kind {
            case .lvguoCore:
                if AppModel.shared.settings.guoduoEnabled || AppModel.shared.settings.castReceiveEnabled {
                    AppModel.shared.castPluginDidChange()
                }
            case .castplus:
                if AppModel.shared.settings.castPlusEnabled { AppModel.shared.castPlusPluginDidChange() }
            default:
                break
            }
        },
        afterUninstall: { kind in
            switch kind {
            case .lvguoCore:
                if AppModel.shared.settings.castReceiveEnabled {
                    AppModel.shared.castPluginDidChange()
                } else {
                    AppModel.shared.setGuoduo(false)
                }
            case .live:
                AppModel.shared.setLive(false)
            case .castplus:
                if AppModel.shared.settings.castPlusEnabled { AppModel.shared.setCastPlus(false) }
            default:
                break
            }
        }
    ))
}
