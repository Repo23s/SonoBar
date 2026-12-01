import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let showPanel = Notification.Name("com.repo23s.sonobar.showPanel")

    private var statusBar: StatusBarController?
    private let headphones = HeadphoneController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if handOffToExistingInstance() { return }
        installMainMenu()
        let bar = StatusBarController(headphones: headphones)
        statusBar = bar
        headphones.onAutoConnected = { [weak bar] in bar?.showPanel() }
        headphones.start()
        LaunchAtLogin.restoreIfNeeded()
        if let model = Self.demoModel() {
            headphones.enterDemo(model)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak bar] in
            bar?.showPanel()
        }
        observeSleep()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.headphones.pollAutoConnect()
                self?.statusBar?.refreshIcon()
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme == "sonobar" }) else { return }
        let model = HeadphoneModel.detect(name: url.host ?? "") ?? .wh1000xm5
        if url.host == "demo" || url.path.lowercased().contains("demo") || url.host == nil {
            headphones.enterDemo(.wh1000xm5)
        } else if HeadphoneModel.detect(name: url.host ?? "") != nil {
            headphones.enterDemo(model)
        }
        statusBar?.showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusBar?.showPanel()
        return true
    }

    private func handOffToExistingInstance() -> Bool {
        let me = NSRunningApplication.current
        guard let bundleID = me.bundleIdentifier else { return false }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { $0 != me }
        guard let existing = others.first else { return false }
        existing.activate(options: [])
        DistributedNotificationCenter.default().postNotificationName(
            Self.showPanel, object: nil, deliverImmediately: true)
        NSApp.terminate(nil)
        return true
    }

    private func installMainMenu() {
        DistributedNotificationCenter.default().addObserver(
            forName: Self.showPanel, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.statusBar?.showPanel() }
        }
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About SonoBar", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SonoBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
        NSApp.servicesMenu = nil
    }

    @objc private func showAbout() {
        headphones.page = .about
        statusBar?.showPanel()
    }

    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.headphones.prepareForSleep() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.headphones.resumeAfterWake() }
        }
    }

    private static func demoModel() -> HeadphoneModel? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--demo") else { return nil }
        if let flag = arguments.firstIndex(of: "--model"), arguments.indices.contains(flag + 1) {
            return HeadphoneModel.detect(name: arguments[flag + 1]) ?? .wh1000xm5
        }
        return .wh1000xm5
    }
}
