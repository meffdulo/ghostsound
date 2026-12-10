import SwiftUI

struct TrackRows: View {
    @EnvironmentObject var model: LibraryModel
    let items: [Track]
    var queue: [Track]? = nil
    var body: some View {
        ForEach(items) { track in
            HStack(spacing:12) {
                Button { model.play(track,queue ?? items) } label: {
                    HStack(spacing:12) {
                        Cover(track:track,compact:true).frame(width:44,height:44)
                        VStack(alignment:.leading,spacing:5) {
                            Text(track.title).font(.system(.subheadline,design:.monospaced).weight(.medium)).lineLimit(1)
                            Text(track.artist).font(.system(.caption,design:.monospaced)).foregroundStyle(Color.secondaryInk).lineLimit(1)
                        }
                        Spacer(minLength:0)
                        Text(track.seconds.clock).monospacedDigit().font(.caption2).foregroundStyle(Color.secondaryInk)
                    }.contentShape(Rectangle())
                }
                TrackMenu(track:track)
            }.padding(.vertical,6)
            Rule()
        }
    }
}
struct TrackMenu: View {
    @EnvironmentObject var model: LibraryModel
    let track: Track
    var body: some View {
        Menu {
            Button(model.favorites.contains(where:{ $0.id == track.id }) ? "Unlike":"Like") { Task { await model.toggleLike(track) } }
            if track.origin != .soundCloud {
                Menu("Add to playlist") {
                    Button("Create playlist with track") { model.change { $0.lists.append(RecordList(title:track.title,tracks:[track.id])) } }
                    ForEach(model.shelf.lists) { list in
                        Button(list.title) { model.change { state in
                            if let i = state.lists.firstIndex(where:{ $0.id == list.id }), !state.lists[i].tracks.contains(track.id) { state.lists[i].tracks.append(track.id) }
                        } }
                    }
                }
            } else {
                Menu("Add to SoundCloud playlist") {
                    Button("Create private playlist") { model.report { try await model.cloud.saveSet(track.title,trackIDs:[track.id]); await model.sync() } }
                    ForEach(model.sets) { list in Button(list.title) {
                        model.report {
                            let old = try await model.cloud.tracks("playlists/" + list.id + "/tracks")
                            if !old.contains(where:{ $0.id == track.id }) { try await model.cloud.saveSet(list.title,id:list.id,trackIDs:old.map(\.id)+[track.id]) }
                        }
                    } }
                }
            }
            if let url = track.permalink { Link("Open in SoundCloud",destination:url) }
            if track.downloads != nil {
                Button("Download original") { model.report { let copy = try await model.cloud.download(track); model.change { $0.imports.append(copy) } } }
            }
        } label: { Image(systemName:"ellipsis").frame(width:32,height:44) }.accessibilityLabel("Track menu, " + track.title)
    }
}
struct TrackCollection: View {
    let title: String, items: [Track]
    var body: some View { ScrollView { LazyVStack(alignment:.leading,spacing:0) { TrackRows(items:items) }.padding(20) }.navigationTitle(title).navigationBarTitleDisplayMode(.inline) }
}
struct Rail: View {
    let title: String, items: [Track]
    var body: some View {
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:0) {
                HStack { Text(title).font(.system(.headline,design:.monospaced)); Spacer()
                    NavigationLink { TrackCollection(title:title,items:items) } label: { Text("[ see all ]").font(.caption) }
                }.padding(.vertical,10)
                TrackRows(items:Array(items.prefix(3)),queue:items)
            }
        }
    }
}
struct HomeView: View {
    @EnvironmentObject var model: LibraryModel
    @State private var feature = 0
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:25) {
                HStack(spacing:10) {
                    Image("WaveMark").resizable().scaledToFit().frame(width:35,height:29)
                    Text("GHOSTSOUND").font(.system(.title3,design:.monospaced).weight(.bold)).tracking(1.6)
                    Spacer()
                    NavigationLink { ProfileView(auth:model.auth) } label: { Image(systemName:"slider.horizontal.3").frame(width:40,height:40) }.accessibilityLabel("Settings")
                }
                let picks = model.recommendations
                if !picks.isEmpty {
                    let i = min(feature,picks.count-1), track = picks[i]
                    VStack(alignment:.leading,spacing:13) {
                        HStack { Caption(model.recent.isEmpty && model.favorites.isEmpty ? "On rotation":"Selected for you"); Spacer()
                            Button { feature = (i+1) % picks.count } label: { Text(String(format:"%02d / %02d  →",i+1,picks.count)).font(.caption) }.accessibilityLabel("Next recommendation")
                        }
                        Button { model.play(track,picks); model.fullPlayer = true } label: {
                            Cover(track:track).aspectRatio(1.92,contentMode:.fit)
                        }.accessibilityLabel("Play " + track.title)
                        HStack(alignment:.center) {
                            VStack(alignment:.leading,spacing:5) {
                                Text(track.title).font(.system(.title,design:.monospaced).weight(.semibold)).tracking(-1.3).lineLimit(2)
                                Text(track.artist + "  /  " + track.genre).font(.caption).foregroundStyle(Color.secondaryInk)
                            }
                            Spacer(); Bracket("play") { model.play(track,picks) }
                        }
                    }
                }
                Rule()
                Rail(title:"Recently played",items:model.recent)
                Rail(title:"Library rotation",items:model.local)
                Rail(title:"Liked tracks",items:model.favorites)
                Rail(title:model.auth.connected ? "Popular in your feed":"Most played",items:model.popular)
                VStack(alignment:.leading,spacing:12) {
                    Caption("Browse genres")
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack { ForEach(Array(Set(model.local.map(\.genre))).sorted(),id:\.self) { genre in
                            NavigationLink { TrackCollection(title:genre,items:model.local.filter { $0.genre == genre }) } label: {
                                Text(genre).font(.caption).padding(10).background(Color.surface)
                            }
                        } }
                    }
                }
                NavigationLink { ListsView() } label: { HStack { Text("Playlists"); Spacer(); Image(systemName:"arrow.up.right") } }
            }.padding(.horizontal,20).padding(.top,8).padding(.bottom,26)
        }.background(.black).toolbar(.hidden,for:.navigationBar)
    }
}
