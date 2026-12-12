import SwiftUI

/// One native window, with shared menu actions and no background status item.
@main struct HALSwitchApp: App {
    @NSApplicationDelegateAdaptor(IconDelegate.self) private var iconDelegate
    @StateObject private var model = Dashboard()
    @StateObject private var updates = UpdateService()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("HALSwitch", id: "main") {
            MainView(model: model, updates: updates)
        }
        .defaultSize(width: 610, height: 510)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(tr("关于 HALSwitch", "About HALSwitch")) {
                    openWindow(id: "main")
                    model.about = true
                }
                .disabled(updates.installing)
                Button(tr("检查更新…", "Check for Updates…")) {
                    openWindow(id: "main")
                    model.about = true
                    Task { await updates.check(.manual) }
                }
                .disabled(updates.installing)
            }
        }
    }
}

/// Set the running Dock tile from this build even when Launch Services supplies a placeholder.
@MainActor private final class IconDelegate: NSObject, NSApplicationDelegate {
    /// 2026-12-13: Leave the system default intact if a damaged bundle cannot decode its icon.
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let icon = NSImage(contentsOf: url), icon.isValid else { return }
        NSApp.applicationIconImage = icon
    }
}
