import SwiftUI

/// Localized highlights shipped with the installed app, independent of GitHub availability.
struct ReleaseNotesView: View {
    let updates: UpdateService
    @Environment(\.dismiss) private var dismiss

    /// Each entry describes one user-visible change and its matching SF Symbol.
    private struct Highlight {
        let symbol: String
        let title: String
        let detail: String
    }

    /// Keep the version guard in sync with MARKETING_VERSION to avoid showing stale notes.
    private static let notesVersion = "0.1.2"

    /// Never substitute notes for a different release when the catalog has not yet been updated.
    private var highlights: [Highlight] {
        guard updates.version == Self.notesVersion else { return [] }
        return [
            Highlight(
                symbol: "arrow.down.circle",
                title: tr("启动时检查更新", "Check for updates on launch"),
                detail: tr("发现新版时可选择下载并安装。校验通过后，应用会自动重新打开。",
                           "Choose Download and Install to verify the update and reopen HALSwitch.")
            ),
            Highlight(
                symbol: "arrow.triangle.2.circlepath",
                title: tr("重启音频服务", "Restart the audio service"),
                detail: tr("设备变更待生效时，可重启音频服务并自动复查。",
                           "Restart audio to apply pending changes and check devices again.")
            ),
            Highlight(
                symbol: "questionmark.circle",
                title: tr("了解虚拟声卡", "Learn about virtual audio devices"),
                detail: tr("在主窗口查看常见用途和停用后可能产生的影响。",
                           "See what virtual devices do and how disabling them affects your apps.")
            ),
            Highlight(
                symbol: "waveform",
                title: tr("直接管理已安装的插件", "Manage installed plug-ins directly"),
                detail: tr("停用独立的 HAL 虚拟插件前，无需先打开所属软件。",
                           "Disable standalone HAL plug-ins without opening the host app first.")
            )
        ]
    }

    /// Present only builds with bundled notes. About still links to release history for other builds.
    static func shouldPresent(_ updates: UpdateService) -> Bool {
        updates.version == notesVersion
            && ReleaseNotesHistory(defaults: .standard).shouldPresent(updates.version)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("HALSwitch 更新日志", "What’s New in HALSwitch"))
                        .font(.title.bold())
                    Text(tr("版本 ", "Version ") + updates.version)
                        .foregroundStyle(.secondary)
                }
            }

            // Keep the actions visible even when translations need more than one line.
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if highlights.isEmpty {
                        Text(tr("此版本暂无内置更新日志。", "No bundled notes for this version."))
                    }
                    ForEach(highlights, id: \.symbol) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 36, height: 36)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.headline)
                                Text(item.detail)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            Divider()
            HStack {
                if let homepage = updates.homepage {
                    Link(destination: homepage.appendingPathComponent("releases")) {
                        Label(tr("查看所有版本", "View all releases"), systemImage: "arrow.up.right")
                    }
                }
                Spacer()
                Button(tr("知道了", "Got It")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 460, height: 400)
        .onAppear {
            if !highlights.isEmpty {
                ReleaseNotesHistory(defaults: .standard).didPresent(updates.version)
            }
        }
    }
}
