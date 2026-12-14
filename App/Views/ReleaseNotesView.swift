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
    private static let notesVersion = "0.1.3"

    /// Never substitute notes for a different release when the catalog has not yet been updated.
    private var highlights: [Highlight] {
        guard updates.version == Self.notesVersion else { return [] }
        return [
            // 2026-12-14: Keep the two approved sections in sync with the v0.1.3 release.
            Highlight(
                symbol: "app.badge",
                title: tr("更直观地识别虚拟声卡", "Identify virtual audio devices at a glance"),
                detail: tr("支持显示虚拟声卡所属应用的原生图标和应用名称，首批支持贝锐向日葵和 ToDesk。\n保留原始声卡名称，方便核对设备。无法识别所属应用时，保持原有显示方式。",
                           "See the app’s native icon and name, starting with Sunlogin (AweSun) and ToDesk. The original device name stays visible. Unrecognized devices keep their previous appearance.")
            ),
            Highlight(
                symbol: "arrow.triangle.2.circlepath",
                title: tr("优化虚拟声卡停用体验", "After disabling a device"),
                detail: tr("停用虚拟声卡后，主动提示重启音频服务，让设备从系统声音列表中隐藏。\n支持立即重启或稍后操作，无需重启 Mac。",
                           "HALSwitch now prompts you to restart the audio service to hide the device in Sound settings. Restart audio now or later without restarting your Mac.")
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
