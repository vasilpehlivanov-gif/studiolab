import AVFoundation

enum StudioError: LocalizedError {
    case file(String), audio(String), project(String), cancelled
    var errorDescription: String? { switch self { case .file(let s), .audio(let s), .project(let s): return s; case .cancelled: return "Cancelled." } }
}

/// Streams a WAV file to disk. The header is refreshed as it grows, so a take survives a crash.
final class WavWriter {
    enum Format: String, CaseIterable, Identifiable { case i16 = "16-bit", i24 = "24-bit", f32 = "32-bit float"; var id: String { rawValue }; var bytes: Int { self == .i16 ? 2 : self == .i24 ? 3 : 4 } }
    let url: URL, format: Format, channels: Int, rate: Double
    private let h: FileHandle
    private(set) var frames: Int64 = 0
    private var seed: UInt32 = 22222
    var dither = true
    init(_ url: URL, channels: Int, rate: Double, format: Format = .f32) throws {
        self.url = url; self.format = format; self.channels = channels; self.rate = rate
        guard FileManager.default.createFile(atPath: url.path, contents: nil), let h = try? FileHandle(forWritingTo: url) else { throw StudioError.file("STUDIOLAB couldn't create \(url.lastPathComponent). Check that your iPhone has free space.") }
        self.h = h; try h.write(contentsOf: header())
    }
    private func header() -> Data {
        var d = Data(); let bytes = UInt32(truncatingIfNeeded: frames * Int64(channels * format.bytes))
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 &+ bytes); d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(format == .f32 ? 3 : 1); u16(UInt16(channels)); u32(UInt32(rate)); u32(UInt32(rate) * UInt32(channels * format.bytes)); u16(UInt16(channels * format.bytes)); u16(UInt16(format.bytes * 8)); d.append(contentsOf: Array("data".utf8)); u32(bytes)
        return d
    }
    private func tpdf() -> Float { func r() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / 16777216 }; return r() - r() }
    /// `p` holds frames * channels interleaved samples.
    func write(_ p: UnsafePointer<Float>, frames n: Int) throws {
        guard n > 0 else { return }
        let c = n * channels
        switch format {
        case .f32: try h.write(contentsOf: Data(bytes: p, count: c * 4))
        case .i16: var o = [Int16](repeating: 0, count: c); for i in 0..<c { o[i] = Int16(max(-32768, min(32767, (p[i] * 32767 + (dither ? tpdf() : 0)).rounded()))) }; try o.withUnsafeBytes { try h.write(contentsOf: Data($0)) }
        case .i24: var o = Data(count: c * 3); o.withUnsafeMutableBytes { (b: UnsafeMutableRawBufferPointer) -> Void in for i in 0..<c { let v = Int32(max(-8388608, min(8388607, (p[i] * 8388607).rounded()))); b[i * 3] = UInt8(truncatingIfNeeded: v); b[i * 3 + 1] = UInt8(truncatingIfNeeded: v >> 8); b[i * 3 + 2] = UInt8(truncatingIfNeeded: v >> 16) } }; try h.write(contentsOf: o)
        }
        frames += Int64(n)
    }
    func refresh() throws { let e = try h.offset(); try h.seek(toOffset: 0); try h.write(contentsOf: header()); try h.seek(toOffset: e) }
    func close() throws { try refresh(); try h.close() }
}

/// One audio file, memory-mapped. The core reads straight from the mapping; pages are fetched ahead of the playhead.
final class MediaFile {
    let id: Int, url: URL
    let base: UnsafeRawPointer, size: Int
    let data: UnsafePointer<Float>
    let frames: Int64, channels: Int, rate: Double
    static let bucket = 256
    private(set) var peaks: [Float] = []          // min, max per bucket
    init(id: Int, url: URL) throws {
        self.id = id; self.url = url
        let fd = open(url.path, O_RDONLY); guard fd >= 0 else { throw StudioError.file("\(url.lastPathComponent) is missing from this project.") }
        defer { Darwin.close(fd) }
        var st = stat(); fstat(fd, &st); let sz = Int(st.st_size)
        guard sz > 44, let m = mmap(nil, sz, PROT_READ, MAP_PRIVATE, fd, 0), m != MAP_FAILED else { throw StudioError.file("\(url.lastPathComponent) can't be read.") }
        let b = UnsafeRawPointer(m); base = b; size = sz
        func u32(_ o: Int) -> Int { Int(b.loadUnaligned(fromByteOffset: o, as: UInt32.self)) }
        func u16(_ o: Int) -> Int { Int(b.loadUnaligned(fromByteOffset: o, as: UInt16.self)) }
        guard u32(8) == 0x45564157, u16(20) == 3 || u16(20) == 0xFFFE, u16(34) == 32 else { munmap(m, sz); throw StudioError.file("\(url.lastPathComponent) isn't in STUDIOLAB's project format.") }
        channels = max(1, u16(22)); rate = Double(u32(24))
        var o = 12, start = 44, len = sz - 44
        while o + 8 <= sz { let l = u32(o + 4); if u32(o) == 0x61746164 { start = o + 8; len = l == 0 || o + 8 + l > sz ? sz - start : l; break }; o += 8 + l + (l & 1) }
        frames = Int64(len / (4 * channels)); data = (b + start).assumingMemoryBound(to: Float.self)
    }
    deinit { munmap(UnsafeMutableRawPointer(mutating: base), size) }
    func loadPeaks() {
        let pu = url.appendingPathExtension("peaks"), n = Int((frames + Int64(Self.bucket) - 1) / Int64(Self.bucket))
        if let d = try? Data(contentsOf: pu), d.count == n * 8 { peaks = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }; return }
        var p = [Float](repeating: 0, count: n * 2); let k = Int(sl_peaks(data, frames, Int32(channels), Int32(Self.bucket), &p, Int32(n)))
        peaks = Array(p.prefix(k * 2)); peaks.withUnsafeBytes { try? Data($0).write(to: pu, options: .atomic) }
    }
    func prefetch(_ from: Int64, _ count: Int64) {
        let a = max(0, min(frames, from)), e = max(a, min(frames, from + count)); guard e > a else { return }
        let page = Int(getpagesize()), s = UnsafeRawPointer(data + Int(a) * channels) - base, l = Int(e - a) * channels * 4, s0 = s / page * page
        madvise(UnsafeMutableRawPointer(mutating: base + s0), l + s - s0, MADV_WILLNEED)
        var x: UInt8 = 0; var q = s0; while q < s + l { x ^= base.load(fromByteOffset: q, as: UInt8.self); q += page }; MediaFile.sink = x
    }
    private static var sink: UInt8 = 0
}

/// Built-in one-shots are synthesised once and shared by every project.
enum DrumRoom {
    static let kinds = ["Kick", "808", "Snare", "Clap", "Rim", "Closed hat", "Open hat", "Perc", "Tom", "Crash", "Snap", "Shaker", "Riser", "Impact", "Vox chop", "Zap"]
    static let kits = ["Trap Lab", "Rage", "Dusty"]
    static let firstID = 1_000_000
    struct Shot { let p: UnsafeMutablePointer<Float>; let n: Int; let peaks: [Float] }
    private static var cache: [Int: Shot] = [:]
    private static let lock = NSLock()
    static func shot(_ i: Int) -> Shot {
        lock.lock(); defer { lock.unlock() }
        if let s = cache[i] { return s }
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 100_000), n = Int(sl_drum(Int32(i % 16), Int32(i / 16), 48000, p, 100_000)), b = max(1, n / 64)
        var k = [Float](repeating: 0, count: 200); let c = Int(sl_peaks(p, Int64(n), 1, Int32(b), &k, 90)); let s = Shot(p: p, n: n, peaks: Array(k.prefix(c * 2))); cache[i] = s; return s
    }
    static func pads(kit: Int) -> [Pad] { (0..<16).map { Pad(name: kinds[$0], drum: kit * 16 + $0, v: [[0, -1, -1, -2, -5, -9, -11, -8, -4, -12, -7, -13, -8, -4, -7, -8][$0], 0, 0, 0, 40, 100, 0, 100, 0, 0, $0 == 5 || $0 == 6 ? 1 : 0, 0, 60], color: $0 % 8) } }
}

final class MediaStore {
    let folder: URL
    private(set) var files: [Int: MediaFile] = [:]
    private let lock = NSLock()
    init(_ project: URL) { folder = project.appendingPathComponent("Media"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    subscript(id: Int) -> MediaFile? { lock.lock(); defer { lock.unlock() }; return files[id] }
    func add(_ f: MediaFile) { lock.lock(); files[f.id] = f; lock.unlock() }
    func open(_ r: MediaRef) throws -> MediaFile { let f = try MediaFile(id: r.id, url: folder.appendingPathComponent(r.file)); f.loadPeaks(); add(f); return f }

    /// Decodes any format iOS can read, converts it to the project rate and stores it losslessly in the project.
    func importAudio(_ src: URL, id: Int, rate: Double, progress: ((Double) -> Void)? = nil) throws -> (MediaRef, sourceRate: Double) {
        let ok = src.startAccessingSecurityScopedResource(); defer { if ok { src.stopAccessingSecurityScopedResource() } }
        let f: AVAudioFile
        do { f = try AVAudioFile(forReading: src, commonFormat: .pcmFormatFloat32, interleaved: false) } catch { throw StudioError.file("\(src.lastPathComponent) isn't an audio file STUDIOLAB can open.") }
        let inF = f.processingFormat, ch = min(2, Int(inF.channelCount)), name = src.deletingPathExtension().lastPathComponent
        guard f.length > 0, let outF = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(ch), interleaved: true), let cv = AVAudioConverter(from: inF, to: outF) else { throw StudioError.file("\(src.lastPathComponent) is empty.") }
        cv.sampleRateConverterQuality = AVAudioQuality.max.rawValue; cv.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering; if inF.channelCount > 2 { cv.downmix = true }
        let file = "\(id)-\(Files.safe(name)).wav", w = try WavWriter(folder.appendingPathComponent(file), channels: ch, rate: rate)
        guard let ib = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: 16384), let ob = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: 32768) else { throw StudioError.file("Not enough memory to import \(name).") }
        var end = false, failed: Error?
        while true {
            var e: NSError?; ob.frameLength = 0
            let s = cv.convert(to: ob, error: &e) { _, st in
                if end || f.framePosition >= f.length { end = true; st.pointee = .endOfStream; return nil }
                do { try f.read(into: ib) } catch { failed = error; end = true; st.pointee = .endOfStream; return nil }
                if ib.frameLength == 0 { end = true; st.pointee = .endOfStream; return nil }
                st.pointee = .haveData; return ib }
            if let e { throw e }
            if ob.frameLength > 0, let p = ob.audioBufferList.pointee.mBuffers.mData { try w.write(p.assumingMemoryBound(to: Float.self), frames: Int(ob.frameLength)) }
            progress?(Double(f.framePosition) / Double(f.length))
            if s == .endOfStream || s == .error || (end && ob.frameLength == 0) { break }
        }
        if let failed { throw failed }
        try w.close()
        let r = MediaRef(id: id, file: file, name: name, frames: w.frames, channels: ch); _ = try open(r); return (r, f.fileFormat.sampleRate)
    }
    /// Stores processed audio as a new file. The source is never touched.
    func store(_ d: [Float], frames: Int64, channels: Int, rate: Double, id: Int, name: String) throws -> MediaRef {
        let file = "\(id)-\(Files.safe(name)).wav", w = try WavWriter(folder.appendingPathComponent(file), channels: channels, rate: rate)
        try d.withUnsafeBufferPointer { try w.write($0.baseAddress!, frames: Int(frames)) }; try w.close()
        let r = MediaRef(id: id, file: file, name: name, frames: frames, channels: channels); _ = try open(r); return r
    }
}
