#if DEBUG
import Foundation

enum LaunchFlags {
    static var isUITesting: Bool { has("--ui-test") }
    static var isDesignPreview: Bool { has("--design-preview") }
    static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
}
#endif
