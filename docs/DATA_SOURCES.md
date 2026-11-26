# Data sources

Each source is optional and can be switched off in **Settings › Sources**.

- **Keys:** stored only in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). They are never in the repository, the database or a backup.
- **What is sent:** sources receive only the search text or a title's ID. Ratings, notes and library contents are never sent.
- **User-Agent:** a generic `cvvLibrary/1.0 (iOS; personal library app)`, with no personal details.

## Summary

| Source | Used for | Credentials | Licence / attribution | Rate limit (per docs) | Tested |
|---|---|---|---|---|---|
| TMDB v3 | Movies and TV: search, details, credits, keywords, Arabic title (translations), age rating, trailers, seasons/episodes, recommendations, trending, top rated, upcoming | Free API key **or** v4 read-access token (sent as `Bearer`) | Show "This product uses the TMDB API but is not endorsed or certified by TMDB." (shown on item pages and in About) | ~50 req/s | Parsing: unit-tested with recorded-shape fixtures. **Live: not tested** (no key in CI) |
| TVmaze | TV fallback when there is no TMDB key, and the episode list for TMDB shows that lack one (matched by IMDb ID) | None | CC BY-SA; credit TVmaze | 20 calls / 10 s | Parsing: unit-tested. **Live: tested in CI** (`LiveSourcesTests`, Breaking Bad) |
| IGDB v4 | Games: search, details, genres/themes/modes, platforms, developers/publishers, franchise, similar games, time to beat (`game_time_to_beats`), upcoming, top rated | Twitch Client ID + Secret, with an app access token from `id.twitch.tv/oauth2/token` (cached until expiry) | Credit IGDB | 4 req/s | Parsing + token flow: unit-tested. **Live: not tested** (no credentials in CI) |
| RAWG | Games: an alternative to IGDB, and a complement for average playtime, tags and ESRB rating | Free key | Must link to RAWG (done on item pages and in About) | 20k req/month (free) | Parsing: unit-tested. **Live: not tested** |
| Wikidata | Arabic titles and aliases, found by external ID (IMDb `P345`, IGDB `P5794`) | None | CC0 | Polite use | **Live: tested in CI** |

The CI's live step is `continue-on-error`, so a temporary outage never blocks a build. Its result is visible in the job log.

## Behaviour

- **Caching:**
  - Metadata is stored with the item, so the app works offline.
  - Images are cached on disk (`Caches/images`, SHA-256 names). The cache can be cleared in Settings.
  - Images load automatically only from the official image hosts: `image.tmdb.org`, `static.tvmaze.com`, `images.igdb.com`, `media.rawg.io` and `upload.wikimedia.org`.
- **Failures:**
  - 429 and 5xx responses are retried with backoff (honouring `Retry-After`, up to 3 times).
  - A 404 becomes "not found".
  - Missing credentials fail before any request is made.
  - Errors are shown to the user per source.
- **Provenance:**
  - Every item keeps `ids` (`tmdb`, `tvmaze`, `igdb`, `rawg`, `wikidata`, `imdb`, `tvdb`) and `sources` (which source, which ID, when fetched).
  - This is shown under each item's overview.
- **Merging** (`MetadataMerge`):
  - Matching uses source IDs first, then normalized title plus year (±1 year). Different years further apart count as different works (remakes, editions).
  - Filling only fills empty fields.
  - A refresh replaces old values with fresh **non-empty** values, except fields the user edited by hand (`userEdited`). TV seasons are merged per season, so a source with fewer episodes never drops any.
  - Personal data (`UserData`) is a separate structure that refreshes never touch.
  - The user can inspect the IDs and **re-match** an item to another result (Item › ⋯ › Edit metadata / match).
- **Endpoints:** everything used is listed in `Packages/CVVCore/Sources/CVVCore/Sources.swift`. Only documented endpoints are used, with no scraping.

## Not integrated, and why

- **PlayStation and Xbox achievements and trophies:**
  - Neither offers a public, supported API for third-party apps.
  - Achievements and trophies are therefore tracked **manually** (name, tier, unlock date, platinum, notes), and the app says so on the game screen.
- **Steam:** has a public Web API (owned games, playtime, achievements). It needs the user's Steam API key and a public profile. It is a good candidate for a future import, and isn't built yet.
