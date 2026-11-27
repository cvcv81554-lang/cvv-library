import Foundation

// MARK: - Lenient decoding helpers
// Every record decodes field by field: a missing or malformed field falls back to its default
// instead of failing the whole record. Old backups and future versions keep loading.
extension KeyedDecodingContainer {
    func v<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
    func o<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

// MARK: - Kinds and statuses

public enum MediaKind: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case movie, tv, game
    public var id: String { rawValue }
}

/// One status vocabulary for the three categories. Each kind exposes its own subset (`options(for:)`).
public enum TrackStatus: String, Codable, CaseIterable, Sendable, Hashable {
    // Movies
    case wantToWatch, watched, rewatched
    // TV
    case planning, watching, completed, dropped, rewatching
    // Games
    case wishlist, backlog, playing, completed100, replaying
    // Shared
    case onHold, abandoned

    public static func options(for kind: MediaKind) -> [TrackStatus] {
        switch kind {
        case .movie: return [.wantToWatch, .watched, .rewatched, .abandoned]
        case .tv: return [.planning, .watching, .onHold, .completed, .dropped, .rewatching]
        case .game: return [.wishlist, .backlog, .playing, .onHold, .completed, .completed100, .abandoned, .replaying]
        }
    }

    /// Finished at least once.
    public var isDone: Bool { [.watched, .rewatched, .completed, .completed100].contains(self) }
    /// In progress right now.
    public var isActive: Bool { [.watching, .playing, .rewatching, .replaying].contains(self) }
    /// Not started yet, but wanted.
    public var isPlanned: Bool { [.wantToWatch, .planning, .wishlist, .backlog].contains(self) }
    /// Given up on.
    public var isStopped: Bool { [.abandoned, .dropped].contains(self) }
}

// MARK: - Metadata (comes from sources or manual entry; never holds personal data)

public enum CreditRole: String, Codable, Sendable, Hashable, CaseIterable {
    case director, writer, cast, creator, developer, publisher, studio, network, production
}

public struct Credit: Codable, Hashable, Sendable {
    public var name: String
    public var role: CreditRole
    public var character: String?
    public var order: Int?
    public init(name: String, role: CreditRole, character: String? = nil, order: Int? = nil) {
        self.name = name; self.role = role; self.character = character; self.order = order
    }
}

public struct EpisodeMeta: Codable, Hashable, Sendable {
    public var season: Int
    public var number: Int
    public var title: String
    public var airDate: String?      // yyyy-MM-dd
    public var runtime: Int?         // minutes
    public var overview: String
    public init(season: Int, number: Int, title: String = "", airDate: String? = nil, runtime: Int? = nil, overview: String = "") {
        self.season = season; self.number = number; self.title = title; self.airDate = airDate; self.runtime = runtime; self.overview = overview
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        season = c.v(.season, 0); number = c.v(.number, 0); title = c.v(.title, "")
        airDate = c.o(.airDate); runtime = c.o(.runtime); overview = c.v(.overview, "")
    }
    public var key: String { EpisodeKey(season: season, number: number).id }
}

public struct SeasonMeta: Codable, Hashable, Sendable {
    public var number: Int
    public var name: String
    public var airDate: String?
    public var poster: String?
    public var episodes: [EpisodeMeta]
    public init(number: Int, name: String = "", airDate: String? = nil, poster: String? = nil, episodes: [EpisodeMeta] = []) {
        self.number = number; self.name = name; self.airDate = airDate; self.poster = poster; self.episodes = episodes
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        number = c.v(.number, 0); name = c.v(.name, ""); airDate = c.o(.airDate); poster = c.o(.poster); episodes = c.v(.episodes, [])
    }
}

public struct SourceStamp: Codable, Hashable, Sendable {
    public var source: String      // tmdb, tvmaze, igdb, rawg, wikidata, manual
    public var id: String
    public var fetchedAt: Date
    public init(source: String, id: String, fetchedAt: Date) { self.source = source; self.id = id; self.fetchedAt = fetchedAt }
}

public struct Metadata: Codable, Hashable, Sendable {
    public var title: String
    public var originalTitle: String?
    public var localizedTitle: String?        // Arabic title when a source has one
    public var altTitles: [String]
    public var overview: String
    public var poster: String?
    public var backdrop: String?
    public var releaseDate: String?           // yyyy-MM-dd (first air date for TV)
    public var endDate: String?               // last air date (TV)
    public var runtime: Int?                  // minutes (movie runtime / typical episode runtime)
    public var genres: [String]
    public var themes: [String]
    public var keywords: [String]
    public var countries: [String]
    public var languages: [String]
    public var credits: [Credit]
    public var franchise: String?
    public var collection: String?
    public var trailer: String?
    public var ageRating: String?
    public var website: String?
    public var airStatus: String?             // TV: Returning Series, Ended…
    public var platforms: [String]            // games
    public var gameModes: [String]
    public var relatedTitles: [String]
    public var seasons: [SeasonMeta]          // TV hierarchy
    public var externalScore: Double?         // 0–10, from the source (not the user's)
    public var externalVotes: Int?
    public var popularity: Double?
    public var timeToBeatHours: Double?       // games: main story
    public var ids: [String: String]          // tmdb, tvmaze, igdb, rawg, wikidata, imdb…
    public var sources: [SourceStamp]
    public var updatedAt: Date?
    /// Metadata fields the user corrected by hand: refreshes never overwrite them.
    public var userEdited: [String]

    public init(title: String) {
        self.title = title; altTitles = []; overview = ""; genres = []; themes = []; keywords = []; countries = []; languages = []
        credits = []; platforms = []; gameModes = []; relatedTitles = []; seasons = []; ids = [:]; sources = []; userEdited = []
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        title = c.v(.title, ""); originalTitle = c.o(.originalTitle); localizedTitle = c.o(.localizedTitle)
        altTitles = c.v(.altTitles, []); overview = c.v(.overview, ""); poster = c.o(.poster); backdrop = c.o(.backdrop)
        releaseDate = c.o(.releaseDate); endDate = c.o(.endDate); runtime = c.o(.runtime)
        genres = c.v(.genres, []); themes = c.v(.themes, []); keywords = c.v(.keywords, [])
        countries = c.v(.countries, []); languages = c.v(.languages, []); credits = c.v(.credits, [])
        franchise = c.o(.franchise); collection = c.o(.collection); trailer = c.o(.trailer); ageRating = c.o(.ageRating)
        website = c.o(.website); airStatus = c.o(.airStatus); platforms = c.v(.platforms, []); gameModes = c.v(.gameModes, [])
        relatedTitles = c.v(.relatedTitles, []); seasons = c.v(.seasons, []); externalScore = c.o(.externalScore)
        externalVotes = c.o(.externalVotes); popularity = c.o(.popularity); timeToBeatHours = c.o(.timeToBeatHours)
        ids = c.v(.ids, [:]); sources = c.v(.sources, []); updatedAt = c.o(.updatedAt); userEdited = c.v(.userEdited, [])
    }

    public var year: Int? { releaseDate.flatMap { Int($0.prefix(4)) } }
    public func people(_ role: CreditRole) -> [String] { credits.filter { $0.role == role }.map(\.name) }
    public var allEpisodes: [EpisodeMeta] {
        seasons.sorted { $0.number < $1.number }.flatMap { $0.episodes.sorted { $0.number < $1.number } }
    }
    /// Display title: the Arabic title when the interface is Arabic and one exists.
    public func displayTitle(arabic: Bool) -> String {
        if arabic, let l = localizedTitle, !l.isEmpty { return l }
        return title
    }
}

// MARK: - Personal data (only the user writes it; metadata refreshes never touch it)

public struct EpisodeKey: Hashable, Sendable, Comparable, Codable {
    public var season: Int, number: Int
    public init(season: Int, number: Int) { self.season = season; self.number = number }
    public var id: String { "s\(season)e\(number)" }
    public init?(_ id: String) {
        let p = id.dropFirst().split(separator: "e")
        guard id.hasPrefix("s"), p.count == 2, let s = Int(p[0]), let n = Int(p[1]) else { return nil }
        season = s; number = n
    }
    public static func < (a: EpisodeKey, b: EpisodeKey) -> Bool { (a.season, a.number) < (b.season, b.number) }
}

public struct EpisodeNote: Codable, Hashable, Sendable {
    public var rating: Double?
    public var note: String
    public var favorite: Bool
    public init(rating: Double? = nil, note: String = "", favorite: Bool = false) { self.rating = rating; self.note = note; self.favorite = favorite }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        rating = c.o(.rating); note = c.v(.note, ""); favorite = c.v(.favorite, false)
    }
    public var isEmpty: Bool { rating == nil && note.isEmpty && !favorite }
}

public struct Achievement: Codable, Hashable, Sendable, Identifiable {
    public enum Tier: String, Codable, Sendable, CaseIterable { case achievement, bronze, silver, gold, platinum }
    public var id: String
    public var name: String
    public var detail: String
    public var tier: Tier
    public var unlockedAt: Date?
    public var note: String
    public init(id: String = UUID().uuidString, name: String, detail: String = "", tier: Tier = .achievement, unlockedAt: Date? = nil, note: String = "") {
        self.id = id; self.name = name; self.detail = detail; self.tier = tier; self.unlockedAt = unlockedAt; self.note = note
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID().uuidString); name = c.v(.name, ""); detail = c.v(.detail, ""); tier = c.v(.tier, .achievement)
        unlockedAt = c.o(.unlockedAt); note = c.v(.note, "")
    }
}

public struct GameProgress: Codable, Hashable, Sendable {
    public var platform: String?
    public var startDate: Date?
    public var completionDate: Date?
    public var completionPercent: Double?     // 0–100
    public var mainStoryDone: Bool
    public var sideContentPercent: Double?    // 0–100
    public var dlcStatus: String
    public var difficulty: String
    public var newGamePlus: Bool
    public var replayCount: Int
    /// Playtime entered as a single total (e.g. copied from the console), on top of logged sessions.
    public var baselineMinutes: Int
    public var achievements: [Achievement]
    public var achievementsTotal: Int?        // when the user knows the total count
    public init() { mainStoryDone = false; dlcStatus = ""; difficulty = ""; newGamePlus = false; replayCount = 0; baselineMinutes = 0; achievements = [] }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        platform = c.o(.platform); startDate = c.o(.startDate); completionDate = c.o(.completionDate)
        completionPercent = c.o(.completionPercent); mainStoryDone = c.v(.mainStoryDone, false); sideContentPercent = c.o(.sideContentPercent)
        dlcStatus = c.v(.dlcStatus, ""); difficulty = c.v(.difficulty, ""); newGamePlus = c.v(.newGamePlus, false)
        replayCount = c.v(.replayCount, 0); baselineMinutes = c.v(.baselineMinutes, 0); achievements = c.v(.achievements, [])
        achievementsTotal = c.o(.achievementsTotal)
    }
    public var platinum: Bool { achievements.contains { $0.tier == .platinum && $0.unlockedAt != nil } }
    public var achievementPercent: Double? {
        let total = max(achievementsTotal ?? 0, achievements.count)
        guard total > 0 else { return nil }
        return Double(achievements.filter { $0.unlockedAt != nil }.count) / Double(total) * 100
    }
}

/// A rating as it was when given. Kept forever: a formula change never rewrites it.
public struct RatingRecord: Codable, Hashable, Sendable {
    public var date: Date
    public var overall: Double?
    public var criteria: [String: Double]
    /// Weighted score computed when it was given, with the weights of that day.
    public var weighted: Double?
    public init(date: Date, overall: Double?, criteria: [String: Double], weighted: Double?) {
        self.date = date; self.overall = overall; self.criteria = criteria; self.weighted = weighted
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        date = c.v(.date, Date(timeIntervalSince1970: 0)); overall = c.o(.overall); criteria = c.v(.criteria, [:]); weighted = c.o(.weighted)
    }
}

public struct UserData: Codable, Hashable, Sendable {
    public var status: TrackStatus?
    public var hidden: Bool
    public var favorite: Bool
    public var rating: Double?                // 0–10, half points
    public var criteria: [String: Double]     // criterion id → 0–10
    public var ratingDate: Date?
    public var ratingHistory: [RatingRecord]
    public var review: String
    public var notes: String
    public var tags: [String]
    public var mood: String
    public var watchedWith: [String]
    public var favoriteScenes: [String]
    public var favoriteCharacters: [String]
    public var favoriteQuotes: [String]
    public var favoritePeople: [String]       // actors / creators the user marked on this item
    public var interest: Int?                 // 1–5, for backlog prioritising
    public var episodeNotes: [String: EpisodeNote]   // "s1e2" → rating/note/favorite
    public var seasonRatings: [String: Double]       // "1" → rating
    public var game: GameProgress?
    public var customPoster: String?
    /// Permanent personal order within its category (imported list position). Sorting views never change it.
    public var position: Int?
    /// The title exactly as the user typed it in an imported list (never lost, even after metadata refreshes).
    public var importTitle: String?
    /// Which imported list it came from ("movies" / "shows") — kept even if the item is reclassified.
    public var importList: String?
    public var addedAt: Date
    public var updatedAt: Date
    public var statusChangedAt: Date?

    /// Personal rating on the 5-star scale (half stars). Stored internally as 0–10.
    public var stars: Double? { rating.map { $0 / 2 } }

    public init(now: Date = Date()) {
        hidden = false; favorite = false; criteria = [:]; ratingHistory = []; review = ""; notes = ""; tags = []; mood = ""
        watchedWith = []; favoriteScenes = []; favoriteCharacters = []; favoriteQuotes = []; favoritePeople = []
        episodeNotes = [:]; seasonRatings = [:]; addedAt = now; updatedAt = now
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        status = c.o(.status); hidden = c.v(.hidden, false); favorite = c.v(.favorite, false); rating = c.o(.rating)
        criteria = c.v(.criteria, [:]); ratingDate = c.o(.ratingDate); ratingHistory = c.v(.ratingHistory, [])
        review = c.v(.review, ""); notes = c.v(.notes, ""); tags = c.v(.tags, []); mood = c.v(.mood, "")
        watchedWith = c.v(.watchedWith, []); favoriteScenes = c.v(.favoriteScenes, []); favoriteCharacters = c.v(.favoriteCharacters, [])
        favoriteQuotes = c.v(.favoriteQuotes, []); favoritePeople = c.v(.favoritePeople, []); interest = c.o(.interest)
        episodeNotes = c.v(.episodeNotes, [:]); seasonRatings = c.v(.seasonRatings, [:]); game = c.o(.game)
        customPoster = c.o(.customPoster)
        position = c.o(.position); importTitle = c.o(.importTitle); importList = c.o(.importList)
        let epoch = Date(timeIntervalSince1970: 0)
        addedAt = c.v(.addedAt, epoch); updatedAt = c.v(.updatedAt, addedAt); statusChangedAt = c.o(.statusChangedAt)
    }
}

// MARK: - The library item

public struct MediaItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: MediaKind
    public var meta: Metadata
    public var user: UserData

    public init(id: String = UUID().uuidString, kind: MediaKind, meta: Metadata, user: UserData = UserData()) {
        self.id = id; self.kind = kind; self.meta = meta; self.user = user
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        meta = try c.decode(Metadata.self, forKey: .meta)
        user = c.v(.user, UserData(now: Date(timeIntervalSince1970: 0)))
    }

    public var title: String { meta.title }
    public var year: Int? { meta.year }
    public var isDone: Bool { user.status?.isDone ?? false }
    public var poster: String? { user.customPoster ?? meta.poster }
}

// MARK: - Activity (the journal's source of truth)

public enum EventKind: String, Codable, Sendable, CaseIterable {
    case watch        // a movie viewing (first or rewatch)
    case episode      // one episode watched
    case play         // a game session
    case complete     // finished a show / game
    case note         // free journal entry about an item
}

/// One dated thing the user did. Movie viewings, episode watches and play sessions all live here,
/// so "watched", "rewatch count" and "playtime" are derived from it — never stored twice.
public struct ActivityEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var itemID: String
    public var kind: EventKind
    public var date: Date
    public var minutes: Int?
    public var season: Int?
    public var episode: Int?
    public var rewatch: Bool
    public var platform: String?
    public var note: String
    public var mood: String
    public var watchedWith: [String]
    public var favoriteMoment: String

    public init(id: String = UUID().uuidString, itemID: String, kind: EventKind, date: Date, minutes: Int? = nil,
                season: Int? = nil, episode: Int? = nil, rewatch: Bool = false, platform: String? = nil, note: String = "",
                mood: String = "", watchedWith: [String] = [], favoriteMoment: String = "") {
        self.id = id; self.itemID = itemID; self.kind = kind; self.date = date; self.minutes = minutes; self.season = season
        self.episode = episode; self.rewatch = rewatch; self.platform = platform; self.note = note; self.mood = mood
        self.watchedWith = watchedWith; self.favoriteMoment = favoriteMoment
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); itemID = try c.decode(String.self, forKey: .itemID)
        kind = try c.decode(EventKind.self, forKey: .kind); date = try c.decode(Date.self, forKey: .date)
        minutes = c.o(.minutes); season = c.o(.season); episode = c.o(.episode); rewatch = c.v(.rewatch, false)
        platform = c.o(.platform); note = c.v(.note, ""); mood = c.v(.mood, ""); watchedWith = c.v(.watchedWith, [])
        favoriteMoment = c.v(.favoriteMoment, "")
    }
    public var episodeKey: EpisodeKey? {
        guard let s = season, let e = episode else { return nil }
        return EpisodeKey(season: s, number: e)
    }
}

// MARK: - Lists

public struct CustomList: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var details: String
    public var artwork: String?
    public var category: MediaKind?           // nil = mixed
    public var itemIDs: [String]              // manual order
    public var notes: String
    public var tags: [String]
    public var rule: LibraryFilter?           // automatic list when set
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String = UUID().uuidString, name: String, details: String = "", category: MediaKind? = nil, rule: LibraryFilter? = nil, now: Date = Date()) {
        self.id = id; self.name = name; self.details = details; self.category = category; itemIDs = []; notes = ""; tags = []
        self.rule = rule; createdAt = now; updatedAt = now
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = c.v(.name, ""); details = c.v(.details, ""); artwork = c.o(.artwork)
        category = c.o(.category); itemIDs = c.v(.itemIDs, []); notes = c.v(.notes, ""); tags = c.v(.tags, []); rule = c.o(.rule)
        createdAt = c.v(.createdAt, Date(timeIntervalSince1970: 0)); updatedAt = c.v(.updatedAt, createdAt)
    }

    /// Adds without duplicates. Returns false when the item was already there or doesn't fit the category.
    @discardableResult
    public mutating func add(_ item: MediaItem, now: Date = Date()) -> Bool {
        if let c = category, c != item.kind { return false }
        if itemIDs.contains(item.id) { return false }
        itemIDs.append(item.id); updatedAt = now; return true
    }
    public mutating func move(from: IndexSet, to: Int) {
        let moving = from.map { itemIDs[$0] }
        var rest = itemIDs.enumerated().filter { !from.contains($0.offset) }.map(\.element)
        let before = from.filter { $0 < to }.count
        rest.insert(contentsOf: moving, at: min(max(0, to - before), rest.count))
        itemIDs = rest
    }
}

// MARK: - Profile (local only, never uploaded)

public struct UserProfile: Codable, Hashable, Sendable {
    public enum Section: String, Codable, CaseIterable, Sendable {
        case favorites, genres, activity, reviews, lists, diary, stats, recap, taste
    }
    public var displayName: String
    public var username: String
    public var bio: String
    public var avatarJPEG: Data?
    public var coverJPEG: Data?
    public var favoriteMovies: [String]     // up to 4 item ids, in order
    public var favoriteShows: [String]
    public var favoriteGames: [String]
    public var favoriteGenres: [String]
    public var hiddenSections: [Section]
    public var updatedAt: Date

    public init() {
        displayName = ""; username = ""; bio = ""; favoriteMovies = []; favoriteShows = []; favoriteGames = []
        favoriteGenres = []; hiddenSections = []; updatedAt = Date(timeIntervalSince1970: 0)
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        displayName = c.v(.displayName, ""); username = c.v(.username, ""); bio = c.v(.bio, "")
        avatarJPEG = c.o(.avatarJPEG); coverJPEG = c.o(.coverJPEG)
        favoriteMovies = c.v(.favoriteMovies, []); favoriteShows = c.v(.favoriteShows, []); favoriteGames = c.v(.favoriteGames, [])
        favoriteGenres = c.v(.favoriteGenres, []); hiddenSections = c.v(.hiddenSections, [])
        updatedAt = c.v(.updatedAt, Date(timeIntervalSince1970: 0))
    }
    public func favorites(_ k: MediaKind) -> [String] { k == .movie ? favoriteMovies : k == .tv ? favoriteShows : favoriteGames }
    public mutating func setFavorites(_ k: MediaKind, _ ids: [String]) {
        let v = Array(ids.prefix(4))
        switch k { case .movie: favoriteMovies = v; case .tv: favoriteShows = v; case .game: favoriteGames = v }
    }
    public func shows(_ s: Section) -> Bool { !hiddenSections.contains(s) }
}

// MARK: - Goals

public struct Goal: Codable, Hashable, Sendable, Identifiable {
    public enum Metric: String, Codable, Sendable, CaseIterable { case moviesWatched, episodesWatched, showsCompleted, gamesCompleted, hoursPlayed, itemsFinished }
    public enum Period: String, Codable, Sendable, CaseIterable { case week, month, year }
    public var id: String
    public var metric: Metric
    public var period: Period
    public var target: Int
    public var createdAt: Date
    public init(id: String = UUID().uuidString, metric: Metric, period: Period, target: Int, createdAt: Date = Date()) {
        self.id = id; self.metric = metric; self.period = period; self.target = target; self.createdAt = createdAt
    }
}
