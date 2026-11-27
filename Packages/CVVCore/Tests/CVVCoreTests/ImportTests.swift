import XCTest
@testable import CVVCore

final class ImportTests: XCTestCase {
    let seed = #"""
    {"app":"cvv-seed","v":1,"lists":{
      "movies":[
        {"pos":1,"input":"Joker","kind":"movie","title":"Joker","year":2019,"resolution":"exact"},
        {"pos":2,"input":"wonder","kind":"movie","title":"Wonder","year":2017,"resolution":"exact"},
        {"pos":3,"input":"The mag","kind":"movie","title":"The mag","year":null,"resolution":"review","note":"unclear",
         "candidates":[{"title":"The Meg","year":2018,"kind":"movie"}]},
        {"pos":4,"input":"شمس المعارف","kind":"movie","title":"Sun of the Occult","titleAr":"شمس المعارف","year":2020,"resolution":"exact"},
        {"pos":5,"input":"Future Film","kind":"movie","title":"Future Film","year":2027,"release":"2027-07-01","resolution":"exact"},
        {"pos":6,"input":"TRANSFSRITERS RISE OF THE BEASTS","kind":"movie","title":"Transformers: Rise of the Beasts","year":2023,"resolution":"typo","note":"spelling corrected"}
      ],
      "shows":[
        {"pos":1,"input":"Stringer Things","kind":"tv","title":"Stranger Things","year":2016,"resolution":"typo"},
        {"pos":2,"input":"Elite","kind":"tv","title":"Elite","year":2018,"resolution":"exact"},
        {"pos":3,"input":"DC Animation Prime Earth (Film series)","kind":"movie","title":"DC Animation","year":null,"resolution":"review",
         "candidates":[{"title":"DC Animated Movie Universe","year":2013,"kind":"movie"}]}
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
        XCTAssertEqual(f.apply(lib.items).map { $0.user.importTitle! }, ["Joker", "wonder", "شمس المعارف", "TRANSFSRITERS RISE OF THE BEASTS"])
        f.kinds = [.tv]
        XCTAssertEqual(f.apply(lib.items).map(\.title), ["Stranger Things", "Elite"])
        // Statuses and original input kept; nothing invented
        let joker = lib.item("imp-movies-001")!
        XCTAssertEqual(joker.user.status, .watched); XCTAssertNil(joker.user.rating); XCTAssertTrue(lib.events.isEmpty)
        XCTAssertEqual(lib.item("imp-shows-001")?.user.status, .completed)
        XCTAssertEqual(lib.item("imp-shows-001")?.user.importTitle, "Stringer Things")
        XCTAssertEqual(lib.item("imp-movies-004")?.meta.localizedTitle, "شمس المعارف")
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
        // The user already had Joker (added by hand, rated, no status).
        try lib.add(movie("Joker", year: 2019, rating: 9, id: "mine"))
        try lib.applyPersonalImport(PersonalImport.plan(entries, library: lib.items, today: today))
        let mine = lib.item("mine")!
        XCTAssertEqual(mine.user.rating, 9, "existing data untouched")
        XCTAssertEqual(mine.user.position, 1); XCTAssertEqual(mine.user.status, .watched)
        XCTAssertNil(lib.item("imp-movies-001"), "no duplicate Joker")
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
        XCTAssertEqual(meg.title, "The Meg"); XCTAssertEqual(meg.user.position, 3); XCTAssertEqual(meg.user.importTitle, "The mag")
        try lib.skipImport("imp-movies-005")
        XCTAssertEqual(lib.importQueue.filter { !$0.resolved }.map(\.id), ["imp-shows-003"])
        var f = LibraryFilter(); f.kinds = [.movie]
        XCTAssertEqual(f.apply(lib.items).prefix(4).map { $0.user.importTitle ?? "" }, ["Joker", "wonder", "The mag", "شمس المعارف"])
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
        var ar = movie("Sun of the Occult", year: 2020); ar.meta.localizedTitle = "شمس المعارف"
        XCTAssertEqual(PersonalImport.pickMatch([SourceHit(source: "tmdb", sourceID: "7", kind: .movie, title: "شمس المعارف", year: 2020)], for: ar)?.sourceID, "7")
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
