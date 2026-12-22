import SwiftUI

// The Buddy: Serena's approved art is the app icon – a lavender crescent moon hugging a cloud, a warm star,
// on an indigo tile. The app shows it only as that tile: the image as it is, clipped to a continuous rounded
// rectangle, never redrawn, never mirrored, and decorative (VoiceOver skips it; the text beside it carries the
// meaning). The tile's own gradient is the only gradient in the app.
//
// Where it appears: the Buddy row on the Heute card and empty states – one anchor per screen at most. Never in
// sheets, the tab bar, the bottom accessory, alarm screens, the player, the watch, widgets or complications.
// "Leise" (`BuddyPresence.quiet`) hides it; every function stays. iOS only: the generated image symbols exist
// in the iPhone app's asset catalog alone.

/// The Buddy tile from the 200 pt art (`SerenaBuddy`), for 80 pt and up.
struct BuddyFigure: View {
    let size: CGFloat

    init(size: CGFloat) {
        self.size = size
    }

    var body: some View {
        BuddyTile(image: Image(.serenaBuddy), size: size)
    }
}

/// The small Buddy tile from the 64 pt art (`SerenaBuddySmall`), for empty states and small places.
struct BuddyAvatar: View {
    let size: CGFloat

    init(size: CGFloat) {
        self.size = size
    }

    var body: some View {
        BuddyTile(image: Image(.serenaBuddySmall), size: size)
    }
}

/// The art in its tile: corners at 22.5 % of the size, like the icon.
private struct BuddyTile: View {
    let image: Image
    let size: CGFloat

    static let cornerRatio: CGFloat = 0.225

    var body: some View {
        image
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * Self.cornerRatio, style: .continuous))
            // The crescent opens to the right in the art; it never flips, not even in right-to-left layouts.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }
}

/// The figure at the size the text size leaves room for: 80 pt, 64 pt at xxLarge and xxxLarge, none at the
/// accessibility sizes (the text needs the width). `tilt` and `scale` come from the card, which decides when
/// the figure may move (`BuddyMemory`).
struct BuddyAnchorFigure: View {
    var tilt: Double = 0
    var scale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let size = Self.size(for: typeSize) {
            BuddyFigure(size: size)
                .rotationEffect(.degrees(tilt), anchor: .bottom)
                .scaleEffect(scale)
        }
    }

    /// nil: no figure at this text size.
    static func size(for typeSize: DynamicTypeSize) -> CGFloat? {
        if typeSize.isAccessibilitySize { return nil }
        return typeSize >= .xxLarge ? 64 : 80
    }
}

/// The Buddy's line on the Heute card: the figure, one short text, at most one text button, and „Hinweis
/// ausblenden“ (44 pt), which hides the row for this part of the day.
struct BuddyRow: View {
    let text: String
    /// A quieter second line under the text (the coach's "Wenn du noch nicht müde bist …").
    var note: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var showsFigure = true
    var tilt: Double = 0
    var scale: CGFloat = 1
    let onClose: () -> Void
    /// Called once the figure is on screen (the card decides whether it may move).
    var onFigureAppear: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.item) {
            if showsFigure {
                BuddyAnchorFigure(tilt: tilt, scale: scale)
                    .onAppear(perform: onFigureAppear)
            }
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(text)
                    .font(.body)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.accent)
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: Spacing.touch, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, showsFigure ? 4 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hinweis ausblenden")
            .padding(.top, -10)
            .padding(.trailing, -10)
        }
    }
}
