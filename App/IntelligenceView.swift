import SwiftUI
import CVVCore

/// Taste: on-device analysis of the user's own collection. It never suggests new titles by itself;
/// the analyst answers only what the user asks (including "what should I watch tonight?" — picked from their own library).
struct TasteView: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) {
                Text(L("ذوقي", "Taste")).tag(0)
                Text(L("أنماط", "Patterns")).tag(1)
                Text(L("تقييماتي", "Ratings")).tag(2)
                Text(L("اسأل", "Ask")).tag(3)
            }
            .pickerStyle(.segmented).padding(.horizontal, Theme.s4).padding(.vertical, Theme.s2)
            if model.taste.itemCount < 3 && section != 3 {
                EmptyStateView(icon: "sparkles", title: L("يحتاج بيانات أكثر", "Needs a bit more data"),
                               message: L("قيّم أو أكمل 3 أعمال على الأقل. كل التحليل يجري على جهازك ولا يُرسل شيء.", "Rate or finish at least 3 titles. Everything runs on your device; nothing is sent."))
                Spacer()
            } else {
                switch section {
                case 0: TasteProfileView()
                case 1: PatternsView()
                case 2: RatingAnalysisView()
                default: AnalystView()
                }
            }
        }
        .screenBackground()
        .navigationTitle(L("ذوقي", "My taste"))
    }
}

struct TasteProfileView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let dims = TasteDNA.dimensions(model.taste).filter { $0.evidence >= 3 }
        let arch = Archetypes.detect(dims, dismissed: model.intelligence.dismissedArchetypes)
        let prefs = model.taste.stats.filter { $0.value.n >= 3 && ($0.key.hasPrefix("concept:") || $0.key.hasPrefix("genre:") || $0.key.hasPrefix("person:")) }
            .sorted { $0.value.shrunk > $1.value.shrunk }
        List {
            Section {
                Text(L("مبني على \(model.taste.itemCount) عملًا قيّمته أو أكملته. هذه تقديرات من بيانات الأعمال، وليست حقائق عنك.",
                       "Built from \(model.taste.itemCount) titles you rated or finished. These are estimates from title metadata, not facts about you."))
                    .font(Theme.caption).foregroundStyle(Theme.muted)
            }
            if !arch.isEmpty {
                Section(L("كيف يبدو ذوقك", "How your taste reads")) {
                    ForEach(arch.prefix(3)) { a in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Lang.isArabic ? a.nameAr : a.nameEn).font(Theme.font(15, .semibold))
                            Text(Lang.isArabic ? a.descriptionAr : a.descriptionEn).font(Theme.font(13)).foregroundStyle(Theme.muted)
                            Text(L("أمثلة: ", "e.g. ") + a.evidence.prefix(4).compactMap { model.item($0)?.displayTitle }.joined(separator: "، ")).font(Theme.caption).foregroundStyle(Theme.faint)
                        }
                        .swipeActions { Button(L("ليس أنا", "Not me")) { model.perform { lib in lib.intelligence.dismissedArchetypes.append(a.id); try lib.saveIntelligence() } } }
                    }
                }
            }
            Section(L("ما يعجبك أكثر", "What you like most")) {
                ForEach(Array(prefs.prefix(8)), id: \.key) { k, s in prefRow(k, s) }
                if prefs.isEmpty { Text(L("لا توجد أدلة كافية بعد.", "Not enough evidence yet.")).foregroundStyle(Theme.muted) }
            }
            let dislikes = prefs.filter { $0.value.shrunk < -0.15 }.suffix(4)
            if !dislikes.isEmpty {
                Section(L("ما يعجبك أقل", "What you like less")) { ForEach(Array(dislikes.reversed()), id: \.key) { k, s in prefRow(k, s) } }
            }
            if !dims.isEmpty {
                Section(L("أبعاد الذوق", "Taste dimensions")) {
                    ForEach(dims) { d in
                        HStack {
                            Text(Lang.isArabic ? d.labelAr : d.labelEn).font(Theme.font(14))
                            Spacer()
                            if let t = d.trend { Image(systemName: t >= 0 ? "arrow.up.right" : "arrow.down.right").font(.system(size: 11)).foregroundStyle(t >= 0 ? Theme.ok : Theme.heart) }
                            StrengthBar(value: d.strength).frame(width: 90)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .plainList()
    }
    private func prefRow(_ key: String, _ s: FeatureStat) -> some View {
        HStack {
            Text(Features.label(key, arabic: Lang.isArabic)).font(Theme.font(14)).lineLimit(1)
            Spacer()
            Text(L("\(s.n) عمل", "\(s.n) titles")).font(Theme.caption).foregroundStyle(Theme.muted)
            StrengthBar(value: s.shrunk).frame(width: 70)
        }
    }
}

struct StrengthBar: View {
    let value: Double   // −1…1
    var body: some View {
        GeometryReader { g in
            let w = g.size.width / 2
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 5)
                Capsule().fill(value >= 0 ? Theme.ok : Theme.heart)
                    .frame(width: w * min(1, abs(value)), height: 5)
                    .offset(x: value >= 0 ? w : w - w * min(1, abs(value)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 10)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel(String(format: "%.2f", value))
    }
}

struct PatternsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let t = model.taste
        let groups: [(String, [Insight])] = [
            (L("أنماط في أعلى تقييماتك", "Patterns in your top ratings"), Insights.hiddenPatterns(t)),
            (L("كيف تغيّر ذوقك", "How your taste changed"), Insights.shifts(t, recentDays: 365)),
            (L("تقييمات خارج نمطك", "Ratings outside your pattern"), Insights.anomalies(t)),
        ]
        let pairs = similarFavorites()
        List {
            ForEach(groups.indices, id: \.self) { i in
                Section(groups[i].0) {
                    if groups[i].1.isEmpty { Text(L("لا يوجد ما يكفي من الأدلة بعد.", "Not enough evidence yet.")).font(Theme.font(13)).foregroundStyle(Theme.muted) }
                    ForEach(groups[i].1.prefix(5)) { ins in InsightRow(insight: ins) }
                }
            }
            Section(L("تشابه بين مفضلاتك", "Similarities between your favorites")) {
                if pairs.isEmpty { Text(L("تظهر عندما تشترك مفضلاتك في سمات محددة.", "Appears when your favorites share specific traits.")).font(Theme.font(13)).foregroundStyle(Theme.muted) }
                ForEach(pairs.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(pairs[i].0.displayTitle)  ↔  \(pairs[i].1.displayTitle)").font(Theme.font(14, .semibold))
                        Text(pairs[i].2.map { Lang.isArabic ? (Concepts.labels[$0]?.ar ?? $0) : (Concepts.labels[$0]?.en ?? $0) }.joined(separator: "، ")).font(Theme.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .plainList()
    }
    /// Pairs of liked titles (also across movies/shows/games) that share specific traits, strongest first.
    private func similarFavorites() -> [(MediaItem, MediaItem, [String])] {
        let liked = model.items.filter { ($0.user.rating ?? 0) >= 8 || $0.user.favorite }.prefix(80)
        var out: [(MediaItem, MediaItem, [String], Int)] = []
        let arr = Array(liked)
        for i in arr.indices {
            let ci = Concepts.of(arr[i].meta).filter { !Concepts.isBroad($0) }
            for j in arr.indices where j > i {
                let shared = ci.intersection(Concepts.of(arr[j].meta))
                if shared.count >= 2 { out.append((arr[i], arr[j], shared.sorted(), shared.count + (arr[i].kind != arr[j].kind ? 1 : 0))) }
            }
        }
        return out.sorted { $0.3 > $1.3 }.prefix(8).map { ($0.0, $0.1, $0.2) }
    }
}

struct InsightRow: View {
    @Environment(AppModel.self) private var model
    let insight: Insight
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Lang.isArabic ? insight.titleAr : insight.titleEn).font(Theme.font(14, .semibold))
                if insight.isPrediction { Text(L("تقدير", "Estimate")).font(Theme.font(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.raised, in: Capsule()) }
            }
            Text(Lang.isArabic ? insight.detailAr : insight.detailEn).font(Theme.font(13)).foregroundStyle(Theme.muted)
            let ev = insight.evidence.prefix(4).compactMap { model.item($0)?.displayTitle }
            if !ev.isEmpty { Text(L("من مكتبتك: ", "From your library: ") + ev.joined(separator: "، ")).font(Theme.caption).foregroundStyle(Theme.faint) }
        }
    }
}

/// Rating analysis in plain language, from stored ratings only.
struct RatingAnalysisView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let rated = model.items.filter { $0.user.stars != nil }
        let stars = rated.compactMap(\.user.stars)
        let avg = stars.isEmpty ? 0 : stars.reduce(0, +) / Double(stars.count)
        let dist = Dictionary(grouping: stars, by: { $0 }).mapValues(\.count)
        let maxC = max(1, dist.values.max() ?? 1)
        List {
            Section {
                Text(sentence(rated: rated, avg: avg)).font(Theme.font(14))
            }
            Section(L("توزيع النجوم", "Star distribution")) {
                ForEach([5, 4.5, 4, 3.5, 3, 2.5, 2, 1.5, 1, 0.5], id: \.self) { s in
                    HStack {
                        StarsView(stars: s, size: 9).frame(width: 80, alignment: .leading)
                        ProgressBar(value: Double(dist[s] ?? 0) / Double(maxC), color: Theme.star)
                        Text("\(dist[s] ?? 0)").font(Theme.caption).foregroundStyle(Theme.muted).frame(width: 30)
                    }
                }
            }
            Section(L("حسب الفئة", "By category")) {
                ForEach(MediaKind.allCases) { k in
                    let s = rated.filter { $0.kind == k }.compactMap(\.user.stars)
                    let total = model.items.filter { $0.kind == k }.count
                    LabeledContent(Theme.kindName(k, plural: true), value: s.isEmpty ? L("لا تقييمات", "No ratings") : L("★ \(starsText((s.reduce(0, +) / Double(s.count) * 10).rounded() / 10)) · \(s.count) من \(total)", "★ \(starsText((s.reduce(0, +) / Double(s.count) * 10).rounded() / 10)) · \(s.count) of \(total)"))
                }
            }
        }
        .plainList()
    }
    private func sentence(rated: [MediaItem], avg: Double) -> String {
        guard !rated.isEmpty else { return L("لم تقيّم أي عمل بعد.", "You haven't rated anything yet.") }
        let high = rated.filter { ($0.user.stars ?? 0) >= 4.5 }.count
        let low = rated.filter { ($0.user.stars ?? 0) <= 2 }.count
        let tone = avg >= 4 ? L("تقيّم بسخاء", "You rate generously") : avg <= 2.5 ? L("تقيّم بصرامة", "You rate strictly") : L("تقييماتك متوازنة", "Your ratings are balanced")
        return L("\(tone): متوسطك \(starsText((avg * 10).rounded() / 10)) من 5 على \(rated.count) تقييم. أعطيت 4.5 نجوم أو أكثر لـ\(high) عمل، ونجمتين أو أقل لـ\(low).",
                 "\(tone): you average \(starsText((avg * 10).rounded() / 10))/5 across \(rated.count) ratings. \(high) titles got 4.5★ or more, \(low) got 2★ or less.")
    }
}

/// Personal AI analyst: answers from the local library. Facts and inferences are shown separately.
struct AnalystView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var thread: [(q: String, a: AnalystAnswer)] = []
    private var examples: [String] {
        [L("أعلى 10 أفلام تقييمًا", "My ten highest-rated films"), L("ما المسلسلات التي تركتها؟", "Which shows have I abandoned?"),
         L("ما الأنواع التي أقيّمها أعلى؟", "What genres do I rate highest?"), L("هل تغيّر ذوقي خلال السنة؟", "Has my taste changed over the past year?"),
         L("أي مسلسل غير مكتمل أكمل؟", "Which unfinished series should I continue?"), L("كم فيلمًا شاهدت هذه السنة؟", "How many movies did I watch this year?")]
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.s4) {
                    Text(L("يجيب من مكتبتك فقط، على جهازك. الحقائق محسوبة من سجلاتك، والاستنتاجات مُعلَّمة.",
                           "Answers from your library only, on your device. Facts are counted from your records; inferences are labelled."))
                        .font(Theme.caption).foregroundStyle(Theme.muted)
                    if thread.isEmpty { FlowRow(items: examples) { e in Button { ask(e) } label: { Pill(text: e) }.buttonStyle(.plain) } }
                    ForEach(thread.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: Theme.s2) {
                            Text(thread[i].q).font(Theme.font(14, .semibold)).padding(10).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12))
                            AnswerView(answer: thread[i].a)
                        }
                    }
                }
                .padding(Theme.s4)
            }
            HStack {
                TextField(L("اسأل عن مكتبتك…", "Ask about your library…"), text: $question).onSubmit { ask(question) }
                    .padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                Button { ask(question) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)) }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel(L("اسأل", "Ask"))
            }
            .padding(Theme.s3).background(Theme.surface.opacity(0.6))
        }
    }
    private func ask(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let a = Analyst.answer(t, items: model.items, events: model.events, profile: model.taste, state: model.intelligence, candidates: [])
        thread.append((t, a)); question = ""
    }
}

struct AnswerView: View {
    @Environment(AppModel.self) private var model
    let answer: AnalystAnswer
    var body: some View {
        let facts = Lang.isArabic ? answer.factsAr : answer.factsEn
        let inf = Lang.isArabic ? answer.inferencesAr : answer.inferencesEn
        VStack(alignment: .leading, spacing: 6) {
            if !facts.isEmpty {
                Label(L("من سجلاتك", "From your records"), systemImage: "checkmark.seal").font(Theme.font(11, .bold)).foregroundStyle(Theme.ok)
                ForEach(facts, id: \.self) { Text($0).font(Theme.font(14)) }
            }
            if !inf.isEmpty {
                Label(L("استنتاج تقديري", "Inference"), systemImage: "sparkles").font(Theme.font(11, .bold)).foregroundStyle(Theme.accent)
                ForEach(inf, id: \.self) { Text($0).font(Theme.font(14)).foregroundStyle(Theme.text.opacity(0.85)) }
            }
            let refs = answer.items.prefix(8).compactMap { model.item($0) }
            if !refs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(refs) { it in NavigationLink(value: Route.item(it.id)) { Pill(text: it.displayTitle) }.buttonStyle(.plain) } }
                }
            }
        }
    }
}
