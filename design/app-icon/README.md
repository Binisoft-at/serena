# Serena's app icon and Buddy artwork

The app icon is Binisoft's approved Serena Buddy icon (Unison app icons, original look, v1.0, 22 Dec 2026): the lavender crescent moon with closed eyes, hugging a cloud, with a warm star, on an indigo tile. It is used unchanged. Do not redraw, trace, regenerate or recolour it.

| File | What it is |
|---|---|
| `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` | iPhone app icon: the delivered 1024 × 1024 PNG, opaque, square, no rounded corners |
| `Watch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` | Watch app icon: the same file; watchOS masks it to a circle, and the whole figure stays inside it |
| `design/icon-1024.png` | The same file again, for the README |
| `design/app-icon/Serena_Original_Crop.png` | The unchanged 294 × 260 crop from the approved Buddy family image, for comparison |
| `SerenaBuddy` (200 pt: 200, 400 and 600 px), iPhone asset catalog | The same icon artwork, only scaled down (Lanczos), for the Buddy tile in the app (`Image(.serenaBuddy)`) |
| `SerenaBuddySmall` (64 pt: 64, 128 and 192 px), iPhone asset catalog | The same, for small tiles (`Image(.serenaBuddySmall)`) |

SHA-256 of the delivered 1024 PNG: `a114846cb45a620989413340d9905b16f915f2df57614f14b806bfc1987589ad`.

The package has no approved dark, tinted or mono variants. The icon set therefore has no dark entry: in dark mode, iOS shows the same full-colour icon (its indigo background already suits dark mode), and the system derives tinted looks itself. The 1024 file is a classic upscale of an original that is about 300 pixels wide, not a new high-resolution master. When a higher-resolution master or approved variants exist, replace the files above and keep their names.

## The Buddy in the app

The app icon is also the Buddy. Inside the app it appears only as that tile (`App/Sources/Buddy/BuddyFigure.swift`):

- `BuddyFigure(size:)` uses `SerenaBuddy`, and `BuddyAvatar(size:)` uses `SerenaBuddySmall`. Both clip the art to a continuous rounded rectangle with a corner radius of 22.5 % of the size, like the icon.
- The art is never redrawn, recoloured, cropped out of its tile or mirrored: the crescent always opens to the right.
- It is decorative: VoiceOver skips it, and the text next to it carries the meaning. The tile's own colours are the only gradient in the app.
- At most one Buddy per screen: the Buddy row on the Heute card and empty states. It never appears in sheets, the tab bar, the bottom accessory, alarm screens, the player, the watch, widgets or complications.
- The setting „Buddy-Hinweise: Leise“ hides it.

The rules for size, motion and night views are in [docs/DESIGN.md](../../docs/DESIGN.md) §3.

The watch shows no Buddy, so its asset catalog holds only the app icon and the accent colour, and no Buddy image set. The generated image symbols exist per target. `SerenaBuddy` and `SerenaBuddySmall` are in the iPhone catalog only, which is why no code in `Shared/` may use them.
