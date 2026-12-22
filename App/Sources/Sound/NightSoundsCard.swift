import SwiftUI
import SwiftData
import Charts
import AVFoundation
import Observation
import BinisoftKit
import SerenaCore

/// "Nachtgeräusche" in the night detail: how much you snored, a 5-minute chart of the night, the sounds heard
/// with their time and – when clips are kept – a play button. Shows nothing when the night wasn't recorded.
struct NightSoundsCard: View {
    let wakeDay: String

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var recordings: [NightRecording]
    @State private var clipPlayer = NightClipPlayer()
    @State private var kind: NightSoundKind? = nil
    @State private var showsAll = false
    @State private var confirmDelete = false

    init(wakeDay: String) {
        self.wakeDay = wakeDay
        let day = wakeDay
        _recordings = Query(filter: #Predicate<NightRecording> { $0.wakeDay == day },
                            sort: \NightRecording.startedAt, order: .reverse)
    }

    var body: some View {
        if let recording = recordings.first, let report = recording.soundReport {
            content(recording: recording, report: report)
                .onDisappear { clipPlayer.stop() }
        }
    }

    // MARK: Card

    private func content(recording: NightRecording, report: NightSoundReport) -> some View {
        let clips = availableClips(recording)
        return VStack(alignment: .leading, spacing: Spacing.item + 2) {
            HStack(alignment: .firstTextBaseline) {
                CaptionLabel(title: "Nachtgeräusche", symbol: "waveform")
                Spacer()
                Text("\(SerenaFormat.clock(report.start, clock: .current))–\(SerenaFormat.clock(report.end, clock: .current))")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            header(report)
            Text(report.summaryText)
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            NightSoundsChart(report: report)
            NightSoundsLegend()
            events(report: report, clips: clips, recording: recording)
            footer(hasClips: !clips.isEmpty, recording: recording)
        }
        .serenaCard()
        .sensoryFeedback(.selection, trigger: kind)
    }

    private func header(_ report: NightSoundReport) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.item))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            ZStack {
                ScoreRing(progress: Double(report.snoreScore) / 100, color: Palette.breath, lineWidth: 8)
                VStack(spacing: 0) {
                    Text("\(report.snoreScore)")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                    Text("von 100")
                        .font(.caption2)
                        .foregroundStyle(Palette.textSecondary)
                        .minimumScaleFactor(0.6)
                }
                .lineLimit(1)
                .padding(10)
            }
            .frame(width: 74, height: 74)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schnarchwert")
            .accessibilityValue("\(report.snoreScore) von 100")
            VStack(alignment: .leading, spacing: 4) {
                Text(report.snoreLevel.title)
                    .font(.headline)
                ValueText(value: SerenaFormat.duration(report.snoreMinutes), size: 24)
                Text(snoreDetail(report))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
        }
    }

    private func snoreDetail(_ report: NightSoundReport) -> String {
        guard report.snoreMinutes >= 1 else { return "kaum geschnarcht" }
        return "geschnarcht · \(Int(report.snorePercent.rounded())) % der Nacht"
    }

    // MARK: Events

    private static let listedKinds: [NightSoundKind] = [.snoring, .coughing, .talking, .loudNoise]

    @ViewBuilder
    private func events(report: NightSoundReport, clips: Set<String>, recording: NightRecording) -> some View {
        let kinds = Self.listedKinds.filter { report.count($0) > 0 }
        let starred: Set<String> = Set(recording.soundClips.filter(\.isStarred).map(\.id))
        if kinds.isEmpty {
            Label("Keine Geräusche gefunden – eine ruhige Nacht.", systemImage: "moon.zzz")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.tight) {
                    NightSoundsChip(title: "Alle", count: nil, isSelected: kind == nil) { kind = nil }
                    ForEach(kinds, id: \.self) { item in
                        NightSoundsChip(title: item.title, count: report.count(item), isSelected: kind == item) {
                            kind = kind == item ? nil : item
                        }
                    }
                }
            }
            let listed: [NightSoundEvent] = listedEvents(report)
            let shown: [NightSoundEvent] = showsAll ? listed : Array(listed.prefix(6))
            VStack(spacing: 0) {
                ForEach(shown) { event in
                    NightSoundEventRow(event: event, hasClip: clips.contains(event.id),
                                       isPlaying: clipPlayer.playingID == event.id,
                                       isStarred: starred.contains(event.id),
                                       onPlay: { playClip(event.id) },
                                       onStar: { toggleStar(event.id, in: recording) })
                    if event.id != shown.last?.id {
                        Divider().overlay(Palette.divider)
                    }
                }
            }
            if listed.count > shown.count {
                Button {
                    showsAll = true
                } label: {
                    Text("Alle \(listed.count) anzeigen")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                }
                .tint(Palette.accent)
            }
        }
    }

    /// The listed kinds, filtered by the selected chip, in time order.
    private func listedEvents(_ report: NightSoundReport) -> [NightSoundEvent] {
        let selected = kind
        let matching = report.events.filter { event in
            guard Self.listedKinds.contains(event.kind) else { return false }
            guard let selected else { return true }
            return event.kind == selected
        }
        return matching.sorted { $0.start < $1.start }
    }

    // MARK: Privacy

    private func footer(hasClips: Bool, recording: NightRecording) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Label("Nur auf diesem iPhone", systemImage: "lock.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.accent)
            Text(retentionText)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if hasClips {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Text("Aufnahmen dieser Nacht löschen")
                        .font(.footnote)
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                }
                .confirmationDialog("Aufnahmen löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Löschen", role: .destructive) { deleteClips(of: recording) }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Die kurzen Aufnahmen dieser Nacht werden gelöscht. Die Auswertung bleibt.")
                }
            }
        }
        .padding(.top, 2)
    }

    private var retentionText: String {
        let settings = app.settings.value
        guard settings.keepClips else {
            return "Serena hört nur mit und speichert keine Aufnahmen – nur, wann welches Geräusch war."
        }
        guard settings.clipKeepDays > 0 else {
            return "Kurze Aufnahmen der Geräusche bleiben auf diesem iPhone, bis du sie löschst. Sie landen in keinem Backup."
        }
        let days = SerenaFormat.plural(settings.clipKeepDays, "Tag", "Tagen")
        return "Kurze Aufnahmen der Geräusche werden nach \(days) gelöscht – außer denen, die du mit dem Stern behältst. Sie landen in keinem Backup."
    }

    // MARK: Clips

    private func availableClips(_ recording: NightRecording) -> Set<String> {
        Set(recording.soundClips.map(\.id).filter { id in
            FileManager.default.fileExists(atPath: NightRecorder.clipURL(wakeDay: wakeDay, eventID: id).path)
        })
    }

    private func playClip(_ id: String) {
        clipPlayer.toggle(id: id, url: NightRecorder.clipURL(wakeDay: wakeDay, eventID: id))
    }

    private func toggleStar(_ id: String, in recording: NightRecording) {
        var clips = recording.soundClips
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[index].isStarred.toggle()
        recording.soundClips = clips
        save()
    }

    private func deleteClips(of recording: NightRecording) {
        guard !app.isSandbox, !app.launch.isDemo else { return }
        clipPlayer.stop()
        for clip in recording.soundClips {
            try? FileManager.default.removeItem(at: NightRecorder.clipURL(wakeDay: wakeDay, eventID: clip.id))
        }
        recording.soundClips = []
        save()
        app.toasts.show("Aufnahmen gelöscht", symbol: "trash")
    }

    private func save() {
        do {
            try modelContext.save()
        } catch {
            AppLog.warning("Night recording not saved: \(error.localizedDescription)", category: "sound")
        }
    }
}

// MARK: - Parts

/// The night in 5-minute bars (share of the bar spent snoring) with the other sounds as dots on top.
struct NightSoundsChart: View {
    let report: NightSoundReport

    private var markers: [NightSoundEvent] {
        report.events.filter { $0.kind == .coughing || $0.kind == .talking || $0.kind == .loudNoise }
    }

    var body: some View {
        let bins = report.bins
        let markers = self.markers
        return Chart {
            ForEach(bins) { bin in
                RectangleMark(xStart: .value("Beginn", bin.start),
                              xEnd: .value("Ende", bin.end),
                              yStart: .value("Null", 0.0),
                              yEnd: .value("Schnarchen", bin.snoreShare * 100))
                    .foregroundStyle(Palette.breath)
                    .cornerRadius(2)
            }
            ForEach(markers) { event in
                PointMark(x: .value("Zeit", event.start), y: .value("Lage", 112.0))
                    .foregroundStyle(NightSoundsLegend.color(event.kind))
                    .symbolSize(30)
            }
        }
        .chartYScale(domain: 0.0...120.0)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 50.0, 100.0]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let share = value.as(Double.self) {
                        Text("\(Int(share)) %")
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 2)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(SerenaFormat.clock(date, clock: .current))
                    }
                }
            }
        }
        .frame(height: 150)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schnarchen im Verlauf der Nacht")
        .accessibilityValue(report.summaryText)
    }
}

/// The chart's legend.
struct NightSoundsLegend: View {
    nonisolated static func color(_ kind: NightSoundKind) -> Color {
        switch kind {
        case .snoring: Palette.breath
        case .coughing: Palette.awake
        case .talking: Palette.oxygen
        case .loudNoise: Palette.temperature
        case .other: Palette.textSecondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ForEach([NightSoundKind.snoring, .coughing, .talking, .loudNoise], id: \.self) { kind in
                HStack(spacing: 5) {
                    Circle().fill(Self.color(kind)).frame(width: 8, height: 8)
                    Text(kind.title)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(Palette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityHidden(true)
    }
}

/// A filter chip ("Husten 2").
struct NightSoundsChip: View {
    let title: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if let count {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Palette.actionForeground : Palette.textSecondary)
                }
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, Spacing.item)
            .padding(.vertical, 7)
            .background(isSelected ? Palette.actionFill : Palette.surfaceRaised, in: .capsule)
            .foregroundStyle(isSelected ? Palette.actionForeground : Palette.textPrimary)
            .frame(minHeight: Spacing.touch)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One sound: kind, time, length and – with a kept clip – play and keep.
struct NightSoundEventRow: View {
    let event: NightSoundEvent
    let hasClip: Bool
    let isPlaying: Bool
    let isStarred: Bool
    let onPlay: () -> Void
    let onStar: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: event.kind.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NightSoundsLegend.color(event.kind))
                .frame(width: 30, height: 30)
                .background(NightSoundsLegend.color(event.kind).opacity(0.15), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Spacing.tight)
            if hasClip {
                Button(action: onStar) {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .foregroundStyle(isStarred ? Palette.accent : Palette.textSecondary)
                        .frame(width: Spacing.touch, height: Spacing.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isStarred ? "Aufnahme nicht mehr behalten" : "Aufnahme behalten")
                Button(action: onPlay) {
                    Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.accent)
                        .frame(width: Spacing.touch, height: Spacing.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Wiedergabe stoppen" : "Aufnahme anhören")
            }
        }
        .padding(.vertical, 4)
    }

    private var title: String {
        if event.kind == .snoring, let intensity = event.intensity {
            return "\(event.kind.title) · \(intensity.title)"
        }
        return event.kind.title
    }

    private var detail: String {
        let time = SerenaFormat.clock(event.start, clock: .current)
        let seconds = event.duration
        let length = seconds < 60 ? "\(max(1, Int(seconds.rounded()))) s" : SerenaFormat.duration(seconds / 60)
        return "\(time) · \(length)"
    }
}

/// Plays the kept clips of a night, one at a time.
@MainActor
@Observable
final class NightClipPlayer {
    private(set) var playingID: String?
    @ObservationIgnored private var player: AVAudioPlayer?
    private let delegate = SoundVoiceFileDelegate()

    init() {
        delegate.onFinish = { [weak self] id in
            guard let self, let player = self.player, ObjectIdentifier(player) == id else { return }
            self.stop()
        }
    }

    func toggle(id: String, url: URL) {
        if playingID == id {
            stop()
        } else {
            play(id: id, url: url)
        }
    }

    func play(id: String, url: URL) {
        stop()
        guard SoundSession.shared.setPlayingClip(true) else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = delegate
            guard player.play() else {
                SoundSession.shared.setPlayingClip(false)
                return
            }
            self.player = player
            playingID = id
        } catch {
            AppLog.warning("Clip not played: \(error.localizedDescription)", category: "sound")
            SoundSession.shared.setPlayingClip(false)
        }
    }

    func stop() {
        player?.stop()
        player = nil
        if playingID != nil {
            playingID = nil
            SoundSession.shared.setPlayingClip(false)
        }
    }
}
