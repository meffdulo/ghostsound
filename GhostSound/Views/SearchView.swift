import SwiftUI

enum SearchKind: String, CaseIterable { case tracks = "Tracks", artists = "Artists", albums = "Albums", playlists = "Playlists" }
struct SearchView: View {
    @EnvironmentObject var model: LibraryModel
    @State private var query = "", genre = ""
    @State private var kind = SearchKind.tracks
    @State private var tracks: [Track] = []
    @State private var artists: [SCUser] = [], sets: [SCSet] = []
    @State private var busy = false
    @State private var issue: String?
    private var term: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var localArtists: [String] { Array(Set(tracks.map(\.artist))).sorted() }
    private var localAlbums: [String] { Array(Set(tracks.compactMap(\.album))).sorted() }
    private var lists: [RecordList] { model.shelf.lists.filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) } }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14) {
                HStack { Image(systemName:"magnifyingglass").foregroundStyle(Color.secondaryInk)
                    TextField("Tracks, artists, albums…",text:$query).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search).onSubmit { model.remember(term) }
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle") }.accessibilityLabel("Clear search") }
                }.padding(14).background(Color.surface)
                Picker("Category",selection:$kind) { ForEach(SearchKind.allCases,id:\.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                if kind == .tracks {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack { ForEach(["","Ambient","Electronic","Downtempo","Hip Hop","Rock","Jazz"],id:\.self) { value in
                            Button(value.isEmpty ? "All":value) { genre = value }.font(.caption).padding(8)
                                .foregroundStyle(genre == value ? .black:.white).background(genre == value ? .white:Color.surface)
                        } }
                    }
                }
                if term.isEmpty && (genre.isEmpty || kind != .tracks) {
                    if !model.shelf.searches.isEmpty {
                        HStack { Caption("Recent searches"); Spacer(); Bracket("clear") { model.change { $0.searches = [] } } }
                        ForEach(model.shelf.searches,id:\.self) { value in Button(value) { query = value }; Rule() }
                    } else { Text("Search your library" + (model.auth.connected ? " and SoundCloud.":".")).foregroundStyle(Color.secondaryInk).font(.subheadline) }
                } else {
                    if busy { ProgressView() }
                    if let issue { Text(issue).font(.caption).foregroundStyle(Color.secondaryInk) }
                    switch kind {
                    case .tracks: TrackRows(items:tracks)
                    case .artists:
                        ForEach(localArtists,id:\.self) { name in NavigationLink(name) { TrackCollection(title:name,items:model.local.filter { $0.artist == name }) }; Rule() }
                        ForEach(artists) { artist in RemoteCollectionLink(title:artist.username,path:"users/" + artist.id + "/tracks") }
                    case .albums:
                        ForEach(localAlbums,id:\.self) { name in NavigationLink(name) { TrackCollection(title:name,items:model.local.filter { $0.album == name }) }; Rule() }
                        ForEach(sets) { list in RemoteCollectionLink(title:list.title,path:"playlists/" + list.id + "/tracks") }
                    case .playlists:
                        ForEach(lists) { list in NavigationLink(list.title) { LocalListView(id:list.id) }; Rule() }
                        ForEach(sets) { list in RemoteCollectionLink(title:list.title,path:"playlists/" + list.id + "/tracks") }
                    }
                    if !busy && tracks.isEmpty && sets.isEmpty && artists.isEmpty && (kind != .playlists || lists.isEmpty) && issue == nil {
                        Text("No results").foregroundStyle(Color.secondaryInk)
                    }
                }
            }.padding(20)
        }.navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
        .task(id:[term,genre,kind.rawValue,String(model.auth.connected)]) { await search() }
    }
    private func search() async {
        tracks = []; artists = []; sets = []; issue = nil; busy = false
        guard !term.isEmpty || (kind == .tracks && !genre.isEmpty) else { return }
        busy = true
        do {
            try await Task.sleep(for:.milliseconds(350))
            let local = try await LocalMusic(imports:model.shelf.imports).search(term,genre:kind == .tracks && !genre.isEmpty ? genre:nil)
            try Task.checkCancellation()
            switch kind {
            case .tracks: tracks = local
            case .albums: tracks = local.filter { $0.album?.localizedCaseInsensitiveContains(term) == true }
            case .artists: tracks = local.filter { $0.artist.localizedCaseInsensitiveContains(term) }
            case .playlists: break
            }
            if model.auth.connected {
                switch kind {
                case .tracks:
                    let hits = try await model.cloud.search(term,genre:genre.isEmpty ? nil:genre)
                    try Task.checkCancellation(); tracks += hits
                case .artists:
                    let hits: [SCUser] = try await model.cloud.collection("users",query:["q":term],all:false)
                    try Task.checkCancellation(); artists = hits
                case .albums,.playlists:
                    let hits: [SCSet] = try await model.cloud.collection("playlists",query:["q":term,"show_tracks":"false"],all:false)
                    try Task.checkCancellation(); sets = hits.filter { $0.isAlbum == (kind == .albums) }
                }
            }
        } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        if !Task.isCancelled { busy = false }
    }
}
struct RemoteCollectionLink: View {
    let title: String, path: String
    var body: some View { NavigationLink { RemoteCollection(title:title,path:path) } label: { HStack { Text(title); Spacer(); Image(systemName:"chevron.right").font(.caption) } }; Rule() }
}
struct RemoteCollection: View {
    @EnvironmentObject var model: LibraryModel
    let title: String, path: String
    @State private var tracks: [Track]?
    @State private var error: String?
    var body: some View {
        Group {
            if let error { Text(error) }
            else if let tracks { if tracks.isEmpty { Text("No tracks") } else { TrackCollection(title:title,items:tracks) } }
            else { ProgressView() }
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task(id:path) { do { tracks = try await model.cloud.tracks(path) } catch { self.error = error.localizedDescription } }
    }
}
