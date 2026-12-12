import Foundation

/// A single confirmation allows one disable or a reviewed set of restores.
/// The worker never accepts paths, display names, shell fragments or arbitrary commands.
struct ChangeRequest: Equatable {
    enum Action: String {
        case disable, repairAndDisable, restore, revertRepair
    }

    let action: Action
    let tokens: [String]

    var arguments: [String] { [action.rawValue] + tokens }

    /// Reject restricted, mixed or empty selections before requesting credentials.
    init(rows: [Driver], approveRepair: Bool = false, revertRepair: Bool = false) throws {
        guard let first = rows.first, rows.allSatisfy({ $0.stored == first.stored && $0.block == nil }) else {
            throw Block.stale
        }
        let action: Action
        if revertRepair {
            guard first.canRevertRepair, !approveRepair else { throw Block.stale }
            action = .revertRepair
        } else if rows.contains(where: \.needsRepair) {
            guard approveRepair, !first.stored else { throw Block.metadata }
            action = .repairAndDisable
        } else {
            action = first.stored ? .restore : .disable
        }
        try self.init(arguments: [action.rawValue] + rows.map(\.token))
    }

    /// Parse untrusted argv independently in the short-lived privileged process.
    init(arguments: [String]) throws {
        guard let name = arguments.first, let action = Action(rawValue: name) else { throw Block.stale }
        let tokens = Array(arguments.dropFirst())
        guard (1...128).contains(tokens.count), action == .restore || tokens.count == 1,
              Set(tokens).count == tokens.count, tokens.allSatisfy(Self.isDigest) else {
            throw Block.stale
        }
        self.action = action
        self.tokens = tokens
    }

    /// Require exactly 32 bytes encoded as lowercase ASCII hex.
    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    /// Never infer success from process exit alone or retry an ambiguous response.
    func results(_ response: String) throws -> [Block?] {
        if response == "cancelled" { throw Block.cancelled }
        if response == "denied" { throw Block.permission }
        if response == "invalid-helper" { throw Block.helper }
        let codes = response.split(separator: ",", omittingEmptySubsequences: false)
        guard codes.count == tokens.count else { throw Block.unknown }
        return try codes.map { value in
            if value == "ok" { return nil }
            guard let reason = Block(rawValue: String(value)) else { throw Block.unknown }
            return reason
        }
    }
}
