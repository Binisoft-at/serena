import SwiftUI
import SwiftData
import BinisoftKit
import SerenaCore

/// A guide as the Library shows it: built in (SerenaCore) or imported (a `Guide` record); an imported guide
/// with a built-in key replaces the built-in one.
struct LibraryGuideItem: Identifiable {
    var guide: SleepGuide
    var record: Guide?

    var id: String { guide.key }
    var isBuiltIn: Bool { record == nil }
    var isFavorite: Bool { record?.isFavorite ?? false }
}

enum LibraryGuides {
    /// Favourites first, then the built-in guides, then the imported ones.
    static func items(_ records: [Guide]) -> [LibraryGuideItem] {
        var byKey: [String: Guide] = [:]
        for record in records where !record.key.isEmpty {
            if let existing = byKey[record.key], existing.modifiedAt >= record.modifiedAt { continue }
            byKey[record.key] = record
        }
        var result: [LibraryGuideItem] = []
        for builtIn in BuiltInGuides.all {
            if let record = byKey.removeValue(forKey: builtIn.key) {
                result.append(LibraryGuideItem(guide: guide(record), record: record))
            } else {
                result.append(LibraryGuideItem(guide: builtIn, record: nil))
            }
        }
        let imported = byKey.values.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        result += imported.map { LibraryGuideItem(guide: guide($0), record: $0) }
        let favourites = result.filter(\.isFavorite)
        return favourites + result.filter { !$0.isFavorite }
    }

    /// The guide with `key`: an imported one first, then the built-in one.
    static func guide(_ key: String, records: [Guide]) -> SleepGuide? {
        if let record = records.filter({ $0.key == key }).max(by: { $0.modifiedAt < $1.modifiedAt }) {
            return guide(record)
        }
        return BuiltInGuides.guide(key)
    }

    static func guide(_ record: Guide) -> SleepGuide {
        let minutes = min(max(record.durationMinutes, 0), 10_000)
        return SleepGuide(key: record.key, title: record.title, kind: GuideKind.parse(record.kind) ?? .windDown,
                          voice: record.voice, ambience: GuideAmbience.parse(record.ambience) ?? GuideAmbience.none,
                          durationMinutes: minutes > 0 ? Int(minutes.rounded()) : nil, script: record.script)
    }

    /// The length to show: as written, else the timeline's estimate.
    static func minutes(_ guide: SleepGuide) -> Int {
        if let minutes = guide.durationMinutes, minutes > 0 { return minutes }
        return guide.timeline().minutes
    }

    /// "Atemübung · 6 min · Regen".
    static func subtitle(_ guide: SleepGuide) -> String {
        var parts = [guide.kind.title, "\(minutes(guide)) min"]
        if guide.ambience != .none { parts.append(guide.ambience.title) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Rows

/// A guide in the list: tap to play.
struct LibraryGuideRow: View {
    let item: LibraryGuideItem
    let isPlaying: Bool
    let onPlay: () -> Void
    let onFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onPlay) {
            LibraryRow(symbol: item.guide.kind.symbol, tint: Palette.breath, title: item.guide.title,
                       subtitle: LibraryGuides.subtitle(item.guide)) {
                HStack(spacing: Spacing.tight) {
                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.footnote)
                            .foregroundStyle(Palette.heart)
                            .accessibilityLabel("Favorit")
                    }
                    // Static on purpose: nothing pulses while a sound plays at night.
                    Image(systemName: isPlaying ? "waveform" : "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isPlaying ? "Läuft" : "")
        .accessibilityHint("Doppeltippen zum Abspielen")
        .contextMenu {
            Button("Abspielen", systemImage: "play.fill", action: onPlay)
            if item.record != nil {
                Button(item.isFavorite ? "Kein Favorit mehr" : "Favorit", systemImage: item.isFavorite ? "heart.slash" : "heart",
                       action: onFavorite)
                Button("Löschen", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
    }
}

/// What plays now, above the Routine tab's sections: tap to open the player.
struct LibraryNowPlayingBar: View {
    @Environment(AppModel.self) private var app
    let onOpen: () -> Void

    var body: some View {
        let player = app.player
        HStack(spacing: Spacing.item) {
            Button(action: onOpen) {
                HStack(spacing: Spacing.item) {
                    Image(systemName: player.guideKey == nil ? player.ambience.soundSymbol : "headphones")
                        .font(.title3)
                        .foregroundStyle(Palette.accent)
                        .frame(width: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.title ?? "Klang")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(2)
                        Text(player.isPaused ? "Pausiert" : "Läuft gerade")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Spacing.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Player")
            Button {
                player.togglePause()
            } label: {
                Image(systemName: player.isPaused ? "play.fill" : "pause.fill")
                    .font(.title3)
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.textPrimary)
            .accessibilityLabel(player.isPaused ? "Fortsetzen" : "Pausieren")
            Button {
                player.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.textPrimary)
            .accessibilityLabel("Stoppen")
        }
        .serenaCard(padding: Spacing.item, raised: true)
        .sensoryFeedback(.selection, trigger: player.isPaused)
    }
}

// MARK: - Player

/// The calm full-screen player for guides and sounds: breathing circle or the words being spoken, progress,
/// pause, background sound, its volume and the sleep timer. Always dark on a solid background – no stars,
/// no glow, nothing that pulses on its own; only the breathing circle moves, with your breath, and it stays
/// still under Reduce Motion.
struct LibraryPlayerView: View {
    @Environment(\.dismiss) private var dismiss

    static let timerOptions = [15, 30, 45, 60, 90]

    var body: some View {
        LibraryPlayerContent(onClose: { dismiss() })
            .environment(\.colorScheme, .dark)
            .statusBarHidden()
    }
}

/// The player's content, in the dark scheme set by `LibraryPlayerView`.
private struct LibraryPlayerContent: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let player = app.player
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, Spacing.page)
            ViewThatFits(in: .vertical) {
                main(player)
                ScrollView { main(player) }
            }
        }
        .foregroundStyle(Palette.textPrimary)
        .background(Palette.background, ignoresSafeAreaEdges: .all)
        .sensoryFeedback(.impact(weight: .light), trigger: player.breathStep)
    }

    private func main(_ player: SoundPlayer) -> some View {
        VStack(spacing: 22) {
            Spacer(minLength: Spacing.tight)
            if player.isPlaying {
                center(player)
                Spacer(minLength: Spacing.tight)
                controls(player)
            } else {
                finished
                Spacer(minLength: Spacing.tight)
            }
        }
        .padding(.horizontal, Spacing.section)
        .padding(.bottom, Spacing.section)
    }

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Schließen")
            Spacer()
            if app.player.isPlaying {
                Text(app.player.guideKey == nil ? "Klang" : (app.player.usesNaturalVoice ? "Natürliche Stimme" : "Anleitung"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
            Color.clear.frame(width: Spacing.touch, height: Spacing.touch)
                .accessibilityHidden(true)
        }
    }

    // MARK: Center

    @ViewBuilder
    private func center(_ player: SoundPlayer) -> some View {
        VStack(spacing: 18) {
            Text(player.title ?? "")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let phase = player.breath {
                LibraryBreathCircle(phase: phase, seconds: player.breathSeconds, step: player.breathStep,
                                    reduceMotion: reduceMotion)
                    .frame(width: 230, height: 230)
                if player.breathCycles > 1 {
                    Text("Runde \(player.breathCycle) von \(player.breathCycles)")
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                }
            } else if player.guideKey != nil {
                LibraryPlayerEmblem(symbol: "moon.stars.fill", size: 180)
                Text(player.caption ?? " ")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(6)
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: 110, alignment: .top)
                    .animation(reduceMotion ? nil : Animation.easeInOut(duration: Motion.gesture), value: player.caption)
            } else {
                LibraryPlayerEmblem(symbol: player.ambience.soundSymbol, size: 200)
            }
            if player.guideKey != nil {
                VStack(spacing: 6) {
                    ProgressView(value: player.progress)
                        .tint(Palette.accent)
                    HStack {
                        Text(LibraryPlayerFormat.time(player.elapsed))
                        Spacer()
                        Text("−" + LibraryPlayerFormat.time(max(0, player.duration - player.elapsed)))
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Fortschritt")
                .accessibilityValue("\(Int((player.progress * 100).rounded())) %")
            }
            timerLine(player)
        }
    }

    @ViewBuilder
    private func timerLine(_ player: SoundPlayer) -> some View {
        if let end = player.timerEndsAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, end.timeIntervalSince(context.date))
                Label("Timer: noch \(LibraryPlayerFormat.time(left))", systemImage: "timer")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.accent)
                    .monospacedDigit()
            }
        }
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "moon.zzz.fill")
                .font(.largeTitle)
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text("Gute Nacht")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Die Wiedergabe ist zu Ende.")
                .font(.body)
                .foregroundStyle(Palette.textSecondary)
            Button("Schließen", action: onClose)
                .serenaSecondaryAction()
        }
        .multilineTextAlignment(.center)
    }

    // MARK: Controls

    private func controls(_ player: SoundPlayer) -> some View {
        VStack(spacing: 22) {
            HStack(spacing: 34) {
                ambienceMenu(player)
                Button {
                    player.togglePause()
                } label: {
                    Image(systemName: player.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .frame(width: 78, height: 78)
                        .background(Palette.actionFill, in: .circle)
                        .foregroundStyle(Palette.actionForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPaused ? "Fortsetzen" : "Pausieren")
                .sensoryFeedback(.selection, trigger: player.isPaused)
                timerMenu(player)
            }
            if player.ambience != .none {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityHidden(true)
                    Slider(value: Binding(get: { Double(player.ambienceVolume) },
                                          set: { player.setAmbienceVolume(Float($0)) }),
                           in: 0...1)
                        .tint(Palette.accent)
                        .accessibilityLabel("Lautstärke Hintergrund")
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Spacing.touch)
            }
            Button {
                player.stop()
                onClose()
            } label: {
                Label("Beenden", systemImage: "stop.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .serenaSecondaryAction()
        }
    }

    private func ambienceMenu(_ player: SoundPlayer) -> some View {
        Menu {
            Picker("Hintergrund", selection: Binding(get: { player.ambience }, set: { player.switchAmbience($0) })) {
                ForEach(GuideAmbience.playable, id: \.self) { sound in
                    Label(sound.title, systemImage: sound.soundSymbol).tag(sound)
                }
                if player.guideKey != nil {
                    Label("Kein Hintergrund", systemImage: GuideAmbience.none.soundSymbol).tag(GuideAmbience.none)
                }
            }
        } label: {
            LibraryPlayerSideButton(symbol: player.ambience == .none ? "speaker.slash" : player.ambience.soundSymbol,
                                    title: "Klang")
        }
        .accessibilityLabel("Hintergrundklang")
        .accessibilityValue(player.ambience == .none ? "Aus" : player.ambience.title)
    }

    private func timerMenu(_ player: SoundPlayer) -> some View {
        Menu {
            Button("Kein Timer", systemImage: "timer.circle") { player.setTimer(minutes: nil) }
            ForEach(LibraryPlayerView.timerOptions, id: \.self) { minutes in
                Button(SerenaFormat.duration(Double(minutes))) { player.setTimer(minutes: minutes) }
            }
        } label: {
            LibraryPlayerSideButton(symbol: player.timerEndsAt == nil ? "timer" : "timer.circle.fill", title: "Timer")
        }
        .accessibilityLabel("Schlaftimer")
        .accessibilityValue(player.timerEndsAt == nil ? "Aus" : "An")
    }
}

/// The still emblem in the player's middle (a guide's moon, a sound's symbol): a solid circle, no glow.
struct LibraryPlayerEmblem: View {
    let symbol: String
    let size: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.3))
            .foregroundStyle(Palette.accent)
            .frame(width: size, height: size)
            .background(Palette.surface, in: .circle)
            .accessibilityHidden(true)
    }
}

/// A round side button of the player (sound, timer).
struct LibraryPlayerSideButton: View {
    let symbol: String
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 52, height: 52)
                .background(Palette.surfaceRaised, in: .circle)
            Text(title)
                .font(.caption2)
                .foregroundStyle(Palette.textSecondary)
        }
        .foregroundStyle(Palette.textPrimary)
    }
}

/// The breathing circle: grows while breathing in, rests while holding, shrinks while breathing out. A solid
/// fill and a fine ring; still (half size) under Reduce Motion.
struct LibraryBreathCircle: View {
    let phase: BreathPhase
    let seconds: Double
    let step: Int
    let reduceMotion: Bool

    @State private var scale: CGFloat = 0.6

    private var target: CGFloat {
        switch phase {
        case .inhale, .holdIn: 1.0
        case .exhale, .holdOut: 0.6
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Palette.accent.opacity(0.18))
                .scaleEffect(reduceMotion ? 0.85 : scale)
            Circle()
                .strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1.5)
                .scaleEffect(reduceMotion ? 0.85 : scale)
            Text(phase.cue)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, Spacing.section)
        }
        .onAppear { animate() }
        .onChange(of: step) { animate() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.cue)
    }

    private func animate() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: max(0.3, seconds))) {
            scale = target
        }
    }
}

enum LibraryPlayerFormat {
    /// 754 s → "12:34".
    static func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
