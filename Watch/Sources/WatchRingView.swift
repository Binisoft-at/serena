import SwiftUI
import SerenaCore

/// The full-screen wake screen while the alarm rings: the time, "Guten Morgen", a big Stopp (also the double tap)
/// and Schlummern, and why Serena woke you now (Core's text: what the watch noticed, never a sleep stage). The
/// haptic ramp runs through the alarm session. Static and on the system black: no glow, no loop.
struct WatchRingView: View {
    @Environment(WatchModel.self) private var model
    /// The clock's size at the default text size; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 46

    var body: some View {
        let alarm = model.alarm
        ScrollView {
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    TimelineView(.everyMinute) { context in
                        Text(SerenaFormat.clock(context.date, clock: .current))
                            .font(.system(size: clockSize, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Text("Guten Morgen")
                        .font(.headline)
                        .foregroundStyle(Palette.textPrimary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Button {
                    alarm.stop()
                } label: {
                    Label("Stopp", systemImage: "stop.fill")
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.actionFill)
                .foregroundStyle(Palette.actionForeground)
                .handGestureShortcut(.primaryAction)
                .accessibilityHint("Beendet den Wecker und deine Nacht")

                Button {
                    alarm.snooze()
                } label: {
                    Label("Schlummern · \(alarm.snoozeMinutes) min", systemImage: "zzz")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .buttonStyle(.bordered)
                .tint(Palette.accent)

                if let reason = alarm.ringReason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 4)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
