import SwiftUI
import BinisoftKit
import SerenaCore

/// The preview SerenaCore computes for an import: new / changed / unchanged per record type, the
/// settings that change (old → new), and every error and warning with its spreadsheet row number.
/// Texts that come from SerenaCore (type names, setting names, row messages) are shown as given.
struct ImportPreviewCard: View {
    let preview: SerenaImport
    let sourceName: String
    @State private var showsAllIssues = false

    /// Issues shown before "Alle anzeigen".
    private static let issueLimit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            ImportTotalsGrid(preview: preview)
            if !preview.counts.isEmpty {
                ImportSubheading(title: "Im Einzelnen")
                VStack(spacing: 10) {
                    ForEach(preview.counts) { count in
                        ImportTypeRow(count: count)
                    }
                }
            }
            if !preview.settingChanges.isEmpty {
                ImportSubheading(title: "Einstellungen")
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(preview.settingChanges) { change in
                        ImportSettingRow(change: change)
                    }
                }
            }
            if !preview.issues.isEmpty {
                issues
            }
        }
        .serenaCard()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            CaptionLabel(title: "Vorschau", symbol: "eye")
            Text(sourceName)
                .font(.headline)
                .lineLimit(2)
            Text(SerenaFormat.plural(preview.rowCount, "Zeile", "Zeilen") + " gelesen")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
        }
        .accessibilityElement(children: .combine)
    }

    private var issues: some View {
        let errors = preview.errors.count
        let warnings = preview.warnings.count
        let visible = showsAllIssues ? preview.issues : Array(preview.issues.prefix(Self.issueLimit))
        return VStack(alignment: .leading, spacing: 10) {
            ImportSubheading(title: issueTitle(errors: errors, warnings: warnings))
            ForEach(visible) { issue in
                ImportIssueRow(issue: issue)
            }
            if preview.issues.count > Self.issueLimit {
                Button(moreTitle) {
                    withAnimation(.snappy) { showsAllIssues.toggle() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.moon)
            }
            Text("Zeilen mit Fehler lässt Serena aus. Zeilen mit Hinweis importiert Serena mit der genannten Änderung. Die Zeilennummern sind die deiner Tabelle – die Kopfzeile ist Zeile 1.")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
        }
    }

    private var moreTitle: String {
        showsAllIssues ? "Weniger anzeigen" : "Alle \(preview.issues.count) anzeigen"
    }

    private func issueTitle(errors: Int, warnings: Int) -> String {
        var parts: [String] = []
        if errors > 0 { parts.append("\(errors) Fehler") }
        if warnings > 0 { parts.append(SerenaFormat.plural(warnings, "Hinweis", "Hinweise")) }
        return parts.joined(separator: " · ")
    }
}

/// A small heading inside a card.
private struct ImportSubheading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.inkSoft)
            .accessibilityAddTraits(.isHeader)
    }
}

/// New / changed / unchanged / skipped over all record types.
private struct ImportTotalsGrid: View {
    let preview: SerenaImport

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], alignment: .leading, spacing: 10) {
            ImportTotalTile(title: "Neu", value: preview.creates, color: Palette.moon)
            ImportTotalTile(title: "Geändert", value: preview.updates, color: Palette.core)
            ImportTotalTile(title: "Unverändert", value: preview.unchanged, color: Palette.inkSoft)
            if preview.skipped > 0 {
                ImportTotalTile(title: "Übersprungen", value: preview.skipped, color: Palette.awake)
            }
        }
    }
}

private struct ImportTotalTile: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ValueText(value: "\(value)", size: 26, color: value > 0 ? color : Palette.inkSoft)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardRaised, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// One record type: "Nächte – 3 neu · 1 geändert · 5 unverändert".
private struct ImportTypeRow: View {
    let count: SerenaImportCount

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: Self.symbol(count.type))
                .foregroundStyle(Palette.moon)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(count.type.title)
                .font(.body.weight(.medium))
            Spacer(minLength: 8)
            Text(detail)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSoft)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if count.type == .setting { return "\(count.updated) geändert" }
        var parts: [String] = []
        if count.new > 0 { parts.append("\(count.new) neu") }
        if count.updated > 0 { parts.append("\(count.updated) geändert") }
        if count.unchanged > 0 { parts.append("\(count.unchanged) unverändert") }
        return parts.joined(separator: " · ")
    }

    static func symbol(_ type: SerenaRowType) -> String {
        switch type {
        case .night: "moon.fill"
        case .routine: "checklist"
        case .habitCheck: "checkmark.circle"
        case .program: "list.bullet.clipboard"
        case .programDay: "calendar"
        case .guide: "headphones"
        case .setting: "gearshape"
        case .note: "lightbulb"
        }
    }
}

/// "Aufwachzeit Montag: 06:45 → 06:30", "Smartes Wecken: An → Aus" (names and values from SerenaCore; the
/// change keeps the CSV values, which the import writes back).
private struct ImportSettingRow: View {
    let change: SettingChange

    private var old: String { SerenaSettings.settingValueText(change.key, change.old) }
    private var new: String { SerenaSettings.settingValueText(change.key, change.new) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(change.title)
                .font(.subheadline.weight(.medium))
            HStack(spacing: 6) {
                Text(old.isEmpty ? "–" : old)
                    .foregroundStyle(Palette.inkSoft)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                    .accessibilityHidden(true)
                Text(new.isEmpty ? "–" : new)
                    .foregroundStyle(Palette.moon)
            }
            .font(.subheadline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
    }

    private var spokenText: String {
        let before = old.isEmpty ? "leer" : old
        let after = new.isEmpty ? "leer" : new
        return "\(change.title): bisher \(before), neu \(after)"
    }
}

/// An error or warning with the row it belongs to ("Zeile 4 · Nights").
private struct ImportIssueRow: View {
    let issue: SerenaImportIssue

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: issue.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(issue.isError ? Palette.awake : Palette.temperature)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(place)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                Text(issue.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
    }

    private var spokenText: String {
        let kind = issue.isError ? "Fehler" : "Hinweis"
        return "\(kind), \(place): \(issue.message)"
    }

    private var place: String {
        let row = issue.row > 0 ? "Zeile \(issue.row)" : "Ganze Datei"
        guard let type = issue.type else { return row }
        return row + " · " + type.title
    }
}

/// A row that opens another sheet ("KI-Vorlage ›").
struct ImportLinkRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var tint: Color = Palette.moon

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSoft)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.inkSoft)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
