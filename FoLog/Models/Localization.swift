import Foundation

enum AppLanguage {
    static var currentCode: String {
        Bundle.main.preferredLocalizations.first == "ja" ? "ja" : "en"
    }

    static var isJapanese: Bool { currentCode == "ja" }

    static func bundle(for code: String, in base: Bundle = .main) -> Bundle {
        base.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? base
    }
}

enum DurationCopy {
    static func minutes(_ value: Int) -> String {
        String(localized: "\(value) min")
    }

    static func compactMinutes(_ value: Int) -> String {
        String(localized: "\(value)m")
    }

    static func seconds(_ value: Int) -> String {
        String(localized: "\(value) sec")
    }

    static func hoursAndMinutes(_ totalMinutes: Int) -> String {
        let clamped = max(0, totalMinutes)
        if clamped < 60 { return minutes(clamped) }
        let hours = clamped / 60
        let remainder = clamped % 60
        if remainder == 0 { return String(localized: "\(hours)h") }
        return String(localized: "\(hours)h \(remainder)m")
    }

    static func minutesAndSeconds(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        if value < 60 { return Self.seconds(value) }
        return String(localized: "\(value / 60)m \(value % 60)s")
    }

    static func short(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded()))
        if value < 60 { return Self.seconds(value) }
        return minutes(value / 60)
    }

    static func clip(_ seconds: Double) -> String {
        let totalMinutes = max(0, Int(seconds / 60))
        if totalMinutes >= 60 { return hoursAndMinutes(totalMinutes) }
        if totalMinutes > 0 { return minutes(totalMinutes) }
        return Self.seconds(max(0, Int(seconds)))
    }
}
