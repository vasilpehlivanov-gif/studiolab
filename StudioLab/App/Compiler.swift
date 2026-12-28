import Foundation

/// Owns one instance of the C++ audio core.
final class Core {
    let h: OpaquePointer
    let rate: Double
    var known: Set<Int> = []
    init(rate: Double) { self.rate = rate; h = sl_create(rate) }
    deinit { sl_destroy(h) }
}

/// Turns the project document into the core's mixer graph. Playback and export both go through here, so they always match.
enum Compiler {
    struct Options { var only: Set<Int>? = nil; var includeReference = false; var pattern: (track: Int, clip: Int)? = nil; var soloFree = false; var looper: Double? = nil }

    static func media(_ id: Int, _ core: Core, _ store: MediaStore) -> Bool {
        if core.known.contains(id) { return true }
        if id >= DrumRoom.firstID { let s = DrumRoom.shot(id - DrumRoom.firstID); sl_media(core.h, Int32(id), s.p, Int64(s.n), 1, 48000); core.known.insert(id); return true }
        guard let f = store[id] else { return false }
        sl_media(core.h, Int32(id), f.data, f.frames, Int32(f.channels), f.rate); core.known.insert(id); return true
    }

    static func build(_ p: Project, core: Core, media store: MediaStore, _ o: Options = Options()) {
        let h = core.h, spb = p.spb
        sl_begin(h, p.bpm, Int32(p.beatsPerBar))
        sl_strip(h, Int32(Project.outputID), 9); sl_strip(h, Int32(Project.masterID), 5); sl_route(h, Int32(Project.masterID), Int32(Project.outputID))
        for t in p.tracks { sl_strip(h, Int32(t.id), t.kind == .bus ? 5 : t.kind == .fxReturn ? 6 : t.kind == .reference ? 2 : t.kind == .audio ? 0 : 1) }
        var after: [() -> Void] = []
        for t in p.tracks + [p.master] {
            let id = Int32(t.id)
            let ice = t.frozen != nil && o.pattern == nil && o.looper == nil
            for i in t.inserts where !ice { sl_insert(h, id, Int32(i.id), i.plugin, Int32(i.keyTrack ?? -1)); after.append { apply(i, core, store) } }
            if t.kind != .master { sl_route(h, id, Int32(t.kind == .reference ? Project.outputID : p[track: t.output] == nil ? Project.masterID : t.output)) }
            for s in t.sends { sl_send(h, id, Int32(s.id), Int32(s.to), s.db, s.pre) }
            if let i = t.instrument, !ice { sl_instrument(h, id, Int32(i.id), i.plugin); after.append { apply(i, core, store); for (k, pad) in t.pads.enumerated() { applyPad(i.id, k, pad, core, store) } } }
            let audible = o.only == nil || o.only!.contains(t.id) || !t.isSource
            if ice, let z = t.frozen, audible, media(z, core, store), let f = store[z] { sl_clip(h, id, Int32(z), 0, 0, f.frames, 0, 0, 0, 0, 0) }
            if let beats = o.looper { if t.looper == true { for c in t.clips where !c.mute { if let m = c.media, media(m, core, store) { sl_clip(h, id, Int32(m), 0, c.offset, Int64(beats * spb), c.gain, 96, 96, 1, c.loop > 0 ? c.loop : c.length) } } }; continue }
            for c in t.clips where !c.mute && audible && !ice {
                if let pt = o.pattern { if pt.track != t.id || pt.clip != c.id { continue } }
                if c.isMidi { notes(c, id, h, o.pattern != nil) }
                else if !c.comp.isEmpty && !c.takes.isEmpty {
                    for (k, s) in c.comp.enumerated() { guard let tk = c.takes.first(where: { $0.id == s.take }), media(tk.media, core, store), let f = store[tk.media] else { continue }
                        let x: Int64 = 240, a = max(0, s.from - (k > 0 ? x : 0), -tk.offset), e = min(s.to + (k + 1 < c.comp.count ? x : 0), c.length, f.frames - tk.offset); guard e > a else { continue }
                        sl_clip(h, id, Int32(tk.media), c.start + Double(a) / spb, tk.offset + a, e - a, c.gain, k == 0 ? max(c.fadeIn, 96) : x * 2, k + 1 == c.comp.count ? max(c.fadeOut, 96) : x * 2, 1, 0) }
                } else if let m = c.media, media(m, core, store) { sl_clip(h, id, Int32(m), c.start, c.offset, c.length, c.gain, c.fadeIn, c.fadeOut, Int32(c.fadeCurve), c.loop) }
            }
            if o.pattern == nil { for l in t.lanes where l.on && !l.points.isEmpty { if ice, case .param = l.target { continue }; lane(l, t, h) } }
        }
        sl_commit(h); after.forEach { $0() }
        for t in p.tracks + [p.master] { levels(t, h, forceUnsolo: o.soloFree, hideReference: !o.includeReference) }
        sl_gain(h, Int32(Project.outputID), 0)
        if let b = o.looper { sl_loop(h, true, 0, b) } else if let pt = o.pattern, let c = p[track: pt.track]?.clips.first(where: { $0.id == pt.clip }) { sl_loop(h, true, 0, max(1, c.loopBeats > 0 ? c.loopBeats : c.lengthBeats)) } else { sl_loop(h, p.loopOn, p.loopStart, p.loopEnd) }
    }
    static func levels(_ t: Track, _ h: OpaquePointer, forceUnsolo: Bool = false, hideReference: Bool = true) {
        let id = Int32(t.id); sl_gain(h, id, t.gain); sl_pan(h, id, t.pan)
        sl_flags(h, id, t.kind == .reference ? (hideReference || t.mute) : t.mute, forceUnsolo ? false : t.solo, t.polarity, forceUnsolo ? false : t.monitor)
    }
    static func apply(_ i: Insert, _ core: Core, _ store: MediaStore) {
        guard let d = Catalog.byID[i.plugin] else { return }
        if let ir = i.irMedia, let f = store[ir] { sl_ir(core.h, Int32(i.id), f.data, Int32(min(f.frames, 480_000)), Int32(f.channels)) }
        for (k, q) in d.params.enumerated() { sl_param(core.h, Int32(i.id), Int32(k), i.params[q.id] ?? q.def) }
        sl_bypass(core.h, Int32(i.id), i.bypass)
    }
    static func applyPad(_ inst: Int, _ k: Int, _ pad: Pad, _ core: Core, _ store: MediaStore) {
        let m = pad.media ?? pad.drum.map { $0 + DrumRoom.firstID } ?? -1; let ok = m >= 0 && media(m, core, store)
        sl_pad(core.h, Int32(inst), Int32(k), ok ? Int32(m) : -1, pad.v, Int32(pad.v.count))
    }
    static func notes(_ c: Clip, _ id: Int32, _ h: OpaquePointer, _ pattern: Bool) {
        let len = pattern ? (c.loopBeats > 0 ? c.loopBeats : c.lengthBeats) : c.lengthBeats, loop = c.loopBeats > 0 ? c.loopBeats : c.lengthBeats, start = pattern ? 0 : c.start; guard loop > 0.01 else { return }
        var base = 0.0
        while base < len - 1e-6 {
            for n in c.notes where n.beat < loop - 1e-6 && n.beat >= 0 {
                var b = n.beat; let st = c.stepBeats, k = Int((b / st).rounded()); if c.swing > 0 && k % 2 == 1 && abs(b - Double(k) * st) < 0.01 { b += st * Double(c.swing) * 0.66 }
                let at = base + b; if at >= len - 1e-6 { continue }
                sl_note(h, id, start + at, min(n.len, len - at), Int32(min(127, max(0, n.pitch + c.transpose))), min(1, n.vel * powf(10, c.gain / 20)), n.prob)
            }
            base += loop
        }
    }
    static func lane(_ l: Lane, _ t: Track, _ h: OpaquePointer) {
        var ty: Int32 = 0, inst: Int32 = 0, par: Int32 = 0
        switch l.target {
        case .gain: ty = 0
        case .pan: ty = 1
        case .mute: ty = 3
        case .send(let s): guard let k = t.sends.firstIndex(where: { $0.id == s }) else { return }; ty = 4; par = Int32(k + 1)
        case .param(let i, let p): guard let ins = (t.inserts + (t.instrument.map { [$0] } ?? [])).first(where: { $0.id == i }), let k = Catalog.byID[ins.plugin]?.index(p) else { return }; ty = 2; inst = Int32(i); par = Int32(k)
        }
        let s = l.points.sorted { $0.beat < $1.beat }; sl_lane(h, Int32(t.id), ty, inst, par, s.map(\.beat), s.map(\.value), s.map { Int32($0.shape) }, Int32(s.count))
    }
}
