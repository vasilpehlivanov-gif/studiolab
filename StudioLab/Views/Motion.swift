import SwiftUI

/// The STUDIOLAB mark: seven level meters that stand up into a lab flask. Drawn, never an image, so it can move.
enum Mark {
    static let tall: [Double] = [0.30, 0.55, 0.94, 1.0, 0.94, 0.55, 0.30], fill: [Double] = [0.24, 0.40, 0.33, 0.52, 0.38, 0.44, 0.22]
    /// `h` scales each bar, `level` each liquid column. Everything is 0...1.
    static func draw(_ c: inout GraphicsContext, _ r: CGRect, h: (Int) -> Double, level: (Int) -> Double, glow: Double = 1, alpha: Double = 1) {
        let u = r.width / 7 / 1.0, w = u * 0.62
        for i in 0..<7 {
            let x = r.minX + u * (Double(i) + 0.5) - w / 2, hh = max(w * 0.5, r.height * h(i)), b = CGRect(x: x, y: r.maxY - hh, width: w, height: hh), p = Path(roundedRect: b, cornerRadius: w / 2, style: .continuous)
            c.fill(p, with: .color(.white.opacity(0.11 * alpha))); c.stroke(p, with: .linearGradient(Gradient(colors: [.white.opacity(0.55 * alpha), .white.opacity(0.08 * alpha)]), startPoint: b.origin, endPoint: CGPoint(x: b.minX, y: b.maxY)), lineWidth: max(0.6, w * 0.06))
            let lv = min(hh, max(0, r.height * level(i))); if lv < 1 { continue }
            var q = c; q.clip(to: p); let f = CGRect(x: x, y: r.maxY - lv, width: w, height: lv); if glow > 0 { q.addFilter(.shadow(color: .violet.opacity(0.9 * alpha), radius: w * 0.5 * glow)) }
            q.fill(Path(roundedRect: f, cornerRadius: w * 0.3), with: .linearGradient(Gradient(colors: [Color.ice.opacity(alpha), Color.violet.opacity(alpha)]), startPoint: CGPoint(x: x, y: r.maxY - r.height * 0.55), endPoint: CGPoint(x: x, y: r.maxY)))
        }
    }
}
func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { let x = min(1, max(0, (t - a) / (b - a))); return x * x * (3 - 2 * x) }
func easeOut(_ x: Double) -> Double { let c = min(1, max(0, x)); return 1 - pow(1 - c, 4) }
func springy(_ x: Double) -> Double { x <= 0 ? 0 : 1 - exp(-6.2 * x) * cos(11 * x) }

struct MiniMark: View { var active = true
    var body: some View { TimelineView(.animation(paused: !active)) { tl in Canvas { c, s in let t = tl.date.timeIntervalSinceReferenceDate; Mark.draw(&c, CGRect(origin: .zero, size: s), h: { Mark.tall[$0] }, level: { i in Mark.fill[i] * (active ? 1 + 0.55 * sin(t * 5.2 + Double(i) * 0.95) : 1) }, glow: 0.4) } } } }

/// 3.6 seconds: a signal crosses the dark, breaks into meters, the meters become the mark, light passes, the app opens.
struct Splash: View {
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var clock = Clock()
    @State private var over = false
    /// Counts drawn time only. If launching stalls the phone for a moment, the animation waits instead of skipping.
    final class Clock { var t = 0.0, last: Date?, felt = 0; func step(_ d: Date) -> Double { if let l = last { t += min(1 / 24, max(0, d.timeIntervalSince(l))) }; last = d; return t } }
    static let length = 3.6
    private let word = Array("STUDIOLAB")
    var body: some View {
        TimelineView(.animation) { tl in
            let raw = clock.step(tl.date), t = min(Self.length + 0.4, raw * (calm ? 2 : 1) + (calm ? 2.6 : 0))
            GeometryReader { g in
                ZStack {
                    Color.ink
                    Canvas { c, s in draw(&c, s, t) }
                    HStack(spacing: 1.5) { ForEach(0..<9, id: \.self) { i in let p = calm ? 1 : easeOut((t - 1.72 - Double(i) * 0.05) / 0.62)
                        Text(String(word[i])).font(.system(size: min(38, g.size.width * 0.086), weight: i < 6 ? .heavy : .light).width(.expanded)).foregroundStyle(i < 6 ? AnyShapeStyle(.white) : AnyShapeStyle(LinearGradient.lab)).opacity(p).blur(radius: (1 - p) * 9).offset(y: (1 - p) * 26).scaleEffect(0.8 + 0.2 * p) } }
                    .overlay { let x = ramp(t, 2.35, 3.05); LinearGradient(colors: [.clear, .white.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 74).rotationEffect(.degrees(18)).offset(x: (x - 0.5) * g.size.width * 1.2).opacity(x > 0 && x < 1 ? 1 : 0).blendMode(.overlay) }
                    .position(x: g.size.width / 2, y: g.size.height * 0.5 + 92)
                }.scaleEffect(calm ? 1 : 1 + ramp(t, 3.2, 3.6) * 0.16).opacity(1 - ramp(t, 3.25, 3.6)).blur(radius: calm ? 0 : ramp(t, 3.25, 3.6) * 8)
            }.ignoresSafeArea().onChange(of: tl.date) { _, _ in beat(t) }
        }
        .contentShape(Rectangle()).onTapGesture(perform: finish).accessibilityLabel("STUDIOLAB is starting")
    }
    private func beat(_ t: Double) {
        if clock.felt == 0 && t > 0.05 { clock.felt = 1; Chime.shared.play() }
        if clock.felt == 1 && t > 0.78 { clock.felt = 2; if !calm { Haptic.light() } }
        if clock.felt == 2 && t > 1.88 { clock.felt = 3; if !calm { Haptic.medium() } }
        if t > Self.length - 0.12 { finish() }
    }
    private func finish() { guard !over else { return }; over = true; done() }
    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let mw = 148.0, mh = 132.0, cx = s.width / 2, base = s.height * 0.5 + 40, r = CGRect(x: cx - mw / 2, y: base - mh, width: mw, height: mh)
        // Light gathering behind the mark
        let gl = ramp(t, 0.5, 2.1); c.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(Gradient(colors: [Color.violet.opacity(0.34 * gl), Color(hex: 0x2B4C88, 0.14 * gl), .clear]), center: CGPoint(x: cx, y: base - 50), startRadius: 0, endRadius: s.width * (0.45 + 0.45 * gl)))
        // The signal
        let head = easeOut(t / 0.95) * (s.width + 60) - 30, fade = 1 - ramp(t, 0.8, 1.2), pull = ramp(t, 0.72, 1.12)
        if fade > 0 { var p = Path(); let x0 = lerp(-10, Double(r.minX), pull), x1 = lerp(min(head, s.width + 10), Double(r.maxX), pull); var x = x0; var first = true
            while x <= x1 { let d = (x - head) / 60, e = exp(-d * d) + 0.32 * exp(-pow((x - head + 130) / 80, 2)), y = base - 34 * e * sin(x * 0.16 - t * 26) * (1 - pull) - 7 * e * sin(x * 0.41 + t * 31); let q = CGPoint(x: x, y: y); first ? p.move(to: q) : p.addLine(to: q); first = false; x += 2 }
            var g = c; g.addFilter(.shadow(color: .ice.opacity(fade), radius: 12)); g.stroke(p, with: .linearGradient(Gradient(colors: [Color.violet.opacity(0.1 * fade), Color.ice.opacity(fade), .white.opacity(fade)]), startPoint: CGPoint(x: x0, y: base), endPoint: CGPoint(x: x1, y: base)), style: .init(lineWidth: 2.4, lineCap: .round)) }
        // Meters, then the flask
        if t > 0.74 { let settle = ramp(t, 1.42, 1.86)
            Mark.draw(&c, r, h: { i in let a = springy((t - 0.76 - abs(Double(i) - 3) * 0.05) * 1.25), beat = 0.42 + 0.5 * abs(sin(t * (8.3 + Double(i) * 0.7) + Double(i) * 1.7)); return a * lerp(beat, Mark.tall[i], settle) }, level: { i in let rise = springy((t - 1.5 - Double(i) * 0.03) * 1.1), slosh = 1 + 0.34 * sin(t * 8.5 + Double(i) * 0.95) * (1 - ramp(t, 1.9, 3.0)); return lerp(0.02 + 0.36 * abs(sin(t * (8.3 + Double(i) * 0.7) + Double(i) * 1.7)) * ramp(t, 0.8, 1), Mark.fill[i] * max(0, rise) * slosh, settle) }, glow: 1, alpha: ramp(t, 0.74, 0.95)) }
        // Shockwave when it locks
        for k in 0..<2 { let q = (t - 1.86 - Double(k) * 0.13) / 0.95; if q > 0 && q < 1 { let rr = easeOut(q) * s.width * (0.62 - 0.14 * Double(k)); c.stroke(Path(ellipseIn: CGRect(x: cx - rr, y: base - mh / 2 - rr, width: rr * 2, height: rr * 2)), with: .color(Color.ice.opacity((1 - q) * (k == 0 ? 0.55 : 0.3))), lineWidth: 1.6 * (1 - q) + 0.3) } }
        // Sparks rising out of the neck
        if t > 1.8 { for i in 0..<22 { let a = Double((i * 7919) % 97) / 97, b = Double((i * 3571) % 89) / 89, d = Double((i * i * 37 + i * 11) % 83) / 83, q = (t - 1.8 - a * 0.7) / (0.9 + b * 0.7); if q <= 0 || q >= 1 { continue }; let x = cx + (d - 0.5) * 46 + sin(q * 7 + b * 9) * 12 * q, y = base - mh - q * (60 + 80 * b), z = 1.2 + 2 * b; c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: z, height: z)), with: .color(Color.ice.opacity((1 - q) * 0.85))) } }
    }
}
func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Shown while a project opens. The liquid rises with real progress reported by the loader.
struct LoadingScreen: View {
    var name: String, colors: [Int], art: [Float]
    var progress: Double, step: String
    var ready: Bool
    var cancel: (() -> Void)?
    var done: () -> Void
    @State private var shown = 0.0
    @State private var began = Date()
    @State private var out = false
    @State private var in_ = false
    @Environment(\.accessibilityReduceMotion) private var calm
    private let pulse = Timer.publish(every: 1 / 60, on: .main, in: .common).autoconnect()
    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            TimelineView(.animation) { tl in Canvas { c, s in back(&c, s, tl.date.timeIntervalSince(began)) } }.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                TimelineView(.animation) { tl in let t = tl.date.timeIntervalSince(began); Canvas { c, s in Mark.draw(&c, CGRect(x: 0, y: 8, width: s.width, height: s.height - 14), h: { Mark.tall[$0] * (calm ? 1 : min(1.06, springy((t - Double($0) * 0.04) * 1.4))) }, level: { i in Mark.tall[i] * shown * (1 + (calm ? 0 : 0.10 * sin(t * 4.6 + Double(i) * 0.95) * (1 - shown * 0.7))) + 0.015 }, glow: 1) } }.frame(width: 150, height: 142)
                Text(name).font(.wide(24)).multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 36).padding(.top, 34)
                Text(ready ? "Ready" : step).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.dim).padding(.top, 9).contentTransition(.opacity).animation(.easeInOut(duration: 0.2), value: step).lineLimit(1).padding(.horizontal, 30)
                Text("\(Int(shown * 100))%").font(.num(15, .semibold)).foregroundStyle(LinearGradient.labH).padding(.top, 14).contentTransition(.numericText())
                Spacer()
                if let cancel, !ready { Button("Cancel", action: cancel).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.dim).frame(height: 44).padding(.bottom, 12) } else { Color.clear.frame(height: 56) }
            }.opacity(in_ ? 1 : 0).scaleEffect(out ? 1.22 : in_ ? 1 : 0.92)
        }.opacity(out ? 0 : 1).blur(radius: out && !calm ? 10 : 0)
        .onAppear { began = Date(); withAnimation(.easeOut(duration: 0.35)) { in_ = true } }
        .onReceive(pulse) { _ in guard !out else { return }; let goal = ready ? 1 : min(0.97, progress); shown = min(goal, shown + max(0.0025, (goal - shown) * 0.09)); if ready && shown >= 0.999 && Date().timeIntervalSince(began) > 1.3 { withAnimation(.easeIn(duration: 0.38)) { out = true }; Haptic.medium(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: done) } }
        .accessibilityElement(children: .ignore).accessibilityLabel("Opening \(name)").accessibilityValue("\(Int(shown * 100)) percent. \(step)")
    }
    /// The project's own waveform orbits the mark and lights up as it loads.
    private func back(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let ce = CGPoint(x: s.width / 2, y: s.height * 0.5 - 74), a = art.isEmpty ? Array(repeating: Float(0.15), count: 40) : art, n = 120, col = Color.track(colors.first ?? 0)
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(Gradient(colors: [col.opacity(0.10 + 0.22 * shown), .clear]), center: ce, startRadius: 0, endRadius: s.width * 0.85))
        for i in 0..<n { let u = Double(i) / Double(n), v = Double(a[Int(u * Double(a.count)) % a.count]), an = u * 2 * .pi - .pi / 2 + (calm ? 0 : t * 0.10), lit = u < shown, r0 = 134.0, l = 5 + 30 * v * (lit ? 1 : 0.45) * (calm ? 1 : 0.85 + 0.15 * sin(t * 5 + u * 40)) * easeOut(t / 0.9 - u * 0.3); var p = Path(); p.move(to: CGPoint(x: ce.x + cos(an) * r0, y: ce.y + sin(an) * r0)); p.addLine(to: CGPoint(x: ce.x + cos(an) * (r0 + l), y: ce.y + sin(an) * (r0 + l))); c.stroke(p, with: .color(lit ? Color.track(colors.isEmpty ? 0 : colors[Int(u * Double(colors.count)) % colors.count]) : .white.opacity(0.12)), style: .init(lineWidth: 2.4, lineCap: .round)) }
    }
}

/// Slow ribbons of light behind the start page. They swell with the music when a song is playing.
struct Aurora: View {
    var level: () -> Float = { 0 }
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View { TimelineView(.animation(minimumInterval: 1 / 40, paused: calm)) { tl in Canvas { c, s in let t = calm ? 3 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10000), lv = Double(level())
        c.addFilter(.blur(radius: 1.2)); for k in 0..<5 { let kd = Double(k); var p = Path(); for x in stride(from: -10.0, through: Double(s.width) + 10, by: 7) { let u = x / Double(s.width), e = sin(.pi * min(1, max(0, u))), y = Double(s.height) * (0.46 + 0.055 * kd) + e * (30 + 14 * kd) * (1 + lv * 1.6) * (sin(u * (3.1 + kd * 0.55) + t * (0.32 + kd * 0.07) + kd) * 0.7 + 0.3 * sin(u * 9 - t * 0.6 + kd * 2)); x < 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y)) }
            c.stroke(p, with: .linearGradient(Gradient(colors: [.clear, Color.violet.opacity(0.75 - kd * 0.11), Color.ice.opacity(0.85 - kd * 0.12), .clear]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: 0)), lineWidth: 2.2 - kd * 0.28) } } }.accessibilityHidden(true) }
}
