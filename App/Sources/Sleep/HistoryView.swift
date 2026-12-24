import SwiftUI
import BinisoftKit
import SerenaCore

/// Every night, grouped by week or month, with filters, sorting and a search over tags and notes.
struct HistoryView: View {
    @Environment(AppModel.self) private var app
    @State private var grouping: TrendGrouping = .week
    @State private var sort: TrendSort = .newest
    @State private var filter: SleepHistoryFilter = .all
    @State private var query = ""

    /// - Parameter grouping: by week or by month at first (Heute's „Verlauf“ opens it by its segment).
    init(grouping: TrendGrouping = .week) {
        _grouping = State(initialValue: grouping)
    }

    var body: some View {
        let clock = app.analysis.clock
        let all = app.analysis.sleepOutcomes
        let shown = all.filter { matches($0) }
        let groups = Trends.grouped(shown, by: grouping, sort: sort, clock: clock)
        List {
            Section {
                Picker("Gruppieren nach", selection: $grouping) {
                    Text(TrendGrouping.week.title).tag(TrendGrouping.week)
                    Text(TrendGrouping.month.title).tag(TrendGrouping.month)
                }
                .pickerStyle(.segmented)
                SleepHistoryChips(filters: SleepHistoryFilter.choices(all, analysis: app.analysis), selected: $filter)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

            if groups.isEmpty {
                Section {
                    if all.isEmpty {
                        ContentUnavailableView("Noch keine Nächte", systemImage: "moon.zzz",
                                               description: Text("Sobald Serena Nächte hat, findest du sie hier."))
                    } else {
                        ContentUnavailableView("Keine passenden Nächte", systemImage: "line.3.horizontal.decrease.circle",
                                               description: Text("Ändere den Filter oder die Suche."))
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.outcomes) { outcome in
                            SleepHistoryRow(outcome: outcome)
                        }
                    } header: {
                        SleepHistoryGroupHeader(group: group)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .sleepBackground()
        .navigationTitle("Alle Nächte")
        .searchable(text: $query, prompt: "Tags und Notizen durchsuchen")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sortieren", selection: $sort) {
                        ForEach([TrendSort.newest, .bestScore, .worstScore, .longest], id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                } label: {
                    Label("Sortieren", systemImage: "arrow.up.arrow.down")
                }
            }
        }
    }

    private func matches(_ outcome: DayOutcome) -> Bool {
        guard filter.matches(outcome, analysis: app.analysis) else { return false }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return true }
        if outcome.tags.contains(where: { NightTag.title(of: $0).localizedCaseInsensitiveContains(text) }) { return true }
        if let note = app.analysis.log(outcome.wakeDay)?.note, note.localizedCaseInsensitiveContains(text) { return true }
        return false
    }
}

// MARK: - Filters

/// The history's quick filters.
enum SleepHistoryFilter: Hashable, Identifiable {
    case all
    /// Asleep more than 45 min under the night's need.
    case short
    /// 4 or more awakenings, or 45 min or more awake after falling asleep.
    case broken
    /// Sleep score 85 or more.
    case great
    case tag(String)
    case source(SourceKind)
    case diary

    var id: String {
        switch self {
        case .all: "all"
        case .short: "short"
        case .broken: "broken"
        case .great: "great"
        case .tag(let tag): "tag.\(tag)"
        case .source(let kind): "source.\(kind.rawValue)"
        case .diary: "diary"
        }
    }

    var title: String {
        switch self {
        case .all: "Alle"
        case .short: "Kurz"
        case .broken: "Unruhig"
        case .great: "Sehr gut"
        case .tag(let tag): NightTag.title(of: tag)
        case .source(let kind): kind.title
        case .diary: "Tagebuch"
        }
    }

    var symbol: String {
        switch self {
        case .all: "moon.stars"
        case .short: "hourglass.bottomhalf.filled"
        case .broken: "waveform.path"
        case .great: "star"
        case .tag(let tag): NightTag.named(tag)?.symbol ?? "tag"
        case .source(let kind): kind == .appleWatch ? "applewatch" : (kind == .iPhone ? "iphone" : "sensor")
        case .diary: "book.closed"
        }
    }

    @MainActor
    func matches(_ outcome: DayOutcome, analysis: AnalysisStore) -> Bool {
        switch self {
        case .all:
            return true
        case .short:
            guard let night = analysis.night(outcome.wakeDay), let asleep = night.metrics?.asleepMinutes,
                  let need = night.need else { return false }
            return asleep < Double(need.totalMinutes) - 45
        case .broken:
            guard let m = analysis.night(outcome.wakeDay)?.metrics else { return false }
            // A source that recorded no wake-ups can't say whether a night was restless.
            return m.interruptionsMeasured && (m.awakenings >= 4 || m.wasoMinutes >= 45)
        case .great:
            return (outcome.sleepScore ?? 0) >= 85
        case .tag(let tag):
            return outcome.tags.contains(tag)
        case .source(let kind):
            return analysis.night(outcome.wakeDay)?.night?.source.kind == kind
        case .diary:
            return analysis.night(outcome.wakeDay)?.isDiaryOnly ?? false
        }
    }

    /// The chips worth offering: the fixed ones, the sources in use (if more than one) and the most used tags.
    @MainActor
    static func choices(_ outcomes: [DayOutcome], analysis: AnalysisStore) -> [SleepHistoryFilter] {
        var list: [SleepHistoryFilter] = [.all, .short, .broken, .great]
        var kinds: [SourceKind: Int] = [:]
        var diary = 0
        for outcome in outcomes {
            guard let night = analysis.night(outcome.wakeDay) else { continue }
            if let kind = night.night?.source.kind {
                kinds[kind, default: 0] += 1
            } else {
                diary += 1
            }
        }
        if kinds.count + (diary > 0 ? 1 : 0) > 1 {
            list += kinds.keys.sorted { $0.defaultRank < $1.defaultRank }.map { SleepHistoryFilter.source($0) }
            if diary > 0 { list.append(.diary) }
        }
        var tagCounts: [String: Int] = [:]
        for outcome in outcomes {
            for tag in outcome.tags { tagCounts[tag, default: 0] += 1 }
        }
        let topTags = tagCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(8)
            .map { SleepHistoryFilter.tag($0.key) }
        return list + topTags
    }
}

private struct SleepHistoryChips: View {
    let filters: [SleepHistoryFilter]
    @Binding var selected: SleepHistoryFilter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.tight) {
                ForEach(filters) { item in
                    let isOn = item == selected
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) {
                            selected = isOn && item != .all ? .all : item
                        }
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(isOn ? Palette.actionForeground : Palette.textPrimary)
                            .background(isOn ? Palette.actionFill : Palette.surface, in: .capsule)
                            .overlay {
                                Capsule()
                                    .strokeBorder(isOn ? Color.clear : Palette.controlBorder, lineWidth: 1)
                            }
                            // The capsule stays compact; the tap target is at least 44 pt high.
                            .frame(minHeight: Spacing.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Rows

private struct SleepHistoryGroupHeader: View {
    let group: TrendGroup

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.title)
            Spacer()
            Text(summary)
                .monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Palette.textSecondary)
    }

    private var summary: String {
        var parts: [String] = []
        if let score = group.averages[.sleepScore] { parts.append("Ø \(Int(score.rounded()))") }
        if let asleep = group.averages[.asleepMinutes] { parts.append(SerenaFormat.duration(asleep)) }
        return parts.joined(separator: " · ")
    }
}

private struct SleepHistoryRow: View {
    let outcome: DayOutcome
    @Environment(AppModel.self) private var app
    /// 40 pt at the default text size; grows with the number, up to 64 pt.
    @ScaledMetric(relativeTo: .footnote) private var ringSize: CGFloat = 40

    var body: some View {
        let clock = app.analysis.clock
        let night = app.analysis.night(outcome.wakeDay)
        let segments = night.map { SleepSegments.of($0) } ?? []
        Button {
            app.sheet = .nightDetail(outcome.wakeDay)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    if let score = outcome.sleepScore {
                        let value = Int(score.rounded())
                        // Rows come and go while scrolling: the value at once, no sweep (and still at night).
                        ScoreRing(progress: score / 100, color: Palette.score(value), lineWidth: 4, animated: false)
                        Text("\(value)")
                            .font(.footnote.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .padding(6)
                    } else {
                        Circle()
                            .stroke(Palette.divider, lineWidth: 4)
                        Text("–")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                .frame(width: min(64, max(40, ringSize)), height: min(64, max(40, ringSize)))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(SleepDates.short(outcome.wakeDay, clock: clock))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Text(outcome.asleepMinutes.map { SerenaFormat.duration($0) } ?? "–")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.textPrimary)
                    }
                    if !segments.isEmpty {
                        SleepStageBar(segments: segments, height: 6)
                    }
                    if !outcome.tags.isEmpty || night?.isDiaryOnly == true {
                        Text(detail(night))
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Palette.surface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(clock: clock))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Öffnet die Details der Nacht")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if night?.isDiaryOnly == true {
                Button(role: .destructive) {
                    let toasts = app.toasts
                    app.store.trashDiaryNight(wakeDay: outcome.wakeDay, toasts: toasts)
                } label: {
                    Label("Löschen", systemImage: "trash")
                }
            }
            Button {
                app.sheet = .nightDetail(outcome.wakeDay)
            } label: {
                Label("Öffnen", systemImage: "moon.stars")
            }
            .tint(Palette.rem)
        }
    }

    private func detail(_ night: NightAnalysis?) -> String {
        var parts: [String] = []
        if night?.isDiaryOnly == true { parts.append("Tagebuch") }
        parts += outcome.tags.prefix(3).map { NightTag.title(of: $0) }
        if outcome.tags.count > 3 { parts.append("+\(outcome.tags.count - 3)") }
        return parts.joined(separator: " · ")
    }

    private func accessibilityText(clock: DayClock) -> String {
        var parts = [SleepDates.long(outcome.wakeDay, clock: clock)]
        if let score = outcome.sleepScore { parts.append("Schlafwert \(Int(score.rounded()))") }
        if let asleep = outcome.asleepMinutes { parts.append("geschlafen \(SerenaFormat.duration(asleep))") }
        if !outcome.tags.isEmpty { parts.append(outcome.tags.map { NightTag.title(of: $0) }.joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
    return NavigationStack { HistoryView() }
        .environment(model)
}
