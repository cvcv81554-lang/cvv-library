import Foundation

/// The library service: one place for every write, used by the app and by the tests.
/// Holds the in-memory copy, persists every change to the Store immediately, never deletes without an explicit call.
public final class Library: @unchecked Sendable {
    public let store: Store
    public private(set) var items: [MediaItem] = []
    public private(set) var events: [ActivityEvent] = []
    public private(set) var lists: [CustomList] = []
    public private(set) var goals: [Goal] = []
    public var intelligence: IntelligenceState
    public var schema: RatingSchema
    private var eventsByItem: [String: [ActivityEvent]] = [:]

    public init(store: Store) {
        self.store = store
        intelligence = store.get("intelligence", as: IntelligenceState.self) ?? IntelligenceState()
        schema = store.get("ratingSchema", as: RatingSchema.self) ?? .default
        reload()
    }

    public func reload() {
        items = store.loadItems()
        events = store.loadEvents()
        lists = store.get("lists", as: [CustomList].self) ?? []
        goals = store.get("goals", as: [Goal].self) ?? []
        intelligence = store.get("intelligence", as: IntelligenceState.self) ?? intelligence
        reindex()
    }
    private func reindex() { eventsByItem = Dictionary(grouping: events, by: \.itemID) }

    public func item(_ id: String) -> MediaItem? { items.first { $0.id == id } }
    public func events(for id: String) -> [ActivityEvent] { eventsByItem[id] ?? [] }

    // MARK: Items

    public enum AddResult: Equatable { case added(String), duplicate(String) }

    /// Adds an item unless the same work is already there (returns the existing id instead).
    @discardableResult
    public func add(_ item: MediaItem, status: TrackStatus? = nil, now: Date = Date()) throws -> AddResult {
        if let dup = Duplicates.existing(for: item, in: items) { return .duplicate(dup.id) }
        var it = item
        if it.id.hasPrefix("cand-") { it.id = UUID().uuidString }
        it.user.addedAt = now; it.user.updatedAt = now
        if let s = status { Tracking.setStatus(&it, s, now: now) }
        try store.save([it])
        items.append(it)
        return .added(it.id)
    }

    public func update(_ item: MediaItem) throws {
        try store.save([item])
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item } else { items.append(item) }
    }
    public func update(_ batch: [MediaItem]) throws {
        try store.save(batch)
        for it in batch { if let i = items.firstIndex(where: { $0.id == it.id }) { items[i] = it } else { items.append(it) } }
    }
    public func mutate(_ id: String, now: Date = Date(), _ body: (inout MediaItem) -> Void) throws {
        guard var it = item(id) else { return }
        body(&it); it.user.updatedAt = now
        try update(it)
    }

    /// Explicit, user-confirmed deletion (with the item's activity and list entries).
    public func delete(_ ids: [String]) throws {
        try store.deleteItems(ids)
        let set = Set(ids)
        items.removeAll { set.contains($0.id) }
        events.removeAll { set.contains($0.itemID) }
        for i in lists.indices { lists[i].itemIDs.removeAll { set.contains($0) } }
        try store.set("lists", lists)
        reindex()
    }

    /// Merges a duplicate into a kept item: personal data and activity move over; nothing is lost.
    public func mergeDuplicate(keep: String, remove: String, now: Date = Date()) throws {
        guard var k = item(keep), let r = item(remove) else { return }
        k.meta = MetadataMerge.fillGaps(k.meta, with: r.meta)
        k.user = k.user.updatedAt >= r.user.updatedAt ? Backup.mergeUser(newer: k.user, older: r.user) : Backup.mergeUser(newer: r.user, older: k.user)
        k.user.updatedAt = now
        let moved = events(for: remove).map { e -> ActivityEvent in var e = e; e.itemID = keep; return e }
        try store.saveEvents(moved)
        for i in lists.indices { lists[i].itemIDs = lists[i].itemIDs.map { $0 == remove ? keep : $0 }; var seen = Set<String>(); lists[i].itemIDs = lists[i].itemIDs.filter { seen.insert($0).inserted } }
        try store.set("lists", lists)
        try update(k)
        try store.deleteItems([remove])
        items.removeAll { $0.id == remove }
        events = store.loadEvents(); reindex()
    }

    // MARK: Activity

    public func log(_ e: [ActivityEvent]) throws {
        try store.saveEvents(e)
        for x in e { if let i = events.firstIndex(where: { $0.id == x.id }) { events[i] = x } else { events.append(x) } }
        events.sort { $0.date < $1.date }
        reindex()
    }
    public func removeEvents(_ ids: [String]) throws {
        try store.deleteEvents(ids)
        let s = Set(ids); events.removeAll { s.contains($0.id) }; reindex()
    }

    /// Movie viewing (first viewing ⇒ watched; later ⇒ rewatch).
    public func logViewing(_ id: String, date: Date, note: String = "", mood: String = "", with people: [String] = [], now: Date = Date()) throws {
        guard var it = item(id) else { return }
        let e = MovieTracker.logViewing(&it, existing: events(for: id), date: date, note: note, mood: mood, with: people, now: now)
        try update(it); try log([e])
    }

    /// Marks a single episode watched (adds a dated event) or unwatched (removes its events). Updates the show status.
    public func setEpisode(_ id: String, _ key: EpisodeKey, watched: Bool, date: Date = Date(), now: Date = Date()) throws {
        guard var it = item(id) else { return }
        if watched {
            let already = events(for: id).contains { $0.kind == .episode && $0.episodeKey == key }
            let rewatching = it.user.status == .rewatching
            if !already || rewatching {
                try log(TVTracker.events(for: [key], itemID: id, meta: it.meta, date: date))
            }
        } else {
            try removeEvents(events(for: id).filter { $0.kind == .episode && $0.episodeKey == key }.map(\.id))
        }
        try syncShowStatus(&it, now: now)
    }

    /// Applies a confirmed "mark season / show watched" preview.
    public func markEpisodes(_ id: String, keys: [EpisodeKey], date: Date, now: Date = Date()) throws {
        guard var it = item(id), !keys.isEmpty else { return }
        try log(TVTracker.events(for: keys, itemID: id, meta: it.meta, date: date))
        try syncShowStatus(&it, now: now)
    }

    func syncShowStatus(_ it: inout MediaItem, now: Date) throws {
        let pg = TVTracker.progress(it.meta, events: events(for: it.id), today: now)
        let ended = ["ended", "canceled", "cancelled"].contains((it.meta.airStatus ?? "").lowercased())
        if pg.total > 0 && pg.remaining == 0 && ended && it.user.status != .completed && it.user.status != .dropped {
            Tracking.setStatus(&it, .completed, now: now)
            try log([ActivityEvent(itemID: it.id, kind: .complete, date: now)])
        } else if !pg.watched.isEmpty && (it.user.status == nil || it.user.status == .planning) {
            Tracking.setStatus(&it, .watching, now: now)
        }
        it.user.updatedAt = now
        try update(it)
    }

    public func logPlay(_ id: String, minutes: Int, date: Date, platform: String?, note: String = "", now: Date = Date()) throws {
        guard var it = item(id) else { return }
        let e = GameTracker.logSession(&it, minutes: minutes, date: date, platform: platform, note: note, now: now)
        try update(it); try log([e])
    }
    public func completeGame(_ id: String, hundred: Bool, date: Date, now: Date = Date()) throws {
        guard var it = item(id) else { return }
        let e = GameTracker.complete(&it, hundredPercent: hundred, date: date, now: now)
        try update(it); try log([e])
    }

    /// Status change; finishing a show/game also writes a "complete" journal event.
    public func setStatus(_ id: String, _ s: TrackStatus?, now: Date = Date()) throws {
        guard var it = item(id) else { return }
        let wasDone = it.isDone
        Tracking.setStatus(&it, s, now: now)
        try update(it)
        if !wasDone, let s, (s == .completed || s == .completed100), it.kind != .movie { try log([ActivityEvent(itemID: id, kind: .complete, date: now)]) }
    }

    // MARK: Ratings

    public func rate(_ id: String, overall: Double?, criteria: [String: Double], now: Date = Date()) throws {
        guard var it = item(id) else { return }
        RatingEngine.rate(&it, overall: overall, criteria: criteria, schema: schema, now: now)
        try update(it)
        if let r = it.user.rating { Predictor.record(rating: r, for: it, state: &intelligence); try saveIntelligence() }
    }
    public func saveSchema() throws { try store.set("ratingSchema", schema) }

    // MARK: Lists & goals

    public func saveLists() throws { try store.set("lists", lists) }
    public func upsert(_ l: CustomList) throws {
        if let i = lists.firstIndex(where: { $0.id == l.id }) { lists[i] = l } else { lists.append(l) }
        try saveLists()
    }
    public func deleteList(_ id: String) throws { lists.removeAll { $0.id == id }; try saveLists() }
    /// Items of a list: manual entries in order, then (if it has a rule) matching items not already listed.
    public func listItems(_ l: CustomList) -> [MediaItem] {
        var out = l.itemIDs.compactMap { item($0) }
        if let r = l.rule {
            var f = r; if let c = l.category { f.kinds = [c] }
            let have = Set(out.map(\.id))
            out += f.apply(items).filter { !have.contains($0.id) }
        }
        return out
    }
    public func upsert(_ g: Goal) throws {
        if let i = goals.firstIndex(where: { $0.id == g.id }) { goals[i] = g } else { goals.append(g) }
        try store.set("goals", goals)
    }
    public func deleteGoal(_ id: String) throws { goals.removeAll { $0.id == id }; try store.set("goals", goals) }

    // MARK: Intelligence

    public func saveIntelligence() throws { try store.set("intelligence", intelligence) }
    public func profile(now: Date = Date()) -> TasteProfile { TasteEngine.build(items: items, events: events, state: intelligence, now: now) }
    /// Clears what the engine learned. The library, ratings, lists and history are untouched.
    public func resetIntelligence() throws { intelligence = IntelligenceState(); try saveIntelligence() }

    public func feedback(_ it: MediaItem, _ action: RecFeedback.Action, value: Double? = nil, now: Date = Date()) throws {
        let key = it.id.hasPrefix("cand-") ? (it.meta.ids.map { "\($0.key):\($0.value)" }.first ?? it.id) : it.id
        let feats = Features.of(it).filter { $0.value >= 0.8 && !$0.key.hasPrefix("kind:") }.map(\.key).sorted().prefix(10)
        intelligence.feedback.append(RecFeedback(key: key, action: action, value: value, features: Array(feats), date: now))
        if intelligence.feedback.count > 5000 { intelligence.feedback.removeFirst(intelligence.feedback.count - 5000) }
        try saveIntelligence()
    }

    // MARK: Discovery cache (source hits shown in Discover; never part of the library)

    public var discoveryCache: [SourceHit] { store.get("discoveryCache", as: [SourceHit].self) ?? [] }
    public func setDiscoveryCache(_ hits: [SourceHit]) throws {
        var seen = Set<String>()
        try store.set("discoveryCache", Array(hits.filter { seen.insert($0.id).inserted }.prefix(1500)))
        try store.set("discoveryCacheDate", Date())
    }
    public var discoveryCacheDate: Date? { store.get("discoveryCacheDate", as: Date.self) }

    // MARK: Backup

    public func exportBackup(settings: [String: JSONValue], now: Date = Date()) throws -> Data {
        let intel = (try? JSONValue.parse(Store.encoder.encode(intelligence)))?.object ?? [:]
        var extras: [String: JSONValue] = [:]
        for k in ["profile", "importQueue", "importReport"] { if let v = store.getRaw(k) { extras[k] = v } }
        return try Backup.export(items: store.rawDocuments("items"), events: store.rawDocuments("events"), lists: lists, goals: goals,
                                 settings: settings, intelligence: intel, extras: extras, now: now)
    }
    public func planImport(_ data: Data) throws -> Backup.Plan {
        Backup.plan(try Backup.parse(data), local: items, localEvents: events, localLists: lists, localGoals: goals)
    }
    public func applyImport(_ plan: Backup.Plan, mergeIntelligence: Bool = true) throws -> Backup.Report {
        let report = try store.apply(plan)
        if mergeIntelligence, !plan.payload.intelligence.isEmpty,
           let inc = try? Store.decoder.decode(IntelligenceState.self, from: JSONValue.object(plan.payload.intelligence).encoded()) {
            var st = intelligence
            let have = Set(st.feedback.map { "\($0.key)|\($0.action.rawValue)|\($0.date.timeIntervalSince1970)" })
            st.feedback += inc.feedback.filter { !have.contains("\($0.key)|\($0.action.rawValue)|\($0.date.timeIntervalSince1970)") }
            for (k, v) in inc.memory where st.memory[k] == nil || v.confirmation != .unconfirmed { st.memory[k] = v }
            st.dismissedArchetypes = Array(Set(st.dismissedArchetypes + inc.dismissedArchetypes))
            st.excludedItems = Array(Set(st.excludedItems + inc.excludedItems))
            intelligence = st
            try store.set("intelligence", intelligence)
        }
        reload()
        return report
    }
    public func rollback() throws { try store.rollback(); reload() }
}
