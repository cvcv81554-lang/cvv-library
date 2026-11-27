# Competitive research: Lootd, Serializd, Letterboxd

Phase 1 of the master prompt. This document records what each app does, what cvv Library adopts, what it improves, and how each idea fits the unified app.

## Method and limits

Only legitimate public sources were used: the App Store listings (descriptions, version notes and user reviews), official websites and help pages. Nothing was decompiled, scraped or copied (no code, artwork or branding).

| Source | Result |
|---|---|
| Lootd App Store page | Read |
| lootd.app (site and about page) | **Not readable**: the site returned HTTP 402 to automated requests |
| Lootd Google Play page | Returned almost no content |
| Serializd App Store page | Read |
| serializd.com | **Not readable**: HTTP 403 |
| Letterboxd App Store page, Pro page | Read |
| Letterboxd FAQ | Partly read |

There was no hands-on use of the three apps, because no device or account was available to me. Some details therefore come from release notes and user reviews and are marked as such. **Things to verify by hand** are listed at the end.

## 1. Lootd (video games)

What the public sources show:

- **The idea:** a "social diary for gamers". You log what you play, rate it, review it and share.
- **Library and lists:** search games, save favorites, and create and share game lists.
- **Profile:** a "top 4" showcase of favorite games.
- **Import:** from Steam, and from Backloggd (added in v1.0.8).
- **Quick categorizing:** press a poster to categorize it. A reviewer notes this works on one page only.
- **Custom posters:** a reviewer says you can change a game's poster.
- **Paid tier:** "Lootd Plus" ($2.99 and $22.99). A reviewer says it is cosmetic and that the useful features are free.
- **Weaknesses from reviews:**
  - Statuses are good but limited.
  - Import is unclear: what happens to imported games isn't explained.
  - Quick actions don't work everywhere.
  - Games can be rated before release.
  - Features that were free in beta were moved behind payment.

Not documented publicly: the logging flow, the rating scale, statistics, playtime handling.

## 2. Serializd (TV)

- **Tracking:**
  - A log of shows watched, watching and want-to-watch, plus an **episode tracker**.
  - A **Continue Watching** page that handles rewatches.
  - Notifications for upcoming episodes.
- **Granular ratings:** rate and review individual **episodes, seasons and whole shows**.
- **Quick logging:** **hold a poster anywhere** to log.
- **Discovery:** trending, highly rated, most anticipated, and badges.
- **Stats:**
  - A "TV graph": total watch time, completed shows, genre breakdown.
  - A stats breakdown with a **"fix stats"** option.
  - A yearly recap ("Serializd Rewatch").
- **Other:** widgets, notes, liked content, custom posters, profile favorites.
- **Weaknesses from reviews:**
  - Only the latest log of an episode is visible, not the **full rewatch history**.
  - Stats sometimes undercount. One reviewer marked 10 of 12 episodes and the stats showed 7.
  - The year-end ranking weighted minutes over episodes.
  - Users want to **mark episodes and seasons as skipped**.
  - Lesser-known shows have **duplicates**.
  - Crashes and slow page loads.
  - No private account or private lists.

## 3. Letterboxd (movies)

- **Diary:**
  - Each log has a "watched on" date, an **"I've watched this before"** flag (rewatch), a rating, a like, a review, tags, a spoiler flag and drafts.
  - Logging a film removes it from the Watchlist automatically.
- **Ratings:**
  - **Half stars, ½ to 5** (equivalent to 1–10 in half points).
  - Lists can be sorted by rating, which is useful for year-end lists.
- **Lists:** unlimited lists, ranked or unranked. Pro adds cloning lists. There are official and crew lists.
- **Watchlist:** a dedicated "want to see" list.
- **Favorites:** a top-4 on the profile.
- **Stats (Pro):**
  - Per diary year and all time, or for any list.
  - Highest-rated decades; most watched and highest-rated actors and directors.
  - Genre, language and country breakdowns, milestones and annual summaries.
- **Privacy:** each entry can be public, close friends or private. Private ratings don't count towards stats.
- **Discovery:** popular, highly rated, most anticipated, an official Top 250, and filtering by streaming service.
- **Weaknesses from reviews:**
  - Intrusive ads, including full-screen pop-ups while you type.
  - Crashes after logging.
  - The best stats are paywalled.

## Feature matrix

✅ = has it, ◐ = partial or undocumented, — = no.

| Feature | Lootd | Serializd | Letterboxd | **cvv Library** |
|---|---|---|---|---|
| Unified movies + TV + games library | — | — | — | ✅ |
| Diary with dated entries | ◐ | ✅ | ✅ | ✅ (one journal for all three) |
| Full rewatch/replay history | — | ◐ (latest only) | ✅ | ✅ (every viewing kept with its own date and notes) |
| Episode tracking + next episode | — | ✅ | — | ✅ (never skips a gap; specials excluded) |
| Episode / season / show ratings | — | ✅ | — | ✅ |
| Mark season or show with a preview | — | ◐ | — | ✅ (shows exactly which episodes are added) |
| Half-point ratings | ? | ? | ✅ (½–5) | ✅ (0–10 in halves) |
| Multi-criteria weighted ratings | — | — | — | ✅ (editable; history never rewritten) |
| Game statuses (backlog, 100%, replaying…) | ◐ | — | — | ✅ |
| Playtime sessions + total | — | — | — | ✅ |
| Achievements and trophies (manual) | — | — | — | ✅ |
| Smart backlog priority | — | — | — | ✅ (with a score breakdown) |
| Custom lists, mixed media | ✅ (games) | ✅ (TV) | ✅ (films) | ✅ (mixed, ordered, smart rules) |
| Quick log from any poster | ◐ (one page) | ✅ | ✅ | ✅ (context menu on every poster) |
| Stats | — | ✅ | 💲 Pro | ✅ (free, from stored records only) |
| Year-over-year comparison | — | ◐ | ◐ | ✅ |
| Activity heatmap and streaks | — | ◐ | — | ✅ |
| Goals | — | — | ◐ (challenges) | ✅ |
| Recommendations with reasons | — | ◐ | — | ✅ (every one explained) |
| Cross-media recommendations | — | — | — | ✅ |
| Personal AI analyst | — | — | — | ✅ (local) |
| Upcoming episode / release reminders | — | ✅ | ◐ | ✅ (local notifications) |
| Widgets | — | ✅ | ◐ | ✅ (5 widgets, private mode) |
| Private by default, no account | — | — | — | ✅ |
| Duplicate detection and merge | — | ✗ (reported issue) | ◐ | ✅ |
| Import / export / encrypted backup | ◐ (Steam/Backloggd import) | — | ◐ (CSV) | ✅ (JSON + AES-GCM, preview, rollback) |
| Social feed / following | ✅ | ✅ | ✅ | — (out of scope: local-first, no backend) |

## Adopt, improve, avoid

| Idea | From | Decision | Where it is in cvv Library |
|---|---|---|---|
| Dated diary entries with rewatch flag | Letterboxd | **Adopt and improve**: every viewing kept, each with its own notes, mood, company and favorite moment | `ActivityEvent`, Journal, Movie tracking |
| Watchlist that empties when you log a film | Letterboxd | **Adopt**: logging sets the status to Watched or Rewatched | `MovieTracker.logViewing` |
| Half-star ratings | Letterboxd | **Adopt** as 0–10 in half points, with optional criteria | `RatingEngine` |
| Top-4 favorites on a profile | Lootd, Letterboxd | **Adapt**: Personal Favorites shelf plus a favorite flag. No public profile | Home |
| Episode / season / show ratings | Serializd | **Adopt**: the show average from episodes is shown as a suggestion only and never overwrites your show rating | TV tracking |
| Hold a poster to log | Serializd, Lootd | **Adopt everywhere**, avoiding Lootd's one-page limitation | `ItemQuickActions` context menu |
| Only the latest rewatch is visible | Serializd (weakness) | **Avoid**: an episode's full watch history is shown | `EpisodeSheet` |
| "Fix stats" because counts drift | Serializd (weakness) | **Avoid by design**: stats are always recomputed from events, and wrong entries are corrected in the Journal | `StatsEngine`, `EventRow` |
| Mark seasons as skipped | Serializd (request) | **Partly**: "next episode" never skips a gap. Explicit "skipped" is a follow-up item | `TVTracker` |
| Rating games before release | Lootd (weakness) | **Avoid**: unreleased games are deprioritized in Today's Pick and the backlog. Rating is still the user's choice | `TodayPicker`, `BacklogPlanner` |
| Paywalled stats | Letterboxd | **Avoid**: everything is free and local | — |
| Ads and pop-ups | Letterboxd (weakness) | **Avoid**: no ads, no tracking | — |
| Duplicate shows | Serializd (weakness) | **Avoid**: ID-first matching, remakes kept apart, merge without loss | `Duplicates`, `MetadataMerge` |
| Import from other services | Lootd | **Follow-up**: import of Letterboxd/Serializd/Backloggd CSV exports isn't built yet | — |
| Social following and feeds | all three | **Out of scope**: it needs a backend, and the prompt requires local-first with no backend | — |

## Version 2 research: profiles, simplicity, ratings (2026-11-27)

Done for the redesign request «واب تو». The same limits apply as before: public pages only, no hands-on use.

### Profiles

| Feature | Letterboxd | Serializd | Lootd | cvv Library v2 |
|---|---|---|---|---|
| Showcase of favorites | Top 4 films | Favorite shows (reviewers ask for more slots) | Top 4 games | **Top 4 per category** (movies, shows, games), in your chosen order |
| Avatar / bio | ✅ | ✅ (custom posters) | ✅ | ✅ Avatar, **cover image**, name, local username, bio |
| Diary, reviews, lists on profile | ✅ | ✅ | ✅ | ✅ Diary, Reviews, Lists, Statistics, Year in review, Taste. **Each section can be shown or hidden** |
| Stats | 💲 Pro | ✅ (TV graph, most-watched people, active days) | — | ✅ Free, from stored records only |
| Year in review | "Wrapped" in January, via Pro stats | Yearly recap; reviewers say it's incomplete and weighted by minutes | — | ✅ **Any year, any time.** Counts only dated records, and says so |
| Privacy | Public with per-entry privacy | Public | Public by default (per its privacy policy) | **Private and local by default**, with no account |

### Simplicity and ratings: what changed

- **Navigation:** 6 sections became **5 tabs** (Home · Library · Search · Activity · Profile).
  - Discover was **removed**.
  - Statistics, Year in review and Taste moved into the Profile.
- **Ratings:** the 0–10 slider with criteria on show became **5 stars with half steps, set with one tap or drag** on the item page.
  - Tapping the same star again clears the rating.
  - Criteria are optional and hidden behind ⋯ › "Detailed rating", and never change the overall rating.
  - This follows Letterboxd's ½-star model.
- **Kept separate on the item page:** rating, favorite (heart), status, review and private notes.
- **No unsolicited recommendations:**
  - No Discover feed, no "Today's Pick", and no recommendation widget.
  - The analyst answers only when asked, and only from your own library.

### Libraries considered

| Library | Licence | Decision |
|---|---|---|
| [Kingfisher](https://cocoapods.org/pods/kingfisher) | MIT; active (8.11, July 2026) | Not added. The app's own disk + memory cache (`ImageCache`, about 60 lines) already covers the needs, without a dependency |
| [Nuke](https://github.com/kean/Nuke) | Licence not confirmed in this search | Same as Kingfisher |

So no third-party dependencies were added. Apple frameworks used: SwiftUI, Charts, WidgetKit, PhotosUI, CryptoKit, LocalAuthentication, UserNotifications.

### Extra sources for v2

- [Serializd App Store page](https://apps.apple.com/app/id1581244120) (profile favorites, stats, reviewer requests)
- [Product Hunt reviews of Serializd](https://www.producthunt.com/products/serializd/reviews)
- [SIMKL vs Serializd](https://docs.simkl.org/how-to-use-simkl/faq/frequently-asked-questions/simkl-alternatives/simkl-vs-serializd) (yearly review covers only part of consumption)
- [Letterboxd "Wrapped" 2025, a user post](https://cmrosens.com/2025/12/12/letterboxd-wrapped-2025/)
- [Lootd privacy policy](https://www.lootd.app/privacy) (public by default; only the search result was available, the page itself refused automated reading)
- Title checks for the import:
  - [Ice Cream Man (2026)](https://www.comingsoon.net/movies/news/2114523-eli-roth-ice-cream-man-movie-poster-release-date)
  - [Batman: Knightfall Part 1](https://www.bubbleblabber.com/2026/07/dcs-rated-r-animated-epic-batman-knightfall-part-1-sets-late-summer-digital-and-blu-ray-release/)
  - [Backrooms](https://www.fangoria.com/a24-backrooms-release-date/)
  - [Coyote vs. Acme](https://www.slashfilm.com/1922861/coyote-vs-acme-release-date)
  - [Resident Evil (2026)](https://www.fangoria.com/resident-evil-release-date/)
  - [عكس سير](https://www.al-madina.com/ampArticle/998753)
  - [مسألة حياة أو موت](https://asharq.com/art/187141/)
  - [الست](https://www.egypttelegraph.com/article/244751/)
  - [جرس إنذار (Netflix)](https://about.netflix.com/ar/news/from-the-ashes-a-saudi-film-inspired-by-real-events-of-a-heart-wrenching)
  - [أحلام العصر](https://aboutmsr.com/فيلم-أحلام-العصر-السعودي-مغامرة-لاعب-ك/)
  - [سفاح الجيزة](https://gate.ahram.org.eg/News/4507363.aspx)
  - [زومبي (على جنبي)](https://thetvdb.com/movies/zomby-aal-jnby)
  - [جحيم العابرين / Traveler's Hell](https://bingebase.com/movies/traveler-s-hell-2026)

## Things to verify by hand

These couldn't be confirmed from public pages and need someone with the apps installed:

- Lootd:
  - its rating scale;
  - its exact logging flow;
  - whether it tracks playtime.
- Serializd:
  - its rating scale;
  - how rewatches appear in "Continue Watching".
- Letterboxd: the exact contents of its CSV export, needed for a future importer.
