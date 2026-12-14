import SwiftUI

/// One switch controls every endpoint exported by the same bundle.
struct DriverRow: View {
    let driver: Driver
    @ObservedObject var model: Dashboard
    @State private var details = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // 2026-12-14: Unknown hosts retain the original icon, title and device controls.
                let host = model.hosts[driver.id]
                Group {
                    if let host {
                        Image(nsImage: host.icon).resizable().scaledToFit()
                    } else {
                        Image(systemName: "waveform")
                            .font(.title2).foregroundStyle(Color.accentColor)
                            .frame(width: 36, height: 36)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: host?.name ?? driver.name).font(.headline).textSelection(.enabled)
                    if let host, host.name != driver.name {
                        Text(verbatim: driver.name).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    if driver.endpoints.count > 1 {
                        Button {
                            expanded.toggle()
                        } label: {
                            Label(tr("受影响设备", "Affected devices") + " (\(driver.endpoints.count))",
                                  systemImage: expanded ? "chevron.down" : "chevron.right")
                        }
                        .buttonStyle(.link)
                    } else if let endpoint = driver.endpoints.first {
                        Text(direction(endpoint)).foregroundStyle(.secondary)
                    }
                    if driver.hiddenOnly {
                        Text(tr("驱动已加载，设备不在系统声音列表中显示。", "The driver is loaded. Its devices are hidden from Sound settings."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if driver.block == nil && driver.needsRepair {
                        Text(tr("停用前需确认修复 Info.plist 权限", "Review Info.plist permissions before disabling"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if driver.endpoints.isEmpty && driver.installed && driver.block == nil {
                        Text(tr("暂无活动设备，可停用插件", "No active devices. Plug-in can be disabled."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let warning = driver.block?.message ?? pendingMessage {
                        Text(warning).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Button {
                    details = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("详情", "Details") + " " + driver.name)
                .popover(isPresented: $details) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: driver.file).bold()
                        Text(verbatim: driver.bundle)
                        Text(verbatim: driver.version + "  " + driver.team)
                        ForEach(driver.endpoints, id: \.uid) { endpoint in
                            Text(verbatim: endpoint.name + " · " + direction(endpoint) + hiddenLabel(endpoint))
                        }
                        if driver.stored {
                            Text(tr("原插件已保管，恢复时将校验签名和文件摘要。", "Original plug-in stored. Restore verifies the signature and digest."))
                        } else if driver.transaction != nil && driver.block == nil {
                            Text(tr("原文件已放回并通过校验，请在所属软件中测试声音。", "Original files restored and verified. Test audio in the host app."))
                        }
                        if driver.canRevertRepair {
                            Button(tr("恢复停用前的权限…", "Restore Original Permissions…")) {
                                details = false
                                model.plan = Plan(rows: [driver], revertRepair: true)
                            }
                            .disabled(model.locked)
                        }
                        if let reason = driver.block { Text(reason.message) }
                    }
                    .textSelection(.enabled).padding().frame(maxWidth: 400)
                }
                Text(state).font(.callout).foregroundStyle(.secondary)
                Toggle(driver.name, isOn: Binding(
                    get: { driver.installed && !driver.stored },
                    set: { _ in model.plan = Plan(rows: [driver]) }
                ))
                .labelsHidden().toggleStyle(.switch)
                .disabled(model.locked || driver.block != nil)
            }
            if expanded {
                ForEach(driver.endpoints, id: \.uid) { endpoint in
                    Text(verbatim: endpoint.name + " · " + direction(endpoint) + hiddenLabel(endpoint)).padding(.leading, 48)
                }
            }
        }
        .padding(14)
    }

    /// 2026-12-13: A disabled plug-in can remain loaded even without a visible device.
    /// Launching the host app is relevant only when restoring a device.
    private var pendingMessage: String? {
        guard driver.pending else { return nil }
        if driver.stored {
            return tr("驱动已移出，系统尚未卸载此插件。",
                      "Driver moved. The plug-in is still loaded.")
        }
        return Block.restart.message
    }

    /// Never label a missing or unverified package as enabled.
    private var state: String {
        if driver.pending { return tr("待生效", "Pending") }
        if driver.block != nil { return tr("受限", "Restricted") }
        if driver.hiddenOnly { return tr("已启用（隐藏）", "Enabled (hidden)") }
        if driver.installed && driver.endpoints.isEmpty { return tr("已安装", "Installed") }
        return driver.stored ? tr("已停用", "Disabled") : tr("已启用", "Enabled")
    }

    /// Mixed plug-ins need individual visibility labels in the expanded list.
    private func hiddenLabel(_ endpoint: Endpoint) -> String {
        endpoint.hidden == true ? tr("（隐藏）", " (hidden)") : ""
    }

    /// Show only the directions actually reported by Core Audio.
    private func direction(_ endpoint: Endpoint) -> String {
        if endpoint.input && endpoint.output { return tr("输入和输出", "Input and output") }
        if endpoint.input { return tr("仅输入", "Input only") }
        if endpoint.output { return tr("仅输出", "Output only") }
        return "—"
    }
}
