import SwiftUI
import UniformTypeIdentifiers

struct ProjectsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var store = ProjectStore.shared
    @State private var shown = false
    @State private var new = false
    @State private var settings = false
    @State private var rename: ProjectInfo?
    @State private var text = ""
    @State private var kill: ProjectInfo?
    @State private var backups: ProjectInfo?
    @State private var share: ShareItem?
    @State private var picking = false
    @State private var search = ""
    private var list: [ProjectInfo] { search.isEmpty ? store.projects : store.projects.filter { $0.name.localizedCaseInsensitiveContains(search) } }
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack { HStack(spacing: 0) { Text("STUDIO").font(.wide(17, .heavy)); Text("LAB").font(.wide(17, .light)).foregroundStyle(LinearGradient.lab) }; Spacer(); IconButton(icon: "gearshape.fill", label: "Settings") { settings = true } }.arrive(0, shown)
                VStack(alignment: .leading, spacing: 10) { Text(store.projects.isEmpty ? "Make your\nfirst song." : "Back in\nthe lab.").font(.wide(40, .bold)).lineSpacing(-2).tracking(-0.8).fixedSize(horizontal: false, vertical: true)
                    Text(store.projects.isEmpty ? "Record, tune, produce and master on this iPhone. No account needed." : "Everything here is stored on this iPhone.").font(.system(size: 16)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true) }.padding(.top, 92).arrive(1, shown)
                HStack(spacing: 10) { BigButton(text: "New project", icon: "plus") { new = true }; IconButton(icon: "square.and.arrow.down", label: "Import a project folder", size: 54) { picking = true } }.padding(.top, 24).arrive(2, shown)
                if store.projects.isEmpty && store.ready { Button { app.create(Demo.build()) } label: { HStack(spacing: 14) { MiniMark().frame(width: 44, height: 40); VStack(alignment: .leading, spacing: 3) { Text("Open the demo song").font(.system(size: 17, weight: .bold)); Text("Drums, 808, synths and automation to take apart").font(.system(size: 14)).foregroundStyle(Color.dim).multilineTextAlignment(.leading) }; Spacer(); Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold)) }.padding(16).surface(24) }.buttonStyle(Press(scale: 0.97)).padding(.top, 14).arrive(3, shown) }
                if store.projects.count > 4 { HStack { Image(systemName: "magnifyingglass").foregroundStyle(Color.dim); TextField("Search projects", text: $search).font(.system(size: 16)) }.padding(.horizontal, 14).frame(height: 46).surface(16).padding(.top, 26).arrive(3, shown) }
                if let f = list.first { Card(i: f, big: true, menu: { menu(f) }) { app.open(f) }.padding(.top, 28).arrive(4, shown) }
                LazyVStack(spacing: 10) { ForEach(Array(list.dropFirst().enumerated()), id: \.element.id) { k, i in Card(i: i, big: false, menu: { menu(i) }) { app.open(i) }.arrive(k + 5, shown) } }.padding(.top, 10)
            }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
        }
        .background(alignment: .top) { Aurora { app.session?.live.level ?? 0 }.frame(height: 520).offset(y: -110).opacity(shown ? 1 : 0).animation(.easeIn(duration: 1.1), value: shown).ignoresSafeArea() }
        .onAppear { store.refresh(); DispatchQueue.main.async { shown = true } }
        .sheet(isPresented: $new) { NewProject().sheetLook() }.sheet(isPresented: $settings) { SettingsView().sheetLook() }.sheet(item: $backups) { BackupsView(info: $0).sheetLook([.medium, .large]) }.sheet(item: $share) { ShareSheet(items: $0.items).presentationDetents([.medium, .large]) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, UTType(filenameExtension: ProjectStore.ext) ?? .package]) { r in if case .success(let u) = r { store.importPackage(u) { app.alert = $0 } } }
        .alert("Rename project", isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } })) { TextField("Name", text: $text); Button("Rename") { if let r = rename { store.rename(r, text); if app.session?.url == r.url { app.session?.edit("Rename", sync: .none) { $0.name = text } } } }; Button("Cancel", role: .cancel) {} }
        .confirmationDialog("Delete \(kill?.name ?? "")?", isPresented: Binding(get: { kill != nil }, set: { if !$0 { kill = nil } }), titleVisibility: .visible) { Button("Delete project", role: .destructive) { if let k = kill { if app.session?.url == k.url { app.session?.end(); app.session = nil }; withAnimation(.lab) { store.delete(k) } } } } message: { Text("The project, its recordings and its backups will be removed from this iPhone. This can't be undone.") }
    }
    @ViewBuilder private func menu(_ i: ProjectInfo) -> some View {
        Button { store.edit(i) { $0.pinned.toggle() } } label: { Label(i.pinned ? "Unpin" : "Pin", systemImage: i.pinned ? "pin.slash" : "pin") }
        Button { text = i.name; rename = i } label: { Label("Rename", systemImage: "pencil") }
        Button { store.duplicate(i) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button { backups = i } label: { Label("Backups", systemImage: "clock.arrow.circlepath") }
        Button { store.package(i) { u in if let u { share = ShareItem(items: [u]) } else { app.alert = "The project couldn't be packed. Check your free space." } } } label: { Label("Share project", systemImage: "square.and.arrow.up") }
        Button(role: .destructive) { kill = i } label: { Label("Delete", systemImage: "trash") }
    }
    struct Card<M: View>: View {
        var i: ProjectInfo, big: Bool; @ViewBuilder var menu: () -> M; var open: () -> Void
        @EnvironmentObject var app: AppState
        var body: some View {
            Button(action: open) {
                Group { if big { VStack(alignment: .leading, spacing: 16) { Art(i: i).frame(height: 96); HStack(alignment: .bottom) { info; Spacer(); Image(systemName: "arrow.right").font(.system(size: 17, weight: .bold)).foregroundStyle(Color.ink).frame(width: 46, height: 46).background(Circle().fill(LinearGradient.lab)) } }.padding(18) } else { HStack(spacing: 14) { Art(i: i).frame(width: 74, height: 46); info; Spacer(minLength: 0) }.padding(14) } }.frame(maxWidth: .infinity, alignment: .leading).surface(big ? 30 : 22) }
            .buttonStyle(Press(scale: 0.97)).overlay(alignment: .topTrailing) { Menu { menu() } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(.white.opacity(0.8)).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Actions for \(i.name)").padding(big ? 8 : 4) }.contextMenu { menu() }
        }
        private var info: some View { VStack(alignment: .leading, spacing: 4) { HStack(spacing: 6) { if i.pinned { Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Color.ice) }; Text(i.name).font(big ? .wide(21) : .system(size: 17, weight: .bold)).lineLimit(1) }
            if i.recovered { Label("Unsaved work to recover", systemImage: "exclamationmark.arrow.circlepath").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.warn) } else if app.session?.url == i.url { Label("Open now", systemImage: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ok) }
            Text("\(Int(i.bpm)) BPM   \(i.key)   \(Music.shortTime(i.seconds))").font(.num(12.5)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8); if big { Text(i.modified, format: .relative(presentation: .named)).font(.system(size: 13)).foregroundStyle(Color.faint) } } }
    }
    struct Art: View { var i: ProjectInfo; var body: some View { Canvas { c, s in let n = i.art.count; guard n > 0 else { return }; let w = s.width / CGFloat(n), cs = i.colors.isEmpty ? [0] : i.colors; for k in 0..<n { let h = max(3, CGFloat(i.art[k]) * s.height), r = CGRect(x: CGFloat(k) * w + w * 0.18, y: (s.height - h) / 2, width: w * 0.64, height: h); c.fill(Path(roundedRect: r, cornerRadius: w * 0.32), with: .linearGradient(Gradient(colors: [Color.track(cs[k * cs.count / n]), Color.track(cs[k * cs.count / n]).opacity(0.45)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY))) } }.accessibilityHidden(true) } }
}
struct ShareItem: Identifiable { let id = UUID(); var items: [Any] }
struct ShareSheet: UIViewControllerRepresentable { var items: [Any]; func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }; func updateUIViewController(_ v: UIActivityViewController, context: Context) {} }

struct NewProject: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var bpm = 140.0
    @State private var key = 5
    @State private var scale = 2
    @State private var meter = 4
    @State private var kind = 0
    @State private var taps: [Date] = []
    @State private var on = false
    private let kinds = [("Vocal over a beat", "mic.fill", "Import a beat and record on top"), ("Make a beat", "square.grid.3x3.fill", "Drums, 808 and a synth, ready to play"), ("Podcast", "person.wave.2.fill", "One clean voice track"), ("Empty", "square.dashed", "Start from nothing")]
    var body: some View {
        VStack(spacing: 0) { SheetBar(title: "New project")
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 22) {
                TextField("Song name", text: $name).font(.wide(24)).padding(.vertical, 14).overlay(alignment: .bottom) { Rectangle().fill(LinearGradient.labH).frame(height: 1.5) }.submitLabel(.done).arrive(0, on)
                VStack(spacing: 8) { ForEach(0..<4, id: \.self) { i in Button { withAnimation(.lab) { kind = i }; Haptic.tick() } label: { HStack(spacing: 14) { Image(systemName: kinds[i].1).font(.system(size: 18, weight: .semibold)).frame(width: 28).foregroundStyle(kind == i ? AnyShapeStyle(LinearGradient.lab) : AnyShapeStyle(Color.dim)); VStack(alignment: .leading, spacing: 2) { Text(kinds[i].0).font(.system(size: 16, weight: .semibold)); Text(kinds[i].2).font(.system(size: 13)).foregroundStyle(Color.dim) }; Spacer(); Image(systemName: kind == i ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(kind == i ? Color.ice : Color.faint).contentTransition(.symbolEffect(.replace)) }.padding(14).surface(20, kind == i ? .panel2 : .panel) }.buttonStyle(Press(scale: 0.98)).accessibilityAddTraits(kind == i ? .isSelected : []) } }.arrive(1, on)
                TempoPicker(bpm: $bpm).arrive(2, on)
                HStack { Text("Beats per bar").font(.system(size: 15, weight: .medium)); Spacer(); Stepper("\(meter)/4", value: $meter, in: 2...7).font(.num(16, .semibold)).fixedSize() }.arrive(3, on)
                KeyPicker(key: $key, scale: $scale).arrive(4, on)
            }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 20) }
            BigButton(text: "Create", icon: "sparkles") { let p = make(); dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { app.create(p) } }.padding(.horizontal, 20).padding(.bottom, 14)
        }.onAppear { on = true }
    }
    private func make() -> Project {
        let n = name.trimmingCharacters(in: .whitespaces); var p = Project(); p.name = n.isEmpty ? "Song \(ProjectStore.shared.projects.count + 1)" : n; p.bpm = bpm; p.key = key; p.scale = scale; p.beatsPerBar = meter; p.loopEnd = Double(meter * 4)
        func chain(_ s: String) -> [Insert] { (PresetStore.shared.factory.first { $0.name == s }?.chain ?? []).map { Insert(id: p.newID(), plugin: $0.plugin, params: $0.params.merging($0.plugin == "vox.autopitch" ? ["key": Float(key), "scale": Float(scale)] : [:]) { _, b in b }) } }
        switch kind {
        case 0: _ = Session.insertTrack(&p, .audio, name: "Beat"); let l = Session.insertTrack(&p, .audio, name: "Lead"); let c = chain("Clean Rap"); p[track: l]?.inserts = c; p[track: l]?.preset = "Clean Rap"; let a = Session.insertTrack(&p, .audio, name: "Adlibs"); let d = chain("Adlibs"); p[track: a]?.inserts = d; p[track: a]?.preset = "Adlibs"
        case 1: let d = Session.insertTrack(&p, .drums); let bar = Double(meter); let c = Clip(id: p.newID(), name: "Pattern 1", start: 0, isMidi: true, lengthBeats: bar * 4, loopBeats: bar); p[track: d]?.clips = [c]; let s = PresetStore.shared.synths; _ = Session.insertTrack(&p, .instrument, synth: s.first { $0.tag == "808" }); _ = Session.insertTrack(&p, .instrument, synth: s.first { $0.name == "Plugg Pluck" })
        case 2: let v = Session.insertTrack(&p, .audio, name: "Voice"); let c = chain("Spoken Word"); p[track: v]?.inserts = c; p[track: v]?.preset = "Spoken Word"
        default: break }
        return p
    }
}
struct TempoPicker: View { @Binding var bpm: Double; @State private var taps: [Date] = []; @State private var from: Double?
    var body: some View { HStack(spacing: 14) { VStack(alignment: .leading, spacing: 0) { Text(bpm == bpm.rounded() ? "\(Int(bpm))" : String(format: "%.1f", bpm)).font(.wide(44, .heavy)).contentTransition(.numericText()).monospacedDigit(); Text("BPM, drag to change").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dim) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 2).onChanged { g in if from == nil { from = bpm }; let v = min(300, max(40, ((from ?? bpm) + Double(g.translation.width - g.translation.height) / 4).rounded())); if v != bpm { withAnimation(.snap) { bpm = v }; Haptic.tick() } }.onEnded { _ in from = nil }).accessibilityElement(children: .combine).accessibilityAdjustableAction { bpm = min(300, max(40, bpm + ($0 == .increment ? 1 : -1))) }
        IconButton(icon: "minus", label: "Slower") { withAnimation(.snap) { bpm = max(40, bpm - 1) } }; IconButton(icon: "plus", label: "Faster") { withAnimation(.snap) { bpm = min(300, bpm + 1) } }
        Button { let n = Date(); taps = taps.filter { n.timeIntervalSince($0) < 2.2 } + [n]; Haptic.medium(); if taps.count > 2, let a = taps.first { withAnimation(.snap) { bpm = min(300, max(40, (60 * Double(taps.count - 1) / n.timeIntervalSince(a)).rounded())) } } } label: { Text("Tap").font(.system(size: 16, weight: .bold)).frame(width: 64, height: 54) }.buttonStyle(Press(scale: 0.88)).glass(18, active: true) } } }
struct KeyPicker: View { @Binding var key: Int; @Binding var scale: Int
    private let black: Set<Int> = [1, 3, 6, 8, 10]
    var body: some View { VStack(alignment: .leading, spacing: 12) { HStack(spacing: 4) { ForEach(0..<12, id: \.self) { k in Button { withAnimation(.snap) { key = k }; Haptic.tick() } label: { VStack { Spacer(); Text(Music.noteNames[k]).font(.system(size: 13, weight: .bold)).padding(.bottom, 8) }.foregroundStyle(key == k ? Color.ink : .white).frame(maxWidth: .infinity).frame(height: black.contains(k) ? 48 : 66).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(key == k ? AnyShapeStyle(LinearGradient.lab) : AnyShapeStyle(black.contains(k) ? Color.panel2 : Color.white.opacity(0.13)))) }.buttonStyle(Press(scale: 0.92)).accessibilityLabel(Music.noteNames[k]).accessibilityAddTraits(key == k ? .isSelected : []) } }.frame(height: 66, alignment: .top)
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(0..<Music.scales.count, id: \.self) { i in Pill(text: Music.scales[i], on: scale == i) { withAnimation(.snap) { scale = i } } } } }.scrollClipDisabled() } } }
struct BackupsView: View { var info: ProjectInfo; @EnvironmentObject var app: AppState; @Environment(\.dismiss) private var dismiss
    var body: some View { let b = ProjectStore.backups(info.url); VStack(spacing: 0) { SheetBar(title: "Backups", sub: info.name); if b.isEmpty { Spacer(); Text("A backup is made each time you save.").foregroundStyle(Color.dim); Spacer() } else { List(b, id: \.self) { u in HStack { Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.ice); Text(u.deletingPathExtension().lastPathComponent).font(.num(14)); Spacer(); Button("Restore") { if app.session?.url == info.url { app.session?.restore(u) } else if var p = try? ProjectStore.read(u) { p.modified = Date(); try? ProjectStore.save(p, to: info.url); ProjectStore.shared.refresh() }; dismiss() }.buttonStyle(.bordered) }.listRowBackground(Color.panel) }.scrollContentBackground(.hidden) } } } }

/// An original demo song, written as real notes. Nothing in it is a recording.
enum Demo {
    static func build() -> Project {
        var p = Project(); p.name = "Night Shift"; p.bpm = 146; p.key = 5; p.scale = 2; p.loopEnd = 16
        let sy = PresetStore.shared.synths; func s(_ n: String) -> SynthPreset? { sy.first { $0.name == n } }
        func n(_ b: Double, _ l: Double, _ pt: Int, _ v: Float = 0.8, _ pr: Float = 1) -> Note { Note(id: p.newID(), beat: b, len: l, pitch: pt, vel: v, prob: pr) }
        let dr = Session.insertTrack(&p, .drums, name: "Drums", kit: 0); var d: [Note] = []
        for bar in 0..<2 { let o = Double(bar) * 4; for k in bar == 0 ? [0, 1.5, 2.75] : [0, 0.75, 1.5, 3.25] { d.append(n(o + k, 0.2, 36, 0.95)) }; d.append(n(o + 2, 0.2, 38, 0.9)); d.append(n(o + 2, 0.2, 39, 0.7)); for i in 0..<8 { d.append(n(o + Double(i) * 0.5, 0.1, 41, i % 2 == 0 ? 0.75 : 0.5)) }; if bar == 1 { for i in 0..<6 { d.append(n(o + 3.5 + Double(i) / 12, 0.05, 41, 0.35 + Float(i) * 0.08)) } }; d.append(n(o + 3.5, 0.3, 42, 0.5)); d.append(n(o + 1.25, 0.1, 43, 0.5, 0.6)) }
        func clip(_ t: Int, _ nm: String, _ st: Double, _ len: Double, _ loop: Double, _ ns: [Note]) { let c = Clip(id: p.newID(), name: nm, start: st, isMidi: true, lengthBeats: len, loopBeats: loop, notes: ns); p[track: t]?.clips.append(c) }
        clip(dr, "Main", 16, 48, 8, d); clip(dr, "Hats", 8, 8, 8, d.filter { $0.pitch == 41 })
        let ba = Session.insertTrack(&p, .instrument, name: "808", synth: s("Rage 808")); var b: [Note] = []; for (i, r) in [29, 25, 32, 27].enumerated() { let o = Double(i) * 4; b += [n(o, 1.4, r, 0.95), n(o + 1.5, 1.1, r, 0.85), n(o + 2.75, 1.2, i == 1 ? r + 7 : r, 0.9)] }; clip(ba, "808", 16, 48, 16, b)
        let ld = Session.insertTrack(&p, .instrument, name: "Lead", synth: s("Rage Lead")); var l: [Note] = []; for (i, m) in [[72, 75, 77, 75], [73, 77, 80, 77], [72, 75, 79, 80], [70, 75, 79, 77]].enumerated() { let o = Double(i) * 4; for (k, x) in m.enumerated() { l.append(n(o + [0, 0.75, 1.5, 2.5][k], [0.7, 0.7, 0.9, 1.3][k], x, 0.72)) } }; clip(ld, "Lead", 0, 64, 16, l)
        let pd = Session.insertTrack(&p, .instrument, name: "Pad", synth: s("Super Pad")); var a: [Note] = []; for (i, c) in [[53, 56, 60], [49, 53, 56], [56, 60, 63], [51, 55, 58]].enumerated() { for x in c { a.append(n(Double(i) * 4, 3.95, x, 0.55)) } }; clip(pd, "Chords", 0, 64, 16, a)
        let fx = Session.insertTrack(&p, .fxReturn, name: "Hall"); let hall = Insert(id: p.newID(), plugin: "rev.hall", params: ["mix": 100, "decay": 3.6]); p[track: fx]?.inserts = [hall]
        func set(_ t: Int, _ g: Float, _ pr: String?, _ send: Float?) { p[track: t]?.gain = g; if let pr, let c = PresetStore.shared.factory.first(where: { $0.name == pr }) { let i = c.chain.map { Insert(id: p.newID(), plugin: $0.plugin, params: $0.params) }; p[track: t]?.inserts = i; p[track: t]?.preset = pr }; if let send { let q = Send(id: p.newID(), to: fx, db: send); p[track: t]?.sends = [q] } }
        set(dr, -4, "Punchy Drum Bus", -24); set(ba, -6, "808 Hard", nil); set(ld, -4, "Wide Synth", -14); set(pd, -7, nil, -16)
        let sc = Insert(id: p.newID(), plugin: "comp.side", params: ["thr": -30, "ratio": 5, "rel": 160], keyTrack: dr); p[track: pd]?.inserts = [sc]
        let f = Insert(id: p.newID(), plugin: "flt.lp", params: ["freq": 18000, "slope": 1]); p[track: ld]?.inserts.append(f)
        let sweep = Lane(id: p.newID(), target: .param(insert: f.id, id: "freq"), points: [.init(id: p.newID(), beat: 0, value: 500, shape: 3), .init(id: p.newID(), beat: 16, value: 18000), .init(id: p.newID(), beat: 64, value: 18000)]); p[track: ld]?.lanes = [sweep]
        let m = PresetStore.shared.factory.first { $0.group == "Master" && $0.name == "Punchy" }?.chain ?? []; let mi = m.map { Insert(id: p.newID(), plugin: $0.plugin, params: $0.params) }; p.master.inserts = mi; p.master.preset = "Punchy"
        p.markers = [Marker(id: p.newID(), beat: 0, name: "Intro"), Marker(id: p.newID(), beat: 16, name: "Drop")]; return p
    }
}
