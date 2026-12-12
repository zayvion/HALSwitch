import SwiftUI

/// Shared About and update panel. Release text is never interpreted as markup.
struct AboutView: View {
    @ObservedObject var updates: UpdateService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("automatic") private var automatic = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text("HALSwitch").font(.title.bold())
                    Text(tr("版本 ", "Version ") + updates.version).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("© 2026 Zayvion")
                Spacer()
                Link("me@lzllzl.cn", destination: URL(string: "mailto:me@lzllzl.cn")!)
            }
            if let homepage = updates.homepage {
                LabeledContent(tr("GitHub 仓库", "GitHub repository")) {
                    Link(destination: homepage) {
                        Label(String(homepage.path.dropFirst()), systemImage: "arrow.up.right.square")
                    }
                    .help(homepage.absoluteString)
                }
            }
            Divider()
            LabeledContent(tr("外观", "Appearance"),
                           value: scheme == .dark ? tr("跟随系统 · 深色", "System · Dark") : tr("跟随系统 · 浅色", "System · Light"))
            Toggle(tr("自动检查更新", "Automatically check for updates"), isOn: $automatic)
                .toggleStyle(.switch)
                .onChange(of: automatic) { enabled in
                    if enabled { Task { await updates.check() } }
                }
            Text(tr("每 24 小时检查 GitHub Releases，不会自动下载安装。", "Checks GitHub Releases daily. No automatic downloads."))
                .foregroundStyle(.secondary)
            if let release = updates.release, let page = updates.page {
                Text(tr("发现新版本 ", "New version ") + release.tag_name).bold()
                ScrollView { Text(verbatim: String((release.body ?? "").prefix(1500))) }.frame(height: 100)
                Link(tr("查看发布页", "View Release"), destination: page)
            }
            if !updates.status.isEmpty { Text(updates.status) }
            HStack {
                Button(tr("检查更新", "Check for Updates")) {
                    Task { await updates.check(manual: true) }
                }.disabled(updates.checking)
                if updates.checking { ProgressView().controlSize(.small) }
                Spacer()
                Button(updates.release == nil ? tr("完成", "Done") : tr("稍后", "Later")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24).frame(width: 440)
    }
}
