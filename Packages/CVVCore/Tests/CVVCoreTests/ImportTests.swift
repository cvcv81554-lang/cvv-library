import XCTest
@testable import CVVCore

final class ImportTests: XCTestCase {
    let seed = #"""
    {"app":"cvv-seed","v":1,"lists":{
      "movies":[
        {"pos":1,"input":"Heat","kind":"movie","title":"Heat","year":1995,"resolution":"exact"},
        {"pos":2,"input":"ronin","kind":"movie","title":"Ronin","year":1998,"resolution":"exact"},
        {"pos":3,"input":"The Thng","kind":"movie","title":"The Thng","year":null,"resolution":"review","note":"unclear",
         "candidates":[{"title":"The Thing","year":1982,"kind":"movie"}]},
        {"pos":4,"input":"وجدة","kind":"movie","title":"Wadjda","titleAr":"وجدة","year":2012,"resolution":"exact"},
        {"pos":5,"input":"Future Film","kind":"movie","title":"Future Film","year":2027,"release":"2027-07-01","resolution":"exact"},
        {"pos":6,"input":"ALEIN","kind":"movie","title":"Alien","year":1979,"resolution":"typo","note":"spelling corrected"}
      ],
      "shows":[
        {"pos":1,"input":"Breking Bad","kind":"tv","title":"Breaking Bad","year":2008,"resolution":"typo"},
        {"pos":2,"input":"Lost","kind":"tv","title":"Lost","year":2004,"resolution":"exact"},
        {"pos":3,"input":"Some Film Series","kind":"movie","title":"Some Film Series","year":null,"resolution":"review",
         "candidates":[{"title":"A Film Collection","year":2013,"kind":"movie"}]}
      ]}}
    """#

    let today = date("2026-11-27")

    func testParsePlanApplyPreservesOrderAndRules() throws {
        let entries = try PersonalImport.parse(Data(seed.utf8))
        XCTAssertEqual(entries.count, 9)
        let lib = Library(store: try Store(directory: tempDir()))
        let plan = PersonalImport.plan(entries, library: lib.items, today: today)
        XCTAssertEqual(plan.add.count, 6)
        XCTAssertEqual(plan.review.map(\.id).sorted(), ["imp-movies-003", "imp-movies-005", "imp-shows-003"])
        XCTAssertEqual(plan.review.first { $0.id == "imp-movies-005" }?.reason, .unreleased, "never marked watched before release")
        XCTAssertEqual(plan.review.first { $0.id == "imp-shows-003" }?.reason, .reclassify)
        try lib.applyPersonalImport(plan)

        // Personal order, not alphabetical
        var f = LibraryFilter(); f.kinds = [.movie]
        XCTAssertEqual(f.apply(lib.items).map { $0.user.importTitle! }, ["Heat", "ronin", "وجدة", "ALEIN"])
        f.kinds = [.tv]
        XCTAssertEqual(f.apply(lib.items).map(\.title), ["Breaking Bad", "Lost"])
        // Statuses and original input kept; nothing invented
        let first = lib.item("imp-movies-001")!
        XCTAssertEqual(first.user.status, .watched); XCTAssertNil(first.user.rating); XCTAssertTrue(lib.events.isEmpty)
        XCTAssertEqual(lib.item("imp-shows-001")?.user.status, .completed)
        XCTAssertEqual(lib.item("imp-shows-001")?.user.importTitle, "Breking Bad")
        XCTAssertEqual(lib.item("imp-movies-004")?.meta.localizedTitle, "وجدة")
        // Report
        let rep = lib.lastImportReport!
        XCTAssertEqual(rep.count(outcome: .added), 6); XCTAssertEqual(rep.count(outcome: .review), 3); XCTAssertEqual(rep.count(resolution: .typo), 2)
        XCTAssertEqual(rep.reclassified.map(\.id), ["imp-shows-003"])
        // Sorting differently never changes stored positions
        var byTitle = LibraryFilter(); byTitle.sort = .title
        _ = byTitle.apply(lib.items)
        XCTAssertEqual(lib.item("imp-movies-002")?.user.position, 2)
    }

    func testImportIsIdempotentAndNeverOverwrites() throws {
        let entries = try PersonalImport.parse(Data(seed.utf8))
        let lib = Library(store: try Store(directory: tempDir()))
        // The user already had Heat (added by hand, rated, no status).
        try lib.add(movie("Heat", year: 1995, rating: 9, id: "mine"))
        try lib.applyPersonalImport(PersonalImport.plan(entries, library: lib.items, today: today))
        let mine = lib.item("mine")!
        XCTAssertEqual(mine.user.rating, 9, "existing data untouched")
        XCTAssertEqual(mine.user.position, 1); XCTAssertEqual(mine.user.status, .watched)
        XCTAssertNil(lib.item("imp-movies-001"), "no duplicate")
        let count = lib.items.count
        let again = PersonalImport.plan(entries, library: lib.items, today: today)
        XCTAssertTrue(again.add.isEmpty)
        try lib.applyPersonalImport(again)
        XCTAssertEqual(lib.items.count, count)
        XCTAssertEqual(lib.importQueue.count, 3, "queue not duplicated")
    }

    func testResolveSkipAndRollback() throws {
        let entries = try PersonalImport.parse(Data(seed.utf8))
        let lib = Library(store: try Store(directory: tempDir()))
        try lib.add(movie("Before", id: "b"))
        try lib.applyPersonalImport(PersonalImport.plan(entries, library: lib.items, today: today))
        let q = lib.importQueue.first { $0.id == "imp-movies-003" }!
        try lib.resolveImport(q.id, candidate: q.entry.candidates[0], status: .watched)
        let meg = lib.item("imp-movies-003")!
        XCTAssertEqual(meg.title, "The Thing"); XCTAssertEqual(meg.user.position, 3); XCTAssertEqual(meg.user.importTitle, "The Thng")
        try lib.skipImport("imp-movies-005")
        XCTAssertEqual(lib.importQueue.filter { !$0.resolved }.map(\.id), ["imp-shows-003"])
        var f = LibraryFilter(); f.kinds = [.movie]
        XCTAssertEqual(f.apply(lib.items).prefix(4).map { $0.user.importTitle ?? "" }, ["Heat", "ronin", "The Thng", "وجدة"])
        // Reclassified entry lands in movies after the movie list, original input kept.
        let dc = lib.importQueue.first { $0.id == "imp-shows-003" }!
        try lib.resolveImport(dc.id, candidate: dc.entry.candidates[0], status: .watched)
        XCTAssertEqual(lib.item("imp-shows-003")?.kind, .movie); XCTAssertEqual(lib.item("imp-shows-003")?.user.position, 1003)
        XCTAssertEqual(lib.lastImportReport?.lines.first { $0.id == "imp-shows-003" }?.outcome, .added)
        // Reversible: rollback returns to before the import.
        try lib.rollback()
        XCTAssertEqual(lib.items.map(\.id), ["b"])
    }

    func testBackupRestoreKeepsOrderProfileAndQueue() throws {
        let entries = try PersonalImport.parse(Data(seed.utf8))
        let a = Library(store: try Store(directory: tempDir()))
        try a.applyPersonalImport(PersonalImport.plan(entries, library: a.items, today: today))
        var p = UserProfile(); p.displayName = "Me"; p.favoriteMovies = ["imp-movies-001"]; p.bio = "hi"
        try a.saveProfile(p)
        try a.rate("imp-movies-002", overall: 7, criteria: [:])
        let file = try a.exportBackup(settings: [:])
        let b = Library(store: try Store(directory: tempDir()))
        let report = try b.applyImport(try b.planImport(file))
        XCTAssertTrue(report.ok)
        var f = LibraryFilter(); f.kinds = [.movie]
        XCTAssertEqual(f.apply(b.items).map(\.id), f.apply(a.items).map(\.id))
        XCTAssertEqual(b.item("imp-movies-002")?.user.stars, 3.5)
        XCTAssertEqual(b.profileData.displayName, "Me"); XCTAssertEqual(b.profileData.favoriteMovies, ["imp-movies-001"])
        XCTAssertEqual(b.importQueue.count, 3)
        XCTAssertEqual(b.lastImportReport?.lines.count, 9)
    }

    func testPickMatchNeedsOneClearCandidate() {
        var it = movie("Dune", year: 2021); it.user.importTitle = "Dune"
        let hits = [SourceHit(source: "tmdb", sourceID: "1", kind: .movie, title: "Dune", year: 2021),
                    SourceHit(source: "tmdb", sourceID: "2", kind: .movie, title: "Dune", year: 1984),
                    SourceHit(source: "tmdb", sourceID: "3", kind: .movie, title: "Dune: Part Two", year: 2024)]
        XCTAssertEqual(PersonalImport.pickMatch(hits, for: it)?.sourceID, "1")
        let ambiguous = [SourceHit(source: "tmdb", sourceID: "1", kind: .movie, title: "Dune", year: 2021),
                         SourceHit(source: "tmdb", sourceID: "9", kind: .movie, title: "Dune", year: 2021)]
        XCTAssertNil(PersonalImport.pickMatch(ambiguous, for: it))
        var ar = movie("Wadjda", year: 2012); ar.meta.localizedTitle = "وجدة"
        XCTAssertEqual(PersonalImport.pickMatch([SourceHit(source: "tmdb", sourceID: "7", kind: .movie, title: "وجدة", year: 2012)], for: ar)?.sourceID, "7")
    }

    func testYearRecapCountsOnlyThatYear() throws {
        let lib = Library(store: try Store(directory: tempDir()))
        try lib.add(movie("A", genres: ["Drama"], runtime: 100, id: "a"))
        try lib.logViewing("a", date: date("2025-03-01"))
        try lib.logViewing("a", date: date("2026-03-01"))
        try lib.rate("a", overall: 9, criteria: [:], now: date("2026-03-02"))
        let r = YearRecap.compute(year: 2026, items: lib.items, events: lib.events)
        XCTAssertEqual(r.moviesWatched, 1); XCTAssertEqual(r.rewatches, 1); XCTAssertEqual(r.minutesWatched, 100)
        XCTAssertEqual(r.topRated, ["a"]); XCTAssertEqual(r.averageStars, 4.5); XCTAssertEqual(r.topGenres.first?.name, "Drama")
        XCTAssertEqual(r.busiestMonth?.month, 3)
    }
}
