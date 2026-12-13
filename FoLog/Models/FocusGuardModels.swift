import Foundation

enum FocusReminderMode: String, CaseIterable, Identifiable {
    case off, gentle, frequent
    var id: String { rawValue }
    var label: String {
        switch self { case .off: "オフ"; case .gentle: "控えめ"; case .frequent: "こまめ" }
    }
    var delays: [TimeInterval] {
        switch self {
        case .off: []
        case .gentle: [30, 90, 180]
        case .frequent: [10, 30, 60, 120, 180, 300]
        }
    }
    var explanation: String {
        switch self {
        case .off: "戻る通知は送りません"
        case .gentle: "離れて30秒後から最大3回送ります。戻ると止まります。"
        case .frequent: "離れて10秒後から最大6回送ります。戻ると止まります。"
        }
    }
}

enum FocusReturnLink {
    static func url(sessionID: UUID) -> URL {
        URL(string: "folog://focus/\(sessionID.uuidString)")!
    }
    static func sessionID(from url: URL) -> UUID? {
        guard url.scheme == "folog", url.host == "focus", url.user == nil,
              url.password == nil, url.port == nil, url.query == nil, url.fragment == nil else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 1 else { return nil }
        return UUID(uuidString: parts[0])
    }
}
