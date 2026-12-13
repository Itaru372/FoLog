import Foundation
import MusicKit
import Observation

@MainActor protocol AppleMusicCatalogClient {
    var authorization: MusicAuthorization.Status { get }
    func authorize() async -> MusicAuthorization.Status
    func songs(query: String) async throws -> [AppleMusicTrack]
}

enum AppleMusicCatalogAPI {
    private static let decoder = JSONDecoder()
    // Explicitly use Japan, even when the device/account storefront is elsewhere.
    static func url(query: String) -> URL {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = URLComponents()
        parts.scheme = "https"; parts.host = "api.music.apple.com"
        parts.path = term.isEmpty ? "/v1/catalog/jp/charts" : "/v1/catalog/jp/search"
        parts.queryItems = [.init(name: "types", value: "songs"), .init(name: "limit", value: "25"), .init(name: "l", value: "ja-JP")]
        if term.isEmpty { parts.queryItems?.append(.init(name: "chart", value: "most-played")) }
        else { parts.queryItems?.append(.init(name: "term", value: term)) }
        return parts.url!
    }
    static func decode(_ data: Data, charts: Bool) throws -> [AppleMusicTrack] {
        let resources: [Resource]
        if charts { resources = try decoder.decode(Charts.self, from: data).results.songs?.first?.data ?? [] }
        else { resources = try decoder.decode(Search.self, from: data).results.songs?.data ?? [] }
        return resources.compactMap { resource in
            guard let a = resource.attributes, let ms = a.durationInMillis, ms.isFinite, ms >= 1000 else { return nil }
            let artwork = a.artwork?.url.replacingOccurrences(of: "{w}", with: "240")
                .replacingOccurrences(of: "{h}", with: "240").replacingOccurrences(of: "{f}", with: "jpg")
            return AppleMusicTrack(id: resource.id, title: a.name, artist: a.artistName, duration: ms / 1000,
                artworkURL: secureURL(artwork), musicURL: secureURL(a.url))
        }
    }
    private static func secureURL(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https" else { return nil }
        return url
    }
    private struct Resource: Decodable {
        let id: String
        let attributes: Attributes?
        struct Attributes: Decodable {
            let name: String
            let artistName: String
            let durationInMillis: Double?
            let artwork: Artwork?
            let url: String?
        }
        struct Artwork: Decodable { let url: String }
    }
    private struct Collection: Decodable { let data: [Resource] }
    private struct Charts: Decodable {
        let results: Results
        struct Results: Decodable { let songs: [Collection]? }
    }
    private struct Search: Decodable {
        let results: Results
        struct Results: Decodable { let songs: Collection? }
    }
}

@MainActor struct NativeAppleMusicCatalog: AppleMusicCatalogClient {
    var authorization: MusicAuthorization.Status { MusicAuthorization.currentStatus }
    func authorize() async -> MusicAuthorization.Status { await MusicAuthorization.request() }
    func songs(query: String) async throws -> [AppleMusicTrack] {
        let response = try await MusicDataRequest(urlRequest: URLRequest(url: AppleMusicCatalogAPI.url(query: query))).response()
        return try AppleMusicCatalogAPI.decode(response.data, charts: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

@Observable @MainActor final class AppleMusicCatalog {
    private let client: any AppleMusicCatalogClient
    private var request = UUID()
    private(set) var authorization: MusicAuthorization.Status
    private(set) var songs: [AppleMusicTrack] = []
    private(set) var loading = false
    private(set) var authorizing = false
    private(set) var error: String?
    init(client: (any AppleMusicCatalogClient)? = nil) {
        let client = client ?? MusicClientFactory.catalog()
        self.client = client; authorization = client.authorization
    }
    func checkAuthorization() { authorization = client.authorization }
    func authorize() async {
        guard !authorizing else { return }
        authorizing = true
        authorization = await client.authorize()
        authorizing = false
    }
    func load(query: String) async {
        let token = UUID(); request = token
        checkAuthorization()
        songs = []; error = nil
        guard authorization == .authorized else { loading = false; return }
        loading = true
        defer { if request == token { loading = false } }
        do {
            let result = try await client.songs(query: query)
            guard request == token, !Task.isCancelled else { return }
            songs = result
        } catch {
            guard request == token, !Task.isCancelled else { return }
            self.error = "曲を読み込めませんでした。"
        }
    }
    func cancel() { request = UUID(); loading = false }
}

@MainActor enum MusicClientFactory {
    static func catalog() -> any AppleMusicCatalogClient {
        #if DEBUG
        if let fixture = MusicPreviewFixture.catalog() { return fixture }
        #endif
        return NativeAppleMusicCatalog()
    }
    static func player() -> any MusicStreamPlayer {
        #if DEBUG
        if MusicPreviewFixture.enabled { return MusicPreviewStreamPlayer() }
        #endif
        return NativeMusicStreamPlayer()
    }
}
