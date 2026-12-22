import SwiftUI
import SerenaCore

// Serena's look (docs/DESIGN.md §1): a calm night sky – deep blue-teal, moonlight accent, soft waves.
// Every screen uses these colours and components, on iPhone and Apple Watch, so numbers look the same
// everywhere. Colours adapt to Night (dark) and Dawn (light).

extension Color {
    /// A colour with a dark ("Night") and a light ("Dawn") value.
    init(night: UInt32, dawn: UInt32) {
        #if os(iOS)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .light ? dawn : night)
        })
        #else
        self.init(hex: night)
        #endif
    }

    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

#if os(iOS)
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

/// Serena's palette.
enum Palette {
    static let skyTop = Color(night: 0x0B1422, dawn: 0xDCE6F2)
    static let skyBottom = Color(night: 0x111C2E, dawn: 0xF7F2EA)
    static let background = Color(night: 0x0D1726, dawn: 0xF2F4F8)
    static let card = Color(night: 0x16233A, dawn: 0xFFFFFF)
    static let cardRaised = Color(night: 0x1D2D47, dawn: 0xEEF2F8)
    static let ink = Color(night: 0xEEF2F8, dawn: 0x14202F)
    static let inkSoft = Color(night: 0x9AA8BF, dawn: 0x5B6880)
    static let hairline = Color(night: 0x263754, dawn: 0xDDE3EC)

    /// The accent: moonlight teal.
    static let moon = Color(night: 0x8FD6C8, dawn: 0x2E9C8C)
    static let moonGlow = Color(night: 0xC9EFE6, dawn: 0x7FC9BC)

    static let deep = Color(night: 0x5B6CFF, dawn: 0x4656E0)
    static let core = Color(night: 0x7F9CFF, dawn: 0x6A86F0)
    static let rem = Color(night: 0xB79CFF, dawn: 0x8E6FE8)
    static let awake = Color(night: 0xFF9F6B, dawn: 0xE8793F)
    static let good = Color(night: 0x6FD39A, dawn: 0x2F9E62)
    static let heart = Color(night: 0xFF7AA2, dawn: 0xE0507E)
    static let hrv = Color(night: 0x5FD6C4, dawn: 0x1FA190)
    static let breath = Color(night: 0xB58CFF, dawn: 0x8B5CF0)
    static let oxygen = Color(night: 0x5CC8FF, dawn: 0x1E9AD6)
    static let temperature = Color(night: 0xFFC56B, dawn: 0xD99A2B)

    static func stage(_ stage: SleepStage) -> Color {
        switch stage {
        case .deep: deep
        case .rem: rem
        case .core, .asleep: core
        case .awake: awake
        case .inBed: inkSoft
        }
    }

    static func rating(_ rating: Rating) -> Color {
        switch rating {
        case .excellent: moon
        case .good: good
        case .fair: awake.opacity(0.75)
        case .poor: awake
        }
    }

    static func tone(_ tone: TrendTone) -> Color {
        switch tone {
        case .good: good
        case .neutral: core
        case .attention: awake
        }
    }

    /// Score colour (sleep and recovery, 0–100).
    static func score(_ score: Int) -> Color {
        switch score {
        case 85...: moon
        case 70..<85: good
        case 55..<70: temperature
        default: awake
        }
    }

    static func metric(_ metric: TrendMetric) -> Color {
        switch metric {
        case .sleepScore, .timeAsleep, .efficiency, .sleepBank: moon
        case .rem: rem
        case .deep: deep
        case .heartRateDip, .sleepingHeartRate: heart
        case .hrv, .recovery: hrv
        case .respiratoryRate: breath
        case .bedtime, .wakeTime, .latency: core
        }
    }
}

// MARK: - Backgrounds

/// The night sky behind the Tonight and Sleep headers: gradient, a few stars, a moon glow and two soft
/// wave silhouettes. Drawn, not an image; still under Reduce Motion.
struct NightSky: View {
    var height: CGFloat = 340
    var showsMoon = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Palette.skyTop, Palette.skyBottom], startPoint: .top, endPoint: .bottom)
            if scheme == .dark {
                TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 2.5)) { context in
                    Canvas { canvas, size in
                        let phase = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                        for index in 0..<46 {
                            let x = Self.unit(index * 7 + 1) * size.width
                            let y = Self.unit(index * 13 + 5) * size.height * 0.62
                            let radius = 0.6 + Self.unit(index * 3 + 2) * 1.1
                            let twinkle = 0.35 + 0.65 * abs(sin(phase / 3 + Double(index)))
                            canvas.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                                        with: .color(.white.opacity(0.55 * twinkle)))
                        }
                    }
                }
            }
            if showsMoon {
                Circle()
                    .fill(RadialGradient(colors: [Palette.moonGlow.opacity(scheme == .dark ? 0.35 : 0.55), .clear],
                                         center: .center, startRadius: 4, endRadius: 120))
                    .frame(width: 240, height: 240)
                    .offset(x: 110, y: -height * 0.45)
            }
            Waves(amplitude: 14, phase: 0.2)
                .fill(Palette.cardRaised.opacity(scheme == .dark ? 0.55 : 0.6))
                .frame(height: 90)
            Waves(amplitude: 10, phase: 1.4)
                .fill(Palette.background)
                .frame(height: 56)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// A stable pseudo-random 0…1 for star positions.
    static func unit(_ seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898) * 43_758.5453
        return x - x.rounded(.down)
    }
}

/// A soft wave silhouette (the icon's waves).
struct Waves: Shape {
    var amplitude: CGFloat
    var phase: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: amplitude))
        let steps = 48
        for step in 0...steps {
            let x = rect.width * CGFloat(step) / CGFloat(steps)
            let y = amplitude + amplitude * sin(CGFloat(step) / CGFloat(steps) * .pi * 2.2 + phase)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.closeSubpath()
        return path
    }
}

/// The screen background: the night sky's bottom colour.
struct SerenaBackground: View {
    var body: some View {
        Palette.background.ignoresSafeArea()
    }
}

// MARK: - Cards and text

extension View {
    /// A Serena content card (no border, 20 pt corners).
    func serenaCard(padding: CGFloat = 16, raised: Bool = false) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(raised ? Palette.cardRaised : Palette.card, in: .rect(cornerRadius: 20, style: .continuous))
    }

    /// The screen's background and text colour.
    func serenaScreen() -> some View {
        self
            .foregroundStyle(Palette.ink)
            .background(SerenaBackground())
    }
}

/// A caption with an SF Symbol above a value ("🛏 Zeit im Bett").
struct CaptionLabel: View {
    let title: String
    let symbol: String
    var color: Color = Palette.inkSoft

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }
}

/// A big number with a smaller unit: "7 h 57 min", "58,1 S/min", "95 %".
struct ValueText: View {
    let value: String
    var unit: String = ""
    var size: CGFloat = 30
    var color: Color = Palette.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
            if !unit.isEmpty {
                Text(unit)
                    .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }
        }
        .foregroundStyle(color)
        .contentTransition(.numericText())
    }
}

/// A section title in a scrolling screen.
struct SectionTitle: View {
    let title: String
    var subtitle: String?
    var trailing: AnyView?

    init(_ title: String, subtitle: String? = nil, trailing: AnyView? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(Palette.inkSoft)
                }
            }
            Spacer()
            trailing
        }
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Rings and bars

/// A thick, round-capped score ring that fills on appear.
struct ScoreRing: View {
    /// 0…1.
    let progress: Double
    var color: Color = Palette.moon
    var lineWidth: CGFloat = 14
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Palette.hairline.opacity(0.7), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, shown)))
                .stroke(AngularGradient(colors: [color.opacity(0.55), color, Palette.moonGlow],
                                        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .onAppear {
            if reduceMotion { shown = progress } else { withAnimation(.easeOut(duration: 0.8)) { shown = progress } }
        }
        .onChange(of: progress) { _, value in withAnimation(.snappy) { shown = value } }
        .accessibilityHidden(true)
    }
}

/// The big score ring with the number and a label inside ("88 · Ausgezeichnet").
struct ScoreDial: View {
    let score: Int?
    let caption: String
    var size: CGFloat = 190

    var body: some View {
        ZStack {
            ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0), lineWidth: size * 0.075)
            VStack(spacing: 2) {
                if let score {
                    ValueText(value: "\(score)", unit: "%", size: size * 0.24)
                } else {
                    Text("–").font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                }
                Text(caption)
                    .font(.system(size: max(11, size * 0.075), weight: .medium))
                    .foregroundStyle(Palette.inkSoft)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "\(caption), \($0) Prozent" } ?? "\(caption), noch kein Wert")
    }
}

/// A small share ring with a typical-range tick (stage tiles).
struct ShareRing: View {
    /// 0…1 share of the night.
    let share: Double
    var typical: ClosedRange<Double>?
    var color: Color
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            Circle().stroke(Palette.hairline, lineWidth: 4)
            if let typical {
                Circle()
                    .trim(from: max(0, min(1, typical.lowerBound)), to: max(0, min(1, typical.upperBound)))
                    .stroke(color.opacity(0.28), style: StrokeStyle(lineWidth: 8, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            Circle()
                .trim(from: 0, to: max(0.001, min(1, share)))
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The short bar under a rating word (Ausgezeichnet / Gut / Mittel / Schwach).
struct RatingBar: View {
    let rating: Rating

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline)
                Capsule().fill(Palette.rating(rating)).frame(width: proxy.size.width * rating.fill)
            }
        }
        .frame(width: 64, height: 4)
        .accessibilityHidden(true)
    }
}

/// "● Über normal" under a trend value.
struct StatusLabel: View {
    let status: TrendStatus
    let tone: TrendTone

    var body: some View {
        Label {
            Text(status.title)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Palette.tone(tone))
    }

    private var symbol: String {
        switch status {
        case .aboveNormal, .later: "arrow.up.circle.fill"
        case .belowNormal, .earlier: "arrow.down.circle.fill"
        case .debt: "exclamationmark.circle.fill"
        case .calibrating: "hourglass.circle.fill"
        case .noData: "minus.circle.fill"
        default: "checkmark.circle.fill"
        }
    }
}

/// A sparkline over a shaded typical-range band, with the last value as a dot.
struct BandSparkline: View {
    let samples: [TrendSample]
    var band: ClosedRange<Double>?
    var color: Color = Palette.moon

    var body: some View {
        Canvas { context, size in
            let values = samples.map(\.value)
            guard values.count >= 2 else { return }
            var low = values.min() ?? 0
            var high = values.max() ?? 1
            if let band {
                low = min(low, band.lowerBound)
                high = max(high, band.upperBound)
            }
            if high - low < 0.0001 { high = low + 1 }
            let pad = (high - low) * 0.12
            low -= pad
            high += pad
            func y(_ value: Double) -> CGFloat { size.height * CGFloat(1 - (value - low) / (high - low)) }
            func x(_ index: Int) -> CGFloat { size.width * CGFloat(index) / CGFloat(max(1, values.count - 1)) }
            if let band {
                let rect = CGRect(x: 0, y: y(band.upperBound), width: size.width,
                                  height: max(1, y(band.lowerBound) - y(band.upperBound)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color.opacity(0.16)))
            }
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: x(index), y: y(value))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let last = values.last {
                let point = CGPoint(x: x(values.count - 1), y: y(last))
                context.fill(Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)),
                             with: .color(Palette.card))
                context.stroke(Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)),
                               with: .color(color), lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A floating glass pill (the night's headline at the bottom of the night detail).
struct GlassPill<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            #if os(iOS)
            .glassEffect(.regular.interactive(), in: .capsule)
            #else
            .background(.ultraThinMaterial, in: .capsule)
            #endif
    }
}

// MARK: - Text helpers

extension NightStory.Mood {
    var symbol: String {
        switch self {
        case .great: "moon.stars.fill"
        case .good: "moon.fill"
        case .mixed: "moon.haze.fill"
        case .tough: "cloud.moon.fill"
        }
    }

    var color: Color {
        switch self {
        case .great: Palette.moon
        case .good: Palette.good
        case .mixed: Palette.temperature
        case .tough: Palette.awake
        }
    }
}
