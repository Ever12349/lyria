import LyriaCore
import ServiceManagement

/// Thin wrapper around `SMAppService.mainApp`. UI reads `isEnabled` only (D1).
enum LaunchAtLogin {
    struct Result {
        var isOn: Bool
        var toast: String
        var openSettings: Bool
    }

    static var isEnabled: Bool {
        LaunchAtLoginRules.isOn(statusEnabled: SMAppService.mainApp.status == .enabled)
    }

    static func setEnabled(_ wanted: Bool) -> Result {
        if wanted == isEnabled {
            return Result(
                isOn: wanted,
                toast: wanted ? LaunchAtLoginCopy.enabledToast : LaunchAtLoginCopy.disabledToast,
                openSettings: false
            )
        }

        var threw = false
        do {
            if wanted {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            threw = true
        }

        let status = SMAppService.mainApp.status
        let nowEnabled = status == .enabled
        let requiresApproval = status == .requiresApproval
        return Result(
            isOn: LaunchAtLoginRules.isOn(statusEnabled: nowEnabled),
            toast: LaunchAtLoginRules.toast(
                wantedOn: wanted,
                nowEnabled: nowEnabled,
                requiresApproval: requiresApproval,
                threw: threw
            ),
            openSettings: LaunchAtLoginRules.shouldOpenSystemSettings(
                wantedOn: wanted,
                requiresApproval: requiresApproval,
                threw: threw
            )
        )
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
