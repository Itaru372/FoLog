#if DEBUG
import Foundation
import MusicKit

// Deliberately fictional catalog/inaudible transport for UI tests. Never a fallback for live charts.
@MainActor enum MusicPreviewFixture {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--music-catalog-fixture") }
    static func catalog() -> (any AppleMusicCatalogClient)? {
        if enabled { return PreviewCatalog(status: .authorized) }
        if ProcessInfo.processInfo.arguments.contains("--music-denied-fixture") { return PreviewCatalog(status: .denied) }
        return nil
    }
    private struct PreviewCatalog: AppleMusicCatalogClient {
        let status: MusicAuthorization.Status
        var authorization: MusicAuthorization.Status { status }
        func authorize() async -> MusicAuthorization.Status { status }
        func songs(query: String) async throws -> [AppleMusicTrack] {
            let songs = [AppleMusicTrack(id: "fixture-a", title: "テスト曲 A", artist: "テストアーティスト", duration: 240),
                AppleMusicTrack(id: "fixture-b", title: "テスト曲 B", artist: "テストアーティスト", duration: 180)]
            return query.isEmpty ? songs : songs.filter { $0.title.localizedCaseInsensitiveContains(query) }
        }
    }
}
@MainActor final class MusicPreviewStreamPlayer: MusicStreamPlayer {
    private(set) var isPlaying = false
    func play(_ selection: ClipMusicSelection, videoTime: Double, repeating: Bool) async throws { isPlaying = true }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
}
#endif
