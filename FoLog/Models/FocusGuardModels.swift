import Foundation

enum FocusReminderMode: String {
    case off, gentle, frequent
    var delays: [TimeInterval] {
        switch self {
        case .off: []
        case .gentle: [30, 90, 180]
        case .frequent: [10, 30, 60, 120, 180, 300]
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
