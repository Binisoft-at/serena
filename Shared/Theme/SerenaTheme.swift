import SwiftUI
import SerenaCore

// Serena's look: the tokens of the Unison Buddy handoff (DATA/design_tokens.json). Calm and plain: a warm
// off-white day theme and a deep indigo night theme, one lavender accent, solid backgrounds and cards.
// Gradients appear only inside the Buddy tile (the app icon art), never behind content. Native system
// font with tabular numerals, Dynamic Type everywhere. Liquid Glass stays for floating controls.
//
// Every screen uses these colours and components, on iPhone and Apple Watch, so numbers look the same
// everywhere. Colours adapt to dark ("night") and light ("dawn"); the watch always uses the dark values.
//
// Contrast (WCAG 2.x, opaque pairs): every text token on background, surface, surfaceRaised and
// subtleSurface passes 4.5:1 in both themes. Lowest pairs: light textSecondary on subtleSurface 5.43:1,
// dark accent on surfaceRaised 6.95:1. actionForeground on actionFill: 7.66:1 light, 8.54:1 dark. White on
// the dark actionFill is only 1.87:1, so a label on actionFill always uses actionForeground.
// The data colours (deep … temperature) are for chart marks only: several fail 4.5:1 as text in light mode.

extension Color {
    /// A colour with a dark ("night") and a light ("dawn") value.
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
    // MARK: Semantic tokens (handoff colour.light / colour.dark)

    /// The screen background.
    static let background = Color(night: 0x111727, dawn: 0xF8F7F4)
    /// A content card.
    static let surface = Color(night: 0x1B2438, dawn: 0xFFFFFF)
    /// A card on a card, a selected row, a raised tile.
    static let surfaceRaised = Color(night: 0x25314A, dawn: 0xEFEEE9)
    static let textPrimary = Color(night: 0xF5F7FC, dawn: 0x17213B)
    static let textSecondary = Color(night: 0xB8C2D6, dawn: 0x526078)
    /// Separators, ring and bar tracks, the card outline. Not for text.
    static let divider = Color(night: 0x3C4860, dawn: 0xD8DDE5)
    /// Outlines of unselected chips and check boxes (3:1 against surface and background).
    static let controlBorder = Color(night: 0x9AA9C2, dawn: 0x6D7890)
    /// The keyboard focus ring.
    static let focus = Color(night: 0xA8C8FF, dawn: 0x2459AE)
    static let successText = Color(night: 0x8DDAB0, dawn: 0x17653F)
    static let warningText = Color(night: 0xF1CD79, dawn: 0x825500)
    static let errorText = Color(night: 0xFFABB4, dawn: 0xAD2636)
    /// The icon's indigo. For the icon and illustration only, never as text or icon in dark mode (2.0:1).
    static let brand = Color(night: 0x4D46A6, dawn: 0x4D46A6)
    /// Links, icons, selected states, accent text (handoff accent_text).
    static let accent = Color(night: 0xBEB5FF, dawn: 0x4D46A6)
    /// The fill of the primary action.
    static let actionFill = Color(night: 0xBEB5FF, dawn: 0x4D46A6)
    /// Text and symbols on actionFill.
    static let actionForeground = Color(night: 0x17213B, dawn: 0xFFFFFF)
    /// A quiet tinted area: a selected day chip, a hint box.
    static let subtleSurface = Color(night: 0x25314A, dawn: 0xF0ECEF)
    /// Text on subtleSurface.
    static let onSubtle = Color(night: 0xF5F7FC, dawn: 0x17213B)

    // MARK: Old names (aliases with the new values; switch to the token names when you touch a site)

    static var card: Color { surface }
    static var cardRaised: Color { surfaceRaised }
    static var ink: Color { textPrimary }
    static var inkSoft: Color { textSecondary }
    static var hairline: Color { divider }
    static var moon: Color { accent }

    // MARK: Data colours (chart marks only; text uses successText / warningText / errorText)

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
        case .inBed: textSecondary
        }
    }

    /// A rating word, its bar and its icon. Text-safe; no red for a night.
    static func rating(_ rating: Rating) -> Color {
        switch rating {
        case .excellent: accent
        case .good: successText
        case .fair, .poor: warningText
        }
    }

    /// A trend status (text and icon).
    static func tone(_ tone: TrendTone) -> Color {
        switch tone {
        case .good: successText
        case .neutral: textSecondary
        case .attention: warningText
        }
    }

    /// Score colour (sleep score, 0–100). Text-safe; always show the word label as well.
    static func score(_ score: Int) -> Color {
        switch ScoreLabel(score: score) {
        case .excellent: accent
        case .good: successText
        case .fair, .poor: warningText
        }
    }

    /// The colour of a trend metric's line, band and icon.
    static func metric(_ metric: TrendMetric) -> Color {
        switch metric {
        case .sleepScore, .timeAsleep, .efficiency, .sleepBank: accent
        case .rem: rem
        case .deep: deep
        case .heartRateDip, .sleepingHeartRate: heart
        case .hrv: hrv
        case .respiratoryRate: breath
        case .bedtime, .wakeTime, .latency: core
        }
    }
}

// MARK: - Metrics

/// Spacing in points (handoff layout and spacing scale).
enum Spacing {
    /// Between closely related items (a label and its value).
    static let tight: CGFloat = 8
    /// Between items in a card or a row.
    static let item: CGFloat = 12
    /// Inside a card.
    static let cardPadding: CGFloat = 20
    /// The page margin.
    static let page: CGFloat = 20
    /// Between cards and sections.
    static let section: CGFloat = 24
    /// The smallest touch target.
    static let touch: CGFloat = 44
}

/// Corner radii in points.
enum Radius {
    static let card: CGFloat = 24
    /// Tiles, chips and boxes inside a card.
    static let small: CGFloat = 16
    static let button: CGFloat = 16
}

/// Animation durations in seconds. Check Reduce Motion before animating, and keep night views still.
enum Motion {
    static let fast: TimeInterval = 0.16
    static let standard: TimeInterval = 0.24
    /// A gesture or a fill (the score ring).
    static let gesture: TimeInterval = 0.6
    /// The longest a confirmed-save acknowledgement may take. Never at night.
    static let celebrationMax: TimeInterval = 0.9
}

// MARK: - Backgrounds

/// The screen background: solid, no gradient.
struct SerenaBackground: View {
    var body: some View {
        Palette.background.ignoresSafeArea()
    }
}

// MARK: - Cards, screens and buttons

extension View {
    /// A Serena content card: solid surface, 24 pt continuous corners, a divider outline (raised cards have none).
    func serenaCard(padding: CGFloat = Spacing.cardPadding, raised: Bool = false) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(raised ? Palette.surfaceRaised : Palette.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                            .strokeBorder(raised ? Color.clear : Palette.divider, lineWidth: 1)
                    }
            }
    }

    /// The screen's solid background and text colour.
    func serenaScreen() -> some View {
        self
            .foregroundStyle(Palette.textPrimary)
            .background(SerenaBackground())
    }

    /// The screen's main action (put it on a Button): filled in actionFill with the label in
    /// actionForeground, 16 pt corners, large, at least 44 pt high.
    func serenaPrimaryAction() -> some View {
        self
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: Radius.button))
            .controlSize(.large)
            .tint(Palette.actionFill)
            .foregroundStyle(Palette.actionForeground)
            .frame(minHeight: Spacing.touch)
    }

    /// A secondary action (put it on a Button): bordered, accent label, 16 pt corners, large, at least 44 pt high.
    func serenaSecondaryAction() -> some View {
        self
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: Radius.button))
            .controlSize(.large)
            .tint(Palette.accent)
            .frame(minHeight: Spacing.touch)
    }
}

// MARK: - Text

/// A caption with an SF Symbol ("Zeit im Bett"). The colour tints the symbol; the words stay in
/// textSecondary so they always read at 4.5:1, whatever data colour the symbol gets.
struct CaptionLabel: View {
    let title: String
    let symbol: String
    var color: Color = Palette.textSecondary

    var body: some View {
        Label {
            Text(title)
                .foregroundStyle(Palette.textSecondary)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.caption.weight(.medium))
        .labelStyle(.titleAndIcon)
    }
}

/// A big number with a smaller unit: "7 h 57 min", "58,1 S/min", "95 %". System font with tabular
/// numerals; `size` is the size at the default text size and grows with Dynamic Type.
struct ValueText: View {
    let value: String
    var unit: String
    var size: CGFloat
    var color: Color
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1

    init(value: String, unit: String = "", size: CGFloat = 30, color: Color = Palette.textPrimary) {
        self.value = value
        self.unit = unit
        self.size = size
        self.color = color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: size * scale, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
            if !unit.isEmpty {
                Text(unit)
                    .font(.system(size: size * 0.5 * scale, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .contentTransition(.numericText())
        .accessibilityElement(children: .combine)
    }
}

/// A section title in a scrolling screen. The trailing view moves under the title at accessibility sizes.
struct SectionTitle: View {
    let title: String
    var subtitle: String?
    var trailing: AnyView?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, subtitle: String? = nil, trailing: AnyView? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    titles
                    trailing
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    titles
                    Spacer(minLength: Spacing.tight)
                    trailing
                }
            }
        }
        .padding(.top, Spacing.tight)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }
}

// MARK: - Rings and bars

/// A thick, round-capped score ring: a solid stroke on a divider track. It fills once on appear
/// (Motion.gesture); under Reduce Motion it shows the value at once.
struct ScoreRing: View {
    /// 0…1.
    let progress: Double
    var color: Color = Palette.accent
    var lineWidth: CGFloat = 14
    /// Fills once on appear. False: shows the value at once (views that stay still, e.g. at night).
    var animated = true
    @State private var shown: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(progress: Double, color: Color = Palette.accent, lineWidth: CGFloat = 14, animated: Bool = true) {
        self.progress = progress
        self.color = color
        self.lineWidth = lineWidth
        self.animated = animated
        // A still ring has its value in the very first frame (the watch's score on a wrist raise), not an empty
        // track that fills a moment later.
        _shown = State(initialValue: animated ? 0 : progress)
    }

    var body: some View {
        ZStack {
            Circle().stroke(Palette.divider, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, shown)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
        }
        .onAppear {
            if reduceMotion || !animated {
                shown = progress
            } else {
                withAnimation(.easeOut(duration: Motion.gesture)) { shown = progress }
            }
        }
        .onChange(of: progress) { _, value in
            if reduceMotion || !animated {
                shown = value
            } else {
                withAnimation(.easeOut(duration: Motion.standard)) { shown = value }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The big score ring with the number and a label inside ("88 · Ausgezeichnet"). The ring grows a little
/// with Dynamic Type; at accessibility sizes the label moves under the ring so it can grow freely.
struct ScoreDial: View {
    let score: Int?
    let caption: String
    var size: CGFloat
    /// False: the ring shows the value at once (views that stay still at night).
    var animated: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    @ScaledMetric(relativeTo: .footnote) private var captionScale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    init(score: Int?, caption: String, size: CGFloat = 190, animated: Bool = true) {
        self.score = score
        self.caption = caption
        self.size = size
        self.animated = animated
    }

    private var dimension: CGFloat { size * min(max(scale, 1), 1.3) }

    private var number: String {
        if let score { return String(score) }
        return "–"
    }

    var body: some View {
        VStack(spacing: Spacing.tight) {
            ZStack {
                ScoreRing(progress: Double(score ?? 0) / 100, color: Palette.score(score ?? 0),
                          lineWidth: dimension * 0.075, animated: animated)
                VStack(spacing: 2) {
                    Text(number)
                        .font(.system(size: dimension * 0.24, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                    if !typeSize.isAccessibilitySize {
                        Text(caption)
                            .font(.system(size: max(11, size * 0.075) * min(max(captionScale, 0.9), 1.4),
                                          weight: .medium))
                            .foregroundStyle(Palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                }
                .frame(maxWidth: dimension * 0.7)
            }
            .frame(width: dimension, height: dimension)
            if typeSize.isAccessibilitySize {
                Text(caption)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "\(caption), \($0) von 100" } ?? "\(caption), noch kein Wert")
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
            Circle().stroke(Palette.divider, lineWidth: 4)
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
                Capsule().fill(Palette.divider)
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
        case .debt: "moon.circle.fill"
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
    var color: Color = Palette.accent
    /// The ring on the last point marks the card's own night; off when that night has no value, so an older
    /// night doesn't look like it.
    var marksLast = true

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
            if marksLast, let last = values.last {
                let point = CGPoint(x: x(values.count - 1), y: y(last))
                context.fill(Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)),
                             with: .color(Palette.surface))
                context.stroke(Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)),
                               with: .color(color), lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A floating glass pill (the night's headline at the bottom of the night detail). Liquid Glass is a
/// system material, not a decorative gradient, so it stays.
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

    /// Text-safe; no red for a night.
    var color: Color {
        switch self {
        case .great: Palette.accent
        case .good: Palette.successText
        case .mixed, .tough: Palette.warningText
        }
    }
}
