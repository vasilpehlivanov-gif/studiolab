import SwiftUI

@main
struct StudioLabApp: App {
    @StateObject private var app = AppState.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene { WindowGroup { RootView().environmentObject(app).preferredColorScheme(.dark).tint(.violet).onChange(of: phase) { _, p in if p != .active { app.session?.autosaveNow() } else if app.session != nil { AudioHost.shared.read() } }.onOpenURL { u in if u.pathExtension == ProjectStore.ext { ProjectStore.shared.importPackage(u) { app.alert = $0 } } } } }
}

final class AppState: ObservableObject {
    static let shared = AppState()
    enum Tab: Int, CaseIterable { case studio, vocal, beat, library, projects
        var name: String { ["Studio", "Vocal", "Beat Lab", "Library", "Projects"][rawValue] }
        var icon: String { ["waveform", "mic.fill", "square.grid.3x3.fill", "square.stack.fill", "folder.fill"][rawValue] } }
    struct Opening { var info: ProjectInfo; var progress = 0.0; var step = "Opening"; var ready = false }
    @Published var splash = true
    @Published var welcome = !UserDefaults.standard.bool(forKey: "welcomed")
    @Published var tab = Tab.projects
    @Published var session: Session?
    @Published var opening: Opening?
    @Published var closing = false
    @Published var alert: String?
    @Published var recoverAsk: ProjectInfo?
    private var loader: ProjectLoader?, loaded: ProjectLoader.Loaded?

    init() { UserDefaults.standard.register(defaults: ["haptics": true, "lowLatency": true, "metroLevel": -10.0, "countIn": true, "startSound": true]); ProjectStore.shared.refresh() }
    func open(_ i: ProjectInfo, recover: Bool? = nil) {
        if session?.url == i.url { withAnimation(.lab) { tab = .studio }; return }
        if i.recovered && recover == nil { recoverAsk = i; return }
        let go = { withAnimation(.easeInOut(duration: 0.3)) { self.opening = Opening(info: i) }; let l = ProjectLoader(); self.loader = l
            l.load(i.url, recover: recover ?? false, step: { p, t in self.opening?.progress = p; self.opening?.step = t }, done: { r in
                switch r { case .success(let x): self.loaded = x; do { try AudioHost.shared.start(x.core, mic: AudioHost.micAllowed) } catch { self.alert = error.localizedDescription }; self.opening?.progress = 1; self.opening?.ready = true
                case .failure(let e): withAnimation(.lab) { self.opening = nil }; if case StudioError.cancelled = e {} else { self.alert = e.localizedDescription } } }) }
        if session != nil { close(then: go) } else { go() }
    }
    /// Called when the loading screen has finished its exit.
    func arrive() { guard let x = loaded else { return }; loaded = nil; loader = nil; let s = Session(x); s.begin(); session = s; tab = .studio; withAnimation(.easeOut(duration: 0.35)) { opening = nil } }
    func cancelOpen() { loader?.cancelled = true; withAnimation(.lab) { opening = nil }; loader = nil; loaded = nil }
    func close(then: (() -> Void)? = nil) { guard let s = session else { then?(); return }; if s.recording { s.stop() }; s.pause(); withAnimation(.lab) { closing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { s.save { ok in if !ok { withAnimation { self.closing = false }; self.alert = s.toast; return }; s.end(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.lab) { self.session = nil; self.tab = .projects; self.closing = false }; ProjectStore.shared.refresh(); then?() } } } }
    func create(_ p: Project) { do { let u = try ProjectStore.create(p); if let i = ProjectStore.info(u) { ProjectStore.shared.refresh(); open(i) } } catch { alert = error.localizedDescription } }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            if !app.splash { Shell().transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94)), removal: .opacity)) }
            if let o = app.opening { LoadingScreen(name: o.info.name, colors: o.info.colors, art: o.info.art, progress: o.progress, step: o.step, ready: o.ready, cancel: app.cancelOpen, done: app.arrive).transition(.opacity).zIndex(5) }
            if app.closing { ZStack { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(); VStack(spacing: 18) { MiniMark().frame(width: 74, height: 68); Text("Saving your project").font(.system(size: 16, weight: .semibold)) } }.transition(.opacity).zIndex(6) }
            if app.welcome && !app.splash { Welcome { UserDefaults.standard.set(true, forKey: "welcomed"); withAnimation(.easeInOut(duration: 0.5)) { app.welcome = false } }.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .bottom).combined(with: .opacity))).zIndex(8) }
            if let s = app.session { RecordAura(s: s).zIndex(7) }
            if app.splash { Splash { withAnimation(.easeOut(duration: 0.45)) { app.splash = false } }.transition(.opacity).zIndex(10) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { app.alert != nil }, set: { if !$0 { app.alert = nil } })) { Button("OK") {} } message: { Text(app.alert ?? "") }
        .confirmationDialog("Recover unsaved work?", isPresented: Binding(get: { app.recoverAsk != nil }, set: { if !$0 { app.recoverAsk = nil } }), titleVisibility: .visible, presenting: app.recoverAsk) { i in Button("Open recovered version") { app.open(i, recover: true) }; Button("Open last saved version", role: .destructive) { app.open(i, recover: false) }; Button("Cancel", role: .cancel) {} } message: { i in Text("STUDIOLAB closed before \(i.name) was saved. The recovered version has your latest edits. Your last save is kept in Backups.") }
        .onAppear { Chime.shared.play(); SelfTest.run(app) }
    }
}

struct Shell: View {
    @EnvironmentObject var app: AppState
    @Namespace private var ns
    @State private var keyboard = false
    @Environment(\.verticalSizeClass) private var vs
    private var flat: Bool { vs == .compact }
    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch app.tab {
                case .projects: ProjectsView()
                case .library: LibraryView()
                case .studio: page { StudioView(s: $0) }
                case .vocal: page { VocalView(s: $0) }
                case .beat: page { BeatView(s: $0) }
                }
            }.id(app.tab).transition(.opacity.combined(with: .scale(scale: 0.985))).frame(maxWidth: .infinity, maxHeight: .infinity).safeAreaInset(edge: .bottom) { Color.clear.frame(height: flat ? 48 : 66) }
            if !keyboard { dock.padding(.bottom, 2) }
            if let s = app.session { VStack { Toast(s: s).padding(.top, 6); Spacer() }.allowsHitTesting(true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
    }
    @ViewBuilder private func page<V: View>(@ViewBuilder _ v: (Session) -> V) -> some View { if let s = app.session { v(s) } else { NoProject() } }
    private var dock: some View {
        HStack(spacing: 0) { ForEach(AppState.Tab.allCases, id: \.self) { t in let on = app.tab == t
            Button { Haptic.tick(); withAnimation(.lab) { app.tab = t } } label: { VStack(spacing: 3) { Image(systemName: t.icon).font(.system(size: 19, weight: .semibold)).symbolEffect(.bounce, value: on).frame(height: 23); if !flat { Text(t.name).font(.system(size: 10.5, weight: .semibold)) } }.foregroundStyle(on ? .white : Color.dim).frame(maxWidth: .infinity).frame(height: flat ? 40 : 54).background { if on { Capsule().fill(LinearGradient(colors: [Color.violet.opacity(0.55), Color.ice.opacity(0.28)], startPoint: .bottomLeading, endPoint: .topTrailing)).matchedGeometryEffect(id: "tab", in: ns) } }.contentShape(Rectangle()) }.buttonStyle(Press(scale: 0.92)).accessibilityLabel(t.name).accessibilityAddTraits(on ? .isSelected : []) } }
        .padding(flat ? 2 : 5).glass(Capsule()).frame(maxWidth: 560).padding(.horizontal, 12)
    }
}
struct NoProject: View { @EnvironmentObject var app: AppState
    var body: some View { VStack(spacing: 18) { MiniMark().frame(width: 92, height: 84); Text("No project is open").font(.wide(21)); Text("Open one from Projects, or start something new.").font(.system(size: 15)).foregroundStyle(Color.dim).multilineTextAlignment(.center); BigButton(text: "Go to Projects", icon: "folder.fill") { withAnimation(.lab) { app.tab = .projects } }.frame(width: 230).padding(.top, 8) }.padding(30).frame(maxWidth: .infinity, maxHeight: .infinity) } }
