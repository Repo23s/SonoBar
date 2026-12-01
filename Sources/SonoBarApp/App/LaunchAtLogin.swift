import Foundation
import ServiceManagement

/// Login item wrapper. The approach follows Budsy (MIT, Vedat Kılıç): macOS
/// ties the registration to the bundle id and the on-disk path, so an ad-hoc
/// reinstall silently drops it. The preference is re-applied at launch.
enum LaunchAtLogin {
    private static let preferenceKey = "launchAtLogin"

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var wantsLaunch: Bool {
        UserDefaults.standard.bool(forKey: preferenceKey)
    }

    static func set(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: preferenceKey)
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("SonoBar launch at login failed: \(error.localizedDescription)")
        }
    }

    static func restoreIfNeeded() {
        let status = SMAppService.mainApp.status
        guard wantsLaunch, status != .enabled, status != .requiresApproval else { return }
        set(true)
    }
}
