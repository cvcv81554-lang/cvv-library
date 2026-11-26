import XCTest
@testable import CVVCore

/// A synthetic user who loves dark crime stories and dislikes romantic comedies.
func crimeLover() -> [MediaItem] {
    var out: [MediaItem] = []
    for i in 0..<8 { out.append(movie("Crime \(i)", year: 2000 + i, genres: ["Crime", "Thriller"], keywords: ["heist", "revenge"], director: i < 4 ? "Michael Mann" : "Other \(i)",
                                      rating: 8.5 + Double(i % 2) * 0.5, status: .watched, updated: date("2023-0\(i % 9 + 1)-10"))) }
    for i in 0..<6 { out.append(movie("Romcom \(i)", year: 2005 + i, genres: ["Romance", "Comedy"], keywords: ["love story"], rating: 4 + Double(i % 2), status: .watched, updated: date("2023-02-1\(i)"))) }
    out.append(game("Crime Game", genres: ["Shooter"], themes: ["Action", "Crime"], hours: 30, rating: 9, status: .completed))
    return out
}

final class IntelligenceTests: XCTestCase {
    func testPredictorRanksMatchingTasteHigherAndExplains() {
        let lib = crimeLover()
        let p = TasteEngine.build(items: lib, events: [], state: IntelligenceState())
        let crime = Predictor.predict(movie("New Heist", genres: ["Crime", "Thriller"], keywords: ["heist"], director: "Michael Mann"), profile: p)
        let romcom = Predictor.predict(movie("New Romcom", genres: ["Romance", "Comedy"], keywords: ["love story"]), profile: p)
        XCTAssertGreaterThan(crime.value, romcom.value + 2)
        XCTAssertGreaterThan(crime.value, p.meanRating)
        XCTAssertTrue(crime.reasons.contains { $0.feature == "person:Michael Mann" || $0.feature == "concept:crime" })
        XCTAssertFalse(romcom.mismatches.isEmpty)
        XCTAssertGreaterThan(crime.confidence, 0.3)
        XCTAssertFalse(crime.similar.isEmpty)
    }

    func testTasteDNAAndArchetypes() {
        let p = TasteEngine.build(items: crimeLover(), events: [], state: IntelligenceState())
        let dims = TasteDNA.dimensions(p)
        let dark = dims.first { $0.id == "dark" }
        XCTAssertNotNil(dark); XCTAssertGreaterThan(dark!.strength, 0.2); XCTAssertGreaterThanOrEqual(dark!.evidence, 8)
        XCTAssertLessThan(dims.first { $0.id == "humor" }?.strength ?? 0, 0)
        let arch = Archetypes.detect(dims)
        XCTAssertTrue(arch.contains { $0.id == "dark" })
        XCTAssertFalse(arch.contains { $0.id == "light" })
        XCTAssertFalse(Archetypes.detect(dims, dismissed: ["dark"]).contains { $0.id == "dark" })
    }

    func testCrossMediaNeedsSpecificSharedTrait() {
        let lib = crimeLover()
        let liked = lib.filter { ($0.user.rating ?? 0) >= 8 }
        let crimeShow = show("Crime Show", seasons: [["2020-01-01"]], genres: ["Crime", "Drama"])
        let m = Recommender.crossMatch(crimeShow, liked: liked)
        XCTAssertNotNil(m); XCTAssertTrue(m!.shared.contains("crime"))
        let dramaOnly = show("Some Drama", seasons: [["2020-01-01"]], genres: ["Drama"])
        XCTAssertNil(Recommender.crossMatch(dramaOnly, liked: liked), "a broad genre alone is not a match")
    }

    func testRecommendationsExcludeFinishedNotInterestedAndExplain() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        for it in crimeLover() { try lib.add(it) }
        let a = SourceHit(source: "tmdb", sourceID: "1", kind: .movie, title: "Heist Night", year: 2020, genres: ["Crime", "Thriller"]).stub()
        let b = SourceHit(source: "tmdb", sourceID: "2", kind: .movie, title: "Love Again", year: 2020, genres: ["Romance", "Comedy"]).stub()
        let c = SourceHit(source: "tmdb", sourceID: "3", kind: .movie, title: "Crime 0", year: 2000, genres: ["Crime"]).stub()  // already watched
        var recs = Recommender.recommend(candidates: [a, b, c], library: lib.items, profile: lib.profile(), state: lib.intelligence)
        XCTAssertEqual(recs.first?.item.title, "Heist Night")
        XCTAssertFalse(recs.contains { $0.item.title == "Crime 0" }, "finished and not a revisit (rated <8 or recent) — excluded")
        XCTAssertFalse(recs[0].explanationEn.isEmpty); XCTAssertTrue(recs[0].explanationEn.contains("Predicted rating"))
        try lib.feedback(a, .notInterested)
        recs = Recommender.recommend(candidates: [a, b], library: lib.items, profile: lib.profile(), state: lib.intelligence)
        XCTAssertFalse(recs.contains { $0.item.title == "Heist Night" })
    }

    func testWhatIfKnobsDontChangeProfile() {
        let lib = crimeLover()
        let p = TasteEngine.build(items: lib, events: [], state: IntelligenceState())
        let short = movie("Short Comedy", genres: ["Comedy"], runtime: 85), long = movie("Long Crime", genres: ["Crime"], runtime: 170)
        var k = SimKnobs(); k.preferShort = 1; k.darker = -1
        let sim = Recommender.recommend(candidates: [short, long], library: lib, profile: p, state: IntelligenceState(), knobs: k)
        let base = Recommender.recommend(candidates: [short, long], library: lib, profile: p, state: IntelligenceState())
        XCTAssertEqual(base.first?.item.title, "Long Crime")
        let sShort = sim.first { $0.item.title == "Short Comedy" }!.score, bShort = base.first { $0.item.title == "Short Comedy" }!.score
        XCTAssertGreaterThan(sShort, bShort)
        XCTAssertEqual(TasteEngine.build(items: lib, events: [], state: IntelligenceState()).meanRating, p.meanRating)
    }

    func testFeedbackLoopMeasuresAccuracyPerKind() {
        var st = IntelligenceState()
        let it = movie("X", id: "x")
        let p = TasteEngine.build(items: crimeLover(), events: [], state: st)
        let pr = Predictor.predict(it, profile: p)
        Predictor.log(pr, for: it, state: &st)
        Predictor.record(rating: 9, for: it, state: &st)
        let acc = Predictor.accuracy(st.predictions)
        XCTAssertEqual(acc[.movie]?.count, 1)
        XCTAssertEqual(acc[.movie]!.mae, abs(pr.value - 9), accuracy: 0.01)
        XCTAssertNil(acc[.game])
    }

    func testHiddenPatternsAnomaliesAndShiftsHaveEvidence() {
        var lib = crimeLover()
        // An outlier: a romcom rated 10.
        lib.append(movie("Romcom Outlier", genres: ["Romance", "Comedy"], keywords: ["love story"], rating: 10, status: .watched))
        let p = TasteEngine.build(items: lib, events: [], state: IntelligenceState())
        let pats = Insights.hiddenPatterns(p)
        XCTAssertFalse(pats.isEmpty)
        XCTAssertTrue(pats.allSatisfy { !$0.evidence.isEmpty })
        let an = Insights.anomalies(p)
        XCTAssertTrue(an.contains { $0.id.hasSuffix(lib.last!.id) })
        XCTAssertTrue(an.allSatisfy(\.isPrediction))

        // Shift: older activity was romcoms, recent is crime.
        var shifted: [MediaItem] = []
        for i in 0..<6 { shifted.append(movie("Old R\(i)", genres: ["Romance"], rating: 7, status: .watched, updated: date("2022-01-0\(i + 1)"))) }
        for i in 0..<6 { shifted.append(movie("New C\(i)", genres: ["Crime"], keywords: ["heist"], rating: 7, status: .watched, updated: date("2024-05-0\(i + 1)"))) }
        let sp = TasteEngine.build(items: shifted, events: [], state: IntelligenceState(), now: date("2024-06-01"))
        let sh = Insights.shifts(sp, now: date("2024-06-01"))
        XCTAssertTrue(sh.contains { $0.id == "shift:concept:crime" && $0.titleEn.hasPrefix("Growing") })
        XCTAssertTrue(sh.contains { $0.id == "shift:concept:romance" && $0.titleEn.hasPrefix("Declining") })
    }

    func testMemoryKeepsFirstDetectionAndConfirmation() {
        var st = IntelligenceState()
        let p = TasteEngine.build(items: crimeLover(), events: [], state: st)
        TasteEngine.updateMemory(&st, profile: p, now: date("2024-01-01"))
        XCTAssertNotNil(st.memory["concept:crime"])
        st.memory["concept:crime"]!.confirmation = .confirmed
        TasteEngine.updateMemory(&st, profile: p, now: date("2024-03-01"))
        XCTAssertEqual(st.memory["concept:crime"]?.firstDetected, date("2024-01-01"))
        XCTAssertEqual(st.memory["concept:crime"]?.lastUpdated, date("2024-03-01"))
        XCTAssertEqual(st.memory["concept:crime"]?.confirmation, .confirmed)
    }

    func testExcludedItemsAreNotLearnedFrom() {
        let lib = crimeLover()
        var st = IntelligenceState(); st.excludedItems = lib.map(\.id)
        XCTAssertEqual(TasteEngine.build(items: lib, events: [], state: st).itemCount, 0)
    }

    func testTodaysPickPrefersInProgressAndRespectsTime() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        for it in crimeLover() { try lib.add(it) }
        try lib.add(movie("Long Heist", genres: ["Crime"], keywords: ["heist"], runtime: 200, status: .wantToWatch))
        try lib.add(movie("Short Heist", genres: ["Crime"], keywords: ["heist"], runtime: 90, status: .wantToWatch))
        let pick = TodayPicker.pick(library: lib.items, events: lib.events, candidates: [], profile: lib.profile(), state: lib.intelligence, availableMinutes: 100, mood: nil)
        XCTAssertEqual(pick?.item.title, "Short Heist")
        XCTAssertFalse(pick?.reasonsEn.isEmpty ?? true)
        var st = lib.intelligence; st.recentPicks[pick!.item.id] = Date()
        let again = TodayPicker.pick(library: lib.items, events: lib.events, candidates: [], profile: lib.profile(), state: st, availableMinutes: 100, mood: nil)
        XCTAssertNotEqual(again?.item.id, pick?.item.id, "avoid repeating yesterday's pick")
    }

    func testBacklogRankingHasBreakdown() {
        var a = game("Short Fav", genres: ["Shooter"], themes: ["Crime"], hours: 8, status: .backlog); a.user.interest = 5
        var b = game("Huge Meh", genres: ["Strategy"], hours: 120, status: .backlog); b.user.interest = 2
        let lib = crimeLover() + [a, b]
        let p = TasteEngine.build(items: lib, events: [], state: IntelligenceState())
        let r = BacklogPlanner.rank(library: lib, profile: p, weeklyHours: 6, mood: nil)
        XCTAssertEqual(r.map(\.item.title), ["Short Fav", "Huge Meh"])
        XCTAssertFalse(r[0].parts.isEmpty)
    }

    func testAnalystAnswersFromRealData() {
        var lib = crimeLover()
        lib.append(show("Dropped Show", seasons: [["2020-01-01", "2020-01-08"]]))
        lib[lib.count - 1].user.status = .dropped
        let p = TasteEngine.build(items: lib, events: [], state: IntelligenceState())
        let top = Analyst.answer("top 3 movies", items: lib, events: [], profile: p, state: IntelligenceState())
        XCTAssertEqual(top.intent, "topRated"); XCTAssertEqual(top.items.count, 3)
        XCTAssertTrue(top.factsEn[1].contains("9.0"))
        let ab = Analyst.answer("Which shows have I abandoned?", items: lib, events: [], profile: p, state: IntelligenceState())
        XCTAssertEqual(ab.intent, "abandoned"); XCTAssertTrue(ab.factsEn.joined().contains("Dropped Show"))
        let why = Analyst.answer("ليش احب Crime 1", items: lib, events: [], profile: p, state: IntelligenceState())
        XCTAssertEqual(why.intent, "whyLike"); XCTAssertFalse(why.factsAr.isEmpty); XCTAssertFalse(why.inferencesAr.isEmpty)
        let ar = Analyst.answer("ما هي أعلى ١٠ ألعاب تقييما", items: lib, events: [], profile: p, state: IntelligenceState())
        XCTAssertEqual(ar.intent, "topRated"); XCTAssertEqual(ar.items.count, 1)
        let unk = Analyst.answer("blorp", items: lib, events: [], profile: p, state: IntelligenceState())
        XCTAssertFalse(unk.understood)
    }

    func testActiveLearningAsksOnceAndRecordsFeedback() {
        var lib = crimeLover()
        lib.append(movie("Unrated A", genres: ["Horror"], status: .watched, id: "ua"))
        lib.append(game("Unrated B", genres: ["Racing"], status: .completed, id: "ub"))
        var st = IntelligenceState()
        let p = TasteEngine.build(items: lib, events: [], state: st)
        let q = Insights.nextQuestion(p, state: st)
        XCTAssertNotNil(q)
        Insights.answer(q!, option: q!.options[0].id, items: lib, state: &st)
        XCTAssertEqual(st.answeredQuestions, [q!.id])
        XCTAssertNotEqual(Insights.nextQuestion(p, state: st)?.id, q!.id)
    }
}

final class StatsTests: XCTestCase {
    func testStatsComeFromRecords() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        try lib.add(movie("A", genres: ["Crime"], director: "D1", runtime: 100, rating: 8, id: "a"))
        try lib.add(show("S", seasons: [["2020-01-01", "2020-01-08"]], id: "s"))
        try lib.add(game("G", status: .backlog, id: "g"))
        try lib.logViewing("a", date: date("2024-01-01"))
        try lib.logViewing("a", date: date("2024-02-01"))
        try lib.setEpisode("s", EpisodeKey(season: 1, number: 1), watched: true, date: date("2024-01-02"))
        try lib.logPlay("g", minutes: 150, date: date("2023-12-31"), platform: "PS5")
        let s = StatsEngine.compute(items: lib.items, events: lib.events)
        XCTAssertEqual(s.movieViewings, 2); XCTAssertEqual(s.movieRewatches, 1); XCTAssertEqual(s.movieMinutes, 200)
        XCTAssertEqual(s.episodesWatched, 1); XCTAssertEqual(s.tvMinutes, 45)
        XCTAssertEqual(s.playMinutes, 150); XCTAssertEqual(s.moviesWatched, 1)
        XCTAssertEqual(s.directors.first?.name, "D1")
        XCTAssertEqual(s.platforms.first?.name, "PS5")
        let y = StatsEngine.compute(items: lib.items, events: lib.events, year: 2024)
        XCTAssertEqual(y.playMinutes, 0, "the 2023 session is outside 2024")
        XCTAssertEqual(y.byMonth["2024-01"], 2)
    }

    func testJournalStreaksHeatmapAndGoals() {
        let now = date("2024-03-10")
        let ev = ["2024-03-10", "2024-03-09", "2024-03-08", "2024-03-01", "2024-02-29"].map { ActivityEvent(itemID: "x", kind: .watch, date: date($0)) }
        let s = Journal.streaks(ev, now: now)
        XCTAssertEqual(s.current, 3); XCTAssertEqual(s.longest, 3)
        let hm = Journal.heatmap(ev, days: 30, now: now)
        XCTAssertEqual(hm.count, 30); XCTAssertEqual(hm.last?.day, "2024-03-10"); XCTAssertEqual(hm.last?.count, 1)
        let g = Goal(metric: .moviesWatched, period: .month, target: 10)
        XCTAssertEqual(Journal.progress(g, items: [], events: ev, now: now), 4, "four viewings fall in March")
        XCTAssertEqual(Journal.days(ev).first?.day, "2024-03-10")
    }
}
