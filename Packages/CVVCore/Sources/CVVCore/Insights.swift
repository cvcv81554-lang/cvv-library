import Foundation

/// An insight is always backed by evidence (item ids + numbers). `isPrediction` marks forecasts/guesses.
public struct Insight: Sendable, Identifiable, Hashable {
    public let id: String
    public let titleAr: String, titleEn: String
    public let detailAr: String, detailEn: String
    public let evidence: [String]
    public let confidence: Double
    public let isPrediction: Bool
    public init(id: String, titleAr: String, titleEn: String, detailAr: String, detailEn: String, evidence: [String], confidence: Double, isPrediction: Bool = false) {
        self.id = id; self.titleAr = titleAr; self.titleEn = titleEn; self.detailAr = detailAr; self.detailEn = detailEn
        self.evidence = evidence; self.confidence = confidence; self.isPrediction = isPrediction
    }
}

func pct(_ x: Double) -> String { "\(Int((x * 100).rounded()))%" }
func one(_ x: Double) -> String { String(format: "%.1f", x) }

public enum Insights {
    // MARK: Hidden patterns — features over-represented among the user's best-rated items
    public static func hiddenPatterns(_ p: TasteProfile) -> [Insight] {
        let rated = p.signals.filter { $0.item.user.rating != nil }
        guard rated.count >= 8 else { return [] }
        let sortedR = rated.compactMap(\.item.user.rating).sorted()
        let cut = max(8, sortedR[Int(Double(sortedR.count) * 0.75)])
        let high = rated.filter { ($0.item.user.rating ?? 0) >= cut }
        guard high.count >= 3 else { return [] }
        var allC: [String: Int] = [:], highC: [String: [String]] = [:]
        for s in rated {
            let f = Features.of(s.item).keys.filter { !$0.hasPrefix("kind:") && !$0.hasPrefix("lang:") }
            for k in f { allC[k, default: 0] += 1 }
            if (s.item.user.rating ?? 0) >= cut { for k in f { highC[k, default: []].append(s.item.id) } }
        }
        var out: [Insight] = []
        for (k, ids) in highC where ids.count >= 3 {
            let pHigh = Double(ids.count) / Double(high.count), pAll = Double(allC[k] ?? 1) / Double(rated.count)
            let lift = pHigh / max(pAll, 0.01)
            guard lift >= 1.4 else { continue }
            let lAr = Features.label(k, arabic: true), lEn = Features.label(k, arabic: false)
            let avg = rated.filter { Features.of($0.item)[k] != nil }.compactMap(\.item.user.rating)
            let mean = avg.reduce(0, +) / Double(max(avg.count, 1))
            out.append(Insight(id: "pattern:" + k,
                titleAr: "\(lAr) يتكرر في أعلى تقييماتك", titleEn: "\(lEn.prefix(1).uppercased() + lEn.dropFirst()) recurs in your top ratings",
                detailAr: "\(ids.count) من أعلى \(high.count) عمل لديك (تقييم \(one(cut))+) فيها \(lAr) — \(pct(pHigh)) مقابل \(pct(pAll)) في كل ما قيّمته. متوسط تقييمك لها \(one(mean)).",
                detailEn: "\(ids.count) of your \(high.count) top-rated works (\(one(cut))+) have \(lEn) — \(pct(pHigh)) vs \(pct(pAll)) across everything you rated. Your average for them: \(one(mean)).",
                evidence: Array(ids.prefix(6)), confidence: min(1, Double(ids.count) / 8) * min(1, (lift - 1) / 1.5)))
        }
        // Concept pairs among top items (e.g. "open world + fantasy" in your best games)
        var pairs: [String: [String]] = [:]
        for s in high {
            let c = Concepts.of(s.item.meta).filter { !Concepts.isBroad($0) }.sorted()
            for i in c.indices { for j in c.indices where j > i { pairs["\(c[i])+\(c[j])", default: []].append(s.item.id) } }
        }
        for (pair, ids) in pairs where ids.count >= 3 {
            let parts = pair.split(separator: "+").map(String.init)
            let ar = parts.map { Concepts.labels[$0]?.ar ?? $0 }.joined(separator: " + "), en = parts.map { Concepts.labels[$0]?.en ?? $0 }.joined(separator: " + ")
            out.append(Insight(id: "pair:" + pair, titleAr: "تركيبة متكررة: \(ar)", titleEn: "A recurring combination: \(en)",
                               detailAr: "\(ids.count) من أعلى أعمالك تجمع \(ar).", detailEn: "\(ids.count) of your top works combine \(en).",
                               evidence: Array(ids.prefix(6)), confidence: min(1, Double(ids.count) / 6)))
        }
        return out.sorted { $0.confidence > $1.confidence }.prefix(12).map { $0 }
    }

    // MARK: Anomalies — ratings far from what the rest of the library would predict
    public static func anomalies(_ p: TasteProfile) -> [Insight] {
        guard p.signals.filter({ $0.item.user.rating != nil }).count >= 10 else { return [] }
        var out: [Insight] = []
        for s in p.signals {
            guard let r = s.item.user.rating else { continue }
            let pr = Predictor.predict(s.item, profile: p, excludeSelf: true)
            let diff = r - pr.value
            guard abs(diff) >= 2, pr.confidence >= 0.25 else { continue }
            let high = diff > 0
            let driver = (high ? pr.mismatches.first : pr.reasons.first).map { Features.label($0.feature, arabic: true) }
            let driverEn = (high ? pr.mismatches.first : pr.reasons.first).map { Features.label($0.feature, arabic: false) }
            out.append(Insight(id: "anomaly:" + s.item.id,
                titleAr: high ? "«\(s.item.title)» أعلى من المتوقع" : "«\(s.item.title)» أقل من المتوقع",
                titleEn: high ? "“\(s.item.title)” is rated above your pattern" : "“\(s.item.title)” is rated below your pattern",
                detailAr: "قيّمته \(one(r)) بينما يشير باقي ذوقك إلى نحو \(one(pr.value))." + (driver.map { high ? " عادةً لا تميل إلى \($0)، فربما فيه شيء استثنائي بالنسبة لك." : " عادةً تحب \($0)، فربما لم يرقَ لتوقعاتك." } ?? "") + " (احتمال وليس يقينًا)",
                detailEn: "You gave it \(one(r)); the rest of your taste suggests about \(one(pr.value))." + (driverEn.map { high ? " You don't usually lean towards \($0), so something about it may have stood out." : " You usually like \($0), so it may have missed your expectations." } ?? "") + " (a possibility, not a certainty)",
                evidence: [s.item.id] + pr.similar.map(\.id).prefix(3), confidence: pr.confidence, isPrediction: true))
        }
        return out.sorted { $0.confidence > $1.confidence }.prefix(10).map { $0 }
    }

    // MARK: Preference shifts — share of a trait in recent activity vs. before
    public static func shifts(_ p: TasteProfile, now: Date = Date(), recentDays: Int = 180) -> [Insight] {
        let cut = now.addingTimeInterval(-Double(recentDays) * 86400)
        let recent = p.signals.filter { $0.date >= cut }, before = p.signals.filter { $0.date < cut }
        guard recent.count >= 5, before.count >= 5 else { return [] }
        func share(_ set: [Signal], _ k: String) -> (Double, [String]) {
            let ids = set.filter { Features.of($0.item)[k] != nil }.map(\.item.id)
            return (Double(ids.count) / Double(set.count), ids)
        }
        let keys = Set(p.signals.flatMap { Features.of($0.item).keys }).filter { $0.hasPrefix("concept:") || $0.hasPrefix("len:") || $0.hasPrefix("genre:") }
        var out: [Insight] = []
        let fmtD = DateFormatter(); fmtD.dateFormat = "yyyy-MM"
        for k in keys {
            let (a, ids) = share(recent, k), (b, _) = share(before, k)
            guard abs(a - b) >= 0.15, ids.count >= 3 || (b > a && Double(before.count) * b >= 3) else { continue }
            let up = a > b
            let lAr = Features.label(k, arabic: true), lEn = Features.label(k, arabic: false)
            out.append(Insight(id: "shift:" + k,
                titleAr: up ? "اهتمام متزايد بـ\(lAr)" : "اهتمام متراجع بـ\(lAr)",
                titleEn: up ? "Growing interest in \(lEn)" : "Declining interest in \(lEn)",
                detailAr: "\(pct(a)) من نشاطك في آخر \(recentDays) يومًا (\(recent.count) عملًا) مقابل \(pct(b)) قبل ذلك (\(before.count) عملًا).",
                detailEn: "\(pct(a)) of your last \(recentDays) days of activity (\(recent.count) works) vs \(pct(b)) before (\(before.count) works).",
                evidence: Array(ids.prefix(6)), confidence: min(1, abs(a - b) * 2) * min(1, Double(min(recent.count, before.count)) / 15)))
        }
        // Average length change for games
        let rg = recent.filter { $0.item.kind == .game }.compactMap { Features.hours($0.item) }, bg = before.filter { $0.item.kind == .game }.compactMap { Features.hours($0.item) }
        if rg.count >= 3, bg.count >= 3 {
            let ra = rg.reduce(0, +) / Double(rg.count), ba = bg.reduce(0, +) / Double(bg.count)
            if abs(ra - ba) / max(ba, 1) >= 0.3 {
                out.append(Insight(id: "shift:gamelength", titleAr: ra < ba ? "تميل مؤخرًا إلى ألعاب أقصر" : "تميل مؤخرًا إلى ألعاب أطول",
                                   titleEn: ra < ba ? "Leaning towards shorter games lately" : "Leaning towards longer games lately",
                                   detailAr: "متوسط مدة القصة الرئيسية: \(Int(ra)) ساعة مؤخرًا مقابل \(Int(ba)) قبل ذلك.",
                                   detailEn: "Average main-story length: \(Int(ra)) h lately vs \(Int(ba)) h before.",
                                   evidence: recent.filter { $0.item.kind == .game }.map(\.item.id).prefix(6).map { $0 }, confidence: 0.6))
            }
        }
        return out.sorted { $0.confidence > $1.confidence }
    }

    // MARK: Taste drift forecast — linear trend of a trait's share over the last quarters (labelled as a prediction)
    public static func driftForecast(_ p: TasteProfile, now: Date = Date()) -> [Insight] {
        let quarters = 6
        var buckets: [[Signal]] = Array(repeating: [], count: quarters)
        for s in p.signals {
            let age = now.timeIntervalSince(s.date) / (91 * 86400)
            let q = quarters - 1 - Int(age)
            if q >= 0 && q < quarters { buckets[q].append(s) }
        }
        guard buckets.filter({ $0.count >= 3 }).count >= 4 else { return [] }
        let keys = Set(p.signals.flatMap { Features.of($0.item).keys }).filter { $0.hasPrefix("concept:") || $0.hasPrefix("len:") }
        var out: [Insight] = []
        for k in keys {
            var xs: [Double] = [], ys: [Double] = []
            for (i, b) in buckets.enumerated() where b.count >= 3 {
                xs.append(Double(i)); ys.append(Double(b.filter { Features.of($0.item)[k] != nil }.count) / Double(b.count))
            }
            guard xs.count >= 4 else { continue }
            let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
            let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
            let slope = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / max(sxx, 0.0001)
            let ssr = zip(xs, ys).reduce(0) { $0 + pow($1.1 - (my + slope * ($1.0 - mx)), 2) }, sst = ys.reduce(0) { $0 + ($1 - my) * ($1 - my) }
            let r2 = sst > 0 ? 1 - ssr / sst : 0
            guard abs(slope) >= 0.05, r2 >= 0.5 else { continue }
            let next = max(0, min(1, my + slope * (Double(quarters) - mx)))
            let lAr = Features.label(k, arabic: true), lEn = Features.label(k, arabic: false)
            out.append(Insight(id: "drift:" + k, titleAr: "توقّع: \(lAr) \(slope > 0 ? "في صعود" : "في تراجع")", titleEn: "Forecast: \(lEn) \(slope > 0 ? "rising" : "falling")",
                               detailAr: "إن استمر الاتجاه في آخر \(xs.count) أرباع، قد تصل حصته إلى نحو \(pct(next)) في الربع القادم. هذا توقع مبني على النشاط السابق فقط.",
                               detailEn: "If the trend of the last \(xs.count) quarters continues, its share may reach about \(pct(next)) next quarter. A prediction from past activity only.",
                               evidence: [], confidence: min(1, r2) * 0.7, isPrediction: true))
        }
        return out.sorted { $0.confidence > $1.confidence }.prefix(6).map { $0 }
    }

    // MARK: "Why you like this" — for an item the user already rated/liked, or might like
    public struct Why: Sendable {
        public let prediction: Prediction
        public let matchingAr: [String], matchingEn: [String]
        public let evidenceItems: [String]
    }
    public static func why(_ it: MediaItem, profile: TasteProfile) -> Why {
        let pr = Predictor.predict(it, profile: profile, excludeSelf: it.user.rating != nil)
        let ev = pr.reasons.flatMap(\.examples).filter { $0 != it.id }
        var seen = Set<String>()
        return Why(prediction: pr, matchingAr: pr.reasons.map { Features.label($0.feature, arabic: true) },
                   matchingEn: pr.reasons.map { Features.label($0.feature, arabic: false) },
                   evidenceItems: ev.filter { seen.insert($0).inserted }.prefix(6).map { $0 })
    }

    // MARK: Active learning — a short question only when it would separate two plausible preferences
    public struct Question: Sendable, Identifiable {
        public let id: String
        public let textAr: String, textEn: String
        public let options: [(id: String, ar: String, en: String)]
    }
    public static func nextQuestion(_ p: TasteProfile, state: IntelligenceState) -> Question? {
        let answered = Set(state.answeredQuestions)
        // Compare two unrated-but-finished items the user has no rating for, with very different features.
        let unrated = p.signals.filter { $0.item.user.rating == nil && $0.item.isDone }.map(\.item)
        if unrated.count >= 2 {
            for a in unrated.prefix(10) {
                for b in unrated.prefix(10) where a.id < b.id && Predictor.similarity(Features.of(a), Features.of(b)) < 0.1 {
                    let qid = "cmp:\(a.id)|\(b.id)"
                    if answered.contains(qid) { continue }
                    return Question(id: qid, textAr: "أيهما استمتعت به أكثر؟", textEn: "Which did you enjoy more?",
                                    options: [(a.id, a.title, a.title), (b.id, b.title, b.title), ("same", "متساويان", "About the same")])
                }
            }
        }
        // Ask about a dimension with weak/ambiguous evidence.
        for d in TasteDNA.dimensions(p) where d.evidence >= 2 && d.evidence <= 5 && abs(d.strength) < 0.2 {
            let qid = "dim:" + d.id
            if answered.contains(qid) { continue }
            return Question(id: qid, textAr: "هل تهمك «\(d.labelAr)» عند الاختيار؟", textEn: "Does “\(d.labelEn)” matter to you when choosing?",
                            options: [("more", "نعم، كثيرًا", "Yes, a lot"), ("neutral", "لا فرق", "Not really"), ("less", "أفضّل تجنبها", "I'd rather avoid it")])
        }
        return nil
    }

    /// Records an answer as recommendation feedback (lighter evidence), never as a rating.
    public static func answer(_ q: Question, option: String, items: [MediaItem], state: inout IntelligenceState, now: Date = Date()) {
        state.answeredQuestions.append(q.id)
        if q.id.hasPrefix("cmp:"), option != "same", let it = items.first(where: { $0.id == option }) {
            state.feedback.append(RecFeedback(key: it.id, action: .moreLike, features: Array(Features.of(it).filter { $0.value >= 0.8 }.keys.prefix(8)), date: now))
        } else if q.id.hasPrefix("dim:"), option != "neutral", let def = TasteDNA.defs.first(where: { "dim:" + $0.id == q.id }) {
            state.feedback.append(RecFeedback(key: q.id, action: option == "more" ? .moreLike : .lessLike, features: def.keys, date: now))
        }
    }
}
