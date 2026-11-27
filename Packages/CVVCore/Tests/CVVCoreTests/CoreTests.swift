import XCTest
@testable import CVVCore

final class ModelAndStoreTests: XCTestCase {
    func testLenientDecodingFillsDefaults() throws {
        let json = #"{"id":"a","kind":"movie","meta":{"title":"Heat","genres":"not-an-array"}}"#
        let it = try Store.decoder.decode(MediaItem.self, from: Data(json.utf8))
        XCTAssertEqual(it.title, "Heat")
        XCTAssertEqual(it.meta.genres, [])
        XCTAssertNil(it.user.rating)
        XCTAssertFalse(it.user.favorite)
    }

    func testStorePreservesUnknownFieldsButClearsKnownOnes() throws {
        let store = try Store(directory: tempDir())
        var it = movie("Heat", rating: 8, id: "m1")
        try store.save([it])
        // A newer version wrote extra fields.
        let raw = try JSONValue.parse(store.rawDocuments("items")[0].encoded())
        guard case .object(var o) = raw, case .object(var u) = o["user"]! else { return XCTFail() }
        u["futureField"] = "keep me"; o["user"] = .object(u); o["topLevelFuture"] = 42
        let it2 = try Store.decoder.decode(MediaItem.self, from: JSONValue.object(o).encoded())
        try store.save([it2], overlay: [:])
        // Simulate the raw row containing the unknown keys, then save an edit that clears the rating.
        let s2 = try Store(directory: tempDir())
        try s2.save([it], overlay: ["m1": .object(o)])
        it.user.rating = nil
        try s2.save([it])
        let doc = s2.rawDocuments("items")[0]
        XCTAssertEqual(doc["topLevelFuture"]?.int, 42)
        XCTAssertEqual(doc["user"]?["futureField"]?.string, "keep me")
        XCTAssertNil(doc["user"]?["rating"], "a cleared known field must stay cleared")
        XCTAssertNil(s2.loadItems()[0].user.rating)
    }

    func testStatusOptionsPerKind() {
        XCTAssertTrue(TrackStatus.options(for: .game).contains(.completed100))
        XCTAssertFalse(TrackStatus.options(for: .movie).contains(.playing))
        XCTAssertTrue(TrackStatus.options(for: .tv).contains(.onHold))
        XCTAssertTrue(TrackStatus.rewatched.isDone)
        XCTAssertTrue(TrackStatus.dropped.isStopped)
    }

    func testListAddPreventsDuplicatesAndRespectsCategory() {
        var l = CustomList(name: "Best", category: .movie)
        let m = movie("A")
        XCTAssertTrue(l.add(m))
        XCTAssertFalse(l.add(m))
        XCTAssertFalse(l.add(game("G")))
        var mixed = CustomList(name: "Mixed")
        XCTAssertTrue(mixed.add(m)); XCTAssertTrue(mixed.add(game("G")))
        mixed.move(from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(mixed.itemIDs.first, mixed.itemIDs.first { $0 != m.id })
    }
}

final class TrackingTests: XCTestCase {
    func testNextEpisodeNeverSkipsAndExcludesUnaired() {
        let s = show("S", seasons: [["2020-01-01", "2020-01-08", "2020-01-15"], ["2021-01-01", "2099-01-01"]])
        let ev = [ActivityEvent(itemID: s.id, kind: .episode, date: date("2024-01-01"), season: 1, episode: 1),
                  ActivityEvent(itemID: s.id, kind: .episode, date: date("2024-01-02"), season: 1, episode: 3),
                  ActivityEvent(itemID: s.id, kind: .episode, date: date("2024-01-03"), season: 2, episode: 1)]
        let p = TVTracker.progress(s.meta, events: ev, today: date("2024-06-01"))
        XCTAssertEqual(p.next, EpisodeKey(season: 1, number: 2), "the gap S1E2 must come first")
        XCTAssertEqual(p.total, 4, "the 2099 episode hasn't aired")
        XCTAssertEqual(p.remaining, 1)
        XCTAssertEqual(p.lastWatched, EpisodeKey(season: 2, number: 1))
        XCTAssertEqual(p.seasons[1]?.watched, 2)
        XCTAssertEqual(TVTracker.upcoming(s.meta, today: date("2024-06-01")).count, 1)
    }

    func testMarkSeasonPreviewOnlyAddsMissing() {
        let s = show("S", seasons: [["2020-01-01", "2020-01-08", "2020-01-15"]])
        let ev = [ActivityEvent(itemID: s.id, kind: .episode, date: date("2024-01-01"), season: 1, episode: 2)]
        let prev = TVTracker.preview(markSeason: 1, meta: s.meta, events: ev, today: date("2024-06-01"))
        XCTAssertEqual(prev, [EpisodeKey(season: 1, number: 1), EpisodeKey(season: 1, number: 3)])
        let new = TVTracker.events(for: prev, itemID: s.id, meta: s.meta, date: date("2024-06-01"))
        XCTAssertEqual(new.count, 2); XCTAssertEqual(new[0].minutes, 45)
    }

    func testLibraryShowCompletesWhenAllAiredWatchedAndEnded() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        let s = show("S", seasons: [["2020-01-01", "2020-01-08"]], status: "Ended")
        try lib.add(s, status: .planning)
        let id = lib.items[0].id
        try lib.setEpisode(id, EpisodeKey(season: 1, number: 1), watched: true, date: date("2024-01-01"), now: date("2024-01-01"))
        XCTAssertEqual(lib.item(id)?.user.status, .watching)
        let prev = TVTracker.preview(markSeason: nil, meta: lib.item(id)!.meta, events: lib.events(for: id), today: date("2024-01-02"))
        try lib.markEpisodes(id, keys: prev, date: date("2024-01-02"), now: date("2024-01-02"))
        XCTAssertEqual(lib.item(id)?.user.status, .completed)
        XCTAssertEqual(lib.events(for: id).filter { $0.kind == .complete }.count, 1)
        try lib.setEpisode(id, EpisodeKey(season: 1, number: 1), watched: false)
        XCTAssertEqual(lib.events(for: id).filter { $0.kind == .episode }.count, 1)
    }

    func testMovieRewatchesAreSeparateViewings() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        try lib.add(movie("Heat", id: "m"))
        let id = lib.items[0].id
        try lib.logViewing(id, date: date("2020-01-01"), note: "first")
        try lib.logViewing(id, date: date("2023-01-01"), note: "second")
        let v = MovieTracker.viewings(lib.events(for: id))
        XCTAssertEqual(v.count, 2)
        XCTAssertEqual(v.map(\.note), ["first", "second"])
        XCTAssertFalse(v[0].rewatch); XCTAssertTrue(v[1].rewatch)
        XCTAssertEqual(MovieTracker.rewatchCount(lib.events(for: id)), 1)
        XCTAssertEqual(lib.item(id)?.user.status, .rewatched)
    }

    func testGamePlaytimeAndCompletion() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        var g = game("Elden", status: .backlog)
        g.user.game = GameProgress(); g.user.game!.baselineMinutes = 600
        try lib.add(g)
        let id = lib.items[0].id
        try lib.logPlay(id, minutes: 90, date: date("2024-02-01"), platform: "PC")
        try lib.logPlay(id, minutes: 30, date: date("2024-02-02"), platform: nil)
        XCTAssertEqual(lib.item(id)?.user.status, .playing)
        XCTAssertEqual(GameTracker.totalMinutes(lib.item(id)!, events: lib.events(for: id)), 720)
        XCTAssertEqual(lib.item(id)?.user.game?.platform, "PC")
        try lib.completeGame(id, hundred: true, date: date("2024-03-01"))
        XCTAssertEqual(lib.item(id)?.user.status, .completed100)
        XCTAssertEqual(lib.item(id)?.user.game?.completionPercent, 100)
    }

    func testRatingSnapsWeightsAndHistoryIsNeverRewritten() throws {
        var it = game("G")
        var schema = RatingSchema.default
        RatingEngine.rate(&it, overall: nil, criteria: ["story": 9.26, "gameplay": 7], schema: schema, now: date("2024-01-01"))
        XCTAssertEqual(it.user.criteria["story"], 9.5)
        XCTAssertNil(it.user.rating, "criteria alone never set the overall rating (kept separate)")
        XCTAssertEqual(it.user.ratingHistory.last?.weighted, 8.25)
        RatingEngine.rate(&it, overall: 8.5, criteria: it.user.criteria, schema: schema, now: date("2024-01-02"))
        let original = it.user.ratingHistory.last!
        // The user doubles the story weight later.
        var c = schema.game; c[0].weight = 2; schema.set(.game, c)
        let rec = RatingEngine.recalculated(it, schema: schema)!
        XCTAssertEqual(rec.value, 8.67, accuracy: 0.01)
        XCTAssertTrue(rec.differs)
        XCTAssertEqual(it.user.rating, 8.5, "stored rating unchanged")
        XCTAssertEqual(it.user.ratingHistory.last, original)
        RatingEngine.rate(&it, overall: 10.7, criteria: it.user.criteria, schema: schema, now: date("2024-02-01"))
        XCTAssertEqual(it.user.rating, 10)
        XCTAssertEqual(it.user.ratingHistory.count, 3)
        XCTAssertEqual(it.user.stars, 5)
    }

    func testDuplicatesAndRemakes() {
        let a = movie("The Thing", year: 1982), b = movie("Thing", year: 1982), remake = movie("The Thing", year: 2011)
        XCTAssertTrue(Duplicates.same(a, b))
        XCTAssertFalse(Duplicates.same(a, remake), "a remake 29 years later is a different work")
        var c = movie("Something else", year: 1990); c.meta.ids["tmdb"] = "1091"
        var d = movie("La Cosa", year: 1982); d.meta.ids["tmdb"] = "1091"
        XCTAssertTrue(Duplicates.same(c, d), "same source id wins over titles")
        XCTAssertEqual(Duplicates.groups([a, b, remake]).count, 1)
    }

    func testLibraryAddRejectsDuplicateAndBatchEdit() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        let first = try lib.add(movie("Heat", year: 1995))
        XCTAssertEqual(first, .added(lib.items[0].id))
        if case .duplicate = try lib.add(movie("heat", year: 1995)) {} else { XCTFail("duplicate must be detected") }
        try lib.add(game("Hades"))
        var b = BatchEdit(); b.status = .wantToWatch; b.addTags = ["x"]
        try lib.update(b.apply(to: lib.items))
        XCTAssertEqual(lib.items.first { $0.kind == .movie }?.user.status, .wantToWatch)
        XCTAssertNil(lib.items.first { $0.kind == .game }?.user.status, "a movie status isn't applied to a game")
        XCTAssertTrue(lib.items.allSatisfy { $0.user.tags == ["x"] })
    }
}

final class SearchTests: XCTestCase {
    func testArabicNormalisation() {
        XCTAssertEqual(TextNorm.normalize("أَلْعَابٌ"), "العاب")
        XCTAssertEqual(TextNorm.normalize("مدرسة"), "مدرسه")
        XCTAssertEqual(TextNorm.normalize("٢٠١٥"), "2015")
        XCTAssertEqual(TextNorm.titleKey("The Dark Knight"), TextNorm.titleKey("dark knight"))
    }

    func testUnifiedSearchAcrossTitlesPeopleAndAliases() {
        var bb = movie("Breaking Bad"); bb.meta.localizedTitle = "بريكنج باد"; bb.meta.altTitles = ["BB"]
        let heat = movie("Heat", director: "Michael Mann")
        XCTAssertEqual(SearchIndex.search([bb, heat], "بريكنج").first?.title, "Breaking Bad")
        XCTAssertEqual(SearchIndex.search([bb, heat], "michael mann").first?.title, "Heat")
        XCTAssertEqual(SearchIndex.search([bb, heat], "bb").first?.title, "Breaking Bad")
        XCTAssertTrue(SearchIndex.search([bb, heat], "zzz").isEmpty)
    }

    func testNaturalLanguageExamplesFromTheSpec() {
        func kinds(_ q: String) -> [QueryChip.Kind] { NLQuery.parse(q, arabic: false).chips.map(\.kind) }
        let a = NLQuery.parse("Find dark psychological movies", arabic: false)
        XCTAssertEqual(Set(a.filter.themes), ["Dark", "Psycholog"]); XCTAssertEqual(a.filter.kinds, [.movie])
        XCTAssertFalse(kinds("Find dark psychological movies").contains(.text))

        let b = NLQuery.parse("Games similar to Red Dead Redemption 2", arabic: false)
        XCTAssertEqual(b.similarTo, "red dead redemption 2"); XCTAssertEqual(b.filter.kinds, [.game])

        let c = NLQuery.parse("Shows shorter than 30 minutes per episode", arabic: false)
        XCTAssertEqual(c.filter.maxRuntime, 29); XCTAssertEqual(c.filter.kinds, [.tv]); XCTAssertFalse(c.chips.contains { $0.kind == .text })

        let d = NLQuery.parse("Highly rated crime dramas", arabic: false)
        XCTAssertTrue(d.filter.highlyRated); XCTAssertEqual(Set(d.filter.genres), ["Crime", "Drama"])

        XCTAssertEqual(NLQuery.parse("Games released before 2015", arabic: false).filter.yearTo, 2014)
        let f = NLQuery.parse("Movies I have not watched", arabic: false)
        XCTAssertTrue(f.filter.notFinished); XCTAssertFalse(f.filter.finishedOnly)
        let g = NLQuery.parse("Completed games with a rating above 8", arabic: false)
        XCTAssertTrue(g.filter.finishedOnly); XCTAssertGreaterThan(g.filter.minRating ?? 0, 8)

        let ar2 = NLQuery.parse("ألعاب مكتملة تقييمها أعلى من ٨")
        XCTAssertEqual(ar2.filter.kinds, [.game]); XCTAssertTrue(ar2.filter.finishedOnly); XCTAssertGreaterThan(ar2.filter.minRating ?? 0, 8)
        XCTAssertFalse(ar2.chips.contains { $0.kind == .text }, "\(ar2.chips.map(\.label))")
        let ar = NLQuery.parse("أفلام نفسية مظلمة قبل ٢٠١٥")
        XCTAssertEqual(ar.filter.kinds, [.movie]); XCTAssertEqual(ar.filter.yearTo, 2014); XCTAssertEqual(Set(ar.filter.themes), ["Dark", "Psycholog"])
    }

    func testUnknownWordsBecomeVisibleTextChipNotInventedFilters() {
        let p = NLQuery.parse("movies about lighthouses", arabic: false)
        XCTAssertEqual(p.chips.last?.kind, .text)
        XCTAssertEqual(p.filter.text, "about lighthouses")
    }

    func testFilterAppliesToItems() {
        let items = [movie("A", year: 2010, genres: ["Crime", "Drama"], rating: 9, status: .watched),
                     movie("B", year: 2018, genres: ["Comedy"], rating: 6, status: .watched),
                     movie("C", year: 2012, genres: ["Crime"], status: .wantToWatch)]
        var f = LibraryFilter(); f.genres = ["crime"]; f.sort = .title
        XCTAssertEqual(f.apply(items).map(\.title), ["A", "C"])
        f.finishedOnly = true
        XCTAssertEqual(f.apply(items).map(\.title), ["A"])
        var g = LibraryFilter(); g.notFinished = true
        XCTAssertEqual(g.apply(items).map(\.title), ["C"])
        let decoded = try? Store.decoder.decode(LibraryFilter.self, from: Data(#"{"genres":["x"]}"#.utf8))
        XCTAssertEqual(decoded?.genres, ["x"], "old saved rules missing keys still load")
    }
}
