# cvv Library

A native iPhone app (Swift + SwiftUI) that keeps your **movies, TV shows and video games** in one personal library.

- **Tracking:** episode tracking, game playtime, a journal and statistics.
- **Intelligence:** taste analysis, predictions, cross-media recommendations and a personal analyst, all running **on your device**.
- **Language:** Arabic first (right to left), with English.
- **Local-first:** no account, no server and no analytics.

## Layout

| Path | What |
|---|---|
| `Packages/CVVCore` | All the logic, with no UI, tested with `swift test` (see the table below) |
| `App/` | The SwiftUI app: 5 tabs (Home, Library, Search, Activity, Profile). Statistics, Year in review and Taste (on-device AI) live in the Profile. There is no Discover section |
| `Widget/` | 4 WidgetKit widgets: Continue, Upcoming, Goal, Recent. They respect private mode |
| `UITests/` | XCUITest flows: add an item, log a viewing, see it in the Journal; RTL layout; natural-language search |
| `project.yml` | The XcodeGen spec. The Xcode project is generated in CI |
| `docs/` | `RESEARCH.md` (competitive analysis), `CHECKLIST.md` (status of every feature), `DATA_SOURCES.md` |

What `Packages/CVVCore` contains:

| Area | Files |
|---|---|
| Models | `Models.swift` |
| SQLite storage | `Store.swift` |
| Tracking | `Tracking.swift` |
| Ratings | `Tracking.swift` (`RatingEngine`) |
| Search and natural-language filters | `Search.swift` |
| Sources (TMDB, TVmaze, IGDB, RAWG, Wikidata) | `Sources.swift` |
| Intelligence | `Taste.swift`, `Insights.swift`, `Recommend.swift`, `Analyst.swift` |
| Stats and journal | `Stats.swift` |
| Backups | `Backup.swift` |
| Library service | `Library.swift` |

## Build

There's no Mac here, so everything builds on **GitHub Actions** macOS runners (`.github/workflows/build.yml`):

1. `core`: the CVVCore unit tests, plus live checks of the two key-free sources (TVmaze, Wikidata).
2. `ios`: XcodeGen generates the project, `xcodebuild` builds it for `iphoneos` without signing, and the result is packaged as `cvv-Library.ipa`.
3. `uitests`: the XCUITests on an iPhone simulator.
4. `release`: uploads the IPA to the fixed **`latest`** release.

## Installing on an iPhone

The IPA is **unsigned**, because there is no Apple Developer account in CI. iOS only installs apps signed for your device.

### Option 1: AltStore or Sideloadly (free)

1. Install AltStore or Sideloadly on a computer.
2. Download `cvv-Library.ipa` from the `latest` release.
3. Sideload it with your Apple ID. They re-sign the app for your device.

With a free Apple ID:

- the app must be **refreshed every 7 days**;
- you can have at most 3 sideloaded apps.

AltStore keeps the app-group entitlement that the widget needs.

### Option 2: a paid Apple Developer account ($99 a year)

You can sign for a year, or ship through TestFlight. That would need signing certificates stored as GitHub secrets. This **isn't set up**, and no credentials are in this repository.

> The CI proves the app **compiles** and its tests pass. It does **not** prove it runs on a physical iPhone; that needs your trial.

## Importing your own list

Your ordered list is a JSON file (`cvv-seed`) that stays **outside this public repository**.

1. Copy the file to the iPhone (Files, AirDrop…).
2. Open Home › «استيراد قائمتي» / Import my list and pick the file.

The import keeps your exact order and never invents ratings or dates. It is safe to run twice, and can be rolled back. Ambiguous or unreleased titles wait in a review queue.

## Data sources (optional)

Add keys in **Settings › Sources**. They are stored in the Keychain only and never backed up.

| Source | Key needed? |
|---|---|
| TMDB (movies and TV) | Free key |
| IGDB (games) | Free Twitch Client ID + Secret |
| RAWG (games) | Free key |
| TVmaze (TV) | None |
| Wikidata (Arabic titles) | None |

Without keys you can still:

- add items by hand;
- search TV on TVmaze;
- use every tracking, journal, stats and intelligence feature on your own data.

See `docs/DATA_SOURCES.md`.

## Privacy

- **Storage:** data lives in the app's own SQLite file on the device.
- **Locking:** an optional Face ID or device passcode, or an app passcode (stored as a PBKDF2 hash in the Keychain).
- **Private mode:** hides titles and artwork in the app, the widgets and notifications.
- **Backups:**
  - plain JSON, or AES-256-GCM encrypted with PBKDF2-SHA256 (210k rounds);
  - an import preview, conflict report, merge that never deletes, automatic rollback point and verification report.
- **No external AI service:** the intelligence engine is local.

The font is IBM Plex Sans Arabic, under the SIL Open Font License (`App/Fonts/OFL.txt`).
