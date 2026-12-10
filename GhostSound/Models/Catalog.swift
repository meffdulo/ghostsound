import Foundation

enum Origin: String, Codable { case bundled, imported, soundCloud }
struct Track: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artist: String
    var genre: String
    var seconds: Double
    var origin: Origin
    var locator: String
    var artwork: String?
    var permalink: URL?
    var access: String?
    var downloads: URL?
    var album: String?
    var plays: Int?
}

struct RecordList: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title: String
    var tracks: [String]
}

struct Shelf: Codable {
    var imports: [Track] = []
    var favorites: [String] = []
    var recent: [String] = []
    var lists: [RecordList] = []
    var searches: [String] = []
    var plays: [String: Int] = [:]
}

struct PlaybackSource {
    let url: URL
    let quality: String
}

protocol MusicProvider {
    func search(_ query: String, genre: String?) async throws -> [Track]
    func source(for track: Track, economical: Bool) async throws -> PlaybackSource
}

enum ClientError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}

extension TimeInterval {
    var clock: String {
        let n = isFinite ? Int(max(0, min(self, 99999999))) : 0
        return String(format: "%d:%02d", n / 60, n % 60)
    }
}
