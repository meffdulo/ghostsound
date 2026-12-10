import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var model: LibraryModel
    @State private var importing = false
    private var albums: [String] { Array(Set(model.local.compactMap(\.album))).sorted() }
    var body: some View {
        List {
            Section {
                NavigationLink { TrackCollection(title:"Liked tracks",items:model.favorites) } label: { Label("Liked tracks",systemImage:"heart") }
                NavigationLink { ListsView() } label: { Label("Playlists",systemImage:"music.note.list") }
                NavigationLink { List {
                    ForEach(albums,id:\.self) { album in NavigationLink(album) { TrackCollection(title:album,items:model.local.filter { $0.album == album }) } }
                    ForEach(model.savedSets.filter(\.isAlbum)) { set in RemoteCollectionLink(title:set.title,path:"playlists/" + set.id + "/tracks") }
                }.navigationTitle("Albums") } label: { Label("Albums",systemImage:"opticaldisc") }
                NavigationLink { List {
                    if model.follows.isEmpty { Text(model.auth.connected ? "No followed artists":"Connect SoundCloud in Profile.").foregroundStyle(Color.secondaryInk) }
                    ForEach(model.follows) { artist in RemoteCollectionLink(title:artist.username,path:"users/" + artist.id + "/tracks") }
                }.navigationTitle("Following") } label: { Label("Following",systemImage:"person.2") }
                NavigationLink { TrackCollection(title:"Listening history",items:model.recent) } label: { Label("Listening history",systemImage:"clock") }
                NavigationLink { TrackCollection(title:"Offline",items:model.local) } label: { Label("Offline",systemImage:"arrow.down.circle") }
            }
            Section("On this device") {
                Button("[ import audio ]") { importing = true }
                TrackRows(items:model.local).buttonStyle(.borderless)
            }
        }.listStyle(.plain).navigationTitle("Library").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio],allowsMultipleSelection:true) { result in
            switch result { case .success(let urls): Task { await model.importFiles(urls) }; case .failure(let e): model.error = e.localizedDescription }
        }.refreshable { await model.sync() }
    }
}
struct ListsView: View {
    @EnvironmentObject var model: LibraryModel
    @State private var creating = false, remote = false
    @State private var name = ""
    var body: some View {
        List {
            Section("On this device") {
                Button("[ new playlist ]") { remote = false; name = ""; creating = true }
                ForEach(model.shelf.lists) { list in NavigationLink(list.title) { LocalListView(id:list.id) } }
            }
            if model.auth.connected {
                Section("Your SoundCloud playlists") {
                    Button("[ new private playlist ]") { remote = true; name = ""; creating = true }
                    ForEach(model.sets) { list in NavigationLink(list.title) { CloudListView(list:list) } }
                }
                Section("Liked playlists") {
                    ForEach(model.savedSets.filter { !$0.isAlbum }) { list in RemoteCollectionLink(title:list.title,path:"playlists/" + list.id + "/tracks") }
                }
            }
        }.listStyle(.plain).navigationTitle("Playlists")
        .alert("New playlist",isPresented:$creating) {
            TextField("Title",text:$name)
            Button("Create") {
                let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                if remote { model.report { try await model.cloud.saveSet(title); await model.sync() } }
                else { model.change { $0.lists.append(RecordList(title:title,tracks:[])) } }
            }; Button("Cancel",role:.cancel) {}
        }
    }
}
struct LocalListView: View {
    @EnvironmentObject var model: LibraryModel
    let id: String
    @State private var renaming = false, adding = false
    @State private var name = ""
    private var list: RecordList? { model.shelf.lists.first { $0.id == id } }
    private func edit(_ update: (inout RecordList) -> Void) {
        model.change { if let i = $0.lists.firstIndex(where:{ $0.id == id }) { update(&$0.lists[i]) } }
    }
    var body: some View {
        List {
            if let list {
                let tracks = list.tracks.compactMap(model.find)
                ForEach(tracks) { track in Button(track.title) { model.play(track,tracks) } }
                    .onDelete { offsets in let ids = offsets.map { tracks[$0].id }; edit { $0.tracks.removeAll { ids.contains($0) } } }
                    .onMove { from,to in edit { $0.tracks.move(fromOffsets:from,toOffset:to) } }
                Button("[ add tracks ]") { adding = true }
                Button("[ rename ]") { name = list.title; renaming = true }
            }
        }.listStyle(.plain).navigationTitle(list?.title ?? "Playlist").toolbar { EditButton() }
        .alert("Rename playlist",isPresented:$renaming) {
            TextField("Title",text:$name); Button("Save") { if !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { edit { $0.title = name } } }; Button("Cancel",role:.cancel) {}
        }.sheet(isPresented:$adding) {
            NavigationStack { List(model.local) { track in
                Button { edit { if !$0.tracks.contains(track.id) { $0.tracks.append(track.id) } } } label: {
                    HStack { Text(track.title); Spacer(); if list?.tracks.contains(track.id) == true { Image(systemName:"checkmark") } }
                }
            }.navigationTitle("Add tracks").toolbar { Button("Done") { adding = false } } }
        }
    }
}
struct CloudListView: View {
    @EnvironmentObject var model: LibraryModel
    let list: SCSet
    @State private var rename = false, name = ""
    var body: some View {
        RemoteCollection(title:model.sets.first(where:{ $0.id == list.id })?.title ?? list.title,path:"playlists/" + list.id + "/tracks")
            .toolbar { Button("Rename") { name = list.title; rename = true } }
            .alert("Rename playlist",isPresented:$rename) {
                TextField("Title",text:$name)
                Button("Save") { if !name.isEmpty { model.report { try await model.cloud.saveSet(name,id:list.id); await model.sync() } } }
                Button("Cancel",role:.cancel) {}
            }
    }
}
