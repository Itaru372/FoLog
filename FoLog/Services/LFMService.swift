import Foundation

extension LFMNativeEngine: @unchecked Sendable {}

actor LFMService {
    nonisolated private let engine = LFMNativeEngine()
    private var ready = false
    func prepare() throws {
        guard !ready else { return }
        guard let model = Bundle.main.path(forResource: "LFM2.5-VL-3B-Q4_K_M", ofType: "gguf"),
              let projector = Bundle.main.path(forResource: "mmproj-LFM2.5-VL-3B-Q8_0", ofType: "gguf") else {
            throw NSError(domain: "FoLog", code: 1, userInfo: [NSLocalizedDescriptionKey: "このビルドには画像AIが含まれていません。タイマーは使えます。"])
        }
        try engine.loadModel(model, projector: projector)
        ready = true
    }
    func classify(_ rgb: Data) throws -> DeskResult {
        try prepare()
        let json = try engine.classifyRGB(rgb, width: UInt(CameraService.dimension), height: UInt(CameraService.dimension))
        return try DeskResult.parse(json)
    }
    nonisolated func cancel() { engine.cancel() }
}
