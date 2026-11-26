import SwiftUI
import CVVCore

struct IntelligenceView: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                        Button { section = i } label: { Chip(text: t, selected: section == i) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 8)
            if model.profile.itemCount < 3 && section != 4 {
                EmptyStateView(icon: "brain", title: L("الذكاء يحتاج بيانات", "Intelligence needs data"),
                               message: L("قيّم أو أكمل 3 أعمال على الأقل ليبدأ التحليل. كل التحليل يجري على جهازك.", "Rate or finish at least 3 titles to start. All analysis runs on your device."))
                Spacer()
            } else {
                switch section {
                case 0: TasteDNAView()
                case 1: InsightsList()
                case 2: WhatIfView()
                case 3: AccuracyMemoryView()
                default: AnalystView()
                }
            }
        }
        .screenBackground()
    }
    private var titles: [String] { [L("حمض الذوق", "Taste DNA"), L("رؤى", "Insights"), L("ماذا لو؟", "What If?"), L("الذاكرة والدقة", "Memory & accuracy"), L("المحلل", "Analyst")] }
}

struct TasteDNAView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let dims = TasteDNA.dimensions(model.profile)
        let arch = Archetypes.detect(dims, dismissed: model.intelligence.dismissedArchetypes)
        let q = Insights.nextQuestion(model.profile, state: model.intelligence)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("مبني على \(model.profile.itemCount) عملًا قيّمته أو أكملته. القوة من −1 إلى +1 مقارنةً بمتوسطك، مع عدد الأدلة والثقة. هذه تقديرات من البيانات الوصفية وليست حقائق.",
                       "Built from \(model.profile.itemCount) titles you rated or finished. Strength is −1…+1 vs your average, with evidence and confidence. These are estimates from metadata, not facts."))
                    .font(Theme.font(12)).foregroundStyle(Theme.muted).padding(.horizontal, 16)
                if let q { QuestionCard(question: q).padding(.horizontal, 16) }
                if !arch.isEmpty {
                    SectionTitle(title: L("أنماط ذوقك", "Your taste archetypes"), icon: "person.crop.rectangle.stack")
                    ForEach(arch) { a in
                        Card {
                            HStack { Text(Lang.isArabic ? a.nameAr : a.nameEn).font(Theme.font(15, .bold)).foregroundStyle(Theme.gold); Spacer()
                                Text("\(Int(a.score * 100))").font(Theme.font(12)).foregroundStyle(Theme.muted)
                                Menu { Button(L("ليس أنا", "Not me"), role: .destructive) { model.perform { lib in lib.intelligence.dismissedArchetypes.append(a.id); try lib.saveIntelligence() } } } label: { Image(systemName: "ellipsis") } }
                            Text(Lang.isArabic ? a.descriptionAr : a.descriptionEn).font(Theme.font(13))
                            Text(L("الأدلة: ", "Evidence: ") + a.evidence.compactMap { model.item($0)?.displayTitle }.joined(separator: "، ")).font(Theme.font(11)).foregroundStyle(Theme.muted)
                            Text(L("وصف متغير وليس هوية ثابتة.", "A descriptive, evolving model — not a permanent label.")).font(Theme.font(10)).foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                SectionTitle(title: L("أبعاد الذوق", "Taste dimensions"), icon: "dna")
                ForEach(dims) { d in DimensionRow(dim: d).padding(.horizontal, 16) }
                SectionTitle(title: L("أقوى التفضيلات", "Strongest preferences"), icon: "list.number")
                let prefs = model.profile.stats.filter { $0.value.n >= 3 && !$0.key.hasPrefix("kind:") && !$0.key.hasPrefix("era:") }
                    .sorted { abs($0.value.shrunk) > abs($1.value.shrunk) }.prefix(16)
                ForEach(Array(prefs), id: \.key) { k, s in
                    HStack {
                        Text(Features.label(k, arabic: Lang.isArabic)).font(Theme.font(13)).lineLimit(1)
                        Spacer()
                        Text(L("\(s.n) دليل", "\(s.n) items")).font(Theme.font(11)).foregroundStyle(Theme.muted)
                        StrengthBar(value: s.shrunk).frame(width: 90)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 8)
        }
    }
}

struct StrengthBar: View {
    let value: Double   // −1…1
    var body: some View {
        GeometryReader { g in
            let w = g.size.width / 2
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Rectangle().fill(value >= 0 ? Theme.ok : Theme.wine)
                    .frame(width: w * min(1, abs(value)), height: 6)
                    .offset(x: value >= 0 ? w : w - w * min(1, abs(value)))
                Rectangle().fill(Theme.faint).frame(width: 1, height: 10).offset(x: w)
            }
        }
        .frame(height: 10)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel(String(format: "%.2f", value))
    }
}

struct DimensionRow: View {
    @Environment(AppModel.self) private var model
    let dim: TasteDimension
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation { open.toggle() } } label: {
                HStack {
                    Text(Lang.isArabic ? dim.labelAr : dim.labelEn).font(Theme.font(14, .semibold))
                    Spacer()
                    if let t = dim.trend { Image(systemName: t >= 0 ? "arrow.up.right" : "arrow.down.right").font(.system(size: 11)).foregroundStyle(t >= 0 ? Theme.ok : Theme.wine) }
                    StrengthBar(value: dim.strength).frame(width: 100)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 12) {
                Text(L("القوة \(String(format: "%+.2f", dim.strength))", "Strength \(String(format: "%+.2f", dim.strength))"))
                Text(L("أدلة \(dim.evidence)", "Evidence \(dim.evidence)"))
                Text(L("ثقة \(Int(dim.confidence * 100))%", "Confidence \(Int(dim.confidence * 100))%"))
            }
            .font(Theme.font(11)).foregroundStyle(Theme.muted)
            if open { Text(dim.examples.compactMap { model.item($0)?.displayTitle }.joined(separator: "، ")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
        }
        .cardStyle()
    }
}

struct QuestionCard: View {
    @Environment(AppModel.self) private var model
    let question: Insights.Question
    var body: some View {
        Card {
            Label(L("سؤال سريع يحسّن دقة التوصيات", "A quick question to sharpen recommendations"), systemImage: "questionmark.bubble").font(Theme.font(12, .bold)).foregroundStyle(Theme.gold)
            Text(Lang.isArabic ? question.textAr : question.textEn).font(Theme.font(15, .semibold))
            FlowRow(items: question.options.map(\.id)) { id in
                let o = question.options.first { $0.id == id }!
                Button { answer(id) } label: { Chip(text: Lang.isArabic ? o.ar : o.en) }.buttonStyle(.plain)
            }
            Button(L("تخطَّ", "Skip")) { answer(nil) }.font(Theme.font(12)).foregroundStyle(Theme.muted)
        }
    }
    private func answer(_ id: String?) {
        model.perform { lib in
            if let id { Insights.answer(question, option: id, items: lib.items, state: &lib.intelligence) } else { lib.intelligence.answeredQuestions.append(question.id) }
            try lib.saveIntelligence()
        }
    }
}

struct InsightsList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let p = model.profile
        let groups: [(String, String, [Insight])] = [
            (L("أنماط خفية", "Hidden patterns"), "eye.trianglebadge.exclamationmark", Insights.hiddenPatterns(p)),
            (L("تغيّر التفضيلات", "Preference shifts"), "arrow.left.arrow.right", Insights.shifts(p)),
            (L("تقييمات غير معتادة", "Taste anomalies"), "exclamationmark.triangle", Insights.anomalies(p)),
            (L("توقعات تطور الذوق", "Taste drift forecast"), "chart.line.uptrend.xyaxis", Insights.driftForecast(p)),
        ]
        let cross = crossMatches()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(groups.indices, id: \.self) { i in
                    SectionTitle(title: groups[i].0, icon: groups[i].1)
                    if groups[i].2.isEmpty { Text(L("لا يوجد ما يكفي من الأدلة بعد.", "Not enough evidence yet.")).font(Theme.font(12)).foregroundStyle(Theme.muted).padding(.horizontal, 16) }
                    ForEach(groups[i].2) { ins in InsightCard(insight: ins).padding(.horizontal, 16) }
                }
                SectionTitle(title: L("روابط عبر الوسائط", "Cross-media links"), icon: "arrow.triangle.swap")
                if cross.isEmpty { Text(L("لا روابط محددة بعد (لا نعتمد نوعًا عامًا مشتركًا وحده).", "No specific links yet (a shared broad genre alone doesn't count).")).font(Theme.font(12)).foregroundStyle(Theme.muted).padding(.horizontal, 16) }
                ForEach(cross.indices, id: \.self) { i in
                    let (it, m) = cross[i]
                    if let a = model.item(m.anchorID) {
                        Card {
                            Text("\(it.displayTitle) ↔ \(a.displayTitle)").font(Theme.font(14, .semibold))
                            Text("\(Theme.kindName(it.kind)) ↔ \(Theme.kindName(a.kind)) · " + m.shared.map { Lang.isArabic ? (Concepts.labels[$0]?.ar ?? $0) : (Concepts.labels[$0]?.en ?? $0) }.joined(separator: "، ")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
    private func crossMatches() -> [(MediaItem, CrossMatch)] {
        let liked = model.profile.signals.filter { $0.value > 0.6 }.map(\.item)
        let pool = model.items.filter { !$0.isDone && !$0.user.hidden } + model.candidates
        return pool.compactMap { it in Recommender.crossMatch(it, liked: liked).map { (it, $0) } }.sorted { $0.1.score > $1.1.score }.prefix(10).map { $0 }
    }
}

struct InsightCard: View {
    @Environment(AppModel.self) private var model
    let insight: Insight
    var body: some View {
        Card {
            HStack {
                Text(Lang.isArabic ? insight.titleAr : insight.titleEn).font(Theme.font(14, .bold))
                Spacer()
                if insight.isPrediction { Text(L("توقع", "Prediction")).font(Theme.font(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.burgundy, in: Capsule()) }
            }
            Text(Lang.isArabic ? insight.detailAr : insight.detailEn).font(Theme.font(13)).foregroundStyle(.white.opacity(0.85))
            let ev = insight.evidence.compactMap { model.item($0)?.displayTitle }
            if !ev.isEmpty { Text(L("الأدلة: ", "Evidence: ") + ev.joined(separator: "، ")).font(Theme.font(11)).foregroundStyle(Theme.muted) }
            Text(L("ثقة \(Int(insight.confidence * 100))%", "Confidence \(Int(insight.confidence * 100))%")).font(Theme.font(10)).foregroundStyle(Theme.faint)
        }
    }
}

/// "What if?" + recommendation simulator: knobs re-rank recommendations without touching the saved profile.
struct WhatIfView: View {
    @Environment(AppModel.self) private var model
    @State private var k = SimKnobs()
    @State private var useTime = false
    @State private var minutes = 120.0

    var body: some View {
        var knobs = k
        knobs.availableMinutes = useTime ? Int(minutes) : nil
        let pool = model.candidates + model.items.filter { $0.user.status?.isPlanned == true || $0.user.status == .onHold }
        let base = Recommender.recommend(candidates: pool, library: model.items, profile: model.profile, state: model.intelligence, events: model.events, limit: 15)
        let sim = Recommender.recommend(candidates: pool, library: model.items, profile: model.profile, state: model.intelligence, knobs: knobs, events: model.events, limit: 15)
        let baseIDs = Set(base.prefix(10).map(\.id))
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card {
                    Text(L("حرّك المؤشرات لترى كيف تتغير التوصيات. لا يتغير ملفك الفعلي.", "Move the knobs to see how recommendations change. Your real profile isn't modified.")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                    knob(L("أهمية القصة", "Story importance"), $k.storyWeight, 0...3, fmt: "×%.1f")
                    knob(L("أهمية أسلوب اللعب", "Gameplay importance"), $k.gameplayWeight, 0...3, fmt: "×%.1f")
                    knob(L("أطول ← → أقصر", "Longer ← → Shorter"), $k.preferShort, -1...1, fmt: "%+.1f")
                    knob(L("أخف ← → أظلم", "Lighter ← → Darker"), $k.darker, -1...1, fmt: "%+.1f")
                    knob(L("مألوف ← → مختلف تمامًا", "Familiar ← → Completely different"), $k.exploration, 0...1, fmt: "%.1f")
                    Toggle(L("تجاهل الشعبية", "Ignore popularity"), isOn: $k.ignorePopularity)
                    Toggle(L("وقتي المتاح", "Available time"), isOn: $useTime)
                    if useTime { knob(L("الدقائق", "Minutes"), $minutes, 20...300, fmt: "%.0f") }
                    Picker(L("المزاج", "Mood"), selection: $k.mood) {
                        Text(L("أي", "Any")).tag(Mood?.none)
                        ForEach(Mood.allCases, id: \.self) { Text(Lang.isArabic ? $0.labelAr : $0.labelEn).tag(Mood?.some($0)) }
                    }
                    Picker(L("الفئة", "Category"), selection: Binding(get: { k.kinds.first }, set: { k.kinds = $0.map { [$0] } ?? [] })) {
                        Text(L("الكل", "All")).tag(MediaKind?.none)
                        ForEach(MediaKind.allCases) { Text(Theme.kindName($0, plural: true)).tag(MediaKind?.some($0)) }
                    }
                    TextField(L("نوع محدد (اختياري)", "Specific genre (optional)"), text: Binding(get: { k.genre ?? "" }, set: { k.genre = $0.isEmpty ? nil : $0 }))
                    Stepper(L("أقصى صعوبة: \(k.maxDifficulty.map(String.init) ?? "—")", "Max difficulty: \(k.maxDifficulty.map(String.init) ?? "—")"),
                            value: Binding(get: { k.maxDifficulty ?? 6 }, set: { k.maxDifficulty = $0 >= 6 ? nil : $0 }), in: 1...6)
                    Button(L("إعادة الضبط", "Reset")) { k = SimKnobs(); useTime = false }.font(Theme.font(13))
                }
                .padding(.horizontal, 16)
                if pool.isEmpty { Text(L("أضف أعمالًا إلى قوائم الانتظار أو حدّث الاكتشافات لتجربة المحاكاة.", "Add planned titles or refresh discoveries to try the simulator.")).font(Theme.font(13)).foregroundStyle(Theme.muted).padding(.horizontal, 16) }
                SectionTitle(title: L("التوصيات المحاكاة", "Simulated recommendations"), icon: "wand.and.stars")
                ForEach(sim.prefix(10)) { r in
                    HStack(spacing: 10) {
                        PosterView(url: r.item.poster, kind: r.item.kind, corner: 6).frame(width: 40, height: 60)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.item.displayTitle).font(Theme.font(13, .semibold)).lineLimit(1)
                            Text(Lang.isArabic ? r.explanationAr : r.explanationEn).font(Theme.font(11)).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                        Spacer()
                        if !baseIDs.contains(r.id) { Text(L("جديد", "New")).font(Theme.font(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.burgundy, in: Capsule()) }
                        Text(fmt1(r.score)).font(Theme.font(12, .bold)).foregroundStyle(Theme.gold)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 8)
        }
    }
    private func knob(_ title: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, fmt: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title).font(Theme.font(13)); Spacer(); Text(String(format: fmt, v.wrappedValue)).font(Theme.font(12, .semibold)).foregroundStyle(Theme.gold) }
            Slider(value: v, in: r).environment(\.layoutDirection, .leftToRight)
        }
    }
}

struct AccuracyMemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false
    var body: some View {
        let acc = Predictor.accuracy(model.intelligence.predictions)
        let mem = model.intelligence.memory.values.sorted { abs($0.strength) > abs($1.strength) }
        List {
            Section(L("دقة التوقعات", "Prediction accuracy")) {
                if acc.isEmpty { Text(L("تظهر بعد أن تقيّم أعمالًا رأيت تقييمها المتوقع.", "Appears after you rate titles that showed a predicted rating.")).foregroundStyle(Theme.muted) }
                ForEach(MediaKind.allCases) { k in
                    if let a = acc[k] {
                        LabeledContent(Theme.kindName(k, plural: true), value: L("متوسط الخطأ \(fmt1(a.mae)) · \(a.count) تقييم", "Mean error \(fmt1(a.mae)) · \(a.count) ratings"))
                    }
                }
            }
            Section {
                Toggle(L("إيقاف التعلم مؤقتًا", "Pause learning"), isOn: Binding(get: { model.intelligence.paused }, set: { v in model.perform { lib in lib.intelligence.paused = v; try lib.saveIntelligence() } }))
                Button(L("إعادة ضبط التعلم", "Reset learning"), role: .destructive) { confirmReset = true }
            } footer: { Text(L("إعادة الضبط تمسح ما تعلّمه المحرك فقط (الملاحظات، الأسئلة، الذاكرة). مكتبتك وتقييماتك وسجلك لا تُمس.", "Reset clears only what the engine learned (feedback, answers, memory). Your library, ratings and history are untouched.")) }
            Section(L("ذاكرة التفضيلات (\(mem.count))", "Preference memory (\(mem.count))")) {
                ForEach(mem) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Features.label(p.id, arabic: Lang.isArabic)).font(Theme.font(14, .semibold))
                            Spacer()
                            StrengthBar(value: p.strength).frame(width: 80)
                        }
                        Text(L("أدلة \(p.evidence) · ثقة \(Int(p.confidence * 100))% · منذ \(dateText(p.firstDetected, style: .short)) · آخر تحديث \(dateText(p.lastUpdated, style: .short))",
                               "\(p.evidence) items · \(Int(p.confidence * 100))% conf. · since \(dateText(p.firstDetected, style: .short)) · updated \(dateText(p.lastUpdated, style: .short))")).font(Theme.font(11)).foregroundStyle(Theme.muted)
                        Text(L("المصدر: ", "Source: ") + p.source + " · " + confirmation(p.confirmation)).font(Theme.font(11)).foregroundStyle(Theme.faint)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(L("حذف", "Delete"), role: .destructive) { model.perform { lib in lib.intelligence.memory[p.id] = nil; try lib.saveIntelligence() } }
                        Button(L("خطأ", "Wrong")) { set(p.id, .rejected) }.tint(Theme.wine)
                    }
                    .swipeActions(edge: .leading) { Button(L("صحيح", "Right")) { set(p.id, .confirmed) }.tint(Theme.ok) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog(L("مسح ما تعلّمه المحرك؟", "Clear what the engine learned?"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(L("إعادة ضبط التعلم", "Reset learning"), role: .destructive) { model.perform(L("أُعيد ضبط التعلم", "Learning reset")) { try $0.resetIntelligence() } }
        }
    }
    private func confirmation(_ c: PreferenceMemory.Confirmation) -> String {
        switch c { case .unconfirmed: return L("غير مؤكد", "unconfirmed"); case .confirmed: return L("أكدته", "confirmed by you"); case .rejected: return L("رفضته", "rejected by you") }
    }
    private func set(_ id: String, _ c: PreferenceMemory.Confirmation) {
        model.perform { lib in lib.intelligence.memory[id]?.confirmation = c
            // A rejected preference is fed back as "less like" evidence so recommendations follow the correction.
            if c == .rejected { lib.intelligence.feedback.append(RecFeedback(key: "memory:" + id, action: (lib.intelligence.memory[id]?.strength ?? 0) > 0 ? .lessLike : .moreLike, features: [id])) }
            try lib.saveIntelligence() }
    }
}

/// Personal AI analyst: answers from the local library. Facts and inferences are shown separately.
struct AnalystView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var thread: [(q: String, a: AnalystAnswer)] = []
    private var examples: [String] {
        [L("أعلى 10 ألعاب تقييمًا", "My ten highest-rated games"), L("ما المسلسلات التي تركتها؟", "Which shows have I abandoned?"),
         L("ما الألعاب الأقدم في قائمة الانتظار؟", "Which games have been in my backlog longest?"), L("ما الأنواع التي أقيّمها أعلى؟", "What genres do I rate highest?"),
         L("أفلام تشبه ألعابي المفضلة", "Which movies resemble my favorite games?"), L("هل تغيّر ذوقي خلال السنة؟", "Has my taste changed over the past year?"),
         L("ماذا أشاهد الليلة؟", "What should I watch tonight?"), L("أي مسلسل غير مكتمل أكمل؟", "Which unfinished series should I continue?")]
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("يجيب من بيانات مكتبتك المحلية فقط، ولا يرسل شيئًا للإنترنت. الحقائق محسوبة من سجلاتك، والاستنتاجات مُعلَّمة كاستنتاجات.",
                           "Answers from your local library only; nothing is sent online. Facts are counted from your records; inferences are labelled."))
                        .font(Theme.font(12)).foregroundStyle(Theme.muted)
                    if thread.isEmpty {
                        FlowRow(items: examples) { e in Button { ask(e) } label: { Chip(text: e) }.buttonStyle(.plain) }
                    }
                    ForEach(thread.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(thread[i].q).font(Theme.font(14, .semibold)).padding(10).background(Theme.burgundy.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            AnswerCard(answer: thread[i].a)
                        }
                    }
                }
                .padding(16)
            }
            HStack {
                TextField(L("اسأل عن مكتبتك…", "Ask about your library…"), text: $question).onSubmit { ask(question) }
                    .padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                Button { ask(question) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)) }.disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12).background(Theme.charcoal)
        }
    }
    private func ask(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let a = Analyst.answer(t, items: model.items, events: model.events, profile: model.profile, state: model.intelligence, candidates: model.candidates)
        thread.append((t, a)); question = ""
    }
}

struct AnswerCard: View {
    @Environment(AppModel.self) private var model
    let answer: AnalystAnswer
    var body: some View {
        Card {
            let facts = Lang.isArabic ? answer.factsAr : answer.factsEn
            let inf = Lang.isArabic ? answer.inferencesAr : answer.inferencesEn
            if !facts.isEmpty {
                Label(L("حقائق من سجلاتك", "Facts from your records"), systemImage: "checkmark.seal").font(Theme.font(11, .bold)).foregroundStyle(Theme.ok)
                ForEach(facts, id: \.self) { Text($0).font(Theme.font(13)) }
            }
            if !inf.isEmpty {
                Label(L("استنتاجات (تقديرية)", "Inferences (estimates)"), systemImage: "sparkles").font(Theme.font(11, .bold)).foregroundStyle(Theme.gold)
                ForEach(inf, id: \.self) { Text($0).font(Theme.font(13)).foregroundStyle(.white.opacity(0.85)) }
            }
            let refs = answer.items.prefix(8).compactMap { model.item($0) }
            if !refs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(refs) { it in NavigationLink(value: Route.item(it.id)) { Chip(text: it.displayTitle) }.buttonStyle(.plain) } }
                }
            }
        }
    }
}
