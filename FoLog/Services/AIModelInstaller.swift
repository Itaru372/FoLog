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

enum ModelDownloadProgress {
    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    static func percent(for progress: Double) -> Int {
        Int((clamp(progress) * 100).rounded(.down))
    }

    static func fileFraction(
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64,
        expectedFileBytes: Int64
    ) -> Double {
        guard totalBytesWritten > 0 else { return 0 }
        let denominator = expectedFileBytes > 0
            ? expectedFileBytes
            : (totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : 0)
        guard denominator > 0 else { return 0 }
        return clamp(Double(totalBytesWritten) / Double(denominator))
    }

    static func overallFraction(
        completedBytes: Int64,
        currentFileExpectedBytes: Int64,
        currentFileFraction: Double,
        totalRequiredBytes: Int64
    ) -> Double {
        guard totalRequiredBytes > 0 else { return 0 }
        let safeCompleted = max(Int64(0), completedBytes)
        let safeFileExpected = max(Int64(0), currentFileExpectedBytes)
        let clampedFile = clamp(currentFileFraction)
        return clamp((Double(safeCompleted) + Double(safeFileExpected) * clampedFile) / Double(totalRequiredBytes))
    }
}

struct ResumeByteTracker {
    private var resumedOffset: Int64 = 0
    private var addsResumeOffset: Bool?

    mutating func recordResume(offset: Int64) {
        resumedOffset = max(0, offset)
        addsResumeOffset = nil
    }

    mutating func effectiveBytesWritten(bytesWritten: Int64, totalBytesWritten: Int64) -> Int64 {
        let safeTotal = max(Int64(0), totalBytesWritten)
        guard resumedOffset > 0 else { return safeTotal }
        if addsResumeOffset == nil {
            addsResumeOffset = (totalBytesWritten == bytesWritten)
        }
        return addsResumeOffset == true ? resumedOffset + safeTotal : safeTotal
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
    private var runID: UInt64 = 0
    // UI fixtures do not download weights or claim to exercise inference.
    nonisolated static var allowsTestSession: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--ui-test")
        #else
        return false
        #endif
    }
    var clampedProgress: Double { ModelDownloadProgress.clamp(progress) }
    var progressPercent: Int { ModelDownloadProgress.percent(for: progress) }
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
        runID &+= 1
        let activeRunID = runID
        task = Task {
            do {
                if !choice.downloaded {
                    try await ModelDownloader.install(choice) { fraction, label in
                        Task { @MainActor in
                            guard self.downloading, self.runID == activeRunID else { return }
                            self.progress = ModelDownloadProgress.clamp(fraction)
                            self.status = label
                        }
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
            progress(
                ModelDownloadProgress.overallFraction(
                    completedBytes: completed,
                    currentFileExpectedBytes: expected,
                    currentFileFraction: 0,
                    totalRequiredBytes: required
                ),
                String(localized: "Downloading AI…")
            )
            let url = URL(string: "https://huggingface.co/\(choice.repository)/resolve/\(choice.revision)/\(file.rfilename)")!
            var request = URLRequest(url: url); request.timeoutInterval = 600
            let base = completed
            let (temporary, response) = try await ModelFileDownload.fetch(
                request,
                expectedBytes: expected,
                resumeFile: destination.appending(path: file.rfilename + ".resume")
            ) { fraction in
                progress(
                    ModelDownloadProgress.overallFraction(
                        completedBytes: base,
                        currentFileExpectedBytes: expected,
                        currentFileFraction: fraction,
                        totalRequiredBytes: required
                    ),
                    String(localized: "Downloading AI…")
                )
            }
            defer { try? fm.removeItem(at: temporary) }
            try validate(response); try Task.checkCancellation()
            guard try await verified(temporary, file: file) else { throw ModelInstallError.verificationFailed }
            if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
            try fm.moveItem(at: temporary, to: output)
            completed += expected
            progress(
                ModelDownloadProgress.overallFraction(
                    completedBytes: completed,
                    currentFileExpectedBytes: 0,
                    currentFileFraction: 0,
                    totalRequiredBytes: required
                ),
                String(localized: "Checking AI files…")
            )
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

// Tracks download progress from URLSessionDownloadDelegate against known metadata byte counts
// so resumed transfers cannot exceed 100%. The temporary file is moved before
// didFinishDownloadingTo returns; cancellation is race-safe.
enum ModelFileDownload {
    static func fetch(
        _ request: URLRequest,
        expectedBytes: Int64,
        resumeFile: URL,
        configuration: URLSessionConfiguration? = nil,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, URLResponse) {
        let center = configuration.map { DownloadSessionCenter(configuration: $0) } ?? DownloadSessionCenter.shared
        defer {
            if configuration != nil { center.invalidate() }
        }
        return try await fetchWithRetry(resumeFile: resumeFile) { _, resumeData in
            let active = ActiveDownload(
                resumeFile: resumeFile,
                expectedBytes: expectedBytes,
                usedResumeData: resumeData != nil,
                progressHandler: progress
            )
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    active.start(
                        request: request,
                        resumeData: resumeData,
                        in: center,
                        continuation: continuation
                    )
                }
            } onCancel: {
                active.cancel()
            }
        }
    }

    static func fetchWithRetry(
        resumeFile: URL,
        retryDelay: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0 + 1)) },
        attemptOperation: @Sendable (Int, Data?) async throws -> (URL, URLResponse)
    ) async throws -> (URL, URLResponse) {
        var lastError: Error = URLError(.networkConnectionLost)
        for attempt in 0..<3 {
            let resumeData = try? Data(contentsOf: resumeFile)
            let usedResumeData = resumeData != nil
            do {
                return try await attemptOperation(attempt, resumeData)
            } catch let error as CancellationError {
                throw error
            } catch let error as URLError where error.code == .cancelled {
                throw error
            } catch {
                lastError = error
                // ActiveDownload.didComplete already updates or removes resumeFile based on
                // whether usable resume data exists; keep fresh checkpoints across retries.
                if (error is URLError || usedResumeData) && attempt < 2 {
                    try await retryDelay(attempt)
                    continue
                }
                throw error
            }
        }
        throw lastError
    }
}

final class ActiveDownload: @unchecked Sendable {
    let resumeFile: URL
    let expectedBytes: Int64
    let usedResumeData: Bool
    private let progressHandler: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var tracker = ResumeByteTracker()
    private var task: URLSessionDownloadTask?
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var cancelled = false
    private var completedNormally = false
    private var movedURL: URL?
    private var moveError: Error?

    init(
        resumeFile: URL,
        expectedBytes: Int64,
        usedResumeData: Bool,
        progressHandler: @escaping @Sendable (Double) -> Void
    ) {
        self.resumeFile = resumeFile
        self.expectedBytes = expectedBytes
        self.usedResumeData = usedResumeData
        self.progressHandler = progressHandler
    }

    fileprivate func start(
        request: URLRequest,
        resumeData: Data?,
        in center: DownloadSessionCenter,
        continuation: CheckedContinuation<(URL, URLResponse), Error>
    ) {
        let taskToResume: URLSessionDownloadTask? = lock.withLock {
            guard !cancelled else {
                continuation.resume(throwing: CancellationError())
                return nil
            }
            self.continuation = continuation
            let created: URLSessionDownloadTask
            if let resumeData {
                created = center.session.downloadTask(withResumeData: resumeData)
            } else {
                created = center.session.downloadTask(with: request)
            }
            self.task = created
            // Register before resume so synchronous or fast delegate callbacks cannot be missed.
            center.register(created.taskIdentifier, self)
            return created
        }
        taskToResume?.resume()
    }

    func cancel() {
        let runningTask: URLSessionDownloadTask? = lock.withLock {
            cancelled = true
            return task
        }
        runningTask?.cancel(byProducingResumeData: { [self] data in
            let shouldWrite = lock.withLock { !completedNormally }
            if shouldWrite, let data {
                try? data.write(to: resumeFile, options: .atomic)
            }
        })
    }

    func attachContinuation(_ continuation: CheckedContinuation<(URL, URLResponse), Error>) {
        lock.withLock { self.continuation = continuation }
    }

    func didResume(atOffset fileOffset: Int64, expectedTotalBytes: Int64) {
        let callback: (@Sendable (Double) -> Void)? = lock.withLock {
            tracker.recordResume(offset: fileOffset)
            return cancelled ? nil : progressHandler
        }
        guard let callback else { return }
        callback(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: fileOffset,
                totalBytesExpectedToWrite: expectedTotalBytes,
                expectedFileBytes: expectedBytes
            )
        )
    }

    func didWrite(bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let result: (Int64, @Sendable (Double) -> Void)? = lock.withLock {
            let written = tracker.effectiveBytesWritten(bytesWritten: bytesWritten, totalBytesWritten: totalBytesWritten)
            return cancelled ? nil : (written, progressHandler)
        }
        guard let (written, callback) = result else { return }
        callback(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: written,
                totalBytesExpectedToWrite: totalBytesExpectedToWrite,
                expectedFileBytes: expectedBytes
            )
        )
    }

    func didFinishDownloading(to location: URL) {
        let retained = URL.temporaryDirectory.appending(path: "folog-model-" + UUID().uuidString)
        do {
            try FileManager.default.moveItem(at: location, to: retained)
            lock.withLock { movedURL = retained }
        } catch {
            lock.withLock { moveError = error }
        }
    }

    func didComplete(response: URLResponse?, error: Error?) {
        let state = lock.withLock { () -> (CheckedContinuation<(URL, URLResponse), Error>?, Bool, URL?, Error?) in
            let cont = continuation
            continuation = nil
            task = nil
            if error == nil && !cancelled {
                completedNormally = true
            }
            return (cont, cancelled, movedURL, moveError)
        }
        guard let continuation = state.0 else {
            if let movedURL = state.2 {
                try? FileManager.default.removeItem(at: movedURL)
            }
            return
        }
        if let error {
            if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                try? data.write(to: resumeFile, options: .atomic)
            } else if !state.1 {
                try? FileManager.default.removeItem(at: resumeFile)
            }
            if let movedURL = state.2 {
                try? FileManager.default.removeItem(at: movedURL)
            }
            continuation.resume(throwing: error)
            return
        }
        if state.1 {
            if let movedURL = state.2 {
                try? FileManager.default.removeItem(at: movedURL)
            }
            continuation.resume(throwing: CancellationError())
            return
        }
        try? FileManager.default.removeItem(at: resumeFile)
        if let moveError = state.3 {
            continuation.resume(throwing: moveError)
            return
        }
        guard let movedURL = state.2, let response else {
            continuation.resume(throwing: URLError(.badServerResponse))
            return
        }
        if usedResumeData, let http = response as? HTTPURLResponse, http.statusCode == 416 {
            try? FileManager.default.removeItem(at: movedURL)
            continuation.resume(throwing: URLError(.resourceUnavailable))
            return
        }
        continuation.resume(returning: (movedURL, response))
    }
}

private final class DownloadSessionCenter: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = DownloadSessionCenter(configuration: .default)

    private let lock = NSLock()
    private var activeDownloads: [Int: ActiveDownload] = [:]
    private(set) var session: URLSession!

    init(configuration: URLSessionConfiguration) {
        super.init()
        self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func register(_ taskIdentifier: Int, _ download: ActiveDownload) {
        lock.withLock { activeDownloads[taskIdentifier] = download }
    }

    private func lookup(_ taskIdentifier: Int) -> ActiveDownload? {
        lock.withLock { activeDownloads[taskIdentifier] }
    }

    private func unregister(_ taskIdentifier: Int) -> ActiveDownload? {
        lock.withLock { activeDownloads.removeValue(forKey: taskIdentifier) }
    }

    func invalidate() {
        session.finishTasksAndInvalidate()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didResumeAtOffset fileOffset: Int64,
        expectedTotalBytes: Int64
    ) {
        lookup(downloadTask.taskIdentifier)?.didResume(atOffset: fileOffset, expectedTotalBytes: expectedTotalBytes)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        lookup(downloadTask.taskIdentifier)?.didWrite(
            bytesWritten: bytesWritten,
            totalBytesWritten: totalBytesWritten,
            totalBytesExpectedToWrite: totalBytesExpectedToWrite
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        lookup(downloadTask.taskIdentifier)?.didFinishDownloading(to: location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        unregister(task.taskIdentifier)?.didComplete(response: task.response, error: error)
    }
}
