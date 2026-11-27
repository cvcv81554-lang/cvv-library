# CHECKLIST: feature status (v2 redesign)

Status key:

| Mark | Meaning |
|---|---|
| 🟩 | Logic unit-tested (CVVCore `swift test`) |
| 🟦 | Built in the iPhone app |
| 🟪 | Covered by a simulator UI test |
| ✅ | Verified on a real iPhone |
| ⬜ | Not done |
| ⛔ | Not possible |

> Nothing is ✅: no physical iPhone has run the app yet.

## 1. Explicitly requested («واب تو»)

### Audit, design and navigation
| Item | Status |
|---|---|
| Audit of v1 (see "Audit" below) | done |
| Backup before migration: automatic JSON in Files › Backups plus a database rollback point on first v2 launch | 🟦 |
| New design system: near-black, one violet accent, gold for stars only, one typeface, 4-pt spacing, fewer cards | 🟦 |
| Arabic RTL first-class, with English | 🟦 🟪 |
| 5 tabs: Home · Library · Search · Activity · Profile | 🟦 🟪 |
| Discover removed: no feeds, no Today's Pick, no recommendation widget, no automatic suggestions | 🟦 🟪 |

### Ratings
| Item | Status |
|---|---|
| 5 stars with half steps: one tap or drag; tapping the same star clears it | 🟩 🟦 🟪 |
| Rating, favorite, status, review and notes kept separate | 🟩 🟦 🟪 |
| Optional detailed criteria that never change the overall rating | 🟩 🟦 |
| Old 0–10 ratings migrate automatically (stars = rating ÷ 2) | 🟩 |

### Profile and library
| Item | Status |
|---|---|
| Profile: avatar, cover, name, username, bio, top 4 per category, favorite genres | 🟦 🟪 |
| Profile: recent activity, diary, reviews, lists, stats, year in review, taste | 🟦 🟪 |
| Profile: each section can be shown or hidden | 🟦 |
| Profile kept local, and included in backups | 🟩 |
| Unified library: category picker, status groups, filters (genre, year, minimum stars, favorite, finished) | 🟩 🟦 |
| **Personal order** by default; other sorts are temporary and never change the stored order | 🟩 🟦 |
| Detail page: poster, title, original title, year, genres, overview, stars, review, favorite, notes, lists, status, tracking | 🟦 🟪 |

### Tracking
| Item | Status |
|---|---|
| Movies: diary of dated viewings and rewatches | 🟩 🟦 🟪 |
| TV: seasons and episodes, progress, next episode, completion | 🟩 🟦 |
| Games: backlog/playing/completed statuses, playtime the user provides, achievements | 🟩 🟦 |
| Activity: diary by month, heatmap, streaks, goals | 🟩 🟦 🟪 |
| Statistics and year in review, from stored dated records only | 🟩 🟦 |

### Search
| Item | Status |
|---|---|
| Search across titles (any language, the title as you typed it), people, lists, reviews and notes | 🟩 🟦 🟪 |
| Natural-language filters shown as removable chips | 🟩 🟦 🟪 |

### AI (on-device; never recommends new content)
| Item | Status |
|---|---|
| Taste profile, likes and dislikes, dimensions | 🟩 🟦 |
| Patterns, taste change, unusual ratings | 🟩 🟦 |
| Similarities between favorites | 🟦 |
| Rating analysis in plain language | 🟦 |
| Analyst (facts vs inferences) | 🟩 🟦 |

### Import of your 170 movies and 57 shows (mandatory)
| Item | Status |
|---|---|
| Ordered list import: stable IDs, idempotent, rollback point, no overwriting | 🟩 🟦 |
| Order kept exactly (`position`); your typed title kept (`importTitle`) | 🟩 |
| Movies → Watched; shows → Completed, only when released by the import date | 🟩 |
| Review queue for ambiguous, unreleased and reclassified entries, with a full report | 🟩 🟦 |
| Linking to TMDB/TVmaze afterwards: only one clear match is accepted; order, status and typed title untouched | 🟩 matching · 🟦 · ⬜ live (no key in CI) |
| Running the import on a real device with your file | ⬜ (needs your trial) |

### Backup and restore
| Item | Status |
|---|---|
| Restore keeps custom order, ratings, reviews, lists, profile, import queue and report | 🟩 |

## 2. Ideas from research
- **Top-4 favorites per category:** Letterboxd and Lootd have top 4; here it's done for all three categories.
- **Quick log from a long-press on any poster:** the idea comes from Serializd and Lootd; here it works on every screen.
- **Full rewatch history:** a gap reviewers point out in Serializd.
- **Year in review any time:** not paywalled, and honest about what it counts.

## 3. My own improvements
- **Typographic placeholder covers:** imported titles without artwork show their name instead of an empty box.
- **"Temporary sort" hint:** the library shows a hint when you're not viewing your own order.
- **Pre-upgrade backup:** the file is visible in the Files app.

## Remaining / not done
| Item | Why |
|---|---|
| Import from Letterboxd, Serializd or Backloggd exports | Not built yet |
| Live TMDB / IGDB / RAWG tests | Need your keys |
| Release dates of 2026 titles | Taken from announced schedules; linking to TMDB re-checks them and removes "watched" if a title turns out to be unreleased |
| Testing on a real iPhone | Needs your trial |

## Audit of v1 (why it felt complicated)
- **Navigation:** 6 sections, including a Discover feed you didn't want. Statistics and AI were top-level tabs with many sub-tabs.
- **Ratings:**
  - The rating was a 0–10 slider, while stars were drawn on a 5-scale, which was confusing.
  - Criteria were shown upfront.
  - If you rated only criteria, they set the overall rating, so the concepts were mixed.
- **Screen density:** the home screen had about 16 shelves plus recommendations, and there were cards everywhere.
- **Personal order:** there was no personal order, and no way to import a list.
