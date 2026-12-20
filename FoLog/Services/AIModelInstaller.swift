import Foundation
import CryptoKit
import Observation

enum ModelInstallError: LocalizedError {
    case versionCheckFailed
    case missingFiles
    case insufficientSpace(String)
    case verificationFailed
    case serverUnavailable
    case prepareFailed

    var errorDescription: String? {
        switch self {
        case .versionCheckFailed: String(localized: "Couldn't verify the AI version.")
        case .missingFiles: String(localized: "Some AI files are missing.")
        case .insufficientSpace(let size): String(localized: "About \(size) of free storage is needed to prepare AI.")
        case .verificationFailed: String(localized: "Couldn't verify the downloaded AI. Please try again.")
        case .serverUnavailable: String(localized: "Couldn't connect to the download server.")
        case .prepareFailed: String(localized: "Couldn't prepare AI. Please try again.")
        }
    }

    static func userMessage(for error: Error) -> String {
        if let known = error as? ModelInstallError { return known.localizedDescription }
        if let known = error as? LFMError { return known.localizedDescription }
        return ModelInstallError.prepareFailed.localizedDescription
    }
}

@Observable @MainActor final class AIModelInstaller {
    let choice: AIModelChoice
    var installed: Bool
    var progress = 0.0
    var status = String(localized: "Ready to set up AI")
    var errorMessage: String?
    var downloading = false
    private var task: Task<Void, Never>?
    // UI fixtures do not download weights or claim to exercise inference.
    nonisolated static var allowsTestSession: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-test")
        #else
        return false
        #endif
    }
    var progressPercent: Int { Int((progress * 100).rounded(.down)) }
    var formattedSize: String {
        String(localized: "About \(ByteCountFormatter.string(fromByteCount: choice.bytes, countStyle: .file))")
    }
    init(choice: AIModelChoice = .current) {
        self.choice = choice; installed = choice.installed
        #if DEBUG
        // Design review shows these states without fetching the weights.
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--ui-test") else { return }
        if arguments.contains("--design-no-ai") { installed = false }
        if arguments.contains("--design-ai-downloading") { downloading = true; progress = 0.38 }
        if arguments.contains("--design-ai-installed") { installed = true }
        #endif
    }
    func install() {
        let hasObsoleteCache = AIModelChoice.obsoleteDirectories().contains { FileManager.default.fileExists(atPath: $0.path) }
        guard !downloading, !installed || hasObsoleteCache else { return }
        downloading = true; errorMessage = nil
        task = Task {
            do {
                if !choice.downloaded {
                    try await ModelDownloader.install(choice) { fraction, label in
                        Task { @MainActor in guard self.downloading else { return }; self.progress = fraction; self.status = label }
                    }
                }
                #if !targetEnvironment(simulator)
                status = String(localized: "Preparing AI…")
                try Task.checkCancellation()
                try await LFMService(choice: choice).prepare()
                #endif
                try Data(choice.revision.utf8).write(to: choice.directory.appending(path: ".installed"), options: .atomic)
                #if !targetEnvironment(simulator)
                try? AIModelChoice.removeObsoleteModels()
                #endif
                installed = true; progress = 1; status = String(localized: "Ready to use offline.")
            } catch is CancellationError { status = String(localized: "Download paused. You can resume later.") }
            catch let error as URLError where error.code == .cancelled { status = String(localized: "Download paused. You can resume later.") }
            catch { installed = false; errorMessage = ModelInstallError.userMessage(for: error); status = String(localized: "Couldn't prepare AI. Please try again.") }
            downloading = false; task = nil
        }
    }
    func cancel() { task?.cancel() }
}
private enum ModelDownloader {
    struct Repository: Decodable {
        struct File: Decodable {
            struct LFS: Decodable { let sha256: String; let size: Int64 }
            let rfilename: String
            let size: Int64?
            let lfs: LFS?
        }
        let sha: String
        let siblings: [File]
    }
    static func install(_ choice: AIModelChoice, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        let fm = FileManager.default
        let destination = choice.directory
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        var directory = destination; try directory.setResourceValues(excluded)
        let metadata = URL(string: "https://huggingface.co/api/models/\(choice.repository)/revision/\(choice.revision)?blobs=true")!
        let (data, response) = try await URLSession.shared.data(from: metadata)
        try validate(response)
        let repo = try JSONDecoder().decode(Repository.self, from: data)
        guard repo.sha == choice.revision else { throw ModelInstallError.versionCheckFailed }
        let files = repo.siblings.filter {
            switch choice.runtime {
            case .gguf: [choice.modelFile, choice.projectorFile].contains($0.rfilename)
            case .mlx: !$0.rfilename.contains("/") && ($0.rfilename.hasSuffix(".json") || $0.rfilename.hasSuffix(".safetensors") || $0.rfilename.hasSuffix(".jinja") || $0.rfilename == "LICENSE")
            }
        }
        switch choice.runtime {
        case .gguf:
            guard files.count == 2, files.allSatisfy({ $0.lfs != nil }) else { throw ModelInstallError.missingFiles }
        case .mlx:
            guard files.contains(where: { $0.rfilename.hasSuffix(".safetensors") }), files.contains(where: { $0.rfilename == "config.json" }), files.contains(where: { $0.rfilename == "tokenizer.json" }) else { throw ModelInstallError.missingFiles }
        }
        let required = files.reduce(Int64(0)) { $0 + ($1.size ?? $1.lfs?.size ?? 0) }
        var verifiedFiles = Set<String>()
        for file in files {
            let output = destination.appending(path: file.rfilename)
            if fm.fileExists(atPath: output.path), try await verified(output, file: file) {
                verifiedFiles.insert(file.rfilename)
            }
        }
        let remaining = files.filter { !verifiedFiles.contains($0.rfilename) }.reduce(Int64(0)) { $0 + ($1.size ?? $1.lfs?.size ?? 0) }
        let free = try destination.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free > remaining + 300_000_000 else {
            throw ModelInstallError.insufficientSpace(ByteCountFormatter.string(fromByteCount: remaining + 300_000_000, countStyle: .file))
        }
        var completed: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            let output = destination.appending(path: file.rfilename)
            let expected = file.size ?? file.lfs?.size ?? 0
            if verifiedFiles.contains(file.rfilename) {
                completed += expected; continue
            }
            progress(Double(completed) / Double(max(1, required)), String(localized: "Downloading AI…"))
            let url = URL(string: "https://huggingface.co/\(choice.repository)/resolve/\(choice.revision)/\(file.rfilename)")!
            var request = URLRequest(url: url); request.timeoutInterval = 600
            let base = completed
            let (temporary, response) = try await ModelFileDownload.fetch(request, resumeFile: destination.appending(path: file.rfilename + ".resume")) { fraction in
                progress(Double(base + Int64(Double(expected) * fraction)) / Double(max(1, required)), String(localized: "Downloading AI…"))
            }
            defer { try? fm.removeItem(at: temporary) }
            try validate(response); try Task.checkCancellation()
            guard try await verified(temporary, file: file) else { throw ModelInstallError.verificationFailed }
            if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
            try fm.moveItem(at: temporary, to: output)
            completed += expected
            progress(Double(completed) / Double(max(1, required)), String(localized: "Checking AI files…"))
        }
        try Task.checkCancellation()
        try Data(choice.revision.utf8).write(to: destination.appending(path: ".downloaded"), options: .atomic)
    }
    static func verified(_ url: URL, file: Repository.File) async throws -> Bool {
        let length = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        guard length == (file.size ?? file.lfs?.size) else { return false }
        if let lfs = file.lfs {
            let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                try Task.checkCancellation(); hash.update(data: chunk)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined() == lfs.sha256
        }
        return true
    }
    static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw ModelInstallError.serverUnavailable }
    }
}

// Keeps progress live during multi-GB weight downloads. URLSession's completion
// temporary file is moved before its callback returns; cancellation is race-safe.
private final class ModelFileDownload: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private var cancelled = false
    private let resumeFile: URL
    init(resumeFile: URL) { self.resumeFile = resumeFile }
    static func fetch(_ request: URLRequest, resumeFile: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        for attempt in 0..<3 {
            let operation = ModelFileDownload(resumeFile: resumeFile)
            do {
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { continuation in
                        operation.start(request, progress: progress, continuation: continuation)
                    }
                } onCancel: { operation.cancel() }
            } catch let error as URLError where error.code != .cancelled && attempt < 2 {
                try await Task.sleep(for: .seconds(attempt + 1))
            }
        }
        throw URLError(.networkConnectionLost)
    }
    private func start(_ request: URLRequest, progress: @escaping @Sendable (Double) -> Void, continuation: CheckedContinuation<(URL, URLResponse), Error>) {
        lock.withLock {
            guard !cancelled else { continuation.resume(throwing: CancellationError()); return }
            let completion: @Sendable (URL?, URLResponse?, Error?) -> Void = { [self] url, response, error in
                lock.withLock { observation = nil; self.task = nil }
                if let error {
                    if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                        try? data.write(to: resumeFile, options: .atomic)
                    } else { try? FileManager.default.removeItem(at: resumeFile) }
                    continuation.resume(throwing: error); return
                }
                try? FileManager.default.removeItem(at: resumeFile)
                guard let url, let response else { continuation.resume(throwing: URLError(.badServerResponse)); return }
                do {
                    let retained = URL.temporaryDirectory.appending(path: "folog-model-" + UUID().uuidString)
                    try FileManager.default.moveItem(at: url, to: retained)
                    continuation.resume(returning: (retained, response))
                } catch { continuation.resume(throwing: error) }
            }
            let task: URLSessionDownloadTask
            if let resume = try? Data(contentsOf: resumeFile) { task = URLSession.shared.downloadTask(withResumeData: resume, completionHandler: completion) }
            else { task = URLSession.shared.downloadTask(with: request, completionHandler: completion) }
            self.task = task
            observation = task.progress.observe(\.fractionCompleted, options: [.new]) { value, _ in progress(value.fractionCompleted) }
            task.resume()
        }
    }
    private func cancel() {
        lock.withLock {
            cancelled = true
            task?.cancel(byProducingResumeData: { [resumeFile] data in
                if let data { try? data.write(to: resumeFile, options: .atomic) }
            })
        }
    }
}
