#if DEBUG
import Foundation

enum LaunchFlags {
    static var isUITesting: Bool { has("--ui-test") }
    static var isDesignPreview: Bool { has("--design-preview") }
    static var isDemoMode: Bool {
        guard !isUITesting, !isDesignPreview else { return false }
        let key = "folog.debugDemoEnabled"
        return UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key)
    }
    static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
}
#endif
