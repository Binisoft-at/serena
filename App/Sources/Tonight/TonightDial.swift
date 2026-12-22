import SwiftUI
import SerenaCore

/// The 24-hour bedtime dial (midnight at the top, noon at the bottom): the sleep arc from lights out (bed)
/// to the wake-up (alarm handle), the wind-down segment before it, the smart window as a band inside the end
/// of the arc and a marker for now. Dragging the alarm handle changes the wake time in 5-minute steps with a light
/// haptic tick; VoiceOver adjusts it with swipes up and down.
struct TonightDial: View {
    /// Wake time from the settings (minutes after midnight) – changes as soon as the settings do.
    let wakeMinutes: Int
    /// The wake time the lights-out and wind-down below were computed for (the analysis' plan).
    let plannedWakeMinutes: Int
    let lightsOutMinutes: Int?
    let windDownMinutes: Int?
    /// 0 = no smart window.
    let smartWindowMinutes: Int
    let alarmOn: Bool
    let clock: DayClock
    /// The time the now-marker shows (Heute's time, which demo launches can set); nil: the real time.
    var now: Date? = nil
    /// Called with the new wake time when a drag ends or VoiceOver adjusts it.
    let onChange: (Int) -> Void

    @State private var draft: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let space = "tonightDial"
    private static let lineWidth: CGFloat = 18

    private var wake: Int { draft ?? wakeMinutes }
    /// How far the wake time moved from the one the recommendation was made for.
    private var shift: Int { ClockMinutes.signedDifference(wake, plannedWakeMinutes) }
    private var lightsOut: Int? { lightsOutMinutes.map { Self.wrap($0 + shift) } }
    private var windDown: Int? { windDownMinutes.map { Self.wrap($0 + shift) } }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = side / 2 - Self.lineWidth / 2 - 14
            ZStack {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    dialCanvas(center: center, radius: radius, now: now ?? context.date)
                }
                hourLabels(center: center, radius: radius)
                Image(systemName: "moon.stars")
                    .font(.footnote)
                    .foregroundStyle(Palette.accent)
                    .position(Self.point(0, center: center, radius: radius - 52))
                Image(systemName: "sun.max")
                    .font(.footnote)
                    .foregroundStyle(Palette.warningText)
                    .position(Self.point(720, center: center, radius: radius - 52))
                centerText
                    .frame(width: max(0, radius * 1.15))
                    .position(center)
                if let lightsOut {
                    marker(symbol: "bed.double.fill", tint: Palette.accent)
                        .position(Self.point(Double(lightsOut), center: center, radius: radius))
                }
                handle
                    .gesture(drag(center: center))
                    .position(Self.point(Double(wake), center: center, radius: radius))
            }
            .coordinateSpace(.named(Self.space))
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: draft)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schlafplan, 24 Stunden")
        .accessibilityValue(accessibilityText)
        .accessibilityHint("Wische nach oben oder unten, um die Weckzeit um 5 Minuten zu ändern.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onChange(Self.wrap(wakeMinutes + 5))
            case .decrement:
                onChange(Self.wrap(wakeMinutes - 5))
            @unknown default:
                break
            }
        }
    }

    // MARK: Drawing

    private func dialCanvas(center: CGPoint, radius: CGFloat, now: Date) -> some View {
        let lightsOut = self.lightsOut
        let windDown = self.windDown
        let wake = self.wake
        let window = alarmOn ? smartWindowMinutes : 0
        let nowMinutes = clock.minutesAfterMidnight(now)
        let width = Self.lineWidth
        return Canvas { context, _ in
            func arc(from start: Int, to end: Int) -> Path {
                var stop = end
                while stop <= start { stop += 1440 }
                let steps = max(2, (stop - start) / 4)
                var path = Path()
                for step in 0...steps {
                    let minutes = Double(start) + Double(stop - start) * Double(step) / Double(steps)
                    let point = TonightDial.point(minutes, center: center, radius: radius)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                return path
            }
            // Track and hour ticks.
            let track = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.stroke(track, with: .color(Palette.divider), lineWidth: width)
            for hour in 0..<24 {
                let major = hour % 6 == 0
                let inner = TonightDial.point(Double(hour * 60), center: center, radius: radius - width / 2 - (major ? 9 : 6))
                let outer = TonightDial.point(Double(hour * 60), center: center, radius: radius - width / 2 - 2)
                var tick = Path()
                tick.move(to: inner)
                tick.addLine(to: outer)
                context.stroke(tick, with: .color(Palette.textSecondary.opacity(major ? 0.8 : 0.4)),
                               style: StrokeStyle(lineWidth: major ? 2 : 1, lineCap: .round))
            }
            // Wind-down before lights out.
            if let windDown, let lightsOut, windDown != lightsOut {
                context.stroke(arc(from: windDown, to: lightsOut), with: .color(Palette.accent.opacity(0.4)),
                               style: StrokeStyle(lineWidth: width, lineCap: .butt))
            }
            // Sleep from lights out to the wake-up.
            if let lightsOut, lightsOut != wake {
                context.stroke(arc(from: lightsOut, to: wake), with: .color(Palette.accent),
                               style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            // The smart window: a band inside the end of the arc.
            if window > 0 {
                context.stroke(arc(from: TonightDial.wrap(wake - window), to: wake), with: .color(Palette.surface.opacity(0.6)),
                               style: StrokeStyle(lineWidth: width * 0.55, lineCap: .round))
            }
            // Now.
            let dot = TonightDial.point(Double(nowMinutes), center: center, radius: radius)
            let rect = CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)
            context.fill(Path(ellipseIn: rect), with: .color(Palette.textPrimary))
            context.stroke(Path(ellipseIn: rect), with: .color(Palette.surface), lineWidth: 2)
        }
    }

    private func hourLabels(center: CGPoint, radius: CGFloat) -> some View {
        ZStack {
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                Text(String(format: "%02d", hour))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
                    .position(Self.point(Double(hour * 60), center: center, radius: radius - Self.lineWidth / 2 - 22))
            }
        }
    }

    private var centerText: some View {
        VStack(spacing: 2) {
            Text(alarmOn ? "Wecker" : "Aufwachen")
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
            ValueText(value: SerenaFormat.clock(wake), size: 32)
            if let lightsOut {
                let inBed = Self.wrap(wake - lightsOut)
                Text("\(SerenaFormat.duration(Double(inBed))) im Bett")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func marker(symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(Palette.surfaceRaised, in: .circle)
            .overlay(Circle().strokeBorder(tint.opacity(0.6), lineWidth: 1.5))
    }

    private var handle: some View {
        Image(systemName: alarmOn ? "alarm.fill" : "sun.horizon.fill")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Palette.actionForeground)
            .frame(width: 38, height: 38)
            .background(Palette.actionFill, in: .circle)
            .overlay(Circle().strokeBorder(Palette.surface, lineWidth: 3))
            .scaleEffect(draft == nil || reduceMotion ? 1 : 1.1)
            .animation(.easeOut(duration: Motion.fast), value: draft == nil)
            .frame(width: 48, height: 48)
            .contentShape(.circle)
    }

    private func drag(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: NamedCoordinateSpace.named(Self.space))
            .onChanged { value in
                let dx = Double(value.location.x - center.x)
                let dy = Double(value.location.y - center.y)
                guard dx * dx + dy * dy > 100 else { return }
                let angle = atan2(dy, dx) + Double.pi / 2
                let minutes = Int((angle / (2 * Double.pi) * 1440).rounded())
                let snapped = Self.wrap(Int((Double(minutes) / 5).rounded()) * 5)
                if draft != snapped { draft = snapped }
            }
            .onEnded { _ in
                if let draft, draft != wakeMinutes { onChange(draft) }
                draft = nil
            }
    }

    private var accessibilityText: String {
        var parts: [String] = []
        if let windDown { parts.append("Abendroutine ab \(SerenaFormat.clock(windDown))") }
        if let lightsOut { parts.append("Licht aus \(SerenaFormat.clock(lightsOut))") }
        parts.append("Aufwachen \(SerenaFormat.clock(wake))")
        parts.append(alarmOn ? "Wecker an" : "Wecker aus")
        return parts.joined(separator: ", ")
    }

    // MARK: Geometry

    /// The point of a clock time on the dial: midnight at the top, clockwise.
    nonisolated static func point(_ minutes: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = minutes / 1440 * 2 * Double.pi - Double.pi / 2
        return CGPoint(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)))
    }

    nonisolated static func wrap(_ minutes: Int) -> Int { ((minutes % 1440) + 1440) % 1440 }
}
