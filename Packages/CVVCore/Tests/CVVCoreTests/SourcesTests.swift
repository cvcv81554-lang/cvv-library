import XCTest
@testable import CVVCore

final class SourcesTests: XCTestCase {
    func testTMDBSearchSkipsPeopleAndMapsGenres() async throws {
        let t = MockTransport(); try t.on("/search/multi", fixture: "tmdb_search.json")
        let hits = try await TMDB(key: "abc", transport: t).search("matrix")
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits[0].kind, .movie); XCTAssertEqual(hits[0].genres, ["Action", "Science Fiction"]); XCTAssertEqual(hits[0].year, 1999)
        XCTAssertEqual(hits[1].kind, .tv)
        XCTAssertTrue(t.requests[0].url!.absoluteString.contains("api_key=abc"))
    }

    func testTMDBBearerTokenGoesInHeader() async throws {
        let t = MockTransport(); try t.on("/search/multi", fixture: "tmdb_search.json")
        _ = try await TMDB(key: "eyJhbGciOi.token", transport: t).search("x")
        XCTAssertEqual(t.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer eyJhbGciOi.token")
        XCTAssertFalse(t.requests[0].url!.absoluteString.contains("api_key"))
    }

    func testTMDBMovieDetails() async throws {
        let t = MockTransport(); try t.on("/movie/603", fixture: "tmdb_movie.json")
        let m = try await TMDB(key: "k", transport: t).details(.movie, id: "603", now: date("2024-01-01"))
        XCTAssertEqual(m.title, "The Matrix"); XCTAssertEqual(m.localizedTitle, "المصفوفة"); XCTAssertEqual(m.runtime, 136)
        XCTAssertEqual(m.people(.director), ["Lana Wachowski", "Lilly Wachowski"])
        XCTAssertEqual(m.people(.writer), ["Lana Wachowski"])
        XCTAssertEqual(m.credits.first { $0.role == .cast }?.character, "Neo")
        XCTAssertEqual(m.ageRating, "R"); XCTAssertEqual(m.collection, "The Matrix Collection")
        XCTAssertEqual(m.trailer, "https://www.youtube.com/watch?v=vKQi3bBA1y8")
        XCTAssertEqual(m.ids["imdb"], "tt0133093"); XCTAssertEqual(m.ids["wikidata"], "Q83495")
        XCTAssertNil(m.website, "empty homepage is not stored")
        XCTAssertEqual(m.poster, "https://image.tmdb.org/t/p/w500/m.jpg")
        XCTAssertTrue(m.keywords.contains("dystopia"))
        XCTAssertTrue(Concepts.of(m).contains("scifi"))
        XCTAssertEqual(m.sources.first?.source, "tmdb")
    }

    func testTMDBShowLoadsSeasonsAndEpisodes() async throws {
        let t = MockTransport()
        try t.on("/tv/1396/season/0", fixture: "tmdb_season0.json")
        try t.on("/tv/1396/season/1", fixture: "tmdb_season1.json")
        try t.on("/tv/1396?", fixture: "tmdb_tv.json")
        let m = try await TMDB(key: "k", transport: t).details(.tv, id: "1396")
        XCTAssertEqual(m.localizedTitle, "بريكنج باد"); XCTAssertEqual(m.airStatus, "Ended"); XCTAssertEqual(m.runtime, 47)
        XCTAssertEqual(m.people(.creator), ["Vince Gilligan"]); XCTAssertEqual(m.people(.network), ["AMC"])
        XCTAssertEqual(m.seasons.map(\.number), [0, 1])
        XCTAssertEqual(m.seasons[1].episodes.map(\.title), ["Pilot", "Cat in the Bag..."])
        XCTAssertEqual(m.ageRating, "TV-MA"); XCTAssertEqual(m.ids["tvdb"], "81189")
        // Specials (season 0) are not counted in progress.
        XCTAssertEqual(TVTracker.progress(m, events: [], today: date("2024-01-01")).total, 2)
    }

    func testTVmazeShowDetailsSkipsUnnumberedSpecials() async throws {
        let t = MockTransport(); try t.on("api.tvmaze.com/shows/169", fixture: "tvmaze_show.json")
        let m = try await TVmaze(transport: t).details(id: "169")
        XCTAssertEqual(m.overview, "A teacher & his partner.")
        XCTAssertEqual(m.seasons.map(\.number), [1, 2])
        XCTAssertEqual(m.seasons[0].episodes.count, 2)
        XCTAssertEqual(m.people(.creator), ["Vince Gilligan"])
        XCTAssertEqual(m.ids["imdb"], "tt0903747"); XCTAssertEqual(m.ids["tvmaze"], "169")
        XCTAssertTrue(t.requests[0].url!.absoluteString.contains("embed%5B%5D=episodes"))
        let t2 = MockTransport(); try t2.on("search/shows", fixture: "tvmaze_search.json")
        let hits = try await TVmaze(transport: t2).search("breaking")
        XCTAssertEqual(hits.first?.overview, "Breaking Bad follows a teacher.")
    }

    func testIGDBTokenThenQueryAndTimeToBeat() async throws {
        let t = MockTransport()
        try t.on("id.twitch.tv/oauth2/token", fixture: "twitch_token.json")
        try t.on("/v4/game_time_to_beats", fixture: "igdb_ttb.json")
        try t.on("/v4/games", fixture: "igdb_games.json")
        let igdb = IGDB(clientID: "cid", secret: "sec", transport: t)
        let m = try await igdb.details(id: "1942")
        XCTAssertEqual(m.title, "The Witcher 3: Wild Hunt")
        XCTAssertEqual(m.people(.developer), ["CD Projekt RED"]); XCTAssertEqual(m.people(.publisher), ["CD Projekt"])
        XCTAssertEqual(m.franchise, "The Witcher"); XCTAssertEqual(m.releaseDate?.prefix(4), "2015")
        XCTAssertEqual(m.timeToBeatHours, 51.5)
        XCTAssertEqual(m.externalScore, 9.3)
        XCTAssertTrue(Concepts.of(m).contains("openworld")); XCTAssertTrue(Concepts.of(m).contains("fantasy"))
        let gamesReq = t.requests.first { $0.url!.absoluteString.hasSuffix("/v4/games") }!
        XCTAssertEqual(gamesReq.value(forHTTPHeaderField: "Client-ID"), "cid")
        XCTAssertEqual(gamesReq.value(forHTTPHeaderField: "Authorization"), "Bearer tok123")
        XCTAssertTrue(String(decoding: gamesReq.httpBody ?? Data(), as: UTF8.self).contains("where id = 1942"))
        // The token is cached: a second call doesn't fetch a new one.
        _ = try await igdb.search("witcher")
        XCTAssertEqual(t.requests.filter { $0.url!.host == "id.twitch.tv" }.count, 1)
    }

    func testMissingCredentialsFailBeforeAnyRequest() async {
        let t = MockTransport()
        do { _ = try await TMDB(key: " ", transport: t).search("x"); XCTFail() } catch { XCTAssertEqual(error as? SourceError, .missingCredentials("TMDB")) }
        do { _ = try await IGDB(clientID: "", secret: "", transport: t).search("x"); XCTFail() } catch { XCTAssertEqual(error as? SourceError, .missingCredentials("IGDB")) }
        XCTAssertTrue(t.requests.isEmpty)
    }

    func testRAWGDetails() async throws {
        let t = MockTransport(); try t.on("/api/games/3328", fixture: "rawg_game.json")
        let m = try await RAWG(key: "k", transport: t).details(id: "3328")
        XCTAssertEqual(m.keywords, ["Open World"], "non-English tags are skipped")
        XCTAssertEqual(m.externalScore, 9.3); XCTAssertEqual(m.timeToBeatHours, 46); XCTAssertEqual(m.ageRating, "Mature")
        XCTAssertEqual(m.platforms, ["PC", "PlayStation 4"])
    }

    func testWikidataAddsArabicTitleByIMDbID() async throws {
        let t = MockTransport()
        try t.on("list=search", fixture: "wikidata_search.json")
        try t.on("wbgetentities", fixture: "wikidata_entity.json")
        var m = Metadata(title: "Breaking Bad"); m.ids["imdb"] = "tt0903747"
        let out = await Wikidata(transport: t).enrich(m, kind: .tv)
        XCTAssertEqual(out.localizedTitle, "بريكينغ باد"); XCTAssertEqual(out.ids["wikidata"], "Q1079")
        XCTAssertTrue(out.altTitles.contains("BrBa"))
        XCTAssertTrue(t.requests[0].url!.absoluteString.contains("haswbstatement"))
        XCTAssertFalse(t.requests[0].value(forHTTPHeaderField: "User-Agent")!.contains("@"), "no personal contact data in the User-Agent")
    }

    func testRetriesOn429ThenSucceeds() async throws {
        let t = MockTransport()
        t.on("search/shows", status: 429, json: "{}", times: 2)
        try t.on("search/shows", fixture: "tvmaze_search.json")
        let hits = try await TVmaze(transport: t).search("x")
        XCTAssertEqual(hits.count, 1); XCTAssertEqual(t.requests.count, 3)
    }

    func testMetadataRefreshKeepsUserEditsAndNeverErases() {
        var old = Metadata(title: "Old title"); old.overview = "My own summary"; old.userEdited = ["overview"]; old.genres = ["Drama"]; old.poster = "p1"
        old.seasons = [SeasonMeta(number: 1, episodes: [EpisodeMeta(season: 1, number: 1), EpisodeMeta(season: 1, number: 2)])]
        var fresh = Metadata(title: "New title"); fresh.overview = "Source summary"; fresh.genres = []
        fresh.seasons = [SeasonMeta(number: 1, episodes: [EpisodeMeta(season: 1, number: 1)])]
        let m = MetadataMerge.refresh(old, with: fresh)
        XCTAssertEqual(m.title, "New title")
        XCTAssertEqual(m.overview, "My own summary", "user-edited field kept")
        XCTAssertEqual(m.genres, ["Drama"], "an empty fresh value doesn't erase")
        XCTAssertEqual(m.poster, "p1")
        XCTAssertEqual(m.seasons[0].episodes.count, 2, "a source with fewer episodes doesn't drop any")
    }

    func testHitMatchingByIDThenTitleYear() {
        var it = movie("The Matrix", year: 1999); it.meta.ids["tmdb"] = "603"
        XCTAssertTrue(MetadataMerge.matches(SourceHit(source: "tmdb", sourceID: "603", kind: .movie, title: "Whatever"), it))
        XCTAssertTrue(MetadataMerge.matches(SourceHit(source: "igdb", sourceID: "1", kind: .movie, title: "Matrix", year: 1999), it))
        XCTAssertFalse(MetadataMerge.matches(SourceHit(source: "igdb", sourceID: "1", kind: .movie, title: "The Matrix", year: 2021), it))
        XCTAssertFalse(MetadataMerge.matches(SourceHit(source: "igdb", sourceID: "1", kind: .game, title: "The Matrix", year: 1999), it))
    }
}

/// Real network calls to the two key-free sources. Run only when LIVE_NET=1 (a separate CI step).
final class LiveSourcesTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_NET"] == "1", "live network tests disabled")
    }
    func testTVmazeLive() async throws {
        let tv = TVmaze(transport: URLSessionTransport())
        let hits = try await tv.search("Breaking Bad")
        let bb = try XCTUnwrap(hits.first { $0.title == "Breaking Bad" })
        let m = try await tv.details(id: bb.sourceID)
        XCTAssertGreaterThanOrEqual(m.seasons.count, 5)
        XCTAssertEqual(m.ids["imdb"], "tt0903747")
        print("LIVE TVmaze OK: \(m.title), \(m.allEpisodes.count) episodes")
    }
    func testWikidataLive() async throws {
        var m = Metadata(title: "Breaking Bad"); m.ids["imdb"] = "tt0903747"
        let out = await Wikidata(transport: URLSessionTransport()).enrich(m, kind: .tv)
        XCTAssertNotNil(out.ids["wikidata"])
        XCTAssertNotNil(out.localizedTitle)
        print("LIVE Wikidata OK: \(out.ids["wikidata"] ?? "-") ar=\(out.localizedTitle ?? "-")")
    }
}
