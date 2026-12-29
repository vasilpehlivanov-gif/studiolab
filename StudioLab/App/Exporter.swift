import AVFoundation

struct ExportSettings: Equatable {
    enum Kind: String, CaseIterable, Identifiable { case wav = "WAV", aiff = "AIFF", flac = "FLAC", alac = "Apple Lossless", m4a = "M4A (AAC)"; var id: String { rawValue }
        var ext: String { switch self { case .wav: return "wav"; case .aiff: return "aif"; case .flac: return "flac"; default: return "m4a" } } }
    var kind = Kind.wav, depth = WavWriter.Format.i24, rate = 48000.0, stems = false, range = false, tail = 3.0, normalize = false, dither = true, aac = 256
    var name = ""
    func bytes(_ s: Double) -> Double { switch kind { case .wav, .aiff: return s * rate * 2 * Double(depth.bytes); case .flac, .alac: return s * rate * 2 * Double(depth.bytes) * 0.6; case .m4a: return s * Double(aac) * 125 } }
}
struct ExportResult: Identifiable { let id = UUID(); var url: URL; var name: String; var seconds: Double; var lufs, short, peak, truePeak: Float; var size: Int64 }

/// Renders with a second copy of the audio core, faster than real time, while the open project stays as it is.
final class Exporter: ObservableObject {
    @Published var progress = 0.0
    @Published var label = ""
    @Published var results: [ExportResult] = []
    @Published var error: String?
    @Published var busy = false
    private var stopFlag = false
    func cancel() { stopFlag = true }

    func run(_ p: Project, media: MediaStore, _ s: ExportSettings) {
        busy = true; stopFlag = false; error = nil; results = []; progress = 0
        DispatchQueue.global(qos: .userInitiated).async {
            var jobs: [(String, Set<Int>?)] = [(s.name, nil)]
            if s.stems { jobs = p.tracks.filter { $0.isSource && !$0.clips.isEmpty && !$0.mute }.map { ("\(s.name) - \($0.name)", [$0.id]) } }
            var made: [ExportResult] = []
            do {
                if jobs.isEmpty { throw StudioError.project("There's nothing on the timeline to export yet.") }
                let free = (try? Files.exports.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? Int64.max
                let need = Int64((p.seconds + s.tail) * p.sampleRate * 8 * 1.2) + Int64(s.bytes(p.seconds) * Double(jobs.count)); if free < need { throw StudioError.file("This export needs about \(ByteCountFormatter.string(fromByteCount: need, countStyle: .file)) of free space.") }
                for (k, j) in jobs.enumerated() {
                    let r = try self.one(p, media, s, name: j.0, only: j.1) { v, t in DispatchQueue.main.async { self.progress = (Double(k) + v) / Double(jobs.count); self.label = jobs.count > 1 ? "\(t) \(k + 1) of \(jobs.count)" : t } }; made.append(r) }
                DispatchQueue.main.async { self.results = made; self.progress = 1; self.busy = false }
            } catch { made.forEach { try? FileManager.default.removeItem(at: $0.url) }; DispatchQueue.main.async { self.busy = false; if case StudioError.cancelled = error {} else { self.error = error.localizedDescription } } }
        }
    }
    private func one(_ p: Project, _ store: MediaStore, _ s: ExportSettings, name: String, only: Set<Int>?, _ tell: (Double, String) -> Void) throws -> ExportResult {
        let core = Core(rate: p.sampleRate); var q = p; q.loopOn = false; if s.stems { q.master.inserts = [] }
        Compiler.build(q, core: core, media: store, .init(only: only, soloFree: s.stems))
        let from = s.range ? p.loopStart : 0, to = s.range ? p.loopEnd : p.endBeat, body = Int64((to - from) * p.spb), total = body + Int64(s.tail * p.sampleRate); guard body > 0 else { throw StudioError.project("The part you chose is empty.") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav"); defer { try? FileManager.default.removeItem(at: tmp) }
        let w = try WavWriter(tmp, channels: 2, rate: p.sampleRate); let B = 512; var l = [Float](repeating: 0, count: B), r = l, x = [Float](repeating: 0, count: B * 2)
        var skip = Int64(sl_latency(core.h)), left = total; sl_play(core.h, from, 0, false); var quiet = 0
        while left > 0 {
            if stopFlag { throw StudioError.cancelled }
            sl_render(core.h, &l, &r, Int32(B)); let a = Int(min(Int64(B), skip)); skip -= Int64(a); let n = min(B - a, Int(left)); if n <= 0 { continue }
            var pk: Float = 0; for i in 0..<n { x[i * 2] = l[a + i]; x[i * 2 + 1] = r[a + i]; pk = max(pk, abs(l[a + i]), abs(r[a + i])) }
            try x.withUnsafeBufferPointer { try w.write($0.baseAddress!, frames: n) }; left -= Int64(n)
            if total - left > body { quiet = pk < 1e-5 ? quiet + n : 0; if !s.stems && quiet > Int(p.sampleRate * 0.4) { break } }
            tell(0.8 * Double(total - left) / Double(total), "Rendering")
        }
        try w.close(); tell(0.82, "Measuring"); let f = try MediaFile(id: 0, url: tmp); var m = [Float](repeating: 0, count: 5); sl_loudness(f.data, f.frames, 2, f.rate, &m)
        var g: Float = 1; if s.normalize { g = powf(10, (-1 - m[3]) / 20); for i in 0..<5 where m[i] > -119 { m[i] += 20 * log10f(g) } }
        tell(0.88, "Writing \(s.kind.rawValue)"); let out = Files.free(Files.exports.appendingPathComponent(Files.safe(name)).appendingPathExtension(s.kind.ext)); try write(f, out, s, g)
        guard let c = try? AVAudioFile(forReading: out), c.length > 0 else { try? FileManager.default.removeItem(at: out); throw StudioError.file("The exported file didn't pass its check, so it was removed. Try again.") }
        let size = Int64((try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0); return ExportResult(url: out, name: out.lastPathComponent, seconds: Double(c.length) / c.fileFormat.sampleRate, lufs: m[0], short: m[1], peak: m[4], truePeak: m[3], size: size)
    }
    private func write(_ f: MediaFile, _ out: URL, _ s: ExportSettings, _ g: Float) throws {
        guard let inF = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: f.rate, channels: 2, interleaved: true), let oF = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: s.rate, channels: 2, interleaved: true), let cv = AVAudioConverter(from: inF, to: oF), let ib = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: 8192), let ob = AVAudioPCMBuffer(pcmFormat: oF, frameCapacity: 32768) else { throw StudioError.audio("That sample rate isn't available.") }
        cv.sampleRateConverterQuality = AVAudioQuality.max.rawValue; cv.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        let wav = s.kind == .wav ? try WavWriter(out, channels: 2, rate: s.rate, format: s.depth) : nil; wav?.dither = s.dither; var af: AVAudioFile?
        if wav == nil {
            var d: [String: Any] = [AVSampleRateKey: s.rate, AVNumberOfChannelsKey: 2]
            switch s.kind { case .aiff: d[AVFormatIDKey] = kAudioFormatLinearPCM; d[AVLinearPCMBitDepthKey] = s.depth == .i16 ? 16 : 24; d[AVLinearPCMIsBigEndianKey] = true; d[AVLinearPCMIsFloatKey] = false
            case .flac: d[AVFormatIDKey] = kAudioFormatFLAC; d[AVLinearPCMBitDepthKey] = s.depth == .i16 ? 16 : 24
            case .alac: d[AVFormatIDKey] = kAudioFormatAppleLossless; d[AVEncoderBitDepthHintKey] = s.depth == .i16 ? 16 : 24
            default: d[AVFormatIDKey] = kAudioFormatMPEG4AAC; d[AVEncoderBitRateKey] = s.aac * 1000 }
            af = try AVAudioFile(forWriting: out, settings: d, commonFormat: .pcmFormatFloat32, interleaved: true)
        }
        var pos: Int64 = 0, end = false
        while true {
            if stopFlag { throw StudioError.cancelled }
            var e: NSError?; ob.frameLength = 0
            let st = cv.convert(to: ob, error: &e) { _, o in let n = Int(min(8192, f.frames - pos)); if n <= 0 { end = true; o.pointee = .endOfStream; return nil }; let d = ib.audioBufferList.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self), q = f.data + Int(pos) * 2; for i in 0..<(n * 2) { d[i] = q[i] * g }; ib.frameLength = AVAudioFrameCount(n); pos += Int64(n); o.pointee = .haveData; return ib }
            if let e { throw e }
            if ob.frameLength > 0 { if let wav { try wav.write(ob.audioBufferList.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self), frames: Int(ob.frameLength)) } else { try af?.write(from: ob) } }
            if st == .endOfStream || st == .error || (end && ob.frameLength == 0) { break }
        }
        try wav?.close(); af = nil
    }
}
