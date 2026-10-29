import Foundation
import MusicKit
import Observation

enum ClipMusicError: LocalizedError {
    case permission, subscription, unavailable
    var errorDescription: String? {
        switch self {
        case .permission: "Apple Musicへのアクセスを許可してください。"
        case .subscription: "Apple Musicの登録を確認してください。"
        case .unavailable: "曲を再生できませんでした。"
        }
    }
}

@MainActor protocol MusicStreamPlayer: AnyObject {
    var isPlaying: Bool { get }
    func play(_ selection: ClipMusicSelection, videoTime: Double, repeating: Bool) async throws
    func pause()
    func stop()
}

// ApplicationMusicPlayer preserves the Music app's queue. Nothing is downloaded or exported.
@MainActor final class NativeMusicStreamPlayer: MusicStreamPlayer {
    private static var owner: UUID?
    private let id = UUID()
    private var command = UUID()
    private var player: ApplicationMusicPlayer { ApplicationMusicPlayer.shared }
    private var cachedSong: Song?
    var isPlaying: Bool { Self.owner == id && player.state.playbackStatus == .playing }
    func play(_ selection: ClipMusicSelection, videoTime: Double, repeating: Bool) async throws {
        guard selection.isValid else { throw ClipMusicError.unavailable }
        let token = UUID(); command = token
        player.stop(); Self.owner = id
        guard MusicAuthorization.currentStatus == .authorized else { throw ClipMusicError.permission }
        let subscription = try await MusicSubscription.current
        try check(token)
        guard subscription.canPlayCatalogContent else { throw ClipMusicError.subscription }
        let song: Song
        if let cachedSong, cachedSong.id.rawValue == selection.track.id { song = cachedSong }
        else {
            let request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(selection.track.id))
            guard let value = try await request.response().items.first, value.playParameters != nil else { throw ClipMusicError.unavailable }
            try check(token); cachedSong = value; song = value
        }
        try check(token)
        player.stop()
        player.queue = ApplicationMusicPlayer.Queue([MusicPlayer.Queue.Entry(song, startTime: selection.start, endTime: selection.end)])
        player.state.repeatMode = repeating ? .one : MusicPlayer.RepeatMode.none
        player.state.shuffleMode = .off
        try await player.prepareToPlay()
        try check(token)
        player.playbackTime = selection.songTime(at: videoTime)
        try await player.play()
        do { try check(token) }
        catch { if Self.owner == nil { player.pause() }; throw error }
    }
    private func check(_ token: UUID) throws {
        guard token == command, Self.owner == id, !Task.isCancelled else { throw CancellationError() }
    }
    func pause() { command = UUID(); if Self.owner == id { player.pause() } }
    func stop() {
        command = UUID()
        if Self.owner == id { player.stop(); Self.owner = nil }
    }
}

@Observable @MainActor final class ClipMusicPlayer {
    private let driver: any MusicStreamPlayer
    private var request = UUID()
    private(set) var preparing = false
    private(set) var isPlaying = false
    private(set) var error: String?
    init(driver: (any MusicStreamPlayer)? = nil) { self.driver = driver ?? MusicClientFactory.player() }
    func play(_ selection: ClipMusicSelection, videoTime: Double = 0, repeating: Bool = true) async {
        let token = UUID(); request = token
        preparing = true; error = nil
        defer { if request == token { preparing = false } }
        do {
            try await driver.play(selection, videoTime: videoTime, repeating: repeating)
            guard request == token, !Task.isCancelled else {
                if !preparing && !isPlaying { driver.stop() }
                return
            }
            isPlaying = driver.isPlaying
        } catch {
            guard request == token, !Task.isCancelled else { return }
            isPlaying = false
            if !(error is CancellationError) {
                self.error = (error as? ClipMusicError)?.errorDescription ?? "曲を再生できませんでした。"
            }
        }
    }
    func refresh() { if !preparing { isPlaying = driver.isPlaying } }
    func pause() { request = UUID(); driver.pause(); preparing = false; isPlaying = false }
    func stop() { request = UUID(); driver.stop(); preparing = false; isPlaying = false }
}
