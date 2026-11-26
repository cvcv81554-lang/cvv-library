import Foundation

// MARK: - Statistics (always computed from stored records — nothing estimated)

public struct Count: Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let count: Int
    public let avgRating: Double?
}

public struct Stats: Sendable {
    // Movies
    public var moviesWatched = 0, movieMinutes = 0, movieRewatches = 0, movieViewings = 0
    public var movieAvgRating: Double?
    // TV
    public var showsTotal = 0, showsCompleted = 0, showsAbandoned = 0, episodesWatched = 0, tvMinutes = 0
    public var topEpisodes: [(itemID: String, key: EpisodeKey, rating: Double)] = []
    public var topSeasons: [(itemID: String, season: Int, rating: Double)] = []
    // Games
    public var gamesTotal = 0, gamesCompleted = 0, gamesHundred = 0, playMinutes = 0, platinums = 0, backlogSize = 0
    public var avgCompletion: Double?
    public var platforms: [Count] = []
    public var developers: [Count] = []
    // Shared
    public var genres: [Count] = []
    public var directors: [Count] = []
    public var actors: [Count] = []
    public var themes: [Count] = []
    public var ratingDistribution: [Double: Int] = [:]   // 0, 0.5, … 10
    public var byKind: [MediaKind: Int] = [:]
    public var byMonth: [String: Int] = [:]               // yyyy-MM → activity events
    public var byWeekday: [Int: Int] = [:]                // 1 = Sunday … 7 = Saturday
    public var totalEvents = 0
    public var totalMinutes: Int { movieMinutes + tvMinutes + playMinutes }
}

public enum StatsEngine {
    /// `year` limits activity-based numbers (viewings, episodes, playtime, months) to that year; library-based numbers stay whole.
    public static func compute(items: [MediaItem], events: [ActivityEvent], year: Int? = nil) -> Stats {
        var s = Stats()
        let cal = Day.cal
        let ev = year.map { y in events.filter { cal.component(.year, from: $0.date) == y } } ?? events
        let byItem = Dictionary(grouping: ev, by: \.itemID)
        let itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let visible = items.filter { !$0.user.hidden }

        // Activity
        s.totalEvents = ev.count
        for e in ev {
            let k = String(Day.key(e.date).prefix(7))
            s.byMonth[k, default: 0] += 1
            s.byWeekday[cal.component(.weekday, from: e.date), default: 0] += 1
            switch e.kind {
            case .watch:
                s.movieViewings += 1; if e.rewatch { s.movieRewatches += 1 }
                s.movieMinutes += e.minutes ?? itemsByID[e.itemID]?.meta.runtime ?? 0
            case .episode:
                s.episodesWatched += 1
                s.tvMinutes += e.minutes ?? itemsByID[e.itemID]?.meta.runtime ?? 0
            case .play: s.playMinutes += e.minutes ?? 0
            default: break
            }
        }
        if year == nil { s.playMinutes += visible.filter { $0.kind == .game }.reduce(0) { $0 + ($1.user.game?.baselineMinutes ?? 0) } }

        // Library
        let scope = year == nil ? visible : visible.filter { byItem[$0.id] != nil }
        for it in scope {
            s.byKind[it.kind, default: 0] += 1
            if let r = it.user.rating { s.ratingDistribution[RatingEngine.snap(r), default: 0] += 1 }
            switch it.kind {
            case .movie: if it.isDone { s.moviesWatched += 1 }
            case .tv:
                s.showsTotal += 1
                if it.user.status == .completed { s.showsCompleted += 1 }
                if it.user.status?.isStopped == true { s.showsAbandoned += 1 }
                for (k, n) in it.user.episodeNotes { if let r = n.rating, let key = EpisodeKey(k) { s.topEpisodes.append((it.id, key, r)) } }
                for (k, r) in it.user.seasonRatings { if let n = Int(k) { s.topSeasons.append((it.id, n, r)) } }
            case .game:
                s.gamesTotal += 1
                if it.user.status == .completed || it.user.status == .completed100 { s.gamesCompleted += 1 }
                if it.user.status == .completed100 { s.gamesHundred += 1 }
                if it.user.game?.platinum == true { s.platinums += 1 }
                if it.user.status == .backlog || it.user.status == .wishlist { s.backlogSize += 1 }
            }
        }
        let rated = scope.compactMap { it -> Double? in it.kind == .movie ? it.user.rating : nil }
        s.movieAvgRating = rated.isEmpty ? nil : (rated.reduce(0, +) / Double(rated.count) * 10).rounded() / 10
        let comp = scope.filter { $0.kind == .game }.compactMap { $0.user.game?.completionPercent }
        s.avgCompletion = comp.isEmpty ? nil : (comp.reduce(0, +) / Double(comp.count)).rounded()
        s.topEpisodes = Array(s.topEpisodes.sorted { $0.rating > $1.rating }.prefix(10))
        s.topSeasons = Array(s.topSeasons.sorted { $0.rating > $1.rating }.prefix(10))

        func tally(_ pick: (MediaItem) -> [String], only: (MediaItem) -> Bool = { _ in true }) -> [Count] {
            var acc: [String: (Int, Double, Int)] = [:]
            for it in scope where only(it) {
                for n in Set(pick(it)) where !n.isEmpty {
                    var e = acc[n] ?? (0, 0, 0); e.0 += 1
                    if let r = it.user.rating { e.1 += r; e.2 += 1 }
                    acc[n] = e
                }
            }
            return acc.map { Count(name: $0.key, count: $0.value.0, avgRating: $0.value.2 > 0 ? ($0.value.1 / Double($0.value.2) * 10).rounded() / 10 : nil) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : ($0.avgRating ?? 0) > ($1.avgRating ?? 0) }
        }
        let engaged: (MediaItem) -> Bool = { $0.isDone || $0.user.status?.isActive == true || $0.user.rating != nil }
        s.genres = Array(tally({ $0.meta.genres }, only: engaged).prefix(15))
        s.themes = Array(tally({ Concepts.of($0.meta).filter { !Concepts.isBroad($0) }.map { Concepts.labels[$0]?.en ?? $0 } }, only: engaged).prefix(15))
        s.directors = Array(tally({ $0.meta.people(.director) + $0.meta.people(.creator) }, only: engaged).prefix(15))
        s.actors = Array(tally({ $0.meta.credits.filter { $0.role == .cast && ($0.order ?? 99) < 6 }.map(\.name) }, only: engaged).prefix(15))
        s.developers = Array(tally({ $0.meta.people(.developer) }, only: { $0.kind == .game && engaged($0) }).prefix(15))
        s.platforms = Array(tally({ [$0.user.game?.platform].compactMap { $0 } }, only: { $0.kind == .game }).prefix(10))
        return s
    }

    /// Year-over-year comparison of the main activity numbers.
    public static func compareYears(items: [MediaItem], events: [ActivityEvent], _ a: Int, _ b: Int) -> [(labelAr: String, labelEn: String, a: Int, b: Int)] {
        let x = compute(items: items, events: events, year: a), y = compute(items: items, events: events, year: b)
        return [("مشاهدات أفلام", "Movie viewings", x.movieViewings, y.movieViewings),
                ("حلقات", "Episodes", x.episodesWatched, y.episodesWatched),
                ("ساعات لعب", "Hours played", x.playMinutes / 60, y.playMinutes / 60),
                ("ساعات مشاهدة", "Hours watched", (x.movieMinutes + x.tvMinutes) / 60, (y.movieMinutes + y.tvMinutes) / 60),
                ("كل النشاط", "All activity", x.totalEvents, y.totalEvents)]
    }
}

// MARK: - Journal

public struct DaySummary: Sendable, Identifiable {
    public var id: String { day }
    public let day: String
    public let events: [ActivityEvent]
}

public enum Journal {
    public static func days(_ events: [ActivityEvent]) -> [DaySummary] {
        Dictionary(grouping: events, by: { Day.key($0.date) }).map { DaySummary(day: $0.key, events: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    /// GitHub-style heatmap: counts for each of the last `days` days, oldest first.
    public static func heatmap(_ events: [ActivityEvent], days: Int = 365, now: Date = Date()) -> [(day: String, count: Int)] {
        let counts = Dictionary(grouping: events, by: { Day.key($0.date) }).mapValues(\.count)
        let today = Day.start(now)
        return (0..<days).reversed().map { i in
            let d = Day.cal.date(byAdding: .day, value: -i, to: today)!
            let k = Day.key(d)
            return (k, counts[k] ?? 0)
        }
    }

    /// Current and longest streak of consecutive active days.
    public static func streaks(_ events: [ActivityEvent], now: Date = Date()) -> (current: Int, longest: Int) {
        let days = Set(events.map { Day.key($0.date) })
        guard !days.isEmpty else { return (0, 0) }
        let sorted = days.compactMap { Day.parse($0) }.sorted()
        var longest = 1, run = 1
        for i in 1..<max(sorted.count, 1) where sorted.count > 1 {
            let gap = Day.cal.dateComponents([.day], from: sorted[i - 1], to: sorted[i]).day ?? 0
            if gap == 1 { run += 1; longest = max(longest, run) } else { run = 1 }
        }
        var current = 0
        var d = Day.start(now)
        if !days.contains(Day.key(d)) { d = Day.cal.date(byAdding: .day, value: -1, to: d)! }   // today not logged yet still counts yesterday's run
        while days.contains(Day.key(d)) { current += 1; d = Day.cal.date(byAdding: .day, value: -1, to: d)! }
        return (current, longest)
    }

    public struct PeriodSummary: Sendable {
        public let moviesWatched: Int, episodes: Int, playMinutes: Int, completed: Int, activeDays: Int
        public let topItemIDs: [String]
    }
    public static func summary(_ events: [ActivityEvent], from: Date, to: Date) -> PeriodSummary {
        let ev = events.filter { $0.date >= from && $0.date < to }
        var byItem: [String: Int] = [:]
        for e in ev { byItem[e.itemID, default: 0] += max(1, (e.minutes ?? 30) / 30) }
        return PeriodSummary(moviesWatched: ev.filter { $0.kind == .watch }.count, episodes: ev.filter { $0.kind == .episode }.count,
                             playMinutes: ev.filter { $0.kind == .play }.reduce(0) { $0 + ($1.minutes ?? 0) },
                             completed: ev.filter { $0.kind == .complete }.count, activeDays: Set(ev.map { Day.key($0.date) }).count,
                             topItemIDs: byItem.sorted { $0.value > $1.value }.prefix(5).map(\.key))
    }

    public static func period(_ p: Goal.Period, containing d: Date) -> (Date, Date) {
        let comp: Calendar.Component = p == .week ? .weekOfYear : p == .month ? .month : .year
        let iv = Day.cal.dateInterval(of: comp, for: d)!
        return (iv.start, iv.end)
    }

    /// Progress of a goal in its current period, from stored activity only.
    public static func progress(_ g: Goal, items: [MediaItem], events: [ActivityEvent], now: Date = Date()) -> Int {
        let (a, b) = period(g.period, containing: now)
        let ev = events.filter { $0.date >= a && $0.date < b }
        let kinds = Dictionary(items.map { ($0.id, $0.kind) }, uniquingKeysWith: { x, _ in x })
        switch g.metric {
        case .moviesWatched: return ev.filter { $0.kind == .watch }.count
        case .episodesWatched: return ev.filter { $0.kind == .episode }.count
        case .showsCompleted: return ev.filter { $0.kind == .complete && kinds[$0.itemID] == .tv }.count
        case .gamesCompleted: return ev.filter { $0.kind == .complete && kinds[$0.itemID] == .game }.count
        case .hoursPlayed: return ev.filter { $0.kind == .play }.reduce(0) { $0 + ($1.minutes ?? 0) } / 60
        case .itemsFinished: return ev.filter { $0.kind == .complete || ($0.kind == .watch && !$0.rewatch) }.count
        }
    }
}
