import Foundation

struct AIModelChoice: Equatable, Sendable {
    enum Runtime: Equatable, Sendable { case mlx, gguf }
    let name: String
    let size: String
    let repository: String
    let revision: String
    let bytes: Int64
    let runtime: Runtime
    var modelFile: String { "LFM3-VL-2B-QAD-Q4_0.gguf" }
    var projectorFile: String { "mmproj-LFM3-VL-2B-F16.gguf" }
    var directory: URL {
        switch runtime {
        case .mlx: URL.applicationSupportDirectory.appending(path: "FoLog/MLX/" + size + "/" + revision)
        case .gguf: URL.applicationSupportDirectory.appending(path: "FoLog/GGUF/LFM3-VL-2B/" + revision)
        }
    }
    var downloaded: Bool { markerIsValid(".downloaded") || (runtime == .mlx && markerIsValid(".installed")) }
    var installed: Bool { markerIsValid(".installed") && (runtime == .mlx || downloaded) }
    private func markerIsValid(_ marker: String) -> Bool {
        let fm = FileManager.default
        guard (try? String(contentsOf: directory.appending(path: marker), encoding: .utf8)) == revision else { return false }
        switch runtime {
        case .mlx:
            let files = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
            return files.contains("config.json") && files.contains("tokenizer.json") && files.contains { $0.hasSuffix(".safetensors") }
        case .gguf:
            return fm.fileExists(atPath: directory.appending(path: modelFile).path) && fm.fileExists(atPath: directory.appending(path: projectorFile).path)
        }
    }
    static func select(ramBytes: UInt64) -> Self {
        let gb = Double(ramBytes) / 1_073_741_824
        if gb < 4.5 { return .small }
        return .medium
    }
    static let current = select(ramBytes: ProcessInfo.processInfo.physicalMemory)
    static let small = Self(name: "LFM2.5-VL-450M", size: "450M", repository: "LiquidAI/LFM2.5-VL-450M-MLX-4bit", revision: "f19926f17a25164d4cbcdc16d9eaf4714b807cfb", bytes: 382_000_000, runtime: .mlx)
    static let medium = Self(name: "LFM3-VL-2B", size: "2B", repository: "LiquidAI/LFM3-VL-2B-GGUF", revision: "b36554cfd35854b06429900131730cd80f092cdb", bytes: 1_428_611_680, runtime: .gguf)
    static func obsoleteDirectories(in support: URL = .applicationSupportDirectory) -> [URL] {
        ["1.6B", "3B"].map { support.appending(path: "FoLog/MLX/" + $0) }
    }
    static func removeObsoleteModels(in support: URL = .applicationSupportDirectory) throws {
        let fm = FileManager.default
        for old in obsoleteDirectories(in: support) where fm.fileExists(atPath: old.path) {
            try fm.removeItem(at: old)
        }
    }
}
