import SwiftUI

extension Color {
    init(hex: UInt32, _ a: Double = 1) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: a) }
    static let ink = Color(hex: 0x060609), panel = Color(hex: 0x111118), panel2 = Color(hex: 0x1A1A24)
    static let violet = Color(hex: 0x8F7BFF), ice = Color(hex: 0x9BE0FF), rec = Color(hex: 0xFF3B52), warn = Color(hex: 0xFFC65C), ok = Color(hex: 0x6BE8B0)
    static let dim = Color.white.opacity(0.62), faint = Color.white.opacity(0.38), line = Color.white.opacity(0.10)
    static let tracks: [Color] = [0x8F7BFF, 0x9BE0FF, 0xC59BFF, 0x5CC8E8, 0xF08BD0, 0x7F9BFF, 0x7FE3CB, 0xD5D8E8].map { Color(hex: $0) }
    static func track(_ i: Int) -> Color { tracks[((i % 8) + 8) % 8] }
}
extension LinearGradient { static let lab = LinearGradient(colors: [.ice, .violet], startPoint: .top, endPoint: .bottom); static let labH = LinearGradient(colors: [.ice, .violet], startPoint: .leading, endPoint: .trailing) }
extension Font {
    static func wide(_ s: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: s, weight: w).width(.expanded) }
    static func num(_ s: CGFloat, _ w: Font.Weight = .medium) -> Font { .system(size: s, weight: w, design: .monospaced) }
}
extension Animation { static let lab = Animation.spring(response: 0.42, dampingFraction: 0.82); static let snap = Animation.spring(response: 0.26, dampingFraction: 0.78) }

/// Liquid Glass on iOS 26, a hand-built dark glass before that.
struct Glass<S: Shape>: ViewModifier {
    var shape: S, tint: Color?, active: Bool
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { content.glassEffect(active ? .regular.tint(tint).interactive() : .regular.tint(tint), in: shape) } else { dark(content) }
        #else
        dark(content)
        #endif
    }
    private func dark(_ content: Content) -> some View {
        content.background { shape.fill(.ultraThinMaterial).overlay(shape.fill((tint ?? .white).opacity(tint == nil ? 0.03 : 0.28))).overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)) }
    }
}
extension View {
    func glass<S: Shape>(_ s: S, tint: Color? = nil, active: Bool = false) -> some View { modifier(Glass(shape: s, tint: tint, active: active)) }
    func glass(_ r: CGFloat = 22, tint: Color? = nil, active: Bool = false) -> some View { glass(RoundedRectangle(cornerRadius: r, style: .continuous), tint: tint, active: active) }
    /// A quiet solid surface. Used under dense controls so text never sits on blur.
    func surface(_ r: CGFloat = 20, _ c: Color = .panel) -> some View { background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(c).overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))) }
    /// Entrance used by every list: rises and sharpens, one row after another.
    func arrive(_ i: Int, _ on: Bool) -> some View { modifier(Arrive(i: i, on: on)) }
}
struct Arrive: ViewModifier {
    var i: Int, on: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content) -> some View { content.opacity(on ? 1 : 0).offset(y: on || calm ? 0 : 26).scaleEffect(on || calm ? 1 : 0.96).blur(radius: on || calm ? 0 : 6).animation(calm ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.82).delay(Double(min(i, 12)) * 0.045), value: on) }
}
struct Press: ButtonStyle { var scale = 0.94; func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? scale : 1).brightness(c.isPressed ? 0.08 : 0).animation(.snap, value: c.isPressed) } }

struct IconButton: View {
    var icon: String, label: String, tint: Color? = nil, on = false, size: CGFloat = 44, act: () -> Void
    var body: some View { Button(action: act) { Image(systemName: icon).font(.system(size: size * 0.38, weight: .semibold)).contentTransition(.symbolEffect(.replace)).foregroundStyle(on ? (tint ?? .ice) : .white).frame(width: size, height: size).contentShape(Circle()) }.buttonStyle(Press()).glass(Circle(), tint: on ? (tint ?? .ice).opacity(0.25) : nil, active: true).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []) }
}
struct Pill: View { var text: String, icon: String? = nil, on = false, tint: Color = .violet, act: () -> Void
    var body: some View { Button { act(); Haptic.tick() } label: { HStack(spacing: 6) { if let icon { Image(systemName: icon).font(.system(size: 12, weight: .bold)) }; Text(text).font(.system(size: 14, weight: .semibold)).lineLimit(1) }.foregroundStyle(on ? Color.ink : .white.opacity(0.86)).padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(on ? AnyShapeStyle(tint == .violet ? AnyShapeStyle(LinearGradient.labH) : AnyShapeStyle(tint)) : AnyShapeStyle(Color.white.opacity(0.08)))).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []) } }
struct BigButton: View { var text: String, icon: String? = nil, tint: Color = .violet, busy = false, act: () -> Void
    var body: some View { Button { act(); Haptic.medium() } label: { HStack(spacing: 9) { if busy { ProgressView().tint(.ink) } else if let icon { Image(systemName: icon).font(.system(size: 16, weight: .bold)) }; Text(text).font(.system(size: 17, weight: .bold)) }.foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 54).background(Capsule().fill(tint == .violet ? AnyShapeStyle(LinearGradient.labH) : AnyShapeStyle(tint))) }.buttonStyle(Press(scale: 0.97)).disabled(busy) } }

struct Knob: View {
    var title: String, text: String
    @Binding var n: Float                        // 0...1
    var reset: Float, tint: Color = .violet, size: CGFloat = 62, bipolar = false
    var enter: (() -> Void)? = nil
    @State private var from: Float?
    @State private var last = 0
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.10), style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(135))
                let a = bipolar ? min(0.5, CGFloat(n)) : 0, b = bipolar ? max(0.5, CGFloat(n)) : CGFloat(n)
                Circle().trim(from: a * 0.75, to: max(a * 0.75 + 0.002, b * 0.75)).stroke(AngularGradient(colors: [.ice, tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(270)), style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(135)).shadow(color: tint.opacity(from == nil ? 0.25 : 0.8), radius: from == nil ? 4 : 10)
                Circle().fill(LinearGradient(colors: [Color(hex: 0x2A2A36), Color(hex: 0x14141B)], startPoint: .top, endPoint: .bottom)).overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.8)).padding(9)
                Capsule().fill(.white).frame(width: 3, height: size * 0.17).offset(y: -size * 0.21).rotationEffect(.degrees(Double(n) * 270 - 135))
            }.frame(width: size, height: size).scaleEffect(from == nil ? 1 : 1.08).animation(.snap, value: from == nil)
            Text(text).font(.num(12, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).onTapGesture { enter?() }
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(minWidth: 72).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2).onChanged { g in if from == nil { from = n }; let v = min(1, max(0, (from ?? n) + Float(-g.translation.height + g.translation.width * 0.5) / 190)); let d = Int(v * 20); if d != last { last = d; Haptic.tick() }; n = v }.onEnded { _ in from = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(.snap) { n = reset }; Haptic.light() })
        .accessibilityElement().accessibilityLabel(title).accessibilityValue(text).accessibilityAdjustableAction { n = min(1, max(0, n + ($0 == .increment ? 0.05 : -0.05))) }
    }
}
struct ValueSlider: View {
    var title: String, text: String
    @Binding var n: Float
    var reset: Float = 0, tint: Color = .violet, bipolar = false
    @State private var drag = false
    @State private var from: Float = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dim); Spacer(); Text(text).font(.num(13, .semibold)).contentTransition(.numericText()) }
            GeometryReader { g in let w = g.size.width, x = CGFloat(n) * w
                ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.09)).frame(height: drag ? 12 : 7); let a = bipolar ? min(w / 2, x) : 0, b = bipolar ? max(w / 2, x) : x; Capsule().fill(LinearGradient(colors: [.ice, tint], startPoint: .leading, endPoint: .trailing)).frame(width: max(4, b - a), height: drag ? 12 : 7).offset(x: a); Capsule().fill(.white).frame(width: drag ? 30 : 24, height: drag ? 26 : 20).shadow(color: .black.opacity(0.5), radius: 5, y: 2).offset(x: min(w - 24, max(0, x - 12))) }
                .frame(maxHeight: .infinity).contentShape(Rectangle()).animation(.snap, value: drag)
                .gesture(DragGesture(minimumDistance: 3).onChanged { v in if !drag { drag = true; from = n }; n = min(1, max(0, from + Float(v.translation.width / w))) }.onEnded { _ in drag = false })
                .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(.snap) { n = reset }; Haptic.light() })
            }.frame(height: 30)
        }.accessibilityElement().accessibilityLabel(title).accessibilityValue(text).accessibilityAdjustableAction { n = min(1, max(0, n + ($0 == .increment ? 0.05 : -0.05))) }
    }
}
extension Binding where Value == Float { static func db(_ get: @escaping () -> Float, _ set: @escaping (Float) -> Void) -> Binding<Float> { .init(get: { Fader.n(get()) }, set: { set(Fader.db($0)) }) } }
/// Fader law: 0 dB at 75 %, -60 dB (silence) at the bottom, +12 dB at the top.
enum Fader { static func n(_ d: Float) -> Float { d <= -60 ? 0 : d < -20 ? (d + 60) / 40 * 0.3 : d < 0 ? 0.3 + (d + 20) / 20 * 0.45 : min(1, 0.75 + d / 12 * 0.25) }
    static func db(_ n: Float) -> Float { n <= 0.002 ? -60 : n < 0.3 ? -60 + n / 0.3 * 40 : n < 0.75 ? -20 + (n - 0.3) / 0.45 * 20 : abs(n - 0.75) < 0.008 ? 0 : (n - 0.75) / 0.25 * 12 }
    static func text(_ d: Float) -> String { d <= -59.9 ? "-∞ dB" : String(format: "%+.1f dB", d) } }

struct Toast: View { @ObservedObject var s: Session
    var body: some View { VStack(spacing: 8) { if let t = s.task { HStack(spacing: 10) { MiniMark().frame(width: 22, height: 20); Text(t).font(.system(size: 14, weight: .semibold)).contentTransition(.numericText()) }.padding(.horizontal, 16).frame(height: 44).glass(Capsule()).transition(.move(edge: .top).combined(with: .opacity)) }
        if let t = s.toast { Text(t).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 12).glass(20).padding(.horizontal, 24).transition(.move(edge: .top).combined(with: .opacity)).onTapGesture { s.toast = nil }.task(id: t) { try? await Task.sleep(nanoseconds: UInt64(1_800_000_000 + t.count * 45_000_000)); if s.toast == t { s.toast = nil } } } }.animation(.lab, value: s.toast).animation(.lab, value: s.task) } }
struct Header<T: View>: View { var title: String, sub: String? = nil; @ViewBuilder var trailing: () -> T
    var body: some View { HStack(alignment: .center) { VStack(alignment: .leading, spacing: 3) { Text(title).font(.wide(26)); if let sub { Text(sub).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dim).lineLimit(1) } }; Spacer(); trailing() } } }
struct SheetBar: View { var title: String, sub: String? = nil; @Environment(\.dismiss) private var dismiss
    var body: some View { HStack(alignment: .center) { VStack(alignment: .leading, spacing: 2) { Text(title).font(.wide(19)); if let sub { Text(sub).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dim).lineLimit(1) } }; Spacer(); IconButton(icon: "xmark", label: "Close") { dismiss() } }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8) } }
extension View { func sheetLook(_ d: Set<PresentationDetent> = [.large]) -> some View { presentationDetents(d).presentationDragIndicator(.visible).presentationBackground { Color(hex: 0x0B0B10) }.presentationCornerRadius(34).preferredColorScheme(.dark) } }
