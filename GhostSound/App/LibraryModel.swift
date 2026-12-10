import SwiftUI

@MainActor final class LibraryModel: ObservableObject {
    let auth: Session
    let cloud: SoundCloud
    let player = Transport()
    @Published private(set) var shelf = Shelf()
    @Published var liked: [Track] = []
    @Published var sets: [SCSet] = []
    @Published var savedSets: [SCSet] = []
    @Published var follows: [SCUser] = []
    @Published var related: [Track] = []
    @Published var remoteHistory: [Track] = []
    @Published var syncing = false
    @Published var error: String?
    @Published var fullPlayer = false
    private var changingLikes = Set<String>()
    private var epoch = UUID()
    private let file = URL.applicationSupportDirectory.appending(path:"shelf.json")
    var local: [Track] { LocalMusic.bundled + shelf.imports }
    var favorites: [Track] { shelf.favorites.compactMap(find) + liked }
    var recent: [Track] {
        var seen = Set<String>()
        return (shelf.recent.compactMap(find) + remoteHistory).filter { seen.insert($0.id).inserted }
    }
    var recommendations: [Track] {
        if !related.isEmpty { return related }
        let genres = Set((favorites + recent.prefix(4)).map(\.genre))
        return local.sorted { (genres.contains($0.genre) ? 1 : 0) > (genres.contains($1.genre) ? 1 : 0) }
    }
    var popular: [Track] {
        let pool = liked + related + remoteHistory
        var seen = Set<String>()
        if !pool.isEmpty { return pool.filter { seen.insert($0.id).inserted }.sorted { ($0.plays ?? 0) > ($1.plays ?? 0) } }
        return local.filter { shelf.plays[$0.id] != nil }.sorted { shelf.plays[$0.id,default:0] > shelf.plays[$1.id,default:0] }
    }
    init() {
        let session = Session()
        auth = session; cloud = SoundCloud(session)
        if FileManager.default.fileExists(atPath:file.path) {
            do { shelf = try JSONDecoder().decode(Shelf.self,from:Data(contentsOf:file)) }
            catch { self.error = "Unable to read the saved library: " + error.localizedDescription }
        }
        player.resolve = { [weak self] track in
            guard let self else { throw CancellationError() }
            let provider: MusicProvider = track.origin == .soundCloud ? self.cloud : LocalMusic(imports:self.shelf.imports)
            return try await provider.source(for: track, economical: UserDefaults.standard.bool(forKey:"economical"))
        }
        player.onError = { [weak self] in self?.error = $0 }
        player.onPlay = { [weak self] track in
            guard let self else { return }
            if track.origin == .soundCloud {
                self.remoteHistory.removeAll { $0.id == track.id }; self.remoteHistory.insert(track,at:0)
            } else {
                self.change { data in
                    data.recent.removeAll { $0 == track.id }; data.recent.insert(track.id,at:0)
                    data.recent = Array(data.recent.prefix(150)); data.plays[track.id,default:0] += 1
                }
            }
        }
    }
    func change(_ edit: (inout Shelf) -> Void) {
        var next = shelf
        edit(&next)
        do {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:file,options:.atomic)
            shelf = next
        } catch { self.error = error.localizedDescription }
    }
    func find(_ id: String) -> Track? { local.first { $0.id == id } }
    func play(_ track: Track, _ queue: [Track]) { player.start(track,in:queue) }
    func importFiles(_ urls: [URL]) async {
        for url in urls {
            do { let track = try await LocalMusic.ingest(url); change { $0.imports.append(track) } }
            catch { self.error = error.localizedDescription }
        }
    }
    func remember(_ text: String) {
        let q = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        change { $0.searches.removeAll { $0 == q }; $0.searches.insert(q,at:0); $0.searches = Array($0.searches.prefix(12)) }
    }
    func toggleLike(_ track: Track) async {
        guard changingLikes.insert(track.id).inserted else { return }
        defer { changingLikes.remove(track.id) }
        let isLiked = favorites.contains { $0.id == track.id }
        if track.origin == .soundCloud {
            do {
                try await cloud.like(track, enabled:!isLiked)
                liked.removeAll { $0.id == track.id }; if !isLiked { liked.insert(track,at:0) }
            } catch { self.error = error.localizedDescription }
        } else {
            change { $0.favorites.removeAll { $0 == track.id }; if !isLiked { $0.favorites.insert(track.id,at:0) } }
        }
    }
    func sync() async {
        guard auth.connected, !syncing else { return }
        syncing = true
        let stamp = epoch
        defer { if stamp == epoch { syncing = false } }
        do {
            async let likes = cloud.tracks("me/likes/tracks")
            async let owned: [SCSet] = cloud.collection("me/playlists")
            async let saved: [SCSet] = cloud.collection("me/likes/playlists")
            async let following: [SCUser] = cloud.collection("me/followings")
            let result = try await (likes,owned,saved,following)
            guard stamp == epoch else { return }
            (liked,sets,savedSets,follows) = result
            let history = try await cloud.recent()
            guard stamp == epoch else { return }
            var seen = Set<String>()
            remoteHistory = (remoteHistory + history).filter { seen.insert($0.id).inserted }
            if let seed = remoteHistory.first ?? liked.first {
                let picks = try await cloud.tracks("tracks/" + seed.id + "/related", all:false)
                if stamp == epoch { related = picks }
            }
        } catch { if stamp == epoch { self.error = error.localizedDescription } }
    }
    func disconnect() {
        do { try auth.logout() } catch { self.error = error.localizedDescription; return }
        epoch = UUID(); syncing = false; player.stop(); liked = []; sets = []; savedSets = []; follows = []; related = []; remoteHistory = []
        cloud.clear(); URLCache.shared.removeAllCachedResponses()
    }
    func report(_ operation: @escaping @MainActor () async throws -> Void) {
        Task { do { try await operation() } catch is CancellationError {} catch { self.error = error.localizedDescription } }
    }
}
