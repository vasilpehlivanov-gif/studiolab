import SwiftUI
import UniformTypeIdentifiers

struct StudioView: View {
    @ObservedObject var s: Session
    @EnvironmentObject var app: AppState
    enum Sheet: Identifiable { case song, add, clip(Int), track(Int), master, export, automation(Int), notes; var id: String { "\(self)" } }
    @State private var sheet: Sheet?
    @State private var mixer = false
    @State private var visual = false
    @State private var midi = false
    @State private var share: ShareItem?
    @State private var picking = false
    @State private var pickRef = false
    @AppStorage("snap") private var snap = 0.25
    @Environment(\.verticalSizeClass) private var vs
    static let snaps: [(String, Double)] = [("Bar", -1), ("Beat", 1), ("1/2", 0.5), ("1/4", 0.25), ("1/8", 0.125), ("Triplet", 1.0 / 3), ("Off", 0)]
    var body: some View {
        VStack(spacing: 0) {
            top
            ZStack(alignment: .bottom) {
                TimelineRep(s: s, snap: snap < 0 ? Double(s.project.beatsPerBar) : snap, add: { sheet = .add }, header: { sheet = .track($0) })
                if s.project.tracks.isEmpty { VStack(spacing: 14) { Text("Add your first track").font(.wide(20)); Text("Import a beat, record your voice, or play drums and synths.").font(.system(size: 15)).foregroundStyle(Color.dim).multilineTextAlignment(.center); BigButton(text: "Add a track", icon: "plus") { sheet = .add }.frame(width: 200) }.padding(30).frame(maxHeight: .infinity) }
                VStack(spacing: 8) { if let c = s.clip, !s.recording { ClipBar(s: s, c: c, open: { sheet = .clip(c.id) }).transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.92))) }; Transport(s: s, live: s.live).background { BeatGlow(live: s.live, on: s.playing) } }.padding(.horizontal, 12).padding(.bottom, 6).animation(.lab, value: s.clipID)
            }
        }
        .sheet(item: $sheet) { x in Group { switch x {
            case .song: SongSheet(s: s).sheetLook()
            case .add: AddTrack(s: s, importAudio: { picking = true }, reference: { pickRef = true }).sheetLook([.large])
            case .clip(let i): ClipSheet(s: s, id: i)
            case .track(let i): ChannelSheet(s: s, id: i).sheetLook()
            case .master: MasterView(s: s).sheetLook()
            case .export: ExportView(s: s).sheetLook()
            case .automation(let i): AutomationView(s: s, id: i).sheetLook()
            case .notes: NotesSheet(s: s).sheetLook() } } }
        .fullScreenCover(isPresented: $visual) { VisualizerView(s: s).preferredColorScheme(.dark) }
        .sheet(item: $share) { ShareSheet(items: $0.items).presentationDetents([.medium, .large]) }
        .background { Color.clear.fileImporter(isPresented: $midi, allowedContentTypes: [.midi]) { if case .success(let u) = $0 { s.importMidi(u) } } }
        .fullScreenCover(isPresented: $mixer) { MixerView(s: s).environmentObject(app).preferredColorScheme(.dark) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff], allowsMultipleSelection: true) { if case .success(let u) = $0 { s.importFiles(u) } }
        .background { Color.clear.fileImporter(isPresented: $pickRef, allowedContentTypes: [.audio]) { if case .success(let u) = $0 { s.importFiles([u], kind: .reference) } } }
        .onReceive(NotificationCenter.default.publisher(for: .openClip)) { if let i = $0.object as? Int { if let t = s.track(of: i), t.playsNotes { s.trackID = t.id; s.clipID = i; withAnimation(.lab) { app.tab = .beat } } else { sheet = .clip(i) } } }
        .onReceive(NotificationCenter.default.publisher(for: .openSheet)) { switch $0.object as? String { case "mixer": mixer = true; case "visual": visual = true; case "master": sheet = .master; case "export": sheet = .export; case "song": sheet = .song; case "add": sheet = .add; case "channel": if let t = s.trackID { sheet = .track(t) }; case "auto": if let t = s.trackID { sheet = .automation(t) }; default: sheet = nil; mixer = false; visual = false } }
        .alert("Match the project to this song?", isPresented: Binding(get: { s.suggestion != nil }, set: { if !$0 { s.suggestion = nil } }), presenting: s.suggestion) { g in Button("Use \(fmt(g.bpm)) BPM\(g.key >= 0 ? " and \(keyName(g.key))" : "")") { s.edit("Match song") { p in p.bpm = g.bpm; if g.key >= 0 { p.key = g.key % 12; p.scale = g.key >= 12 ? 2 : 1; for i in p.tracks.indices { for k in p.tracks[i].inserts.indices where p.tracks[i].inserts[k].plugin == "vox.autopitch" { p.tracks[i].inserts[k].params["key"] = Float(p.key); p.tracks[i].inserts[k].params["scale"] = Float(p.scale) } } } } }; Button("Keep mine", role: .cancel) {} } message: { g in Text("\(g.name) sounds like \(fmt(g.bpm)) BPM\(g.key >= 0 ? " in \(keyName(g.key))" : ""). Grid, delays and AutoPitch will follow it.") }
    }
    private func fmt(_ b: Double) -> String { b == b.rounded() ? "\(Int(b))" : String(format: "%.1f", b) }
    private func keyName(_ k: Int) -> String { Music.noteNames[k % 12] + (k >= 12 ? " minor" : " major") }
    private var top: some View {
        let row = vs == .compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 8)); return row {
            HStack(spacing: 8) {
                IconButton(icon: "chevron.left", label: "Save and close project") { app.close() }
                Button { sheet = .song } label: { VStack(alignment: .leading, spacing: 1) { Text(s.project.name).font(.system(size: 17, weight: .bold)).lineLimit(1); HStack(spacing: 5) { Circle().fill(s.saving ? Color.ice : s.dirty ? Color.warn : Color.ok).frame(width: 6, height: 6); Text(s.saving ? "Saving" : s.dirty ? "Autosaved" : "Saved").contentTransition(.opacity) }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim) }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 44).contentShape(Rectangle()) }.buttonStyle(Press(scale: 0.98))
                IconButton(icon: "arrow.uturn.backward", label: "Undo \(s.undoName)") { s.undo() }.opacity(s.canUndo ? 1 : 0.35).disabled(!s.canUndo)
                IconButton(icon: "arrow.uturn.forward", label: "Redo") { s.redo() }.opacity(s.canRedo ? 1 : 0.35).disabled(!s.canRedo)
                Menu { Button { s.save { if $0 { s.say("Project saved") } } } label: { Label("Save", systemImage: "square.and.arrow.down") }; Button { sheet = .export } label: { Label("Export", systemImage: "square.and.arrow.up") }; Button { sheet = .master } label: { Label("Mastering", systemImage: "dial.high") }; Button { if let t = s.trackID { sheet = .automation(t) } } label: { Label("Automation", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }; Button { sheet = .notes } label: { Label("Lyrics and notes", systemImage: "text.quote") }; Button { visual = true } label: { Label("Visuals", systemImage: "sparkles.tv") }; Button { s.writing.toggle() } label: { Label(s.writing ? "Stop recording automation" : "Record automation live", systemImage: s.writing ? "stop.circle" : "record.circle") }; Button { midi = true } label: { Label("Import MIDI file", systemImage: "pianokeys") }; Button { if let u = s.exportMidi() { share = ShareItem(items: [u]) } } label: { Label("Export MIDI file", systemImage: "square.and.arrow.up.on.square") }; Button { s.addMarker() } label: { Label("Add marker here", systemImage: "bookmark") }; Button { NotificationCenter.default.post(name: .fitTimeline, object: nil) } label: { Label("Fit song to screen", systemImage: "arrow.left.and.right.square") } } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(Circle()) }.glass(Circle(), active: true).accessibilityLabel("More")
            }
            HStack(spacing: 8) {
                Button { sheet = .song } label: { HStack(spacing: 10) { Text("\(s.project.bpm == s.project.bpm.rounded() ? "\(Int(s.project.bpm))" : String(format: "%.1f", s.project.bpm)) BPM"); Text("\(s.project.beatsPerBar)/4"); Text(s.project.keyName) }.font(.num(13, .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 13).frame(height: 36).surface(18).frame(height: 44) }.buttonStyle(Press()).accessibilityLabel("Tempo, meter and key")
                Menu { Picker("Snap", selection: $snap) { ForEach(Self.snaps, id: \.1) { Text($0.0).tag($0.1) } } } label: { Label(Self.snaps.first { $0.1 == snap }?.0 ?? "1/4", systemImage: "rectangle.split.3x1").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 12).frame(height: 36).surface(18).frame(height: 44) }.accessibilityLabel("Grid snap")
                Spacer(minLength: 0)
                Button { mixer = true; Haptic.light() } label: { Label("Mixer", systemImage: "slider.vertical.3").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.ink).padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(LinearGradient.labH)).frame(height: 44) }.buttonStyle(Press())
            }
        }.padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 6)
    }
}
extension Notification.Name { static let openSheet = Notification.Name("openSheet") }

struct Transport: View {
    @ObservedObject var s: Session
    @ObservedObject var live: Live
    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) { Text(Music.bar(live.beat, s.project.beatsPerBar)).font(.num(18, .bold)).monospacedDigit(); Text(Music.time(live.beat * 60 / s.project.bpm)).font(.num(11.5)).foregroundStyle(Color.dim) }.frame(width: 78, alignment: .leading).padding(.leading, 14).accessibilityElement(children: .combine).accessibilityLabel("Position")
            Spacer(minLength: 0)
            btn("backward.end.fill", "Back to start", false) { s.recording ? s.stop() : s.toStart() }
            Button { s.record() } label: { ZStack { Circle().fill(Color.rec.opacity(s.recording ? 0.25 : 0)).frame(width: 58, height: 58).scaleEffect(s.recording ? 1.12 : 0.6).animation(s.recording ? .easeInOut(duration: 0.8).repeatForever() : .default, value: s.recording); Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2.4).frame(width: 46, height: 46); RoundedRectangle(cornerRadius: s.recording ? 6 : 18, style: .continuous).fill(Color.rec).frame(width: s.recording ? 20 : 36, height: s.recording ? 20 : 36).animation(.snap, value: s.recording) }.frame(width: 58, height: 58) }.buttonStyle(Press(scale: 0.88)).accessibilityLabel(s.recording ? "Stop recording" : "Record")
            Button { s.playPause() } label: { Image(systemName: s.playing ? "pause.fill" : "play.fill").font(.system(size: 21, weight: .bold)).contentTransition(.symbolEffect(.replace.downUp)).foregroundStyle(Color.ink).frame(width: 52, height: 52).background(Circle().fill(.white)) }.buttonStyle(Press(scale: 0.88)).accessibilityLabel(s.playing ? "Pause" : "Play")
            btn("repeat", "Loop", s.project.loopOn) { s.toggleCycle() }
            btn("metronome.fill", "Metronome", s.metronome) { s.metronome.toggle(); Haptic.light() }.padding(.trailing, 6)
        }.frame(height: 66).glass(Capsule())
        .overlay(alignment: .top) { if live.counting > 0 { Text("\(live.counting)").font(.wide(74, .heavy)).foregroundStyle(LinearGradient.lab).id(live.counting).transition(.asymmetric(insertion: .scale(scale: 1.7).combined(with: .opacity), removal: .scale(scale: 0.6).combined(with: .opacity))).offset(y: -130).shadow(color: .violet, radius: 24).allowsHitTesting(false) } }.animation(.snap, value: live.counting)
    }
    private func btn(_ i: String, _ l: String, _ on: Bool, _ a: @escaping () -> Void) -> some View { Button(action: a) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(on ? Color.ice : .white.opacity(0.85)).frame(width: 44, height: 50).background { if on { Circle().fill(Color.ice.opacity(0.16)).frame(width: 40, height: 40) } }.contentShape(Rectangle()) }.buttonStyle(Press()).accessibilityLabel(l).accessibilityAddTraits(on ? .isSelected : []) }
}

struct ClipBar: View { @ObservedObject var s: Session; var c: Clip; var open: () -> Void
    @EnvironmentObject var app: AppState
    var body: some View { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 2) {
        if c.isMidi { b("Notes", "pianokeys") { withAnimation(.lab) { app.tab = .beat } } } else { b("Edit", "slider.horizontal.3", false, open) }
        b("Split", "scissors") { s.split(c.id, at: s.live.beat) }; b("Copy", "plus.square.on.square") { s.duplicateClip(c.id) }
        if c.isMidi { b("Edit", "slider.horizontal.3", false, open) } else { b("Loop", "repeat", c.loop > 0) { s.toggleLoop(c.id) } }
        b("Mute", "speaker.slash.fill", c.mute) { s.editClip(c.id, "Mute clip") { $0.mute.toggle() } }; b("Delete", "trash", tint: .rec) { s.deleteClip(c.id) } }.padding(.horizontal, 6) }.frame(height: 62).glass(Capsule()).clipShape(Capsule()) }
    private func b(_ t: String, _ i: String, _ on: Bool = false, tint: Color = .white, _ a: @escaping () -> Void) -> some View { Button(action: a) { VStack(spacing: 4) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).frame(height: 20); Text(t).font(.system(size: 11, weight: .semibold)) }.foregroundStyle(on ? Color.ice : tint).frame(width: 60, height: 54).contentShape(Rectangle()) }.buttonStyle(Press()) }
}

struct AddTrack: View { @ObservedObject var s: Session; var importAudio: () -> Void, reference: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var on = false
    var body: some View { VStack(spacing: 0) { SheetBar(title: "Add a track"); ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 10) {
        row(0, "Import audio", "Beats, samples and stems from Files", "square.and.arrow.down", .ice) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: importAudio) }
        row(1, "Voice or instrument", "Record from the mic or an interface", "mic.fill", .violet) { s.addTrack(.audio) }
        Text("Drum kits").font(.system(size: 15, weight: .bold)).padding(.top, 14); HStack(spacing: 10) { ForEach(0..<3, id: \.self) { k in Button { let t = s.addTrack(.drums, kit: k); s.addPattern(t); dismiss() } label: { VStack(spacing: 10) { Image(systemName: ["square.grid.3x3.fill", "bolt.fill", "opticaldisc.fill"][k]).font(.system(size: 22)).foregroundStyle(LinearGradient.lab); Text(DrumRoom.kits[k]).font(.system(size: 14, weight: .semibold)) }.frame(maxWidth: .infinity).frame(height: 92).surface(20) }.buttonStyle(Press()) } }.arrive(2, on)
        Text("Instruments").font(.system(size: 15, weight: .bold)).padding(.top, 14); LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) { ForEach(PresetStore.shared.synths) { p in Button { let t = s.addTrack(.instrument, synth: p); s.addPattern(t); dismiss() } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(p.name).font(.system(size: 15, weight: .semibold)); Text(p.tag).font(.system(size: 13)).foregroundStyle(Color.dim) }; Spacer() }.padding(.horizontal, 14).frame(height: 58).surface(18) }.buttonStyle(Press()) } }.arrive(3, on)
        Text("Routing").font(.system(size: 15, weight: .bold)).padding(.top, 14); row(4, "Bus", "Group tracks and process them together", "arrow.triangle.merge", .ice) { s.addTrack(.bus) }; row(5, "Return", "A shared reverb or delay you send to", "sparkles", .ice) { s.addTrack(.fxReturn) }; row(6, "Reference song", "Compare against it. Never exported.", "headphones", .ice) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: reference) } }.padding(.horizontal, 20).padding(.bottom, 30) } }.onAppear { on = true } }
    private func row(_ k: Int, _ t: String, _ d: String, _ i: String, _ c: Color, _ a: @escaping () -> Void) -> some View { Button { a(); dismiss() } label: { HStack(spacing: 14) { Image(systemName: i).font(.system(size: 18, weight: .semibold)).foregroundStyle(c).frame(width: 30); VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 16, weight: .semibold)); Text(d).font(.system(size: 13)).foregroundStyle(Color.dim) }; Spacer() }.padding(16).surface(20) }.buttonStyle(Press(scale: 0.98)).arrive(k, on) } }

struct SongSheet: View { @ObservedObject var s: Session; @State private var name = ""
    var body: some View { VStack(spacing: 0) { SheetBar(title: "Song settings"); ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 24) {
        TextField("Song name", text: $name).font(.wide(22)).onSubmit(rename).submitLabel(.done).padding(.vertical, 12).overlay(alignment: .bottom) { Rectangle().fill(LinearGradient.labH).frame(height: 1.5) }
        TempoPicker(bpm: Binding(get: { s.project.bpm }, set: { s.setTempo($0) })); Text("Audio keeps its own speed when the tempo changes. Clips move with the grid.").font(.system(size: 13)).foregroundStyle(Color.dim).padding(.top, -12)
        HStack { Text("Beats per bar"); Spacer(); Stepper("\(s.project.beatsPerBar)/4", value: Binding(get: { s.project.beatsPerBar }, set: { v in s.edit("Meter") { $0.beatsPerBar = v } }), in: 2...7).font(.num(16, .semibold)).fixedSize() }
        KeyPicker(key: Binding(get: { s.project.key }, set: { v in setKey(v, s.project.scale) }), scale: Binding(get: { s.project.scale }, set: { v in setKey(s.project.key, v) }))
        Toggle("Count-in before recording", isOn: $s.countIn); if !s.project.markers.isEmpty { VStack(alignment: .leading, spacing: 8) { Text("Markers").font(.system(size: 15, weight: .bold)); ForEach(s.project.markers) { m in HStack { TextField("Name", text: Binding(get: { m.name }, set: { v in s.edit("Rename marker", key: "mk\(m.id)", sync: .none) { p in if let i = p.markers.firstIndex(where: { $0.id == m.id }) { p.markers[i].name = v } } })); Text("Bar \(Music.bar(m.beat, s.project.beatsPerBar))").font(.num(13)).foregroundStyle(Color.dim); IconButton(icon: "play.fill", label: "Go to \(m.name)") { s.seek(m.beat) }; IconButton(icon: "trash", label: "Delete \(m.name)") { s.edit("Delete marker", sync: .none) { $0.markers.removeAll { $0.id == m.id } } } } } } } }.font(.system(size: 16)).padding(20) } }.onAppear { name = s.project.name }.onDisappear(perform: rename) }
    private func rename() { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { s.edit("Rename", sync: .none) { $0.name = n } } }
    private func setKey(_ k: Int, _ sc: Int) { s.edit("Key", key: "key") { p in p.key = k; p.scale = sc; for i in p.tracks.indices { for j in p.tracks[i].inserts.indices where ["vox.autopitch", "vox.harm"].contains(p.tracks[i].inserts[j].plugin) { p.tracks[i].inserts[j].params["key"] = Float(k); if p.tracks[i].inserts[j].params["scale"] != 10 { p.tracks[i].inserts[j].params["scale"] = Float(sc) } } } } } }
struct NotesSheet: View { @ObservedObject var s: Session; var body: some View { VStack(spacing: 0) { SheetBar(title: "Lyrics and notes"); TextEditor(text: Binding(get: { s.project.notes }, set: { v in s.edit("Notes", key: "notes", sync: .none) { $0.notes = v } })).font(.system(size: 18)).lineSpacing(6).scrollContentBackground(.hidden).padding(.horizontal, 16) } } }

/// Fine control over one clip: edges to the millisecond, fades, gain, pitch, stretch, takes and notes.
struct ClipSheet: View { @ObservedObject var s: Session; var id: Int
    @State private var tab = 0
    @State private var stretch: Float = 0.5
    @State private var semi: Float = 0.5
    var body: some View { if let c = s.clip(id), let t = s.track(of: id) { VStack(spacing: 0) { SheetBar(title: c.name, sub: "On \(t.name)")
        let tabs = c.isMidi ? ["Clip"] : ["Clip", "Time & pitch", "Notes", "Takes"]; if tabs.count > 1 { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(tabs.indices, id: \.self) { i in Pill(text: tabs[i], on: tab == i) { withAnimation(.lab) { tab = i } } } }.padding(.horizontal, 20) } }
        Group { if tab == 2 { PitchEditor(s: s, id: id) } else if tab == 3 { CompView(s: s, id: id) } else { ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 20) { if tab == 0 { main(c) } else { time(c) } }.padding(20) } } }.transition(.opacity) }.sheetLook([.fraction(0.72), .large]) } else { Color.ink } }
    private func ms(_ f: Int64) -> String { let v = Double(f) / s.project.sampleRate * 1000; return v >= 1000 ? String(format: "%.2f s", v / 1000) : String(format: "%.0f ms", v) }
    @ViewBuilder private func main(_ c: Clip) -> some View {
        if !c.isMidi { HStack(spacing: 10) { EdgeView(s: s, c: c, left: true); EdgeView(s: s, c: c, left: false) } }
        nudge("Start", Music.bar(c.start, s.project.beatsPerBar)) { d in s.trim(id, left: true, to: c.start + d) }; nudge("End", Music.bar(c.start + c.beats(s.project), s.project.beatsPerBar)) { d in s.trim(id, left: false, to: c.start + c.beats(s.project) + d) }; nudge("Position", Music.time(c.start * 60 / s.project.bpm)) { d in if let t = s.track(of: id) { s.moveClip(id, to: t.id, start: c.start + d) } }
        ValueSlider(title: "Clip gain", text: String(format: "%+.1f dB", c.gain), n: Binding(get: { (c.gain + 24) / 48 }, set: { v in s.editClip(id, "Clip gain", key: "cg") { $0.gain = v * 48 - 24 } }), reset: 0.5, bipolar: true)
        if !c.isMidi { let m = Float(min(c.length / 2, Int64(s.project.sampleRate * 8))); ValueSlider(title: "Fade in", text: ms(c.fadeIn), n: Binding(get: { sqrtf(Float(c.fadeIn) / m) }, set: { v in s.editClip(id, "Fade in", key: "fi") { $0.fadeIn = Int64(v * v * m) } })); ValueSlider(title: "Fade out", text: ms(c.fadeOut), n: Binding(get: { sqrtf(Float(c.fadeOut) / m) }, set: { v in s.editClip(id, "Fade out", key: "fo") { $0.fadeOut = Int64(v * v * m) } })); HStack { Text("Fade shape").font(.system(size: 14)).foregroundStyle(Color.dim); Spacer(); ForEach(0..<3, id: \.self) { i in Pill(text: ["Linear", "Equal power", "S-curve"][i], on: c.fadeCurve == i) { s.editClip(id, "Fade shape") { $0.fadeCurve = i } } } } }
        else { ValueSlider(title: "Swing", text: "\(Int(c.swing * 100))%", n: Binding(get: { c.swing }, set: { v in s.editClip(id, "Swing", key: "sw") { $0.swing = v } })); HStack { Text("Transpose"); Spacer(); Stepper("\(c.transpose) st", value: Binding(get: { c.transpose }, set: { v in s.editClip(id, "Transpose") { $0.transpose = v } }), in: -24...24).font(.num(15, .semibold)).fixedSize() } }
    }
    private func nudge(_ t: String, _ v: String, _ f: @escaping (Double) -> Void) -> some View { let msb = s.project.bpm / 60000; return HStack(spacing: 6) { VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 13)).foregroundStyle(Color.dim); Text(v).font(.num(16, .semibold)) }; Spacer(); ForEach([-50.0, -5, 5, 50], id: \.self) { d in Button { f(d * msb); Haptic.tick() } label: { Text("\(d > 0 ? "+" : "")\(Int(d))").font(.num(13, .semibold)).frame(width: 46, height: 44) }.buttonStyle(Press()).surface(14, .panel2).accessibilityLabel("\(t) \(Int(d)) milliseconds") } } }
    @ViewBuilder private func time(_ c: Clip) -> some View { let st = pow(2, Double(stretch) * 2 - 1), se = Double((semi * 24 - 12).rounded()), bars = Double(c.length) * st / c.stretch / s.project.spb / Double(s.project.beatsPerBar)
        ValueSlider(title: "Length", text: String(format: "%.1f%%   %.2f bars", st * 100, bars), n: $stretch, reset: 0.5, bipolar: true); HStack { Pill(text: "Fit to whole bars") { let cur = Double(c.length) / c.stretch / s.project.spb / Double(s.project.beatsPerBar), g = max(1, (cur).rounded()) / cur; if g >= 0.5 && g <= 2 { withAnimation(.snap) { stretch = Float((log2(g) + 1) / 2) } } }; Pill(text: "Half") { withAnimation(.snap) { stretch = 0 } }; Pill(text: "Double") { withAnimation(.snap) { stretch = 1 } } }
        ValueSlider(title: "Pitch", text: String(format: "%+.0f semitones", se), n: $semi, reset: 0.5, bipolar: true); Text("Made from your original recording each time, so quality never builds up loss. Pitch here moves formants too. Use the Notes tab to keep the voice natural.").font(.system(size: 13)).foregroundStyle(Color.dim)
        BigButton(text: "Apply", icon: "checkmark", busy: s.task != nil) { s.render(id, "Stretch and pitch") { $0.stretch = st; $0.semitones = se } }; HStack { Pill(text: c.reversed ? "Play forwards" : "Reverse", icon: "backward.fill", on: c.reversed) { s.render(id, "Reverse") { $0.reversed.toggle() } }; if c.source != nil { Pill(text: "Back to original", icon: "arrow.counterclockwise") { s.render(id, "Restore original") { $0.stretch = 1; $0.semitones = 0; $0.reversed = false; $0.pitchEdits = [] }; stretch = 0.5; semi = 0.5 } } }.onAppear { stretch = Float((log2(c.stretch) + 1) / 2); semi = Float((c.semitones + 12) / 24) } }
}
/// Magnified view of a clip edge, 120 ms wide.
struct EdgeView: View { @ObservedObject var s: Session; var c: Clip, left: Bool
    var body: some View { VStack(alignment: .leading, spacing: 6) { Canvas { g, z in guard let m = c.comp.isEmpty ? c.media : c.takes.first?.media, let f = s.media[m] else { return }; let off = c.comp.isEmpty ? c.offset : c.takes.first?.offset ?? 0, edge = left ? off : off + c.length, span = Int64(s.project.sampleRate * 0.12), a = edge - span / 2; var p = Path(); let w = Int(z.width); for x in 0..<w { let q = a + span * Int64(x) / Int64(w); let v = q >= 0 && q < f.frames ? CGFloat(f.data[Int(q) * f.channels]) : 0; let pt = CGPoint(x: CGFloat(x), y: z.height / 2 - v * z.height * 0.46); x == 0 ? p.move(to: pt) : p.addLine(to: pt) }; let ins = CGRect(x: left ? z.width / 2 : 0, y: 0, width: z.width / 2, height: z.height); g.fill(Path(ins), with: .color(.violet.opacity(0.18))); g.stroke(p, with: .color(.ice), lineWidth: 1.2); g.fill(Path(CGRect(x: z.width / 2 - 0.75, y: 0, width: 1.5, height: z.height)), with: .color(.white)) }.frame(height: 84).surface(14).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)); Text(left ? "Start edge" : "End edge").font(.system(size: 12)).foregroundStyle(Color.dim) } } }

struct CompView: View { @ObservedObject var s: Session; var id: Int
    var body: some View { if let c = s.clip(id) { if c.takes.count < 2 { VStack(spacing: 10) { Spacer(); Text("One take so far").font(.wide(18)); Text("Record over this clip again, or turn on Loop and keep going. Each pass lands here as a new take.").font(.system(size: 15)).foregroundStyle(Color.dim).multilineTextAlignment(.center); Spacer() }.padding(30).frame(maxWidth: .infinity) } else {
        VStack(alignment: .leading, spacing: 10) { Text("Swipe across a take to use that part.").font(.system(size: 14)).foregroundStyle(Color.dim).padding(.horizontal, 20); ScrollView { VStack(spacing: 8) { ForEach(c.takes) { t in lane(c, t) } }.padding(.horizontal, 20) }
            HStack { Pill(text: "Play clip", icon: "play.fill") { s.seek(c.start); if !s.playing { s.playPause() } }; Pill(text: "Use one take", icon: "arrow.counterclockwise") { if let l = c.takes.last { s.choose(id, take: l.id, from: 0, to: c.length) } } }.padding(.horizontal, 20).padding(.bottom, 14) }.padding(.top, 10) } } }
    private func lane(_ c: Clip, _ t: Take) -> some View { VStack(alignment: .leading, spacing: 4) { HStack { Circle().fill(Color.track(t.color)).frame(width: 8, height: 8); Text(t.name).font(.system(size: 13, weight: .semibold)); Spacer(); Button("Use all") { s.choose(id, take: t.id, from: 0, to: c.length) }.font(.system(size: 13, weight: .semibold)).frame(height: 32) }
        GeometryReader { g in let w = g.size.width; Canvas { x, z in guard let f = s.media[t.media] else { return }; let n = Int(z.width / 2); for p in c.comp where p.take == t.id { let r = CGRect(x: z.width * CGFloat(p.from) / CGFloat(c.length), y: 0, width: z.width * CGFloat(p.to - p.from) / CGFloat(c.length), height: z.height); x.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(Color.track(t.color).opacity(0.32))) }
            for i in 0..<n { let fr = c.length * Int64(i) / Int64(n), q = Int((t.offset + fr) / Int64(MediaFile.bucket)); guard t.offset + fr >= 0, q * 2 + 1 < f.peaks.count else { continue }; let v = CGFloat(max(f.peaks[q * 2 + 1], -f.peaks[q * 2])), used = c.comp.contains { $0.take == t.id && fr >= $0.from && fr < $0.to }; x.fill(Path(CGRect(x: CGFloat(i) * 2, y: z.height / 2 - v * z.height / 2, width: 1.4, height: max(1, v * z.height))), with: .color(used ? Color.track(t.color) : .white.opacity(0.28))) } }
            .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 6).onEnded { v in let a = Int64(Double(min(v.startLocation.x, v.location.x) / w) * Double(c.length)), b = Int64(Double(max(v.startLocation.x, v.location.x) / w) * Double(c.length)); if b - a > 2400 { withAnimation(.lab) { s.choose(id, take: t.id, from: max(0, a), to: min(c.length, b)) } } }) }.frame(height: 58).surface(12) }.accessibilityElement(children: .combine) }
}

/// Every detected note of a recording. Drag one to move its pitch; the voice keeps its character.
struct PitchEditor: View { @ObservedObject var s: Session; var id: Int
    @State private var notes: [PitchNote] = []
    @State private var sel: Int?
    @State private var from: Float?
    @State private var zoom: CGFloat = 90
    @State private var changed = false
    var body: some View { VStack(spacing: 10) { if notes.isEmpty { Spacer(); if s.task != nil { MiniMark().frame(width: 70, height: 64); Text("Listening for notes").font(.system(size: 16, weight: .semibold)) } else { Text("No clear notes were found").font(.wide(17)); Text("This works on one voice or one instrument at a time.").font(.system(size: 14)).foregroundStyle(Color.dim) }; Spacer() } else {
        ScrollView(.horizontal, showsIndicators: false) { roll }.frame(maxHeight: .infinity)
        if let i = notes.firstIndex(where: { $0.id == sel }) { VStack(spacing: 12) { ValueSlider(title: "Pitch of \(Music.name(Int(notes[i].midi.rounded())))", text: String(format: "%+.2f st", notes[i].shift), n: Binding(get: { (notes[i].shift + 12) / 24 }, set: { notes[i].shift = (($0 * 24 - 12) * 20).rounded() / 20; changed = true }), reset: 0.5, bipolar: true); ValueSlider(title: "Formant", text: String(format: "%+.1f st", notes[i].formant), n: Binding(get: { (notes[i].formant + 6) / 12 }, set: { notes[i].formant = $0 * 12 - 6; changed = true }), reset: 0.5, bipolar: true) }.padding(.horizontal, 20).transition(.move(edge: .bottom).combined(with: .opacity)) }
        HStack { Pill(text: "Snap all to \(s.project.keyName)", icon: "wand.and.stars") { withAnimation(.lab) { for i in notes.indices { notes[i].shift = target(notes[i].midi) - notes[i].midi } }; changed = true }; Pill(text: "Reset") { withAnimation(.lab) { for i in notes.indices { notes[i].shift = 0; notes[i].formant = 0 } }; changed = true }; Spacer() }.padding(.horizontal, 20)
        BigButton(text: "Apply", icon: "checkmark", busy: s.task != nil) { let n = notes; s.render(id, "Edit notes") { $0.pitchEdits = n }; changed = false }.opacity(changed ? 1 : 0.4).disabled(!changed).padding(.horizontal, 20).padding(.bottom, 12) } }.padding(.top, 8).animation(.lab, value: sel)
        .onAppear { if let c = s.clip(id), !c.pitchEdits.isEmpty { notes = c.pitchEdits } else { s.detectNotes(id) { n in withAnimation(.lab) { notes = n } } } } }
    private func target(_ m: Float) -> Float { let r = Int(m.rounded()); for d in 0..<7 { for q in [r - d, r + d].sorted(by: { abs(Float($0) - m) < abs(Float($1) - m) }) where Music.inScale(q, key: s.project.key, scale: s.project.scale) { return Float(q) } }; return Float(r) }
    private func block(_ n: PitchNote, _ hi: Int, _ rh: CGFloat) -> some View {
        let on = sel == n.id, w: CGFloat = max(10, CGFloat(n.to - n.from) * zoom - 2), x: CGFloat = 34 + CGFloat(n.from) * zoom, y: CGFloat = (CGFloat(hi) - CGFloat(n.midi + n.shift)) * rh
        let cs: [Color] = on ? [.white, .ice] : [Color.ice.opacity(0.9), Color.violet.opacity(0.9)]
        return RoundedRectangle(cornerRadius: 5, style: .continuous).fill(LinearGradient(colors: cs, startPoint: .leading, endPoint: .trailing)).frame(width: w, height: max(14, rh * 0.86)).offset(x: x, y: y).onTapGesture { sel = n.id; Haptic.tick() }
            .gesture(DragGesture(minimumDistance: 3).onChanged { v in shift(n.id, v.translation.height, rh) }.onEnded { _ in from = nil }).accessibilityLabel(Music.name(Int((n.midi + n.shift).rounded())))
    }
    private func shift(_ id: Int, _ dy: CGFloat, _ rh: CGFloat) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }; if from == nil { from = notes[i].shift; sel = id }
        let raw: Float = (from ?? 0) - Float(dy / rh), sn: Float = target(notes[i].midi + raw) - notes[i].midi, q: Float = abs(sn - raw) < 0.28 ? sn : raw
        if q == sn && notes[i].shift != sn { Haptic.tick() }; notes[i].shift = min(12, max(-12, q)); changed = true
    }
    private var roll: some View { let ps = notes.map { $0.midi + $0.shift }, lo = Int((ps.min() ?? 50).rounded()) - 3, hi = Int((ps.max() ?? 70).rounded()) + 3, rows = CGFloat(hi - lo + 1), end = notes.map(\.to).max() ?? 1
        return GeometryReader { g in let rh = g.size.height / rows; ZStack(alignment: .topLeading) { ForEach(lo...hi, id: \.self) { m in let y = CGFloat(hi - m) * rh; Rectangle().fill(Music.inScale(m, key: s.project.key, scale: s.project.scale) ? .white.opacity(0.05) : .clear).frame(height: rh - 1).offset(y: y); if rh > 11 { Text(Music.name(m)).font(.num(9)).foregroundStyle(Color.faint).offset(x: 4, y: y + rh / 2 - 6) } }
            ForEach(notes) { n in block(n, hi, rh) } } }.frame(width: 50 + CGFloat(end) * zoom).contentShape(Rectangle()).simultaneousGesture(MagnificationGesture().onChanged { zoom = min(400, max(24, 90 * $0)) }) }
}
