import Foundation

struct ProjectInfo: Identifiable, Equatable {
    var id: UUID, url: URL, name: String, modified: Date, seconds: Double, bpm: Double, key: String, tracks: Int, pinned: Bool, recovered: Bool, colors: [Int], art: [Float], size: Int64
}

/// A project is a folder: manifest.json, Media, Backups. Edits go to autosave.json; the manifest only changes on a real save.
final class ProjectStore: ObservableObject {
    static let shared = ProjectStore()
    static let ext = "studiolab"
    @Published private(set) var projects: [ProjectInfo] = []
    @Published var ready = false
    private let q = DispatchQueue(label: "studiolab.store", qos: .userInitiated)
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    func refresh(_ done: (() -> Void)? = nil) {
        q.async {
            let u = (try? FileManager.default.contentsOfDirectory(at: Files.projects, includingPropertiesForKeys: nil)) ?? []
            let l = u.filter { $0.pathExtension == Self.ext }.compactMap(Self.info).sorted { ($0.pinned ? 1 : 0, $0.modified) > ($1.pinned ? 1 : 0, $1.modified) }
            DispatchQueue.main.async { self.projects = l; self.ready = true; done?() }
        }
    }
    static func info(_ u: URL) -> ProjectInfo? {
        guard let p = try? read(u.appendingPathComponent("manifest.json")) else { return nil }
        let rec = FileManager.default.fileExists(atPath: u.appendingPathComponent("autosave.json").path)
        var art: [Float] = []
        if let big = p.media.max(by: { $0.frames < $1.frames }), let d = try? Data(contentsOf: u.appendingPathComponent("Media/\(big.file).peaks"), options: .mappedIfSafe), d.count >= 8 * 40 { d.withUnsafeBytes { b in let f = b.bindMemory(to: Float.self), n = f.count / 2; for i in 0..<40 { var m: Float = 0; let a = i * n / 40, e = max(a + 1, (i + 1) * n / 40); for k in a..<e { m = max(m, max(f[k * 2 + 1], -f[k * 2])) }; art.append(m) } } }
        else { let ns = p.tracks.filter(\.playsNotes).flatMap(\.clips), end = max(1, p.endBeat); for i in 0..<40 { let a = end * Double(i) / 40, b = end * Double(i + 1) / 40; let c = ns.reduce(0) { t, cl in t + cl.notes.filter { let x = cl.start + $0.beat; return x < b && x + 0.5 >= a }.count }; art.append(ns.isEmpty ? 0.12 : min(1, 0.15 + Float(c) / 14)) } }
        var size: Int64 = 0; if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey]) { for case let f as URL in e { size += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } }
        return ProjectInfo(id: p.id, url: u, name: p.name, modified: p.modified, seconds: p.seconds, bpm: p.bpm, key: p.keyName, tracks: p.tracks.filter(\.isSource).count, pinned: p.pinned, recovered: rec, colors: Array(p.tracks.filter(\.isSource).map(\.color).prefix(4)), art: art, size: size)
    }
    static func read(_ u: URL) throws -> Project {
        let d = try Data(contentsOf: u)
        struct Head: Codable { var schema: Int }
        if let h = try? decoder.decode(Head.self, from: d), h.schema > Project.currentSchema { throw StudioError.project("This project was made with a newer STUDIOLAB. Update the app to open it. Nothing was changed.") }
        return try decoder.decode(Project.self, from: d)
    }
    static func create(_ p: Project) throws -> URL {
        let u = Files.free(Files.projects.appendingPathComponent(Files.safe(p.name)).appendingPathExtension(ext))
        try FileManager.default.createDirectory(at: u.appendingPathComponent("Media"), withIntermediateDirectories: true); try save(p, to: u); return u
    }
    /// Validates the new manifest before replacing the old one, and keeps the old one as a backup.
    static func save(_ p: Project, to u: URL) throws {
        let d = try encoder.encode(p); _ = try decoder.decode(Project.self, from: d)
        let m = u.appendingPathComponent("manifest.json"), b = u.appendingPathComponent("Backups"), fm = FileManager.default
        if fm.fileExists(atPath: m.path) {
            try? fm.createDirectory(at: b, withIntermediateDirectories: true)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; f.locale = Locale(identifier: "en_US_POSIX"); let t = b.appendingPathComponent(f.string(from: Date()) + ".json"); if !fm.fileExists(atPath: t.path) { try? fm.copyItem(at: m, to: t) }
            let old = backups(u); for x in old.dropFirst(20) { try? fm.removeItem(at: x) }
        }
        do { try d.write(to: m, options: .atomic) } catch { throw StudioError.project("STUDIOLAB couldn't save. Free up some storage and try again. Your last saved version is untouched.") }
        try? fm.removeItem(at: u.appendingPathComponent("autosave.json"))
    }
    static func autosave(_ p: Project, to u: URL) { if let d = try? encoder.encode(p) { try? d.write(to: u.appendingPathComponent("autosave.json"), options: .atomic) } }
    static func backups(_ u: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: u.appendingPathComponent("Backups"), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent } }

    func edit(_ i: ProjectInfo, _ f: @escaping (inout Project) -> Void) { q.async { if var p = try? Self.read(i.url.appendingPathComponent("manifest.json")) { f(&p); try? Self.save(p, to: i.url) }; self.refresh() } }
    func rename(_ i: ProjectInfo, _ n: String) { let t = n.trimmingCharacters(in: .whitespaces); if !t.isEmpty { edit(i) { $0.name = t } } }
    func duplicate(_ i: ProjectInfo) { q.async { let u = Files.free(i.url); try? FileManager.default.copyItem(at: i.url, to: u); if var p = try? Self.read(u.appendingPathComponent("manifest.json")) { p.id = UUID(); p.name += " copy"; p.modified = Date(); p.pinned = false; try? Self.save(p, to: u) }; self.refresh() } }
    func delete(_ i: ProjectInfo) { projects.removeAll { $0.id == i.id }; q.async { try? FileManager.default.removeItem(at: i.url); self.refresh() } }
    func discardRecovery(_ i: ProjectInfo) { q.async { try? FileManager.default.removeItem(at: i.url.appendingPathComponent("autosave.json")); self.refresh() } }
    /// Zips the whole project so it can be shared or stored anywhere.
    func package(_ i: ProjectInfo, _ done: @escaping (URL?) -> Void) { q.async { var out: URL?, e: NSError?; NSFileCoordinator().coordinate(readingItemAt: i.url, options: .forUploading, error: &e) { z in let t = FileManager.default.temporaryDirectory.appendingPathComponent("\(Files.safe(i.name)).studiolab.zip"); try? FileManager.default.removeItem(at: t); if (try? FileManager.default.copyItem(at: z, to: t)) != nil { out = t } }; DispatchQueue.main.async { done(out) } } }
    func importPackage(_ u: URL, _ done: @escaping (String?) -> Void) { q.async { let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }; var m: String?; do { var p = try Self.read(u.appendingPathComponent("manifest.json")); let t = Files.free(Files.projects.appendingPathComponent(u.lastPathComponent)); try FileManager.default.copyItem(at: u, to: t); p.id = UUID(); try Self.save(p, to: t) } catch { m = (error as? StudioError)?.errorDescription ?? "That folder isn't a STUDIOLAB project." }; self.refresh { done(m) } } }
}

/// Opens a project off the main thread and reports real progress for the loading screen.
final class ProjectLoader {
    struct Loaded { let project: Project; let url: URL; let media: MediaStore; let core: Core; let missing: [String]; let recovered: Bool }
    var cancelled = false
    func load(_ url: URL, recover: Bool, step: @escaping (Double, String) -> Void, done: @escaping (Result<Loaded, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            func say(_ p: Double, _ t: String) { DispatchQueue.main.async { step(p, t) } }
            do {
                say(0.04, "Reading the project")
                let auto = url.appendingPathComponent("autosave.json"); var p: Project, rec = false
                if recover, let a = try? ProjectStore.read(auto) { p = a; rec = true } else { p = try ProjectStore.read(url.appendingPathComponent("manifest.json")); try? FileManager.default.removeItem(at: auto) }
                let store = MediaStore(url); var missing: [String] = []; let total = max(1, p.media.reduce(0) { $0 + $1.frames }); var got: Int64 = 0
                for m in p.media { if self.cancelled { throw StudioError.cancelled }; say(0.08 + 0.52 * Double(got) / Double(total), "Loading \(m.name)"); do { let f = try store.open(m); f.prefetch(0, 48000 * 8) } catch { missing.append(m.name) }; got += m.frames }
                say(0.62, "Tuning the drums"); for t in p.tracks { for d in t.pads.compactMap(\.drum) { _ = DrumRoom.shot(d) } }
                let core = Core(rate: p.sampleRate); let fx = p.tracks.flatMap(\.inserts) + p.master.inserts
                say(0.70, fx.isEmpty ? "Building the mixer" : "Warming up \(fx.count) effects")
                if self.cancelled { throw StudioError.cancelled }
                Compiler.build(p, core: core, media: store); say(0.88, "Checking the signal path")
                var l = [Float](repeating: 0, count: 512), r = l; for _ in 0..<8 { sl_render(core.h, &l, &r, 512) }
                say(0.94, "Starting audio"); let out = Loaded(project: p, url: url, media: store, core: core, missing: missing, recovered: rec)
                DispatchQueue.main.async { done(.success(out)) }
            } catch { DispatchQueue.main.async { done(.failure(error)) } }
        }
    }
}
