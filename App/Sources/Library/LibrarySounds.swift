import SwiftUI
import BinisoftKit
import SerenaCore

/// "Klänge": calm background sounds made on the iPhone, with a sleep timer that fades out over the last minute.
/// The player bar above the sections opens the full-screen player (volume, timer).
struct LibrarySoundsSection: View {
    /// The sounds to show (the search may narrow them).
    var sounds: [GuideAmbience] = GuideAmbience.playable
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The sleep timer for sounds started here, in minutes (0 = off).
    @AppStorage("serena.library.soundTimer") private var timerMinutes = 30

    static let timerOptions = [0, 15, 30, 45, 60, 90]

    /// Two tiles side by side; one per row at accessibility text sizes.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 280 : 150), spacing: Spacing.item)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.item) {
            SectionTitle("Klänge", subtitle: "Ruhige Geräusche zum Einschlafen – direkt auf dem iPhone erzeugt")
            timerPicker
            LazyVGrid(columns: columns, spacing: Spacing.item) {
                ForEach(sounds, id: \.self) { sound in
                    LibrarySoundTile(sound: sound, isPlaying: isPlaying(sound), isPaused: app.player.isPaused) {
                        toggle(sound)
                    }
                }
            }
        }
        .librarySection()
    }

    private var timerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                Image(systemName: "timer")
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
                ForEach(Self.timerOptions, id: \.self) { minutes in
                    Button {
                        timerMinutes = minutes
                        if app.player.isPlaying, app.player.guideKey == nil {
                            app.player.setTimer(minutes: minutes > 0 ? minutes : nil)
                        }
                    } label: {
                        LibraryChipLabel(title: minutes == 0 ? "Kein Timer" : SerenaFormat.duration(Double(minutes)),
                                         isSelected: timerMinutes == minutes)
                            .monospacedDigit()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(minutes == 0 ? "Kein Timer" : "Timer \(SerenaFormat.duration(Double(minutes)))")
                    .accessibilityAddTraits(timerMinutes == minutes ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: timerMinutes)
    }

    private func isPlaying(_ sound: GuideAmbience) -> Bool {
        app.player.isPlaying && app.player.guideKey == nil && app.player.ambience == sound
    }

    private func toggle(_ sound: GuideAmbience) {
        if isPlaying(sound) {
            app.player.fadeOutAndStop(seconds: 2)
        } else {
            app.player.play(ambience: sound, minutes: timerMinutes > 0 ? timerMinutes : nil)
        }
    }
}

/// A sound tile: symbol, name, and a playing state (solid action colour while it plays; still, no pulse).
struct LibrarySoundTile: View {
    let sound: GuideAmbience
    let isPlaying: Bool
    let isPaused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: sound.soundSymbol)
                        .font(.title2)
                        .foregroundStyle(isPlaying ? Palette.actionForeground : Palette.accent)
                    Spacer()
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(isPlaying ? Palette.actionForeground : Palette.textSecondary)
                }
                .accessibilityHidden(true)
                Text(sound.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isPlaying ? Palette.actionForeground : Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Spacing.item + 4)
            .frame(minHeight: 96)
            .background(isPlaying ? Palette.actionFill : Palette.surface,
                        in: .rect(cornerRadius: Radius.small, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                    .strokeBorder(isPlaying ? Color.clear : Palette.divider, lineWidth: 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sound.title)
        .accessibilityValue(isPlaying ? (isPaused ? "Pausiert" : "Läuft") : "")
        .accessibilityHint(isPlaying ? "Doppeltippen zum Stoppen" : "Doppeltippen zum Abspielen")
        .sensoryFeedback(.impact(weight: .light), trigger: isPlaying)
    }
}
