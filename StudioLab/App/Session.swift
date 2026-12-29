import SwiftUI
import AVFoundation

/// Fast-changing values, read by meters and the playhead at display rate. Kept apart from the session so nothing else redraws.
final class Live: ObservableObject {
    @Published var beat = 0.0
    @Published var counting = 0
    struct Meter { var l: Float = 0, r: Float = 0, hold: Float = 0, rms: Float = 0, pre: Float = 0, at = 0.0 }
    var meters: [Int: Meter] = [:]
    var input: Meter = Meter()
    var master = [Float](repeating: -120, count: 5)
    var scope = [Float](repeating: 0, count: 512)
    var level: Float = 0
    var load: Float = 0
}

/// The open project: state, undo, transport, recording. Lives on the main thread.
final class Session: ObservableObject {
    @Published private(set) var project: Project
    @Published var trackID: Int?
    @Published var clipID: Int?
    @Published var playing = false
    @Published var recording = false
    @Published var dirty = false
    @Published var saving = false
    @Published var toast: String?
    @Published var task: String?
    @Published var pattern: (track: Int, clip: Int)?
    @Published var looping = false
    @Published var writing = false { didSet { if writing { say("Move any control while the song plays to record it") } } }
    @Published var metronome: Bool { didSet { UserDefaults.standard.set(metronome, forKey: "metronome"); pushMetro() } }
    @Published var countIn: Bool { didSet { UserDefaults.standard.set(countIn, forKey: "countIn") } }
    @Published var abReference = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var undoName = ""
    let url: URL, core: Core, media: MediaStore, live = Live()
    var recorder: Recorder?
    var recTrack: Int?
    private var recMedia = 0, recFile = "", recFrom = 0.0
    private var undoStack: [(String, Project)] = [], redoStack: [(String, Project)] = []
    private var coalesce = "", coalesceAt = Date.distantPast
    private var link: CADisplayLink?
    private var autosave: DispatchWorkItem?
    private var fetchAt = 0.0
    private let work = DispatchQueue(label: "studiolab.work", qos: .userInitiated)

    init(_ l: ProjectLoader.Loaded) {
        project = l.project; url = l.url; core = l.core; media = l.media
        metronome = UserDefaults.standard.bool(forKey: "metronome"); countIn = UserDefaults.standard.object(forKey: "countIn") as? Bool ?? true
        trackID = l.project.tracks.first?.id; dirty = l.recovered
        if !l.missing.isEmpty { toast = "Missing audio: " + l.missing.joined(separator: ", ") + ". Those clips stay silent until you put the files back." } else if l.recovered { toast = "Recovered your unsaved work" }
    }
    func begin() {
        AudioHost.shared.onInterrupt = { [weak self] in guard let self else { return }; if self.recording { self.stop() } else if self.playing { self.pause() }; self.autosaveNow() }
        let d = CADisplayLink(target: Tick(self), selector: #selector(Tick.go(_:))); d.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60); d.add(to: .main, forMode: .common); link = d; pushMetro(); pushInput()
        MidiInput.shared.start(); MidiInput.shared.onNote = { [weak self] n, v in guard let self, let t = self.track?.playsNotes == true ? self.track : self.project.tracks.first(where: \.playsNotes) else { return }; let k = t.kind == .drums ? 36 + (n % 16 + 16 - 4) % 16 : n; self.strike(t.id, k, v); if v > 0, self.noteRec, let c = self.pattern?.clip { self.capture(c, pitch: k, vel: v, len: 0.4) } }
    }
    var noteRec = false
    func end() { MidiInput.shared.onNote = nil; link?.invalidate(); link = nil; autosave?.cancel(); AudioHost.shared.onInterrupt = nil; AudioHost.shared.close() }
    private final class Tick { weak var s: Session?; init(_ s: Session) { self.s = s }; @objc func go(_ l: CADisplayLink) { s?.tick(l.targetTimestamp - l.timestamp) } }

    private func tick(_ dt: Double) {
        let h = core.h, b = sl_beat(h), p = sl_playing(h), c = Int(sl_counting(h)); if live.beat != b { live.beat = b }; if live.counting != c { live.counting = c }; if playing != p && !recording { playing = p }
        let fall = powf(10, Float(-26 * dt / 20)); var o = [Float](repeating: 0, count: 4); let now = CACurrentMediaTime()
        func up(_ m: inout Live.Meter, _ l: Float, _ r: Float) { m.l = max(l, m.l * fall); m.r = max(r, m.r * fall); let k = max(l, r); if k >= m.hold || now - m.at > 1.4 { m.hold = max(k, now - m.at > 1.4 ? m.hold * fall : 0); if k >= m.hold { m.at = now } } }
        for t in project.tracks.map(\.id) + [Project.masterID] { sl_meter(h, Int32(t), &o); var m = live.meters[t] ?? .init(); up(&m, o[0], o[1]); m.rms = o[2]; m.pre = max(o[3], m.pre * fall); live.meters[t] = m }
        up(&live.input, sl_input_peak(h, 0), sl_input_peak(h, 1)); sl_master(h, &live.master); sl_scope(h, &live.scope, 512); let m = live.meters[Project.masterID] ?? .init(); live.level += (min(1, max(m.l, m.r)) - live.level) * 0.25; live.load = sl_load(h)
        if now - fetchAt > 0.4 { fetchAt = now; prefetch(b) }
        if p, !recording, !writing, pattern == nil, !looping, !project.loopOn, project.endBeat > 0, b > project.endBeat + 1, live.level < 0.0015 || b > project.endBeat + 24 { pause(); toStart() }
        if recording, !p, c == 0, recorder != nil, now - recAt > 1 { stop() }
    }
    private var recAt = 0.0
    private func prefetch(_ b: Double) {
        let p = project, spb = p.spb, ahead = Int64(5 * p.sampleRate); var jobs: [(MediaFile, Int64)] = []
        for t in p.tracks { for c in t.clips where !c.isMidi { let from = Int64((b - c.start) * spb); if from > c.length || from + ahead < 0 { continue }; let ids = c.comp.isEmpty ? [(c.media ?? -1, c.offset)] : c.takes.map { ($0.media, $0.offset) }; for (m, o) in ids { if let f = media[m] { jobs.append((f, o + max(0, from))) } } } }
        if p.loopOn { for t in p.tracks { for c in t.clips where !c.isMidi { let f0 = Int64((p.loopStart - c.start) * spb); if f0 < c.length, f0 + 48000 > 0, let m = c.media, let f = media[m] { jobs.append((f, c.offset + max(0, f0))) } } } }
        work.async { for (f, a) in jobs { f.prefetch(a, ahead) } }
    }

    // MARK: Editing
    enum Sync { case graph, none }
    /// One entry point for every edit. Repeated edits with the same key within a second become one undo step.
    func edit(_ name: String, key: String = "", sync: Sync = .graph, _ f: (inout Project) -> Void) {
        let old = project; f(&project); guard project != old else { return }
        for i in project.tracks.indices { if let z = project.tracks[i].frozen, let o = old[track: project.tracks[i].id], o.frozen == z, o.clips != project.tracks[i].clips || o.inserts != project.tracks[i].inserts || o.instrument != project.tracks[i].instrument || o.pads != project.tracks[i].pads || old.bpm != project.bpm { project.tracks[i].frozen = nil; toast = "\(o.name) was unfrozen so your change is heard" } }
        if key.isEmpty || key != coalesce || Date().timeIntervalSince(coalesceAt) > 1 { undoStack.append((name, old)); if undoStack.count > 120 { undoStack.removeFirst() } }
        coalesce = key; coalesceAt = Date(); redoStack = []; marks(); if sync == .graph { rebuild() }; touch()
    }
    private func marks() { canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty; undoName = undoStack.last?.0 ?? "" }
    func undo() { guard !recording, let (n, p) = undoStack.popLast() else { return }; redoStack.append((n, project)); project = keep(p); coalesce = ""; marks(); rebuild(); touch(); say("Undid \(n.lowercased())"); Haptic.light() }
    func redo() { guard !recording, let (n, p) = redoStack.popLast() else { return }; undoStack.append((n, project)); project = keep(p); coalesce = ""; marks(); rebuild(); touch(); say("Redid \(n.lowercased())"); Haptic.light() }
    private func keep(_ p: Project) -> Project { var q = p; q.nextID = max(p.nextID, project.nextID); for m in project.media where !q.media.contains(where: { $0.id == m.id }) { q.media.append(m) }; return q }
    func rebuild() { Compiler.build(project, core: core, media: media, .init(includeReference: abReference, pattern: pattern, looper: looping ? looperBeats : nil)); if abReference { applyAB() } }
    func freshID() -> Int { project.nextID += 1; return project.nextID }
    func say(_ s: String) { toast = s }

    subscript(track id: Int?) -> Track? { id.flatMap { project[track: $0] } }
    var track: Track? { self[track: trackID] }
    var clip: Clip? { clipID.flatMap { id in project.tracks.lazy.flatMap(\.clips).first { $0.id == id } } }
    func track(of clip: Int) -> Track? { project.tracks.first { $0.clips.contains { $0.id == clip } } }
    func editTrack(_ id: Int, _ name: String, key: String = "", sync: Sync = .graph, _ f: (inout Track) -> Void) { edit(name, key: key.isEmpty ? "" : "\(key)-\(id)", sync: sync) { p in guard var t = p[track: id] else { return }; f(&t); p[track: id] = t } }
    func editClip(_ id: Int, _ name: String, key: String = "", _ f: @escaping (inout Clip) -> Void) { edit(name, key: key.isEmpty ? "" : "\(key)-\(id)") { p in for i in p.tracks.indices { if let k = p.tracks[i].clips.firstIndex(where: { $0.id == id }) { f(&p.tracks[i].clips[k]); return } } } }

    // Continuous controls talk to the core directly, without a rebuild.
    func setGain(_ id: Int, _ v: Float) { write(id, .gain, v); editTrack(id, "Volume", key: "gain", sync: .none) { $0.gain = v }; sl_gain(core.h, Int32(id), v) }
    func setPan(_ id: Int, _ v: Float) { write(id, .pan, v); editTrack(id, "Pan", key: "pan", sync: .none) { $0.pan = v }; sl_pan(core.h, Int32(id), v) }
    func toggle(_ id: Int, _ k: WritableKeyPath<Track, Bool>, _ name: String) { editTrack(id, name, sync: .none) { $0[keyPath: k].toggle() }; if let t = project[track: id] { Compiler.levels(t, core.h, hideReference: !abReference) }; Haptic.light() }
    func setSend(_ t: Int, _ s: Int, _ db: Float) { write(t, .send(s), db); editTrack(t, "Send level", key: "send\(s)", sync: .none) { t in if let i = t.sends.firstIndex(where: { $0.id == s }) { t.sends[i].db = db } }; sl_send_level(core.h, Int32(s), db) }
    func setParam(_ t: Int, _ i: Int, _ d: PluginDesc, _ k: Int, _ v: Float) {
        guard d.params.indices.contains(k) else { return }; let id = d.params[k].id; write(t, .param(insert: i, id: id), v)
        editTrack(t, d.params[k].name, key: "\(i)\(id)", sync: .none) { t in if t.instrument?.id == i { t.instrument?.params[id] = v } else if let n = t.inserts.firstIndex(where: { $0.id == i }) { t.inserts[n].params[id] = v } }; sl_param(core.h, Int32(i), Int32(k), v)
    }
    func setBypass(_ t: Int, _ i: Int, _ on: Bool) { editTrack(t, on ? "Bypass" : "Enable effect", sync: .none) { t in if let n = t.inserts.firstIndex(where: { $0.id == i }) { t.inserts[n].bypass = on } }; sl_bypass(core.h, Int32(i), on); Haptic.light() }
    func setPad(_ t: Int, _ k: Int, _ p: PadParam, _ v: Float) { editTrack(t, "Pad sound", key: "pad\(k)\(p)", sync: .none) { $0.pads[k].v[p.rawValue] = v }; if let tr = project[track: t], let i = tr.instrument { Compiler.applyPad(i.id, k, tr.pads[k], core, media) } }

    // MARK: Tracks
    @discardableResult func addTrack(_ kind: TrackKind, name: String? = nil, synth: SynthPreset? = nil, kit: Int = 0) -> Int {
        var id = 0; edit("Add track") { p in id = Session.insertTrack(&p, kind, name: name, synth: synth, kit: kit) }; trackID = id; clipID = nil; Haptic.medium(); return id }
    static func insertTrack(_ p: inout Project, _ kind: TrackKind, name: String? = nil, synth: SynthPreset? = nil, kit: Int = 0) -> Int {
        let id = p.freeTrackID(), n = p.tracks.filter { $0.kind == kind }.count + 1
        let base = [TrackKind.audio: "Vocal", .instrument: synth?.name ?? "Synth", .drums: "Drums", .bus: "Bus", .fxReturn: "Return", .reference: "Reference", .master: "Master"][kind]!
        var t = Track(id: id, kind: kind, name: name ?? (n > 1 ? "\(base) \(n)" : base), color: (p.tracks.count * 3 + 1) % 8)
        if kind == .instrument { t.instrument = Insert(id: p.newID(), plugin: "ins.synth", params: synth?.params ?? [:]); t.sound = synth?.name }
        if kind == .drums { t.instrument = Insert(id: p.newID(), plugin: "ins.sampler"); t.pads = DrumRoom.pads(kit: kit); t.sound = DrumRoom.kits[kit] }
        if kind == .fxReturn { t.inserts = [Insert(id: p.newID(), plugin: "rev.plate", params: ["mix": 100])] }
        p.tracks.append(t); return id
    }
    func deleteTrack(_ id: Int) { edit("Delete track") { p in p.tracks.removeAll { $0.id == id }; for i in p.tracks.indices { if p.tracks[i].output == id { p.tracks[i].output = Project.masterID }; p.tracks[i].sends.removeAll { $0.to == id }; for k in p.tracks[i].inserts.indices where p.tracks[i].inserts[k].keyTrack == id { p.tracks[i].inserts[k].keyTrack = nil } } }; if trackID == id { trackID = project.tracks.first?.id }; clipID = nil }
    func duplicateTrack(_ id: Int) { var n = 0; edit("Duplicate track") { p in guard let i = p.index(id) else { return }; var t = p.tracks[i]; t.id = p.freeTrackID(); n = t.id; t.name += " copy"; t.solo = false; t.armed = false; t.monitor = false; Session.renumber(&t, &p); p.tracks.insert(t, at: i + 1) }; trackID = n }
    private static func renumber(_ t: inout Track, _ p: inout Project) {
        var map: [Int: Int] = [:]; for i in t.inserts.indices { let n = p.newID(); map[t.inserts[i].id] = n; t.inserts[i].id = n }; if let o = t.instrument?.id { let n = p.newID(); map[o] = n; t.instrument?.id = n }
        for i in t.sends.indices { let n = p.newID(); map[t.sends[i].id] = n; t.sends[i].id = n }; for i in t.clips.indices { t.clips[i].id = p.newID() }
        for i in t.lanes.indices { t.lanes[i].id = p.newID(); switch t.lanes[i].target { case .param(let a, let b): t.lanes[i].target = .param(insert: map[a] ?? a, id: b); case .send(let s): t.lanes[i].target = .send(map[s] ?? s); default: break } }
    }
    func moveTrack(_ from: IndexSet, _ to: Int) { edit("Reorder tracks") { $0.tracks.move(fromOffsets: from, toOffset: to) } }
    /// True if sending `a` into `b` would close a loop.
    func wouldLoop(_ a: Int, _ b: Int) -> Bool { var s = [b], seen = Set<Int>(); while let x = s.popLast() { if x == a { return true }; if !seen.insert(x).inserted { continue }; if let t = project[track: x] { if t.kind != .master { s.append(t.output) }; s += t.sends.map(\.to) } }; return false }
    func addSend(_ t: Int, to: Int) { guard !wouldLoop(t, to) else { say("That would feed the signal back into itself, so it wasn't added."); return }; edit("Add send") { p in let id = p.newID(); if var tr = p[track: t] { tr.sends.append(Send(id: id, to: to, db: -12)); p[track: t] = tr } } }
    func setOutput(_ t: Int, _ to: Int) { guard to == Project.masterID || !wouldLoop(t, to) else { say("That would feed the signal back into itself, so it wasn't changed."); return }; editTrack(t, "Output") { $0.output = to } }

    // MARK: Effects
    @discardableResult func addInsert(_ t: Int, _ plugin: String) -> Int { var id = 0; edit("Add effect") { p in id = p.newID(); if var tr = p[track: t] { var i = Insert(id: id, plugin: plugin); if plugin == "vox.autopitch" || plugin == "vox.harm" { i.params["key"] = Float(p.key); i.params["scale"] = Float(p.scale) }; tr.inserts.append(i); p[track: t] = tr } }; PresetStore.shared.used(plugin); Haptic.medium(); return id }
    func removeInsert(_ t: Int, _ i: Int) { editTrack(t, "Remove effect") { t in t.inserts.removeAll { $0.id == i }; t.lanes.removeAll { if case .param(let a, _) = $0.target { return a == i }; return false } } }
    func duplicateInsert(_ t: Int, _ i: Int) { edit("Duplicate effect") { p in let id = p.newID(); if var tr = p[track: t], let k = tr.inserts.firstIndex(where: { $0.id == i }) { var n = tr.inserts[k]; n.id = id; tr.inserts.insert(n, at: k + 1); p[track: t] = tr } } }
    func moveInsert(_ t: Int, _ from: IndexSet, _ to: Int) { editTrack(t, "Reorder effects") { $0.inserts.move(fromOffsets: from, toOffset: to) } }
    func load(_ c: ChainPreset, on t: Int) { edit("Load \(c.name)") { p in guard var tr = p[track: t] else { return }; tr.inserts = c.chain.map { s in var i = Insert(id: p.newID(), plugin: s.plugin, params: s.params, bypass: s.bypass ?? false); if s.plugin == "vox.autopitch" || s.plugin == "vox.harm" { i.params["key"] = Float(p.key); i.params["scale"] = Float(p.scale) }; return i }; tr.lanes.removeAll { if case .param(let a, _) = $0.target { return a != tr.instrument?.id }; return false }; tr.preset = c.name; p[track: t] = tr }; Haptic.medium() }
    func savePreset(_ t: Int, _ name: String) { guard let tr = project[track: t] else { return }; PresetStore.shared.save(ChainPreset(name: name, group: tr.kind == .master ? "Master" : tr.kind == .drums ? "Drums" : tr.kind == .instrument ? "Instruments" : "Vocal", info: "Your preset", source: tr.name, tags: ["mine"], chain: tr.inserts.map { .init(plugin: $0.plugin, params: $0.params, bypass: $0.bypass) }, user: true)); editTrack(t, "Preset name", sync: .none) { $0.preset = name }; say("Saved to My Presets") }
    func setSynth(_ t: Int, _ s: SynthPreset) { editTrack(t, "Instrument") { $0.instrument?.params = s.params; if $0.instrument?.plugin != "ins.synth" { $0.instrument?.plugin = "ins.synth" }; $0.sound = s.name } }
    func setKit(_ t: Int, _ k: Int) { editTrack(t, "Drum kit") { $0.pads = DrumRoom.pads(kit: k); $0.sound = DrumRoom.kits[k] } }

    // MARK: Clips
    func snap(_ b: Double, _ g: Double) -> Double { g <= 0 ? max(0, b) : max(0, (b / g).rounded() * g) }
    @discardableResult func addPattern(_ t: Int, at: Double? = nil, beats: Double? = nil) -> Int { var id = 0; edit("New pattern") { p in id = p.newID(); let bar = Double(p.beatsPerBar), s = at ?? floor(self.live.beat / bar) * bar; if var tr = p[track: t] { tr.clips.append(Clip(id: id, name: "Pattern \(tr.clips.count + 1)", start: s, isMidi: true, lengthBeats: beats ?? bar * 4, loopBeats: bar)); p[track: t] = tr } }; clipID = id; return id }
    func split(_ id: Int, at beat: Double) {
        guard let c = clip(id), beat > c.start + 0.01, beat < c.start + c.beats(project) - 0.01 else { say("Move the playhead over the clip to split it."); return }
        edit("Split") { p in for i in p.tracks.indices { guard let k = p.tracks[i].clips.firstIndex(where: { $0.id == id }) else { continue }
            var a = p.tracks[i].clips[k], b = a; b.id = p.newID(); b.start = beat
            if c.isMidi { let cut = beat - c.start, loop = c.loopBeats > 0 ? c.loopBeats : c.lengthBeats; a.lengthBeats = cut; b.lengthBeats = c.lengthBeats - cut; let ph = cut.truncatingRemainder(dividingBy: loop); if ph > 1e-6 { b.notes = c.notes.map { var n = $0; n.beat = ($0.beat - ph + loop).truncatingRemainder(dividingBy: loop); return n } } }
            else { let f = Int64(((beat - c.start) * p.spb).rounded()); a.length = f; b.length = c.length - f; if c.loop > 0 { b.offset = c.offset; if f % c.loop != 0 { b.loop = 0; b.offset = c.offset + f % c.loop; b.length = min(b.length, c.loop - f % c.loop) } } else { b.offset = c.offset + f }; a.fadeOut = 0; b.fadeIn = 0
                b.takes = c.takes.map { var t = $0; t.offset += f; return t }; a.comp = c.comp.compactMap { $0.from >= f ? nil : CompPart(from: $0.from, to: min($0.to, f), take: $0.take) }; b.comp = c.comp.compactMap { $0.to <= f ? nil : CompPart(from: max(0, $0.from - f), to: $0.to - f, take: $0.take) }; b.pitchEdits = [] }
            p.tracks[i].clips[k] = a; p.tracks[i].clips.insert(b, at: k + 1); self.clipID = b.id; return } }; Haptic.medium()
    }
    func clip(_ id: Int) -> Clip? { project.tracks.lazy.flatMap(\.clips).first { $0.id == id } }
    func duplicateClip(_ id: Int) { edit("Duplicate clip") { p in for i in p.tracks.indices { if let k = p.tracks[i].clips.firstIndex(where: { $0.id == id }) { var c = p.tracks[i].clips[k]; c.id = p.newID(); c.start += c.beats(p); p.tracks[i].clips.append(c); self.clipID = c.id; return } } }; Haptic.light() }
    func deleteClip(_ id: Int) { edit("Delete clip") { p in for i in p.tracks.indices { p.tracks[i].clips.removeAll { $0.id == id } } }; if clipID == id { clipID = nil }; Haptic.medium() }
    func moveClip(_ id: Int, to track: Int, start: Double) { edit("Move clip", key: "move\(id)") { p in guard let i = p.tracks.firstIndex(where: { $0.clips.contains { $0.id == id } }), let k = p.tracks[i].clips.firstIndex(where: { $0.id == id }) else { return }; var c = p.tracks[i].clips[k]; c.start = max(0, start); if let j = p.index(track), j != i, (c.isMidi && p.tracks[j].playsNotes) || (!c.isMidi && [.audio, .reference].contains(p.tracks[j].kind)) { p.tracks[i].clips.remove(at: k); p.tracks[j].clips.append(c) } else { p.tracks[i].clips[k] = c } } }
    /// Moves a clip edge. The source audio is never cut.
    func trim(_ id: Int, left: Bool, to beat: Double) {
        editClip(id, "Trim", key: left ? "trimL" : "trimR") { [project, media] c in
            if c.isMidi { if left { let e = c.start + c.lengthBeats, n = min(max(0, beat), e - 0.25), d = n - c.start, loop = c.loopBeats > 0 ? c.loopBeats : c.lengthBeats; c.notes = c.notes.map { var x = $0; x.beat = (($0.beat - d).truncatingRemainder(dividingBy: loop) + loop).truncatingRemainder(dividingBy: loop); return x }; c.start = n; c.lengthBeats = e - n } else { c.lengthBeats = max(0.25, beat - c.start) }; return }
            let spb = project.spb, max_ = c.comp.isEmpty ? (c.media.flatMap { media[$0]?.frames } ?? c.offset + c.length) : c.takes.map { (media[$0.media]?.frames ?? 0) - $0.offset }.max() ?? c.length
            if left { var d = Int64(((max(0, beat) - c.start) * spb).rounded()); d = min(d, c.length - 480); if c.comp.isEmpty && c.loop == 0 { d = max(d, -c.offset) } else { d = max(d, 0) }; c.start += Double(d) / spb; c.length -= d
                if c.comp.isEmpty { if c.loop == 0 { c.offset += d } } else { for i in c.takes.indices { c.takes[i].offset += d }; c.comp = c.comp.compactMap { $0.to <= d ? nil : CompPart(from: max(0, $0.from - d), to: $0.to - d, take: $0.take) } } }
            else { var l = max(480, Int64(((beat - c.start) * spb).rounded())); if c.loop == 0 { l = min(l, c.comp.isEmpty ? max_ - c.offset : max_) }; c.length = l; if !c.comp.isEmpty { c.comp = c.comp.filter { $0.from < l }; if let q = c.comp.indices.last { c.comp[q].to = l } } }
            c.fadeIn = min(c.fadeIn, c.length / 2); c.fadeOut = min(c.fadeOut, c.length / 2) }
    }
    func toggleLoop(_ id: Int) { editClip(id, "Loop clip") { c in if c.isMidi { return }; if c.loop > 0 { c.length = min(c.length, c.loop); c.loop = 0 } else { c.loop = c.length; c.length *= 2 } } }

    // MARK: Import and processing
    func importFiles(_ u: [URL], kind: TrackKind = .audio, to track: Int? = nil) {
        task = "Importing"; let rate = project.sampleRate; var ids: [Int] = []; for _ in u { project.nextID += 1; ids.append(project.nextID) }
        work.async { [media] in for (k, f) in u.enumerated() {
            do { let (r, sr) = try media.importAudio(f, id: ids[k], rate: rate) { v in DispatchQueue.main.async { self.task = "Importing \(Int(v * 100))%" } }
                guard let m = media[r.id] else { continue }; let n = min(m.frames, Int64(rate * 90)); var cf: Float = 0; let bpm = m.frames > Int64(rate * 12) ? sl_detect_bpm(m.data, n, Int32(m.channels), rate) : 0, key = m.frames > Int64(rate * 8) ? Int(sl_detect_key(m.data, n, Int32(m.channels), rate, &cf)) : -1
                DispatchQueue.main.async { self.place(r, kind, track, bpm, key, cf, sr) } } catch { DispatchQueue.main.async { self.say(error.localizedDescription) } } }
            DispatchQueue.main.async { self.task = nil } }
    }
    @Published var suggestion: (bpm: Double, key: Int, name: String)?
    private func place(_ r: MediaRef, _ kind: TrackKind, _ to: Int?, _ bpm: Double, _ key: Int, _ cf: Float, _ sr: Double) {
        let first = !project.tracks.contains { !$0.clips.isEmpty }
        edit("Import \(r.name)") { p in p.media.append(r); let t = to ?? Session.insertTrack(&p, kind, name: r.name); if var tr = p[track: t] { tr.clips.append(Clip(id: p.newID(), name: r.name, start: to == nil ? 0 : self.live.beat, media: r.id, length: r.frames)); p[track: t] = tr }; if to == nil { self.trackID = t } }
        if first && bpm > 0 && kind == .audio { suggestion = (bpm, cf > 0.15 ? key : -1, r.name) } else if sr != project.sampleRate { say("\(r.name) was \(Int(sr)) Hz. The project copy is \(Int(project.sampleRate)) Hz.") }
        Haptic.success()
    }
    func importSample(_ u: URL, track t: Int, pad k: Int) { project.nextID += 1; let id = project.nextID, rate = project.sampleRate; task = "Loading sample"; work.async { [media] in do { let (r, _) = try media.importAudio(u, id: id, rate: rate); DispatchQueue.main.async { self.task = nil; self.edit("Load sample") { p in p.media.append(r); if var tr = p[track: t] { tr.pads[k].media = r.id; tr.pads[k].drum = nil; tr.pads[k].name = String(r.name.prefix(14)); p[track: t] = tr } } } } catch { DispatchQueue.main.async { self.task = nil; self.say(error.localizedDescription) } } } }
    /// Slices a sample at its transients across the pads.
    func slice(_ t: Int, pad k: Int) { guard let tr = project[track: t], let m = tr.pads[k].media, let f = media[m] else { say("Load your own sample on this pad first."); return }; work.async { var o = [Int64](repeating: 0, count: 64); let n = Int(sl_onsets(f.data, f.frames, Int32(f.channels), f.rate, &o, 64)); DispatchQueue.main.async { guard n > 1 else { self.say("No clear hits were found in this sample."); return }; self.editTrack(t, "Slice to pads") { tr in let L = Double(f.frames); for i in 0..<min(16, n) { var p = Pad(name: "Slice \(i + 1)", media: m, color: i % 8); p.v[PadParam.start.rawValue] = Float(Double(o[i]) / L * 100); p.v[PadParam.end.rawValue] = i + 1 < n ? Float(Double(o[i + 1]) / L * 100) : 100; tr.pads[i] = p } }; self.say("Sliced into \(min(16, n)) pads") } } }
    func loadIR(_ u: URL, track t: Int, insert i: Int) { project.nextID += 1; let id = project.nextID, rate = project.sampleRate; work.async { [media] in do { let (r, _) = try media.importAudio(u, id: id, rate: rate); DispatchQueue.main.async { self.edit("Load impulse response") { p in p.media.append(r); if var tr = p[track: t], let k = tr.inserts.firstIndex(where: { $0.id == i }) { tr.inserts[k].irMedia = r.id; tr.inserts[k].params["ir"] = 5; p[track: t] = tr } } } } catch { DispatchQueue.main.async { self.say(error.localizedDescription) } } } }
    /// Stretch, pitch, reverse and note edits are always rendered from the original recording.
    func render(_ id: Int, _ name: String, _ f: @escaping (inout Clip) -> Void) {
        guard var c = clip(id), !c.isMidi, let cur = c.media else { return }; let srcID = c.source ?? cur; guard let s = media[srcID] else { say("The original recording is missing."); return }
        let oldStretch = c.stretch; f(&c); project.nextID += 1; let nid = project.nextID, rate = project.sampleRate; task = name
        work.async { [media] in let ch = s.channels, n = s.frames; var out = [Float](), frames = n; let plain = c.stretch == 1 && c.semitones == 0 && !c.reversed && !c.pitchEdits.contains { $0.shift != 0 || $0.formant != 0 }; var ref: MediaRef?
            if !plain { out = Array(UnsafeBufferPointer(start: s.data, count: Int(n) * ch))
                if c.pitchEdits.contains(where: { $0.shift != 0 || $0.formant != 0 }) { let hop = 0.0053, pts = Int(Double(n) / rate / hop) + 2; var st = [Float](repeating: 0, count: pts), fo = st; for e in c.pitchEdits { for i in max(0, Int(e.from / hop))..<max(max(0, Int(e.from / hop)), min(pts, Int(e.to / hop))) { st[i] = e.shift; fo[i] = e.formant } }; let raw = st; for i in 0..<pts { var a: Float = 0, w: Float = 0; for k in max(0, i - 2)...min(pts - 1, i + 2) { a += raw[k]; w += 1 }; st[i] = a / w }; let src = out; sl_pitch_render(src, n, Int32(ch), rate, st, fo, Int32(pts), hop, &out) }
                if c.stretch != 1 || c.semitones != 0 { let m = Int64(Double(n) * c.stretch) + 16; var o = [Float](repeating: 0, count: Int(m) * ch); frames = sl_stretch(out, n, Int32(ch), rate, c.stretch, c.semitones, &o, m); out = o }
                if c.reversed { let N = Int(frames); for i in 0..<(N / 2) { for k in 0..<ch { out.swapAt(i * ch + k, (N - 1 - i) * ch + k) } } }
                ref = try? media.store(out, frames: frames, channels: ch, rate: rate, id: nid, name: c.name + " edit") }
            DispatchQueue.main.async { self.task = nil; if !plain && ref == nil { self.say("There wasn't enough space to render this edit. Nothing changed."); return }; let q = c.stretch / oldStretch
                self.edit(name) { p in if let ref { p.media.append(ref) }; for i in p.tracks.indices { if let k = p.tracks[i].clips.firstIndex(where: { $0.id == id }) { c.source = plain ? nil : srcID; c.media = ref?.id ?? srcID; c.offset = Int64(Double(c.offset) * q); c.length = min(Int64(Double(c.length) * q), frames - c.offset); c.loop = Int64(Double(c.loop) * q); p.tracks[i].clips[k] = c } } }; Haptic.success() } }
    }
    func detectNotes(_ id: Int, _ done: @escaping ([PitchNote]) -> Void) {
        guard let c = clip(id), let m = c.source ?? c.media, let f = media[m] else { return }; task = "Finding notes"
        work.async { let cap = Int(f.frames / 200) + 10; var o = [Float](repeating: 0, count: cap), hop = 0.0; let n = Int(sl_pitch_track(f.data, f.frames, Int32(f.channels), f.rate, &o, Int32(cap), &hop)); var r: [PitchNote] = [], s = -1, sum: Float = 0, cnt: Float = 0, gap = 0
            func close(_ e: Int) { if s >= 0 && Double(e - s) * hop > 0.06 { r.append(PitchNote(id: r.count + 1, from: Double(s) * hop, to: Double(e) * hop, midi: sum / cnt)) }; s = -1; sum = 0; cnt = 0; gap = 0 }
            for i in 0..<n { let v = o[i]; if v <= 0 { gap += 1; if gap > 5 { close(i - gap + 1) }; continue }; gap = 0; if s >= 0 && abs(v - sum / cnt) > 0.75 && cnt > 4 { close(i) }; if s < 0 { s = i }; sum += v; cnt += 1 }; close(n)
            DispatchQueue.main.async { self.task = nil; done(r) } }
    }

    // MARK: Transport
    func pushMetro() { let d = UserDefaults.standard.object(forKey: "metroLevel") as? Double ?? -10; sl_metronome(core.h, metronome, Float(d)) }
    func pushInput() { let m = UserDefaults.standard.integer(forKey: "inputMode"), g = UserDefaults.standard.double(forKey: "inputGain"); sl_input(core.h, Int32(m), Float(g), UserDefaults.standard.object(forKey: "lowLatency") as? Bool ?? true) }
    func playPause() { if recording { stop() } else if playing { pause() } else { AudioHost.shared.ensure(); prefetch(live.beat); sl_play(core.h, -1, 0, false); playing = true }; Haptic.light() }
    func pause() { sl_stop(core.h); playing = false }
    func seek(_ b: Double) { sl_seek(core.h, max(0, b)); live.beat = max(0, b); prefetch(b) }
    func toStart() { seek(project.loopOn ? project.loopStart : 0); Haptic.light() }
    func stop() { if recording { finishTake() } else { pause(); toStart() } }
    func toggleCycle() { edit("Loop", sync: .none) { $0.loopOn.toggle() }; sl_loop(core.h, project.loopOn, project.loopStart, project.loopEnd); Haptic.light() }
    func setCycle(_ a: Double, _ b: Double) { edit("Loop range", key: "cycle", sync: .none) { $0.loopStart = max(0, min(a, b)); $0.loopEnd = max($0.loopStart + 0.25, max(a, b)); $0.loopOn = true }; sl_loop(core.h, true, project.loopStart, project.loopEnd) }
    func setPattern(_ t: Int, _ c: Int) { pause(); pattern = (t, c); rebuild(); seek(0) }
    func clearPattern() { guard pattern != nil else { return }; pause(); pattern = nil; rebuild() }
    var looperBeats: Double { Double((project.looperBars ?? 2) * project.beatsPerBar) }
    func setLooping(_ on: Bool) { guard looping != on else { return }; pause(); pattern = nil; looping = on; rebuild(); seek(0) }
    /// Live automation: while armed and playing, every control you move writes points at the playhead.
    private func write(_ t: Int, _ g: Lane.Target, _ v: Float) {
        guard writing, playing, pattern == nil, !looping, project[track: t] != nil else { return }; let b = (live.beat * 16).rounded() / 16
        edit("Record automation", key: "write\(t)") { p in guard var tr = p[track: t] else { return }; let k: Int; if let i = tr.lanes.firstIndex(where: { $0.target == g }) { k = i } else { tr.lanes.append(Lane(id: p.newID(), target: g)); k = tr.lanes.count - 1 }; tr.lanes[k].points.removeAll { $0.beat >= b - 0.2 && $0.beat < b + 0.06 && $0.beat != 0 || $0.beat == b }; tr.lanes[k].points.append(.init(id: p.newID(), beat: b, value: v)); tr.lanes[k].points.sort { $0.beat < $1.beat }; p[track: t] = tr }
    }
    /// Renders a track with its effects, then plays the render. Saves battery; unfreeze brings everything back.
    func freeze(_ id: Int) {
        guard let t = project[track: id] else { return }; if t.frozen != nil { editTrack(id, "Unfreeze") { $0.frozen = nil }; return }
        guard !t.clips.isEmpty else { say("There's nothing on this track to freeze."); return }; pause(); task = "Freezing \(t.name)"; project.nextID += 1; let nid = project.nextID; var q = project; q.loopOn = false; q.master.inserts = []; q.master.gain = 0; q.master.pan = 0; q.master.lanes = []; for i in q.tracks.indices where q.tracks[i].id == id { q.tracks[i].gain = 0; q.tracks[i].pan = 0; q.tracks[i].mute = false; q.tracks[i].sends = []; q.tracks[i].output = Project.masterID; q.tracks[i].polarity = false; q.tracks[i].lanes.removeAll { if case .param = $0.target { return false }; return true } }; for i in q.tracks.indices where q.tracks[i].id != id { q.tracks[i].mute = true; q.tracks[i].frozen = nil }
        work.async { [media] in let c = Core(rate: q.sampleRate); Compiler.build(q, core: c, media: media, .init(soloFree: true)); let total = Int((q.endBeat * 60 / q.bpm + 4) * q.sampleRate); var out = [Float](repeating: 0, count: (total + 512) * 2), l = [Float](repeating: 0, count: 512), r = l, skip = Int(sl_latency(c.h)), n = 0; sl_play(c.h, 0, 0, false); out.withUnsafeMutableBufferPointer { o in while n < total { sl_render(c.h, &l, &r, 512); let a = min(512, skip); skip -= a; var i = a; while i < 512 && n < total { o[n * 2] = l[i]; o[n * 2 + 1] = r[i]; n += 1; i += 1 } } }; out.removeLast(out.count - n * 2)
            let ref = try? media.store(out, frames: Int64(out.count / 2), channels: 2, rate: q.sampleRate, id: nid, name: "\(t.name) frozen"); DispatchQueue.main.async { self.task = nil; guard let ref else { self.say("There wasn't enough space to freeze this track."); return }; self.edit("Freeze") { p in p.media.append(ref); if var x = p[track: id] { x.frozen = ref.id; p[track: id] = x } }; Haptic.success() } }
    }
    func strike(_ t: Int, _ n: Int, _ v: Float) { sl_live_note(core.h, Int32(t), Int32(n), v) }
    func addMarker() { edit("Marker", sync: .none) { p in p.markers.append(Marker(id: p.newID(), beat: self.live.beat.rounded(), name: "Part \(p.markers.count + 1)")) }; Haptic.light() }
    func setTempo(_ b: Double) { edit("Tempo", key: "bpm") { $0.bpm = min(300, max(40, b)) } }

    // MARK: Recording
    func record() {
        if recording { stop(); return }
        if !AudioHost.micAllowed { AudioHost.askMic { ok in if ok { self.record() } else { self.say("STUDIOLAB needs the microphone to record. Turn it on in Settings, under Privacy, Microphone.") } }; return }
        setLooping(false); clearPattern(); var tid = track?.kind == .audio ? trackID : project.tracks.first { $0.kind == .audio && $0.armed }?.id
        if tid == nil { tid = project.tracks.first { $0.kind == .audio && $0.clips.isEmpty }?.id ?? addTrack(.audio) }
        guard let t = tid else { return }; trackID = t
        do {
            if !AudioHost.shared.hasMic { try AudioHost.shared.start(core, mic: true) } else { AudioHost.shared.ensure() }
            guard AudioHost.shared.hasMic else { say("No microphone was found. Connect one and try again."); return }
            if AudioHost.shared.info.speaker, let tr = track, tr.monitor { toggle(t, \.monitor, "Monitoring"); say("Monitoring is off so the speaker can't feed back. Use headphones to hear yourself.") }
            project.nextID += 1; recMedia = project.nextID; recFile = "\(recMedia)-Take.wav"; let r = try Recorder(core: core, url: media.folder.appendingPathComponent(recFile), stereo: UserDefaults.standard.integer(forKey: "inputMode") == 2)
            pause(); recFrom = project.loopOn ? project.loopStart : live.beat; pushInput(); recorder = r; recTrack = t; recording = true; playing = true; recAt = CACurrentMediaTime(); autosaveNow(); prefetch(recFrom); r.begin(); sl_play(core.h, recFrom, countIn ? Int32(project.beatsPerBar) : 0, true); Haptic.heavy()
        } catch { recorder = nil; recording = false; say(error.localizedDescription) }
    }
    private func finishTake() {
        guard let r = recorder, let t = recTrack else { recording = false; return }; sl_stop(core.h); playing = false; recording = false; recorder = nil; Haptic.heavy(); let id = recMedia, file = recFile, from = recFrom, comp = AudioHost.shared.compensation(core.rate)
        r.finish { [self] n, err in
            guard n > comp + Int64(core.rate / 5) else { say(err?.localizedDescription ?? "That take was too short to keep."); try? FileManager.default.removeItem(at: media.folder.appendingPathComponent(file)); return }
            let ref = MediaRef(id: id, file: file, name: "Take", frames: n, channels: r.stereo ? 2 : 1); do { _ = try media.open(ref) } catch { say(error.localizedDescription); return }
            let loop = project.loopOn ? Int64((project.loopEnd - project.loopStart) * project.spb) : 0
            edit("Record take") { p in p.media.append(ref); guard var tr = p[track: t] else { return }; let use = n - comp; var parts: [(Int64, Int64)] = []; if loop > 0 && use > loop { var a: Int64 = 0; while a < use { let l = min(loop, use - a); if l > loop / 5 || a == 0 { parts.append((comp + a, l)) }; a += loop } } else { parts = [(comp, use)] }
                for (off, len) in parts { Session.addTake(&tr, &p, media: id, offset: off, length: len, start: from) }; p[track: t] = tr }
            clipID = project[track: t]?.clips.first { $0.start <= from + 0.001 && $0.takes.contains { $0.media == id } || $0.media == id }?.id; seek(from); if let err { say(err.localizedDescription) } }
    }
    /// A take that lands on an existing clip joins it as a new take lane. Earlier takes stay as they were.
    static func addTake(_ tr: inout Track, _ p: inout Project, media: Int, offset: Int64, length: Int64, start: Double) {
        let spb = p.spb, a0 = Int64(start * spb), e0 = a0 + length
        if let k = tr.clips.firstIndex(where: { c in guard !c.isMidi, c.loop == 0 else { return false }; let a = Int64(c.start * spb), e = a + c.length; return min(e, e0) - max(a, a0) > min(c.length, length) / 2 }) {
            var c = tr.clips[k]; if c.takes.isEmpty, let m = c.media { let i = p.newID(); c.takes = [Take(id: i, name: "Take 1", media: m, offset: c.offset, color: 0)]; c.comp = [CompPart(from: 0, to: c.length, take: i)] }
            let a = Int64(c.start * spb), sh = max(0, a - a0); if sh > 0 { c.start = Double(a0) / spb; c.length += sh; for i in c.takes.indices { c.takes[i].offset -= sh }; c.comp = c.comp.map { CompPart(from: $0.from + sh, to: $0.to + sh, take: $0.take) } }
            let s = a0 - (a - sh), e = s + length; c.length = max(c.length, e); let i = p.newID(); c.takes.append(Take(id: i, name: "Take \(c.takes.count + 1)", media: media, offset: offset - s, color: c.takes.count % 8)); c.comp = paint(c.comp, s, e, i, c.length); tr.clips[k] = c
        } else { tr.clips.append(Clip(id: p.newID(), name: tr.name, start: start, media: media, offset: offset, length: length, fadeIn: 240, fadeOut: 240)) }
    }
    static func paint(_ c: [CompPart], _ a: Int64, _ b: Int64, _ take: Int, _ len: Int64) -> [CompPart] {
        var o: [CompPart] = []; for s in c { if s.to <= a || s.from >= b { o.append(s) } else { if s.from < a { o.append(CompPart(from: s.from, to: a, take: s.take)) }; if s.to > b { o.append(CompPart(from: b, to: s.to, take: s.take)) } } }
        o.append(CompPart(from: max(0, a), to: min(len, b), take: take)); o.sort { $0.from < $1.from }; var r: [CompPart] = []; for s in o where s.to > s.from { if let l = r.last, l.take == s.take, l.to == s.from { r[r.count - 1].to = s.to } else { r.append(s) } }; return r
    }
    func choose(_ clip: Int, take: Int, from: Int64, to: Int64) { editClip(clip, "Comp") { $0.comp = Session.paint($0.comp, from, to, take, $0.length) }; Haptic.light() }

    // MARK: Reference
    func toggleAB() { guard project.tracks.contains(where: { $0.kind == .reference && !$0.clips.isEmpty }) else { say("Add a reference track first."); return }; if !abReference { mixLUFS = live.master[2] }; abReference.toggle(); applyAB(); Haptic.medium() }
    @Published var refLUFS: Float = -120
    private func applyAB() { let h = core.h; let m = project.master; sl_flags(h, Int32(Project.masterID), abReference ? true : m.mute, m.solo, m.polarity, false); for t in project.tracks where t.kind == .reference { sl_flags(h, Int32(t.id), !abReference, false, false, false); let g = refLUFS > -70 && mixLUFS > -70 ? mixLUFS - refLUFS : 0; sl_gain(h, Int32(t.id), t.gain + max(-24, min(12, g))) }; if !abReference { for t in project.tracks { Compiler.levels(t, h) } } }
    @Published var mixLUFS: Float = -120
    func measureReference() { guard let c = project.tracks.first(where: { $0.kind == .reference })?.clips.first, let m = c.media, let f = media[m] else { return }; work.async { var o = [Float](repeating: 0, count: 5); sl_loudness(f.data, f.frames, Int32(f.channels), f.rate, &o); let v = o[0]; DispatchQueue.main.async { self.refLUFS = v } } }

    // MARK: Saving
    private func touch() { dirty = true; autosave?.cancel(); let w = DispatchWorkItem { [weak self] in self?.autosaveNow() }; autosave = w; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w) }
    func autosaveNow() { guard dirty else { return }; var p = project; p.modified = Date(); let u = url; work.async { ProjectStore.autosave(p, to: u) } }
    func save(_ done: ((Bool) -> Void)? = nil) { autosave?.cancel(); saving = true; project.modified = Date(); let p = project, u = url; work.async { var e: String?; do { try ProjectStore.save(p, to: u) } catch { e = error.localizedDescription }; DispatchQueue.main.async { self.saving = false; if let e { self.say(e) } else if self.project == p { self.dirty = false }; done?(e == nil) } } }
    func restore(_ b: URL) { do { let p = try ProjectStore.read(b); edit("Restore backup") { $0 = self.keep(p) }; say("Backup restored. Undo brings the newer version back.") } catch { say(error.localizedDescription) } }
}

enum Haptic {
    private static var on: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }
    static func light() { if on { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func medium() { if on { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
    static func heavy() { if on { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() } }
    static func tick() { if on { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if on { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}
