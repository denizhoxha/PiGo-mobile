import Foundation

/// One pi session as the server describes it (`DashboardSession` upstream).
///
/// Stored as the raw JSON object so `session_updated` partial merges are
/// trivially correct for every field, including ones this app doesn't know.
struct SessionInfo: Identifiable, Hashable, Sendable {
    var raw: [String: JSONValue]

    init?(json: JSONValue) {
        guard let obj = json.object, obj["id"]?.string != nil else { return nil }
        raw = obj
    }

    var id: String { raw["id"]?.string ?? "" }
    var cwd: String { raw["cwd"]?.string ?? "" }
    var status: SessionStatus { SessionStatus(rawValue: raw["status"]?.string ?? "") ?? .ended }
    var name: String? { raw["name"]?.string }
    var firstMessage: String? { raw["firstMessage"]?.string }
    var model: String? { raw["model"]?.string }
    var thinkingLevel: String? { raw["thinkingLevel"]?.string }
    var currentTool: String? { raw["currentTool"]?.string }
    var cost: Double { raw["cost"]?.double ?? 0 }
    var tokensIn: Double { raw["tokensIn"]?.double ?? 0 }
    var tokensOut: Double { raw["tokensOut"]?.double ?? 0 }
    var contextTokens: Double? { raw["contextTokens"]?.double }
    var contextWindow: Double? { raw["contextWindow"]?.double }
    var unread: Bool { raw["unread"]?.bool ?? false }
    var unreadReason: String? { raw["unreadReason"]?.string }
    var hidden: Bool { raw["hidden"]?.bool ?? false }
    var archived: Bool { raw["archived"]?.bool ?? false }
    var compacting: Bool { raw["compacting"]?.bool ?? false }
    var resuming: Bool { raw["resuming"]?.bool ?? false }
    var gitBranch: String? { raw["gitBranch"]?.string }
    var gitPrNumber: Int? { raw["gitPrNumber"]?.int }
    var source: String? { raw["source"]?.string }
    var piVersion: String? { raw["piVersion"]?.string }

    var startedAt: Date? { raw["startedAt"]?.double.map { Date(timeIntervalSince1970: $0 / 1000) } }
    var endedAt: Date? { raw["endedAt"]?.double.map { Date(timeIntervalSince1970: $0 / 1000) } }
    var lastActivityAt: Date? { raw["lastActivityAt"]?.double.map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// The time shown on the row (mirrors upstream `selectBadgeTimestamp`).
    var badgeDate: Date? {
        if status == .ended { return endedAt ?? lastActivityAt ?? startedAt }
        return lastActivityAt ?? startedAt
    }

    var processCount: Int { raw["processes"]?.array?.count ?? 0 }

    /// What the session is called in the list, the chat header and search.
    ///
    /// Never the git branch and never the folder name: sessions share both, so
    /// parallel work on one branch rendered four identical rows (issue #16). When
    /// the server has not named the session yet, the first user message is the
    /// only thing that tells sessions apart — and if even that is missing, the
    /// fallback says *when* the session started, which is per-session.
    var displayTitle: String {
        if let n = name, !n.isEmpty { return n }
        if let t = Self.snippet(of: firstMessage) { return t }
        return startedTitle
    }

    /// "3 min ago"-style label, unique enough to tell two unnamed sessions apart.
    /// The real start time when there is one — `badgeDate` is last activity (or the end
    /// time), and relabelling that as "started" would lie and collide recently-active
    /// sessions again; the badge beside the row already shows that timestamp.
    var startedTitle: String {
        guard let start = startedAt ?? badgeDate else { return folderName }
        let seconds = Int(Date().timeIntervalSince(start))
        if seconds < 60 { return "Started just now" }
        let minutes = seconds / 60
        if minutes < 60 { return "Started \(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "Started \(hours) hr ago" }
        let days = hours / 24
        return days == 1 ? "Started yesterday" : "Started \(days) days ago"
    }

    var folderName: String { (cwd as NSString).lastPathComponent }

    /// A one-line preview of `text`, whitespace collapsed and cut on a word
    /// boundary with an ellipsis instead of mid-word.
    static func snippet(of text: String?, limit: Int = 80) -> String? {
        guard let text else { return nil }
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        guard !words.isEmpty else { return nil }
        var line = ""
        for w in words {
            let candidate = line.isEmpty ? w : line + " " + w
            if candidate.count > limit {
                // A single very long word still needs *some* title.
                return line.isEmpty ? String(w.prefix(limit)) + "…" : line + "…"
            }
            line = candidate
        }
        return line
    }

    var contextFraction: Double? {
        guard let t = contextTokens, let w = contextWindow, w > 0 else { return nil }
        return min(1, t / w)
    }

    /// The agent waits for the user to allow a file access (upstream
    /// `awaitingFileAccess`): a chat-routed ask that never sets `currentTool`.
    var awaitingFileAccess: Bool { raw["awaitingFileAccess"]?.bool ?? false }

    /// "Needs you" = a LIVE session blocked on an `ask_user` style prompt or a
    /// file-access permission (mirrors upstream `isChatRoutedAskUser`). Ended
    /// sessions never need you — `currentTool` can linger after the end. The
    /// `unreadReason == "input"` bit is deliberately not part of this: it stays
    /// set until the session is viewed, so a resolved ask would keep the chip
    /// lit (issue #15).
    var needsInput: Bool {
        status != .ended && (currentTool == "ask_user" || awaitingFileAccess)
    }
    var isLive: Bool { status != .ended }

    mutating func merge(_ updates: [String: JSONValue]) {
        for (k, v) in updates { raw[k] = v }
    }
}

enum SessionStatus: String, Sendable {
    case active, idle, streaming, ended

    var label: String {
        switch self {
        case .active: "Active"
        case .idle: "Idle"
        case .streaming: "Working"
        case .ended: "Ended"
        }
    }
}
