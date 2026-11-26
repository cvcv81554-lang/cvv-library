import XCTest
@testable import CVVCore

final class BackupTests: XCTestCase {
    func makeLibrary() throws -> Library {
        let lib = Library(store: try Store(directory: tempDir()))
        try lib.add(movie("Heat", year: 1995, genres: ["Crime"], rating: 9, status: .watched, id: "m1"))
        try lib.add(game("Hades", genres: ["Roguelike"], rating: 8.5, status: .completed, id: "g1"))
        try lib.logViewing(lib.items[0].id, date: date("2023-01-01"), note: "great")
        try lib.logPlay(lib.items[1].id, minutes: 120, date: date("2023-02-01"), platform: "PC")
        var l = CustomList(name: "Best"); l.add(lib.items[0]); try lib.upsert(l)
        try lib.upsert(Goal(metric: .moviesWatched, period: .year, target: 50))
        return lib
    }

    func testRoundTripPlainAndEncrypted() throws {
        let a = try makeLibrary()
        let plain = try a.exportBackup(settings: ["lang": "ar", "tmdbKey": "SECRET", "passcode": "1234"])
        let text = String(decoding: plain, as: UTF8.self)
        XCTAssertFalse(text.contains("SECRET"), "API keys are never exported")
        XCTAssertFalse(text.contains("1234\""), "the passcode is never exported")

        let enc = try Backup.encrypt(plain, password: "correct horse")
        XCTAssertTrue(Backup.isEncrypted(enc))
        XCTAssertFalse(String(decoding: enc, as: UTF8.self).contains("Heat"))
        XCTAssertThrowsError(try Backup.decrypt(enc, password: "wrong password")) { XCTAssertEqual($0 as? BackupError, .wrongPassword) }
        XCTAssertThrowsError(try Backup.encrypt(plain, password: "short")) { XCTAssertEqual($0 as? BackupError, .shortPassword) }
        let dec = try Backup.decrypt(enc, password: "correct horse")
        XCTAssertEqual(dec, plain)

        // Tampering is detected (authenticated encryption).
        var j = try JSONValue.parse(enc).object!
        var bytes = Data(base64Encoded: j["data"]!.string!)!; bytes[0] ^= 0xFF
        j["data"] = .string(bytes.base64EncodedString())
        XCTAssertThrowsError(try Backup.decrypt(JSONValue.object(j).encoded(), password: "correct horse"))

        let b = Library(store: try Store(directory: tempDir()))
        let plan = try b.planImport(dec)
        XCTAssertEqual(plan.added, 2)
        XCTAssertEqual(plan.newEvents.count, 2)
        let report = try b.applyImport(plan)
        XCTAssertTrue(report.ok, "\(report)")
        XCTAssertEqual(b.items.count, 2)
        XCTAssertEqual(b.item("m1")?.user.rating, 9)
        XCTAssertEqual(b.events(for: "m1").first?.note, "great")
        XCTAssertEqual(b.lists.first?.itemIDs, ["m1"])
        XCTAssertEqual(b.goals.count, 1)
        XCTAssertEqual(GameTracker.totalMinutes(b.item("g1")!, events: b.events(for: "g1")), 120)
    }

    func testImportNeverDeletesAndPrefersNewerLocal() throws {
        let src = try makeLibrary()
        let file = try src.exportBackup(settings: [:])
        let dst = Library(store: try Store(directory: tempDir()))
        // Local copy of Heat was edited *after* the backup; a local-only item exists too.
        var local = movie("Heat", year: 1995, rating: 7, status: .watched, id: "m1", updated: Date().addingTimeInterval(3600))
        local.user.tags = ["mine"]
        try dst.add(local)
        try dst.mutate("m1", now: Date().addingTimeInterval(3600)) { $0.user.rating = 7 }
        try dst.add(movie("Local only", id: "x1"))
        let plan = try dst.planImport(file)
        let heat = plan.items.first { $0.incoming.id == "m1" }!
        XCTAssertNotNil(heat.conflict, "differing ratings are reported")
        XCTAssertEqual(heat.result.user.rating, 7, "newer local data wins")
        let report = try dst.applyImport(plan)
        XCTAssertTrue(report.ok)
        XCTAssertNotNil(dst.item("x1"), "local-only items are never deleted")
        XCTAssertEqual(dst.item("m1")?.user.rating, 7)
        XCTAssertEqual(dst.items.count, 3)

        // Importing the same file again adds nothing (no duplicate events or items).
        let again = try dst.planImport(file)
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.newEvents.count, 0)
        XCTAssertEqual(again.duplicateEvents, 2)
    }

    func testRollbackRestoresPreImportState() throws {
        let src = try makeLibrary()
        let file = try src.exportBackup(settings: [:])
        let dst = Library(store: try Store(directory: tempDir()))
        try dst.add(movie("Before", id: "b1"))
        _ = try dst.applyImport(try dst.planImport(file))
        XCTAssertEqual(dst.items.count, 3)
        XCTAssertTrue(dst.store.hasRollbackPoint)
        try dst.rollback()
        XCTAssertEqual(dst.items.map(\.id), ["b1"])
        XCTAssertTrue(dst.events.isEmpty)
    }

    func testUnknownFieldsSurviveImportAndReexport() throws {
        let src = try makeLibrary()
        var root = try JSONValue.parse(try src.exportBackup(settings: [:])).object!
        var items = root["items"]!.array!
        var first = items[0].object!; first["fromTheFuture"] = "x"; items[0] = .object(first)
        root["items"] = .array(items)
        let dst = Library(store: try Store(directory: tempDir()))
        _ = try dst.applyImport(try dst.planImport(JSONValue.object(root).encoded()))
        let out = String(decoding: try dst.exportBackup(settings: [:]), as: UTF8.self)
        XCTAssertTrue(out.contains("fromTheFuture"))
    }

    func testRejectsForeignAndNewerFiles() {
        XCTAssertThrowsError(try Backup.parse(Data("[1,2]".utf8))) { XCTAssertEqual($0 as? BackupError, .notJSON) }
        XCTAssertThrowsError(try Backup.parse(Data(#"{"app":"other","items":[]}"#.utf8))) { XCTAssertEqual($0 as? BackupError, .notBackup) }
        XCTAssertThrowsError(try Backup.parse(Data(#"{"app":"cvv-library","v":99,"items":[]}"#.utf8))) { XCTAssertEqual($0 as? BackupError, .newerVersion(99)) }
        let p = try? Backup.parse(Data(#"{"app":"cvv-library","v":1,"items":[{"id":"a","kind":"movie","meta":{"title":"ok"}},{"bad":true}]}"#.utf8))
        XCTAssertEqual(p?.items.count, 1); XCTAssertEqual(p?.invalid, 1)
    }

    func testResetIntelligenceKeepsLibrary() throws {
        let lib = try makeLibrary()
        try lib.feedback(lib.items[0], .moreLike)
        XCTAssertFalse(lib.intelligence.feedback.isEmpty)
        try lib.resetIntelligence()
        XCTAssertTrue(lib.intelligence.feedback.isEmpty)
        XCTAssertEqual(lib.items.count, 2)
        XCTAssertEqual(lib.events.count, 2)
        XCTAssertEqual(lib.item("m1")?.user.rating, 9)
    }
}
