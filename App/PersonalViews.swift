import SwiftUI
import CVVCore

/// 0–10 in half points, with "no rating".
struct HalfPointSlider: View {
    @Binding var value: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let v = value { RatingStars(value: v, size: 16); Text(fmt1(v)).font(Theme.font(18, .bold)).foregroundStyle(Theme.gold) }
                else { Text(L("بدون تقييم", "No rating")).foregroundStyle(Theme.muted) }
                Spacer()
                if value != nil { Button(L("مسح", "Clear")) { value = nil }.font(Theme.font(13)) }
            }
            Slider(value: Binding(get: { value ?? 5 }, set: { value = ($0 * 2).rounded() / 2 }), in: 0...10, step: 0.5)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityValue(value.map { fmt1($0) } ?? L("بدون", "none"))
        }
    }
}

struct PersonalSection: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var edit: () -> Void
    var rate: () -> Void
    var body: some View {
        let u = item.user
        let crit = model.schema.criteria(item.kind)
        VStack(alignment: .leading, spacing: 14) {
            Card {
                HStack {
                    Text(L("تقييمي", "My rating")).font(Theme.font(15, .bold)); Spacer()
                    Button(u.rating == nil ? L("قيّم", "Rate") : L("تعديل", "Edit"), action: rate).font(Theme.font(13, .semibold))
                }
                if let r = u.rating {
                    HStack { RatingStars(value: r, size: 16); Text(fmt1(r)).font(Theme.font(20, .bold)).foregroundStyle(Theme.gold) }
                    if let d = u.ratingDate { Text(dateText(d)).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                }
                ForEach(crit) { c in
                    if let v = u.criteria[c.id] {
                        HStack { Text(Lang.isArabic ? c.nameAr : c.name).font(Theme.font(13)); Spacer(); Text(fmt1(v)).font(Theme.font(13, .semibold)) }
                        ProgressBar(value: v / 10, color: Theme.copper)
                    }
                }
                if let rec = RatingEngine.recalculated(item, schema: model.schema), rec.differs {
                    Text(L("بالأوزان الحالية تصبح المعايير \(fmt1(rec.value)) — تقييمك المحفوظ لم يتغير.", "With today's weights the criteria give \(fmt1(rec.value)) — your saved rating is unchanged."))
                        .font(Theme.font(11)).foregroundStyle(Theme.warn)
                }
                if u.ratingHistory.count > 1 {
                    DisclosureGroup(L("سجل التقييم (\(u.ratingHistory.count))", "Rating history (\(u.ratingHistory.count))")) {
                        ForEach(Array(u.ratingHistory.reversed().enumerated()), id: \.offset) { _, h in
                            HStack { Text(dateText(h.date, style: .short)).font(Theme.font(12)); Spacer(); Text(h.overall.map { fmt1($0) } ?? "—").font(Theme.font(12, .semibold))
                                if let w = h.weighted { Text(L("(معايير \(fmt1(w)))", "(criteria \(fmt1(w)))")).font(Theme.font(11)).foregroundStyle(Theme.muted) } }
                        }
                    }
                    .font(Theme.font(13))
                }
            }
            .padding(.horizontal, 16)

            Card {
                HStack { Text(L("ملاحظاتي", "My notes")).font(Theme.font(15, .bold)); Spacer(); Button(L("تعديل", "Edit"), action: edit).font(Theme.font(13, .semibold)) }
                block(L("المراجعة", "Review"), u.review)
                block(L("ملاحظات خاصة", "Private notes"), u.notes)
                list(L("الوسوم", "Tags"), u.tags.map { "#" + $0 })
                block(L("المزاج", "Mood"), u.mood)
                list(L("شاهدته مع", "Watched with"), u.watchedWith)
                list(L("مشاهد مفضلة", "Favorite scenes"), u.favoriteScenes)
                list(L("شخصيات مفضلة", "Favorite characters"), u.favoriteCharacters)
                list(L("اقتباسات مفضلة", "Favorite quotes"), u.favoriteQuotes.map { "“\($0)”" })
                list(L("أشخاص مفضلون", "Favorite people"), u.favoritePeople)
                if u.review.isEmpty && u.notes.isEmpty && u.tags.isEmpty && u.favoriteScenes.isEmpty && u.favoriteCharacters.isEmpty && u.favoriteQuotes.isEmpty {
                    Text(L("لا ملاحظات بعد.", "No notes yet.")).font(Theme.font(13)).foregroundStyle(Theme.muted)
                }
                Text(L("أُضيف \(dateText(u.addedAt))", "Added \(dateText(u.addedAt))")).font(Theme.font(11)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 16)

            WhyYouLike(item: item).padding(.horizontal, 16)
        }
    }
    @ViewBuilder private func block(_ t: String, _ v: String) -> some View {
        if !v.isEmpty { VStack(alignment: .leading, spacing: 2) { Text(t).font(Theme.font(11, .bold)).foregroundStyle(Theme.muted); Text(v).font(Theme.font(13)) } }
    }
    @ViewBuilder private func list(_ t: String, _ v: [String]) -> some View {
        if !v.isEmpty { VStack(alignment: .leading, spacing: 2) { Text(t).font(Theme.font(11, .bold)).foregroundStyle(Theme.muted); Text(v.joined(separator: "، ")).font(Theme.font(13)) } }
    }
}

/// "Why you like this" for rated/liked items: matching preferences + library evidence + confidence.
struct WhyYouLike: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        if item.user.rating != nil || item.user.favorite, model.profile.itemCount >= 5 {
            let w = Insights.why(item, profile: model.profile)
            Card {
                Label(L("لماذا يعجبك؟", "Why you like this"), systemImage: "sparkles").font(Theme.font(15, .bold)).foregroundStyle(Theme.gold)
                if w.matchingAr.isEmpty {
                    Text(L("لا توجد أدلة كافية في مكتبتك لتفسير ذلك بعد.", "Not enough evidence in your library to explain it yet.")).font(Theme.font(13)).foregroundStyle(Theme.muted)
                } else {
                    Text(L("يتوافق مع: ", "Matches: ") + (Lang.isArabic ? w.matchingAr : w.matchingEn).joined(separator: "، ")).font(Theme.font(13))
                    let refs = w.evidenceItems.compactMap { model.item($0)?.displayTitle }
                    if !refs.isEmpty { Text(L("الأدلة من مكتبتك: ", "Evidence from your library: ") + refs.joined(separator: "، ")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                    Text(L("بدون هذا العمل، كان تقديرنا \(fmt1(w.prediction.value)) (ثقة \(Int(w.prediction.confidence * 100))%).", "Without this title, we'd have estimated \(fmt1(w.prediction.value)) (\(Int(w.prediction.confidence * 100))% confidence)."))
                        .font(Theme.font(11)).foregroundStyle(Theme.faint)
                }
            }
        }
    }
}

struct RatingEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var overall: Double?
    @State private var criteria: [String: Double] = [:]
    @State private var useCriteria = false

    var body: some View {
        let schema = model.schema.criteria(item.kind)
        let weighted = RatingEngine.weighted(criteria, schema: schema)
        NavigationStack {
            Form {
                Section(L("التقييم العام (0–10)", "Overall (0–10)")) {
                    HalfPointSlider(value: $overall)
                    if overall == nil, let w = weighted { Text(L("سيُستخدم متوسط المعايير الموزون: \(fmt1(RatingEngine.snap(w)))", "The weighted criteria score will be used: \(fmt1(RatingEngine.snap(w)))")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                }
                Section {
                    Toggle(L("قيّم بالمعايير", "Rate by criteria"), isOn: $useCriteria)
                    if useCriteria {
                        ForEach(schema) { c in
                            VStack(alignment: .leading) {
                                Text((Lang.isArabic ? c.nameAr : c.name) + (c.weight != 1 ? " ×\(fmt1(c.weight))" : "")).font(Theme.font(13, .semibold))
                                HalfPointSlider(value: Binding(get: { criteria[c.id] }, set: { criteria[c.id] = $0 }))
                            }
                        }
                        if let w = weighted { LabeledContent(L("الموزون", "Weighted"), value: fmt1(w)) }
                    }
                } footer: { Text(L("الأوزان والمعايير قابلة للتعديل من الإعدادات. التقييمات القديمة لا تُعاد كتابتها عند تغيير الأوزان.", "Criteria and weights are editable in Settings. Past ratings are never rewritten when weights change.")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(item.displayTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    let c = useCriteria ? criteria.compactMapValues { $0 } : [:]
                    let o = overall
                    model.perform(L("حُفظ التقييم", "Rating saved")) { try $0.rate(item.id, overall: o, criteria: c) }
                    dismiss()
                } }
            }
            .onAppear { overall = item.user.rating; criteria = item.user.criteria; useCriteria = !item.user.criteria.isEmpty }
        }
    }
}

struct PersonalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var u = UserData()
    @State private var tags = ""
    @State private var with = ""
    @State private var scenes = ""
    @State private var characters = ""
    @State private var quotes = ""
    @State private var people = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(L("المراجعة", "Review")) { TextField(L("رأيك في العمل", "Your review"), text: $u.review, axis: .vertical).lineLimit(3...10) }
                Section(L("ملاحظات خاصة", "Private notes")) { TextField(L("لا تظهر إلا لك", "Only for you"), text: $u.notes, axis: .vertical).lineLimit(2...8) }
                Section(L("التفاصيل", "Details")) {
                    TextField(L("وسوم (افصل بفاصلة)", "Tags (comma separated)"), text: $tags)
                    TextField(L("المزاج", "Mood"), text: $u.mood)
                    if item.kind != .game { TextField(L("شاهدته مع", "Watched with"), text: $with) }
                }
                Section(L("المفضلات (سطر لكل عنصر)", "Favorites (one per line)")) {
                    TextField(L("مشاهد مفضلة", "Favorite scenes"), text: $scenes, axis: .vertical)
                    TextField(L("شخصيات مفضلة", "Favorite characters"), text: $characters, axis: .vertical)
                    TextField(L("اقتباسات مفضلة", "Favorite quotes"), text: $quotes, axis: .vertical)
                    TextField(L("ممثلون / صنّاع مفضلون", "Favorite actors / creators"), text: $people, axis: .vertical)
                }
                if item.kind != .game {
                    Section(L("الاهتمام", "Interest")) {
                        Picker("", selection: Binding(get: { u.interest ?? 0 }, set: { u.interest = $0 == 0 ? nil : $0 })) {
                            Text("—").tag(0); ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(item.displayTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() } }
            }
            .onAppear {
                u = item.user
                tags = u.tags.joined(separator: ", "); with = u.watchedWith.joined(separator: ", ")
                scenes = u.favoriteScenes.joined(separator: "\n"); characters = u.favoriteCharacters.joined(separator: "\n")
                quotes = u.favoriteQuotes.joined(separator: "\n"); people = u.favoritePeople.joined(separator: "\n")
            }
        }
    }
    private func split(_ s: String, _ sep: Character) -> [String] { s.split(separator: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private func save() {
        var x = u
        x.tags = split(tags, ","); x.watchedWith = split(with, ",")
        x.favoriteScenes = split(scenes, "\n"); x.favoriteCharacters = split(characters, "\n"); x.favoriteQuotes = split(quotes, "\n"); x.favoritePeople = split(people, "\n")
        model.perform(L("حُفظ", "Saved")) { try $0.mutate(item.id) { $0.user.review = x.review; $0.user.notes = x.notes; $0.user.tags = x.tags; $0.user.mood = x.mood
            $0.user.watchedWith = x.watchedWith; $0.user.favoriteScenes = x.favoriteScenes; $0.user.favoriteCharacters = x.favoriteCharacters
            $0.user.favoriteQuotes = x.favoriteQuotes; $0.user.favoritePeople = x.favoritePeople; $0.user.interest = x.interest } }
        dismiss()
    }
}

/// Manual metadata correction + inspecting/correcting the source match.
struct MetadataEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var m = Metadata(title: "")
    @State private var genres = ""
    @State private var platforms = ""
    @State private var query = ""
    @State private var hits: [SourceHit] = []
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section(L("البيانات", "Metadata")) {
                    TextField(L("العنوان", "Title"), text: $m.title)
                    TextField(L("العنوان العربي", "Arabic title"), text: Binding(get: { m.localizedTitle ?? "" }, set: { m.localizedTitle = $0.isEmpty ? nil : $0 }))
                    TextField(L("تاريخ الإصدار (YYYY-MM-DD)", "Release date (YYYY-MM-DD)"), text: Binding(get: { m.releaseDate ?? "" }, set: { m.releaseDate = $0.isEmpty ? nil : $0 }))
                    TextField(L("المدة بالدقائق", "Runtime (minutes)"), text: Binding(get: { m.runtime.map(String.init) ?? "" }, set: { m.runtime = Int($0) })).keyboardType(.numberPad)
                    TextField(L("الأنواع (افصل بفاصلة)", "Genres (comma separated)"), text: $genres)
                    if item.kind == .game { TextField(L("المنصات", "Platforms"), text: $platforms) }
                    TextField(L("الملخص", "Overview"), text: $m.overview, axis: .vertical).lineLimit(3...8)
                    TextField(L("رابط صورة الملصق (https)", "Poster URL (https)"), text: Binding(get: { m.poster ?? "" }, set: { m.poster = $0.isEmpty ? nil : $0 }))
                }
                Section(L("المعرّفات والمصادر", "IDs & sources")) {
                    ForEach(m.ids.sorted { $0.key < $1.key }, id: \.key) { pair in LabeledContent(pair.key, value: pair.value) }
                    if m.ids.isEmpty { Text(L("لا يوجد ربط بمصدر.", "Not linked to a source.")).foregroundStyle(Theme.muted) }
                }
                Section {
                    HStack { TextField(L("ابحث لإعادة الربط", "Search to re-match"), text: $query).onSubmit { Task { await search() } }; if busy { ProgressView() } }
                    ForEach(hits) { h in
                        Button { Task { await rematch(h) } } label: {
                            VStack(alignment: .leading) { Text("\(h.title) (\(h.year.map(String.init) ?? "?"))").font(Theme.font(14, .semibold)); Text(h.source.uppercased()).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                        }
                    }
                } header: { Text(L("تصحيح التطابق", "Correct the match")) } footer: { Text(L("إعادة الربط تستبدل البيانات العامة فقط؛ تقييماتك وسجلك وقوائمك تبقى كما هي.", "Re-matching replaces metadata only; your ratings, history and lists stay.")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تعديل البيانات", "Edit metadata")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() } }
            }
            .onAppear { m = item.meta; genres = m.genres.joined(separator: ", "); platforms = m.platforms.joined(separator: ", "); query = item.meta.title }
        }
    }

    private func save() {
        var x = m
        x.genres = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if item.kind == .game { x.platforms = platforms.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        // Remember which fields the user changed so refreshes keep them.
        var edited = Set(x.userEdited)
        let o = item.meta
        if x.title != o.title { edited.insert("title") }
        if x.localizedTitle != o.localizedTitle { edited.insert("localizedTitle") }
        if x.overview != o.overview { edited.insert("overview") }
        if x.poster != o.poster { edited.insert("poster") }
        if x.releaseDate != o.releaseDate { edited.insert("releaseDate") }
        if x.runtime != o.runtime { edited.insert("runtime") }
        if x.genres != o.genres { edited.insert("genres") }
        if x.platforms != o.platforms { edited.insert("platforms") }
        x.userEdited = edited.sorted()
        model.perform(L("حُفظ", "Saved")) { try $0.mutate(item.id) { $0.meta = x } }
        dismiss()
    }
    private func search() async {
        busy = true; hits = await model.hub.search(query, kind: item.kind).hits; busy = false
    }
    private func rematch(_ h: SourceHit) async {
        busy = true; defer { busy = false }
        do {
            let fresh = try await model.hub.details(h)
            var meta = fresh
            meta.userEdited = []
            model.perform(L("أُعيد الربط", "Re-matched")) { try $0.mutate(item.id) { $0.meta = meta } }
            dismiss()
        } catch { model.toast = error.localizedDescription }
    }
}
