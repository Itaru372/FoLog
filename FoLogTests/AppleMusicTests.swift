import XCTest
import MusicKit
import SwiftData
@testable import FoLog

final class AppleMusicTests: XCTestCase {
    private let track = AppleMusicTrack(id: "123", title: "Sample", artist: "Artist", duration: 240)
    func testChosenRangeHasFiniteBoundsAndRepeatsAtVideoPosition() throws {
        let selection = ClipMusicSelection(track: track, start: 45, end: 65)
        XCTAssertTrue(selection.isValid)
        XCTAssertEqual(selection.rangeLabel, "0:45〜1:05")
        XCTAssertEqual(selection.songTime(at: 0), 45)
        XCTAssertEqual(selection.songTime(at: 19), 64)
        XCTAssertEqual(selection.songTime(at: 20), 45)
        XCTAssertEqual(selection.songTime(at: 51), 56)
        XCTAssertEqual(selection.songTime(at: -10), 45)
        for (start, end) in [(-1.0, 20.0), (10, 10), (10, 9), (0, 241), (.nan, 20), (0, .infinity)] {
            XCTAssertFalse(ClipMusicSelection(track: track, start: start, end: end).isValid)
        }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(selection)) as? [String: Any])
        object["end"] = 999
        XCTAssertNil(ClipMusicSelection.decode(try JSONSerialization.data(withJSONObject: object)))
    }
    func testJapanCatalogURLAndChartOrderComeFromAPI() throws {
        let charts = AppleMusicCatalogAPI.url(query: " ")
        XCTAssertEqual(charts.host, "api.music.apple.com")
        XCTAssertEqual(charts.path, "/v1/catalog/jp/charts")
        let search = AppleMusicCatalogAPI.url(query: "A&B 日本 &storefront=us")
        XCTAssertEqual(search.path, "/v1/catalog/jp/search")
        let query = try XCTUnwrap(URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(query.first { $0.name == "term" }?.value, "A&B 日本 &storefront=us")
        XCTAssertNil(query.first { $0.name == "storefront" })
        let json = #"{"results":{"songs":[{"data":[{"id":"2","attributes":{"name":"Second","artistName":"B","durationInMillis":120000,"artwork":{"url":"https://example.com/{w}x{h}.jpg"}}},{"id":"1","attributes":{"name":"First","artistName":"A","durationInMillis":240000}},{"id":"missing"}]}]}}"#
        let songs = try AppleMusicCatalogAPI.decode(Data(json.utf8), charts: true)
        XCTAssertEqual(songs.map(\.id), ["2", "1"])
        XCTAssertEqual(songs[0].duration, 120)
        XCTAssertEqual(songs[0].artworkURL?.absoluteString, "https://example.com/240x240.jpg")
        XCTAssertTrue(try AppleMusicCatalogAPI.decode(Data(#"{"results":{}}"#.utf8), charts: false).isEmpty)
    }
    @MainActor func testRefusedPermissionNeverFetchesOrInventsChartSongs() async {
        let client = TestCatalog(status: .denied)
        let catalog = AppleMusicCatalog(client: client)
        await catalog.load(query: "")
        XCTAssertEqual(client.calls, [])
        XCTAssertEqual(catalog.authorization, .denied)
        XCTAssertTrue(catalog.songs.isEmpty)
        XCTAssertFalse(catalog.loading)
        XCTAssertEqual(client.authorizationRequests, 0)
    }
    @MainActor func testStaleSearchCannotReplaceTheCurrentResults() async {
        let client = TestCatalog(status: .authorized)
        let catalog = AppleMusicCatalog(client: client)
        let old = Task { await catalog.load(query: "old") }
        while client.pending["old"] == nil { await Task.yield() }
        let current = Task { await catalog.load(query: "new") }
        while client.pending["new"] == nil { await Task.yield() }
        let newTrack = AppleMusicTrack(id: "new", title: "New", artist: "Artist", duration: 240)
        client.pending.removeValue(forKey: "new")?.resume(returning: [newTrack])
        await current.value
        client.pending.removeValue(forKey: "old")?.resume(returning: [track])
        await old.value
        XCTAssertEqual(catalog.songs.map(\.id), ["new"])
        XCTAssertFalse(catalog.loading)
    }
    @MainActor func testFailedCatalogDoesNotUseFictionalRecommendations() async {
        let client = TestCatalog(status: .authorized)
        client.failure = true
        let catalog = AppleMusicCatalog(client: client)
        await catalog.load(query: "")
        XCTAssertTrue(catalog.songs.isEmpty)
        XCTAssertNotNil(catalog.error)
    }
    @MainActor func testPauseDuringPreparationCannotResumeTheStreamLater() async {
        let driver = TestStream()
        let player = ClipMusicPlayer(driver: driver)
        let selection = ClipMusicSelection(track: track, start: 45, end: 65)
        let task = Task { await player.play(selection, videoTime: 23) }
        while driver.pending == nil { await Task.yield() }
        XCTAssertTrue(player.preparing)
        XCTAssertEqual(driver.requestedPosition, 23)
        player.stop()
        // Even a transport that completes after cancellation must not keep playing.
        driver.isPlaying = true
        driver.pending?.resume(); driver.pending = nil
        await task.value
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(driver.isPlaying)
        XCTAssertFalse(player.preparing)
        XCTAssertNil(player.error)
    }
    @MainActor func testSongAndRangePersistSeparatelyForSessionAndDay() throws {
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let session = FocusSession(targetMinutes: 25)
        session.activeSeconds = 1500
        session.appleMusicData = try JSONEncoder().encode(ClipMusicSelection(track: track, start: 45, end: 65))
        session.dayAppleMusicData = try JSONEncoder().encode(ClipMusicSelection(track: track, start: 90, end: 130))
        container.mainContext.insert(session); try container.mainContext.save()
        let saved = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<FocusSession>()).first)
        XCTAssertEqual(ClipMusicSelection.decode(saved.appleMusicData)?.start, 45)
        XCTAssertEqual(ClipMusicSelection.decode(saved.dayAppleMusicData)?.start, 90)
        XCTAssertEqual(saved.activeSeconds, 1500)
        XCTAssertFalse(saved.shared)
        XCTAssertNil(saved.musicFile)
        XCTAssertNil(saved.dayMusicFile)
    }
}

@MainActor private final class TestCatalog: AppleMusicCatalogClient {
    var authorization: MusicAuthorization.Status
    var authorizationRequests = 0
    var calls: [String] = []
    var failure = false
    var pending: [String: CheckedContinuation<[AppleMusicTrack], Error>] = [:]
    init(status: MusicAuthorization.Status) { authorization = status }
    func authorize() async -> MusicAuthorization.Status { authorizationRequests += 1; return authorization }
    func songs(query: String) async throws -> [AppleMusicTrack] {
        calls.append(query)
        if failure { throw ClipMusicError.unavailable }
        return try await withCheckedThrowingContinuation { pending[query] = $0 }
    }
}
@MainActor private final class TestStream: MusicStreamPlayer {
    var isPlaying = false
    var requestedPosition: Double?
    var pending: CheckedContinuation<Void, Never>?
    func play(_ selection: ClipMusicSelection, videoTime: Double, repeating: Bool) async throws {
        requestedPosition = videoTime
        await withCheckedContinuation { pending = $0 }
    }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
}
