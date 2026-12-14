import Combine
import SwiftUI

/// The approved single-window layout without prototype controls or simulated devices.
struct MainView: View {
    @ObservedObject var model: Dashboard
    @ObservedObject var updates: UpdateService
    @State private var showReleaseNotes = false
    @State private var showBasics = false
    @State private var help = false
    private let tick = Timer.publish(every: 600, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("虚拟声卡", "Virtual audio devices")).font(.largeTitle.bold())
                Button(tr("什么是虚拟声卡？", "What is a virtual audio device?")) {
                    showBasics = true
                }
                .buttonStyle(.link)
                .popover(isPresented: $showBasics) {
                    audioBasics
                }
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
            // Keep this advice visible even if the system menu lags behind a successful scan.
            HStack(spacing: 12) {
                Text(tr("关闭虚拟声卡后，请重启音频服务，让设备从系统声音列表中隐藏。",
                        "After disabling a device, restart the audio service to hide it in Sound settings."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(tr("重启音频服务…", "Restart Audio Service…")) {
                    model.offerRestart = true
                }
                .disabled(model.loading || model.changing)
                // 2026-12-14: Manual and post-disable restarts share the same explicit consent.
                .alert(tr("重启音频服务？", "Restart Audio Service?"), isPresented: $model.offerRestart) {
                    Button(tr("稍后", "Later"), role: .cancel) {}
                    Button(tr("重启音频服务", "Restart Audio Service"), role: .destructive) {
                        model.restartAudio()
                    }
                } message: {
                    Text(tr("关闭虚拟声卡后，请重启音频服务以刷新系统声音列表。\n\n这会短暂中断这台 Mac 上所有用户的播放、通话和录音。请先保存录音。管理员授权后将重启音频服务并自动复查设备，不会重启 Mac。",
                            "Restart audio after disabling a device to refresh Sound settings.\n\nPlayback, calls and recording will be interrupted for all users. Save recordings first. After administrator approval, audio will restart and devices will be rescanned. Your Mac will stay on."))
                }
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
        .disabled(updates.installing)
        .overlay {
            if updates.installing {
                ProgressView(tr("正在下载并校验更新，安装后将重新打开 HALSwitch…",
                                "Downloading and verifying the update. HALSwitch will reopen after installation…"))
                    .padding(22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .alert(tr("发现新版本 ", "Update available ") + (updates.prompt?.tag_name ?? ""),
               isPresented: showUpdate, presenting: updates.prompt) { release in
            Button(tr("稍后", "Later"), role: .cancel) {}
            Button(tr("下载并安装", "Download and Install")) {
                updates.install(release)
            }
        } message: { release in
            Text(verbatim: updateSummary(release))
        }
        .alert(tr("未能完成更新", "Update failed"), isPresented: Binding(
            get: { updates.failure != nil },
            set: { if !$0 { updates.failure = nil } }
        ), presenting: updates.failure) { reason in
            Button(tr("关闭", "Close"), role: .cancel) {}
            if reason != .unverified, let page = updates.page {
                Button(tr("查看发布页", "View Release")) {
                    NSWorkspace.shared.open(page)
                }
            }
        } message: { reason in
            switch reason {
            case .unverified:
                Text(tr("未通过版本或签名校验，已停止安装。请保留当前版本，稍后重新检查更新。",
                        "Version or signature verification failed. Installation stopped. Keep this version and check again later."))
            case .location:
                Text(tr("请将 HALSwitch 拖到“应用程序”文件夹，从那里打开，并确认有权限替换应用。",
                        "Move HALSwitch to Applications, open it there and check that you can replace the app."))
            default:
                Text(tr("请检查网络，稍后重试。也可以从发布页手动安装。",
                        "Check your connection and try again later. You can also install manually from the release page."))
            }
        }
        .sheet(isPresented: $showReleaseNotes) {
            ReleaseNotesView(updates: updates)
        }
        .sheet(isPresented: $model.about) {
            AboutView(updates: updates, model: model)
        }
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
            // 2026-12-13: Show installed notes before any network request, without replacing an active sheet.
            if !model.about && model.plan == nil && ReleaseNotesView.shouldPresent(updates) {
                showReleaseNotes = true
            }
            model.start()
            updates.launch()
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

    /// Hold the prompt until release notes and audio operations have finished.
    /// The process-wide service retains the offer across window recreation.
    private var showUpdate: Binding<Bool> {
        Binding(
            get: {
                updates.prompt != nil && !showReleaseNotes && !model.about && !model.changing
                    && model.plan == nil && model.result == nil && !model.offerRestart && !showBasics && !help
            },
            set: { visible in
                if !visible { updates.prompt = nil }
            }
        )
    }

    /// Render GitHub notes as bounded plain text, never as links or markup.
    private func updateSummary(_ release: Release) -> String {
        let notice = tr("当前版本为 \(updates.version)。校验通过后将安装更新并重新打开 HALSwitch。",
                        "You have \(updates.version). HALSwitch will install the verified update and reopen.")
        guard let body = release.body, !body.isEmpty else { return notice }
        return notice + "\n\n" + String(body.prefix(260))
    }

    /// Keep the explanation available even when scanning fails or the list is empty.
    private var audioBasics: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("什么是虚拟声卡？", "What is a virtual audio device?"))
                .font(.headline)
            Text(tr(
                "它是软件在 Mac 上创建的声音输入或输出。你可以把它想成一根看不见的音频线，能把声音从一个软件传给另一个软件。",
                "It’s an audio input or output created by software. Think of it as an invisible cable that carries sound between apps."
            ))
            Text(tr(
                "录屏时，录屏软件可以通过它直接录下视频里的声音，无需用麦克风对着扬声器录。",
                "A screen recorder can capture sound directly from a video without using the microphone to pick up your speakers."
            ))
            Text(tr(
                "投屏时，投屏软件可以通过它把声音传到电视。关掉它后，电视上可能有画面却没声音。",
                "A casting app can use it to send audio to your TV. Turning it off may leave you with a picture but no sound."
            ))
            Text(tr(
                "不确定哪个软件在用？先保持原状。误关后，在这里重新打开开关即可恢复。",
                "Unsure which app uses it? Leave it as it is. If you turned it off by mistake, switch it back on here."
            ))
            .foregroundStyle(.secondary)
        }
        .frame(width: 340, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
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
