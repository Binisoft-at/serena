import SwiftUI
import SerenaCore

/// What the Routine tab's chips filter by.
enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, routines, programs, guides, sounds, learn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Alle"
        case .routines: "Routinen"
        case .programs: "Programme"
        case .guides: "Anleitungen"
        case .sounds: "Klänge"
        case .learn: "Wissen"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .routines: "checklist"
        case .programs: "calendar"
        case .guides: "headphones"
        case .sounds: "waveform"
        case .learn: "book"
        }
    }
}

/// Screens pushed inside the Routine tab.
enum LibraryRoute: Hashable {
    case program(String)
    case article(String)
}

/// The filter chips above the sections. Each chip is at least 44 pt tall to tap.
struct LibraryFilterChips: View {
    @Binding var selection: LibraryFilter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.tight) {
                ForEach(LibraryFilter.allCases) { filter in
                    Button {
                        if reduceMotion {
                            selection = filter
                        } else {
                            withAnimation(.snappy(duration: Motion.standard)) { selection = filter }
                        }
                    } label: {
                        LibraryChipLabel(title: filter.title, symbol: filter.symbol, isSelected: selection == filter)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == filter ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A capsule chip (filters, timer choices): the action colour when selected, a quiet outline otherwise.
/// The capsule stays compact; the tap area around it is 44 pt tall.
struct LibraryChipLabel: View {
    let title: String
    var symbol: String?
    let isSelected: Bool

    var body: some View {
        Group {
            if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, Spacing.tight)
        .foregroundStyle(isSelected ? Palette.actionForeground : Palette.textPrimary)
        .background(isSelected ? Palette.actionFill : Palette.surface, in: .capsule)
        .overlay {
            Capsule().strokeBorder(isSelected ? Color.clear : Palette.divider, lineWidth: 1)
        }
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
    }
}

/// A rounded tile with an SF Symbol (rows and cards). Decorative: the row next to it says what it is.
struct LibrarySymbolTile: View {
    let symbol: String
    var tint: Color = Palette.accent
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A row in a Routine-tab card: tile, title, subtitle and something on the right.
struct LibraryRow<Trailing: View>: View {
    let symbol: String
    var tint: Color = Palette.accent
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: Spacing.item) {
            LibrarySymbolTile(symbol: symbol, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                }
            }
            Spacer(minLength: Spacing.tight)
            trailing
        }
        .padding(.vertical, Spacing.tight)
        .frame(minHeight: Spacing.touch)
        .contentShape(.rect)
    }
}

/// A small chevron for tappable rows.
struct LibraryChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.textSecondary)
            .accessibilityHidden(true)
    }
}

/// A short status chip ("Tag 4 von 14"). `tint` must be a text colour (accent, textSecondary, successText…).
struct LibraryBadge: View {
    let text: String
    var tint: Color = Palette.accent

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, Spacing.tight)
            .padding(.vertical, 4)
            .background(Palette.subtleSurface, in: .capsule)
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
    /// A section of the Routine tab: full width, leading.
    func librarySection() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
    }
}
