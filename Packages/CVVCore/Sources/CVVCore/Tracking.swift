import Foundation

// MARK: - Dates

public enum Day {
    public static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; c.firstWeekday = 7; return c }()
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"; return f
    }()
    public static func key(_ d: Date) -> String { fmt.string(from: d) }
    public static func parse(_ s: String?) -> Date? { s.flatMap { fmt.date(from: String($0.prefix(10))) } }
    public static func start(_ d: Date) -> Date { cal.startOfDay(for: d) }
}

// MARK: - TV progress (Show → Seasons → Episodes)

public struct TVProgress: Sendable, Equatable {
    public var watched: Set<EpisodeKey>
    public var total: Int                 // aired regular episodes (season 0 = specials are excluded)
    public var lastWatched: EpisodeKey?
    public var next: EpisodeKey?          // first unwatched aired episode, in order — never skips
    public var remaining: Int
    public var percent: Double
    public var seasons: [Int: (watched: Int, total: Int)]
    public static func == (a: TVProgress, b: TVProgress) -> Bool { a.watched == b.watched && a.total == b.total && a.next == b.next }
}

public enum TVTracker {
    /// Regular, already-aired episodes in order. Episodes without an air date count as aired
    /// only if a later episode in the same show has aired (sources often leave old dates empty).
    public static func airedEpisodes(_ meta: Metadata, today: Date = Date()) -> [EpisodeMeta] {
        let all = meta.allEpisodes.filter { $0.season > 0 }
        if !all.contains(where: { $0.airDate != nil }) { return all }   // manual entries / sources without dates
        let todayKey = Day.key(today)
        let lastAiredIndex = all.lastIndex { ($0.airDate ?? "9999") <= todayKey }
        return all.enumerated().filter { i, e in
            if let a = e.airDate { return a <= todayKey }
            return lastAiredIndex.map { i < $0 } ?? false
        }.map(\.element)
    }

    public static func watchedKeys(_ events: [ActivityEvent]) -> Set<EpisodeKey> {
        Set(events.filter { $0.kind == .episode }.compactMap(\.episodeKey))
    }

    public static func progress(_ meta: Metadata, events: [ActivityEvent], today: Date = Date()) -> TVProgress {
        let aired = airedEpisodes(meta, today: today)
        let watched = watchedKeys(events)
        let keys = aired.map { EpisodeKey(season: $0.season, number: $0.number) }
        let next = keys.first { !watched.contains($0) }
        let last = events.filter { $0.kind == .episode && $0.episodeKey != nil }.max { $0.date < $1.date }?.episodeKey
        var seasons: [Int: (watched: Int, total: Int)] = [:]
        for k in keys {
            var s = seasons[k.season] ?? (0, 0); s.total += 1
            if watched.contains(k) { s.watched += 1 }
            seasons[k.season] = s
        }
        let done = keys.filter { watched.contains($0) }.count
        return TVProgress(watched: watched, total: keys.count, lastWatched: last, next: next, remaining: keys.count - done,
                          percent: keys.isEmpty ? 0 : Double(done) / Double(keys.count) * 100, seasons: seasons)
    }

    /// Episodes that "mark season/show as watched" would add — shown to the user before confirming.
    public static func preview(markSeason season: Int?, meta: Metadata, events: [ActivityEvent], today: Date = Date()) -> [EpisodeKey] {
        let watched = watchedKeys(events)
        return airedEpisodes(meta, today: today).filter { season == nil || $0.season == season }
            .map { EpisodeKey(season: $0.season, number: $0.number) }.filter { !watched.contains($0) }
    }

    /// New episode events for a confirmed preview. Dated `date`; each gets its runtime.
    public static func events(for keys: [EpisodeKey], itemID: String, meta: Metadata, date: Date) -> [ActivityEvent] {
        let rt = Dictionary(meta.allEpisodes.map { (EpisodeKey(season: $0.season, number: $0.number), $0.runtime) }, uniquingKeysWith: { a, _ in a })
        return keys.map { ActivityEvent(itemID: itemID, kind: .episode, date: date, minutes: (rt[$0] ?? nil) ?? meta.runtime, season: $0.season, episode: $0.number) }
    }

    /// Upcoming (not yet aired) episodes with a known date.
    public static func upcoming(_ meta: Metadata, today: Date = Date()) -> [EpisodeMeta] {
        let t = Day.key(today)
        return meta.allEpisodes.filter { ($0.airDate ?? "") > t }.sorted { ($0.airDate ?? "") < ($1.airDate ?? "") }
    }

    /// Show rating suggestion from episode ratings (shown separately; never overwrites the user's own show rating).
    public static func averageEpisodeRating(_ user: UserData) -> Double? {
        let r = user.episodeNotes.values.compactMap(\.rating)
        return r.isEmpty ? nil : r.reduce(0, +) / Double(r.count)
    }
}

// MARK: - Movies

public enum MovieTracker {
    public static func viewings(_ events: [ActivityEvent]) -> [ActivityEvent] {
        events.filter { $0.kind == .watch }.sorted { $0.date < $1.date }
    }
    public static func rewatchCount(_ events: [ActivityEvent]) -> Int { max(0, viewings(events).count - 1) }

    /// Logging a viewing: first viewing ⇒ status watched; later ones ⇒ rewatched and flagged as rewatch.
    public static func logViewing(_ item: inout MediaItem, existing: [ActivityEvent], date: Date, note: String = "", mood: String = "", with: [String] = [], now: Date = Date()) -> ActivityEvent {
        let isRewatch = !viewings(existing).isEmpty
        let ev = ActivityEvent(itemID: item.id, kind: .watch, date: date, minutes: item.meta.runtime, rewatch: isRewatch, note: note, mood: mood, watchedWith: with)
        Tracking.setStatus(&item, isRewatch ? .rewatched : .watched, now: now)
        return ev
    }
}

// MARK: - Games

public enum GameTracker {
    public static func sessionMinutes(_ events: [ActivityEvent]) -> Int {
        events.filter { $0.kind == .play }.reduce(0) { $0 + ($1.minutes ?? 0) }
    }
    public static func totalMinutes(_ item: MediaItem, events: [ActivityEvent]) -> Int {
        (item.user.game?.baselineMinutes ?? 0) + sessionMinutes(events)
    }
    public static func logSession(_ item: inout MediaItem, minutes: Int, date: Date, platform: String?, note: String = "", now: Date = Date()) -> ActivityEvent {
        var g = item.user.game ?? GameProgress()
        if g.startDate == nil { g.startDate = date }
        if let p = platform, !p.isEmpty { g.platform = p }
        item.user.game = g
        if let s = item.user.status, s.isPlanned || s == .onHold { Tracking.setStatus(&item, .playing, now: now) }
        else if item.user.status == nil { Tracking.setStatus(&item, .playing, now: now) }
        item.user.updatedAt = now
        return ActivityEvent(itemID: item.id, kind: .play, date: date, minutes: max(0, minutes), platform: platform ?? g.platform, note: note)
    }
    /// Marks completion: stores the date, keeps a "complete" event in the journal, bumps replays when replaying.
    public static func complete(_ item: inout MediaItem, hundredPercent: Bool, date: Date, now: Date = Date()) -> ActivityEvent {
        var g = item.user.game ?? GameProgress()
        if item.user.status == .replaying { g.replayCount += 1 }
        g.completionDate = date; g.mainStoryDone = true
        if hundredPercent { g.completionPercent = 100 }
        item.user.game = g
        Tracking.setStatus(&item, hundredPercent ? .completed100 : .completed, now: now)
        return ActivityEvent(itemID: item.id, kind: .complete, date: date)
    }
}

public enum Tracking {
    public static func setStatus(_ item: inout MediaItem, _ s: TrackStatus?, now: Date = Date()) {
        if item.user.status != s { item.user.statusChangedAt = now }
        item.user.status = s
        item.user.updatedAt = now
    }
}

// MARK: - Ratings

public struct Criterion: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var nameAr: String
    public var weight: Double
    public init(id: String, name: String, nameAr: String, weight: Double = 1) { self.id = id; self.name = name; self.nameAr = nameAr; self.weight = weight }
}

/// Rating criteria per category. The user may rename, reweight, add or remove criteria.
public struct RatingSchema: Codable, Hashable, Sendable {
    public var movie: [Criterion]
    public var tv: [Criterion]
    public var game: [Criterion]
    public func criteria(_ k: MediaKind) -> [Criterion] { k == .movie ? movie : k == .tv ? tv : game }
    public mutating func set(_ k: MediaKind, _ c: [Criterion]) { switch k { case .movie: movie = c; case .tv: tv = c; case .game: game = c } }

    public static let `default` = RatingSchema(
        movie: [Criterion(id: "story", name: "Story", nameAr: "القصة"), Criterion(id: "acting", name: "Acting", nameAr: "التمثيل"),
                Criterion(id: "direction", name: "Direction", nameAr: "الإخراج"), Criterion(id: "visuals", name: "Visuals", nameAr: "الصورة"),
                Criterion(id: "music", name: "Music", nameAr: "الموسيقى"), Criterion(id: "impact", name: "Impact", nameAr: "الأثر")],
        tv: [Criterion(id: "story", name: "Story", nameAr: "القصة"), Criterion(id: "characters", name: "Characters", nameAr: "الشخصيات"),
             Criterion(id: "acting", name: "Acting", nameAr: "التمثيل"), Criterion(id: "pacing", name: "Pacing", nameAr: "الإيقاع"),
             Criterion(id: "ending", name: "Ending", nameAr: "النهاية"), Criterion(id: "rewatch", name: "Rewatchability", nameAr: "قابلية الإعادة")],
        game: [Criterion(id: "story", name: "Story", nameAr: "القصة"), Criterion(id: "gameplay", name: "Gameplay", nameAr: "أسلوب اللعب"),
               Criterion(id: "characters", name: "Characters", nameAr: "الشخصيات"), Criterion(id: "world", name: "World Design", nameAr: "تصميم العالم"),
               Criterion(id: "graphics", name: "Graphics", nameAr: "الرسوم"), Criterion(id: "soundtrack", name: "Soundtrack", nameAr: "الموسيقى التصويرية"),
               Criterion(id: "sound", name: "Sound Design", nameAr: "تصميم الصوت"), Criterion(id: "performance", name: "Performance", nameAr: "الأداء التقني"),
               Criterion(id: "replay", name: "Replayability", nameAr: "قابلية الإعادة"), Criterion(id: "overall", name: "Overall Experience", nameAr: "التجربة الكاملة")]
    )
}

public enum RatingEngine {
    /// Clamp to 0–10 and snap to half points.
    public static func snap(_ v: Double) -> Double { (min(10, max(0, v)) * 2).rounded() / 2 }

    /// Weighted score of the rated criteria with the given weights (unrated criteria are ignored).
    public static func weighted(_ values: [String: Double], schema: [Criterion]) -> Double? {
        var sum = 0.0, w = 0.0
        for c in schema where c.weight > 0 { if let v = values[c.id] { sum += v * c.weight; w += c.weight } }
        return w > 0 ? (sum / w * 100).rounded() / 100 : nil
    }

    /// Sets a rating. The previous one goes to history unchanged; the weighted score is computed with today's weights.
    public static func rate(_ item: inout MediaItem, overall: Double?, criteria: [String: Double], schema: RatingSchema, now: Date = Date()) {
        let crit = criteria.mapValues(snap)
        let o = overall.map(snap)
        if o == item.user.rating && crit == item.user.criteria { return }
        let w = weighted(crit, schema: schema.criteria(item.kind))
        item.user.ratingHistory.append(RatingRecord(date: now, overall: o, criteria: crit, weighted: w))
        if item.user.ratingHistory.count > 50 { item.user.ratingHistory.removeFirst(item.user.ratingHistory.count - 50) }
        item.user.rating = o          // the overall rating is always the user's own; criteria never set it
        item.user.criteria = crit
        item.user.ratingDate = now
        item.user.updatedAt = now
    }

    /// What the criteria give with the *current* weights. Shown next to the original rating when they differ —
    /// the stored rating is never rewritten when the formula changes.
    public static func recalculated(_ item: MediaItem, schema: RatingSchema) -> (value: Double, differs: Bool)? {
        guard let w = weighted(item.user.criteria, schema: schema.criteria(item.kind)) else { return nil }
        let stored = item.user.ratingHistory.last?.weighted
        return (w, stored.map { abs($0 - w) >= 0.05 } ?? false)
    }
}

// MARK: - Duplicates

public enum Duplicates {
    /// Two items are the same work when they share a source ID, or (same kind) the same title key and years within 1.
    /// Different years further apart = different editions/remakes: never merged automatically.
    public static func same(_ a: MediaItem, _ b: MediaItem) -> Bool {
        guard a.kind == b.kind, a.id != b.id else { return false }
        for (k, v) in a.meta.ids where !v.isEmpty && b.meta.ids[k] == v { return true }
        let ta = titleKeys(a), tb = titleKeys(b)
        guard !ta.isDisjoint(with: tb) else { return false }
        if let ya = a.year, let yb = b.year { return abs(ya - yb) <= 1 }
        return a.year == nil && b.year == nil
    }
    static func titleKeys(_ it: MediaItem) -> Set<String> {
        Set(([it.meta.title, it.meta.originalTitle, it.meta.localizedTitle].compactMap { $0 }).map(TextNorm.titleKey).filter { !$0.isEmpty })
    }
    /// Groups of likely duplicates in the library.
    public static func groups(_ items: [MediaItem]) -> [[MediaItem]] {
        var byKey: [String: [Int]] = [:]
        for (i, it) in items.enumerated() {
            for t in titleKeys(it) { byKey["\(it.kind.rawValue)|\(t)", default: []].append(i) }
            for (k, v) in it.meta.ids where !v.isEmpty { byKey["\(it.kind.rawValue)|\(k):\(v)", default: []].append(i) }
        }
        var parent = Array(items.indices)
        func find(_ x: Int) -> Int { var x = x; while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }; return x }
        for idx in byKey.values where idx.count > 1 {
            for j in idx.dropFirst() where same(items[idx[0]], items[j]) { parent[find(j)] = find(idx[0]) }
        }
        var g: [Int: [MediaItem]] = [:]
        for i in items.indices { g[find(i), default: []].append(items[i]) }
        return g.values.filter { $0.count > 1 }.sorted { $0[0].title < $1[0].title }
    }
    /// Finds an existing item that is the same work as `candidate` (used before adding).
    public static func existing(for candidate: MediaItem, in items: [MediaItem]) -> MediaItem? {
        items.first { same($0, candidate) }
    }
}

// MARK: - Batch editing

public struct BatchEdit: Sendable {
    public var status: TrackStatus?
    public var addTags: [String] = []
    public var removeTags: [String] = []
    public var favorite: Bool?
    public var hidden: Bool?
    public init() {}

    /// Applies to every item. Statuses that don't belong to an item's kind are skipped for that item.
    public func apply(to items: [MediaItem], now: Date = Date()) -> [MediaItem] {
        items.map { it in
            var it = it
            if let s = status, TrackStatus.options(for: it.kind).contains(s) { Tracking.setStatus(&it, s, now: now) }
            var tags = it.user.tags
            for t in addTags where !tags.contains(t) { tags.append(t) }
            tags.removeAll { removeTags.contains($0) }
            it.user.tags = tags
            if let f = favorite { it.user.favorite = f }
            if let h = hidden { it.user.hidden = h }
            it.user.updatedAt = now
            return it
        }
    }
}
