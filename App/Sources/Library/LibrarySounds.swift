import SwiftUI
import BinisoftKit
import SerenaCore

/// "Klänge": calm background sounds made on the iPhone, with a sleep timer that fades out over the last minute.
/// The player bar above the sections opens the full-screen player (volume, timer).
struct LibrarySoundsSection: View {
    /// The sounds to show (the search may narrow them).
    var sounds: [GuideAmbience] = GuideAmbience.playable
    @Environment(AppModel.self) private var app
    /// The sleep timer for sounds started here, in minutes (0 = off).
    @AppStorage("serena.library.soundTimer") private var timerMinutes = 30

    static let timerOptions = [0, 15, 30, 45, 60, 90]

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Klänge", subtitle: "Ruhige Geräusche zum Einschlafen – direkt auf dem iPhone erzeugt")
            timerPicker
            LazyVGrid(columns: columns, spacing: 12) {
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
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
                ForEach(Self.timerOptions, id: \.self) { minutes in
                    Button {
                        timerMinutes = minutes
                        if app.player.isPlaying, app.player.guideKey == nil {
                            app.player.setTimer(minutes: minutes > 0 ? minutes : nil)
                        }
                    } label: {
                        Text(minutes == 0 ? "Kein Timer" : SerenaFormat.duration(Double(minutes)))
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(timerMinutes == minutes ? Palette.moon : Palette.card, in: .capsule)
                            .foregroundStyle(timerMinutes == minutes ? Color.black.opacity(0.85) : Palette.ink)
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

/// A sound tile: symbol, name, and a playing state.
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
                        .foregroundStyle(isPlaying ? Color.black.opacity(0.8) : Palette.moon)
                        .symbolEffect(.variableColor.iterative, isActive: isPlaying && !isPaused)
                    Spacer()
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(isPlaying ? Color.black.opacity(0.7) : Palette.inkSoft)
                }
                Text(sound.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isPlaying ? Color.black.opacity(0.85) : Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(minHeight: 96)
            .background(tileBackground, in: .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sound.title)
        .accessibilityValue(isPlaying ? "Läuft" : "")
        .accessibilityHint(isPlaying ? "Doppeltippen zum Stoppen" : "Doppeltippen zum Abspielen")
        .sensoryFeedback(.impact(weight: .light), trigger: isPlaying)
    }

    private var tileBackground: AnyShapeStyle {
        if isPlaying {
            return AnyShapeStyle(LinearGradient(colors: [Palette.moonGlow, Palette.moon], startPoint: .topLeading,
                                                endPoint: .bottomTrailing))
        }
        return AnyShapeStyle(Palette.card)
    }
}
