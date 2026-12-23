import XCTest
@testable import FoLog

final class AIModelInstallerTests: XCTestCase {
    func testClampAndPercentBounds() {
        XCTAssertEqual(ModelDownloadProgress.clamp(0.0), 0.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 0.0), 0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 0.38), 38)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 0.999), 99)
        XCTAssertEqual(ModelDownloadProgress.clamp(1.0), 1.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 1.0), 100)

        XCTAssertEqual(ModelDownloadProgress.clamp(1.29), 1.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 1.29), 100)
        XCTAssertEqual(ModelDownloadProgress.clamp(2.5), 1.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: 2.5), 100)
        XCTAssertEqual(ModelDownloadProgress.clamp(-0.2), 0.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: -0.2), 0)
        XCTAssertEqual(ModelDownloadProgress.clamp(.nan), 0.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: .nan), 0)
        XCTAssertEqual(ModelDownloadProgress.clamp(.infinity), 0.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: .infinity), 0)
        XCTAssertEqual(ModelDownloadProgress.clamp(-.infinity), 0.0)
        XCTAssertEqual(ModelDownloadProgress.percent(for: -.infinity), 0)
    }

    func testFileFractionUsesExpectedFileSizeWhenResumeExpectedBytesShrinks() {
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 900,
                totalBytesExpectedToWrite: 700,
                expectedFileBytes: 1000
            ),
            0.90,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 450,
                totalBytesExpectedToWrite: -1,
                expectedFileBytes: 1000
            ),
            0.45,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 1290,
                totalBytesExpectedToWrite: 1000,
                expectedFileBytes: 1000
            ),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 250,
                totalBytesExpectedToWrite: 500,
                expectedFileBytes: 0
            ),
            0.50,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 700,
                totalBytesExpectedToWrite: 500,
                expectedFileBytes: 0
            ),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 0,
                totalBytesExpectedToWrite: 500,
                expectedFileBytes: 1000
            ),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.fileFraction(
                totalBytesWritten: 500,
                totalBytesExpectedToWrite: -1,
                expectedFileBytes: 0
            ),
            0.0,
            accuracy: 0.0001
        )
    }

    func testOverallFractionClampsPerFileAndAcrossFiles() {
        XCTAssertEqual(
            ModelDownloadProgress.overallFraction(
                completedBytes: 0,
                currentFileExpectedBytes: 1000,
                currentFileFraction: 1.29,
                totalRequiredBytes: 1500
            ),
            1000.0 / 1500.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.overallFraction(
                completedBytes: 1000,
                currentFileExpectedBytes: 500,
                currentFileFraction: 1.29,
                totalRequiredBytes: 1500
            ),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.overallFraction(
                completedBytes: -100,
                currentFileExpectedBytes: 500,
                currentFileFraction: -0.5,
                totalRequiredBytes: 1500
            ),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ModelDownloadProgress.overallFraction(
                completedBytes: 500,
                currentFileExpectedBytes: 500,
                currentFileFraction: 0.5,
                totalRequiredBytes: 0
            ),
            0.0,
            accuracy: 0.0001
        )
    }

    func testResumeByteTrackerHandlesAbsoluteAndRelativeByteCounts() {
        var absolute = ResumeByteTracker()
        absolute.recordResume(offset: 300)
        XCTAssertEqual(absolute.effectiveBytesWritten(bytesWritten: 100, totalBytesWritten: 400), 400)
        XCTAssertEqual(absolute.effectiveBytesWritten(bytesWritten: 200, totalBytesWritten: 600), 600)
        XCTAssertEqual(absolute.effectiveBytesWritten(bytesWritten: 400, totalBytesWritten: 1000), 1000)

        var relative = ResumeByteTracker()
        relative.recordResume(offset: 300)
        XCTAssertEqual(relative.effectiveBytesWritten(bytesWritten: 100, totalBytesWritten: 100), 400)
        XCTAssertEqual(relative.effectiveBytesWritten(bytesWritten: 200, totalBytesWritten: 300), 600)
        XCTAssertEqual(relative.effectiveBytesWritten(bytesWritten: 400, totalBytesWritten: 700), 1000)

        var fresh = ResumeByteTracker()
        XCTAssertEqual(fresh.effectiveBytesWritten(bytesWritten: 120, totalBytesWritten: 120), 120)
        XCTAssertEqual(fresh.effectiveBytesWritten(bytesWritten: 180, totalBytesWritten: 300), 300)
    }

    @MainActor func testInstallerProgressPercentAndClampedProgressClampOutOfRangeValues() {
        let installer = AIModelInstaller(choice: .current)
        let samples: [(Double, Double, Int)] = [
            (1.29, 1.0, 100),
            (-0.5, 0.0, 0),
            (.nan, 0.0, 0),
            (.infinity, 0.0, 0)
        ]
        for (raw, expectedClamped, expectedPercent) in samples {
            installer.progress = raw
            XCTAssertEqual(installer.clampedProgress, expectedClamped)
            XCTAssertEqual(installer.progressPercent, expectedPercent)
        }
    }

    func testModelFileDownloadClampsProgressWhenResponseExceedsContentLength() async throws {
        let payload = Data((0..<100).map { UInt8($0) })
        let tempDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        OversizedResponseURLProtocol.configure(payload: payload, advertisedLength: 50)
        defer { OversizedResponseURLProtocol.reset() }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OversizedResponseURLProtocol.self]

        for expectedBytes in [Int64(100), Int64(50)] {
            let recorder = ProgressRecorder()
            let request = URLRequest(url: URL(string: "https://example.invalid/model-\(expectedBytes).bin")!)
            let resumeFile = tempDir.appending(path: "model-\(expectedBytes).resume")

            let (downloadedURL, response) = try await ModelFileDownload.fetch(
                request,
                expectedBytes: expectedBytes,
                resumeFile: resumeFile,
                configuration: config
            ) { fraction in
                recorder.append(fraction)
            }
            defer { try? FileManager.default.removeItem(at: downloadedURL) }

            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertEqual(try Data(contentsOf: downloadedURL), payload)

            let reported = recorder.values()
            XCTAssertFalse(reported.isEmpty)
            for fraction in reported {
                XCTAssertTrue(fraction.isFinite)
                XCTAssertGreaterThanOrEqual(fraction, 0.0)
                XCTAssertLessThanOrEqual(fraction, 1.0)
            }
            XCTAssertEqual(reported.last ?? 0, 1.0, accuracy: 0.0001)
            try FileManager.default.removeItem(at: downloadedURL)
            XCTAssertFalse(FileManager.default.fileExists(atPath: downloadedURL.path))
        }
    }

    func testTransientNetworkFailurePreservesFreshResumeDataAcrossRetries() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let resumeFile = tempDir.appending(path: "model.resume")
        let initialCheckpoint = Data("checkpoint-1".utf8)
        let freshCheckpoint = Data("checkpoint-2".utf8)
        try initialCheckpoint.write(to: resumeFile, options: .atomic)

        let seenResumeData = DataRecorder()
        let okURL = URL(string: "https://example.invalid/model.bin")!
        let okResponse = HTTPURLResponse(url: okURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!

        let (resultURL, resultResponse) = try await ModelFileDownload.fetchWithRetry(
            resumeFile: resumeFile,
            retryDelay: { _ in }
        ) { attempt, resumeData in
            seenResumeData.append(resumeData)
            let active = ActiveDownload(
                resumeFile: resumeFile,
                expectedBytes: 100,
                usedResumeData: resumeData != nil,
                progressHandler: { _ in }
            )
            if attempt == 0 {
                let transient = NSError(
                    domain: NSURLErrorDomain,
                    code: URLError.networkConnectionLost.rawValue,
                    userInfo: [NSURLSessionDownloadTaskResumeData: freshCheckpoint]
                )
                return try await withCheckedThrowingContinuation { continuation in
                    active.attachContinuation(continuation)
                    active.didComplete(response: nil, error: transient)
                }
            }
            let sourceFile = tempDir.appending(path: "finished.bin")
            try Data("ok".utf8).write(to: sourceFile, options: .atomic)
            return try await withCheckedThrowingContinuation { continuation in
                active.attachContinuation(continuation)
                active.didFinishDownloading(to: sourceFile)
                active.didComplete(response: okResponse, error: nil)
            }
        }
        defer { try? FileManager.default.removeItem(at: resultURL) }

        XCTAssertEqual((resultResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(try Data(contentsOf: resultURL), Data("ok".utf8))
        XCTAssertEqual(seenResumeData.values(), [initialCheckpoint, freshCheckpoint])
        XCTAssertFalse(FileManager.default.fileExists(atPath: resumeFile.path))
    }

    func testFinalTransientFailureKeepsFreshResumeDataForManualRetry() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let resumeFile = tempDir.appending(path: "model.resume")
        try Data("checkpoint-1".utf8).write(to: resumeFile, options: .atomic)
        let checkpoints = [
            Data("checkpoint-2".utf8),
            Data("checkpoint-3".utf8),
            Data("checkpoint-4".utf8)
        ]
        let seenResumeData = DataRecorder()

        do {
            _ = try await ModelFileDownload.fetchWithRetry(
                resumeFile: resumeFile,
                retryDelay: { _ in }
            ) { attempt, resumeData in
                seenResumeData.append(resumeData)
                let active = ActiveDownload(
                    resumeFile: resumeFile,
                    expectedBytes: 100,
                    usedResumeData: resumeData != nil,
                    progressHandler: { _ in }
                )
                let transient = NSError(
                    domain: NSURLErrorDomain,
                    code: URLError.networkConnectionLost.rawValue,
                    userInfo: [NSURLSessionDownloadTaskResumeData: checkpoints[attempt]]
                )
                return try await withCheckedThrowingContinuation { continuation in
                    active.attachContinuation(continuation)
                    active.didComplete(response: nil, error: transient)
                }
            }
            XCTFail("Expected final transient error to be thrown")
        } catch let error as NSError {
            XCTAssertEqual(error.domain, NSURLErrorDomain)
            XCTAssertEqual(error.code, URLError.networkConnectionLost.rawValue)
        }

        XCTAssertEqual(
            seenResumeData.values(),
            [Data("checkpoint-1".utf8), checkpoints[0], checkpoints[1]]
        )
        XCTAssertEqual(try Data(contentsOf: resumeFile), checkpoints[2])
    }

    func testUnusableResumeDataAndHTTP416DiscardResumeFileAndFallbackToFreshRequest() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let url = URL(string: "https://example.invalid/model.bin")!
        let resumeFile = tempDir.appending(path: "model.resume")

        // (a) HTTP 416 discards stale resume data and throws a retryable error.
        try Data("stale-416".utf8).write(to: resumeFile, options: .atomic)
        let response416 = HTTPURLResponse(url: url, statusCode: 416, httpVersion: "HTTP/1.1", headerFields: nil)!
        let body416 = tempDir.appending(path: "416.bin")
        try Data("range".utf8).write(to: body416, options: .atomic)
        do {
            let active = ActiveDownload(
                resumeFile: resumeFile,
                expectedBytes: 100,
                usedResumeData: true,
                progressHandler: { _ in }
            )
            _ = try await withCheckedThrowingContinuation { continuation in
                active.attachContinuation(continuation)
                active.didFinishDownloading(to: body416)
                active.didComplete(response: response416, error: nil)
            }
            XCTFail("Expected URLError(.resourceUnavailable) for HTTP 416")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .resourceUnavailable)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: resumeFile.path))

        // (b) Non-cancelled error without resume data discards resumeFile and retries fresh.
        try Data("corrupt-resume".utf8).write(to: resumeFile, options: .atomic)
        let seenResumeData = DataRecorder()
        let okResponse = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        let (resultURL, _) = try await ModelFileDownload.fetchWithRetry(
            resumeFile: resumeFile,
            retryDelay: { _ in }
        ) { attempt, resumeData in
            seenResumeData.append(resumeData)
            let active = ActiveDownload(
                resumeFile: resumeFile,
                expectedBytes: 100,
                usedResumeData: resumeData != nil,
                progressHandler: { _ in }
            )
            if attempt == 0 {
                return try await withCheckedThrowingContinuation { continuation in
                    active.attachContinuation(continuation)
                    active.didComplete(response: nil, error: URLError(.cannotDecodeRawData))
                }
            }
            let freshFile = tempDir.appending(path: "fresh.bin")
            try Data("fresh".utf8).write(to: freshFile, options: .atomic)
            return try await withCheckedThrowingContinuation { continuation in
                active.attachContinuation(continuation)
                active.didFinishDownloading(to: freshFile)
                active.didComplete(response: okResponse, error: nil)
            }
        }
        defer { try? FileManager.default.removeItem(at: resultURL) }
        XCTAssertEqual(seenResumeData.values(), [Data("corrupt-resume".utf8), nil])
        XCTAssertFalse(FileManager.default.fileExists(atPath: resumeFile.path))

        // (c) Cancelled error without resume data preserves the existing resumeFile.
        let preserved = Data("keep-on-cancel".utf8)
        try preserved.write(to: resumeFile, options: .atomic)
        let cancelledDownload = ActiveDownload(
            resumeFile: resumeFile,
            expectedBytes: 100,
            usedResumeData: true,
            progressHandler: { _ in }
        )
        cancelledDownload.cancel()
        do {
            _ = try await withCheckedThrowingContinuation { continuation in
                cancelledDownload.attachContinuation(continuation)
                cancelledDownload.didComplete(response: nil, error: URLError(.cancelled))
            }
            XCTFail("Expected URLError(.cancelled)")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cancelled)
        }
        XCTAssertEqual(try Data(contentsOf: resumeFile), preserved)
    }
}

private final class DataRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Data?] = []

    func append(_ value: Data?) {
        lock.withLock { samples.append(value) }
    }

    func values() -> [Data?] {
        lock.withLock { samples }
    }
}

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Double] = []

    func append(_ value: Double) {
        lock.withLock { samples.append(value) }
    }

    func values() -> [Double] {
        lock.withLock { samples }
    }
}

private final class OversizedResponseURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var payload = Data()
    private static var advertisedLength = 0

    static func configure(payload: Data, advertisedLength: Int) {
        lock.withLock {
            self.payload = payload
            self.advertisedLength = advertisedLength
        }
    }

    static func reset() {
        lock.withLock {
            payload = Data()
            advertisedLength = 0
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (body, contentLength) = Self.lock.withLock { (Self.payload, Self.advertisedLength) }
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "\(contentLength)"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let chunkSize = 25
        var offset = 0
        while offset < body.count {
            let end = min(body.count, offset + chunkSize)
            client?.urlProtocol(self, didLoad: body.subdata(in: offset..<end))
            offset = end
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
