import Foundation

/// Settings copy and toasts for 「登录时启动」.
public enum LaunchAtLoginCopy {
    public static let detail = "登录 Mac 后自动打开 Lyria"
    public static let enabledToast = "已设置登录时启动"
    public static let disabledToast = "已关闭登录时启动"
    public static let needsApproval = "请在系统设置中允许 Lyria 登录时启动"
    public static let enableFailed = "无法设置登录时启动"
    public static let disableFailed = "无法关闭登录时启动"
}

/// D1 / C1 mapping. `statusEnabled` is true only for `SMAppService.Status.enabled`.
public enum LaunchAtLoginRules {
    public static func isOn(statusEnabled: Bool) -> Bool {
        statusEnabled
    }

    /// Toast after a set attempt. `requiresApproval` wins over success when turning on.
    public static func toast(
        wantedOn: Bool,
        nowEnabled: Bool,
        requiresApproval: Bool,
        threw: Bool
    ) -> String {
        if threw {
            return wantedOn ? LaunchAtLoginCopy.enableFailed : LaunchAtLoginCopy.disableFailed
        }
        if wantedOn {
            if requiresApproval { return LaunchAtLoginCopy.needsApproval }
            if nowEnabled { return LaunchAtLoginCopy.enabledToast }
            return LaunchAtLoginCopy.enableFailed
        }
        if !nowEnabled { return LaunchAtLoginCopy.disabledToast }
        return LaunchAtLoginCopy.disableFailed
    }

    public static func shouldOpenSystemSettings(wantedOn: Bool, requiresApproval: Bool, threw: Bool) -> Bool {
        wantedOn && requiresApproval && !threw
    }
}
