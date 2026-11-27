import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Backups.
///   Plain:      {"app":"cvv-library","v":1,"exportedAt":ms,"items":[…],"events":[…],"lists":[…],"goals":[…],"settings":{…},"intelligence":{…}}
///   Encrypted:  {"app":"cvv-enc","v":1,"kdf":"pbkdf2-sha256","iter":210000,"salt":b64(16),"iv":b64(12),"data":b64(ciphertext+tag)}
///               AES-256-GCM (authenticated). The key is derived from the password and never written anywhere.
/// API credentials, the passcode and Keychain contents are never part of a backup.
public enum BackupError: Error, Equatable, LocalizedError {
    case notJSON, notBackup, newerVersion(Int), tooMany, unknownEncryption, corrupt, wrongPassword, shortPassword
    public var errorDescription: String? {
        switch self {
        case .notJSON: return "الملف ليس JSON صالحًا · Not valid JSON"
        case .notBackup: return "ليس ملف نسخة احتياطية من cvv Library · Not a cvv Library backup"
        case .newerVersion(let v): return "النسخة من إصدار أحدث (\(v)) · Backup from a newer version (\(v))"
        case .tooMany: return "عدد السجلات أكبر من المسموح · Too many records"
        case .unknownEncryption: return "ملف مشفّر بصيغة غير معروفة · Unknown encryption format"
        case .corrupt: return "الملف تالف · The file is damaged"
        case .wrongPassword: return "كلمة المرور غير صحيحة أو الملف تالف · Wrong password or damaged file"
        case .shortPassword: return "كلمة المرور 8 أحرف على الأقل · Password must be at least 8 characters"
        }
    }
}

public struct BackupPayload: Sendable {
    public var items: [MediaItem]
    public var events: [ActivityEvent]
    public var lists: [CustomList]
    public var goals: [Goal]
    public var settings: [String: JSONValue]
    public var intelligence: [String: JSONValue]
    /// Profile, import review queue and last import report (absent in older backups).
    public var extras: [String: JSONValue] = [:]
    /// Raw JSON of each item/event from the file, so unknown fields survive the import.
    public var rawItems: [String: JSONValue]
    public var rawEvents: [String: JSONValue]
    public var invalid: Int
    public var exportedAt: Date?
}

public enum Backup {
    public static let app = "cvv-library", version = 1
    public static let encApp = "cvv-enc", iterations = 210_000
    /// Settings keys that must never be exported or imported.
    public static let secretSettings: Set<String> = ["passcode", "apiKeys", "tmdbKey", "igdbClientID", "igdbSecret", "rawgKey", "lockEnabled"]

    // MARK: Export

    /// `items`/`events` are the stored JSON documents (so fields unknown to this version are exported too).
    public static func export(items: [JSONValue], events: [JSONValue], lists: [CustomList], goals: [Goal],
                              settings: [String: JSONValue], intelligence: [String: JSONValue], extras: [String: JSONValue] = [:], now: Date = Date()) throws -> Data {
        let enc = Store.encoder
        var safeSettings = settings
        for k in secretSettings { safeSettings[k] = nil }
        var obj: [String: JSONValue] = [
            "app": .string(app), "v": .int(Int64(version)), "exportedAt": .int(Int64(now.timeIntervalSince1970 * 1000)),
            "items": .array(items),
            "events": .array(events),
            "lists": try JSONValue.parse(enc.encode(lists)),
            "goals": try JSONValue.parse(enc.encode(goals)),
            "settings": .object(safeSettings),
            "intelligence": .object(intelligence),
        ]
        for (k, v) in extras where obj[k] == nil { obj[k] = v }
        return try JSONValue.object(obj).encoded(sorted: true)
    }

    // MARK: Encryption

    static func deriveKey(_ password: String, salt: Data, iterations: Int) -> SymmetricKey {
        var key = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        _ = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { Int8(bitPattern: $0) }, pw.count,
                                 s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &key, 32)
        }
        return SymmetricKey(data: key)
    }

    static func random(_ n: Int) -> Data {
        var d = Data(count: n)
        _ = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }
        return d
    }

    public static func isEncrypted(_ data: Data) -> Bool { (try? JSONValue.parse(data))?["app"]?.string == encApp }

    public static func encrypt(_ plain: Data, password: String) throws -> Data {
        if password.count < 8 { throw BackupError.shortPassword }
        let salt = random(16), iv = random(12)
        let box = try AES.GCM.seal(plain, using: deriveKey(password, salt: salt, iterations: iterations), nonce: AES.GCM.Nonce(data: iv))
        let out: JSONValue = ["app": .string(encApp), "v": 1, "kdf": "pbkdf2-sha256", "iter": .int(Int64(iterations)),
                              "salt": .string(salt.base64EncodedString()), "iv": .string(iv.base64EncodedString()),
                              "data": .string((box.ciphertext + box.tag).base64EncodedString())]
        return try out.encoded(sorted: true)
    }

    public static func decrypt(_ file: Data, password: String) throws -> Data {
        guard let j = try? JSONValue.parse(file), j["app"]?.string == encApp, j["v"]?.int == 1,
              let salt = Data(base64Encoded: j["salt"]?.string ?? ""), let iv = Data(base64Encoded: j["iv"]?.string ?? ""),
              let data = Data(base64Encoded: j["data"]?.string ?? "") else { throw BackupError.unknownEncryption }
        let iter = j["iter"]?.int ?? iterations
        if data.count < 17 || iv.count != 12 || salt.count < 8 || iter < 10_000 || iter > 5_000_000 { throw BackupError.corrupt }
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: data.prefix(data.count - 16), tag: data.suffix(16))
            return try AES.GCM.open(box, using: deriveKey(password, salt: salt, iterations: iter))
        } catch { throw BackupError.wrongPassword }
    }

    // MARK: Reading (no writes)

    public static func parse(_ data: Data) throws -> BackupPayload {
        guard let j = try? JSONValue.parse(data), j.object != nil else { throw BackupError.notJSON }
        if j["app"]?.string == encApp { throw BackupError.unknownEncryption }
        guard j["app"]?.string == app, let items = j["items"]?.array else { throw BackupError.notBackup }
        if let v = j["v"]?.int, v > version { throw BackupError.newerVersion(v) }
        if items.count > 200_000 || (j["events"]?.array?.count ?? 0) > 2_000_000 { throw BackupError.tooMany }
        let dec = Store.decoder
        var invalid = 0
        var outItems: [MediaItem] = [], rawItems: [String: JSONValue] = [:]
        for x in items {
            if let it = try? dec.decode(MediaItem.self, from: x.encoded()), !it.id.isEmpty, !it.meta.title.isEmpty {
                outItems.append(it); rawItems[it.id] = x
            } else { invalid += 1 }
        }
        var outEvents: [ActivityEvent] = [], rawEvents: [String: JSONValue] = [:]
        for x in j["events"]?.array ?? [] {
            if let e = try? dec.decode(ActivityEvent.self, from: x.encoded()) { outEvents.append(e); rawEvents[e.id] = x } else { invalid += 1 }
        }
        let lists = (j["lists"]?.array ?? []).compactMap { try? dec.decode(CustomList.self, from: $0.encoded()) }
        let goals = (j["goals"]?.array ?? []).compactMap { try? dec.decode(Goal.self, from: $0.encoded()) }
        var settings = j["settings"]?.object ?? [:]
        for k in secretSettings { settings[k] = nil }
        let exported = j["exportedAt"]?.number.map { Date(timeIntervalSince1970: $0 / 1000) }
        return BackupPayload(items: outItems, events: outEvents, lists: lists, goals: goals, settings: settings,
                             intelligence: j["intelligence"]?.object ?? [:],
                             extras: ["profile", "importQueue", "importReport"].reduce(into: [String: JSONValue]()) { acc, k in if let v = j[k] { acc[k] = v } },
                             rawItems: rawItems, rawEvents: rawEvents,
                             invalid: invalid, exportedAt: exported)
    }

    // MARK: Import plan (preview before anything is written)

    public enum Action: String, Sendable { case add, update, keepLocal, identical }
    public struct ItemPlan: Sendable, Identifiable {
        public var id: String { incoming.id }
        public let incoming: MediaItem
        public let result: MediaItem
        public let action: Action
        public let matchedLocalID: String?
        public let conflict: String?        // human-readable conflict description, if any
    }
    public struct Plan: Sendable {
        public var items: [ItemPlan]
        public var newEvents: [ActivityEvent]
        public var duplicateEvents: Int
        public var lists: [CustomList]       // merged lists to write
        public var newLists: Int
        public var goals: [Goal]
        public var newGoals: Int
        public var payload: BackupPayload
        public var added: Int { items.filter { $0.action == .add }.count }
        public var updated: Int { items.filter { $0.action == .update }.count }
        public var keptLocal: Int { items.filter { $0.action == .keepLocal }.count }
        public var identical: Int { items.filter { $0.action == .identical }.count }
        public var conflicts: [ItemPlan] { items.filter { $0.conflict != nil } }
    }

    /// Merge rules (nothing local is ever deleted):
    ///  - new work ⇒ added;
    ///  - same work (same ID, or same source ID / title+year) ⇒ the newer personal data wins, field by field for lists of things
    ///    (tags, episode notes, achievements are unioned), and metadata gaps are filled;
    ///  - events are deduplicated by ID and by (item, kind, day, episode);
    ///  - lists are unioned by ID (items appended, order kept).
    public static func plan(_ p: BackupPayload, local: [MediaItem], localEvents: [ActivityEvent], localLists: [CustomList], localGoals: [Goal]) -> Plan {
        let byID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var idMap: [String: String] = [:]     // incoming id → local id (when matched by content)
        var out: [ItemPlan] = []
        for inc in p.items {
            let match = byID[inc.id] ?? Duplicates.existing(for: inc, in: local)
            guard let cur = match else { out.append(ItemPlan(incoming: inc, result: inc, action: .add, matchedLocalID: nil, conflict: nil)); continue }
            idMap[inc.id] = cur.id
            var merged = cur
            merged.meta = MetadataMerge.fillGaps(cur.meta, with: inc.meta)
            var conflict: String?
            if inc.user == cur.user && merged.meta == cur.meta {
                out.append(ItemPlan(incoming: inc, result: cur, action: .identical, matchedLocalID: cur.id, conflict: nil)); continue
            }
            if inc.user.updatedAt > cur.user.updatedAt {
                merged.user = mergeUser(newer: inc.user, older: cur.user)
                if cur.user.rating != nil && inc.user.rating != cur.user.rating { conflict = "rating \(fmt(cur.user.rating)) → \(fmt(inc.user.rating))" }
                else if cur.user.status != nil && inc.user.status != cur.user.status { conflict = "status \(cur.user.status?.rawValue ?? "-") → \(inc.user.status?.rawValue ?? "-")" }
                out.append(ItemPlan(incoming: inc, result: merged, action: .update, matchedLocalID: cur.id, conflict: conflict))
            } else {
                merged.user = mergeUser(newer: cur.user, older: inc.user)
                if inc.user.rating != nil && inc.user.rating != cur.user.rating { conflict = "kept local rating \(fmt(cur.user.rating)) (file: \(fmt(inc.user.rating)))" }
                out.append(ItemPlan(incoming: inc, result: merged, action: merged == cur ? .keepLocal : .update, matchedLocalID: cur.id, conflict: conflict))
            }
        }
        // Events
        let localIDs = Set(localEvents.map(\.id))
        func sig(_ e: ActivityEvent) -> String { "\(e.itemID)|\(e.kind.rawValue)|\(Day.key(e.date))|\(e.season ?? -1)|\(e.episode ?? -1)|\(e.minutes ?? -1)" }
        var seen = Set(localEvents.map(sig))
        var newEvents: [ActivityEvent] = [], dup = 0
        for var e in p.events {
            e.itemID = idMap[e.itemID] ?? e.itemID
            if localIDs.contains(e.id) || seen.contains(sig(e)) { dup += 1; continue }
            seen.insert(sig(e)); newEvents.append(e)
        }
        // Lists
        var lists = Dictionary(localLists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var newLists = 0
        for var l in p.lists {
            l.itemIDs = l.itemIDs.map { idMap[$0] ?? $0 }
            if var cur = lists[l.id] {
                for i in l.itemIDs where !cur.itemIDs.contains(i) { cur.itemIDs.append(i) }
                if l.updatedAt > cur.updatedAt { cur.name = l.name; cur.details = l.details; cur.notes = l.notes; cur.rule = l.rule ?? cur.rule; cur.artwork = l.artwork ?? cur.artwork }
                cur.tags = Array(Set(cur.tags + l.tags)).sorted()
                lists[l.id] = cur
            } else { lists[l.id] = l; newLists += 1 }
        }
        var goals = localGoals
        let haveGoals = Set(localGoals.map(\.id))
        let addGoals = p.goals.filter { !haveGoals.contains($0.id) }
        goals += addGoals
        return Plan(items: out, newEvents: newEvents, duplicateEvents: dup, lists: Array(lists.values).sorted { $0.createdAt < $1.createdAt },
                    newLists: newLists, goals: goals, newGoals: addGoals.count, payload: p)
    }

    static func fmt(_ d: Double?) -> String { d.map { String(format: "%.1f", $0) } ?? "—" }

    /// Newer scalar fields win; collected things are unioned so nothing is lost.
    static func mergeUser(newer n: UserData, older o: UserData) -> UserData {
        var u = n
        func union(_ a: [String], _ b: [String]) -> [String] { var r = a; for x in b where !r.contains(x) { r.append(x) }; return r }
        u.tags = union(n.tags, o.tags)
        u.watchedWith = union(n.watchedWith, o.watchedWith)
        u.favoriteScenes = union(n.favoriteScenes, o.favoriteScenes)
        u.favoriteCharacters = union(n.favoriteCharacters, o.favoriteCharacters)
        u.favoriteQuotes = union(n.favoriteQuotes, o.favoriteQuotes)
        u.favoritePeople = union(n.favoritePeople, o.favoritePeople)
        for (k, v) in o.episodeNotes where u.episodeNotes[k] == nil { u.episodeNotes[k] = v }
        for (k, v) in o.seasonRatings where u.seasonRatings[k] == nil { u.seasonRatings[k] = v }
        if u.review.isEmpty { u.review = o.review }
        if u.notes.isEmpty { u.notes = o.notes } else if !o.notes.isEmpty && !u.notes.contains(o.notes) { u.notes += "\n\n" + o.notes }
        let hist = (o.ratingHistory + n.ratingHistory)
        var seenH = Set<String>(); u.ratingHistory = hist.sorted { $0.date < $1.date }.filter { seenH.insert("\($0.date.timeIntervalSince1970)|\($0.overall ?? -1)").inserted }
        u.addedAt = min(n.addedAt, o.addedAt)
        if var g = n.game ?? o.game {
            if let og = o.game, n.game != nil {
                for a in og.achievements where !g.achievements.contains(where: { $0.id == a.id || $0.name == a.name }) { g.achievements.append(a) }
                g.baselineMinutes = max(g.baselineMinutes, og.baselineMinutes)
                g.replayCount = max(g.replayCount, og.replayCount)
            }
            u.game = g
        }
        u.customPoster = n.customPoster ?? o.customPoster
        u.interest = n.interest ?? o.interest
        return u
    }

    // MARK: Verification report

    public struct Report: Sendable {
        public var itemsBefore: Int, itemsAfter: Int
        public var eventsBefore: Int, eventsAfter: Int
        public var listsBefore: Int, listsAfter: Int
        public var added: Int, updated: Int, unchanged: Int
        public var missing: [String]          // incoming titles not found after import (should be empty)
        public var lostLocal: [String]        // local titles that vanished (must be empty)
        public var ratingMismatches: [String] // planned rating ≠ stored rating
        public var invalidInFile: Int
        public var ok: Bool { missing.isEmpty && lostLocal.isEmpty && ratingMismatches.isEmpty }
    }

    public static func verify(plan: Plan, before: [MediaItem], after: [MediaItem], eventsBefore: Int, eventsAfter: Int, listsBefore: Int, listsAfter: Int) -> Report {
        let a = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        var missing: [String] = [], mism: [String] = []
        for p in plan.items {
            let id = p.matchedLocalID ?? p.incoming.id
            guard let got = a[id] else { missing.append(p.incoming.title); continue }
            if got.user.rating != p.result.user.rating { mism.append(got.title) }
        }
        let lost = before.filter { a[$0.id] == nil }.map(\.title)
        return Report(itemsBefore: before.count, itemsAfter: after.count, eventsBefore: eventsBefore, eventsAfter: eventsAfter,
                      listsBefore: listsBefore, listsAfter: listsAfter, added: plan.added, updated: plan.updated,
                      unchanged: plan.keptLocal + plan.identical, missing: missing, lostLocal: lost, ratingMismatches: mism,
                      invalidInFile: plan.payload.invalid)
    }
}

extension Store {
    /// Applies an import plan: rollback point first, then items/events/lists/goals, then a verification report.
    public func apply(_ plan: Backup.Plan) throws -> Backup.Report {
        let before = loadItems(), evBefore = loadEvents().count
        let listsBefore = (get("lists", as: [CustomList].self) ?? []).count
        try makeRollbackPoint()
        let toWrite = plan.items.filter { $0.action == .add || $0.action == .update }
        // Added items/events keep any unknown fields that were in the file (the raw JSON is laid underneath).
        try save(toWrite.map(\.result), overlay: plan.payload.rawItems)
        try saveEvents(plan.newEvents, overlay: plan.payload.rawEvents)
        try set("lists", plan.lists)
        try set("goals", plan.goals)
        // Profile: the newer one wins. Review queue: union by id. Report: kept if none locally.
        if let pv = plan.payload.extras["profile"], let inc = try? Store.decoder.decode(UserProfile.self, from: pv.encoded()) {
            let cur = get("profile", as: UserProfile.self)
            if cur == nil || inc.updatedAt > cur!.updatedAt { try set("profile", inc) }
        }
        if let qv = plan.payload.extras["importQueue"], let inc = try? Store.decoder.decode([ImportReviewItem].self, from: qv.encoded()) {
            var q = get("importQueue", as: [ImportReviewItem].self) ?? []
            for r in inc where !q.contains(where: { $0.id == r.id }) { q.append(r) }
            try set("importQueue", q)
        }
        if get("importReport", as: ImportReport.self) == nil, let rv = plan.payload.extras["importReport"],
           let rep = try? Store.decoder.decode(ImportReport.self, from: rv.encoded()) { try set("importReport", rep) }
        let after = loadItems()
        return Backup.verify(plan: plan, before: before, after: after, eventsBefore: evBefore, eventsAfter: loadEvents().count,
                             listsBefore: listsBefore, listsAfter: plan.lists.count)
    }
}
