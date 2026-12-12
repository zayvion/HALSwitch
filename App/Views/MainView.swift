import Combine
import SwiftUI

/// The approved single-window layout without prototype controls or simulated devices.
struct MainView: View {
    @ObservedObject var model: Dashboard
    @ObservedObject var updates: UpdateService
    @State private var help = false
    private let tick = Timer.publish(every: 600, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("虚拟声卡", "Virtual audio devices")).font(.largeTitle.bold())
                Spacer()
                if model.loading || model.changing { ProgressView().controlSize(.small) }
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(tr("重新检测", "Scan again"))
                .keyboardShortcut("r")
                .disabled(model.changing || model.loading)
            }
            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                Text(summary).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.rows) { driver in
                            DriverRow(driver: driver, model: model)
                            if driver.id != model.rows.last?.id { Divider().padding(.leading, 58) }
                        }
                    }
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                    .padding(1)
                }
            }
            Button(tr("为什么找不到某个设备？", "Why is a device missing?")) { help = true }
                .buttonStyle(.link)
                .popover(isPresented: $help) {
                    Text(tr("已安装的独立 HAL 虚拟插件无需启动所属软件即可停用。系统组件、实体声卡和系统扩展请通过原软件管理。组合及多输出设备请在“音频 MIDI 设置”中管理。",
                            "Installed virtual HAL plug-ins can be disabled even if the host app is closed. Manage hardware and extensions in their own apps, and aggregate or multi-output devices in Audio MIDI Setup."))
                        .frame(width: 320).fixedSize(horizontal: false, vertical: true).padding()
                }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Text(tr("切换驱动会影响这台 Mac 的所有用户。", "Changes affect all users on this Mac."))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(tr("撤销上次变更", "Undo Last Change")) {
                    if let row = model.last { model.plan = Plan(rows: [row]) }
                }
                .disabled(model.locked || model.last == nil || model.last?.block != nil)
            }
            HStack {
                Button(tr("关于 HALSwitch", "About HALSwitch")) { model.about = true }
                if let release = updates.release {
                    Button(tr("发现新版本 ", "Update available ") + release.tag_name) { model.about = true }
                }
                Spacer()
                Text("© 2026 Zayvion").foregroundStyle(.secondary)
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(24)
        .frame(minWidth: 550, minHeight: 410)
        .toolbar {
            Button(tr("恢复全部", "Restore All")) {
                model.plan = Plan(rows: model.recoverable, skipped: model.rows.filter { $0.stored && $0.block != nil })
            }
            .disabled(model.locked || model.recoverable.isEmpty)
        }
        .sheet(isPresented: $model.about) { AboutView(updates: updates) }
        .sheet(item: $model.plan) { request in
            ConfirmationView(request: request, model: model)
                .id(request.id)
        }
        .alert(tr("请核对操作结果", "Review changes"), isPresented: Binding(
            get: { model.result != nil }, set: { if !$0 { model.result = nil } }
        )) {
            Button(tr("知道了", "OK")) { model.result = nil }
        } message: { Text(model.result ?? "") }
        .task {
            model.start()
            await updates.check()
        }
        .onReceive(tick) { _ in Task { await updates.check() } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            model.refresh()
            Task { await updates.check() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }

    /// Empty and failed scans are distinct states.
    private var summary: String {
        if model.rows.isEmpty {
            return model.loading ? tr("正在检测…", "Scanning…") : tr("未发现可管理的虚拟声卡", "No manageable devices found")
        }
        if model.changing {
            return tr("正在请求授权或核对声卡状态…", "Requesting authorization or checking audio devices…")
        }
        return tr("切换时由 macOS 请求管理员授权。停用后可在这里恢复。",
                  "macOS requests administrator access for changes. Restore disabled devices here.")
    }
}

/// Each sheet owns fresh consent state so cancelling never pre-approves a later change.
private struct ConfirmationView: View {
    let request: Plan
    @ObservedObject var model: Dashboard
    @State private var approveRepair = false
    @State private var confirmVirtual = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(request.title).font(.title2.bold())
            ScrollView {
                Text(verbatim: request.summary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if request.inactive {
                Text(tr("当前没有活动设备，系统无法核实它是否关联外接硬件。停用后，即使启动所属软件也可能无法传声。",
                        "No device is active. Hardware associations cannot be verified. The host app may lose audio."))
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(tr("我确认这是独立虚拟声卡", "I confirm this is a standalone virtual device"), isOn: $confirmVirtual)
            }
            if request.needsRepair {
                Text(tr("Info.plist 可被普通账户改写。将保留经签名验证的内容，把所有者和权限调整为 root:wheel、0644。恢复后默认保留安全权限。若使用异常，可在详情中恢复原权限。",
                        "Info.plist is writable by ordinary users. Keep its signed contents and set root:wheel, 0644. Use Details to restore original permissions if needed."))
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(tr("同意修复 Info.plist 权限", "Approve Info.plist permission repair"), isOn: $approveRepair)
            }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { model.plan = nil }
                    .keyboardShortcut(.cancelAction)
                Button(request.title) {
                    model.plan = nil
                    model.apply(request, approveRepair: approveRepair)
                }
                .disabled(model.locked || (request.needsRepair && !approveRepair) || (request.inactive && !confirmVirtual))
            }
        }
        .padding(24)
        .frame(width: 470, height: 310 + (request.needsRepair ? 110 : 0) + (request.inactive ? 100 : 0))
    }
}
