# Serena – setup

The account steps for this app, from the Binisoft handbook's
[SETUP_CHECKLIST.md](https://github.com/Binisoft-at/binisoft-handbook/blob/main/SETUP_CHECKLIST.md)
with Serena's values. Claude turns it into a numbered claude.ai checklist and ticks steps off.

| | |
|---|---|
| App Store name | **Serena - Your Sleep Buddy** |
| Home-screen name | Serena |
| GitHub repo | `Binisoft-at/serena` (private) |
| Bundle ID (iOS + macOS) = SKU | `at.binisoft.serena` |
| Watch app | `at.binisoft.serena.watchkitapp` (ships inside the iOS app) |
| Widgets | `at.binisoft.serena.widgets` |
| Own iCloud container | `iCloud.at.binisoft.serena` |
| Shared iCloud container / App Group | `iCloud.at.binisoft.shared` / `group.at.binisoft.shared` (exist – only tick them) |
| Shared keychain group | `$(AppIdentifierPrefix)at.binisoft.shared` (no portal step) |
| TestFlight group | `Binisoft Team`, automatic distribution |

All identifiers are defined in [`Config/Base.xcconfig`](../Config/Base.xcconfig).

## Steps (short form)

1. **GitHub** – private repo `Binisoft-at/serena`, attached to the session.
2. **Portal** – iCloud container `iCloud.at.binisoft.serena`; App IDs `at.binisoft.serena`
   (App Groups, iCloud with CloudKit, Push Notifications, HealthKit with background delivery;
   groups/containers configured), `at.binisoft.serena.watchkitapp` (the same, HealthKit included: the watch
   reads its own sleep), `at.binisoft.serena.widgets` (App Groups). See *Apple Health on both App IDs* below.
3. **App Store Connect** – New App (iOS + macOS) "Serena - Your Sleep Buddy", bundle ID and SKU
   `at.binisoft.serena`; TestFlight → Internal Testing → `Binisoft Team`, automatic distribution.
4. **Repository secrets** – `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`,
   `CLOUDKIT_MANAGEMENT_TOKEN`.
5. **CloudKit** – Actions → CloudKit schema → Run workflow; then CloudKit Console →
   `iCloud.at.binisoft.serena` → Development → Deploy Schema Changes → Deploy.
6. **TestFlight** – a commit with `[testflight]` (or Actions → TestFlight → Run workflow).

## Apple Health on both App IDs

Both the iPhone app and the watch app read Apple Health, so both entitlement files have
`com.apple.developer.healthkit` and `com.apple.developer.healthkit.background-delivery`
([`Config/iOS/Serena.entitlements`](../Config/iOS/Serena.entitlements),
[`Config/watchOS/SerenaWatch.entitlements`](../Config/watchOS/SerenaWatch.entitlements)). Serena only reads:
the iPhone its sleep, vitals and day factors; the watch its sleep alone (`sleepAnalysis`).

- **Portal.** The HealthKit capability must be on `at.binisoft.serena` and on
  `at.binisoft.serena.watchkitapp`. CI signs automatically (`-allowProvisioningUpdates`); HealthKit on the iOS
  App ID was never a listed step and its TestFlight runs pass, so automatic signing probably adds it to the watch
  App ID too (an inference, not verified).
- **Check.** The TestFlight run's `scripts/ci/check-entitlements.sh` compares each entitlements file with the
  signed bundle. If `Serena.app/Watch/SerenaWatch.app` lost a HealthKit key, the run stops with "lost
  entitlements"; then tick HealthKit on `at.binisoft.serena.watchkitapp` in the portal and run it again.
- **Purpose strings.** Each target's `Info.plist` has `NSHealthShareUsageDescription` (on the watch: sleep only)
  and `NSHealthUpdateUsageDescription`. Serena never writes to Health, but App Store validation requires the
  update string with the HealthKit entitlement; don't remove it from either file.

**On the watch, once.** The watch asks on the watch. In the morning or the day its home shows
„Schlafwert auf der Uhr“ until the watch has shown the permission form; **Erlauben** shows it on the watch (read
sleep only). If the iPhone's permission already covers the watch app, HealthKit reports nothing left to ask and
the card doesn't show (not verified on a device). HealthKit never says whether reading was denied: a denied read
looks like a night without samples, and the watch then shows „Wird ausgewertet …“ and from 12:00 „Keine Messung“
(„Kein Schlafwert“ on the complication) until the iPhone's value arrives. Demo launches and previews never show the card and never read Health.

**For the score on the face**, on the device:

- Put the „Schlafwert“ complication on the active watch face. watchOS gives background refreshes and HealthKit's
  background deliveries only to apps with a complication on the active face; without one the watch reads when
  Serena is opened.
- The watch saves the night when the system's sleep session ends (the sleep schedule's wake-up, Sleep Focus off,
  or a detected wake). With Serena's smart window up to 30 minutes before the alarm, set the system sleep
  schedule's wake time close to Serena's so the night lands early. Measure it in the first device test.

## After a model change

`cloudkit/schema.ckdb` → CloudKit schema workflow → Deploy Schema Changes to Production → TestFlight.
New fields are optional or have a default; never rename or remove a synced field.

## Local development

```bash
make check                                             # no Mac needed
cp Config/Local.xcconfig.example Config/Local.xcconfig # set DEVELOPMENT_TEAM (Mac, signed runs)
make open
```
