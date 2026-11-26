import Foundation

// MARK: - Recommendations with explanations

public enum PortfolioSlot: String, Sendable, CaseIterable, Hashable {
    case safe, highConfidence, newTerritory, unexpected, hiddenGem, revisit, short, long, crossMedia
    public var labelAr: String {
        ["safe": "اختيار آمن", "highConfidence": "ثقة عالية", "newTerritory": "منطقة جديدة", "unexpected": "تطابق غير متوقع",
         "hiddenGem": "جوهرة مخفية", "revisit": "عودة إلى مفضلة", "short": "تجربة قصيرة", "long": "تجربة طويلة", "crossMedia": "تطابق عبر الوسائط"][rawValue]!
    }
    public var labelEn: String {
        ["safe": "Safe choice", "highConfidence": "High confidence", "newTerritory": "New territory", "unexpected": "Unexpected match",
         "hiddenGem": "Hidden gem", "revisit": "Revisit", "short": "Short experience", "long": "Long experience", "crossMedia": "Cross-media match"][rawValue]!
    }
}

public struct Recommendation: Sendable, Identifiable {
    public var id: String { item.id }
    public let item: MediaItem
    public let score: Double
    public let prediction: Prediction
    public let slots: [PortfolioSlot]
    public let explanationAr: String
    public let explanationEn: String
    public let crossMedia: CrossMatch?
}

public struct CrossMatch: Sendable, Hashable {
    public let anchorID: String          // the liked item in another category
    public let shared: [String]          // concept ids actually shared
    public let score: Double
}

/// Knobs for the "What if?" simulator and the recommendation simulator. Never saved into the profile.
public struct SimKnobs: Sendable, Hashable {
    public var storyWeight: Double = 1          // ×
    public var gameplayWeight: Double = 1
    public var preferShort: Double = 0          // −1 long … +1 short
    public var darker: Double = 0               // −1 lighter … +1 darker
    public var ignorePopularity = false
    public var exploration: Double = 0.3        // 0 familiar … 1 completely different
    public var availableMinutes: Int?
    public var mood: Mood?
    public var kinds: Set<MediaKind> = []
    public var genre: String?
    public var maxDifficulty: Int?              // 1–5 (games, from user-entered difficulty when known)
    public init() {}
}

public enum Mood: String, Sendable, CaseIterable, Codable, Hashable {
    case light, intense, thoughtful, relaxed, adventurous, dark
    public var labelAr: String { ["light": "خفيف ومرح", "intense": "حماس وتوتر", "thoughtful": "عميق ومُفكِّر", "relaxed": "هادئ", "adventurous": "مغامرة", "dark": "مظلم"][rawValue]! }
    public var labelEn: String { ["light": "Light & fun", "intense": "Intense", "thoughtful": "Thoughtful", "relaxed": "Relaxed", "adventurous": "Adventurous", "dark": "Dark"][rawValue]! }
    public var concepts: [String] {
        switch self {
        case .light: return ["comedy", "family", "animation", "music"]
        case .intense: return ["thriller", "action", "horror", "survival", "war"]
        case .thoughtful: return ["drama", "psychological", "mystery", "history", "politics"]
        case .relaxed: return ["comedy", "romance", "family", "sports"]
        case .adventurous: return ["adventure", "fantasy", "scifi", "openworld"]
        case .dark: return ["dark", "crime", "revenge", "horror", "psychological"]
        }
    }
}

public enum Recommender {
    static let storyKeys = ["concept:drama", "concept:mystery", "concept:psychological", "genre:role playing rpg", "genre:adventure", "kw:story rich"]
    static let gameplayKeys = ["genre:shooter", "genre:fighting", "genre:racing", "genre:sport", "genre:platform", "genre:puzzle", "genre:strategy"]

    /// Finds the most specific cross-category link between a candidate and the user's liked items of *other* kinds.
    /// Requires at least one non-broad shared concept and a combined score — a shared broad genre alone is never enough.
    public static func crossMatch(_ it: MediaItem, liked: [MediaItem]) -> CrossMatch? {
        let c = Concepts.of(it.meta)
        var best: CrossMatch?
        for l in liked where l.kind != it.kind {
            let shared = c.intersection(Concepts.of(l.meta))
            let specific = shared.filter { !Concepts.isBroad($0) }
            guard !specific.isEmpty else { continue }
            let score = Double(specific.count) + Double(shared.count - specific.count) * 0.3
            if score > (best?.score ?? 0) { best = CrossMatch(anchorID: l.id, shared: shared.sorted { !Concepts.isBroad($0) && Concepts.isBroad($1) }, score: score) }
        }
        return best
    }

    /// Scores candidates (library backlog + discovery cache). Excludes finished items unless `revisit`, hidden items and "not interested".
    public static func recommend(candidates: [MediaItem], library: [MediaItem], profile p: TasteProfile, state: IntelligenceState,
                                 knobs: SimKnobs = SimKnobs(), events: [ActivityEvent] = [], now: Date = Date(), limit: Int = 60) -> [Recommendation] {
        let blocked = Set(state.feedback.filter { $0.action == .notInterested || $0.action == .hide }.map(\.key))
        let libByID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let liked = p.signals.filter { $0.value > 0.5 }.map(\.item)
        let likedIDs = Set(liked.map(\.id))
        let lastActivity = Dictionary(grouping: events, by: \.itemID).mapValues { $0.map(\.date).max() ?? .distantPast }
        var out: [Recommendation] = []
        var seenWorks = Set<String>()
        for cand in candidates {
            let key = cand.id.hasPrefix("cand-") ? cand.meta.ids.map { "\($0.key):\($0.value)" }.first ?? cand.id : cand.id
            if blocked.contains(cand.id) || blocked.contains(key) || cand.user.hidden { continue }
            if !knobs.kinds.isEmpty && !knobs.kinds.contains(cand.kind) { continue }
            // A discovery candidate that is already in the library is judged by the library copy.
            var inLib: MediaItem? = libByID[cand.id]
            if cand.id.hasPrefix("cand-") {
                let hit = SourceHit(source: cand.meta.ids.keys.first ?? "", sourceID: cand.meta.ids.values.first ?? "", kind: cand.kind,
                                    title: cand.title, originalTitle: cand.meta.originalTitle, year: cand.year)
                inLib = library.first(where: { MetadataMerge.matches(hit, $0) })
            }
            let it = inLib ?? cand
            let workKey = "\(it.kind.rawValue)|\(TextNorm.titleKey(it.title))|\(it.year ?? 0)"
            if !seenWorks.insert(workKey).inserted { continue }
            let isRevisit = it.isDone
            if isRevisit {
                guard (it.user.rating ?? 0) >= 8 || it.user.favorite else { continue }
                let last = lastActivity[it.id] ?? it.user.statusChangedAt ?? it.user.updatedAt
                guard now.timeIntervalSince(last) > 365 * 86400 else { continue }
            }
            if it.user.status?.isStopped == true { continue }
            if let g = knobs.genre, !g.isEmpty, !(it.meta.genres + it.meta.themes).contains(where: { TextNorm.normalize($0).contains(TextNorm.normalize(g)) }) { continue }
            let f = Features.of(it)
            let pr = Predictor.predict(it, profile: p, excludeSelf: isRevisit)
            var score = isRevisit ? (it.user.rating ?? pr.value) - 0.8 : pr.value
            // Familiarity vs exploration
            let familiarity = liked.prefix(60).map { Predictor.similarity(f, Features.of($0)) }.max() ?? 0
            score += (0.5 - knobs.exploration) * familiarity * 2
            if knobs.exploration > 0.8 { score += (1 - familiarity) * 2 }
            // Simulator knobs
            if knobs.storyWeight != 1 { score += (knobs.storyWeight - 1) * Double(storyKeys.filter { f[$0] != nil }.count) * 0.4 }
            if knobs.gameplayWeight != 1 { score += (knobs.gameplayWeight - 1) * Double(gameplayKeys.filter { f[$0] != nil }.count) * 0.4 }
            if knobs.preferShort != 0, let l = Features.length(it) { score += knobs.preferShort * (l == .short ? 1 : l == .long ? -1 : 0) }
            if knobs.darker != 0 { let c = Concepts.of(it.meta); score += knobs.darker * (c.contains("dark") || c.contains("crime") || c.contains("horror") ? 1 : c.contains("comedy") || c.contains("family") ? -1 : 0) }
            if !knobs.ignorePopularity, let pop = it.meta.popularity { score += min(0.4, log10(max(pop, 1)) * 0.1) }
            if let m = knobs.mood { let c = Concepts.of(it.meta); score += Double(m.concepts.filter(c.contains).count) * 0.5 }
            if let mins = knobs.availableMinutes { score += fit(it, minutes: mins) }
            if let d = knobs.maxDifficulty, let diff = Int(it.user.game?.difficulty ?? ""), diff > d { score -= 1 }
            // Explicit more/less-like feedback on features
            for fb in state.feedback where fb.action == .moreLike || fb.action == .lessLike {
                let overlap = fb.features.filter { f[$0] != nil }.count
                if overlap > 0 { score += (fb.action == .moreLike ? 0.15 : -0.15) * Double(min(overlap, 4)) }
            }
            let cross = crossMatch(it, liked: liked)
            var slots: [PortfolioSlot] = []
            if isRevisit { slots.append(.revisit) }
            if pr.confidence >= 0.6 && pr.value >= p.meanRating + 0.5 { slots.append(.highConfidence) }
            if familiarity >= 0.35 && pr.value >= p.meanRating { slots.append(.safe) }
            if familiarity < 0.15 && pr.value >= p.meanRating - 0.3 { slots.append(.newTerritory) }
            if let c = cross { slots.append(.crossMedia); if c.score >= 2 && familiarity < 0.25 { slots.append(.unexpected) } }
            if (it.meta.popularity ?? 1000) < 30 && (it.meta.externalScore ?? 0) >= 7.5 { slots.append(.hiddenGem) }
            if let l = Features.length(it) { if l == .short { slots.append(.short) } else if l == .long { slots.append(.long) } }
            let (ar, en) = explain(it, pr, cross: cross, libByID: libByID, profile: p, revisit: isRevisit, mood: knobs.mood)
            _ = likedIDs
            out.append(Recommendation(item: it, score: (score * 100).rounded() / 100, prediction: pr, slots: slots, explanationAr: ar, explanationEn: en, crossMedia: cross))
        }
        return out.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }

    /// −2…+1: how well an item fits a time budget.
    static func fit(_ it: MediaItem, minutes: Int) -> Double {
        switch it.kind {
        case .movie: guard let r = it.meta.runtime else { return 0 }; return r <= minutes ? 1 : -2
        case .tv:
            let ep = it.meta.runtime ?? 40
            return ep <= minutes ? 0.8 : -1.5
        case .game: return minutes >= 45 ? 0.3 : -0.5
        }
    }

    static func explain(_ it: MediaItem, _ pr: Prediction, cross: CrossMatch?, libByID: [String: MediaItem], profile: TasteProfile, revisit: Bool, mood: Mood?) -> (String, String) {
        var ar: [String] = [], en: [String] = []
        if revisit {
            ar.append("قيّمته \(one(it.user.rating ?? 0)) ولم تعد إليه منذ أكثر من سنة."); en.append("You rated it \(one(it.user.rating ?? 0)) and haven't returned in over a year.")
        } else {
            ar.append("تقييمك المتوقع \(one(pr.value)) (ثقة \(pct(pr.confidence)))."); en.append("Predicted rating \(one(pr.value)) (\(pct(pr.confidence)) confidence).")
        }
        if !pr.reasons.isEmpty {
            ar.append("لأنك تحب " + pr.reasons.prefix(3).map { Features.label($0.feature, arabic: true) }.joined(separator: "، ") + ".")
            en.append("Because you like " + pr.reasons.prefix(3).map { Features.label($0.feature, arabic: false) }.joined(separator: ", ") + ".")
        }
        if let s = pr.similar.first, let ref = libByID[s.id] ?? profile.signals.first(where: { $0.item.id == s.id })?.item {
            ar.append("يشبه «\(ref.title)» الذي قيّمته \(one(s.rating))."); en.append("Similar to “\(ref.title)”, which you rated \(one(s.rating)).")
        }
        if let c = cross, let anchor = libByID[c.anchorID] {
            let sAr = c.shared.prefix(3).map { Concepts.labels[$0]?.ar ?? $0 }.joined(separator: "، "), sEn = c.shared.prefix(3).map { Concepts.labels[$0]?.en ?? $0 }.joined(separator: ", ")
            ar.append("يشترك مع «\(anchor.title)» في: \(sAr)."); en.append("Shares \(sEn) with “\(anchor.title)”.")
        }
        if let m = pr.mismatches.first {
            ar.append("قد لا يناسبك: \(Features.label(m.feature, arabic: true))."); en.append("Possible mismatch: \(Features.label(m.feature, arabic: false)).")
        }
        if let m = mood { ar.append("يناسب مزاج «\(m.labelAr)»."); en.append("Fits a “\(m.labelEn)” mood.") }
        return (ar.joined(separator: " "), en.joined(separator: " "))
    }

    /// Groups recommendations into portfolio slots, balancing familiar and exploratory picks (each item appears once).
    public static func portfolio(_ recs: [Recommendation], perSlot: Int = 6) -> [(PortfolioSlot, [Recommendation])] {
        var used = Set<String>()
        var out: [(PortfolioSlot, [Recommendation])] = []
        for slot in PortfolioSlot.allCases {
            let r = recs.filter { $0.slots.contains(slot) && !used.contains($0.id) }.prefix(perSlot)
            r.forEach { used.insert($0.id) }
            if !r.isEmpty { out.append((slot, Array(r))) }
        }
        return out
    }
}

// MARK: - Today's Pick

public struct TodaysPick: Sendable {
    public let item: MediaItem
    public let episode: EpisodeKey?
    public let reasonsAr: [String], reasonsEn: [String]
    public let confidence: Double
}

public enum TodayPicker {
    public static func pick(library: [MediaItem], events: [ActivityEvent], candidates: [MediaItem], profile: TasteProfile, state: IntelligenceState,
                            availableMinutes: Int?, mood: Mood?, now: Date = Date()) -> TodaysPick? {
        let evBy = Dictionary(grouping: events, by: \.itemID)
        var pool = library.filter { ($0.user.status?.isPlanned ?? false) || ($0.user.status?.isActive ?? false) || $0.user.status == .onHold }
        pool += candidates.filter { c in !library.contains { Duplicates.same($0, c) } }
        var best: (MediaItem, Double, [String], [String], EpisodeKey?, Double)?
        for it in pool where !it.user.hidden {
            let pr = Predictor.predict(it, profile: profile)
            var s = pr.value
            var ar: [String] = ["تقييمك المتوقع \(one(pr.value))"], en: [String] = ["Predicted rating \(one(pr.value))"]
            var ep: EpisodeKey?
            if it.user.status?.isActive == true {
                s += 0.8; ar.append("لم تُكمله بعد"); en.append("You're in the middle of it")
                if it.kind == .tv { let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now); ep = pg.next; if ep == nil { s -= 3 } }
            }
            if let mins = availableMinutes {
                let f = Recommender.fit(it, minutes: mins); s += f
                if f > 0 { ar.append("يناسب وقتك (\(mins) دقيقة)"); en.append("Fits your \(mins) minutes") }
            }
            if let m = mood {
                let c = Concepts.of(it.meta).intersection(m.concepts)
                if !c.isEmpty { s += Double(c.count) * 0.6; ar.append("يناسب مزاج «\(m.labelAr)»"); en.append("Fits a “\(m.labelEn)” mood") }
            }
            if let r = pr.reasons.first { ar.append("فيه \(Features.label(r.feature, arabic: true))"); en.append("Has \(Features.label(r.feature, arabic: false))") }
            if let last = state.recentPicks[it.id], now.timeIntervalSince(last) < 3 * 86400 { s -= 4 }     // avoid repeating
            if let ra = Day.parse(it.meta.releaseDate), ra > now { continue }                               // not released yet
            if s > (best?.1 ?? -.infinity) { best = (it, s, ar, en, ep, pr.confidence) }
        }
        guard let b = best else { return nil }
        return TodaysPick(item: b.0, episode: b.4, reasonsAr: b.2, reasonsEn: b.3, confidence: b.5)
    }
}

// MARK: - Gaming backlog prioritiser

public struct BacklogEntry: Sendable, Identifiable {
    public var id: String { item.id }
    public let item: MediaItem
    public let score: Double
    public let parts: [(labelAr: String, labelEn: String, value: Double)]
}

public enum BacklogPlanner {
    public static func rank(library: [MediaItem], profile: TasteProfile, weeklyHours: Double?, mood: Mood?, now: Date = Date()) -> [BacklogEntry] {
        library.filter { $0.kind == .game && ($0.user.status == .backlog || $0.user.status == .wishlist || $0.user.status == .onHold) && !$0.user.hidden }
            .map { it in
                var parts: [(String, String, Double)] = []
                let pr = Predictor.predict(it, profile: profile)
                parts.append(("التقييم المتوقع", "Predicted rating", (pr.value - profile.meanRating) * 0.6))
                if let i = it.user.interest { parts.append(("اهتمامك", "Your interest", Double(i - 3) * 0.7)) }
                let days = now.timeIntervalSince(it.user.addedAt) / 86400
                if days > 30 { parts.append(("عمر الانتظار", "Time in backlog", min(1.2, log10(days / 30 + 1)))) }
                if let h = it.meta.timeToBeatHours {
                    if let wk = weeklyHours, wk > 0 { let weeks = h / wk; parts.append(("يناسب وقتك", "Fits your time", weeks <= 2 ? 0.8 : weeks <= 6 ? 0.2 : -0.6)) }
                    else { parts.append(("المدة", "Length", h <= 15 ? 0.3 : h >= 60 ? -0.3 : 0)) }
                }
                if let d = Int(it.user.game?.difficulty ?? ""), d >= 4 { parts.append(("الصعوبة", "Difficulty", -0.4)) }
                if let m = mood { let c = Concepts.of(it.meta).intersection(m.concepts); if !c.isEmpty { parts.append(("المزاج", "Mood", Double(c.count) * 0.4)) } }
                if it.user.status == .onHold { parts.append(("بدأتها سابقًا", "Already started", 0.4)) }
                if let r = Day.parse(it.meta.releaseDate), r > now { parts.append(("لم تصدر بعد", "Not released yet", -3)) }
                let total = parts.reduce(0) { $0 + $1.2 }
                return BacklogEntry(item: it, score: (total * 100).rounded() / 100, parts: parts.map { (labelAr: $0.0, labelEn: $0.1, value: ($0.2 * 100).rounded() / 100) })
            }
            .sorted { $0.score > $1.score }
    }
}
