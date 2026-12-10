import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var model: LibraryModel
    @ObservedObject var auth: Session
    @State private var busy = false, cleared = false
    @AppStorage("artMode") private var art = ArtMode.monochrome.rawValue
    @AppStorage("intensity") private var intensity = 1.0
    @AppStorage("glyph") private var glyph = 7.0
    @AppStorage("textScale") private var scale = 1.0
    @AppStorage("motion") private var motion = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("economical") private var economical = false
    var body: some View {
        Form {
            Section("SoundCloud") {
                if auth.connected {
                    Button(model.syncing ? "Syncing…":"[ sync library ]") { Task { await model.sync() } }.disabled(model.syncing)
                    Button("[ disconnect ]") { model.disconnect() }
                } else if auth.configured {
                    Button(busy ? "Connecting…":"[ connect SoundCloud ]") {
                        busy = true
                        model.report { defer { busy = false }; try await auth.login(); await model.sync() }
                    }.disabled(busy)
                } else {
                    Text("Local library active").font(.headline)
                    Text("SoundCloud requires a registered client and token broker in this build.").font(.caption).foregroundStyle(Color.secondaryInk)
                }
            }
            Section("Artwork") {
                Picker("Mode",selection:$art) { ForEach(ArtMode.allCases,id:\.self) { Text($0.rawValue).tag($0.rawValue) } }
                if art == ArtMode.ascii.rawValue {
                    LabeledContent("Intensity") { Slider(value:$intensity,in:0.5...2,step:0.1).accessibilityLabel("Intensity") }
                    Stepper("Glyph size  \(Int(glyph)) pt",value:$glyph,in:4...14)
                }
            }
            Section("Interface") {
                Picker("Text size",selection:$scale) { Text("Compact").tag(0.9); Text("Standard").tag(1.0); Text("Large").tag(1.2) }
                Toggle("Haptics",isOn:$haptics); Toggle("Animations",isOn:$motion)
            }
            Section("Audio") {
                Picker("Stream quality",selection:$economical) { Text("Best available").tag(false); Text("Data saver").tag(true) }
                NavigationLink("Equalizer") { EqualizerView(player:model.player) }
            }
            Section("Storage") {
                Button(cleared ? "Cache cleared":"[ clear cache ]") { Task { await Cover.clearCache(); model.cloud.clear(); cleared = true } }
            }
        }.navigationTitle("Profile").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).background(.black)
    }
}
