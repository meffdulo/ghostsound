import SwiftUI

@main struct GhostSoundApp: App {
    @StateObject private var model = LibraryModel()
    var body: some Scene { WindowGroup { RootView().environmentObject(model).preferredColorScheme(.dark) } }
}
enum Destination: String, CaseIterable {
    case home = "Home", search = "Search", library = "Library", profile = "Profile"
    var symbol: String {
        switch self { case .home: return "house"; case .search: return "magnifyingglass"; case .library: return "books.vertical"; case .profile: return "person.crop.circle" }
    }
}
struct RootView: View {
    @EnvironmentObject private var model: LibraryModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("motion") private var motion = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("textScale") private var scale = 1.0
    @Environment(\.dynamicTypeSize) private var systemSize
    @State private var tab = Destination.home
    var body: some View {
        VStack(spacing:0) {
            TabView(selection:$tab) {
                NavigationStack { HomeView() }.tag(Destination.home).toolbar(.hidden,for:.tabBar)
                NavigationStack { SearchView() }.tag(Destination.search).toolbar(.hidden,for:.tabBar)
                NavigationStack { LibraryView() }.tag(Destination.library).toolbar(.hidden,for:.tabBar)
                NavigationStack { ProfileView(auth:model.auth) }.tag(Destination.profile).toolbar(.hidden,for:.tabBar)
            }
            MiniPlayer(player:model.player)
            Rule()
            HStack(spacing:0) {
                ForEach(Destination.allCases,id:\.self) { item in
                    Button { tab = item } label: {
                        VStack(spacing:5) {
                            Image(systemName:item.symbol).font(.system(size:16))
                            Text(item.rawValue).font(.system(.caption2,design:.monospaced))
                        }.frame(maxWidth:.infinity,minHeight:52).contentShape(Rectangle())
                    }.foregroundStyle(item == tab ? .white : Color.secondaryInk)
                    .accessibilityAddTraits(item == tab ? .isSelected : [])
                }
            }
        }.font(.system(.body,design:.monospaced)).tint(.white).foregroundStyle(.white).background(.black)
        .dynamicTypeSize(systemSize.isAccessibilitySize ? systemSize : (scale < 1 && systemSize == .large ? .medium : max(systemSize, scale > 1 ? .xLarge : systemSize)))
        .transaction { if reduceMotion || !motion { $0.disablesAnimations = true; $0.animation = nil } }
        .sensoryFeedback(.selection,trigger:tab) { _,_ in haptics }
        .sheet(isPresented:$model.fullPlayer) { PlayerView(player:model.player).presentationDragIndicator(.visible) }
        .alert("GHOSTSOUND",isPresented:Binding(get:{ model.error != nil && !model.fullPlayer },set:{ if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .onChange(of:scenePhase) { _,phase in model.player.setForeground(phase == .active) }
        .task { await model.sync() }
    }
}
struct MiniPlayer: View {
    @EnvironmentObject var model: LibraryModel
    @ObservedObject var player: Transport
    var body: some View {
        VStack(spacing:0) {
            GeometryReader { geo in
                ZStack(alignment:.leading) {
                    Color.rule
                    Rectangle().fill(.white).frame(width:geo.size.width*min(1,max(0,player.position/max(1,player.duration))))
                }
            }.frame(height:1)
            HStack(spacing:12) {
                Button {
                    if player.current == nil, let first = model.recommendations.first { model.play(first,model.recommendations) }
                    model.fullPlayer = true
                } label: {
                    HStack(spacing:12) {
                        if let current = player.current { Cover(track:current,compact:true).frame(width:38,height:38) }
                        else { Image("WaveMark").resizable().scaledToFit().frame(width:38,height:38) }
                        VStack(alignment:.leading,spacing:4) {
                            Text(player.current?.title ?? "Ready to listen").font(.system(.subheadline,design:.monospaced)).lineLimit(1)
                            Text(player.current?.artist ?? "Choose a track").font(.system(.caption2,design:.monospaced)).foregroundStyle(Color.secondaryInk)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }
                Button {
                    if player.current == nil, let first = model.recommendations.first { model.play(first,model.recommendations) } else { player.toggle() }
                } label: { Image(systemName:player.playing ? "pause.fill":"play.fill").frame(width:44,height:44) }.accessibilityLabel(player.playing ? "Pause":"Play")
                Button { player.advance() } label: { Image(systemName:"forward.end.fill").frame(width:36,height:44) }.disabled(player.current == nil).accessibilityLabel("Next")
            }.padding(.horizontal,18).padding(.vertical,6)
        }.background(Color.surface).simultaneousGesture(DragGesture(minimumDistance:18).onEnded { v in if v.translation.height < -20 && player.current != nil { model.fullPlayer = true } })
    }
}
