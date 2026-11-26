import Foundation

/// The personal analyst answers questions from the local library only.
/// Every answer separates facts (counted from stored records) from inferences (model estimates),
/// lists the items it used, and says plainly when it doesn't understand or has no data.
public struct AnalystAnswer: Sendable {
    public var factsAr: [String] = [], factsEn: [String] = []
    public var inferencesAr: [String] = [], inferencesEn: [String] = []
    public var items: [String] = []          // item ids referenced
    public var understood = true
    public var intent: String
}

public enum Analyst {
    public enum Intent: String, Sendable {
        case topRated, whyLike, abandoned, backlogOldest, genresRated, crossMedia, tasteChange, watchTonight, continueSeries, countFinished, totals, unknown
    }

    /// Keywords are normalised the same way as the question (ى→ي, ة→ه, hamza forms…), keeping their padding spaces.
    static func has(_ q: String, _ words: [String]) -> Bool {
        words.contains { w in
            let n = TextNorm.normalize(w)
            return q.contains((w.hasPrefix(" ") ? " " : "") + n + (w.hasSuffix(" ") ? " " : ""))
        }
    }

    public static func intent(_ question: String) -> (Intent, kind: MediaKind?, n: Int?, subject: String?) {
        let q = " " + TextNorm.normalize(question) + " "
        var kind: MediaKind?
        for (k, words) in NLQuery.kindWords where words.contains(where: { q.contains(" \(TextNorm.normalize($0)) ") }) { kind = k; break }
        let n = q.split(separator: " ").compactMap { Int($0) }.first { $0 > 0 && $0 <= 100 }
        if let r = q.range(of: #"(?:why do i like|why i like|ليش احب|لماذا احب|ليش يعجبني|لماذا يعجبني) (.+)"#, options: .regularExpression) {
            let s = String(q[r]).replacingOccurrences(of: #"^ ?(?:why do i like|why i like|ليش احب|لماذا احب|ليش يعجبني|لماذا يعجبني) "#, with: "", options: .regularExpression)
            return (.whyLike, kind, nil, s.trimmingCharacters(in: CharacterSet(charactersIn: " ?؟")))
        }
        if has(q, ["highest rated", "top rated", "best rated", " top ", " best ", "اعلى تقييم", "الاعلى تقييما", "افضل", "اعلى"]) && !has(q, ["genre", "انواع", "النوع", "الانواع"]) { return (.topRated, kind, n, nil) }
        if has(q, ["genre", "genres", "انواع", "الانواع", "النوع"]) { return (.genresRated, kind, nil, nil) }
        if has(q, ["abandon", "dropped", "gave up", "تركت", "تخليت", "توقفت عن", "المتروكه", "ما كملت"]) { return (.abandoned, kind, nil, nil) }
        if has(q, ["backlog", "longest", "قائمه الانتظار", "الاطول", "اقدم", "من زمان"]) { return (.backlogOldest, kind ?? .game, n, nil) }
        if has(q, ["resemble", "similar to my favorite", "like my favorite", "تشبه العابي", "تشبه افلامي", "تشبه مسلسلاتي", "تشبه المفضله", "تشبه مفضلاتي"]) { return (.crossMedia, kind, nil, nil) }
        if has(q, ["changed", "change", "تغير", "تغيّر", "اختلف"]) { return (.tasteChange, nil, nil, nil) }
        if has(q, ["tonight", "watch now", "what should i", "الليله", "وش اشوف", "ماذا اشاهد", "شو اشوف", "اقترح", "ماذا العب", "وش العب"]) { return (.watchTonight, kind, nil, nil) }
        if has(q, ["continue", "unfinished", "اكمل", "اكمال", "غير المكتمله", "اللي ما خلصتها"]) { return (.continueSeries, kind ?? .tv, nil, nil) }
        if has(q, ["how many", "كم"]) { return (.countFinished, kind, nil, nil) }
        if has(q, ["total", "hours", "statistics", "stats", "ساعات", "احصائيات", "مجموع"]) { return (.totals, kind, nil, nil) }
        return (.unknown, kind, n, nil)
    }

    public static func answer(_ question: String, items: [MediaItem], events: [ActivityEvent], profile: TasteProfile, state: IntelligenceState,
                              candidates: [MediaItem] = [], now: Date = Date()) -> AnalystAnswer {
        let parsed = Analyst.intent(question)
        let intent = parsed.0, kind = parsed.kind, n = parsed.n, subject = parsed.subject
        var a = AnalystAnswer(intent: intent.rawValue)
        let lib = items.filter { !$0.user.hidden && (kind == nil || $0.kind == kind) }
        let kAr = kind.map { ["movie": "أفلام", "tv": "مسلسلات", "game": "ألعاب"][$0.rawValue]! } ?? "أعمال"
        let kEn = kind.map { ["movie": "movies", "tv": "shows", "game": "games"][$0.rawValue]! } ?? "titles"
        func line(_ it: MediaItem) -> String { "\(it.title)\(it.year.map { " (\($0))" } ?? "")" }
        let evBy = Dictionary(grouping: events, by: \.itemID)

        switch intent {
        case .topRated:
            let top = lib.filter { $0.user.rating != nil }.sorted { ($0.user.rating!, $0.user.ratingDate ?? .distantPast) > ($1.user.rating!, $1.user.ratingDate ?? .distantPast) }.prefix(n ?? 10)
            if top.isEmpty { a.factsAr = ["لا توجد \(kAr) مقيّمة بعد."]; a.factsEn = ["No rated \(kEn) yet."]; break }
            a.factsAr = ["أعلى \(top.count) \(kAr) في تقييمك:"] + top.enumerated().map { "\($0.offset + 1). \(line($0.element)) — \(one($0.element.user.rating!))" }
            a.factsEn = ["Your top \(top.count) \(kEn):"] + top.enumerated().map { "\($0.offset + 1). \(line($0.element)) — \(one($0.element.user.rating!))" }
            a.items = top.map(\.id)

        case .whyLike:
            let s = subject ?? ""
            guard let it = SearchIndex.search(items, s, limit: 1).first else {
                a.understood = false; a.factsAr = ["لم أجد «\(s)» في مكتبتك."]; a.factsEn = ["I couldn't find “\(s)” in your library."]; break
            }
            a.items = [it.id]
            var fAr: [String] = [], fEn: [String] = []
            if let r = it.user.rating { fAr.append("قيّمته \(one(r)) (متوسط تقييماتك \(one(profile.meanRating)))."); fEn.append("You rated it \(one(r)) (your average is \(one(profile.meanRating))).") }
            if it.user.favorite { fAr.append("هو ضمن مفضلتك."); fEn.append("It's in your favorites.") }
            let views = (evBy[it.id] ?? []).filter { $0.kind == .watch }.count
            if views > 1 { fAr.append("شاهدته \(views) مرات."); fEn.append("You've watched it \(views) times.") }
            if it.kind == .tv { let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now); fAr.append("شاهدت \(pg.watched.count) حلقة (\(Int(pg.percent))%)."); fEn.append("You've watched \(pg.watched.count) episodes (\(Int(pg.percent))%).") }
            if !it.user.criteria.isEmpty {
                let best = it.user.criteria.sorted { $0.value > $1.value }.prefix(2).map { "\($0.key) \(one($0.value))" }.joined(separator: "، ")
                fAr.append("أعلى معاييرك فيه: \(best)."); fEn.append("Your highest criteria for it: \(best.replacingOccurrences(of: "، ", with: ", ")).")
            }
            a.factsAr = fAr; a.factsEn = fEn
            let w = Insights.why(it, profile: profile)
            if !w.matchingAr.isEmpty {
                a.inferencesAr.append("يتوافق مع ما تقيّمه عادةً أعلى: \(w.matchingAr.joined(separator: "، ")).")
                a.inferencesEn.append("It matches what you usually rate higher: \(w.matchingEn.joined(separator: ", ")).")
                let refs = w.evidenceItems.compactMap { id in items.first { $0.id == id }?.title }.prefix(4)
                if !refs.isEmpty { a.inferencesAr.append("أمثلة من مكتبتك بنفس السمات: \(refs.joined(separator: "، "))."); a.inferencesEn.append("Examples with the same traits: \(refs.joined(separator: ", ")).") }
                a.items += w.evidenceItems
            } else { a.inferencesAr.append("لا توجد أدلة كافية بعد لتفسير ذلك."); a.inferencesEn.append("Not enough evidence yet to explain it.") }

        case .abandoned:
            let ab = lib.filter { $0.user.status?.isStopped == true }.sorted { ($0.user.statusChangedAt ?? .distantPast) > ($1.user.statusChangedAt ?? .distantPast) }
            if ab.isEmpty { a.factsAr = ["لم تترك أي \(kAr)."]; a.factsEn = ["You haven't abandoned any \(kEn)."]; break }
            a.factsAr = ["تركت \(ab.count) من الـ\(kAr):"] + ab.prefix(20).map { it in
                var s = "• " + line(it)
                if it.kind == .tv { let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now); s += " — \(pg.watched.count)/\(pg.total) حلقة" }
                return s
            }
            a.factsEn = ["You abandoned \(ab.count) \(kEn):"] + ab.prefix(20).map { it in
                var s = "• " + line(it)
                if it.kind == .tv { let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now); s += " — \(pg.watched.count)/\(pg.total) episodes" }
                return s
            }
            a.items = ab.map(\.id)

        case .backlogOldest:
            let bl = items.filter { $0.kind == (kind ?? .game) && ($0.user.status?.isPlanned ?? false) }.sorted { $0.user.addedAt < $1.user.addedAt }.prefix(n ?? 10)
            if bl.isEmpty { a.factsAr = ["قائمة الانتظار فارغة."]; a.factsEn = ["Your backlog is empty."]; break }
            a.factsAr = ["الأقدم في قائمة الانتظار:"] + bl.map { "• \(line($0)) — منذ \(Int(now.timeIntervalSince($0.user.addedAt) / 86400)) يومًا" }
            a.factsEn = ["Longest in your backlog:"] + bl.map { "• \(line($0)) — \(Int(now.timeIntervalSince($0.user.addedAt) / 86400)) days" }
            a.items = bl.map(\.id)

        case .genresRated:
            var acc: [String: [Double]] = [:]
            for it in lib { if let r = it.user.rating { for g in it.meta.genres { acc[g, default: []].append(r) } } }
            let rows = acc.filter { $0.value.count >= 2 }.map { ($0.key, $0.value.reduce(0, +) / Double($0.value.count), $0.value.count) }.sorted { $0.1 > $1.1 }.prefix(10)
            if rows.isEmpty { a.factsAr = ["لا توجد تقييمات كافية لكل نوع (أقل من عملين)."]; a.factsEn = ["Not enough ratings per genre yet (fewer than two each)."]; break }
            a.factsAr = ["متوسط تقييمك حسب النوع (عملان على الأقل):"] + rows.map { "• \($0.0): \(one($0.1)) من \($0.2)" }
            a.factsEn = ["Your average rating by genre (at least two titles):"] + rows.map { "• \($0.0): \(one($0.1)) across \($0.2)" }

        case .crossMedia:
            let favGames = items.filter { ($0.kind == .game) && (($0.user.rating ?? 0) >= 8 || $0.user.favorite) }
            let favOthers = items.filter { $0.kind != .game && (($0.user.rating ?? 0) >= 8 || $0.user.favorite) }
            let target: MediaKind = kind ?? .movie
            let anchors = target == .game ? favOthers : favGames
            let pool = (items + candidates).filter { $0.kind == target && !$0.isDone }
            var rows: [(MediaItem, CrossMatch)] = []
            for it in pool { if let m = Recommender.crossMatch(it, liked: anchors) { rows.append((it, m)) } }
            rows.sort { $0.1.score > $1.1.score }
            if anchors.isEmpty { a.factsAr = ["لا توجد مفضلات (تقييم 8+) في الفئة الأخرى بعد."]; a.factsEn = ["No favorites (rated 8+) in the other category yet."]; break }
            if rows.isEmpty { a.factsAr = ["لم أجد تطابقًا محددًا (أكثر من نوع عام مشترك) بين ما لديك."]; a.factsEn = ["I found no specific match (beyond a shared broad genre) among your titles."]; break }
            a.factsAr = ["تطابقات بسمات مشتركة محددة:"]; a.factsEn = ["Matches with specific shared traits:"]
            for (it, m) in rows.prefix(8) {
                let anc = items.first { $0.id == m.anchorID }?.title ?? "?"
                a.factsAr.append("• \(line(it)) ↔ «\(anc)»: \(m.shared.prefix(3).map { Concepts.labels[$0]?.ar ?? $0 }.joined(separator: "، "))")
                a.factsEn.append("• \(line(it)) ↔ “\(anc)”: \(m.shared.prefix(3).map { Concepts.labels[$0]?.en ?? $0 }.joined(separator: ", "))")
                a.items.append(it.id)
            }
            a.inferencesAr = ["السمات مستخرجة من الأنواع والثيمات والكلمات المفتاحية في بيانات المصادر."]; a.inferencesEn = ["Traits come from genres, themes and keywords in source metadata."]

        case .tasteChange:
            let sh = Insights.shifts(profile, now: now, recentDays: 365)
            if sh.isEmpty { a.factsAr = ["لا يوجد نشاط كافٍ في السنة الأخيرة وما قبلها للمقارنة (5 أعمال على الأقل في كل فترة)."]; a.factsEn = ["Not enough activity in the last year and before to compare (at least 5 titles in each)."]; break }
            a.inferencesAr = sh.prefix(5).map { "\($0.titleAr): \($0.detailAr)" }; a.inferencesEn = sh.prefix(5).map { "\($0.titleEn): \($0.detailEn)" }
            a.items = sh.flatMap(\.evidence)

        case .watchTonight:
            guard let pick = TodayPicker.pick(library: items.filter { kind == nil || $0.kind == kind }, events: events, candidates: candidates.filter { kind == nil || $0.kind == kind },
                                              profile: profile, state: state, availableMinutes: nil, mood: nil, now: now) else {
                a.factsAr = ["لا يوجد ما أقترحه: أضف أعمالًا إلى «أريد مشاهدتها» أو قائمة الانتظار."]; a.factsEn = ["Nothing to suggest yet: add titles to your watchlist or backlog."]; break
            }
            a.items = [pick.item.id]
            a.factsAr = ["اقتراحي: \(line(pick.item))" + (pick.episode.map { " — الحلقة \($0.number) من الموسم \($0.season)" } ?? "")]
            a.factsEn = ["My pick: \(line(pick.item))" + (pick.episode.map { " — S\($0.season)E\($0.number)" } ?? "")]
            a.inferencesAr = pick.reasonsAr; a.inferencesEn = pick.reasonsEn

        case .continueSeries:
            let rows = items.filter { $0.kind == .tv && ($0.user.status == .watching || $0.user.status == .onHold || $0.user.status == .rewatching) }
                .map { ($0, TVTracker.progress($0.meta, events: evBy[$0.id] ?? [], today: now)) }.filter { $0.1.next != nil }
                .sorted { ($0.1.percent, $0.0.user.rating ?? 0) > ($1.1.percent, $1.0.user.rating ?? 0) }
            if rows.isEmpty { a.factsAr = ["لا توجد مسلسلات قيد المتابعة بحلقات متبقية."]; a.factsEn = ["No shows in progress with episodes left."]; break }
            a.factsAr = ["مسلسلات تنتظرك (الأقرب للنهاية أولًا):"] + rows.prefix(10).map { "• \(line($0.0)) — الحلقة التالية م\($0.1.next!.season) ح\($0.1.next!.number)، متبقٍ \($0.1.remaining)" }
            a.factsEn = ["Shows waiting for you (closest to the end first):"] + rows.prefix(10).map { "• \(line($0.0)) — next S\($0.1.next!.season)E\($0.1.next!.number), \($0.1.remaining) left" }
            a.items = rows.map(\.0.id)

        case .countFinished:
            let y = Day.cal.component(.year, from: now)
            let nq = TextNorm.normalize(question)
            let thisYear = nq.contains("this year") || nq.contains("السنه") || nq.contains("هالسنه") || nq.contains("هذا العام")
            let st = StatsEngine.compute(items: items, events: events, year: thisYear ? y : nil)
            let scopeAr = thisYear ? "في \(y)" : "إجمالًا", scopeEn = thisYear ? "in \(y)" : "in total"
            switch kind {
            case .movie?: a.factsAr = ["شاهدت \(st.movieViewings) مشاهدة أفلام \(scopeAr) (\(st.movieRewatches) إعادة)."]; a.factsEn = ["\(st.movieViewings) movie viewings \(scopeEn) (\(st.movieRewatches) rewatches)."]
            case .tv?: a.factsAr = ["\(st.episodesWatched) حلقة \(scopeAr)، و\(st.showsCompleted) مسلسل مكتمل."]; a.factsEn = ["\(st.episodesWatched) episodes \(scopeEn), \(st.showsCompleted) shows completed."]
            case .game?: a.factsAr = ["\(st.gamesCompleted) لعبة مكتملة، و\(st.playMinutes / 60) ساعة لعب \(scopeAr)."]; a.factsEn = ["\(st.gamesCompleted) games completed, \(st.playMinutes / 60) hours played \(scopeEn)."]
            case nil: a.factsAr = ["\(st.movieViewings) مشاهدة أفلام، \(st.episodesWatched) حلقة، \(st.playMinutes / 60) ساعة لعب \(scopeAr)."]; a.factsEn = ["\(st.movieViewings) movie viewings, \(st.episodesWatched) episodes, \(st.playMinutes / 60) hours played \(scopeEn)."]
            }

        case .totals:
            let st = StatsEngine.compute(items: items, events: events)
            a.factsAr = ["المكتبة: \(st.byKind[.movie] ?? 0) فيلم، \(st.byKind[.tv] ?? 0) مسلسل، \(st.byKind[.game] ?? 0) لعبة.",
                         "الوقت المسجّل: \(st.totalMinutes / 60) ساعة (أفلام \(st.movieMinutes / 60)، مسلسلات \(st.tvMinutes / 60)، ألعاب \(st.playMinutes / 60))."]
            a.factsEn = ["Library: \(st.byKind[.movie] ?? 0) movies, \(st.byKind[.tv] ?? 0) shows, \(st.byKind[.game] ?? 0) games.",
                         "Logged time: \(st.totalMinutes / 60) h (movies \(st.movieMinutes / 60), shows \(st.tvMinutes / 60), games \(st.playMinutes / 60))."]

        case .unknown:
            a.understood = false
            // Fall back to a library search so the user still gets something factual.
            let hits = SearchIndex.search(items, question, limit: 5)
            a.factsAr = ["لم أفهم السؤال تمامًا. جرّب: «أعلى 10 ألعاب»، «ليش أحب …»، «المسلسلات التي تركتها»، «ماذا أشاهد الليلة؟»"]
            a.factsEn = ["I didn't fully understand. Try: “top 10 games”, “why do I like …”, “shows I abandoned”, “what should I watch tonight?”"]
            if !hits.isEmpty { a.factsAr.append("نتائج بحث مطابقة: " + hits.map(line).joined(separator: "، ")); a.factsEn.append("Matching search results: " + hits.map(line).joined(separator: ", ")); a.items = hits.map(\.id) }
        }
        var seen = Set<String>(); a.items = a.items.filter { seen.insert($0).inserted }
        return a
    }
}
