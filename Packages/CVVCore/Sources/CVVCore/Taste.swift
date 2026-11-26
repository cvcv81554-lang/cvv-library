import Foundation

// MARK: - Features: what an item "is", from its metadata only

public enum Concepts {
    /// Cross-media concept lexicon. Matched against genres, themes and keywords of movies, shows and games alike,
    /// so a crime game and a crime show share "crime". Broad concepts count less (they alone never justify a match).
    public static let lexicon: [(id: String, broad: Bool, triggers: [String])] = [
        ("crime", false, ["crime", "heist", "gangster", "mafia", "cartel", "drug", "organized crime", "criminal"]),
        ("detective", false, ["detective", "investigation", "whodunit", "police", "murder"]),
        ("psychological", false, ["psycholog", "paranoia", "mental", "obsession", "mind", "madness"]),
        ("dark", false, ["dark", "noir", "bleak", "grim", "brutal", "violence", "nihilis"]),
        ("revenge", false, ["revenge", "vengeance"]),
        ("horror", false, ["horror", "zombie", "monster", "supernatural", "vampire", "slasher", "haunted"]),
        ("scifi", false, ["science fiction", "sci-fi", "sci fi", "space", "alien", "dystopia", "robot", "futur", "artificial intelligence"]),
        ("cyberpunk", false, ["cyberpunk"]),
        ("timetravel", false, ["time travel", "time loop"]),
        ("fantasy", false, ["fantasy", "magic", "dragon", "mytholog", "medieval", "sword", "sorcer"]),
        ("war", false, ["war", "military", "soldier", "warfare", "battlefield"]),
        ("history", false, ["histor", "period piece", "ancient", "world war"]),
        ("western", false, ["western", "cowboy", "frontier", "outlaw", "wild west"]),
        ("mystery", false, ["mystery", "conspiracy", "secret", "puzzle"]),
        ("thriller", false, ["thriller", "suspense", "espionage", "spy"]),
        ("survival", false, ["survival", "apocalyp", "wasteland", "stranded"]),
        ("superhero", false, ["superhero", "comic book", "super power", "based on comic"]),
        ("comingofage", false, ["coming of age", "teen", "high school", "growing up"]),
        ("family", false, ["family", "kids", "children"]),
        ("romance", false, ["romance", "romantic", "love story"]),
        ("openworld", false, ["open world", "sandbox", "exploration"]),
        ("stealth", false, ["stealth"]),
        ("sports", false, ["sport", "football", "racing", "boxing", "basketball"]),
        ("music", false, ["music", "musical", "band"]),
        ("politics", false, ["politic", "election", "government", "power struggle"]),
        ("animation", true, ["animation", "anime", "animated"]),
        ("comedy", true, ["comedy", "funny", "humor", "satire", "parody", "sitcom"]),
        ("drama", true, ["drama"]),
        ("action", true, ["action", "shooter", "fighting", "hack and slash", "beat 'em up"]),
        ("adventure", true, ["adventure"]),
    ]
    public static let labels: [String: (ar: String, en: String)] = [
        "crime": ("الجريمة", "crime"), "detective": ("التحقيق", "detective stories"), "psychological": ("القصص النفسية", "psychological stories"),
        "dark": ("الأجواء المظلمة", "dark tone"), "revenge": ("الانتقام", "revenge"), "horror": ("الرعب", "horror"), "scifi": ("الخيال العلمي", "science fiction"),
        "cyberpunk": ("السايبربانك", "cyberpunk"), "timetravel": ("السفر عبر الزمن", "time travel"), "fantasy": ("الفانتازيا", "fantasy"), "war": ("الحرب", "war"),
        "history": ("التاريخ", "history"), "western": ("الغرب الأمريكي", "westerns"), "mystery": ("الغموض", "mystery"), "thriller": ("الإثارة", "thrillers"),
        "survival": ("النجاة", "survival"), "superhero": ("الأبطال الخارقين", "superheroes"), "comingofage": ("النضوج", "coming of age"),
        "family": ("العائلي", "family"), "romance": ("الرومانسية", "romance"), "openworld": ("العوالم المفتوحة", "open worlds"), "stealth": ("التخفي", "stealth"),
        "sports": ("الرياضة", "sports"), "music": ("الموسيقى", "music"), "politics": ("السياسة", "politics"), "animation": ("الرسوم المتحركة", "animation"),
        "comedy": ("الكوميديا", "comedy"), "drama": ("الدراما", "drama"), "action": ("الأكشن", "action"), "adventure": ("المغامرة", "adventure"),
    ]
    public static func of(_ m: Metadata) -> Set<String> {
        let text = (m.genres + m.themes + m.keywords + m.gameModes).map { $0.lowercased() }
        var out = Set<String>()
        for c in lexicon where c.triggers.contains(where: { t in text.contains { $0.contains(t) } }) { out.insert(c.id) }
        return out
    }
    public static func isBroad(_ id: String) -> Bool { lexicon.first { $0.id == id }?.broad ?? false }
}

public enum LengthClass: String, Sendable { case short, medium, long }

public enum Features {
    /// Approximate time to finish, in hours (movie runtime, all episodes, or a game's main story).
    public static func hours(_ it: MediaItem) -> Double? {
        switch it.kind {
        case .movie: return it.meta.runtime.map { Double($0) / 60 }
        case .tv:
            let eps = it.meta.allEpisodes.filter { $0.season > 0 }
            guard !eps.isEmpty else { return nil }
            return Double(eps.reduce(0) { $0 + ($1.runtime ?? it.meta.runtime ?? 40) }) / 60
        case .game: return it.meta.timeToBeatHours
        }
    }
    public static func length(_ it: MediaItem) -> LengthClass? {
        guard let h = hours(it) else { return nil }
        switch it.kind {
        case .movie: return h < 1.6 ? .short : h > 2.4 ? .long : .medium
        case .tv: return h < 10 ? .short : h > 40 ? .long : .medium
        case .game: return h < 10 ? .short : h > 40 ? .long : .medium
        }
    }

    /// Feature → weight. Only metadata, never personal data.
    public static func of(_ it: MediaItem) -> [String: Double] {
        var f: [String: Double] = [:]
        let m = it.meta
        for g in m.genres { f["genre:" + TextNorm.normalize(g)] = 1 }
        for t in m.themes { f["theme:" + TextNorm.normalize(t)] = 0.8 }
        for k in m.keywords.prefix(15) { f["kw:" + TextNorm.normalize(k)] = 0.4 }
        for c in Concepts.of(m) { f["concept:" + c] = Concepts.isBroad(c) ? 0.4 : 1 }
        for c in m.credits {
            switch c.role {
            case .director, .creator, .developer: f["person:" + c.name] = 1
            case .writer: f["person:" + c.name] = 0.7
            case .cast where (c.order ?? 99) < 4: f["person:" + c.name] = 0.5
            case .publisher, .studio: f["company:" + c.name] = 0.3
            default: break
            }
        }
        if let fr = m.franchise ?? m.collection { f["franchise:" + TextNorm.normalize(fr)] = 1 }
        for c in m.countries.prefix(2) { f["country:" + c] = 0.3 }
        for l in m.languages.prefix(1) { f["lang:" + l] = 0.3 }
        for gm in m.gameModes { f["mode:" + TextNorm.normalize(gm)] = 0.3 }
        if let l = length(it) { f["len:\(it.kind.rawValue):\(l.rawValue)"] = 0.6 }
        if let y = m.year { f["era:\(y / 10 * 10)s"] = 0.3 }
        f["kind:" + it.kind.rawValue] = 0.2
        return f
    }

    /// Human label for a feature key.
    public static func label(_ key: String, arabic: Bool) -> String {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return key }
        let v = parts[1]
        switch parts[0] {
        case "concept": return Concepts.labels[v].map { arabic ? $0.ar : $0.en } ?? v
        case "genre": return arabic ? "نوع «\(v)»" : "genre “\(v)”"
        case "theme": return arabic ? "ثيمة «\(v)»" : "theme “\(v)”"
        case "kw": return arabic ? "«\(v)»" : "“\(v)”"
        case "person": return v
        case "company": return v
        case "franchise": return arabic ? "سلسلة «\(v)»" : "the “\(v)” franchise"
        case "country": return arabic ? "من \(v)" : "from \(v)"
        case "lang": return arabic ? "لغة \(v)" : "\(v) language"
        case "mode": return v
        case "era": return arabic ? "حقبة \(v)" : "the \(v)"
        case "len":
            let p = v.split(separator: ":").map(String.init)
            let l = p.last ?? ""
            if arabic { return ["short": "التجارب القصيرة", "medium": "التجارب المتوسطة", "long": "التجارب الطويلة"][l] ?? l }
            return ["short": "short experiences", "medium": "medium-length experiences", "long": "long experiences"][l] ?? l
        case "kind": return arabic ? (["movie": "الأفلام", "tv": "المسلسلات", "game": "الألعاب"][v] ?? v) : (["movie": "movies", "tv": "shows", "game": "games"][v] ?? v)
        default: return v
        }
    }
}

// MARK: - Feedback and memory

public struct RecFeedback: Codable, Hashable, Sendable {
    public enum Action: String, Codable, Sendable { case notInterested, hide, moreLike, lessLike, added, rated }
    public var key: String            // library item id or "source:id"
    public var action: Action
    public var value: Double?         // rating given to the recommendation (0–10)
    public var features: [String]     // the item's main features when the feedback was given
    public var date: Date
    public init(key: String, action: Action, value: Double? = nil, features: [String], date: Date = Date()) {
        self.key = key; self.action = action; self.value = value; self.features = features; self.date = date
    }
}

public struct PredictionLog: Codable, Hashable, Sendable {
    public var itemID: String
    public var kind: MediaKind
    public var predicted: Double
    public var actual: Double?
    public var date: Date
    public init(itemID: String, kind: MediaKind, predicted: Double, actual: Double? = nil, date: Date = Date()) {
        self.itemID = itemID; self.kind = kind; self.predicted = predicted; self.actual = actual; self.date = date
    }
}

/// A learned preference, kept locally so the user can inspect, confirm, correct or delete it.
public struct PreferenceMemory: Codable, Hashable, Sendable, Identifiable {
    public enum Confirmation: String, Codable, Sendable { case unconfirmed, confirmed, rejected }
    public var id: String              // feature key
    public var strength: Double        // −1…1
    public var evidence: Int
    public var confidence: Double      // 0…1
    public var examples: [String]      // item ids
    public var firstDetected: Date
    public var lastUpdated: Date
    public var source: String          // "ratings", "completion", "feedback"…
    public var confirmation: Confirmation
}

/// Everything the intelligence engine remembers. Resetting it never touches the library.
public struct IntelligenceState: Codable, Sendable {
    public var feedback: [RecFeedback] = []
    public var predictions: [PredictionLog] = []
    public var memory: [String: PreferenceMemory] = [:]
    public var dismissedArchetypes: [String] = []
    public var excludedItems: [String] = []      // never learn from these
    public var paused = false
    public var answeredQuestions: [String] = []  // active-learning question ids
    public var recentPicks: [String: Date] = [:] // today's pick history (avoid repeats)
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        feedback = c.v(.feedback, []); predictions = c.v(.predictions, []); memory = c.v(.memory, [:])
        dismissedArchetypes = c.v(.dismissedArchetypes, []); excludedItems = c.v(.excludedItems, []); paused = c.v(.paused, false)
        answeredQuestions = c.v(.answeredQuestions, []); recentPicks = c.v(.recentPicks, [:])
    }
}

// MARK: - The taste profile

public struct FeatureStat: Sendable, Hashable {
    public var sum = 0.0          // Σ signal × weight
    public var weight = 0.0       // Σ weight
    public var n = 0
    public var examples: [String] = []
    public var mean: Double { weight > 0 ? sum / weight : 0 }
    /// Shrunk towards 0 until there is enough evidence.
    public var shrunk: Double { weight > 0 ? sum / (weight + 2.5) : 0 }
}

public struct Signal: Sendable { public let item: MediaItem; public let value: Double; public let date: Date; public let reasons: [String] }

public struct TasteProfile: Sendable {
    public var signals: [Signal]
    public var stats: [String: FeatureStat]
    public var statsByKind: [MediaKind: [String: FeatureStat]]
    public var meanRating: Double
    public var meanRatingByKind: [MediaKind: Double]
    public var ratingSD: Double
    public var built: Date
    public var itemCount: Int { signals.count }
}

public enum TasteEngine {
    /// How much the user liked an item, from their own data only (nil = no evidence at all).
    public static func signal(_ it: MediaItem, events: [ActivityEvent], mean: Double, sd: Double) -> (Double, [String])? {
        var s = 0.0, reasons: [String] = [], has = false
        if let r = it.user.rating { s += max(-2, min(2, (r - mean) / max(sd, 1))); reasons.append("rating"); has = true }
        if it.user.favorite { s += 1; reasons.append("favorite"); has = true }
        if let st = it.user.status {
            if st.isDone { s += 0.3; reasons.append("completion"); has = true }
            if st == .completed100 || st == .rewatched { s += 0.3 }
            if st.isStopped { s -= 1; reasons.append("abandoned"); has = true }
            if st.isPlanned, let i = it.user.interest { s += Double(i - 3) * 0.2; reasons.append("interest"); has = true }
        }
        let views = events.filter { $0.kind == .watch }.count
        if views > 1 { s += min(0.9, Double(views - 1) * 0.3); reasons.append("rewatch"); has = true }
        if it.kind == .game {
            let mins = GameTracker.totalMinutes(it, events: events)
            if mins > 20 * 60 { s += 0.3; reasons.append("playtime"); has = true }
            if (it.user.game?.replayCount ?? 0) > 0 { s += 0.3; reasons.append("replay"); has = true }
        }
        if it.user.hidden { s -= 0.5; has = true }
        return has ? (s, reasons) : nil
    }

    public static func build(items: [MediaItem], events: [ActivityEvent], state: IntelligenceState, now: Date = Date()) -> TasteProfile {
        let excluded = Set(state.excludedItems)
        let usable = items.filter { !excluded.contains($0.id) && !$0.id.hasPrefix("cand-") }
        let ratings = usable.compactMap(\.user.rating)
        let mean = ratings.isEmpty ? 7 : ratings.reduce(0, +) / Double(ratings.count)
        let sd = ratings.count < 3 ? 1.5 : sqrt(ratings.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(ratings.count))
        var byKindMean: [MediaKind: Double] = [:]
        for k in MediaKind.allCases {
            let r = usable.filter { $0.kind == k }.compactMap(\.user.rating)
            if r.count >= 3 { byKindMean[k] = r.reduce(0, +) / Double(r.count) }
        }
        let evByItem = Dictionary(grouping: events, by: \.itemID)
        var signals: [Signal] = []
        for it in usable {
            let ev = evByItem[it.id] ?? []
            guard let sg = signal(it, events: ev, mean: mean, sd: sd) else { continue }
            let (v, why) = sg
            let date = it.user.ratingDate ?? ev.map(\.date).max() ?? it.user.updatedAt
            signals.append(Signal(item: it, value: v, date: date, reasons: why))
        }
        var stats: [String: FeatureStat] = [:], byKind: [MediaKind: [String: FeatureStat]] = [:]
        func add(_ f: [String: Double], _ v: Double, _ id: String, scale: Double = 1, kind: MediaKind?) {
            for (k, w) in f {
                var s = stats[k] ?? FeatureStat(); s.sum += v * w * scale; s.weight += w * scale; s.n += 1
                if s.examples.count < 8 && !s.examples.contains(id) { s.examples.append(id) }
                stats[k] = s
                if let kind {
                    var ks = byKind[kind, default: [:]][k] ?? FeatureStat(); ks.sum += v * w * scale; ks.weight += w * scale; ks.n += 1
                    byKind[kind, default: [:]][k] = ks
                }
            }
        }
        for s in signals { add(Features.of(s.item), s.value, s.item.id, kind: s.item.kind) }
        // Explicit recommendation feedback acts as lighter, synthetic evidence.
        for fb in state.feedback {
            let v: Double
            switch fb.action {
            case .moreLike: v = 0.8
            case .lessLike: v = -0.8
            case .notInterested: v = -0.5
            case .hide: v = -0.3
            case .added: v = 0.3
            case .rated: v = ((fb.value ?? mean) - mean) / max(sd, 1)
            }
            add(Dictionary(fb.features.map { ($0, 1.0) }, uniquingKeysWith: { a, _ in a }), v, fb.key, scale: 0.5, kind: nil)
        }
        return TasteProfile(signals: signals, stats: stats, statsByKind: byKind, meanRating: mean, meanRatingByKind: byKindMean, ratingSD: sd, built: now)
    }

    /// Updates the stored preference memory from a fresh profile: keeps first-detected dates and the user's confirmations.
    public static func updateMemory(_ state: inout IntelligenceState, profile: TasteProfile, now: Date = Date()) {
        for (k, s) in profile.stats where s.n >= 3 && abs(s.shrunk) >= 0.15 && !k.hasPrefix("kind:") {
            let conf = min(1, Double(s.n) / 12) * min(1, abs(s.mean) / 0.8)
            var m = state.memory[k] ?? PreferenceMemory(id: k, strength: 0, evidence: 0, confidence: 0, examples: [], firstDetected: now,
                                                         lastUpdated: now, source: "ratings", confirmation: .unconfirmed)
            m.strength = max(-1, min(1, s.shrunk)); m.evidence = s.n; m.confidence = (conf * 100).rounded() / 100
            m.examples = s.examples; m.lastUpdated = now
            state.memory[k] = m
        }
    }
}

// MARK: - Taste DNA dimensions

public struct TasteDimension: Sendable, Identifiable, Hashable {
    public let id: String
    public let labelAr: String, labelEn: String
    public let strength: Double        // −1…1 (how much items with this trait are liked vs. the user's average)
    public let evidence: Int
    public let confidence: Double
    public let examples: [String]
    public let trend: Double?          // change of strength, recent 12 months vs. before
}

public enum TasteDNA {
    /// Each dimension = a set of concepts/genres/keywords. Derived from metadata, so it is an estimate (labelled as such in the UI).
    static let defs: [(id: String, ar: String, en: String, keys: [String])] = [
        ("complexity", "التعقيد السردي", "Narrative complexity", ["concept:mystery", "concept:psychological", "concept:timetravel", "kw:nonlinear timeline", "kw:plot twist", "kw:mind bending", "concept:detective"]),
        ("character", "القصص المعتمدة على الشخصيات", "Character-driven stories", ["concept:drama", "concept:comingofage", "genre:role playing rpg", "kw:character study", "kw:friendship", "kw:family relationships"]),
        ("humor", "الفكاهة", "Humor", ["concept:comedy"]),
        ("intensity", "الشدة العاطفية", "Emotional intensity", ["concept:war", "kw:tragedy", "kw:grief", "kw:loss", "concept:revenge", "concept:survival"]),
        ("atmosphere", "الأجواء", "Atmosphere", ["concept:horror", "concept:dark", "concept:mystery", "kw:atmospheric", "kw:neo noir"]),
        ("world", "بناء العوالم", "World-building", ["concept:fantasy", "concept:scifi", "concept:openworld", "concept:cyberpunk", "genre:role playing rpg"]),
        ("dark", "النبرة المظلمة", "Dark tone", ["concept:dark", "concept:crime", "concept:revenge", "concept:horror"]),
        ("action", "الحركة والأكشن", "Action", ["concept:action", "genre:shooter", "genre:fighting", "genre:hack and slash beat em up"]),
        ("gameplay", "أسلوب اللعب أولًا", "Gameplay first", ["genre:shooter", "genre:fighting", "genre:racing", "genre:sport", "genre:platform", "genre:puzzle", "genre:strategy", "genre:arcade"]),
        ("narrative", "القصة أولًا (ألعاب)", "Story first (games)", ["genre:role playing rpg", "genre:adventure", "kw:story rich", "kw:narrative", "genre:visual novel", "genre:point and click"]),
        ("short", "التجارب القصيرة", "Short experiences", ["len:movie:short", "len:tv:short", "len:game:short"]),
        ("long", "التجارب الطويلة", "Long experiences", ["len:movie:long", "len:tv:long", "len:game:long"]),
    ]

    public static func dimensions(_ p: TasteProfile, now: Date = Date()) -> [TasteDimension] {
        let yearAgo = now.addingTimeInterval(-365 * 86400)
        return defs.compactMap { d in
            var sum = 0.0, n = 0, ex: [String] = []
            var recentSum = 0.0, recentN = 0, oldSum = 0.0, oldN = 0
            for s in p.signals {
                let f = Features.of(s.item)
                guard d.keys.contains(where: { f[$0] != nil }) else { continue }
                sum += s.value; n += 1
                if ex.count < 6 { ex.append(s.item.id) }
                if s.date >= yearAgo { recentSum += s.value; recentN += 1 } else { oldSum += s.value; oldN += 1 }
            }
            guard n >= 2 else { return nil }
            let strength = max(-1, min(1, sum / (Double(n) + 2)))
            let conf = min(1, Double(n) / 10)
            let trend: Double? = (recentN >= 3 && oldN >= 3) ? (recentSum / Double(recentN) - oldSum / Double(oldN)) : nil
            return TasteDimension(id: d.id, labelAr: d.ar, labelEn: d.en, strength: (strength * 100).rounded() / 100, evidence: n,
                                  confidence: (conf * 100).rounded() / 100, examples: ex, trend: trend.map { ($0 * 100).rounded() / 100 })
        }.sorted { abs($0.strength) > abs($1.strength) }
    }
}

// MARK: - Archetypes (descriptive, evolving — never identity labels)

public struct Archetype: Sendable, Identifiable, Hashable {
    public let id: String
    public let nameAr: String, nameEn: String
    public let descriptionAr: String, descriptionEn: String
    public let score: Double
    public let evidence: [String]       // item ids
}

public enum Archetypes {
    static let defs: [(id: String, ar: String, en: String, dAr: String, dEn: String, dims: [String: Double])] = [
        ("character", "عاشق القصص المعتمدة على الشخصيات", "Character-Driven Story Lover", "تُقيّم أعلى ما يعتمد على تطور الشخصيات والعلاقات.", "You rate stories built on characters and relationships higher.", ["character": 1, "intensity": 0.5]),
        ("dark", "متحمس للسرد المظلم", "Dark Narrative Enthusiast", "الأعمال ذات النبرة المظلمة والجريمة والانتقام تحصل منك على تقييم أعلى.", "Dark, crime and revenge stories get higher ratings from you.", ["dark": 1, "atmosphere": 0.5]),
        ("explorer", "مستكشف العوالم المفتوحة", "Open-World Explorer", "تميل إلى الألعاب والعوالم الواسعة القابلة للاستكشاف.", "You lean towards wide, explorable worlds.", ["world": 1, "long": 0.4]),
        ("psych", "محب الإثارة النفسية", "Psychological Thriller Fan", "القصص النفسية والغموض والتقلبات تعجبك أكثر من المعتاد.", "Psychological, mystery and twist-driven stories land well with you.", ["complexity": 1, "dark": 0.4]),
        ("worldbuilder", "محب العوالم المعقدة", "Complex World Builder", "الخيال العلمي والفانتازيا ذات العوالم المبنية بعناية تحصل على تقييمات أعلى.", "Carefully built sci-fi and fantasy worlds earn higher ratings.", ["world": 1, "complexity": 0.5]),
        ("gameplay", "لاعب يقدّم أسلوب اللعب", "Gameplay-First Gamer", "في الألعاب تقدّر أسلوب اللعب أكثر من القصة.", "In games you value gameplay over story.", ["gameplay": 1, "narrative": -0.5]),
        ("story", "لاعب يقدّم القصة", "Story-First Gamer", "في الألعاب تقدّر القصة والشخصيات أكثر من أسلوب اللعب.", "In games you value story and characters over pure gameplay.", ["narrative": 1, "gameplay": -0.3]),
        ("light", "باحث عن المرح", "Light-Hearted Viewer", "الكوميديا والأعمال الخفيفة تحصل منك على تقييمات أعلى.", "Comedy and lighter works earn higher ratings from you.", ["humor": 1, "dark": -0.4]),
        ("bitesized", "محب التجارب القصيرة", "Bite-Sized Fan", "تُنهي وتُقيّم التجارب القصيرة أعلى من الطويلة.", "You finish and rate shorter experiences higher.", ["short": 1, "long": -0.5]),
    ]

    public static func detect(_ dims: [TasteDimension], dismissed: [String] = []) -> [Archetype] {
        let byID = Dictionary(dims.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return defs.compactMap { d in
            guard !dismissed.contains(d.id) else { return nil }
            var score = 0.0, wsum = 0.0, evidence: [String] = [], primaryOK = false
            for (dim, w) in d.dims {
                guard let x = byID[dim] else { continue }
                score += x.strength * w * x.confidence; wsum += abs(w)
                if w > 0 { evidence += x.examples }
                if w == 1 && x.strength > 0.2 && x.evidence >= 3 { primaryOK = true }
            }
            guard primaryOK, wsum > 0 else { return nil }
            let s = score / wsum
            guard s > 0.12 else { return nil }
            var seen = Set<String>()
            return Archetype(id: d.id, nameAr: d.ar, nameEn: d.en, descriptionAr: d.dAr, descriptionEn: d.dEn, score: (s * 100).rounded() / 100,
                             evidence: evidence.filter { seen.insert($0).inserted }.prefix(6).map { $0 })
        }.sorted { $0.score > $1.score }
    }
}

// MARK: - Rating predictor

public struct Reason: Sendable, Hashable {
    public let feature: String
    public let effect: Double       // + likes / − dislikes, in rating points
    public let evidence: Int
    public let examples: [String]
}

public struct Prediction: Sendable {
    public let value: Double             // 0–10, one decimal
    public let confidence: Double        // 0–1
    public let reasons: [Reason]         // positive matches
    public let mismatches: [Reason]      // negatives
    public let similar: [(id: String, similarity: Double, rating: Double)]
}

public enum Predictor {
    /// Weighted Jaccard overlap of two feature maps (0…1), ignoring kind and era.
    public static func similarity(_ a: [String: Double], _ b: [String: Double]) -> Double {
        var inter = 0.0, union = 0.0
        for k in Set(a.keys).union(b.keys) where !k.hasPrefix("kind:") && !k.hasPrefix("era:") {
            let x = a[k] ?? 0, y = b[k] ?? 0
            inter += min(x, y); union += max(x, y)
        }
        return union > 0 ? inter / union : 0
    }

    /// Predicts the user's rating for an item. With `excludeSelf`, the item's own evidence is removed first (for anomaly checks).
    public static func predict(_ it: MediaItem, profile p: TasteProfile, excludeSelf: Bool = false) -> Prediction {
        let f = Features.of(it)
        let selfSignal = excludeSelf ? p.signals.first { $0.item.id == it.id } : nil
        let base = p.meanRatingByKind[it.kind] ?? p.meanRating
        var contribs: [Reason] = []
        var total = 0.0, matched = 0.0
        for (k, w) in f {
            guard var s = p.stats[k] else { continue }
            if let ss = selfSignal { s.sum -= ss.value * w; s.weight -= w; s.n -= 1 }
            guard s.n >= 2, s.weight > 0 else { continue }
            let effect = s.shrunk * w * max(p.ratingSD, 1)
            total += effect; matched += w
            if abs(effect) >= 0.08 && !k.hasPrefix("kind:") {
                contribs.append(Reason(feature: k, effect: (effect * 100).rounded() / 100, evidence: s.n, examples: s.examples.filter { $0 != it.id }))
            }
        }
        let featurePart = matched > 0 ? total / sqrt(max(matched, 1)) : 0
        // Nearest rated neighbours
        var neigh: [(id: String, similarity: Double, rating: Double)] = []
        for s in p.signals where s.item.id != it.id {
            guard let r = s.item.user.rating else { continue }
            let sim = similarity(f, Features.of(s.item))
            if sim >= 0.12 { neigh.append((s.item.id, sim, r)) }
        }
        neigh.sort { $0.similarity > $1.similarity }
        let top = Array(neigh.prefix(8))
        let knn: Double? = top.isEmpty ? nil : top.reduce(0) { $0 + $1.similarity * $1.rating } / top.reduce(0) { $0 + $1.similarity }
        let fromFeatures = base + featurePart
        let blended = knn.map { 0.5 * $0 + 0.5 * fromFeatures } ?? fromFeatures
        let value = (min(10, max(0, blended)) * 10).rounded() / 10
        let evidence = contribs.reduce(0) { $0 + $1.evidence }
        let conf = min(1, Double(evidence) / 40) * 0.6 + min(1, Double(top.count) / 6) * 0.4
        let sorted = contribs.sorted { abs($0.effect) > abs($1.effect) }
        return Prediction(value: value, confidence: (min(1, p.signals.count < 5 ? conf * 0.4 : conf) * 100).rounded() / 100,
                          reasons: Array(sorted.filter { $0.effect > 0 }.prefix(4)),
                          mismatches: Array(sorted.filter { $0.effect < 0 }.prefix(3)),
                          similar: top.filter { $0.rating >= base }.prefix(4).map { $0 })
    }

    /// Mean absolute error of logged predictions vs. the ratings given later, per kind.
    public static func accuracy(_ logs: [PredictionLog]) -> [MediaKind: (mae: Double, count: Int)] {
        var out: [MediaKind: (mae: Double, count: Int)] = [:]
        for k in MediaKind.allCases {
            let l = logs.filter { $0.kind == k && $0.actual != nil }
            guard !l.isEmpty else { continue }
            out[k] = ((l.reduce(0) { $0 + abs($1.predicted - $1.actual!) } / Double(l.count) * 100).rounded() / 100, l.count)
        }
        return out
    }

    /// Called when the user rates an item: closes any open prediction for it (the feedback loop).
    public static func record(rating: Double, for it: MediaItem, state: inout IntelligenceState) {
        if let i = state.predictions.lastIndex(where: { $0.itemID == it.id && $0.actual == nil }) { state.predictions[i].actual = rating }
    }
    /// Remembers what was predicted for an unrated item (only the latest per item is kept open).
    public static func log(_ p: Prediction, for it: MediaItem, state: inout IntelligenceState, now: Date = Date()) {
        guard it.user.rating == nil, p.confidence > 0 else { return }
        state.predictions.removeAll { $0.itemID == it.id && $0.actual == nil }
        state.predictions.append(PredictionLog(itemID: it.id, kind: it.kind, predicted: p.value, date: now))
        if state.predictions.count > 2000 { state.predictions.removeFirst(state.predictions.count - 2000) }
    }
}
