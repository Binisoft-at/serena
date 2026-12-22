import SwiftUI
import TipKit
import SerenaCore

/// Contextual hints (TipKit, set up by `BinisoftTips.configure()` at launch). Each shows once until it is
/// dismissed; Settings → Hilfe → "Hinweise wieder zeigen" brings them back. Demo launches hide them.
///
/// Use them where the feature is, e.g. `TipView(SerenaTips.InsightsTip())` or
/// `.popoverTip(SerenaTips.NightButtonTip())`.
enum SerenaTips {
    /// Sleep tab: tap a day in the strip, or swipe across the score, to move between nights.
    struct DayStripTip: Tip {
        var title: Text { Text("Blättere durch deine Nächte") }
        var message: Text? {
            Text("Tippe oben in der Tagesleiste auf einen Tag oder wische über deinen Schlafwert nach links oder rechts, um eine frühere oder spätere Nacht zu sehen.")
        }
        var image: Image? { Image(systemName: "hand.draw") }
    }

    /// The night bar at the bottom: "Ins Bett" starts the night, a tap next to the button opens the alarm
    /// (what `NightAccessory` does today).
    struct NightButtonTip: Tip {
        var title: Text { Text("Ins Bett, wenn das Licht ausgeht") }
        var message: Text? {
            Text("Tippe auf „Ins Bett“, wenn du das Licht ausmachst – so misst Serena, wie lange du zum Einschlafen brauchst. Tippst du neben die Taste, siehst und stellst du deinen Wecker.")
        }
        var image: Image? { Image(systemName: "hand.tap") }
    }

    /// Insights ("Erkenntnisse"): a factor unlocks once there are enough nights with and without it.
    struct InsightsTip: Tip {
        var title: Text { Text("Erkenntnisse brauchen beides") }
        var message: Text? {
            let nights = InsightContext(clock: .current).minimumNights
            return Text("Ein Einfluss zeigt sich, sobald es mindestens \(nights) Nächte mit und \(nights) Nächte ohne ihn gibt. Markiere deine Nächte beim Check-in, dann wird das Bild klarer.")
        }
        var image: Image? { Image(systemName: "chart.bar.xaxis") }
    }

    /// Alarms: the watch rings first, the iPhone is the backup.
    struct WatchAlarmTip: Tip {
        var title: Text { Text("Der Wecker klingelt zuerst an der Uhr") }
        var message: Text? {
            Text("Serena weckt dich sanft am Handgelenk. Das iPhone klingelt nur als Reserve, wenn du den Wecker an der Uhr nicht stoppst. Wo der Wecker klingelt, stellst du in den Einstellungen unter „Wecken“ ein.")
        }
        var image: Image? { Image(systemName: "applewatch") }
    }
}
