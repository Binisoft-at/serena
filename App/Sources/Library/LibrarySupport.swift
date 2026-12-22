import SwiftUI
import SerenaCore

/// What the Library's chips filter by.
enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, programs, guides, sounds, routines, learn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Alle"
        case .programs: "Programme"
        case .guides: "Anleitungen"
        case .sounds: "Klänge"
        case .routines: "Routinen"
        case .learn: "Wissen"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .programs: "calendar"
        case .guides: "headphones"
        case .sounds: "waveform"
        case .routines: "checklist"
        case .learn: "book"
        }
    }
}

/// Screens pushed inside the Library tab.
enum LibraryRoute: Hashable {
    case program(String)
    case article(String)
}

/// The filter chips under the title.
struct LibraryFilterChips: View {
    @Binding var selection: LibraryFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibraryFilter.allCases) { filter in
                    Button {
                        withAnimation(.snappy) { selection = filter }
                    } label: {
                        Label(filter.title, systemImage: filter.symbol)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(selection == filter ? Palette.moon : Palette.card, in: .capsule)
                            .foregroundStyle(selection == filter ? Color.black.opacity(0.85) : Palette.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == filter ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A rounded tile with an SF Symbol (rows and cards).
struct LibrarySymbolTile: View {
    let symbol: String
    var tint: Color = Palette.moon
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A row in a Library card: tile, title, subtitle and something on the right.
struct LibraryRow<Trailing: View>: View {
    let symbol: String
    var tint: Color = Palette.moon
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            LibrarySymbolTile(symbol: symbol, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}

/// A small chevron for tappable rows.
struct LibraryChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.inkSoft)
            .accessibilityHidden(true)
    }
}

/// A short status chip ("Läuft · Tag 4").
struct LibraryBadge: View {
    let text: String
    var tint: Color = Palette.moon

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.18), in: .capsule)
            .foregroundStyle(tint)
    }
}

enum LibrarySearch {
    /// Every word of the query appears in one of the fields (case and accents ignored).
    static func matches(_ query: String, _ fields: [String]) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = fields.joined(separator: " ")
        return words.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

extension View {
    /// The Library's section spacing.
    func librarySection() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }
}
