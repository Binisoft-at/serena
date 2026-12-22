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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Issues shown before "Alle anzeigen".
    private static let issueLimit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.section) {
            header
            ImportTotalsGrid(preview: preview)
            if !preview.counts.isEmpty {
                ImportSubheading(title: "Im Einzelnen")
                VStack(spacing: Spacing.tight) {
                    ForEach(preview.counts) { count in
                        ImportTypeRow(count: count)
                    }
                }
            }
            if !preview.settingChanges.isEmpty {
                ImportSubheading(title: "Einstellungen")
                VStack(alignment: .leading, spacing: Spacing.tight) {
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
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var issues: some View {
        let errors = preview.errors.count
        let warnings = preview.warnings.count
        let visible = showsAllIssues ? preview.issues : Array(preview.issues.prefix(Self.issueLimit))
        return VStack(alignment: .leading, spacing: Spacing.tight) {
            ImportSubheading(title: issueTitle(errors: errors, warnings: warnings))
            ForEach(visible) { issue in
                ImportIssueRow(issue: issue)
            }
            if preview.issues.count > Self.issueLimit {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { showsAllIssues.toggle() }
                } label: {
                    Text(moreTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: Spacing.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Text("Zeilen mit Fehler lässt Serena aus. Zeilen mit Hinweis importiert Serena mit der genannten Änderung. Die Zeilennummern sind die deiner Tabelle – die Kopfzeile ist Zeile 1.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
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
            .foregroundStyle(Palette.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// New / changed / unchanged / skipped over all record types. Numbers in text colours (the accent, primary,
/// secondary, warning), so they keep their contrast on the tile.
private struct ImportTotalsGrid: View {
    let preview: SerenaImport
    /// Tiles get wider with Dynamic Type, so "Übersprungen" still fits.
    @ScaledMetric(relativeTo: .caption) private var tileWidth: CGFloat = 96

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: Spacing.tight)], alignment: .leading,
                  spacing: Spacing.tight) {
            ImportTotalTile(title: "Neu", value: preview.creates, color: Palette.accent)
            ImportTotalTile(title: "Geändert", value: preview.updates, color: Palette.textPrimary)
            ImportTotalTile(title: "Unverändert", value: preview.unchanged, color: Palette.textSecondary)
            if preview.skipped > 0 {
                ImportTotalTile(title: "Übersprungen", value: preview.skipped, color: Palette.warningText)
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
            ValueText(value: "\(value)", size: 26, color: value > 0 ? color : Palette.textSecondary)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(Spacing.item)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// One record type: "Nächte – 3 neu · 1 geändert · 5 unverändert".
private struct ImportTypeRow: View {
    let count: SerenaImportCount
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 24

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.item) {
            Image(systemName: Self.symbol(count.type))
                .foregroundStyle(Palette.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            Text(count.type.title)
                .font(.body.weight(.medium))
            Spacer(minLength: Spacing.tight)
            Text(detail)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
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
                    .foregroundStyle(Palette.textSecondary)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
                Text(new.isEmpty ? "–" : new)
                    .foregroundStyle(Palette.accent)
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
                .foregroundStyle(issue.isError ? Palette.errorText : Palette.warningText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(place)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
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
    var tint: Color = Palette.accent
    /// The symbol column grows with Dynamic Type.
    @ScaledMetric(relativeTo: .title3) private var symbolWidth: CGFloat = 30

    var body: some View {
        HStack(spacing: Spacing.item) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Spacing.tight)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
