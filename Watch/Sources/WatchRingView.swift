import SwiftUI
import SerenaCore

/// The full-screen wake screen while the alarm rings: the time, "Guten Morgen", a big Stopp (also the double tap)
/// and Schlummern, and why Serena woke you now. The haptic ramp runs through the alarm session.
struct WatchRingView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let alarm = model.alarm
        ScrollView {
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    TimelineView(.everyMinute) { context in
                        Text(SerenaFormat.clock(context.date, clock: .current))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Palette.ink)
                    }
                    Text("Guten Morgen")
                        .font(.headline)
                        .foregroundStyle(Palette.moonGlow)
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
                .tint(Palette.moon)
                .foregroundStyle(Color.black.opacity(0.85))
                .handGestureShortcut(.primaryAction)
                .accessibilityHint("Beendet den Wecker und deine Nacht")

                Button {
                    alarm.snooze()
                } label: {
                    Label("Schlummern · \(alarm.snoozeMinutes) min", systemImage: "zzz")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(Palette.core)

                if let reason = alarm.ringReason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 4)
        }
        .background(WatchRingSky())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// The dawn behind the wake screen: night blue fading into a soft moonlit glow.
struct WatchRingSky: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.skyTop, Palette.cardRaised, Palette.temperature.opacity(0.35)],
                           startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(RadialGradient(colors: [Palette.moonGlow.opacity(glow ? 0.45 : 0.25), .clear],
                                     center: .center, startRadius: 2, endRadius: 110))
                .frame(width: 220, height: 220)
                .offset(y: 70)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) { glow = true }
        }
    }
}
