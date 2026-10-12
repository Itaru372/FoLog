import Foundation

struct AIModelChoice: Equatable, Sendable {
    let size: String
    let repository: String
    let revision: String
    let bytes: Int64
    var name: String { "LFM2.5-VL-" + size }
    var directory: URL {
        URL.applicationSupportDirectory.appending(path: "FoLog/MLX/" + size + "/" + revision)
    }
    var installed: Bool { FileManager.default.fileExists(atPath: directory.appending(path: ".installed").path) }
    static func select(ramBytes: UInt64) -> Self {
        // Apple's physicalMemory can be slightly below the marketed capacity.
        let gb = Double(ramBytes) / 1_073_741_824
        if gb < 4.5 { return .small }
        if gb < 7.5 { return .medium }
        return .large
    }
    static let current = select(ramBytes: ProcessInfo.processInfo.physicalMemory)
    static let small = Self(size: "450M", repository: "LiquidAI/LFM2.5-VL-450M-MLX-4bit", revision: "f19926f17a25164d4cbcdc16d9eaf4714b807cfb", bytes: 382_000_000)
    static let medium = Self(size: "1.6B", repository: "mlx-community/LFM2.5-VL-1.6B-4bit", revision: "2a53fd7871a8f23c9d4427cf7a8d0dbb2e267605", bytes: 1_500_000_000)
    static let large = Self(size: "3B", repository: "LiquidAI/LFM2.5-VL-3B-MLX-4bit", revision: "7fad79d26092c1145aa8dde873896a07d3e96a3b", bytes: 2_390_000_000)
}
