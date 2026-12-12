import Foundation

/// Only the system authorization prompt can launch our normal write path as root.
/// Direct, unprivileged launches and malformed arguments exit before touching disk.
func performChange() -> String {
    guard geteuid() == 0 else { return "denied" }
    do {
        let request = try ChangeRequest(arguments: Array(CommandLine.arguments.dropFirst()))
        return try Vault.system.perform(request, scan: AudioService.scan)
    } catch {
        let code = (error as? Block ?? .unknown).rawValue
        return Array(repeating: code, count: max(1, min(128, CommandLine.arguments.count - 2)))
            .joined(separator: ",")
    }
}

print(performChange())
