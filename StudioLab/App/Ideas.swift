import Foundation

/// Starting points written as real, editable notes, in the project's key. Each tap gives a new variation.
enum Ideas {
    static let grooves = ["Trap", "Rage", "Drill", "Plugg", "Boom bap", "House", "Jersey", "Reggaeton"]
    static let chords = ["Dark minor", "Sad loop", "Dreamy", "Hopeful", "Tense", "Two chord"]
    static func drums(_ style: String, bar: Double, _ id: () -> Int) -> [Note] {
        var o: [Note] = []; func h(_ b: Double, _ p: Int, _ v: Float, _ pr: Float = 1) { if b < bar * 2 { o.append(Note(id: id(), beat: b, len: 0.12, pitch: 36 + p, vel: min(1, max(0.08, v + Float.random(in: -0.05...0.05))), prob: pr)) } }
        func hats(_ st: Double, _ rolls: Int) { var b = 0.0; while b < bar * 2 { h(b, 5, b.truncatingRemainder(dividingBy: 1) == 0 ? 0.75 : 0.5); b += st }; for _ in 0..<rolls { let s = Double(Int.random(in: 1..<Int(bar * 4))) * 0.5, n = [3, 4, 6].randomElement()!; for i in 0..<n { h(s + Double(i) * 0.5 / Double(n), 5, 0.3 + 0.4 * Float(i) / Float(n)) } } }
        for k in 0..<2 { let x = Double(k) * bar
            switch style {
            case "Trap": h(x, 0, 0.95); h(x + [1.5, 0.75, 1.25].randomElement()!, 0, 0.85); h(x + 2.75, 0, 0.85); if k == 1 { h(x + 3.5, 0, 0.75) }; h(x + 2, 2, 0.9); h(x + 2, 3, 0.65); h(x + 3.75, 6, 0.5, 0.7)
            case "Rage": h(x, 0, 1); h(x + 0.75, 0, 0.9); h(x + 1.5, 0, 0.9); h(x + 2.5, 0, 0.9); h(x + 3.25, 0, 0.85); h(x + 1, 3, 0.95); h(x + 3, 3, 0.95); h(x + 1, 2, 0.8); h(x + 3, 2, 0.8); h(x + 3.5, 6, 0.6)
            case "Drill": h(x, 0, 0.95); h(x + (k == 0 ? 1.5 : 0.75), 0, 0.85); h(x + 2.25, 0, 0.85); h(x + 1.5, 2, 0.9); h(x + (k == 0 ? 3 : 3.5), 2, 0.9); h(x + 0.75, 4, 0.5, 0.7); for i in 0..<6 { h(x + Double(i) * 2 / 3, 5, i % 2 == 0 ? 0.7 : 0.5) }
            case "Plugg": h(x, 0, 0.9); h(x + 1.75, 0, 0.8); h(x + 2.5, 0, 0.8); h(x + 2, 10, 0.9); h(x + 1.25, 7, 0.5, 0.7); h(x + 3.25, 7, 0.45, 0.7); h(x + 3.5, 6, 0.4)
            case "Boom bap": h(x, 0, 0.95); h(x + 0.75, 0, 0.6, 0.8); h(x + 2.5, 0, 0.9); h(x + 1, 2, 0.95); h(x + 3, 2, 0.95); h(x + 3.75, 2, 0.3, 0.6)
            case "House": for i in 0..<4 { h(x + Double(i), 0, 0.95); h(x + Double(i) + 0.5, 6, 0.6) }; h(x + 1, 3, 0.8); h(x + 3, 3, 0.8); h(x + 2.75, 7, 0.4, 0.7)
            case "Jersey": for b in [0, 1, 2, 2.75, 3.5] { h(x + b, 0, 0.95) }; h(x + 1, 3, 0.8); h(x + 3, 3, 0.8); h(x + 1.5, 14, 0.5, 0.7)
            default: for i in 0..<4 { h(x + Double(i), 0, 0.95) }; for b in [0.75, 1.5, 2.75, 3.5] { h(x + b, 2, 0.8) } } }
        switch style { case "Trap": hats(0.5, 2); case "Rage": hats(0.5, 3); case "Plugg": hats(0.5, 1); case "Boom bap": hats(0.5, 0); case "House": hats(0.25, 0); case "Reggaeton", "Jersey": hats(0.5, 0); default: break }
        return o
    }
    private static func deg(_ d: Int, _ base: Int, _ key: Int, _ sc: Int) -> Int { let s = sc == 0 || sc > 6 ? 2 : sc, l = Music.scaleNotes(from: base + key, count: 24, key: key, scale: s); return l[min(23, max(0, d))] }
    static func roots(_ n: String) -> [Int] { switch n { case "Dark minor": return [0, 0, 5, 4]; case "Sad loop": return [0, 5, 2, 6]; case "Dreamy": return [5, 6, 0, 2]; case "Hopeful": return [5, 2, 6, 0]; case "Tense": return [0, 1, 0, 4]; default: return [0, 0, 5, 5] } }
    static func chordNotes(_ n: String, key: Int, scale: Int, bar: Double, _ id: () -> Int) -> [Note] { let st = Int.random(in: 0...2), sev = Bool.random(); return roots(n).enumerated().flatMap { i, r -> [Note] in let ns = ([0, 2, 4] + (sev ? [6] : [])).map { deg(r + $0, 48, key, scale) }.map { $0 > 70 ? $0 - 12 : $0 }, x = Double(i) * bar; switch st { case 0: return ns.map { Note(id: id(), beat: x, len: bar * 0.98, pitch: $0, vel: 0.6) }; case 1: return [0, 1.5, 2.5].flatMap { b in ns.map { Note(id: id(), beat: x + b, len: b == 0 ? 1.3 : 0.8, pitch: $0, vel: b == 0 ? 0.68 : 0.55) } }; default: return (0..<Int(bar * 2)).map { k in Note(id: id(), beat: x + Double(k) * 0.5, len: 0.46, pitch: ns[k % ns.count] + (k >= ns.count * 2 ? 12 : 0), vel: k % 2 == 0 ? 0.7 : 0.55) } } } }
    static func bass(_ n: String, key: Int, scale: Int, bar: Double, _ id: () -> Int) -> [Note] { let rh = [[0, 1.5, 2.75], [0, 0.75, 2.5], [0, 2.5, 3.25], [0]].randomElement()!; return roots(n).enumerated().flatMap { i, r -> [Note] in let p = deg(r, 24, key, scale), x = Double(i) * bar; return rh.enumerated().map { k, b in Note(id: id(), beat: x + b, len: (k + 1 < rh.count ? rh[k + 1] : bar) - b - 0.06, pitch: k > 0 && Int.random(in: 0..<5) == 0 ? p + 12 : p, vel: k == 0 ? 0.95 : 0.82) } } }
    static func melody(_ n: String, key: Int, scale: Int, bar: Double, _ id: () -> Int) -> [Note] { let rh = [[0, 0.75, 1.5, 2.5], [0, 0.5, 1.5, 2, 3], [0, 1, 1.5, 2.75, 3.5], [0.5, 1, 2, 2.5]].randomElement()!; var d = 9; let mot = rh.map { _ in Int.random(in: -2...2) }; return roots(n).enumerated().flatMap { i, r -> [Note] in let x = Double(i) * bar; d = 7 + r % 5; return rh.enumerated().map { k, b in d = min(15, max(5, d + mot[k])); return Note(id: id(), beat: x + b, len: min(1.2, (k + 1 < rh.count ? rh[k + 1] : bar) - b) * 0.92, pitch: deg(d, 48, key, scale), vel: 0.7) } } }
}
extension Session {
    enum Idea { case drums(String), chords(String), bass(String), melody(String) }
    /// Replaces the open pattern with an idea. One undo brings the old notes back.
    func apply(_ i: Idea, clip: Int) { let bar = Double(project.beatsPerBar), k = project.key, sc = project.scale; edit("Idea") { p in func id() -> Int { p.nextID += 1; return p.nextID }; var ns: [Note], bars = 4.0; switch i { case .drums(let s): ns = Ideas.drums(s, bar: bar, id); bars = 2; case .chords(let s): ns = Ideas.chordNotes(s, key: k, scale: sc, bar: bar, id); case .bass(let s): ns = Ideas.bass(s, key: k, scale: sc, bar: bar, id); case .melody(let s): ns = Ideas.melody(s, key: k, scale: sc, bar: bar, id) }; ns = ns.filter { $0.beat < bar * bars }; for t in p.tracks.indices { if let c = p.tracks[t].clips.firstIndex(where: { $0.id == clip }) { p.tracks[t].clips[c].notes = ns; p.tracks[t].clips[c].loopBeats = bar * bars; p.tracks[t].clips[c].lengthBeats = max(p.tracks[t].clips[c].lengthBeats, bar * bars) } } }; Haptic.medium() }
}
