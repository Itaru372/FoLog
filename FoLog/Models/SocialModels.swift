import Foundation

// Only these coarse states may cross the social boundary; never image data or inferred subjects.
enum SharedActivity: String, Codable, CaseIterable {
    case study, work, reading, away, other, focusing, resting
    var countsAsFocusing: Bool { self != .away && self != .resting }
    init(_ activity: Activity?) {
        self = activity.flatMap { SharedActivity(rawValue: $0.rawValue) } ?? .focusing
    }
    var emoji: String { switch self {
    case .study: "✏️"; case .work: "💻"; case .reading: "📖"; case .away: "🚶"
    case .other: "🎨"; case .focusing: "⏱️"; case .resting: "☕️"
    } }
    var label: String { switch self {
    case .study: String(localized: "Studying"); case .work: String(localized: "Working"); case .reading: String(localized: "Reading status")
    case .away: String(localized: "Away status"); case .other: String(localized: "Active"); case .focusing: String(localized: "Focusing status"); case .resting: String(localized: "On a break")
    } }
}
enum CardReaction: String, Codable, CaseIterable {
    case heart = "❤️", applause = "👏", sprout = "🌱", sparkle = "✨"

    var label: String {
        switch self { case .heart: String(localized: "Like"); case .applause: String(localized: "Clap"); case .sprout: String(localized: "Sprout"); case .sparkle: String(localized: "Sparkle") }
    }
}
struct FriendGroup: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let emoji: String
    let owner_id: UUID
    let member_count: Int
}
struct GroupInvitation: Codable, Identifiable, Hashable {
    let group_id: UUID
    let name: String
    let emoji: String
    let invited_by: UUID
    let inviter_name: String
    let inviter_avatar: Int
    let member_count: Int
    var id: UUID { group_id }
}
struct SocialInvite: Identifiable, Equatable {
    enum Kind: String { case friend, group }
    let kind: Kind
    let code: String
    var id: String { kind.rawValue + code }
    var url: URL {
        var parts = URLComponents()
        parts.scheme = "folog"; parts.host = "invite"; parts.path = "/" + kind.rawValue
        parts.queryItems = [.init(name: "code", value: code)]
        return parts.url!
    }
    static func parse(_ value: String) -> SocialInvite? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if validCode(text.uppercased()) { return .init(kind: .friend, code: text.uppercased()) }
        guard let parts = URLComponents(string: text), parts.scheme == "folog", parts.host == "invite",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let kind = Kind(rawValue: String(parts.path.dropFirst())),
              parts.queryItems?.count == 1, let item = parts.queryItems?.first, item.name == "code",
              let code = item.value?.uppercased(), validCode(code) else { return nil }
        return .init(kind: kind, code: code)
    }
    private static func validCode(_ code: String) -> Bool {
        code.count == 12 && code.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }
}
