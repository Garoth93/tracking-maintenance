import SwiftUI
import UpkeepCore

// MARK: - Shape library (Material 3 Expressive)

/// Polar shapes of the Material 3 Expressive shape set. Every shape is a
/// radius function r(θ) ≤ 1, so any two can be morphed by interpolation.
enum ExpressiveShape: String, CaseIterable, Sendable {
    case circle, cookie4, cookie6, cookie9, cookie12, clover4, clover8, sunny, flower, gem, pentagon, triangle, squircle

    var label: String {
        switch self {
        case .circle: return "Cerchio"
        case .cookie4: return "Biscotto 4"
        case .cookie6: return "Biscotto 6"
        case .cookie9: return "Biscotto 9"
        case .cookie12: return "Biscotto 12"
        case .clover4: return "Quadrifoglio"
        case .clover8: return "Trifoglio 8"
        case .sunny: return "Sole"
        case .flower: return "Fiore"
        case .gem: return "Gemma"
        case .pentagon: return "Pentagono"
        case .triangle: return "Triangolo"
        case .squircle: return "Squircle"
        }
    }

    /// Normalized radius (0…1) at angle `t` (radians).
    func radius(_ t: Double) -> Double {
        func lobes(_ n: Double, _ depth: Double) -> Double { 1 - depth + depth * cos(n * t) }
        switch self {
        case .circle: return 1
        case .cookie4: return lobes(4, 0.09)
        case .cookie6: return lobes(6, 0.07)
        case .cookie9: return lobes(9, 0.05)
        case .cookie12: return lobes(12, 0.035)
        case .clover4: return lobes(4, 0.17)
        case .clover8: return lobes(8, 0.11)
        case .sunny: return lobes(8, 0.04)
        case .flower: return 0.74 + 0.26 * pow(abs(cos(4 * t)), 0.7)
        case .gem: return lobes(6, 0.06)
        case .pentagon: return lobes(5, 0.085)
        case .triangle: return lobes(3, 0.12)
        case .squircle:
            let c = abs(cos(t)), s = abs(sin(t))
            return pow(pow(c, 4) + pow(s, 4), -0.25) / pow(2, 0.25)
        }
    }

    /// Natural orientation (points up for odd polygons).
    var baseRotation: Double {
        switch self {
        case .pentagon, .triangle: return -.pi / 2
        default: return 0
        }
    }

    /// Stable default shape for an object (not `hashValue`: it changes at every launch).
    static func forAsset(_ asset: Asset) -> ExpressiveShape {
        if let raw = asset.shape, let shape = ExpressiveShape(rawValue: raw) { return shape }
        let pool: [ExpressiveShape] = [.cookie9, .clover4, .sunny, .cookie6, .flower, .gem, .pentagon, .clover8, .cookie12, .squircle]
        let sum = asset.id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return pool[abs(sum) % pool.count]
    }
}

private func polarPath(in rect: CGRect, rotation: Double, radius: (Double) -> Double) -> Path {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let scale = min(rect.width, rect.height) / 2
    var path = Path()
    let steps = 240
    for i in 0...steps {
        let a = Double(i) / Double(steps) * 2 * .pi
        let r = radius(a - rotation) * scale
        let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

struct PolarShape: Shape {
    var kind: ExpressiveShape
    var rotation: Double = 0

    var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    func path(in rect: CGRect) -> Path {
        polarPath(in: rect, rotation: rotation + kind.baseRotation) { kind.radius($0) }
    }
}

/// Interpolates two shapes: `t` 0 = `from`, 1 = `to`.
struct MorphShape: Shape {
    var from: ExpressiveShape
    var to: ExpressiveShape
    var t: Double
    var rotation: Double = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(t, rotation) }
        set {
            t = newValue.first
            rotation = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        polarPath(in: rect, rotation: rotation) { a in
            let ra = from.radius(a - from.baseRotation), rb = to.radius(a - to.baseRotation)
            return ra + (rb - ra) * t
        }
    }
}

// MARK: - Wavy progress

/// The active part of a wavy linear progress indicator.
struct WavyLine: Shape {
    var progress: Double
    var phase: Double
    var amplitude: CGFloat
    var wavelength: CGFloat = 24
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, phase) }
        set {
            progress = newValue.first
            phase = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = rect.minX + inset
        let end = start + max(0, rect.width - 2 * inset) * CGFloat(min(1, max(0, progress)))
        guard end > start else { return path }
        var x = start
        while x <= end {
            // Waves fade in over the first part so the start stays round.
            let fade = min(1, (x - start) / max(1, wavelength * 0.6))
            let y = rect.midY + amplitude * fade * CGFloat(sin(Double((x - start) / wavelength) * 2 * .pi + phase))
            if x == start { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            x += 1.5
        }
        return path
    }
}

/// Wavy active arc of a circular progress indicator.
struct WavyArc: Shape {
    var progress: Double
    var phase: Double
    var waves: Double = 9
    var amplitude: CGFloat

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, phase) }
        set {
            progress = newValue.first
            phase = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let p = min(1, max(0, progress))
        guard p > 0 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let base = min(rect.width, rect.height) / 2 - amplitude
        let steps = max(8, Int(160 * p))
        for i in 0...steps {
            let a = -Double.pi / 2 + 2 * .pi * p * Double(i) / Double(steps)
            let r = base + amplitude * CGFloat(sin(waves * a + phase))
            let pt = CGPoint(x: center.x + r * CGFloat(cos(a)), y: center.y + r * CGFloat(sin(a)))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}

/// Circular progress (wavy) around a content view.
struct ProgressRing<Content: View>: View {
    let value: Double
    let color: Color
    let track: Color
    var lineWidth: CGFloat = 5
    var size: CGFloat = 62
    let content: Content
    @State private var phase = 0.0

    init(value: Double, color: Color, track: Color, lineWidth: CGFloat = 5, size: CGFloat = 62, @ViewBuilder content: () -> Content) {
        self.value = value
        self.color = color
        self.track = track
        self.lineWidth = lineWidth
        self.size = size
        self.content = content()
    }

    var body: some View {
        let v = min(1, max(0, value))
        let gap = 0.035
        ZStack {
            if v < 1 - gap * 2 {
                Circle()
                    .trim(from: min(1, v + gap), to: 1 - gap)
                    .rotation(.degrees(-90))
                    .stroke(track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .padding(lineWidth)
            }
            WavyArc(progress: v, phase: phase, amplitude: lineWidth * 0.55)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .padding(lineWidth * 0.45)
            content
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { phase = 2 * .pi }
        }
        .animation(.spring(duration: 0.8, bounce: 0.3), value: v)
    }
}

// MARK: - Loading indicator

/// Material 3 Expressive loading indicator: a shape that keeps morphing and turning.
struct ExpressiveLoader: View {
    @Environment(\.m3) private var m3
    var size: CGFloat = 44
    var contained = true
    private static let cycle: [ExpressiveShape] = [.sunny, .cookie9, .pentagon, .clover4, .flower, .gem, .cookie4, .squircle]

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let step = 0.7
            let position = time / step
            let index = Int(position.truncatingRemainder(dividingBy: Double(Self.cycle.count)))
            let fraction = position - floor(position)
            let raw = max(0, (fraction - 0.45) / 0.55)
            let eased = raw * raw * (3 - 2 * raw)
            MorphShape(
                from: Self.cycle[index],
                to: Self.cycle[(index + 1) % Self.cycle.count],
                t: eased,
                rotation: time * 1.7
            )
            .fill(contained ? m3.onPrimaryContainer : m3.primary)
            .frame(width: size * 0.62, height: size * 0.62)
        }
        .frame(width: size, height: size)
        .background {
            if contained { Circle().fill(m3.primaryContainer) }
        }
        .accessibilityLabel("Caricamento")
    }
}

// MARK: - FAB menu

struct FABMenuItem: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let action: () -> Void
}

/// Floating action button that opens a menu of actions (Material 3 Expressive FAB menu).
struct FABMenu: View {
    @Environment(\.m3) private var m3
    let items: [FABMenuItem]
    @State private var open = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if open {
                Color.black.opacity(m3.dark ? 0.45 : 0.22)
                    .ignoresSafeArea()
                    .onTapGesture { open = false }
                    .transition(.opacity)
            }
            VStack(alignment: .trailing, spacing: 10) {
                if open {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        Button {
                            open = false
                            item.action()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 18, weight: .bold))
                                Text(item.label)
                                    .font(.m3TitleSmall)
                            }
                            .padding(.leading, 20)
                            .padding(.trailing, 24)
                            .frame(height: 56)
                            .foregroundStyle(m3.onPrimaryContainer)
                            .background(m3.primaryContainer, in: Capsule())
                            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                        }
                        .buttonStyle(PressableStyle())
                        .transition(
                            .asymmetric(
                                insertion: .scale(scale: 0.4, anchor: .trailing)
                                    .combined(with: .opacity)
                                    .animation(.spring(duration: 0.5, bounce: 0.45).delay(Double(items.count - index) * 0.035)),
                                removal: .scale(scale: 0.6, anchor: .trailing).combined(with: .opacity)
                            )
                        )
                    }
                }
                Button {
                    open.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .bold))
                        .rotationEffect(.degrees(open ? 135 : 0))
                        .foregroundStyle(open ? m3.onPrimary : m3.onPrimaryContainer)
                        .frame(width: open ? 60 : 76, height: open ? 60 : 76)
                        .background(
                            RoundedRectangle(cornerRadius: open ? 30 : 24, style: .continuous)
                                .fill(open ? m3.primary : m3.primaryContainer)
                        )
                        .shadow(color: .black.opacity(m3.dark ? 0.45 : 0.2), radius: 12, y: 6)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(open ? "Chiudi menu" : "Aggiungi")
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .animation(.spring(duration: 0.45, bounce: 0.35), value: open)
        .sensoryFeedback(.impact(weight: .medium), trigger: open)
    }
}

// MARK: - Connected button group

/// Buttons of a connected group: outer corners round, inner corners square-ish;
/// the pressed button morphs into a full pill.
struct ConnectedButtonStyle: ButtonStyle {
    enum Position { case leading, middle, trailing, single }

    @Environment(\.m3) private var m3
    @Environment(\.isEnabled) private var isEnabled
    var position: Position
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let outer: CGFloat = 28
        let inner: CGFloat = pressed ? 28 : 10
        let leadingRadius = (position == .leading || position == .single) ? outer : inner
        let trailingRadius = (position == .trailing || position == .single) ? outer : inner
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: leadingRadius,
            bottomLeadingRadius: leadingRadius,
            bottomTrailingRadius: trailingRadius,
            topTrailingRadius: trailingRadius,
            style: .continuous
        )
        return configuration.label
            .font(.m3LabelLarge)
            .foregroundStyle(prominent ? m3.onPrimary : m3.onSecondaryContainer)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(prominent ? m3.primary : m3.secondaryContainer, in: shape)
            .contentShape(shape)
            .scaleEffect(pressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(duration: 0.32, bounce: 0.5), value: pressed)
    }
}

/// Icon over a short label, for connected button groups.
struct StackedLabel: View {
    let title: String
    let icon: String

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold))
            Text(title).font(.m3LabelMedium).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 6)
    }
}

// MARK: - Headers

/// Large expressive headline with a decorative shape behind it.
struct ExpressiveHeader: View {
    @Environment(\.m3) private var m3
    let title: String
    var subtitle: String?
    var shape: ExpressiveShape = .sunny
    @State private var spin = 0.0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PolarShape(kind: shape, rotation: spin)
                .fill(m3.tertiaryContainer)
                .frame(width: 150, height: 150)
                .offset(x: 40, y: -36)
                .opacity(0.9)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.m3HeadlineLarge)
                    .foregroundStyle(m3.onSurface)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if let subtitle {
                    Text(subtitle)
                        .font(.m3LabelLarge)
                        .foregroundStyle(m3.onSurfaceVariant)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18)
            .padding(.horizontal, 4)
        }
        .onAppear {
            withAnimation(.linear(duration: 60).repeatForever(autoreverses: false)) { spin = 2 * .pi }
        }
    }
}
