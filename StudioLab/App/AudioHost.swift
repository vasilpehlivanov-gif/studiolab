import AVFoundation
import UIKit

/// AVAudioSession and AVAudioEngine. Publishes what iOS actually granted, not what was asked for.
final class AudioHost: ObservableObject {
    static let shared = AudioHost()
    struct Info: Equatable { var rate = 0.0, buffer = 0.0, inLat = 0.0, outLat = 0.0; var input = "None", output = "Speaker"; var inCh = 0, outCh = 0; var bluetooth = false, speaker = true, mic = false
        var monitorMs: Double { (inLat + outLat + buffer * 2) * 1000 } }
    @Published private(set) var info = Info()
    @Published var notice: String?
    @Published private(set) var running = false
    var onInterrupt: (() -> Void)?
    private var engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private var sink: AVAudioSinkNode?
    private(set) var core: Core?
    private var wantsMic = false
    private var obs: [NSObjectProtocol] = []
    private let session = AVAudioSession.sharedInstance()

    private init() {
        let c = NotificationCenter.default
        obs.append(c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            if v == AVAudioSession.InterruptionType.began.rawValue { self.running = false; self.onInterrupt?(); self.notice = "Audio paused. Something else on your iPhone needed it. Your take is saved." } else { self.restart() } })
        obs.append(c.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let self else { return }; let v = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if v == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self.onInterrupt?(); self.notice = "Your headphones or interface disconnected, so playback stopped." }; self.read() })
        obs.append(c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.engine = AVAudioEngine(); self?.source = nil; self?.sink = nil; self?.onInterrupt?(); self?.restart() })
        obs.append(c.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in guard let self, (n.object as? AVAudioEngine) === self.engine, self.core != nil else { return }; self.restart() })
    }
    static func askMic(_ f: @escaping (Bool) -> Void) { AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { f(ok) } } }
    static var micAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }

    func start(_ c: Core, mic: Bool) throws {
        stop(); core = c; wantsMic = mic && Self.micAllowed
        let low = UserDefaults.standard.object(forKey: "lowLatency") as? Bool ?? true
        do {
            if wantsMic { try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP]) } else { try session.setCategory(.playback, mode: .default) }
            try session.setPreferredSampleRate(c.rate); try session.setPreferredIOBufferDuration(wantsMic && low ? 0.0029 : 0.0107); try session.setActive(true)
        } catch { throw StudioError.audio("iOS wouldn't start audio. Close other audio apps and try again.") }
        guard let f = AVAudioFormat(standardFormatWithSampleRate: c.rate, channels: 2) else { return }
        let h = c.h
        let s = AVAudioSourceNode(format: f) { _, _, n, abl in let b = UnsafeMutableAudioBufferListPointer(abl); guard b.count >= 2, let l = b[0].mData?.assumingMemoryBound(to: Float.self), let r = b[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }; sl_render(h, l, r, Int32(n)); return noErr }
        engine.attach(s); engine.connect(s, to: engine.mainMixerNode, format: f); source = s
        if wantsMic {
            let inF = engine.inputNode.inputFormat(forBus: 0)
            if inF.sampleRate > 0 && inF.channelCount > 0 { let r = inF.sampleRate
                let k = AVAudioSinkNode { _, n, abl in let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: abl)); guard b.count > 0, let l = b[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }; let q = b.count > 1 ? b[1].mData?.assumingMemoryBound(to: Float.self) : nil; sl_push_input(h, l, q, Int32(n), r); return noErr }
                engine.attach(k); engine.connect(engine.inputNode, to: k, format: inF); sink = k }
        }
        engine.prepare(); do { try engine.start() } catch { throw StudioError.audio("The audio engine couldn't start (\((error as NSError).code)). Unplug and reconnect your interface, then try again.") }
        running = true; read()
    }
    func stop() { engine.stop(); if let s = source { engine.detach(s) }; if let k = sink { engine.detach(k) }; source = nil; sink = nil; running = false }
    func close() { stop(); core = nil; try? session.setActive(false, options: .notifyOthersOnDeactivation) }
    func restart() { guard let c = core else { return }; do { try start(c, mic: wantsMic) } catch { notice = error.localizedDescription } }
    func ensure() { if core != nil && !engine.isRunning { restart() } }
    var hasMic: Bool { sink != nil }
    func read() {
        let r = session.currentRoute, o = r.outputs.first, i = r.inputs.first
        info = Info(rate: session.sampleRate, buffer: session.ioBufferDuration, inLat: session.inputLatency, outLat: session.outputLatency, input: i?.portName ?? "None", output: o?.portName ?? "None", inCh: session.inputNumberOfChannels, outCh: session.outputNumberOfChannels, bluetooth: r.outputs.contains { [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) }, speaker: o == nil || o!.portType == .builtInSpeaker || o!.portType == .builtInReceiver, mic: sink != nil)
    }
    var inputs: [AVAudioSessionPortDescription] { session.availableInputs ?? [] }
    func choose(_ p: AVAudioSessionPortDescription) { try? session.setPreferredInput(p); restart() }
    /// Frames between a sound leaving the app and its recording coming back.
    func compensation(_ rate: Double) -> Int64 { Int64((session.inputLatency + session.outputLatency + session.ioBufferDuration) * rate) + Int64(UserDefaults.standard.double(forKey: "recordOffsetMs") / 1000 * rate) }
}

/// Drains captured audio from the core and writes it to disk on its own queue.
final class Recorder {
    private let q = DispatchQueue(label: "studiolab.recorder", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var w: WavWriter?
    private let h: OpaquePointer
    private var buf = [Float](repeating: 0, count: 65536)
    private var n = 0, err: Error?
    private(set) var peaks: [Float] = []
    private var acc: (Float, Float, Int) = (0, 0, 0)
    private let lock = NSLock()
    let stereo: Bool
    init(core: Core, url: URL, stereo: Bool) throws { h = core.h; self.stereo = stereo; w = try WavWriter(url, channels: stereo ? 2 : 1, rate: core.rate) }
    func begin() { let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now(), repeating: .milliseconds(30)); t.setEventHandler { [weak self] in self?.drain() }; t.resume(); timer = t }
    var livePeaks: [Float] { lock.lock(); defer { lock.unlock() }; return peaks }
    private func drain() {
        while true {
            let g = Int(sl_take_read(h, &buf, 32768)); if g == 0 { break }
            var add: [Float] = []
            for i in 0..<g { let v = buf[i * 2]; acc.0 = min(acc.0, v); acc.1 = max(acc.1, v); acc.2 += 1; if acc.2 == MediaFile.bucket { add.append(acc.0); add.append(acc.1); acc = (0, 0, 0) } }
            lock.lock(); peaks += add; lock.unlock()
            if !stereo { for i in 0..<g { buf[i] = buf[i * 2] } }
            do { try buf.withUnsafeBufferPointer { try w?.write($0.baseAddress!, frames: g) } } catch { err = error }
        }
        n += 1; if n % 30 == 0 { try? w?.refresh() }
    }
    func finish(_ done: @escaping (Int64, Error?) -> Void) { q.asyncAfter(deadline: .now() + 0.06) { self.timer?.cancel(); self.drain(); let f = self.w?.frames ?? 0; do { try self.w?.close() } catch { self.err = self.err ?? error }; self.w = nil; DispatchQueue.main.async { done(f, self.err) } } }
}
