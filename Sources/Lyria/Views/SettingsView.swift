import AppKit
import LyriaCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppSession

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SettingRow(title: "允许经 MCP 控制", detail: "关闭后 MCP 客户端无法连接本机播放") {
                    SettingToggle(
                        isOn: Binding(
                            get: { store.mcpEnabled },
                            set: { store.setMCPEnabled($0) }
                        ),
                        label: "允许经 MCP 控制"
                    )
                }
                SettingRow(title: "本地 HTTP API", detail: "可选，默认关闭 · 端口 17890") {
                    HStack(spacing: 8) {
                        PillButton(title: "复制") {
                            store.copyHTTPBaseURL()
                        }
                        SettingToggle(
                            isOn: Binding(
                                get: { store.httpEnabled },
                                set: { store.setHTTPEnabled($0) }
                            ),
                            label: "本地 HTTP API"
                        )
                    }
                }
                SettingRow(title: "登录时启动", detail: LaunchAtLoginCopy.detail) {
                    SettingToggle(
                        isOn: Binding(
                            get: { store.launchAtLogin },
                            set: { store.setLaunchAtLogin($0) }
                        ),
                        label: "登录时启动"
                    )
                }
                SettingRow(title: "外观 · Deep Space", detail: "左右栏同色深空底，无壁纸吸色 vibrancy") {
                    PillButton(title: "当前主题") {
                        store.showToast("外观固定为 Deep Space")
                    }
                }
                SettingRow(title: LibraryCleanupCopy.rowTitle, detail: LibraryCleanupCopy.rowDetail) {
                    PillButton(title: LibraryCleanupCopy.rowButton) {
                        store.requestLibraryCleanup()
                    }
                    .disabled(store.scanSession.isRunning)
                }
            }
            .lyriaChromeContentPadding()
        }
        .onAppear { store.refreshLaunchAtLogin() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshLaunchAtLogin()
        }
    }
}
