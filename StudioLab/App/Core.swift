import Foundation

struct ParamDesc: Codable, Identifiable, Hashable {
    let id, name: String
    let min, max, def: Float
    let unit: String
    let log: Bool
    let opts: String
    let adv: Bool
    var options: [String] { opts.isEmpty ? [] : opts.components(separatedBy: "|") }
    var isToggle: Bool { options.count == 2 && options[0] == "Off" && options[1] == "On" }
    var isChoice: Bool { !opts.isEmpty }
    func norm(_ v: Float) -> Float { if max <= min { return 0 }; let c = Swift.min(Swift.max(v, min), max); return log && min > 0 ? logf(c / min) / logf(max / min) : (c - min) / (max - min) }
    func value(_ n: Float) -> Float { let c = Swift.min(Swift.max(n, 0), 1); return log && min > 0 ? min * powf(max / min, c) : min + (max - min) * c }
    func text(_ v: Float) -> String {
        if isChoice { let i = Int(v.rounded()); return options.indices.contains(i) ? options[i] : "\(i)" }
        if unit == "AEIOU" { return ["A", "E", "I", "O", "U"][Swift.min(4, Swift.max(0, Int(v.rounded())))] }
        if unit == "Hz" && v >= 1000 { return String(format: v >= 10000 ? "%.1f kHz" : "%.2f kHz", v / 1000) }
        if unit == "ms" && v >= 1000 { return String(format: "%.2f s", v / 1000) }
        let a = abs(v), s = a >= 100 || unit == "%" || unit == "st" || unit == "#" || unit == "bit" ? "%.0f" : a >= 10 ? "%.1f" : "%.2f"
        let n = String(format: s, v == 0 ? 0 : v)
        return unit.isEmpty || unit == "#" ? n : unit == "%" || unit == ":1" || unit == "x" ? n + unit : n + " " + (unit == "us" ? "µs" : unit)
    }
}
struct PluginDesc: Codable, Identifiable, Hashable {
    let no: Int
    let id, name, cat, info: String
    let flags, latency: Int
    let params: [ParamDesc]
    var isAnalyzer: Bool { flags & 2 != 0 }
    var keyed: Bool { flags & 4 != 0 }
    var isInstrument: Bool { flags & 8 != 0 }
    func index(_ p: String) -> Int? { params.firstIndex { $0.id == p } }
}
enum Catalog {
    static let all: [PluginDesc] = (try? JSONDecoder().decode([PluginDesc].self, from: Data(String(cString: sl_catalog()).utf8))) ?? []
    static let effects = all.filter { !$0.isInstrument }
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static let categories = ["Vocal", "Dynamics", "EQ & Filters", "Modulation", "Reverb & Delay", "Distortion", "Creative", "Stereo & Utility", "Analysis"]
    static let icons = ["Vocal": "waveform.and.mic", "Dynamics": "arrow.down.and.line.horizontal.and.arrow.up", "EQ & Filters": "slider.vertical.3", "Modulation": "wave.3.right", "Reverb & Delay": "dot.radiowaves.left.and.right", "Distortion": "bolt.fill", "Creative": "sparkles", "Stereo & Utility": "arrow.left.and.right", "Analysis": "chart.bar.xaxis", "Instrument": "pianokeys"]
}

struct ChainPreset: Codable, Identifiable, Hashable {
    struct Step: Codable, Hashable { var plugin: String; var params: [String: Float]; var bypass: Bool? }
    var name, group, info, source: String
    var tags: [String]
    var chain: [Step]
    var user: Bool?
    var id: String { (user == true ? "u-" : "f-") + group + name }
    var summary: String { chain.compactMap { Catalog.byID[$0.plugin]?.name }.joined(separator: "  ›  ") }
}
struct SynthPreset: Codable, Identifiable, Hashable { var name, tag: String; var params: [String: Float]; var id: String { name } }

final class PresetStore: ObservableObject {
    static let shared = PresetStore()
    private struct File: Codable { var chains: [ChainPreset]; var synths: [SynthPreset] }
    let factory: [ChainPreset]
    let synths: [SynthPreset]
    @Published var user: [ChainPreset] = []
    @Published var favorites: Set<String> { didSet { UserDefaults.standard.set(Array(favorites), forKey: "favorites") } }
    @Published var recent: [String] { didSet { UserDefaults.standard.set(recent, forKey: "recentPlugins") } }
    private let url = Files.support.appendingPathComponent("My Presets.json")
    init() {
        let f = Bundle.main.url(forResource: "presets", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }
        factory = f?.chains ?? []; synths = f?.synths ?? []
        favorites = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])
        recent = UserDefaults.standard.stringArray(forKey: "recentPlugins") ?? []
        user = (try? JSONDecoder().decode([ChainPreset].self, from: Data(contentsOf: url))) ?? []
    }
    var all: [ChainPreset] { user + factory }
    func save(_ p: ChainPreset) { user.removeAll { $0.name == p.name }; user.insert(p, at: 0); write() }
    func remove(_ p: ChainPreset) { user.removeAll { $0.id == p.id }; write() }
    func toggle(_ id: String) { if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) } }
    func used(_ id: String) { recent = Array(([id] + recent.filter { $0 != id }).prefix(12)) }
    private func write() { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try? e.encode(user).write(to: url, options: .atomic) }
}

enum Files {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let support: URL = { let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("STUDIOLAB"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    static let projects: URL = { let u = documents.appendingPathComponent("Projects"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    static let exports: URL = { let u = documents.appendingPathComponent("Exports"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    static func safe(_ s: String) -> String { let t = s.map { $0.isLetter || $0.isNumber || " -_".contains($0) ? $0 : "-" }; let r = String(t).trimmingCharacters(in: .whitespaces); return r.isEmpty ? "Untitled" : String(r.prefix(60)) }
    static func free(_ u: URL) -> URL { var n = 2, r = u; while FileManager.default.fileExists(atPath: r.path) { r = u.deletingLastPathComponent().appendingPathComponent("\(u.deletingPathExtension().lastPathComponent) \(n)").appendingPathExtension(u.pathExtension); n += 1 }; return r }
}
