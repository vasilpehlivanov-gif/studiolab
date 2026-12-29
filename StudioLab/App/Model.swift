import Foundation

// The project document. Everything here is Codable and versioned; plugin parameters are stored by their stable text id.

enum TrackKind: String, Codable, CaseIterable { case audio, instrument, drums, bus, fxReturn, reference, master }

struct Project: Codable, Identifiable, Equatable {
    static let currentSchema = 1
    static let masterID = 99, outputID = 100
    var schema = Project.currentSchema
    var id = UUID()
    var name = "New project"
    var created = Date()
    var modified = Date()
    var sampleRate = 48000.0
    var bpm = 140.0
    var beatsPerBar = 4
    var key = 5
    var scale = 2
    var tracks: [Track] = []
    var master = Track(id: Project.masterID, kind: .master, name: "Master", color: 5)
    var loopOn = false
    var loopStart = 0.0
    var loopEnd = 16.0
    var markers: [Marker] = []
    var media: [MediaRef] = []
    var nextID = 1000
    var pinned = false
    var notes = ""
    var looperBars: Int?

    mutating func newID() -> Int { nextID += 1; return nextID }
    func index(_ id: Int) -> Int? { tracks.firstIndex { $0.id == id } }
    subscript(track id: Int) -> Track? {
        get { id == Project.masterID ? master : tracks.first { $0.id == id } }
        set { guard let v = newValue else { return }; if id == Project.masterID { master = v } else if let i = index(id) { tracks[i] = v } }
    }
    var spb: Double { 60 / bpm * sampleRate }                       // frames per beat
    var endBeat: Double { tracks.filter { $0.kind != .reference }.flatMap(\.clips).map { $0.start + $0.beats(self) }.max() ?? 0 }
    var seconds: Double { endBeat * 60 / bpm }
    var keyName: String { Music.noteNames[key] + " " + Music.scales[scale].lowercased() }
    /// Next free track number (1...89) so ids stay clear of buses, master and output.
    func freeTrackID() -> Int { (1..<90).first { n in !tracks.contains { $0.id == n } } ?? newIDPeek() }
    private func newIDPeek() -> Int { nextID + 5000 }
}

struct Marker: Codable, Identifiable, Equatable { var id: Int; var beat: Double; var name: String }
struct MediaRef: Codable, Identifiable, Equatable { var id: Int; var file: String; var name: String; var frames: Int64; var channels: Int }

struct Track: Codable, Identifiable, Equatable {
    var id: Int
    var kind: TrackKind
    var name: String
    var color: Int
    var gain: Float = 0
    var pan: Float = 0
    var mute = false
    var solo = false
    var armed = false
    var monitor = false
    var polarity = false
    var output = Project.masterID
    var inserts: [Insert] = []
    var sends: [Send] = []
    var clips: [Clip] = []
    var instrument: Insert?
    var pads: [Pad] = []
    var lanes: [Lane] = []
    var preset: String?
    var sound: String?                         // kit or instrument name
    var stereoInput = false
    var looper: Bool?                          // a layer of the Looper
    var frozen: Int?                           // rendered audio that stands in for clips and effects
    var isSource: Bool { kind == .audio || kind == .instrument || kind == .drums }
    var playsNotes: Bool { kind == .instrument || kind == .drums }
}

struct Insert: Codable, Identifiable, Equatable {
    var id: Int
    var plugin: String
    var params: [String: Float] = [:]
    var bypass = false
    var keyTrack: Int?
    var irMedia: Int?
}
struct Send: Codable, Identifiable, Equatable { var id: Int; var to: Int; var db: Float; var pre = false }

struct Take: Codable, Identifiable, Equatable { var id: Int; var name: String; var media: Int; var offset: Int64; var color: Int }
struct CompPart: Codable, Equatable { var from: Int64; var to: Int64; var take: Int }

struct Note: Codable, Identifiable, Equatable, Hashable { var id: Int; var beat: Double; var len: Double; var pitch: Int; var vel: Float = 0.8; var prob: Float = 1 }

struct Clip: Codable, Identifiable, Equatable {
    var id: Int
    var name: String
    var start: Double                          // beats
    // audio
    var media: Int?
    var source: Int?                           // untouched original when a rendered version is playing
    var offset: Int64 = 0
    var length: Int64 = 0                      // frames
    var loop: Int64 = 0
    var stretch = 1.0
    var semitones: Double = 0
    var reversed = false
    var pitchEdits: [PitchNote] = []
    var takes: [Take] = []
    var comp: [CompPart] = []
    // notes
    var isMidi = false
    var lengthBeats = 0.0
    var loopBeats = 0.0
    var notes: [Note] = []
    var swing: Float = 0
    var stepBeats = 0.25
    // both
    var gain: Float = 0
    var fadeIn: Int64 = 0
    var fadeOut: Int64 = 0
    var fadeCurve = 1
    var mute = false
    var transpose = 0
    func beats(_ p: Project) -> Double { isMidi ? lengthBeats : Double(length) / p.spb }
}
struct PitchNote: Codable, Identifiable, Equatable { var id: Int; var from: Double; var to: Double; var midi: Float; var shift: Float = 0; var formant: Float = 0 }

struct Pad: Codable, Equatable {
    var name = ""
    var media: Int?                            // user sample
    var drum: Int?                             // built-in one-shot: kit * 16 + kind
    var v: [Float] = [0, 0, 0, 0, 40, 100, 0, 100, 0, 0, 0, 0, 60]
    var color = 0
}
enum PadParam: Int { case gain, pan, pitch, attack, release, tone, start, end, reverse, mode, choke, drive, root }

struct Lane: Codable, Identifiable, Equatable {
    enum Target: Codable, Equatable, Hashable { case gain, pan, mute, send(Int), param(insert: Int, id: String) }
    var id: Int
    var target: Target
    var points: [Point] = []
    var on = true
    struct Point: Codable, Equatable, Identifiable { var id: Int; var beat: Double; var value: Float; var shape = 0 }
}

enum Music {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let scales = ["Chromatic", "Major", "Minor", "Harmonic minor", "Dorian", "Phrygian", "Mixolydian", "Major pentatonic", "Minor pentatonic", "Blues"]
    private static let steps: [[Int]] = [Array(0..<12), [0, 2, 4, 5, 7, 9, 11], [0, 2, 3, 5, 7, 8, 10], [0, 2, 3, 5, 7, 8, 11], [0, 2, 3, 5, 7, 9, 10], [0, 1, 3, 5, 7, 8, 10], [0, 2, 4, 5, 7, 9, 10], [0, 2, 4, 7, 9], [0, 3, 5, 7, 10], [0, 3, 5, 6, 7, 10]]
    static func inScale(_ midi: Int, key: Int, scale: Int) -> Bool { steps[min(max(scale, 0), 9)].contains(((midi - key) % 12 + 12) % 12) }
    static func name(_ midi: Int) -> String { noteNames[((midi % 12) + 12) % 12] + "\(midi / 12 - 1)" }
    static func scaleNotes(from low: Int, count: Int, key: Int, scale: Int) -> [Int] { var o: [Int] = [], n = low; while o.count < count && n < 128 { if inScale(n, key: key, scale: scale) { o.append(n) }; n += 1 }; return o }
    static func time(_ s: Double) -> String { let t = max(0, s); return String(format: "%d:%02d.%d", Int(t) / 60, Int(t) % 60, Int(t * 10) % 10) }
    static func shortTime(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
    static func bar(_ beat: Double, _ per: Int) -> String { let b = Int(floor(beat + 1e-6)); return "\(b / per + 1).\(b % per + 1).\(Int((beat + 1e-6 - floor(beat + 1e-6)) * 4) + 1)" }
}
