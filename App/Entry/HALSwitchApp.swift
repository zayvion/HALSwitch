import SwiftUI

/// One native window, with shared menu actions and no background status item.
@main struct HALSwitchApp: App {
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
                Button(tr("检查更新…", "Check for Updates…")) {
                    openWindow(id: "main")
                    model.about = true
                    Task { await updates.check(manual: true) }
                }
            }
        }
    }
}
