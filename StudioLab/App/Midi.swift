import CoreMIDI
import Foundation

/// Hardware MIDI keyboards and pads, over USB or Bluetooth. Notes play the selected instrument.
final class MidiInput: ObservableObject {
    static let shared = MidiInput()
    @Published private(set) var devices: [String] = []
    @Published private(set) var lastNote: Int?
    var onNote: ((Int, Float) -> Void)?
    var onControl: ((Int, Float) -> Void)?
    private var client = MIDIClientRef(), port = MIDIPortRef()
    private var linked: Set<MIDIEndpointRef> = []
    func start() {
        guard client == 0 else { return }
        MIDIClientCreateWithBlock("STUDIOLAB" as CFString, &client) { [weak self] n in if n.pointee.messageID == .msgSetupChanged { DispatchQueue.main.async { self?.scan() } } }
        MIDIInputPortCreateWithProtocol(client, "In" as CFString, ._1_0, &port) { [weak self] list, _ in
            for p in list.unsafeSequence() { let n = Int(p.pointee.wordCount); withUnsafePointer(to: p.pointee.words) { t in t.withMemoryRebound(to: UInt32.self, capacity: n) { w in for i in 0..<n { self?.word(w[i]) } } } }
        }
        scan()
    }
    private func word(_ w: UInt32) {
        guard w >> 28 == 2 else { return }                                   // MIDI 1.0 channel voice
        let st = w >> 20 & 0xF, a = Int(w >> 8 & 0x7F), b = Int(w & 0x7F)
        DispatchQueue.main.async { switch st { case 9: self.lastNote = b > 0 ? a : self.lastNote; self.onNote?(a, Float(b) / 127); case 8: self.onNote?(a, 0); case 11: self.onControl?(a, Float(b) / 127); default: break } }
    }
    private func scan() {
        var names: [String] = [], now: Set<MIDIEndpointRef> = []
        for i in 0..<MIDIGetNumberOfSources() { let e = MIDIGetSource(i); guard e != 0 else { continue }; now.insert(e); if !linked.contains(e) { MIDIPortConnectSource(port, e, nil) }; var s: Unmanaged<CFString>?; if MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s) == noErr, let v = s?.takeRetainedValue() { names.append(v as String) } }
        linked = now; devices = names
    }
}

/// Standard MIDI Files, read and written without a library.
enum MidiFile {
    struct Part { var name: String; var notes: [Note]; var drums: Bool }
    static func read(_ d: Data) throws -> (parts: [Part], bpm: Double?) {
        let b = [UInt8](d); var i = 0; let bad = StudioError.file("That isn't a MIDI file STUDIOLAB can read.")
        func u32() throws -> Int { guard i + 4 <= b.count else { throw bad }; defer { i += 4 }; return Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        func u16() throws -> Int { guard i + 2 <= b.count else { throw bad }; defer { i += 2 }; return Int(b[i]) << 8 | Int(b[i + 1]) }
        guard try u32() == 0x4D546864 else { throw bad }; let hl = try u32(), h0 = i; _ = try u16(); let tracks = try u16(), div = try u16(); guard div & 0x8000 == 0, div > 0 else { throw StudioError.file("This MIDI file uses film timecode, which STUDIOLAB doesn't support.") }; i = h0 + hl
        var parts: [Part] = [], bpm: Double?, id = 1
        for t in 0..<tracks {
            guard i + 8 <= b.count else { break }; let tag = try u32(), len = try u32(), end = min(b.count, i + len); if tag != 0x4D54726B { i = end; continue }
            var tick = 0, run: UInt8 = 0, name = "MIDI \(t + 1)", open: [Int: (Int, Float)] = [:], notes: [Int: [Note]] = [:]
            func vlq() -> Int { var v = 0; while i < end { let c = b[i]; i += 1; v = v << 7 | Int(c & 0x7F); if c & 0x80 == 0 { break } }; return v }
            while i < end {
                tick += vlq(); guard i < end else { break }; var s = b[i]; if s & 0x80 != 0 { i += 1 } else { s = run }
                if s == 0xFF { guard i < end else { break }; let ty = b[i]; i += 1; let l = vlq(), e = min(end, i + l); if ty == 3, let n = String(bytes: b[i..<e], encoding: .utf8), !n.isEmpty { name = n } else if ty == 0x51, l == 3, e - i == 3, bpm == nil { let us = Int(b[i]) << 16 | Int(b[i + 1]) << 8 | Int(b[i + 2]); if us > 0 { bpm = (60_000_000 / Double(us) * 100).rounded() / 100 } }; i = e; continue }
                if s == 0xF0 || s == 0xF7 { i = min(end, i + vlq()); continue }
                run = s; let k = s >> 4, ch = Int(s & 15), n = k == 12 || k == 13 ? 1 : 2; guard i + n <= end else { break }; let p = Int(b[i]), v = n == 2 ? Int(b[i + 1]) : 0; i += n; let key = ch << 8 | p
                if k == 9 && v > 0 || k == 8 || k == 9 { if let o = open.removeValue(forKey: key) { notes[ch, default: []].append(Note(id: id, beat: Double(o.0) / Double(div), len: max(0.03, Double(tick - o.0) / Double(div)), pitch: p, vel: o.1)); id += 1 }; if k == 9 && v > 0 { open[key] = (tick, Float(v) / 127) } }
            }
            i = end; for (ch, ns) in notes.sorted(by: { $0.key < $1.key }) { parts.append(Part(name: notes.count > 1 ? "\(name) \(ch + 1)" : name, notes: ns, drums: ch == 9)) }
        }
        guard !parts.isEmpty else { throw StudioError.file("There are no notes in that MIDI file.") }; return (parts, bpm)
    }
    static func write(_ p: Project) -> Data {
        var out: [UInt8] = []; let div = 480; func be(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).reversed().map { UInt8(v >> ($0 * 8) & 255) } }; func vlq(_ v: Int) -> [UInt8] { var r = [UInt8(v & 127)], x = v >> 7; while x > 0 { r.insert(UInt8(x & 127 | 128), at: 0); x >>= 7 }; return r }
        func chunk(_ e: [(Int, Int, [UInt8])]) { var t: [UInt8] = [], last = 0; for x in e.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) { t += vlq(x.0 - last) + x.2; last = x.0 }; t += [0, 0xFF, 0x2F, 0]; out += Array("MTrk".utf8) + be(t.count, 4) + t }
        let ts = p.tracks.filter { $0.playsNotes && !$0.clips.isEmpty }; out += Array("MThd".utf8) + be(6, 4) + be(1, 2) + be(ts.count + 1, 2) + be(div, 2)
        chunk([(0, 0, [0xFF, 0x51, 3] + be(Int(60_000_000 / p.bpm), 3)), (0, 0, [0xFF, 0x58, 4, UInt8(p.beatsPerBar), 2, 24, 8])])
        for (k, t) in ts.enumerated() { let ch = t.kind == .drums ? 9 : (k % 15 < 9 ? k % 15 : k % 15 + 1); let nm = Array(t.name.utf8.prefix(120)); var e: [(Int, Int, [UInt8])] = [(0, 0, [0xFF, 3, UInt8(nm.count)] + nm)]
            for c in t.clips where c.isMidi && !c.mute { let lp = c.loopBeats > 0 ? c.loopBeats : c.lengthBeats; guard lp > 0.01 else { continue }; var b = 0.0; while b < c.lengthBeats - 1e-6 { for n in c.notes where n.beat < lp && b + n.beat < c.lengthBeats { let a = Int((c.start + b + n.beat) * Double(div)), z = a + max(1, Int(min(n.len, c.lengthBeats - b - n.beat) * Double(div)) - 1), q = UInt8(min(127, max(0, n.pitch + c.transpose))); e.append((a, 2, [0x90 | UInt8(ch), q, UInt8(max(1, min(127, n.vel * 127)))])); e.append((z, 1, [0x80 | UInt8(ch), q, 0])) }; b += lp } }; chunk(e) }
        return Data(out)
    }
}
extension Session {
    func importMidi(_ u: URL) {
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        do { let r = try MidiFile.read(Data(contentsOf: u)), empty = !project.tracks.contains { !$0.clips.isEmpty }, bar = Double(project.beatsPerBar); var last = 0
            edit("Import MIDI") { p in if empty, let b = r.bpm { p.bpm = min(300, max(40, b)) }; for x in r.parts { let t = Session.insertTrack(&p, x.drums ? .drums : .instrument, name: String(x.name.prefix(24)), synth: x.drums ? nil : PresetStore.shared.synths.first { $0.name == "Lab Keys" }); var ns = x.notes; for i in ns.indices { ns[i].id = p.newID(); if x.drums { ns[i].pitch = MidiFile.pad(ns[i].pitch) } }; let end = ns.map { $0.beat + $0.len }.max() ?? bar, len = max(bar, (end / bar).rounded(.up) * bar); let c = Clip(id: p.newID(), name: x.name, start: 0, isMidi: true, lengthBeats: len, loopBeats: len, notes: ns); p[track: t]?.clips = [c]; last = t } }
            trackID = last; say("\(r.parts.count) MIDI part\(r.parts.count == 1 ? "" : "s") added"); Haptic.success() } catch { say(error.localizedDescription) }
    }
    func exportMidi() -> URL? { guard project.tracks.contains(where: { $0.playsNotes && !$0.clips.isEmpty }) else { say("There are no notes to export yet."); return nil }; let u = Files.free(Files.exports.appendingPathComponent(Files.safe(project.name)).appendingPathExtension("mid")); do { try MidiFile.write(project).write(to: u, options: .atomic); return u } catch { say("The MIDI file couldn't be saved. Check your free space."); return nil } }
}
extension MidiFile { /// General MIDI drum notes to pads.
    static func pad(_ n: Int) -> Int { let m = [35: 0, 36: 0, 37: 4, 38: 2, 39: 3, 40: 2, 41: 8, 42: 5, 43: 8, 44: 5, 45: 8, 46: 6, 47: 8, 48: 8, 49: 9, 50: 8, 51: 9, 54: 11, 56: 7, 57: 9, 70: 11, 82: 11]; return 36 + (m[n] ?? 7) } }
