import AVFoundation
import Foundation

struct LocalMusic: MusicProvider {
    static let directory = URL.applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
    static var bundled: [Track] {
        [("phase","Phase Study","Electronic",24.0), ("transit","Night Transit","Downtempo",19.84), ("relay","Soft Relay","Ambient",32.0)].map {
            Track(id: $0.0, title: $0.1, artist: "GhostSound Studio", genre: $0.2, seconds: $0.3,
                  origin: .bundled, locator: $0.0, artwork: $0.0, album: "Signal Studies")
        }
    }
    let imports: [Track]
    func search(_ query: String, genre: String?) async throws -> [Track] {
        (Self.bundled + imports).filter { track in
            (genre == nil || track.genre.localizedCaseInsensitiveCompare(genre!) == .orderedSame) &&
            (query.isEmpty || [track.title, track.artist, track.album ?? ""].contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }
    func source(for track: Track, economical: Bool) async throws -> PlaybackSource {
        let url = track.origin == .bundled ? Bundle.main.url(forResource: track.locator, withExtension: "m4a") : Self.directory.appending(path: track.locator)
        guard let url, FileManager.default.fileExists(atPath: url.path) else { throw ClientError.message("Audio file is missing.") }
        return PlaybackSource(url: url, quality: url.pathExtension.uppercased())
    }
    static func ingest(_ url: URL, title: String? = nil, artist: String? = nil) async throws -> Track {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID().uuidString, file = id + "." + url.pathExtension
        let destination = directory.appending(path: file)
        try fm.copyItem(at: url, to: destination)
        do {
            let audio = try AVAudioFile(forReading: destination)
            guard audio.length > 0 else { throw ClientError.message("This file has no audio frames.") }
            let metadata = try await AVURLAsset(url: destination).load(.commonMetadata)
            func value(_ key: AVMetadataKey) async -> String? {
                guard let item = metadata.first(where: { $0.commonKey == key }) else { return nil }
                return try? await item.load(.stringValue)
            }
            let embeddedTitle = await value(.commonKeyTitle)
            let embeddedArtist = await value(.commonKeyArtist)
            var track = Track(id: id, title: title ?? embeddedTitle ?? url.deletingPathExtension().lastPathComponent,
                         artist: artist ?? embeddedArtist ?? "Unknown artist", genre: await value(.commonKeyType) ?? "Unsorted",
                         seconds: Double(audio.length) / audio.processingFormat.sampleRate,
                         origin: .imported, locator: file, album: await value(.commonKeyAlbumName))
            if let item = metadata.first(where: { $0.commonKey == .commonKeyArtwork }), let data = try? await item.load(.dataValue) {
                try data.write(to: directory.appending(path: id + ".art"), options: .atomic)
                track.artwork = id + ".art"
            }
            return track
        } catch { try? fm.removeItem(at: destination); throw error }
    }
}
