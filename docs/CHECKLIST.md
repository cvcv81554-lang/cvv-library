# CHECKLIST: feature status

Status key:

| Mark | Meaning |
|---|---|
| 🟩 | Logic unit-tested (CVVCore `swift test`) |
| 🟦 | Implemented and compiles in the iPhone build |
| 🟪 | Covered by a simulator UI test |
| ✅ | Verified on a real iPhone |
| ⬜ | Not done |
| ⛔ | Blocked / not possible |

> Nothing is marked ✅: no physical iPhone has run the app yet. "Compiles" ≠ "works on a device".

## Foundation
| Item | Status |
|---|---|
| Native iOS project (XcodeGen), Swift 5, iOS 17+, iPhone only | 🟦 |
| Design system: dark, gold/copper, burgundy; IBM Plex Sans Arabic; RTL/LTR switch | 🟦 |
| 6-section navigation + global search + Quick Add + Settings | 🟦 🟪 |
| Local SQLite store (items, events, kv), unknown-field preservation, rollback point | 🟩 |

## Library and tracking
| Item | Status |
|---|---|
| Unified library: all / movies / TV / games, grid + list, sort, filters, tags, favorites, hidden | 🟩 logic · 🟦 UI |
| Multi-select + batch edit (status per category, tags, favorite, hidden, add to list, delete) | 🟩 · 🟦 |
| Duplicate detection (IDs → title+year; remakes kept apart) + merge without loss | 🟩 · 🟦 |
| Manual item creation (offline) | 🟦 🟪 |
| Movies: statuses, multiple dated viewings with notes/mood/company/favorite moment, rewatch count | 🟩 · 🟦 🟪 |
| TV: Show→Season→Episode, next episode (never skips), last watched, remaining, % per season/show | 🟩 · 🟦 |
| TV: mark season/show with preview + confirmation; episode/season/show ratings; favorite episodes; per-episode history | 🟩 · 🟦 |
| TV: upcoming episode calendar (Home + notifications + widget) | 🟩 · 🟦 |
| Games: statuses, platform, dates, sessions + manual total, completion %, main/side, DLC, difficulty, NG+, replays | 🟩 · 🟦 |
| Games: achievements/trophies (manual; platinum; %); no PS/Xbox sync — none officially available | 🟦 · ⛔ automatic sync |
| Smart backlog (rating, interest, age, time, length, genre, difficulty, mood) with breakdown | 🟩 · 🟦 |
| Ratings 0–10 in halves, criteria per category, editable weights, history, recalculation shown separately | 🟩 · 🟦 |
| Custom lists: mixed media, manual order, notes, tags, duplicate prevention, smart rules (natural language) | 🟩 · 🟦 |

## Search, sources
| Item | Status |
|---|---|
| Unified search: titles (all languages, aliases), people, companies, genres, themes, franchise, lists | 🟩 · 🟦 |
| Natural-language search → removable filter chips (Arabic + English) | 🟩 · 🟦 🟪 |
| TMDB (movies/TV) incl. Arabic title, seasons, recommendations, trending, upcoming | 🟩 parsing · ⬜ live (no key in CI) |
| TVmaze (TV) | 🟩 parsing · 🟩 live check in CI |
| IGDB (games) incl. token flow, time to beat, similar games | 🟩 parsing · ⬜ live |
| RAWG (games) | 🟩 parsing · ⬜ live |
| Wikidata (Arabic titles/aliases) | 🟩 · 🟩 live check in CI |
| Merge rules: ID-first, fill gaps, user edits kept, seasons never dropped; inspect & re-match | 🟩 · 🟦 |
| Keys in Keychain only, test connection, enable/disable per source | 🟦 |

## Intelligence (all on-device)
| Item | Status |
|---|---|
| Taste DNA (12 dimensions, strength/evidence/confidence/trend) | 🟩 · 🟦 |
| Cross-media matches (specific shared traits required) | 🟩 · 🟦 |
| Why you like this / predicted rating with reasons, mismatches, similar items | 🟩 · 🟦 |
| Taste archetypes (dismissable) | 🟩 · 🟦 |
| Preference shift detector + drift forecast (labelled as prediction) | 🟩 · 🟦 |
| Hidden patterns + anomaly detector (with evidence) | 🟩 · 🟦 |
| What-if simulator + recommendation simulator (profile untouched) | 🟩 · 🟦 |
| Active learning questions (skippable) | 🟩 · 🟦 |
| Prediction feedback loop, accuracy per category | 🟩 · 🟦 |
| Preference memory (evidence, dates, confirm/reject/delete) | 🟩 · 🟦 |
| Recommendation portfolio + feedback (more/less like, not interested, hide, rate) | 🟩 · 🟦 |
| Personal AI analyst (facts vs inferences, local data only) | 🟩 · 🟦 |
| Today's Pick (time, mood, unfinished, no repeats within 3 days) with "why" | 🟩 · 🟦 |
| Discover sections (recommended per category, similar to favorites, hidden gems, outside comfort zone, new/upcoming, forgotten backlog, random, revisit) | 🟦 (needs source keys for candidates) |
| Optional Apple on-device language model for free-form questions | ⬜ (rule-based analyst only) |

## Journal, statistics, goals
| Item | Status |
|---|---|
| Journal: diary, calendar heatmap, streaks, weekly/monthly/yearly summaries, manual correction | 🟩 · 🟦 🟪 |
| Goals (week/month/year; 6 metrics) | 🟩 · 🟦 |
| Statistics per category + unified + charts + taste evolution + year comparison | 🟩 · 🟦 |

## Platform
| Item | Status |
|---|---|
| Local notifications (episodes, releases, continue, backlog, goals, streak), opt-in, capped | 🟦 |
| 5 widgets (Today's Pick, Continue, Upcoming, Goal, Recent), private mode | 🟦 |
| Backup: plain JSON + AES-256-GCM, preview, conflicts, merge, rollback, verification report | 🟩 · 🟦 |
| Privacy: Face ID / device auth, app passcode (PBKDF2 in Keychain, lockout), private mode, artwork hiding, app-switcher cover | 🟦 |
| Settings: all sections incl. reset learning separately from the library | 🟦 |

## Not done yet (honest list)
- Import from Letterboxd / Serializd / Backloggd / Steam exports.
- "Skipped" episode state.
- Image upload for custom posters/list artwork (URL only for now).
- Apple Foundation Models fallback for free-form analyst questions.
- Signed builds / TestFlight (needs a paid Apple Developer account).
- Large-library performance test (10k+ items) on a device.
