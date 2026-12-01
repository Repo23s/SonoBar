import AppKit
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var panel: NSPanel?
    private var hosting: NSHostingView<PanelRoot>?
    private let headphones: HeadphoneController

    init(headphones: HeadphoneController) {
        self.headphones = headphones
        super.init()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        statusItem = item
        refreshIcon()
    }

    func refreshIcon() {
        guard let button = statusItem?.button else { return }
        let symbol = headphones.model?.symbolName ?? "headphones"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "SonoBar")
            ?? NSImage(systemSymbolName: "headphones", accessibilityDescription: "SonoBar")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        if headphones.isConnected {
            button.title = batteryTitle()
            button.appearsDisabled = false
        } else {
            button.title = ""
            button.appearsDisabled = !headphones.isConnecting
        }
        button.toolTip = headphones.isConnected
            ? "SonoBar — \(headphones.deviceName ?? "Sony headphones")"
            : "SonoBar — not connected"
    }

    func showPanel() {
        if panel == nil { buildPanel() }
        position()
        panel?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        relayout()
    }

    @objc private func togglePanel() {
        if panel?.isVisible == true {
            panel?.orderOut(nil)
        } else {
            showPanel()
        }
    }

    private func buildPanel() {
        let root = PanelRoot(headphones: headphones, relayout: { [weak self] in self?.relayout() })
        let hosting = NSHostingView(rootView: root)
        hosting.frame.size = NSSize(width: 340, height: 280)
        self.hosting = hosting
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hosting
        self.panel = panel
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, panel.isVisible else { return }
                let point = event.locationInWindow
                if panel.frame.contains(point) { return }
                if let button = self.statusItem?.button, let window = button.window {
                    let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
                    if rect.contains(point) { return }
                }
                panel.orderOut(nil)
            }
        }
    }

    private func relayout() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let hosting = self.hosting, let panel = self.panel else { return }
            hosting.layoutSubtreeIfNeeded()
            var size = hosting.fittingSize
            size.width = 340
            size.height = min(600, max(140, size.height))
            panel.setContentSize(size)
            self.position()
        }
    }

    private func position() {
        guard let panel, let button = statusItem?.button, let window = button.window else { return }
        let rect = button.convert(button.bounds, to: nil)
        let screenRect = window.convertToScreen(rect)
        let size = panel.frame.size
        let x = screenRect.midX - size.width / 2
        let y = screenRect.minY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: max(8, x), y: y))
    }

    private func batteryTitle() -> String {
        let battery = headphones.status.battery
        if let single = battery.single { return " \(single)%" }
        if let left = battery.left, let right = battery.right { return " \(left)/\(right)" }
        return ""
    }
}
