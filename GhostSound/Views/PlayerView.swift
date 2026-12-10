import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var model: LibraryModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    @Environment(\.accessibilityReduceMotion) var reduced
    @AppStorage("motion") var motion = true
    @AppStorage("haptics") var haptics = true
    @ObservedObject var player: Transport
    @State private var draft: Double?
    @State private var childShown = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    HStack { Button { dismiss() } label: { Image(systemName:"chevron.down").frame(width:44,height:44) }.accessibilityLabel("Close player")
                        Spacer(); Caption("Now playing"); Spacer()
                        if let track = player.current { TrackMenu(track:track) }
                    }
                    if let track = player.current {
                        Cover(track:track).aspectRatio(1,contentMode:.fit)
                        HStack(alignment:.top) {
                            VStack(alignment:.leading,spacing:6) {
                                Text(track.title).font(.system(.title2,design:.monospaced).weight(.bold))
                                Text(track.artist).font(.subheadline).foregroundStyle(Color.secondaryInk)
                            }
                            Spacer()
                            Button { Task { await model.toggleLike(track) } } label: {
                                Image(systemName:model.favorites.contains(where:{ $0.id == track.id }) ? "heart.fill":"heart").frame(width:44,height:44)
                            }.accessibilityLabel("Like track")
                        }
                        HStack { Caption(player.quality); Spacer()
                            if let url = track.permalink { Link(destination:url) { Image("SoundCloud").resizable().scaledToFit().frame(width:57,height:22) }.accessibilityLabel("Open in SoundCloud") }
                        }
                        if player.pcm && !reduced && motion {
                            Canvas { context,size in
                                let count = 32, w = size.width/CGFloat(count)
                                for i in 0..<count {
                                    let h = max(1,CGFloat(player.levels.indices.contains(i) ? player.levels[i] : 0)*size.height)
                                    context.fill(Path(CGRect(x:CGFloat(i)*w,y:(size.height-h)/2,width:max(1,w-3),height:h)),with:.color(.white))
                                }
                            }.frame(height:29).accessibilityLabel("Live audio spectrum")
                        }
                        VStack(spacing:2) {
                            Slider(value:Binding(get:{ draft ?? min(player.position,max(0.01,player.duration)) },set:{ draft = $0 }),
                                   in:0...max(0.01,player.duration),onEditingChanged:{ editing in
                                if !editing, let draft { player.seek(draft); self.draft = nil }
                            }).accessibilityLabel("Playback position")
                            HStack { Text((draft ?? player.position).clock); Spacer(); Text("−" + (player.duration-(draft ?? player.position)).clock) }.font(.caption).foregroundStyle(Color.secondaryInk)
                        }
                        HStack {
                            Button { player.shuffle.toggle() } label: { Image(systemName:"shuffle").foregroundStyle(player.shuffle ? .white:Color.secondaryInk) }.accessibilityLabel("Shuffle").accessibilityValue(player.shuffle ? "On":"Off")
                            Spacer(); Button { player.previous() } label: { Image(systemName:"backward.end.fill") }.accessibilityLabel("Previous")
                            Spacer(); Button { player.toggle() } label: { Image(systemName:player.playing ? "pause.fill":"play.fill").font(.title).foregroundStyle(.black).frame(width:62,height:62).background(.white,in:Circle()) }.accessibilityLabel(player.playing ? "Pause":"Play")
                            Spacer(); Button { player.advance() } label: { Image(systemName:"forward.end.fill") }.accessibilityLabel("Next")
                            Spacer(); Button {
                                switch player.cycle { case .off: player.cycle = .all; case .all: player.cycle = .one; case .one: player.cycle = .off }
                            } label: { Image(systemName:player.cycle == .one ? "repeat.1":"repeat").foregroundStyle(player.cycle == .off ? Color.secondaryInk:.white) }.accessibilityLabel("Repeat").accessibilityValue(player.cycle.rawValue)
                        }.buttonStyle(.plain)
                        Rule()
                        HStack {
                            NavigationLink("[ queue ]") { TrackCollection(title:"Play queue",items:player.queue) }
                            Spacer(); NavigationLink("[ equalizer ]") { EqualizerView(player:player) }
                        }.font(.caption)
                    } else { Text("Select a track to begin.") }
                }.padding(.horizontal,24).padding(.bottom,24)
            }.background(.black).toolbar(.hidden,for:.navigationBar)
            .onAppear { childShown = false; update() }.onDisappear { childShown = true; update() }
        }.font(.system(.body,design:.monospaced)).tint(.white).presentationBackground(.black)
        .onChange(of:phase) { _,_ in update() }.onChange(of:motion) { _,_ in update() }.onChange(of:reduced) { _,_ in update() }
        .onDisappear { player.displaySpectrum(false) }
        .sensoryFeedback(.selection,trigger:player.shuffle) { _,_ in haptics }
        .alert("GHOSTSOUND",isPresented:Binding(get:{ model.error != nil },set:{ if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
    private func update() { player.displaySpectrum(!childShown && phase == .active && motion && !reduced) }
}

struct EqualizerView: View {
    @ObservedObject var player: Transport
    @AppStorage("customCurves") private var stored = Data()
    @State private var saving = false
    @State private var name = ""
    var custom: [String:EQCurve] { (try? JSONDecoder().decode([String:EQCurve].self,from:stored)) ?? [:] }
    private var restricted: Bool { player.current?.origin == .soundCloud }
    var body: some View {
        Form {
            if restricted { Text("Equalization is available for files on this device. SoundCloud streams use system playback.").font(.callout) }
            Section {
                Toggle("Processing",isOn:$player.enabled)
                Menu("Presets") {
                    ForEach(EQCurve.names,id:\.self) { preset in Button(preset) { player.curve = EQCurve.preset(preset) } }
                    ForEach(custom.keys.sorted(),id:\.self) { name in Button(name) { if let saved = custom[name] { player.curve = saved } } }
                }
                gain("Preamp",$player.curve.preamp,range:-24...12)
            }.disabled(restricted)
            Section("Frequency / gain") {
                ForEach(0..<10,id:\.self) { i in
                    gain(EQCurve.frequencies[i] >= 1000 ? String(Int(EQCurve.frequencies[i]/1000))+"k" : String(Int(EQCurve.frequencies[i])),
                         Binding(get:{ player.curve.gains[i] },set:{ player.curve.gains[i] = $0 }),range:-12...12)
                }
                Button("[ save preset ]") { name = ""; saving = true }
            }.disabled(restricted)
        }.scrollContentBackground(.hidden).background(.black).navigationTitle("Equalizer").navigationBarTitleDisplayMode(.inline)
        .alert("Save preset",isPresented:$saving) {
            TextField("Preset name",text:$name)
            Button("Save") {
                let key = name.trimmingCharacters(in:.whitespacesAndNewlines)
                if !key.isEmpty { var presets = custom; presets[key] = player.curve; if let data = try? JSONEncoder().encode(presets) { stored = data } }
            }; Button("Cancel",role:.cancel) {}
        }
    }
    private func gain(_ title: String, _ binding: Binding<Float>, range: ClosedRange<Float>) -> some View {
        HStack { Text(title).frame(width:52,alignment:.leading); Slider(value:binding,in:range,step:0.5).accessibilityLabel(title)
            Text(String(format:"%+.1f",binding.wrappedValue)).frame(width:44,alignment:.trailing)
        }.font(.system(.caption,design:.monospaced))
    }
}
