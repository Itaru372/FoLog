import Foundation

enum FocusReminderMode: String, CaseIterable, Identifiable {
    case off, gentle, frequent
    var id: String { rawValue }
    var label: String {
        switch self { case .off: String(localized: "Off"); case .gentle: String(localized: "Gentle"); case .frequent: String(localized: "Frequent") }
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
        case .off: String(localized: "No return reminders will be sent.")
        case .gentle: String(localized: "Sends up to 3 reminders starting 30 sec after you leave. Stops when you return.")
        case .frequent: String(localized: "Sends up to 6 reminders starting 10 sec after you leave. Stops when you return.")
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
