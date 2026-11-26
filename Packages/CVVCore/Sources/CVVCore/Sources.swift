import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - HTTP

/// The network seam: URLSession in the app, canned responses in tests.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (d, r) = try await session.data(for: request)
        guard let h = r as? HTTPURLResponse else { throw SourceError.badResponse }
        return (d, h)
    }
}

public enum SourceError: Error, LocalizedError, Equatable {
    case missingCredentials(String), http(Int), rateLimited, badResponse, decoding(String), notFound
    public var errorDescription: String? {
        switch self {
        case .missingCredentials(let s): return "\(s): أدخل المفتاح في الإعدادات · add the API key in Settings"
        case .http(let c): return "HTTP \(c)"
        case .rateLimited: return "تجاوز حد الطلبات، حاول لاحقًا · Rate limited, try later"
        case .badResponse: return "رد غير صالح · Invalid response"
        case .decoding(let s): return "تعذر قراءة الرد (\(s)) · Could not read the response"
        case .notFound: return "غير موجود · Not found"
        }
    }
}

/// Shared request helper: generic User-Agent (no personal data), timeouts, retries on 429/5xx with backoff.
public struct HTTP: Sendable {
    public let transport: HTTPTransport
    public var retries = 3
    public init(transport: HTTPTransport) { self.transport = transport }

    public func json(_ req: URLRequest) async throws -> JSONValue {
        var req = req
        req.timeoutInterval = 20
        if req.value(forHTTPHeaderField: "User-Agent") == nil { req.setValue("cvvLibrary/1.0 (iOS; personal library app)", forHTTPHeaderField: "User-Agent") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        var attempt = 0
        while true {
            let (data, resp) = try await transport.send(req)
            switch resp.statusCode {
            case 200..<300:
                do { return try JSONValue.parse(data) } catch { throw SourceError.decoding(req.url?.host ?? "?") }
            case 404: throw SourceError.notFound
            case 429, 500..<600:
                attempt += 1
                if attempt > retries { throw resp.statusCode == 429 ? SourceError.rateLimited : SourceError.http(resp.statusCode) }
                let ra = Double(resp.value(forHTTPHeaderField: "Retry-After") ?? "") ?? pow(2, Double(attempt - 1))
                try await Task.sleep(nanoseconds: UInt64(min(ra, 8) * 1_000_000_000))
            default: throw SourceError.http(resp.statusCode)
            }
        }
    }

    public func get(_ base: String, _ params: [String: String] = [:], headers: [String: String] = [:]) async throws -> JSONValue {
        guard var c = URLComponents(string: base) else { throw SourceError.badResponse }
        if !params.isEmpty { c.queryItems = (c.queryItems ?? []) + params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let u = c.url else { throw SourceError.badResponse }
        var r = URLRequest(url: u)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return try await json(r)
    }
}

// MARK: - Common shapes

/// A search result from any source, before it's in the library.
public struct SourceHit: Hashable, Sendable, Identifiable, Codable {
    public var source: String
    public var sourceID: String
    public var kind: MediaKind
    public var title: String
    public var originalTitle: String?
    public var year: Int?
    public var poster: String?
    public var overview: String
    public var genres: [String]
    public var score: Double?          // source's own score, 0–10
    public var popularity: Double?
    public var id: String { "\(source):\(sourceID)" }
    public init(source: String, sourceID: String, kind: MediaKind, title: String, originalTitle: String? = nil, year: Int? = nil,
                poster: String? = nil, overview: String = "", genres: [String] = [], score: Double? = nil, popularity: Double? = nil) {
        self.source = source; self.sourceID = sourceID; self.kind = kind; self.title = title; self.originalTitle = originalTitle
        self.year = year; self.poster = poster; self.overview = overview; self.genres = genres; self.score = score; self.popularity = popularity
    }
    /// A library item stub for this hit (used for discovery candidates and quick add before details load).
    public func stub(now: Date = Date()) -> MediaItem {
        var m = Metadata(title: title)
        m.originalTitle = originalTitle; m.poster = poster; m.overview = overview; m.genres = genres
        m.releaseDate = year.map { "\($0)-01-01" }; m.externalScore = score; m.popularity = popularity
        m.ids[source] = sourceID
        return MediaItem(id: "cand-\(source)-\(sourceID)", kind: kind, meta: m, user: UserData(now: now))
    }
}

func stripHTML(_ s: String) -> String {
    s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&nbsp;", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

extension JSONValue {
    var names: [String] { (array ?? []).compactMap { $0["name"]?.string ?? $0.string } }
}

// MARK: - TMDB (movies + TV). Docs: developer.themoviedb.org. Needs a free API key or read-access token.
// Attribution required: "This product uses the TMDB API but is not endorsed or certified by TMDB."

public struct TMDB: Sendable {
    public static let attribution = "This product uses the TMDB API but is not endorsed or certified by TMDB."
    let http: HTTP
    let key: String
    public init(key: String, transport: HTTPTransport) { self.key = key.trimmingCharacters(in: .whitespacesAndNewlines); http = HTTP(transport: transport) }

    static let genreNames: [Int: String] = [28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary",
        18: "Drama", 10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music", 9648: "Mystery", 10749: "Romance",
        878: "Science Fiction", 10770: "TV Movie", 53: "Thriller", 10752: "War", 37: "Western", 10759: "Action & Adventure", 10762: "Kids",
        10763: "News", 10764: "Reality", 10765: "Sci-Fi & Fantasy", 10766: "Soap", 10767: "Talk", 10768: "War & Politics"]
    static func img(_ path: String?, _ size: String = "w500") -> String? { path.map { "https://image.tmdb.org/t/p/\(size)\($0)" } }

    func get(_ path: String, _ params: [String: String] = [:]) async throws -> JSONValue {
        if key.isEmpty { throw SourceError.missingCredentials("TMDB") }
        var p = params, h: [String: String] = [:]
        if key.hasPrefix("eyJ") { h["Authorization"] = "Bearer \(key)" } else { p["api_key"] = key }
        return try await http.get("https://api.themoviedb.org/3" + path, p, headers: h)
    }

    static func hit(_ r: JSONValue, kind forced: MediaKind? = nil) -> SourceHit? {
        let mt = r["media_type"]?.string
        let kind: MediaKind
        if let f = forced { kind = f } else if mt == "movie" { kind = .movie } else if mt == "tv" { kind = .tv } else { return nil }
        guard let id = r["id"]?.int, let title = r["title"]?.string ?? r["name"]?.string else { return nil }
        if r["adult"]?.bool == true { return nil }
        let date = r["release_date"]?.string ?? r["first_air_date"]?.string ?? ""
        return SourceHit(source: "tmdb", sourceID: String(id), kind: kind, title: title,
                         originalTitle: r["original_title"]?.string ?? r["original_name"]?.string, year: Int(date.prefix(4)),
                         poster: img(r["poster_path"]?.string, "w342"), overview: r["overview"]?.string ?? "",
                         genres: (r["genre_ids"]?.array ?? []).compactMap { $0.int.flatMap { genreNames[$0] } },
                         score: r["vote_average"]?.number, popularity: r["popularity"]?.number)
    }

    public func search(_ q: String, language: String = "en-US") async throws -> [SourceHit] {
        let j = try await get("/search/multi", ["query": q, "include_adult": "false", "language": language])
        return (j["results"]?.array ?? []).compactMap { TMDB.hit($0) }
    }

    public func list(_ path: String, kind: MediaKind) async throws -> [SourceHit] {
        let j = try await get(path, ["language": "en-US"])
        return (j["results"]?.array ?? []).compactMap { TMDB.hit($0, kind: kind) }
    }
    public func recommendations(_ kind: MediaKind, id: String) async throws -> [SourceHit] {
        try await list("/\(kind == .movie ? "movie" : "tv")/\(id)/recommendations", kind: kind)
    }
    public func trending(_ kind: MediaKind) async throws -> [SourceHit] { try await list("/trending/\(kind == .movie ? "movie" : "tv")/week", kind: kind) }
    public func topRated(_ kind: MediaKind) async throws -> [SourceHit] { try await list("/\(kind == .movie ? "movie" : "tv")/top_rated", kind: kind) }
    public func upcomingMovies() async throws -> [SourceHit] { try await list("/movie/upcoming", kind: .movie) }

    public func details(_ kind: MediaKind, id: String, now: Date = Date()) async throws -> Metadata {
        let path = kind == .movie ? "/movie/\(id)" : "/tv/\(id)"
        let extra = kind == .movie ? "credits,videos,keywords,release_dates,external_ids,translations,alternative_titles"
                                   : "credits,videos,keywords,external_ids,content_ratings,translations,alternative_titles"
        let j = try await get(path, ["language": "en-US", "append_to_response": extra])
        var m = TMDB.metadata(j, kind: kind, id: id, now: now)
        if kind == .tv {
            var seasons: [SeasonMeta] = []
            for s in j["seasons"]?.array ?? [] {
                guard let n = s["season_number"]?.int else { continue }
                if let sj = try? await get("\(path)/season/\(n)", ["language": "en-US"]) { seasons.append(TMDB.season(sj)) }
            }
            m.seasons = seasons
        }
        return m
    }

    static func season(_ sj: JSONValue) -> SeasonMeta {
        SeasonMeta(number: sj["season_number"]?.int ?? 0, name: sj["name"]?.string ?? "", airDate: sj["air_date"]?.string,
                   poster: img(sj["poster_path"]?.string, "w342"),
                   episodes: (sj["episodes"]?.array ?? []).compactMap { e in
                       guard let n = e["episode_number"]?.int else { return nil }
                       return EpisodeMeta(season: e["season_number"]?.int ?? sj["season_number"]?.int ?? 0, number: n, title: e["name"]?.string ?? "",
                                          airDate: e["air_date"]?.string, runtime: e["runtime"]?.int, overview: e["overview"]?.string ?? "")
                   })
    }

    static func metadata(_ j: JSONValue, kind: MediaKind, id: String, now: Date) -> Metadata {
        var m = Metadata(title: j["title"]?.string ?? j["name"]?.string ?? "")
        m.originalTitle = j["original_title"]?.string ?? j["original_name"]?.string
        m.overview = j["overview"]?.string ?? ""
        m.poster = img(j["poster_path"]?.string); m.backdrop = img(j["backdrop_path"]?.string, "w1280")
        m.releaseDate = (j["release_date"]?.string ?? j["first_air_date"]?.string).flatMap { $0.isEmpty ? nil : $0 }
        m.endDate = j["last_air_date"]?.string
        m.runtime = j["runtime"]?.int ?? (j["episode_run_time"]?.array?.first?.int)
        m.genres = j["genres"]?.names ?? []
        m.keywords = (j["keywords"]?["keywords"] ?? j["keywords"]?["results"])?.names ?? []
        m.countries = (j["production_countries"]?.array ?? []).compactMap { $0["name"]?.string } + (j["origin_country"]?.array ?? []).compactMap(\.string)
        m.languages = (j["spoken_languages"]?.array ?? []).compactMap { $0["english_name"]?.string } + [j["original_language"]?.string].compactMap { $0 }
        var credits: [Credit] = []
        for c in j["credits"]?["crew"]?.array ?? [] {
            guard let n = c["name"]?.string else { continue }
            switch c["job"]?.string {
            case "Director": credits.append(Credit(name: n, role: .director))
            case "Screenplay", "Writer", "Story", "Novel": credits.append(Credit(name: n, role: .writer))
            default: break
            }
        }
        for c in (j["credits"]?["cast"]?.array ?? []).prefix(20) {
            if let n = c["name"]?.string { credits.append(Credit(name: n, role: .cast, character: c["character"]?.string, order: c["order"]?.int)) }
        }
        for c in j["created_by"]?.array ?? [] { if let n = c["name"]?.string { credits.append(Credit(name: n, role: .creator)) } }
        for c in j["networks"]?.array ?? [] { if let n = c["name"]?.string { credits.append(Credit(name: n, role: .network)) } }
        for c in j["production_companies"]?.array ?? [] { if let n = c["name"]?.string { credits.append(Credit(name: n, role: .production)) } }
        var seen = Set<String>(); m.credits = credits.filter { seen.insert("\($0.role.rawValue)|\($0.name)").inserted }
        m.collection = j["belongs_to_collection"]?["name"]?.string
        if let v = (j["videos"]?["results"]?.array ?? []).first(where: { $0["site"]?.string == "YouTube" && $0["type"]?.string == "Trailer" && $0["official"]?.bool != false }),
           let k = v["key"]?.string { m.trailer = "https://www.youtube.com/watch?v=\(k)" }
        m.website = j["homepage"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        m.airStatus = kind == .tv ? j["status"]?.string : nil
        m.externalScore = j["vote_average"]?.number; m.externalVotes = j["vote_count"]?.int; m.popularity = j["popularity"]?.number
        // Arabic title from TMDB translations (when one exists)
        for t in j["translations"]?["translations"]?.array ?? [] where t["iso_639_1"]?.string == "ar" {
            if let at = t["data"]?["title"]?.string ?? t["data"]?["name"]?.string, !at.isEmpty { m.localizedTitle = at }
        }
        m.altTitles = Array(((j["alternative_titles"]?["titles"] ?? j["alternative_titles"]?["results"])?.array ?? []).compactMap { $0["title"]?.string }.prefix(15))
        // Age rating (US certification)
        if kind == .movie {
            for r in j["release_dates"]?["results"]?.array ?? [] where r["iso_3166_1"]?.string == "US" {
                m.ageRating = (r["release_dates"]?.array ?? []).compactMap { $0["certification"]?.string }.first { !$0.isEmpty }
            }
        } else {
            m.ageRating = (j["content_ratings"]?["results"]?.array ?? []).first { $0["iso_3166_1"]?.string == "US" }?["rating"]?.string
        }
        m.ids["tmdb"] = id
        if let imdb = j["imdb_id"]?.string ?? j["external_ids"]?["imdb_id"]?.string, !imdb.isEmpty { m.ids["imdb"] = imdb }
        if let wd = j["external_ids"]?["wikidata_id"]?.string, !wd.isEmpty { m.ids["wikidata"] = wd }
        if let tvdb = j["external_ids"]?["tvdb_id"]?.int { m.ids["tvdb"] = String(tvdb) }
        m.sources = [SourceStamp(source: "tmdb", id: id, fetchedAt: now)]
        m.updatedAt = now
        return m
    }
}

// MARK: - TVmaze (TV, no key). Docs: tvmaze.com/api. Data CC BY-SA; ~20 calls / 10 s.

public struct TVmaze: Sendable {
    public static let attribution = "TV data from TVmaze (CC BY-SA)."
    let http: HTTP
    public init(transport: HTTPTransport) { http = HTTP(transport: transport) }

    public func search(_ q: String) async throws -> [SourceHit] {
        let j = try await http.get("https://api.tvmaze.com/search/shows", ["q": q])
        return (j.array ?? []).compactMap { TVmaze.hit($0["show"] ?? .null) }
    }
    static func hit(_ s: JSONValue) -> SourceHit? {
        guard let id = s["id"]?.int, let name = s["name"]?.string else { return nil }
        return SourceHit(source: "tvmaze", sourceID: String(id), kind: .tv, title: name, year: Int((s["premiered"]?.string ?? "").prefix(4)),
                         poster: s["image"]?["medium"]?.string, overview: stripHTML(s["summary"]?.string ?? ""),
                         genres: (s["genres"]?.array ?? []).compactMap(\.string), score: s["rating"]?["average"]?.number, popularity: s["weight"]?.number)
    }
    public func details(id: String, now: Date = Date()) async throws -> Metadata {
        // TVmaze embed syntax: embed[]=a&embed[]=b
        guard let u = URL(string: "https://api.tvmaze.com/shows/\(id)?embed%5B%5D=episodes&embed%5B%5D=cast&embed%5B%5D=crew") else { throw SourceError.badResponse }
        return TVmaze.metadata(try await http.json(URLRequest(url: u)), now: now)
    }
    /// Looks up a show by its IMDb ID (used to attach episode data to a TMDB show).
    public func lookup(imdb: String) async throws -> String? {
        let j = try await http.get("https://api.tvmaze.com/lookup/shows", ["imdb": imdb])
        return j["id"]?.int.map(String.init)
    }
    static func metadata(_ s: JSONValue, now: Date) -> Metadata {
        let id = s["id"]?.int.map(String.init) ?? ""
        var m = Metadata(title: s["name"]?.string ?? "")
        m.overview = stripHTML(s["summary"]?.string ?? "")
        m.poster = s["image"]?["original"]?.string ?? s["image"]?["medium"]?.string
        m.releaseDate = s["premiered"]?.string; m.endDate = s["ended"]?.string
        m.runtime = s["averageRuntime"]?.int ?? s["runtime"]?.int
        m.genres = (s["genres"]?.array ?? []).compactMap(\.string)
        m.languages = [s["language"]?.string].compactMap { $0 }
        m.airStatus = s["status"]?.string
        m.website = s["officialSite"]?.string
        m.externalScore = s["rating"]?["average"]?.number
        if let c = s["network"]?["country"]?["name"]?.string { m.countries = [c] }
        var credits: [Credit] = []
        if let n = s["network"]?["name"]?.string ?? s["webChannel"]?["name"]?.string { credits.append(Credit(name: n, role: .network)) }
        for (i, c) in (s["_embedded"]?["cast"]?.array ?? []).prefix(20).enumerated() {
            if let n = c["person"]?["name"]?.string { credits.append(Credit(name: n, role: .cast, character: c["character"]?["name"]?.string, order: i)) }
        }
        for c in s["_embedded"]?["crew"]?.array ?? [] where c["type"]?.string == "Creator" {
            if let n = c["person"]?["name"]?.string { credits.append(Credit(name: n, role: .creator)) }
        }
        m.credits = credits
        var bySeason: [Int: [EpisodeMeta]] = [:]
        for e in s["_embedded"]?["episodes"]?.array ?? [] {
            guard let season = e["season"]?.int, let num = e["number"]?.int else { continue }   // specials have no number
            bySeason[season, default: []].append(EpisodeMeta(season: season, number: num, title: e["name"]?.string ?? "", airDate: e["airdate"]?.string.flatMap { $0.isEmpty ? nil : $0 },
                                                             runtime: e["runtime"]?.int, overview: stripHTML(e["summary"]?.string ?? "")))
        }
        m.seasons = bySeason.keys.sorted().map { SeasonMeta(number: $0, episodes: bySeason[$0]!.sorted { $0.number < $1.number }) }
        m.ids["tvmaze"] = id
        if let imdb = s["externals"]?["imdb"]?.string { m.ids["imdb"] = imdb }
        if let tvdb = s["externals"]?["thetvdb"]?.int { m.ids["tvdb"] = String(tvdb) }
        m.sources = [SourceStamp(source: "tvmaze", id: id, fetchedAt: now)]
        m.updatedAt = now
        return m
    }
}

// MARK: - IGDB (games). Docs: api-docs.igdb.com. Needs a Twitch application Client ID + Secret (free).

public actor IGDBTokenCache {
    var token: String?, expires: Date = .distantPast
    public init() {}
    func valid() -> String? { Date() < expires ? token : nil }
    func store(_ t: String, ttl: Double) { token = t; expires = Date().addingTimeInterval(max(60, ttl - 300)) }
}

public struct IGDB: Sendable {
    let http: HTTP
    let clientID: String, secret: String
    let cache: IGDBTokenCache
    public init(clientID: String, secret: String, transport: HTTPTransport, cache: IGDBTokenCache = IGDBTokenCache()) {
        self.clientID = clientID.trimmingCharacters(in: .whitespaces); self.secret = secret.trimmingCharacters(in: .whitespaces)
        http = HTTP(transport: transport); self.cache = cache
    }
    static let fields = "fields name,alternative_names.name,summary,storyline,cover.image_id,artworks.image_id,screenshots.image_id,first_release_date,genres.name,themes.name,game_modes.name,platforms.name,involved_companies.company.name,involved_companies.developer,involved_companies.publisher,franchises.name,collections.name,similar_games.name,websites.url,videos.video_id,total_rating,total_rating_count,keywords.name,hypes;"
    static func img(_ id: String?, _ size: String) -> String? { id.map { "https://images.igdb.com/igdb/image/upload/\(size)/\($0).jpg" } }

    func token() async throws -> String {
        if clientID.isEmpty || secret.isEmpty { throw SourceError.missingCredentials("IGDB") }
        if let t = await cache.valid() { return t }
        var c = URLComponents(string: "https://id.twitch.tv/oauth2/token")!
        c.queryItems = [URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "client_secret", value: secret), URLQueryItem(name: "grant_type", value: "client_credentials")]
        var r = URLRequest(url: c.url!); r.httpMethod = "POST"
        let j = try await http.json(r)
        guard let t = j["access_token"]?.string else { throw SourceError.missingCredentials("IGDB") }
        await cache.store(t, ttl: j["expires_in"]?.number ?? 3600)
        return t
    }

    func post(_ endpoint: String, _ body: String) async throws -> JSONValue {
        let t = try await token()
        var r = URLRequest(url: URL(string: "https://api.igdb.com/v4/\(endpoint)")!)
        r.httpMethod = "POST"; r.httpBody = Data(body.utf8)
        r.setValue(clientID, forHTTPHeaderField: "Client-ID"); r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        r.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        return try await http.json(r)
    }

    static func escape(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "") }

    public func search(_ q: String) async throws -> [SourceHit] {
        let j = try await post("games", "search \"\(IGDB.escape(q))\"; \(IGDB.fields) limit 20;")
        return (j.array ?? []).compactMap(IGDB.hit)
    }
    /// Popular / upcoming lists by an apicalypse `where`/`sort` clause.
    public func list(_ clause: String) async throws -> [SourceHit] {
        let j = try await post("games", "\(IGDB.fields) \(clause) limit 30;")
        return (j.array ?? []).compactMap(IGDB.hit)
    }
    public func upcoming(now: Date = Date()) async throws -> [SourceHit] {
        try await list("where first_release_date > \(Int(now.timeIntervalSince1970)) & hypes > 5; sort hypes desc;")
    }
    public func topRated() async throws -> [SourceHit] { try await list("where total_rating_count > 200; sort total_rating desc;") }
    public func similar(to id: String) async throws -> [SourceHit] {
        let j = try await post("games", "fields similar_games; where id = \(Int(id) ?? 0);")
        let ids = (j.array?.first?["similar_games"]?.array ?? []).compactMap(\.int).prefix(20)
        guard !ids.isEmpty else { return [] }
        return try await list("where id = (\(ids.map(String.init).joined(separator: ",")));")
    }

    static func hit(_ g: JSONValue) -> SourceHit? {
        guard let id = g["id"]?.int, let name = g["name"]?.string else { return nil }
        let year = g["first_release_date"]?.number.map { Calendar(identifier: .gregorian).component(.year, from: Date(timeIntervalSince1970: $0)) }
        return SourceHit(source: "igdb", sourceID: String(id), kind: .game, title: name, year: year,
                         poster: img(g["cover"]?["image_id"]?.string, "t_cover_big"), overview: g["summary"]?.string ?? "",
                         genres: g["genres"]?.names ?? [], score: g["total_rating"]?.number.map { $0 / 10 }, popularity: g["hypes"]?.number ?? g["total_rating_count"]?.number)
    }

    public func details(id: String, now: Date = Date()) async throws -> Metadata {
        let j = try await post("games", "\(IGDB.fields) where id = \(Int(id) ?? 0);")
        guard let g = j.array?.first else { throw SourceError.notFound }
        var m = IGDB.metadata(g, now: now)
        if let ttb = try? await post("game_time_to_beats", "fields normally,hastily,completely; where game_id = \(Int(id) ?? 0);"),
           let secs = ttb.array?.first?["normally"]?.number ?? ttb.array?.first?["hastily"]?.number, secs > 0 {
            m.timeToBeatHours = (secs / 3600 * 10).rounded() / 10
        }
        return m
    }

    static func metadata(_ g: JSONValue, now: Date) -> Metadata {
        let id = g["id"]?.int.map(String.init) ?? ""
        var m = Metadata(title: g["name"]?.string ?? "")
        m.altTitles = g["alternative_names"]?.names ?? []
        m.overview = [g["summary"]?.string, g["storyline"]?.string].compactMap { $0 }.joined(separator: "\n\n")
        m.poster = img(g["cover"]?["image_id"]?.string, "t_cover_big")
        m.backdrop = img((g["artworks"]?.array?.first ?? g["screenshots"]?.array?.first)?["image_id"]?.string, "t_1080p")
        if let t = g["first_release_date"]?.number { m.releaseDate = Day.key(Date(timeIntervalSince1970: t)) }
        m.genres = g["genres"]?.names ?? []; m.themes = g["themes"]?.names ?? []; m.gameModes = g["game_modes"]?.names ?? []
        m.platforms = g["platforms"]?.names ?? []; m.keywords = Array((g["keywords"]?.names ?? []).prefix(40))
        var credits: [Credit] = []
        for ic in g["involved_companies"]?.array ?? [] {
            guard let n = ic["company"]?["name"]?.string else { continue }
            if ic["developer"]?.bool == true { credits.append(Credit(name: n, role: .developer)) }
            if ic["publisher"]?.bool == true { credits.append(Credit(name: n, role: .publisher)) }
        }
        m.credits = credits
        m.franchise = g["franchises"]?.names.first
        m.collection = g["collections"]?.names.first
        m.relatedTitles = Array((g["similar_games"]?.names ?? []).prefix(10))
        m.website = (g["websites"]?.array ?? []).compactMap { $0["url"]?.string }.first
        if let v = g["videos"]?.array?.first?["video_id"]?.string { m.trailer = "https://www.youtube.com/watch?v=\(v)" }
        m.externalScore = g["total_rating"]?.number.map { ($0 / 10 * 10).rounded() / 10 }
        m.externalVotes = g["total_rating_count"]?.int
        m.popularity = g["hypes"]?.number
        m.ids["igdb"] = id
        m.sources = [SourceStamp(source: "igdb", id: id, fetchedAt: now)]
        m.updatedAt = now
        return m
    }
}

// MARK: - RAWG (games). Docs: api.rawg.io/docs. Needs a free key; attribution link to RAWG required.

public struct RAWG: Sendable {
    public static let attribution = "Game data from RAWG (rawg.io)."
    let http: HTTP
    let key: String
    public init(key: String, transport: HTTPTransport) { self.key = key.trimmingCharacters(in: .whitespaces); http = HTTP(transport: transport) }
    func get(_ path: String, _ p: [String: String] = [:]) async throws -> JSONValue {
        if key.isEmpty { throw SourceError.missingCredentials("RAWG") }
        var p = p; p["key"] = key
        return try await http.get("https://api.rawg.io/api" + path, p)
    }
    public func search(_ q: String) async throws -> [SourceHit] {
        let j = try await get("/games", ["search": q, "page_size": "20"])
        return (j["results"]?.array ?? []).compactMap(RAWG.hit)
    }
    static func hit(_ g: JSONValue) -> SourceHit? {
        guard let id = g["id"]?.int, let name = g["name"]?.string else { return nil }
        return SourceHit(source: "rawg", sourceID: String(id), kind: .game, title: name, year: Int((g["released"]?.string ?? "").prefix(4)),
                         poster: g["background_image"]?.string, genres: g["genres"]?.names ?? [],
                         score: g["rating"]?.number.map { $0 * 2 }, popularity: g["added"]?.number)
    }
    public func details(id: String, now: Date = Date()) async throws -> Metadata {
        RAWG.metadata(try await get("/games/\(id)"), now: now)
    }
    static func metadata(_ g: JSONValue, now: Date) -> Metadata {
        let id = g["id"]?.int.map(String.init) ?? ""
        var m = Metadata(title: g["name"]?.string ?? "")
        m.altTitles = (g["alternative_names"]?.array ?? []).compactMap(\.string)
        m.overview = g["description_raw"]?.string ?? stripHTML(g["description"]?.string ?? "")
        m.backdrop = g["background_image"]?.string; m.poster = g["background_image"]?.string
        m.releaseDate = g["released"]?.string
        m.genres = g["genres"]?.names ?? []
        m.keywords = Array((g["tags"]?.array ?? []).filter { ($0["language"]?.string ?? "eng") == "eng" }.compactMap { $0["name"]?.string }.prefix(30))
        m.platforms = (g["platforms"]?.array ?? []).compactMap { $0["platform"]?["name"]?.string }
        m.credits = (g["developers"]?.names ?? []).map { Credit(name: $0, role: .developer) } + (g["publishers"]?.names ?? []).map { Credit(name: $0, role: .publisher) }
        m.ageRating = g["esrb_rating"]?["name"]?.string
        m.website = g["website"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        m.externalScore = g["rating"]?.number.map { ($0 * 2 * 10).rounded() / 10 }
        if let h = g["playtime"]?.number, h > 0 { m.timeToBeatHours = h }
        m.ids["rawg"] = id
        m.sources = [SourceStamp(source: "rawg", id: id, fetchedAt: now)]
        m.updatedAt = now
        return m
    }
}

// MARK: - Wikidata (no key). Used for Arabic titles and aliases, matched by IMDb / IGDB IDs.

public struct Wikidata: Sendable {
    public static let attribution = "Titles from Wikidata (CC0)."
    let http: HTTP
    public init(transport: HTTPTransport) { http = HTTP(transport: transport) }

    /// Entity ID for an external ID property (P345 = IMDb, P5794 = IGDB game, P4835 = TheTVDB series).
    public func entity(property: String, value: String) async throws -> String? {
        let j = try await http.get("https://www.wikidata.org/w/api.php",
                                   ["action": "query", "list": "search", "srsearch": "haswbstatement:\(property)=\(value)", "format": "json", "srlimit": "1"])
        return j["query"]?["search"]?.array?.first?["title"]?.string
    }

    public struct Labels: Sendable, Equatable { public var arabic: String?; public var english: String?; public var aliases: [String] }

    public func labels(_ qid: String) async throws -> Labels {
        let j = try await http.get("https://www.wikidata.org/w/api.php",
                                   ["action": "wbgetentities", "ids": qid, "props": "labels|aliases", "languages": "ar|en", "format": "json"])
        return Wikidata.parseLabels(j, qid: qid)
    }
    static func parseLabels(_ j: JSONValue, qid: String) -> Labels {
        let e = j["entities"]?[qid]
        let aliases = ["ar", "en"].flatMap { (e?["aliases"]?[$0]?.array ?? []).compactMap { $0["value"]?.string } }
        return Labels(arabic: e?["labels"]?["ar"]?["value"]?.string, english: e?["labels"]?["en"]?["value"]?.string, aliases: aliases)
    }

    /// Adds the Arabic title and aliases to metadata that has an IMDb or IGDB ID.
    public func enrich(_ m: Metadata, kind: MediaKind) async -> Metadata {
        var m = m
        var qid = m.ids["wikidata"]
        if qid == nil {
            if let imdb = m.ids["imdb"] { qid = try? await entity(property: "P345", value: imdb) }
            else if kind == .game, let igdb = m.ids["igdb"] { qid = try? await entity(property: "P5794", value: igdb) }
        }
        guard let q = qid, let l = try? await labels(q) else { return m }
        m.ids["wikidata"] = q
        if m.localizedTitle == nil || m.localizedTitle == "", let ar = l.arabic, ar != m.title { m.localizedTitle = ar }
        for a in l.aliases where !m.altTitles.contains(a) && a != m.title { m.altTitles.append(a) }
        if !m.sources.contains(where: { $0.source == "wikidata" }) { m.sources.append(SourceStamp(source: "wikidata", id: q, fetchedAt: Date())) }
        return m
    }
}

// MARK: - Merging metadata from several sources

public enum MetadataMerge {
    /// Fills fields that are empty in `base` from `other`. Never replaces existing values. IDs and sources are unioned.
    public static func fillGaps(_ base: Metadata, with o: Metadata) -> Metadata {
        var m = base
        func fill<T>(_ kp: WritableKeyPath<Metadata, T?>) { if m[keyPath: kp] == nil { m[keyPath: kp] = o[keyPath: kp] } }
        func fillA<T>(_ kp: WritableKeyPath<Metadata, [T]>) { if m[keyPath: kp].isEmpty { m[keyPath: kp] = o[keyPath: kp] } }
        if m.overview.isEmpty { m.overview = o.overview }
        fill(\.originalTitle); fill(\.localizedTitle); fill(\.poster); fill(\.backdrop); fill(\.releaseDate); fill(\.endDate)
        fill(\.runtime); fill(\.franchise); fill(\.collection); fill(\.trailer); fill(\.ageRating); fill(\.website); fill(\.airStatus)
        fill(\.externalScore); fill(\.externalVotes); fill(\.popularity); fill(\.timeToBeatHours)
        fillA(\.genres); fillA(\.themes); fillA(\.keywords); fillA(\.countries); fillA(\.languages); fillA(\.credits)
        fillA(\.platforms); fillA(\.gameModes); fillA(\.relatedTitles); fillA(\.seasons)
        for a in o.altTitles where !m.altTitles.contains(a) && a != m.title { m.altTitles.append(a) }
        for (k, v) in o.ids where m.ids[k] == nil { m.ids[k] = v }
        for s in o.sources where !m.sources.contains(where: { $0.source == s.source && $0.id == s.id }) { m.sources.append(s) }
        m.updatedAt = [m.updatedAt, o.updatedAt].compactMap { $0 }.max()
        return m
    }

    /// A refresh from a source: fresh non-empty values replace old ones, except fields the user edited by hand.
    /// Empty fresh values never erase. Seasons are merged per season (a source with fewer seasons doesn't drop any).
    public static func refresh(_ old: Metadata, with fresh: Metadata) -> Metadata {
        var m = fillGaps(fresh, with: old)
        let keep = Set(old.userEdited)
        func k<T>(_ name: String, _ kp: WritableKeyPath<Metadata, T>) { if keep.contains(name) { m[keyPath: kp] = old[keyPath: kp] } }
        k("title", \.title); k("localizedTitle", \.localizedTitle); k("overview", \.overview); k("poster", \.poster); k("backdrop", \.backdrop)
        k("releaseDate", \.releaseDate); k("runtime", \.runtime); k("genres", \.genres); k("themes", \.themes); k("platforms", \.platforms)
        k("franchise", \.franchise); k("credits", \.credits)
        if !fresh.seasons.isEmpty {
            var byN = Dictionary(old.seasons.map { ($0.number, $0) }, uniquingKeysWith: { a, _ in a })
            for s in fresh.seasons {
                if let prev = byN[s.number], s.episodes.count < prev.episodes.count {
                    var merged = s
                    let have = Set(s.episodes.map(\.number))
                    merged.episodes += prev.episodes.filter { !have.contains($0.number) }
                    merged.episodes.sort { $0.number < $1.number }
                    byN[s.number] = merged
                } else { byN[s.number] = s }
            }
            m.seasons = byN.keys.sorted().map { byN[$0]! }
        }
        m.userEdited = old.userEdited
        m.title = m.title.isEmpty ? old.title : m.title
        return m
    }

    /// Is a source hit the same work as a library item? Source IDs first, then normalised title + year (±1).
    public static func matches(_ hit: SourceHit, _ it: MediaItem) -> Bool {
        if it.meta.ids[hit.source] == hit.sourceID { return true }
        guard hit.kind == it.kind else { return false }
        let keys = Duplicates.titleKeys(it)
        let hk = Set([hit.title, hit.originalTitle].compactMap { $0 }.map(TextNorm.titleKey))
        guard !keys.isDisjoint(with: hk) else { return false }
        if let a = hit.year, let b = it.year { return abs(a - b) <= 1 }
        return true
    }
}
