import Foundation

public enum ReportReason: String, Codable, Sendable, CaseIterable {
    case scam, offensive, cheating, other

    public var label: String {
        switch self {
        case .scam: return "Scam or fake offer"
        case .offensive: return "Offensive name or note"
        case .cheating: return "Cheating"
        case .other: return "Something else"
        }
    }
}

struct BlockList: Codable, Sendable { let blocked: [String] }
struct ReportID: Codable, Sendable { let id: Int }
struct NoContent: Codable, Sendable {}

/// Words for server refusals people actually hit. Nil means use the generic message.
public func friendlyError(_ code: String) -> String? {
    switch code {
    case "NOTE_NOT_ALLOWED": return "Notes can't have links, emails, phone numbers or @handles."
    case "OFFER_LIMIT_REACHED": return "That's the most offers you can send today."
    case "TOO_MANY_OFFERS": return "Too many offers open. Wait for answers or take some back."
    case "RATE_LIMITED": return "Slow down a little and try again."
    case "TOO_MANY_REPORTS": return "Thanks, we've got your reports for today."
    case "PLAYER_NOT_FOUND": return "Can't find that player."
    case "COUNTERPARTY_INSUFFICIENT": return "They don't have those fighters anymore."
    case "NAME_TAKEN": return "That name's taken."
    default: return nil
    }
}

extension APIClient {
    public func blocked() async throws -> [String] {
        try await call("GET", "/v1/blocks", decoding: BlockList.self).value.blocked
    }

    public func block(_ player: String) async throws {
        _ = try await callNoContent("PUT", "/v1/blocks/\(Self.pathSafe(player))")
    }

    public func unblock(_ player: String) async throws {
        _ = try await callNoContent("DELETE", "/v1/blocks/\(Self.pathSafe(player))")
    }

    @discardableResult
    public func report(_ player: String, reason: ReportReason, detail: String = "", offerId: Int? = nil) async throws -> Int {
        var body: [String: Any] = ["player": player, "reason": reason.rawValue]
        if !detail.isEmpty { body["detail"] = String(detail.prefix(500)) }
        if let offerId { body["offerId"] = offerId }
        return try await call("POST", "/v1/reports", body: body, decoding: ReportID.self).value.id
    }

    static func pathSafe(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
}

extension APIClient {
    /// Where to send push notifications for this player. `sandbox` for debug builds.
    public func registerDevice(token: String, sandbox: Bool) async throws {
        _ = try await call("PUT", "/v1/devices", body: ["token": token, "sandbox": sandbox], decoding: NoContent.self)
    }
}

/// APNs hands us raw bytes; the server wants hex.
public func deviceTokenHex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
