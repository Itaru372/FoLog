import Foundation
import CoreImage
import MLX
import MLXNN
import MLXVLM
import MLXLMCommon
import Tokenizers

// Cancellation is synchronous so a pause invalidates in-flight inference immediately.
private final class InferenceCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = UUID()
    func token() -> UUID { lock.lock(); defer { lock.unlock() }; return value }
    func cancel() { lock.lock(); value = UUID(); lock.unlock() }
}
private struct DeskJSONProcessor: LogitProcessor {
    var constraint: TokenChoiceConstraint
    mutating func prompt(_ prompt: MLXArray) {}
    func process(logits: MLXArray) -> MLXArray {
        let indices = MLXArray(Array(constraint.allowedTokens).sorted())
        let masked = MLXArray.full(logits.shape, values: MLXArray(-Float.infinity))
        masked[0..., indices] = logits[0..., indices]
        return masked
    }
    mutating func didSample(token: MLXArray) { constraint.accept(token.item(Int.self)) }
}
// Deduplicates concurrent async loads across actor reentrancy and retries if an attempt fails.
actor AsyncSingleFlight<Value: Sendable> {
    private var loaded: Value?
    private var inFlight: (id: UUID, task: Task<Value, Error>)?

    func load(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        if let loaded { return loaded }
        if let current = inFlight {
            let value = try await current.task.value
            loaded = value
            return value
        }
        let id = UUID()
        let task = Task { try await operation() }
        inFlight = (id, task)
        do {
            let value = try await task.value
            loaded = value
            if inFlight?.id == id { inFlight = nil }
            return value
        } catch {
            if inFlight?.id == id { inFlight = nil }
            throw error
        }
    }
}

actor MLXService {
    private struct LoadedModel: Sendable {
        let container: MLXLMCommon.ModelContainer
        let deskChoices: TokenChoiceConstraint?
    }
    private let loader = AsyncSingleFlight<LoadedModel>()
    private var loadedModel: LoadedModel?
    private let choice: AIModelChoice
    init(choice: AIModelChoice = .current) { self.choice = choice }
    nonisolated private let cancellation = InferenceCancellation()
    func prepare() async throws {
        #if targetEnvironment(simulator)
        throw NSError(domain: "FoLog", code: 2, userInfo: [NSLocalizedDescriptionKey: "画像AIは実機のiPhoneで使えます。シミュレーターではタイマーだけ使えます。"])
        #else
        guard loadedModel == nil else { return }
        let choice = self.choice
        loadedModel = try await loader.load {
            guard choice.downloaded else {
                throw NSError(domain: "FoLog", code: 1, userInfo: [NSLocalizedDescriptionKey: "設定の「AI自動分類」からダウンロードしてください。"])
            }
            Memory.cacheLimit = 32 * 1024 * 1024
            return try await Self.loadLocalModel(choice.directory)
        }
        #endif
    }
    func classify(_ rgb: Data) async throws -> DeskResult {
        let token = cancellation.token()
        try await prepare()
        guard token == cancellation.token(), let loadedModel else { throw CancellationError() }
        let dimension = CameraService.dimension
        guard rgb.count == dimension * dimension * 3 else { throw CancellationError() }
        let prompt = """
        Inspect the desk, hands, books, paper and screens. Classify visible activity, school subject and visual engagement evidence.
        Reply with JSON only: {"activity":"unknown","subject":"unknown","cue":"unclear"}.
        Activity choices: study, work, reading, away, other, unknown.
        Subject choices: math, english, japanese, science, social, programming, creative, other, unknown.
        Cue choices: engaged, distracted, absent, unclear.
        engaged: visible hands working with learning/work materials, or a person visibly reading.
        distracted: clear unrelated activity such as playing a game or using an unrelated phone.
        absent: a clearly empty workstation. unclear: no clear evidence, hidden hands or an unreadable/obstructed image.
        Books alone do not prove engagement. A phone can be a study tool; use distracted only with clear evidence.
        When uncertain choose unknown and unclear. Never infer thoughts, concentration or understanding from a still image.
        """
        let cancellation = cancellation
        let deskChoices = loadedModel.deskChoices
        let text: String = try await loadedModel.container.perform { context in
            let image = MLXArray(Array(rgb), [dimension, dimension, 3])
            let input = try await context.processor.prepare(input: UserInput(prompt: prompt, images: [.array(image)]))
            guard let deskChoices else { throw CancellationError() }
            let iterator = try TokenIterator(input: input, model: context.model,
                processor: DeskJSONProcessor(constraint: deskChoices),
                sampler: ArgMaxSampler(), maxTokens: 80)
            let (stream, generationTask) = MLXLMCommon.generateTask(promptTokenCount: input.text.tokens.size,
                modelConfiguration: context.configuration, tokenizer: context.tokenizer, iterator: iterator)
            defer { generationTask.cancel() }
            var text = ""
            for await item in stream {
                guard token == cancellation.token(), !Task.isCancelled else { throw CancellationError() }
                if case .chunk(let chunk) = item { text += chunk }
                // Once the accumulated prefix uniquely identifies one candidate, return the resolved JSON immediately.
                let emitted = context.tokenizer.encode(text: text, addSpecialTokens: false)
                var probe = deskChoices
                var valid = true
                for id in emitted {
                    if probe.allowedTokens.contains(id) { probe.accept(id) }
                    else { valid = false; break }
                }
                if valid, let resolved = probe.resolvedTokens {
                    return context.tokenizer.decode(tokenIds: resolved)
                }
            }
            return text
        }
        guard token == cancellation.token() else { throw CancellationError() }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let json = trimmed.hasPrefix("```") ? trimmed.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "").trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
        return try DeskResult.parse(json)
    }
    nonisolated func cancel() { cancellation.cancel() }

    // The pinned 450M export includes dormant projector layer-norm tensors even
    // though config.json disables that layer. Keep the verified download intact
    // and omit only those unused tensors while loading. Verify all active weights.
    private static func loadLocalModel(_ directory: URL) async throws -> LoadedModel {
        let decoder = JSONDecoder()
        let data = try Data(contentsOf: directory.appending(path: "config.json"))
        let config = try decoder.decode(LFM2VLConfiguration.self, from: data)
        let base = try decoder.decode(BaseConfiguration.self, from: data)
        let model = LFM2VL(config)
        var weights: [String: MLXArray] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) where url.pathExtension == "safetensors" {
            weights.merge(try loadArrays(url: url)) { _, new in new }
        }
        weights = model.sanitize(weights: weights)
        if !config.projectorUseLayernorm {
            weights = weights.filter { !$0.key.hasPrefix("multi_modal_projector.layer_norm.") }
        }
        if let quantization = base.perLayerQuantization {
            quantize(model: model) { path, _ in
                weights["\(path).scales"] == nil ? nil : quantization.quantization(layer: path)?.asTuple
            }
        }
        try model.update(parameters: ModuleParameters.unflattened(weights), verify: [.all])
        eval(model)
        var configuration = ModelConfiguration(directory: directory)
        configuration.eosTokenIds = Set(base.eosTokenIds?.values ?? [])
        if let generationData = try? Data(contentsOf: directory.appending(path: "generation_config.json")),
           let generation = try? decoder.decode(GenerationConfigFile.self, from: generationData),
           let eos = generation.eosTokenIds?.values { configuration.eosTokenIds = Set(eos) }
        let tokenizer: any MLXLMCommon.Tokenizer = HuggingFaceTokenizerBridge(
            try await AutoTokenizer.from(modelFolder: directory)
        )
        let processorURL = directory.appending(path: "preprocessor_config.json")
        let processorData = try Data(contentsOf: FileManager.default.fileExists(atPath: processorURL.path) ? processorURL : directory.appending(path: "processor_config.json"))
        let processor = LFM2VLProcessor(try decoder.decode(LFM2VLProcessorConfiguration.self, from: processorData), tokenizer: tokenizer)
        let deskChoices = (tokenizer.eosTokenId ?? configuration.eosTokenIds.first).map { endToken in
            TokenChoiceConstraint.deskChoices(endToken: endToken) { tokenizer.encode(text: $0, addSpecialTokens: false) }
        }
        return LoadedModel(container: .init(context: .init(configuration: configuration, model: model, processor: processor, tokenizer: tokenizer)),
                           deskChoices: deskChoices)
    }
}

private struct HuggingFaceTokenizerBridge: MLXLMCommon.Tokenizer {
    private let upstream: any Tokenizers.Tokenizer

    init(_ upstream: any Tokenizers.Tokenizer) {
        self.upstream = upstream
    }

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        upstream.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        upstream.convertIdToToken(id)
    }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(
                messages: messages, tools: tools, additionalContext: additionalContext)
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}

// The native engine serializes inference through the actor; cancel is thread-safe.
private final class NativeEngineBox: @unchecked Sendable {
    let engine = LFMNativeEngine()
}
actor GGUFService {
    private let choice: AIModelChoice
    nonisolated private let box = NativeEngineBox()
    private var ready = false
    private var usesGPU = true
    private var wantsGPU = true
    init(choice: AIModelChoice = .current) { self.choice = choice }

    // The system does not let a backgrounded app use the GPU, so the model is reloaded for the CPU.
    func setBackground(_ background: Bool) { wantsGPU = !background }
    func prepare() async throws {
        #if targetEnvironment(simulator)
        throw NSError(domain: "FoLog", code: 2, userInfo: [NSLocalizedDescriptionKey: "画像AIは実機のiPhoneで使えます。シミュレーターではタイマーだけ使えます。"])
        #else
        if ready, usesGPU != wantsGPU { box.engine.unload(); ready = false }
        guard !ready else { return }
        guard choice.downloaded else { throw NSError(domain: "FoLog", code: 1, userInfo: [NSLocalizedDescriptionKey: "AI自動分類の準備が必要です。"]) }
        try box.engine.loadModel(choice.directory.appending(path: choice.modelFile).path, projector: choice.directory.appending(path: choice.projectorFile).path, useGPU: wantsGPU)
        usesGPU = wantsGPU
        ready = true
        #endif
    }
    func classify(_ rgb: Data) async throws -> DeskResult {
        try await prepare()
        let dimension = CameraService.dimension
        let text = try box.engine.classifyRGB(rgb, width: UInt(dimension), height: UInt(dimension))
        return try DeskResult.parse(text)
    }
    func classifyScreen(_ rgb: Data) async throws -> ScreenVerdict {
        try await prepare()
        let dimension = CameraService.dimension
        let text = try box.engine.classifyScreenRGB(rgb, width: UInt(dimension), height: UInt(dimension))
        return try ScreenVerdict.parse(text)
    }
    func appeal(_ turns: [AppealTurn], subject: Subject) async throws -> AppealReply {
        try await prepare()
        let text = try box.engine.generate(AppealPrompt.chat(turns: turns, subject: subject), rgb: nil,
                                           width: 0, height: 0, grammar: AppealPrompt.grammar, maxTokens: 160)
        guard let reply = AppealReply.parse(text) else { throw CancellationError() }
        return reply
    }
    nonisolated func cancel() { box.engine.cancel() }
}

actor LFMService {
    private let choice: AIModelChoice
    private let gguf: GGUFService
    private let mlx: MLXService
    init(choice: AIModelChoice = .current) {
        self.choice = choice
        self.gguf = GGUFService(choice: choice)
        self.mlx = MLXService(choice: choice)
    }
    func prepare() async throws {
        switch choice.runtime {
        case .gguf: try await gguf.prepare()
        case .mlx: try await mlx.prepare()
        }
    }
    func classify(_ rgb: Data) async throws -> DeskResult {
        switch choice.runtime {
        case .gguf: return try await gguf.classify(rgb)
        case .mlx: return try await mlx.classify(rgb)
        }
    }
    nonisolated func cancel() { gguf.cancel(); mlx.cancel() }

    // Checking another app's screen and the unblock conversation run on the CPU-capable runtime only.
    nonisolated var supportsScreen: Bool { choice.runtime == .gguf }
    func setBackground(_ background: Bool) async { await gguf.setBackground(background) }
    func classifyScreen(_ rgb: Data) async throws -> ScreenVerdict {
        guard supportsScreen else { throw CancellationError() }
        return try await gguf.classifyScreen(rgb)
    }
    func appeal(_ turns: [AppealTurn], subject: Subject) async throws -> AppealReply {
        guard supportsScreen else { throw CancellationError() }
        return try await gguf.appeal(turns, subject: subject)
    }
}
