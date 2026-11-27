import Foundation

// MARK: - Text normalisation (Arabic + English)

public enum TextNorm {
    /// Lowercase, no diacritics/tashkeel/tatweel, unified alef/yaa/taa-marbuta, Arabic digits → Latin, punctuation → space.
    public static func normalize(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars {
            switch ch.value {
            case 0x064B...0x065F, 0x0670, 0x0640: continue                         // tashkeel, superscript alef, tatweel
            case 0x0622, 0x0623, 0x0625, 0x0671: out.unicodeScalars.append("ا")     // آ أ إ ٱ
            case 0x0649: out.unicodeScalars.append("ي")                             // ى
            case 0x0629: out.unicodeScalars.append("ه")                             // ة
            case 0x0624: out.unicodeScalars.append("و")                             // ؤ
            case 0x0626: out.unicodeScalars.append("ي")                             // ئ
            case 0x0660...0x0669: out.unicodeScalars.append(Unicode.Scalar(ch.value - 0x0660 + 0x30)!)
            case 0x06F0...0x06F9: out.unicodeScalars.append(Unicode.Scalar(ch.value - 0x06F0 + 0x30)!)
            default:
                if CharacterSet.alphanumerics.contains(ch) { out.unicodeScalars.append(ch) } else { out.unicodeScalars.append(" ") }
            }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    /// Title key for duplicate detection: normalised, leading articles and subtitle punctuation removed.
    public static func titleKey(_ s: String) -> String {
        var t = normalize(s.replacingOccurrences(of: "&", with: " and "))
        for a in ["the ", "a ", "an "] where t.hasPrefix(a) { t = String(t.dropFirst(a.count)) }
        if t.hasPrefix("ال") && t.count > 4 { t = String(t.dropFirst(2)) }
        return t.replacingOccurrences(of: " ", with: "")
    }

    public static func tokens(_ s: String) -> [String] { normalize(s).split(separator: " ").map(String.init) }
}

// MARK: - Library filter (used by the library, smart lists and natural-language search)

public enum SortKey: String, Codable, Sendable, CaseIterable {
    case myOrder, recentlyUpdated, recentlyAdded, title, rating, releaseDate, runtime, playtime, externalScore
}

public struct LibraryFilter: Codable, Hashable, Sendable {
    public var kinds: Set<MediaKind> = []
    public var statuses: Set<TrackStatus> = []
    public var text: String = ""
    public var genres: [String] = []          // all must match (genre, theme or keyword)
    public var themes: [String] = []          // all must match (theme, keyword or genre)
    public var people: [String] = []
    public var platforms: [String] = []
    public var tags: [String] = []
    public var minRating: Double?             // personal rating
    public var maxRating: Double?
    public var minExternalScore: Double?
    public var yearFrom: Int?
    public var yearTo: Int?
    public var maxRuntime: Int?               // minutes (episode runtime for TV)
    public var minRuntime: Int?
    public var favoritesOnly = false
    public var highlyRated = false            // my rating ≥ 8, or (unrated) source score ≥ 7.5
    public var notFinished = false            // "I haven't watched/played"
    public var finishedOnly = false
    public var includeHidden = false
    public var sort: SortKey = .myOrder
    public var ascending = false

    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kinds = c.v(.kinds, []); statuses = c.v(.statuses, []); text = c.v(.text, ""); genres = c.v(.genres, []); themes = c.v(.themes, [])
        people = c.v(.people, []); platforms = c.v(.platforms, []); tags = c.v(.tags, []); minRating = c.o(.minRating); maxRating = c.o(.maxRating)
        minExternalScore = c.o(.minExternalScore); yearFrom = c.o(.yearFrom); yearTo = c.o(.yearTo); maxRuntime = c.o(.maxRuntime)
        minRuntime = c.o(.minRuntime); favoritesOnly = c.v(.favoritesOnly, false); highlyRated = c.v(.highlyRated, false)
        notFinished = c.v(.notFinished, false); finishedOnly = c.v(.finishedOnly, false); includeHidden = c.v(.includeHidden, false)
        sort = c.v(.sort, .myOrder); ascending = c.v(.ascending, false)
    }

    public var isEmpty: Bool { self == LibraryFilter() }

    public func matches(_ it: MediaItem, playMinutes: Int = 0) -> Bool {
        if !includeHidden && it.user.hidden { return false }
        if !kinds.isEmpty && !kinds.contains(it.kind) { return false }
        if !statuses.isEmpty { guard let s = it.user.status, statuses.contains(s) else { return false } }
        if favoritesOnly && !it.user.favorite { return false }
        if notFinished && it.isDone { return false }
        if finishedOnly && !it.isDone { return false }
        if highlyRated {
            if let r = it.user.rating { if r < 8 { return false } }
            else if (it.meta.externalScore ?? 0) < 7.5 { return false }
        }
        if let m = minRating { guard let r = it.user.rating, r >= m else { return false } }
        if let m = maxRating { guard let r = it.user.rating, r <= m else { return false } }
        if let m = minExternalScore { guard let r = it.meta.externalScore, r >= m else { return false } }
        if let y = yearFrom { guard let iy = it.year, iy >= y else { return false } }
        if let y = yearTo { guard let iy = it.year, iy <= y else { return false } }
        if let m = maxRuntime { guard let r = it.meta.runtime, r <= m else { return false } }
        if let m = minRuntime { guard let r = it.meta.runtime, r >= m else { return false } }
        let descriptors = (it.meta.genres + it.meta.themes + it.meta.keywords).map(TextNorm.normalize)
        for g in genres + themes {
            let n = TextNorm.normalize(g)
            if !descriptors.contains(where: { $0.contains(n) }) { return false }
        }
        if !people.isEmpty {
            let names = it.meta.credits.map { TextNorm.normalize($0.name) }
            for p in people where !names.contains(where: { $0.contains(TextNorm.normalize(p)) }) { return false }
        }
        if !platforms.isEmpty {
            let pl = (it.meta.platforms + [it.user.game?.platform ?? ""]).map(TextNorm.normalize)
            if !platforms.contains(where: { p in pl.contains { $0.contains(TextNorm.normalize(p)) } }) { return false }
        }
        if !tags.isEmpty {
            let t = Set(it.user.tags.map(TextNorm.normalize))
            if !tags.allSatisfy({ t.contains(TextNorm.normalize($0)) }) { return false }
        }
        if !text.isEmpty && SearchIndex.score(it, query: text) == 0 { return false }
        return true
    }

    public func apply(_ items: [MediaItem], playMinutes: [String: Int] = [:]) -> [MediaItem] {
        let f = items.filter { matches($0) }
        let sorted: [MediaItem]
        switch sort {
        case .title: sorted = f.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .rating: sorted = f.sorted { ($0.user.rating ?? -1) > ($1.user.rating ?? -1) }
        case .releaseDate: sorted = f.sorted { ($0.meta.releaseDate ?? "") > ($1.meta.releaseDate ?? "") }
        case .runtime: sorted = f.sorted { ($0.meta.runtime ?? 0) > ($1.meta.runtime ?? 0) }
        case .playtime: sorted = f.sorted { (playMinutes[$0.id] ?? 0) > (playMinutes[$1.id] ?? 0) }
        case .externalScore: sorted = f.sorted { ($0.meta.externalScore ?? -1) > ($1.meta.externalScore ?? -1) }
        case .myOrder: sorted = LibraryFilter.myOrder(f)
        case .recentlyAdded: sorted = f.sorted { $0.user.addedAt > $1.user.addedAt }
        case .recentlyUpdated: sorted = f.sorted { $0.user.updatedAt > $1.user.updatedAt }
        }
        return ascending ? sorted.reversed() : sorted
    }

    /// The user's personal order: categories in Movies → TV → Games order, each by its permanent position;
    /// items without a position follow, oldest added first. Never alphabetic, never by date or popularity.
    public static func myOrder(_ items: [MediaItem]) -> [MediaItem] {
        let rank: [MediaKind: Int] = [.movie: 0, .tv: 1, .game: 2]
        return items.sorted { a, b in
            if a.kind != b.kind { return rank[a.kind]! < rank[b.kind]! }
            switch (a.user.position, b.user.position) {
            case let (x?, y?): return x != y ? x < y : a.user.addedAt < b.user.addedAt
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.user.addedAt < b.user.addedAt
            }
        }
    }
}

// MARK: - Unified text search

public enum SearchIndex {
    /// Relevance of an item for a text query (0 = no match). Searches titles (all languages and aliases),
    /// people, companies, genres, themes, franchise, platforms, tags and notes.
    public static func score(_ it: MediaItem, query: String) -> Int {
        let q = TextNorm.normalize(query)
        guard !q.isEmpty else { return 1 }
        let titles = ([it.meta.title, it.meta.originalTitle, it.meta.localizedTitle].compactMap { $0 } + it.meta.altTitles).map(TextNorm.normalize)
        if titles.contains(q) { return 100 }
        if titles.contains(where: { $0.hasPrefix(q) }) { return 80 }
        if titles.contains(where: { $0.contains(q) }) { return 60 }
        let qt = q.split(separator: " ").map(String.init)
        let fields: [(String, Int)] = [
            (titles.joined(separator: " "), 12),
            (it.meta.credits.map(\.name).map(TextNorm.normalize).joined(separator: " "), 8),
            ((it.meta.franchise ?? "") + " " + (it.meta.collection ?? ""), 8),
            ((it.meta.genres + it.meta.themes + it.meta.keywords).map(TextNorm.normalize).joined(separator: " "), 5),
            ((it.meta.platforms + it.user.tags).map(TextNorm.normalize).joined(separator: " "), 5),
            (TextNorm.normalize(it.user.notes + " " + it.user.review), 2),
        ].map { (TextNorm.normalize($0.0), $0.1) }
        var total = 0
        for t in qt {
            var best = 0
            for (f, w) in fields where f.contains(t) { best = max(best, w) }
            if best == 0 { return 0 }   // every word must appear somewhere
            total += best
        }
        return total
    }

    public static func search(_ items: [MediaItem], _ query: String, limit: Int = 200) -> [MediaItem] {
        items.map { ($0, score($0, query: query)) }.filter { $0.1 > 0 }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.user.updatedAt > $1.0.user.updatedAt }
            .prefix(limit).map(\.0)
    }

    /// People / companies matching the query, with how many library items each appears in.
    public static func people(_ items: [MediaItem], _ query: String) -> [(name: String, roles: Set<CreditRole>, count: Int)] {
        let q = TextNorm.normalize(query)
        guard q.count >= 2 else { return [] }
        var acc: [String: (Set<CreditRole>, Int)] = [:]
        for it in items {
            for c in Set(it.meta.credits) where TextNorm.normalize(c.name).contains(q) {
                var e = acc[c.name] ?? ([], 0); e.0.insert(c.role); e.1 += 1; acc[c.name] = e
            }
        }
        return acc.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.2 > $1.2 }
    }
}

// MARK: - Natural-language search → inspectable filters

/// One understood piece of a natural-language query. The UI shows each as a removable chip.
public struct QueryChip: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case kind, genre, theme, yearBefore, yearAfter, yearIn, minRating, maxRating, highlyRated, maxRuntime, minRuntime, notFinished, finished, favorite, status, similarTo, person, platform, text }
    public let kind: Kind
    public let value: String
    public let label: String     // what the user sees (Arabic or English)
    public var id: String { kind.rawValue + ":" + value }
}

public struct ParsedQuery: Sendable {
    public var chips: [QueryChip]
    public var filter: LibraryFilter { NLQuery.filter(from: chips) }
    public var similarTo: String? { chips.first { $0.kind == .similarTo }?.value }
}

public enum NLQuery {
    static let kindWords: [(MediaKind, [String])] = [
        (.movie, ["movie", "movies", "film", "films", "فيلم", "افلام", "الافلام", "فلم", "الفيلم"]),
        (.tv, ["show", "shows", "series", "tv", "مسلسل", "مسلسلات", "المسلسلات", "المسلسل", "برنامج"]),
        (.game, ["game", "games", "لعبه", "العاب", "الالعاب", "اللعبه"]),
    ]
    /// Genre/theme vocabulary: query words → canonical names that sources actually use.
    static let vocab: [(canonical: String, isTheme: Bool, words: [String])] = [
        ("Action", false, ["action", "اكشن", "حركه"]),
        ("Adventure", false, ["adventure", "مغامره", "مغامرات"]),
        ("Animation", false, ["animation", "animated", "انمي", "رسوم", "انيميشن", "anime"]),
        ("Comedy", false, ["comedy", "funny", "كوميدي", "كوميديا", "مضحك"]),
        ("Crime", false, ["crime", "جريمه", "جرائم", "اجرام"]),
        ("Documentary", false, ["documentary", "وثائقي"]),
        ("Drama", false, ["drama", "dramas", "دراما"]),
        ("Family", false, ["family", "عائلي"]),
        ("Fantasy", false, ["fantasy", "خيال", "فانتازيا"]),
        ("History", false, ["history", "historical", "تاريخي"]),
        ("Horror", false, ["horror", "scary", "رعب"]),
        ("Mystery", false, ["mystery", "غموض"]),
        ("Romance", false, ["romance", "romantic", "رومانسي", "رومانسيه"]),
        ("Science Fiction", false, ["scifi", "sci", "خيال علمي"]),
        ("Thriller", false, ["thriller", "thrillers", "اثاره", "تشويق"]),
        ("War", false, ["war", "حرب", "حروب"]),
        ("Western", false, ["western", "غربي", "كاوبوي"]),
        ("Role-playing", false, ["rpg", "role", "تقمص"]),
        ("Shooter", false, ["shooter", "shooting", "تصويب"]),
        ("Racing", false, ["racing", "سباق"]),
        ("Sport", false, ["sport", "sports", "رياضه", "رياضي"]),
        ("Strategy", false, ["strategy", "استراتيجيه"]),
        ("Puzzle", false, ["puzzle", "الغاز"]),
        ("Fighting", false, ["fighting", "قتال"]),
        ("Platform", false, ["platformer", "منصات"]),
        ("Psycholog", true, ["psychological", "نفسي", "نفسيه"]),
        ("Dark", true, ["dark", "مظلم", "مظلمه", "سوداوي", "قاتم"]),
        ("Open world", true, ["open", "عالم مفتوح", "openworld"]),
        ("Survival", true, ["survival", "نجاه"]),
        ("Stealth", true, ["stealth", "تخفي"]),
        ("Post-apocalyptic", true, ["apocalyptic", "postapocalyptic", "نهايه العالم"]),
        ("Heist", true, ["heist", "سرقه"]),
        ("Superhero", true, ["superhero", "superheroes", "ابطال خارقين"]),
        ("Time travel", true, ["time travel", "سفر عبر الزمن"]),
        ("Cyberpunk", true, ["cyberpunk", "سايبربانك"]),
    ]
    static let stop: Set<String> = ["find", "me", "show", "list", "with", "a", "an", "the", "of", "that", "i", "my", "and", "per", "episode",
                                    "ابحث", "عن", "اعرض", "لي", "في", "من", "ذات", "مع", "و", "اريد", "ابي", "ابغى", "التي", "اللي", "حلقه", "الحلقه", "لكل"]

    public static func parse(_ raw: String, arabic: Bool = true) -> ParsedQuery {
        var chips: [QueryChip] = []
        var text = " " + TextNorm.normalize(raw) + " "
        func L(_ ar: String, _ en: String) -> String { arabic ? ar : en }
        func take(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            var groups: [String] = []
            for i in 0..<m.numberOfRanges { groups.append(Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "") }
            if let r = Range(m.range, in: text) { text.replaceSubrange(r, with: " ") }
            return groups
        }

        // "similar to X" / "مشابه لـ X" — consumes the rest of the query as the title.
        if let g = take(#" (?:similar to|like|games like|movies like|shows like|مشابه[هة]? ل|مشابه[هة]? لـ|تشبه|يشبه|مثل) (.+)$"#) {
            let title = g[1].trimmingCharacters(in: .whitespaces)
            if !title.isEmpty { chips.append(QueryChip(kind: .similarTo, value: title, label: L("مشابه لـ «\(title)»", "Similar to “\(title)”"))) }
        }
        // Years
        if let g = take(#" (?:released )?(?:before|قبل|اقدم من) (\d{4}) "#) { chips.append(QueryChip(kind: .yearBefore, value: g[1], label: L("قبل \(g[1])", "Before \(g[1])"))) }
        if let g = take(#" (?:released )?(?:after|since|بعد|منذ) (\d{4}) "#) { chips.append(QueryChip(kind: .yearAfter, value: g[1], label: L("بعد \(g[1])", "After \(g[1])"))) }
        if let g = take(#" (?:from|in|سنه|عام|في) (\d{4}) "#) { chips.append(QueryChip(kind: .yearIn, value: g[1], label: L("سنة \(g[1])", "Year \(g[1])"))) }
        // Ratings
        if let g = take(#" (?:with )?(?:a )?(?:rating|rated|تقييم|تقييمها|تقييمه|بتقييم) (?:above|over|more than|greater than|فوق|اكثر من|اعلي من|اكبر من) (\d+(?:\.\d)?) "#) {
            chips.append(QueryChip(kind: .minRating, value: g[1], label: L("تقييمي فوق \(g[1])", "My rating above \(g[1])")))
        }
        if let g = take(#" (?:with )?(?:a )?(?:rating|rated|تقييم|تقييمها|تقييمه|بتقييم) (?:below|under|less than|تحت|اقل من) (\d+(?:\.\d)?) "#) {
            chips.append(QueryChip(kind: .maxRating, value: g[1], label: L("تقييمي تحت \(g[1])", "My rating below \(g[1])")))
        }
        if take(#" (?:highly rated|top rated|best|عاليه التقييم|عالي التقييم|الاعلي تقييما|افضل) "#) != nil {
            chips.append(QueryChip(kind: .highlyRated, value: "8", label: L("عالية التقييم (8+)", "Highly rated (8+)")))
        }
        // Runtime
        if let g = take(#" (?:shorter than|under|less than|اقصر من|اقل من) (\d+) (?:minutes|minute|mins|min|دقيقه|دقائق|د) "#) {
            chips.append(QueryChip(kind: .maxRuntime, value: g[1], label: L("أقصر من \(g[1]) دقيقة", "Shorter than \(g[1]) min")))
        }
        if let g = take(#" (?:longer than|over|more than|اطول من|اكثر من) (\d+) (?:minutes|minute|mins|min|دقيقه|دقائق|د) "#) {
            chips.append(QueryChip(kind: .minRuntime, value: g[1], label: L("أطول من \(g[1]) دقيقة", "Longer than \(g[1]) min")))
        }
        // Finished / not
        if take(#" (?:i (?:have not|haven t|havent) (?:watched|seen|played|finished)|not watched|unwatched|unplayed|لم اشاهد|لم اشاهدها|ما شفت|ما شفتها|لم العب|ما لعبت|غير مشاهد|لم اكمل) "#) != nil {
            chips.append(QueryChip(kind: .notFinished, value: "1", label: L("لم أنهِها", "Not finished")))
        }
        if take(#" (?:completed|finished|watched|played|beaten|المكتمله|مكتمله|اكملتها|انهيتها|شاهدتها|لعبتها|المنتهيه) "#) != nil {
            chips.append(QueryChip(kind: .finished, value: "1", label: L("أنهيتها", "Finished")))
        }
        if take(#" (?:favorite|favourite|favorites|مفضله|المفضله|مفضلتي) "#) != nil {
            chips.append(QueryChip(kind: .favorite, value: "1", label: L("المفضلة", "Favorites")))
        }
        // Multi-word vocab first (e.g. "خيال علمي", "open world")
        for v in vocab {
            for w in v.words.map(TextNorm.normalize).sorted(by: { $0.count > $1.count }) where text.contains(" \(w) ") || (w == "sci" && text.contains(" sci fi ")) {
                let label = v.canonical == "Psycholog" ? L("نفسي", "Psychological") : v.canonical
                chips.append(QueryChip(kind: v.isTheme ? .theme : .genre, value: v.canonical, label: label))
                text = text.replacingOccurrences(of: " \(w) ", with: " ")
                if w == "sci" { text = text.replacingOccurrences(of: " fi ", with: " ") }
                break
            }
        }
        if text.contains(" world ") { text = text.replacingOccurrences(of: " world ", with: " ") }
        if text.contains(" fiction ") { text = text.replacingOccurrences(of: " fiction ", with: " ") }
        // Kinds
        for (k, raw) in kindWords {
            let words = raw.map(TextNorm.normalize)
            guard words.contains(where: { text.contains(" \($0) ") }) else { continue }
            chips.append(QueryChip(kind: .kind, value: k.rawValue, label: L(["movie": "أفلام", "tv": "مسلسلات", "game": "ألعاب"][k.rawValue]!, ["movie": "Movies", "tv": "Shows", "game": "Games"][k.rawValue]!)))
            for w in words { text = text.replacingOccurrences(of: " \(w) ", with: " ") }
        }
        // Whatever is left (minus filler words) stays as a visible text filter — never silently dropped, never invented.
        let stopN = Set(stop.map(TextNorm.normalize))
        let rest = text.split(separator: " ").map(String.init).filter { !stopN.contains($0) && !$0.isEmpty }
        if !rest.isEmpty {
            let t = rest.joined(separator: " ")
            chips.append(QueryChip(kind: .text, value: t, label: L("نص: «\(t)»", "Text: “\(t)”")))
        }
        return ParsedQuery(chips: chips)
    }

    public static func filter(from chips: [QueryChip]) -> LibraryFilter {
        var f = LibraryFilter()
        for c in chips {
            switch c.kind {
            case .kind: if let k = MediaKind(rawValue: c.value) { f.kinds.insert(k) }
            case .genre: f.genres.append(c.value)
            case .theme: f.themes.append(c.value)
            case .yearBefore: if let y = Int(c.value) { f.yearTo = y - 1 }
            case .yearAfter: if let y = Int(c.value) { f.yearFrom = y + 1 }
            case .yearIn: if let y = Int(c.value) { f.yearFrom = y; f.yearTo = y }
            case .minRating: f.minRating = Double(c.value).map { $0 + 0.0001 }
            case .maxRating: f.maxRating = Double(c.value).map { $0 - 0.0001 }
            case .highlyRated: f.highlyRated = true
            case .maxRuntime: f.maxRuntime = Int(c.value).map { $0 - 1 }
            case .minRuntime: f.minRuntime = Int(c.value).map { $0 + 1 }
            case .notFinished: f.notFinished = true
            case .finished: f.finishedOnly = true
            case .favorite: f.favoritesOnly = true
            case .status: if let s = TrackStatus(rawValue: c.value) { f.statuses.insert(s) }
            case .person: f.people.append(c.value)
            case .platform: f.platforms.append(c.value)
            case .text: f.text = c.value
            case .similarTo: break
            }
        }
        return f
    }
}
