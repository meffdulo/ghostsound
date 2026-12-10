import Foundation

struct SCUser: Decodable, Identifiable {
    let urn: String, username: String
    let permalink_url: URL?
    var id: String { urn }
}
struct SCSet: Decodable, Identifiable {
    let urn: String, title: String
    let playlist_type: String?, type: String?
    var id: String { urn }
    var isAlbum: Bool { [playlist_type, type].contains("album") }
}
private struct SCTrack: Decodable {
    let urn: String, title: String, user: SCUser, duration: Double
    let genre: String?, artwork_url: String?, permalink_url: URL?, access: String?, download_url: URL?
    let downloadable: Bool?, playback_count: Int?, sharing: String?
    var track: Track {
        Track(id: urn, title: title, artist: user.username, genre: genre ?? "", seconds: duration / 1000,
              origin: .soundCloud, locator: urn, artwork: artwork_url, permalink: sharing == "private" ? user.permalink_url : permalink_url,
              access: access, downloads: downloadable == true ? download_url : nil, plays: playback_count)
    }
}
@MainActor final class SoundCloud: MusicProvider {
    let auth: Session
    private let network: URLSession
    private var blockedUntil = Date.distantPast
    init(_ auth: Session) {
        self.auth = auth
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 0, diskPath: nil)
        network = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    func clear() { network.configuration.urlCache?.removeAllCachedResponses() }
    func endpoint(_ path: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents()
        c.scheme = "https"; c.host = "api.soundcloud.com"; c.path = "/" + path
        c.queryItems = query.isEmpty ? nil : query.map(URLQueryItem.init)
        return c.url!
    }
    private func request(_ url: URL, method: String = "GET", body: Data? = nil, allowRedirect: Bool = false) async throws -> (Data, HTTPURLResponse) {
        guard url.scheme == "https", url.host == "api.soundcloud.com", url.user == nil, url.port == nil else { throw URLError(.badURL) }
        guard blockedUntil <= Date() else { throw ClientError.message("SoundCloud rate limit. Retry after " + blockedUntil.formatted(date: .omitted, time: .standard)) }
        var req = URLRequest(url: url)
        req.httpMethod = method; req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var token = try await auth.token()
        for attempt in 0...1 {
            req.setValue("OAuth " + token, forHTTPHeaderField: "Authorization")
            let (data, response) = try await network.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            switch http.statusCode {
            case 200..<300: return (data, http)
            case 300..<400 where allowRedirect: return (data, http)
            case 401 where attempt == 0: token = try await auth.token(rejected: token)
            case 429:
                blockedUntil = Date().addingTimeInterval(Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60)
                throw ClientError.message("SoundCloud rate limit reached. Try again later.")
            case 403, 404: throw ClientError.message("SoundCloud has restricted or removed this resource.")
            default: throw ClientError.message("SoundCloud returned HTTP " + String(http.statusCode) + ".")
            }
        }
        throw ClientError.message("Reconnect SoundCloud in Profile.")
    }
    func collection<T: Decodable>(_ path: String, query: [String: String] = [:], all: Bool = true) async throws -> [T] {
        var next: URL? = endpoint(path, query.merging(["linked_partitioning":"true", "limit":"50"]) { $1 })
        var seen = Set<URL>(), result: [T] = []
        while let url = next, seen.insert(url).inserted {
            try Task.checkCancellation()
            let data = try await request(url).0
            let page = try JSONDecoder().decode(Page<T>.self, from: data)
            result += page.collection
            next = all ? page.next_href : nil
        }
        return result
    }
    func tracks(_ path: String, _ query: [String: String] = [:], all: Bool = true) async throws -> [Track] {
        let records: [SCTrack] = try await collection(path, query: query, all: all)
        return records.map(\.track)
    }
    func search(_ query: String, genre: String?) async throws -> [Track] {
        var params = ["q":query]
        if let genre { params["genres"] = genre }
        return try await tracks("tracks", params, all: false)
    }
    func recent() async throws -> [Track] {
        let data = try await request(endpoint("me/recently-played/tracks")).0
        return try JSONDecoder().decode(Page<SCTrack>.self, from:data).collection.map(\.track)
    }
    func like(_ track: Track, enabled: Bool) async throws {
        _ = try await request(endpoint("likes/tracks/" + track.id), method: enabled ? "POST" : "DELETE")
    }
    func saveSet(_ title: String, id: String? = nil, trackIDs: [String]? = nil) async throws {
        var fields: [String: Any] = ["title": title]
        if id == nil { fields["sharing"] = "private" }
        if let trackIDs { fields["tracks"] = trackIDs.map { ["urn": $0] } }
        let data = try JSONSerialization.data(withJSONObject: ["playlist":fields])
        _ = try await request(endpoint(id.map { "playlists/" + $0 } ?? "playlists"), method: id == nil ? "POST" : "PUT", body: data)
    }
    private func mediaURL(_ url: URL) async throws -> URL {
        guard url.scheme == "https" else { throw URLError(.badURL) }
        guard url.host == "api.soundcloud.com" else { return url }
        let (data, response) = try await request(url, allowRedirect: true)
        struct Location: Decodable { let url: URL?; let location: URL? }
        let body = try? JSONDecoder().decode(Location.self, from: data)
        let redirect = response.value(forHTTPHeaderField: "Location").flatMap(URL.init(string:)) ?? body?.url ?? body?.location
        guard let redirect, redirect.scheme == "https", redirect.host != nil else { throw ClientError.message("SoundCloud did not return a playable media URL.") }
        return redirect
    }
    func source(for track: Track, economical: Bool) async throws -> PlaybackSource {
        guard track.access != "blocked" else { throw ClientError.message("Playback is restricted by SoundCloud.") }
        struct Streams: Decodable { let hls_aac_160_url: URL?; let hls_mp3_128_url: URL?; let preview_mp3_128_url: URL? }
        let data = try await request(endpoint("tracks/" + track.id + "/streams")).0
        let streams = try JSONDecoder().decode(Streams.self, from: data)
        let aac = (streams.hls_aac_160_url, "AAC · 160 kbps"), mp3 = (streams.hls_mp3_128_url, "MP3 · 128 kbps")
        var candidates = track.access == "preview" ? [] : (economical ? [mp3, aac] : [aac, mp3])
        candidates.append((streams.preview_mp3_128_url, "Preview · 128 kbps"))
        for (link, quality) in candidates {
            if let link { return PlaybackSource(url: try await mediaURL(link), quality: quality) }
        }
        throw ClientError.message("No authorized stream is available for this track.")
    }
    func download(_ track: Track) async throws -> Track {
        guard let approved = track.downloads else { throw ClientError.message("The uploader has disabled downloads.") }
        let signed = try await mediaURL(approved)
        let (tmp, response) = try await URLSession.shared.download(from: signed)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw ClientError.message("Download unavailable.") }
        let ext = ((response.suggestedFilename ?? signed.lastPathComponent) as NSString).pathExtension
        let named = tmp.deletingLastPathComponent().appending(path: UUID().uuidString).appendingPathExtension(ext)
        try FileManager.default.moveItem(at: tmp, to: named)
        defer { try? FileManager.default.removeItem(at: named) }
        var local = try await LocalMusic.ingest(named, title: track.title, artist: track.artist)
        local.permalink = track.permalink
        return local
    }
}
