import Foundation

/// Importing the user's own ordered lists ("cvv-seed" files).
///
/// Rules:
/// - Order is permanent: each item stores its list position (`user.position`) and the exact typed title (`user.importTitle`).
/// - Idempotent: every entry gets a stable id (`imp-movies-007`); running the import again never duplicates or overwrites.
/// - Safe: a rollback point is made before writing; existing records are never overwritten (only empty position/title/status are filled).
/// - Honest: ambiguous, unreleased or unidentified entries go to a review queue instead of being guessed. Nothing personal
///   (ratings, reviews, dates, notes) is ever invented.
public struct SeedCandidate: Codable, Hashable, Sendable {
    public var title: String
    public var titleAr: String?
    public var year: Int?
    public var kind: MediaKind
    public var note: String
    public init(title: String, titleAr: String? = nil, year: Int?, kind: MediaKind, note: String = "") {
        self.title = title; self.titleAr = titleAr; self.year = year; self.kind = kind; self.note = note
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        title = c.v(.title, ""); titleAr = c.o(.titleAr); year = c.o(.year); kind = c.v(.kind, .movie); note = c.v(.note, "")
    }
}

public struct SeedEntry: Codable, Hashable, Sendable {
    public enum Resolution: String, Codable, Sendable {
        case exact          // identified with certainty
        case context        // ambiguous title, resolved from the list's own order/context (reported)
        case typo           // the typed title had a spelling mistake that was corrected (reported)
        case review         // ambiguous: needs the user's choice
        case unreleased     // not released by the import date (or not verifiable)
        case unidentified   // could not be identified
    }
    public var list: String          // "movies" | "shows"
    public var pos: Int
    public var input: String
    public var kind: MediaKind
    public var title: String
    public var titleAr: String?
    public var year: Int?
    public var release: String?      // yyyy-MM-dd when known
    public var resolution: Resolution
    public var note: String
    public var candidates: [SeedCandidate]

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        list = c.v(.list, "movies"); pos = c.v(.pos, 0); input = c.v(.input, ""); kind = c.v(.kind, .movie)
        title = c.v(.title, ""); titleAr = c.o(.titleAr); year = c.o(.year); release = c.o(.release)
        resolution = c.v(.resolution, .review); note = c.v(.note, ""); candidates = c.v(.candidates, [])
    }
    public init(list: String, pos: Int, input: String, kind: MediaKind, title: String, titleAr: String? = nil, year: Int?, release: String? = nil,
                resolution: Resolution, note: String = "", candidates: [SeedCandidate] = []) {
        self.list = list; self.pos = pos; self.input = input; self.kind = kind; self.title = title; self.titleAr = titleAr
        self.year = year; self.release = release; self.resolution = resolution; self.note = note; self.candidates = candidates
    }
    public var stableID: String { "imp-\(list)-" + String(format: "%03d", pos) }
    public var listKind: MediaKind { list == "shows" ? .tv : .movie }
}

public struct ImportReviewItem: Codable, Hashable, Sendable, Identifiable {
    public enum Reason: String, Codable, Sendable { case ambiguous, unreleased, unidentified, reclassify }
    public var id: String
    public var entry: SeedEntry
    public var reason: Reason
    public var resolved: Bool
    public init(id: String, entry: SeedEntry, reason: Reason, resolved: Bool = false) { self.id = id; self.entry = entry; self.reason = reason; self.resolved = resolved }
}

public struct ImportReportLine: Codable, Hashable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable { case added, alreadyImported, linkedExisting, review, skipped }
    public var id: String
    public var list: String
    public var pos: Int
    public var input: String
    public var title: String
    public var year: Int?
    public var kind: MediaKind
    public var outcome: Outcome
    public var resolution: SeedEntry.Resolution
    public var reclassified: Bool
    public var note: String
}

public struct ImportReport: Codable, Hashable, Sendable {
    public var date: Date
    public var lines: [ImportReportLine]
    public func count(outcome o: ImportReportLine.Outcome) -> Int { lines.filter { $0.outcome == o }.count }
    public func count(resolution r: SeedEntry.Resolution) -> Int { lines.filter { $0.resolution == r }.count }
    public var reclassified: [ImportReportLine] { lines.filter(\.reclassified) }
    /// Entries now in the library (new or already there).
    public var inLibrary: Int { lines.filter { $0.outcome == .added || $0.outcome == .alreadyImported || $0.outcome == .linkedExisting }.count }
}

public enum PersonalImport {
    public enum ImportError: Error, LocalizedError {
        case notSeed, empty
        public var errorDescription: String? {
            switch self {
            case .notSeed: return "ليس ملف قائمة cvv · Not a cvv list file"
            case .empty: return "الملف لا يحتوي عناصر · The file has no entries"
            }
        }
    }

    public static func parse(_ data: Data) throws -> [SeedEntry] {
        guard let j = try? JSONValue.parse(data), j["app"]?.string == "cvv-seed" else { throw ImportError.notSeed }
        var out: [SeedEntry] = []
        for name in ["movies", "shows", "games"] {
            for x in j["lists"]?[name]?.array ?? [] {
                guard var e = try? JSONDecoder().decode(SeedEntry.self, from: x.encoded()) else { continue }
                e.list = name
                if e.pos > 0 && !e.input.isEmpty { out.append(e) }
            }
        }
        if out.isEmpty { throw ImportError.empty }
        return out
    }

    /// Released on or before `today`? Uses the exact date when known, else the year (a past year counts as released).
    public static func isReleased(_ e: SeedEntry, today: Date) -> Bool {
        if let r = e.release, let d = Day.parse(r) { return d <= today }
        guard let y = e.year else { return false }
        return y < Day.cal.component(.year, from: today)
    }

    public struct Plan: Sendable {
        public var add: [MediaItem]                    // new items
        public var fill: [MediaItem]                   // existing items getting an empty position/title/status filled
        public var review: [ImportReviewItem]
        public var report: ImportReport
    }

    static func item(for e: SeedEntry, kind: MediaKind, title: String, titleAr: String?, year: Int?, release: String?, status: TrackStatus?, now: Date) -> MediaItem {
        var m = Metadata(title: title)
        m.localizedTitle = titleAr
        m.releaseDate = release ?? year.map(String.init)
        if e.input != title && e.input != titleAr { m.altTitles = [e.input] }
        var u = UserData(now: now)
        u.status = status
        u.statusChangedAt = status == nil ? nil : now
        u.position = kind == e.listKind ? e.pos : 1000 + e.pos
        u.importTitle = e.input
        u.importList = e.list
        return MediaItem(id: e.stableID, kind: kind, meta: m, user: u)
    }

    static func status(for e: SeedEntry, kind: MediaKind) -> TrackStatus {
        // The user stated: every listed movie was watched; every listed show was completed.
        kind == .tv ? .completed : kind == .game ? .completed : .watched
    }

    public static func plan(_ entries: [SeedEntry], library: [MediaItem], today: Date = Date()) -> Plan {
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var add: [MediaItem] = [], fill: [MediaItem] = [], review: [ImportReviewItem] = [], lines: [ImportReportLine] = []
        var seenNew: [MediaItem] = []
        for e in entries.sorted(by: { ($0.list, $0.pos) < ($1.list, $1.pos) }) {
            func line(_ o: ImportReportLine.Outcome, note: String? = nil) {
                lines.append(ImportReportLine(id: e.stableID, list: e.list, pos: e.pos, input: e.input, title: e.title, year: e.year, kind: e.kind,
                                              outcome: o, resolution: e.resolution, reclassified: e.kind != e.listKind, note: note ?? e.note))
            }
            if byID[e.stableID] != nil { line(.alreadyImported); continue }
            switch e.resolution {
            case .review, .unidentified:
                review.append(ImportReviewItem(id: e.stableID, entry: e, reason: e.resolution == .review ? (e.kind != e.listKind ? .reclassify : .ambiguous) : .unidentified))
                line(.review); continue
            case .unreleased:
                review.append(ImportReviewItem(id: e.stableID, entry: e, reason: .unreleased)); line(.review); continue
            case .exact, .context, .typo:
                break
            }
            // Do not mark something unreleased as watched/completed.
            if !isReleased(e, today: today) {
                var ue = e; ue.resolution = .unreleased
                review.append(ImportReviewItem(id: e.stableID, entry: ue, reason: .unreleased))
                line(.review, note: (e.note.isEmpty ? "" : e.note + " · ") + "not released by \(Day.key(today))"); continue
            }
            let st = status(for: e, kind: e.kind)
            let candidate = item(for: e, kind: e.kind, title: e.title, titleAr: e.titleAr, year: e.year, release: e.release, status: st, now: today)
            // Already in the library under another id (added by hand)? Link it without overwriting anything.
            if var existing = Duplicates.existing(for: candidate, in: library) {
                var changed = false
                if existing.user.position == nil { existing.user.position = candidate.user.position; changed = true }
                if existing.user.importTitle == nil { existing.user.importTitle = e.input; existing.user.importList = e.list; changed = true }
                if existing.user.status == nil { existing.user.status = st; existing.user.statusChangedAt = today; changed = true }
                if changed { fill.append(existing) }
                line(.linkedExisting); continue
            }
            // Same work listed twice in the file: keep the first, report the second.
            if seenNew.contains(where: { Duplicates.same($0, candidate) }) { line(.skipped, note: "duplicate of an earlier entry in the list"); continue }
            seenNew.append(candidate)
            add.append(candidate)
            line(.added)
        }
        return Plan(add: add, fill: fill, review: review, report: ImportReport(date: today, lines: lines))
    }

    /// The single source result that is clearly the same work (title in any language + year ±1 + kind), or nil when none or several match.
    public static func pickMatch(_ hits: [SourceHit], for it: MediaItem) -> SourceHit? {
        let keys = Set(([it.meta.title, it.meta.localizedTitle, it.user.importTitle].compactMap { $0 } + it.meta.altTitles).map(TextNorm.titleKey).filter { !$0.isEmpty })
        let ok = hits.filter { h in
            guard h.kind == it.kind else { return false }
            let hk = Set([h.title, h.originalTitle].compactMap { $0 }.map(TextNorm.titleKey))
            guard !hk.isDisjoint(with: keys) else { return false }
            if let a = h.year, let b = it.year { return abs(a - b) <= 1 }
            return it.year == nil
        }
        // Prefer the exact year when several are within ±1.
        if ok.count > 1, let y = it.year { let exact = ok.filter { $0.year == y }; return exact.count == 1 ? exact[0] : nil }
        return ok.count == 1 ? ok[0] : nil
    }
}

extension Library {
    public var importQueue: [ImportReviewItem] { store.get("importQueue", as: [ImportReviewItem].self) ?? [] }
    public var lastImportReport: ImportReport? { store.get("importReport", as: ImportReport.self) }
    public var profileData: UserProfile { store.get("profile", as: UserProfile.self) ?? UserProfile() }
    public func saveProfile(_ p: UserProfile) throws { var p = p; p.updatedAt = Date(); try store.set("profile", p) }

    /// Applies a personal-list import plan: rollback point first, then new items, filled gaps, queue and report.
    @discardableResult
    public func applyPersonalImport(_ plan: PersonalImport.Plan) throws -> ImportReport {
        try store.makeRollbackPoint()
        try update(plan.add + plan.fill)
        var q = importQueue
        for r in plan.review where !q.contains(where: { $0.id == r.id }) { q.append(r) }
        try store.set("importQueue", q)
        try store.set("importReport", plan.report)
        return plan.report
    }

    /// Resolves a queued entry with the chosen candidate (or the entry itself). `status` nil = add without a status.
    public func resolveImport(_ id: String, candidate: SeedCandidate?, status: TrackStatus?, now: Date = Date()) throws {
        var q = importQueue
        guard let i = q.firstIndex(where: { $0.id == id }) else { return }
        let e = q[i].entry
        if item(id) == nil {
            let c = candidate ?? SeedCandidate(title: e.title, titleAr: e.titleAr, year: e.year, kind: e.kind)
            var it = PersonalImport.item(for: e, kind: c.kind, title: c.title, titleAr: c.titleAr, year: c.year, release: candidate == nil ? e.release : nil, status: status, now: now)
            if let existing = Duplicates.existing(for: it, in: items) {
                var x = existing
                if x.user.position == nil { x.user.position = it.user.position }
                if x.user.importTitle == nil { x.user.importTitle = e.input; x.user.importList = e.list }
                if x.user.status == nil { x.user.status = status }
                try update(x)
            } else {
                it.user.updatedAt = now
                try update(it)
            }
        }
        q[i].resolved = true
        try store.set("importQueue", q)
        if var rep = lastImportReport, let li = rep.lines.firstIndex(where: { $0.id == id }) {
            rep.lines[li].outcome = .added
            if let c = candidate { rep.lines[li].title = c.title; rep.lines[li].year = c.year; rep.lines[li].kind = c.kind; rep.lines[li].reclassified = c.kind != e.listKind }
            try store.set("importReport", rep)
        }
    }

    /// Leaves a queued entry out of the library (it stays in the report as skipped).
    public func skipImport(_ id: String) throws {
        var q = importQueue
        guard let i = q.firstIndex(where: { $0.id == id }) else { return }
        q[i].resolved = true
        try store.set("importQueue", q)
        if var rep = lastImportReport, let li = rep.lines.firstIndex(where: { $0.id == id }) { rep.lines[li].outcome = .skipped; try store.set("importReport", rep) }
    }
}

// MARK: - Year in review

public struct YearRecap: Sendable {
    public let year: Int
    public let moviesWatched: Int, rewatches: Int, episodes: Int, showsCompleted: Int, gamesCompleted: Int
    public let minutesWatched: Int, minutesPlayed: Int
    public let activeDays: Int
    public let busiestMonth: (month: Int, count: Int)?
    public let topRated: [String]          // item ids rated in that year, best first
    public let topGenres: [(name: String, count: Int)]
    public let firstEntry: String?, lastEntry: String?
    public let added: Int
    public let ratingsGiven: Int
    public let averageStars: Double?

    public var isEmpty: Bool { activeDays == 0 && ratingsGiven == 0 && added == 0 }

    public static func compute(year: Int, items: [MediaItem], events: [ActivityEvent]) -> YearRecap {
        let cal = Day.cal
        let ev = events.filter { cal.component(.year, from: $0.date) == year }.sorted { $0.date < $1.date }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var months: [Int: Int] = [:]
        for e in ev { months[cal.component(.month, from: e.date), default: 0] += 1 }
        let ratedThisYear = items.filter { it in it.user.ratingDate.map { cal.component(.year, from: $0) == year } ?? false && it.user.rating != nil }
        let finishedIDs = Set(ev.filter { $0.kind == .watch || $0.kind == .complete || $0.kind == .episode }.map(\.itemID))
        var g: [String: Int] = [:]
        for id in finishedIDs { for x in byID[id]?.meta.genres ?? [] { g[x, default: 0] += 1 } }
        let stars = ratedThisYear.compactMap(\.user.stars)
        return YearRecap(
            year: year,
            moviesWatched: ev.filter { $0.kind == .watch }.count,
            rewatches: ev.filter { $0.kind == .watch && $0.rewatch }.count,
            episodes: ev.filter { $0.kind == .episode }.count,
            showsCompleted: ev.filter { $0.kind == .complete && byID[$0.itemID]?.kind == .tv }.count,
            gamesCompleted: ev.filter { $0.kind == .complete && byID[$0.itemID]?.kind == .game }.count,
            minutesWatched: ev.filter { $0.kind == .watch || $0.kind == .episode }.reduce(0) { $0 + ($1.minutes ?? byID[$1.itemID]?.meta.runtime ?? 0) },
            minutesPlayed: ev.filter { $0.kind == .play }.reduce(0) { $0 + ($1.minutes ?? 0) },
            activeDays: Set(ev.map { Day.key($0.date) }).count,
            busiestMonth: months.max { $0.value < $1.value }.map { ($0.key, $0.value) },
            topRated: ratedThisYear.sorted { ($0.user.rating ?? 0) > ($1.user.rating ?? 0) }.prefix(10).map(\.id),
            topGenres: g.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) },
            firstEntry: ev.first?.itemID, lastEntry: ev.last?.itemID,
            added: items.filter { cal.component(.year, from: $0.user.addedAt) == year }.count,
            ratingsGiven: ratedThisYear.count,
            averageStars: stars.isEmpty ? nil : (stars.reduce(0, +) / Double(stars.count) * 10).rounded() / 10)
    }
}
