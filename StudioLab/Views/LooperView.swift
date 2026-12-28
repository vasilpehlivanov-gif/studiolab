import SwiftUI

/// Six live layers that always start and end together. Each layer is a real track, so a loop session can become a song.
final class LooperBrain: ObservableObject {
    enum State: Equatable { case empty, waiting, recording, playing, muted }
    @Published var active: Int?
    @Published var phase = State.empty
    @Published var peaks: [Float] = []
    let s: Session
    private var rec: Recorder?, timer: Timer?, file = "", media = 0
    init(_ s: Session) { self.s = s }
    var layers: [Track] { s.project.tracks.filter { $0.looper == true } }
    func layer(_ i: Int) -> Track? { layers.first { $0.name == "Layer \(i + 1)" } }
    func state(_ i: Int) -> State { if active == i { return phase }; guard let t = layer(i), !t.clips.isEmpty else { return .empty }; return t.mute ? .muted : .playing }
    func tap(_ i: Int) {
        switch state(i) {
        case .empty: arm(i)
        case .waiting: cancel()
        case .recording: break
        case .playing, .muted: if let t = layer(i) { s.toggle(t.id, \.mute, "Mute layer") } }
    }
    private func arm(_ i: Int) {
        guard active == nil else { return }
        guard AudioHost.micAllowed else { AudioHost.askMic { ok in if ok { self.arm(i) } else { self.s.say("Allow the microphone for STUDIOLAB in Settings to record loops.") } }; return }
        do {
            if !AudioHost.shared.hasMic { try AudioHost.shared.start(s.core, mic: true) }
            guard AudioHost.shared.hasMic else { s.say("No microphone was found."); return }
            if AudioHost.shared.info.speaker { s.say("Headphones keep the other loops out of your recording.") }
            media = s.freshID(); file = "\(media)-Loop.wav"; let r = try Recorder(core: s.core, url: s.media.folder.appendingPathComponent(file), stereo: false); rec = r; r.begin()
            if !s.playing { s.seek(0); s.playPause() }
            sl_record(s.core.h, true); active = i; phase = .waiting; peaks = []; Haptic.medium()
            timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.poll() }
        } catch { s.say(error.localizedDescription) }
    }
    private func poll() {
        guard let r = rec, let i = active else { return }; let st = sl_take_start(s.core.h); guard st >= 0 else { return }
        if !s.playing { cancel(); return }
        let spb = s.project.spb, len = Int64(s.looperBeats * spb), lead = Int64((s.looperBeats - st).truncatingRemainder(dividingBy: s.looperBeats) * spb), comp = AudioHost.shared.compensation(s.core.rate), pk = r.livePeaks, have = Int64(pk.count / 2 * MediaFile.bucket)
        if have > lead && phase == .waiting { phase = .recording; Haptic.heavy() }
        if phase == .recording { let a = Int(lead / Int64(MediaFile.bucket)) * 2; peaks = a < pk.count ? Array(pk[a...]) : [] }
        guard have >= lead + len + comp + 512 else { return }
        sl_record(s.core.h, false); stopTimer(); rec = nil; let file = self.file, id = media
        r.finish { [weak self] n, e in guard let self else { return }; let ref = MediaRef(id: id, file: file, name: "Loop", frames: n, channels: 1)
            do { _ = try self.s.media.open(ref) } catch { self.s.say(error.localizedDescription); self.active = nil; return }
            self.s.edit("Record loop") { p in p.media.append(ref); let t: Int; if let x = p.tracks.first(where: { $0.looper == true && $0.name == "Layer \(i + 1)" }) { t = x.id } else { t = Session.insertTrack(&p, .audio, name: "Layer \(i + 1)"); p[track: t]?.looper = true; p[track: t]?.color = i }; let c = Clip(id: p.newID(), name: "Layer \(i + 1)", start: 0, media: id, offset: lead + comp, length: len, loop: len); p[track: t]?.clips.append(c) }
            withAnimation(.lab) { self.active = nil; self.phase = .empty }; Haptic.success() }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }
    func cancel() { guard let r = rec else { return }; sl_record(s.core.h, false); stopTimer(); rec = nil; active = nil; phase = .empty; let u = s.media.folder.appendingPathComponent(file); r.finish { _, _ in try? FileManager.default.removeItem(at: u) } }
    func clear(_ i: Int) { if let t = layer(i) { s.edit("Clear layer") { p in p.tracks.removeAll { $0.id == t.id } }; Haptic.medium() } }
    func overdub(_ i: Int) { arm(i) }
}

struct LooperView: View {
    @ObservedObject var s: Session
    @StateObject private var b: LooperBrain
    @Environment(\.dismiss) private var dismiss
    @State private var on = false
    init(s: Session) { self.s = s; _b = StateObject(wrappedValue: LooperBrain(s)) }
    private var bars: Int { s.project.looperBars ?? 2 }
    var body: some View {
        VStack(spacing: 16) {
            HStack { IconButton(icon: "chevron.down", label: "Close Looper") { b.cancel(); dismiss() }; Text("Looper").font(.wide(22)); Spacer(); Menu { ForEach([1, 2, 4, 8], id: \.self) { n in Button("\(n) bar\(n > 1 ? "s" : "")") { setBars(n) } } } label: { Text("\(bars) bar\(bars > 1 ? "s" : "")").font(.num(14, .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 36).surface(18).frame(height: 44) }.disabled(!b.layers.isEmpty) }.padding(.horizontal, 14)
            Ring(s: s, live: s.live, b: b).frame(maxHeight: 250).arrive(0, on)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) { ForEach(0..<6, id: \.self) { i in LayerPad(s: s, live: s.live, b: b, i: i).arrive(i + 1, on) } }.padding(.horizontal, 14)
            Text(hint).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dim).multilineTextAlignment(.center).contentTransition(.opacity).animation(.easeInOut, value: hint).padding(.horizontal, 24).frame(minHeight: 40)
            Spacer(minLength: 0)
            HStack(spacing: 12) { IconButton(icon: s.metronome ? "metronome.fill" : "metronome", label: "Metronome", on: s.metronome, size: 54) { s.metronome.toggle() }; BigButton(text: s.playing ? "Stop" : "Play", icon: s.playing ? "stop.fill" : "play.fill") { if s.playing { b.cancel(); s.pause(); s.seek(0) } else { s.playPause() } }; Button { send() } label: { VStack(spacing: 2) { Image(systemName: "arrow.up.right.square").font(.system(size: 19, weight: .semibold)); Text("To song").font(.system(size: 11, weight: .semibold)) }.frame(width: 66, height: 54) }.buttonStyle(Press()).surface(18).disabled(b.layers.isEmpty).opacity(b.layers.isEmpty ? 0.4 : 1) }.padding(.horizontal, 14).padding(.bottom, 10)
        }.background(Color.ink.ignoresSafeArea()).overlay(alignment: .top) { Toast(s: s) }.onAppear { on = true; s.setLooping(true) }.onDisappear { b.cancel(); s.setLooping(false) }
    }
    private var hint: String { switch b.phase { case .waiting where b.active != nil: return "Get ready. Recording starts when the ring comes round."; case .recording where b.active != nil: return "Recording. It will loop by itself."; default: return b.layers.isEmpty ? "Tap a pad to record your first layer." : "Tap to mute. Hold for more." } }
    private func setBars(_ n: Int) { s.edit("Loop length") { $0.looperBars = n }; Haptic.tick() }
    /// Layers become ordinary tracks, repeated for sixteen bars from the playhead's bar.
    private func send() { b.cancel(); let start = 0.0; s.setLooping(false); s.edit("Loops to song") { p in let end = Double(16 * p.beatsPerBar) * p.spb; for i in p.tracks.indices where p.tracks[i].looper == true { p.tracks[i].looper = nil; p.tracks[i].name = "Loop \(p.tracks[i].name.dropFirst(6))"; for c in p.tracks[i].clips.indices { p.tracks[i].clips[c].start = start; p.tracks[i].clips[c].length = Int64(end) } } }; s.say("Your loops are on the timeline"); Haptic.success(); dismiss() }
    struct Ring: View { @ObservedObject var s: Session; @ObservedObject var live: Live; @ObservedObject var b: LooperBrain
        var body: some View { let L = s.looperBeats, u = (live.beat / L).truncatingRemainder(dividingBy: 1), n = Int(L); Canvas { c, z in let ce = CGPoint(x: z.width / 2, y: z.height / 2), R = min(z.width, z.height) / 2 - 14
            for (k, t) in b.layers.prefix(6).enumerated() { guard let cl = t.clips.first, let m = cl.media, let f = s.media[m] else { continue }; let r0 = R - 26 - Double(k) * 13, col = Color.track(t.color); for i in 0..<120 { let v = Double(i) / 120, q = Int((cl.offset + Int64(v * Double(cl.length))) / Int64(MediaFile.bucket)); guard q >= 0, q * 2 + 1 < f.peaks.count else { continue }; let a = v * 2 * .pi - .pi / 2, h = 1.5 + 10 * Double(max(f.peaks[q * 2 + 1], -f.peaks[q * 2])), hot = abs(v - u) < 0.012 && s.playing; var p = Path(); p.move(to: CGPoint(x: ce.x + cos(a) * (r0 - h / 2), y: ce.y + sin(a) * (r0 - h / 2))); p.addLine(to: CGPoint(x: ce.x + cos(a) * (r0 + h / 2), y: ce.y + sin(a) * (r0 + h / 2))); c.stroke(p, with: .color(t.mute ? .white.opacity(0.14) : hot ? .white : col.opacity(0.85)), style: .init(lineWidth: 2, lineCap: .round)) } }
            c.stroke(Path(ellipseIn: CGRect(x: ce.x - R, y: ce.y - R, width: R * 2, height: R * 2)), with: .color(.white.opacity(0.08)), lineWidth: 9); var arc = Path(); arc.addArc(center: ce, radius: R, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * u), clockwise: false); let rec = b.active != nil && b.phase == .recording; var g = c; g.addFilter(.shadow(color: rec ? .rec : .violet, radius: 10)); g.stroke(arc, with: rec ? .color(.rec) : .conicGradient(Gradient(colors: [.violet, .ice]), center: ce, angle: .degrees(-90)), style: .init(lineWidth: 9, lineCap: .round))
            for i in 0..<n { let a = Double(i) / Double(n) * 2 * .pi - .pi / 2, bar = i % s.project.beatsPerBar == 0; c.fill(Path(ellipseIn: CGRect(x: ce.x + cos(a) * R - (bar ? 3 : 1.6), y: ce.y + sin(a) * R - (bar ? 3 : 1.6), width: bar ? 6 : 3.2, height: bar ? 6 : 3.2)), with: .color(.white.opacity(bar ? 0.95 : 0.5))) } }
            .overlay { VStack(spacing: 0) { Text("\(Int(live.beat.truncatingRemainder(dividingBy: L)) % s.project.beatsPerBar + 1)").font(.wide(52, .heavy)).contentTransition(.numericText()).animation(.snap, value: Int(live.beat)); Text("\(Int(s.project.bpm)) BPM").font(.num(13)).foregroundStyle(Color.dim) } }.accessibilityLabel("Loop position") } }
    struct LayerPad: View { @ObservedObject var s: Session; @ObservedObject var live: Live; @ObservedObject var b: LooperBrain; var i: Int
        var body: some View { let st = b.state(i), c = Color.track(i), t = b.layer(i), u = (live.beat / s.looperBeats).truncatingRemainder(dividingBy: 1); Button { b.tap(i) } label: { ZStack { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(st == .recording ? Color.rec.opacity(0.35) : st == .playing ? c.opacity(0.28) : .white.opacity(0.05)); if st == .playing || st == .recording { GeometryReader { g in Rectangle().fill((st == .recording ? Color.rec : c).opacity(0.3)).frame(width: g.size.width * u) }.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) }; RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(st == .waiting ? Color.rec : st == .empty ? .white.opacity(0.14) : c.opacity(st == .muted ? 0.3 : 0.8), style: .init(lineWidth: st == .waiting ? 2.5 : 1.2, dash: st == .empty ? [6, 6] : []))
            VStack(spacing: 7) { Image(systemName: st == .empty ? "plus" : st == .waiting ? "hourglass" : st == .recording ? "record.circle.fill" : st == .muted ? "speaker.slash.fill" : "waveform").font(.system(size: 25, weight: .bold)).symbolEffect(.pulse, isActive: st == .waiting || st == .recording).contentTransition(.symbolEffect(.replace)); Text(st == .empty ? "Layer \(i + 1)" : st == .waiting ? "Ready" : st == .recording ? "Recording" : st == .muted ? "Muted" : "Looping").font(.system(size: 13, weight: .bold)) }.foregroundStyle(st == .muted || st == .empty ? Color.dim : .white) }.frame(height: 108) }.buttonStyle(Press(scale: 0.92)).animation(.lab, value: st)
            .contextMenu { if let t { Button { b.overdub(i) } label: { Label("Add on top", systemImage: "plus.circle") }; ForEach([0, -4, -8, -14] as [Float], id: \.self) { d in Button("Volume \(d == 0 ? "full" : "\(Int(d)) dB")") { s.setGain(t.id, d) } }; Button(role: .destructive) { b.clear(i) } label: { Label("Clear layer", systemImage: "trash") } } }.accessibilityLabel("Layer \(i + 1)") } }
}
