import CryptoKit
import Foundation

/// Run once per reviewed action. macOS owns the credential dialog. The app never
/// sees a password, creates a login item or leaves a privileged listener running.
enum Administrator {
    /// Pass all data as positional arguments, with AppleScript quoting each argument
    /// separately. Only fixed prompts and the bundled bootstrap come from this app.
    static let authorization = """
    on run argv
        set promptText to item 1 of argv
        set commandText to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c"
        repeat with argument in items 2 thru -1 of argv
            set commandText to commandText & " " & quoted form of (argument as text)
        end repeat
        try
            return do shell script commandText with administrator privileges with prompt promptText
        on error number errorCode
            if errorCode is -128 then return "cancelled"
            if errorCode is -60005 then return "denied"
            return "failed"
        end try
    end run
    """

    /// The app may live in a writable directory. Copy only the worker's bytes to
    /// a fresh private directory and check the build-time SHA-256 *after* copying.
    /// Never execute a user-writable path as root or inherit its ACLs or links.
    static let bootstrap = #"""
    set -eu
    umask 077
    cd /
    work=$(/usr/bin/mktemp -d /private/tmp/HALSwitch.XXXXXXXX)
    tool="$work/HALSwitchHelper"
    trap '/bin/rm -f "$tool" && /bin/rmdir "$work"' EXIT
    /bin/dd if="$1" of="$tool" bs=1048576 count=16 2>/dev/null
    digest=$(/usr/bin/openssl dgst -sha256 -r "$tool")
    if [ "${digest%% *}" != "$2" ]; then
        echo invalid-helper
        exit 0
    fi
    shift 2
    /bin/chmod 700 "$tool"
    umask 022
    "$tool" "$@"
    """#

    /// Reject an incomplete bundle before showing a system authorization dialog.
    static func verify(_ url: URL, expected: String) throws {
        var info = stat()
        guard ChangeRequest.isDigest(expected),
              lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              (1...16_777_216).contains(info.st_size),
              let bytes = try? Data(contentsOf: url),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == expected
        else { throw Block.helper }
    }

    /// Spawn a fresh script process off the main thread. Unknown output is not
    /// evidence of success. The dashboard always re-reads disk and live devices.
    static func perform(_ rows: [Driver], approveRepair: Bool, revertRepair: Bool) throws -> [Block?] {
        let request = try ChangeRequest(rows: rows, approveRepair: approveRepair, revertRepair: revertRepair)
        let current = try Vault.system.list(AudioService.scan())
        for token in request.tokens {
            guard let row = current.first(where: { $0.token == token }) else { throw Block.stale }
            if let reason = row.block { throw reason }
        }
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/HALSwitchHelper")
        try verify(helper, expected: helperDigest)
        let prompt: String
        switch request.action {
        case .disable:
            prompt = tr("HALSwitch 请求停用已确认的虚拟声卡。", "Allow HALSwitch to disable the reviewed virtual audio plug-in.")
        case .repairAndDisable:
            prompt = tr("HALSwitch 请求修复 Info.plist 权限并停用虚拟声卡。",
                        "Allow HALSwitch to secure Info.plist permissions and disable this virtual audio plug-in.")
        case .revertRepair:
            prompt = tr("HALSwitch 请求恢复 Info.plist 停用前的原有权限。",
                        "Allow HALSwitch to restore the original Info.plist permissions.")
        case .restore:
            prompt = tr("HALSwitch 请求恢复已确认的虚拟声卡。", "Allow HALSwitch to restore the reviewed virtual audio plug-ins.")
        }
        let arguments = [bootstrap, "HALSwitch", helper.path, helperDigest] + request.arguments
        return try request.results(authorize(prompt, arguments: arguments))
    }

    /// 2026-12-13: Signal only the system audio daemon once. Verify a replacement PID
    /// before returning. No driver paths or user-provided commands enter this script.
    static func restartAudio() throws {
        let script = #"""
        set -eu
        previous=$(/usr/bin/pgrep -x -u _coreaudiod coreaudiod)
        /usr/bin/killall -TERM -u _coreaudiod coreaudiod
        for attempt in 1 2 3 4 5 6 7 8
        do
            /bin/sleep 1
            current=$(/usr/bin/pgrep -x -u _coreaudiod coreaudiod || true)
            if [ -n "$current" ] && [ "$current" != "$previous" ]; then
                echo restarted
                exit 0
            fi
        done
        exit 1
        """#
        let prompt = tr("HALSwitch 请求重启音频服务，将短暂中断所有用户的音频。",
                        "Restart audio for all users. Playback and recording will briefly stop.")
        switch try authorize(prompt, arguments: [script, "HALSwitch"]) {
        case "restarted": return
        case "cancelled": throw Block.cancelled
        case "denied": throw Block.permission
        default: throw Block.unknown
        }
    }

    /// Share the system prompt and response transport. Each operation validates its own reply.
    private static func authorize(_ prompt: String, arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", authorization, prompt] + arguments
        task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let reply = String(data: data, encoding: .utf8) else {
            throw Block.unknown
        }
        return reply.trimmingCharacters(in: .newlines)
    }
}
