import AVFoundation
import MediaPlayer
import Combine
import UIKit

@MainActor final class Transport: ObservableObject {
    @Published private(set) var current: Track?
    @Published private(set) var playing = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var position: Double = 0
    @Published private(set) var quality = ""
    @Published private(set) var levels: [Float] = []
    @Published private(set) var queue: [Track] = []
    @Published var shuffle = false
    @Published var cycle = RepeatMode.off
    enum RepeatMode: String, CaseIterable { case off, all, one }
    @Published var enabled = UserDefaults.standard.bool(forKey: "eqOn") {
        didSet { eq.bypass = !enabled; UserDefaults.standard.set(enabled, forKey:"eqOn") }
    }
    @Published var curve = (UserDefaults.standard.data(forKey:"curve").flatMap { try? JSONDecoder().decode(EQCurve.self,from:$0) }) ?? EQCurve() {
        didSet { curve.apply(to: eq); UserDefaults.standard.set(try? JSONEncoder().encode(curve), forKey:"curve") }
    }
    var resolve: ((Track) async throws -> PlaybackSource)?
    var onPlay: ((Track) -> Void)?
    var onError: ((String) -> Void)?
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode(), eq = AVAudioUnitEQ(numberOfBands:10)
    private let stream = AVPlayer()
    private var file: AVAudioFile?
    private var base: Double = 0
    private var generation = UUID(), segment = UUID()
    private var pending: Task<Void,Never>?
    private var ticker: Task<Void,Never>?
    private var status: NSKeyValueObservation?, rateStatus: NSKeyValueObservation?
    private var subscriptions = Set<AnyCancellable>()
    private var tapped = false, visualize = false, resumeAfterInterruption = false
    private var wantsPlay = false
    private var foreground = true
    func setForeground(_ active: Bool) {
        foreground = active
        if active && wantsPlay { sampleTime(); clock() }
        else { ticker?.cancel() }
    }
    var pcm: Bool { file != nil }

    init() {
        engine.attach(node); engine.attach(eq)
        engine.connect(eq,to:engine.mainMixerNode,format:nil)
        curve.apply(to:eq); eq.bypass = !enabled
        let center = NotificationCenter.default
        center.publisher(for:.AVPlayerItemDidPlayToEndTime).receive(on:RunLoop.main).sink { [weak self] note in
            guard let self, let item = note.object as? AVPlayerItem, item === self.stream.currentItem else { return }
            self.advance(automatic:true)
        }.store(in:&subscriptions)
        center.publisher(for: AVAudioSession.interruptionNotification).receive(on:RunLoop.main).sink { [weak self] note in
            guard let self, let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            if kind == AVAudioSession.InterruptionType.began.rawValue {
                self.resumeAfterInterruption = self.wantsPlay; self.pause()
            } else if self.resumeAfterInterruption {
                self.resumeAfterInterruption = false
                if let raw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt, AVAudioSession.InterruptionOptions(rawValue:raw).contains(.shouldResume) { self.resume() }
            }
        }.store(in:&subscriptions)
        center.publisher(for: AVAudioSession.routeChangeNotification).receive(on:RunLoop.main).sink { [weak self] note in
            if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
        }.store(in:&subscriptions)
        installCommands()
    }
    private func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode:.default)
        try session.setActive(true)
    }
    func start(_ track: Track, in items: [Track]) {
        stop()
        queue = items; current = track; duration = track.seconds
        wantsPlay = true
        let ticket = generation
        pending = Task {
            do {
                guard let source = try await resolve?(track), ticket == generation else { return }
                try activate()
                quality = source.quality
                if source.url.isFileURL {
                    let audio = try AVAudioFile(forReading:source.url)
                    file = audio; duration = Double(audio.length)/audio.processingFormat.sampleRate
                    engine.connect(node,to:eq,format:audio.processingFormat)
                    try engine.start()
                    schedule(0)
                    if wantsPlay { node.play(); playing = true }
                    updateTap()
                } else {
                    let item = AVPlayerItem(url:source.url)
                    stream.replaceCurrentItem(with:item)
                    status = item.observe(\.status, options:[.initial,.new]) { [weak self] item, _ in
                        Task { @MainActor in
                            guard let self, ticket == self.generation else { return }
                            if item.status == .failed {
                                self.onError?(item.error?.localizedDescription ?? "Stream unavailable."); self.stop()
                            } else if item.status == .readyToPlay { self.onPlay?(track) }
                        }
                    }
                    rateStatus = stream.observe(\.timeControlStatus, options:[.initial,.new]) { [weak self] _,_ in
                        Task { @MainActor in
                            guard let self, ticket == self.generation else { return }
                            self.playing = self.stream.timeControlStatus == .playing
                            self.nowPlaying()
                        }
                    }
                    if wantsPlay { stream.play() }
                }
                if file != nil { onPlay?(track) }
                if wantsPlay { clock() }
                nowPlaying()
            } catch {
                guard ticket == generation else { return }
                stop(); onError?(error.localizedDescription)
            }
        }
    }
    func stop() {
        generation = UUID(); segment = UUID()
        pending?.cancel(); ticker?.cancel()
        status = nil; rateStatus = nil; wantsPlay = false
        removeTap(); node.stop(); engine.stop()
        stream.pause(); stream.replaceCurrentItem(with:nil)
        file = nil; current = nil; queue = []; playing = false; position = 0; base = 0; quality = ""; levels = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
    private func schedule(_ time: Double) {
        guard let file else { return }
        segment = UUID()
        let ticket = segment, rate = file.processingFormat.sampleRate
        node.stop()
        let frame = min(file.length-1,AVAudioFramePosition(max(0,time)*rate))
        base = Double(frame)/rate; position = base
        node.scheduleSegment(file, startingFrame:frame, frameCount:AVAudioFrameCount(clamping:file.length-frame), at:nil, completionCallbackType:.dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.segment == ticket else { return }
                self.advance(automatic:true)
            }
        }
    }
    func toggle() { if wantsPlay { pause() } else { resume() } }
    func resume() {
        guard current != nil else { return }
        do {
            try activate(); wantsPlay = true
            if file != nil {
                if !engine.isRunning { try engine.start() }
                node.play(); playing = true
            } else { stream.play() }
            clock(); nowPlaying()
        } catch { pause(); onError?(error.localizedDescription) }
    }
    func pause() {
        sampleTime()
        wantsPlay = false; node.pause(); stream.pause(); playing = false
        engine.pause(); ticker?.cancel(); levels = []; nowPlaying()
    }
    func seek(_ value: Double) {
        let t = min(max(0,value),max(0,duration - 0.02))
        if file != nil { schedule(t); if wantsPlay { node.play() } }
        else { stream.seek(to:CMTime(seconds:t,preferredTimescale:600)) }
        position = t; nowPlaying()
    }
    func advance(automatic: Bool = false) {
        guard let current, let i = queue.firstIndex(where:{ $0.id == current.id }) else { return }
        if automatic && cycle == .one { start(current,in:queue); return }
        if shuffle, let next = queue.filter({ $0.id != current.id }).randomElement() { start(next,in:queue); return }
        if i+1 < queue.count { start(queue[i+1],in:queue) }
        else if cycle == .all || !automatic { start(queue[0],in:queue) }
        else { pause(); seek(0) }
    }
    func previous() {
        guard let current, let i = queue.firstIndex(where:{ $0.id == current.id }) else { return }
        if position > 3 || i == 0 { seek(0) } else { start(queue[i-1],in:queue) }
    }
    private func sampleTime() {
        if let file, let render = node.lastRenderTime, let time = node.playerTime(forNodeTime:render) {
            position = min(duration,base+Double(time.sampleTime)/file.processingFormat.sampleRate)
        } else if let item = stream.currentItem {
            if item.duration.seconds.isFinite { duration = item.duration.seconds }
            if item.currentTime().seconds.isFinite { position = item.currentTime().seconds }
        }
    }
    private func clock() {
        ticker?.cancel()
        guard foreground else { return }
        ticker = Task {
            while !Task.isCancelled {
                sampleTime()
                try? await Task.sleep(for:.milliseconds(500))
            }
        }
    }
    func displaySpectrum(_ visible: Bool) { visualize = visible; updateTap() }
    private func removeTap() {
        if tapped { engine.mainMixerNode.removeTap(onBus:0); tapped = false }
    }
    private func updateTap() {
        removeTap(); levels = []
        guard visualize, file != nil else { return }
        let analyzer = SpectrumAnalyzer(), ticket = generation
        var last: CFTimeInterval = 0
        engine.mainMixerNode.installTap(onBus:0,bufferSize:2048,format:nil) { [weak self] buffer,_ in
            let now = CACurrentMediaTime()
            guard now-last > 0.09 else { return }; last = now
            guard let bins = analyzer.read(buffer) else { return }
            Task { @MainActor in
                guard let self, self.generation == ticket, self.visualize, self.playing else { return }
                self.levels = bins
            }
        }
        tapped = true
    }
    private func nowPlaying() {
        guard let current else { return }
        var info: [String:Any] = [MPMediaItemPropertyTitle:current.title,MPMediaItemPropertyArtist:current.artist,
          MPMediaItemPropertyPlaybackDuration:duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:position,
          MPNowPlayingInfoPropertyPlaybackRate:playing ? 1.0 : 0.0]
        if current.origin == .bundled, let name = current.artwork, let image = UIImage(named:name) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize:image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func installCommands() {
        let c = MPRemoteCommandCenter.shared()
        let actions: [(MPRemoteCommand, @MainActor () -> Void)] = [
            (c.playCommand,{ [weak self] in self?.resume() }), (c.pauseCommand,{ [weak self] in self?.pause() }),
            (c.nextTrackCommand,{ [weak self] in self?.advance() }), (c.previousTrackCommand,{ [weak self] in self?.previous() }),
            (c.togglePlayPauseCommand,{ [weak self] in self?.toggle() })]
        for (command,action) in actions {
            command.isEnabled = true
            command.addTarget { _ in Task { @MainActor in action() }; return .success }
        }
        c.changePlaybackPositionCommand.isEnabled = true
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(event.positionTime) }; return .success
        }
    }
}
