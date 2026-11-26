import SwiftUI
import CVVCore

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: MediaKind?
    @State private var loading = false
    @State private var randomPick: Recommendation?

    var body: some View {
        var knobs = SimKnobs()
        knobs.exploration = model.exploration
        knobs.kinds = kind.map { [$0] } ?? []
        knobs.mood = model.mood
        let pool = model.candidates + model.items.filter { $0.user.status?.isPlanned == true || $0.isDone }
        let recs = Recommender.recommend(candidates: pool, library: model.items, profile: model.profile, state: model.intelligence, knobs: knobs, events: model.events, limit: 150)
        let portfolio = Recommender.portfolio(recs)
        let now = Date()
        let upcoming = model.discovery.filter { h in (h.year ?? 0) >= Day.cal.component(.year, from: now) && (kind == nil || h.kind == kind) }.prefix(15)
        let forgotten = model.items.filter { $0.user.status?.isPlanned == true && now.timeIntervalSince($0.user.addedAt) > 180 * 86400 && (kind == nil || $0.kind == kind) }
            .sorted { $0.user.addedAt < $1.user.addedAt }.prefix(15)

        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                kindBar
                controls
                if model.discovery.isEmpty {
                    Card {
                        Label(L("لا توجد مرشحات من المصادر بعد", "No source candidates yet"), systemImage: "antenna.radiowaves.left.and.right").font(Theme.font(15, .bold))
                        Text(L("اضغط «تحديث الاكتشافات» لجلب توصيات ورائج وقادم من المصادر المفعّلة. يتطلب ذلك مفتاح TMDB للأفلام والمسلسلات وبيانات IGDB للألعاب (من الإعدادات). يُرسل للمصدر معرّف العمل فقط، لا بيانات مكتبتك.",
                               "Tap “Refresh discoveries” to fetch recommendations, trending and upcoming titles from enabled sources. Needs a TMDB key (movies/TV) and IGDB credentials (games) in Settings. Only title IDs are sent — never your library data."))
                            .font(Theme.font(13)).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 16)
                }
                if recs.isEmpty && !model.discovery.isEmpty {
                    EmptyStateView(icon: "sparkles", title: L("قيّم بعض الأعمال أولًا", "Rate a few titles first"), message: L("التوصيات تعتمد على تقييماتك وما أكملته.", "Recommendations learn from your ratings and completions."))
                }
                ForEach(portfolio.indices, id: \.self) { i in
                    let slot = portfolio[i].0
                    Shelf(title: Lang.isArabic ? slot.labelAr : slot.labelEn, icon: icon(slot)) {
                        ForEach(portfolio[i].1) { DiscoverCard(rec: $0) }
                    }
                }
                section(L("أفلام مقترحة", "Recommended Movies"), recs.filter { $0.item.kind == .movie && !$0.item.isDone })
                section(L("مسلسلات مقترحة", "Recommended TV Shows"), recs.filter { $0.item.kind == .tv && !$0.item.isDone })
                section(L("ألعاب مقترحة", "Recommended Games"), recs.filter { $0.item.kind == .game && !$0.item.isDone })
                section(L("مشابه لمفضلاتي", "Similar to My Favorites"), recs.filter { $0.prediction.similar.contains { s in model.item(s.id)?.user.favorite == true } })
                section(L("بناءً على أعلى تقييماتي", "Based on My Highest Ratings"), recs.filter { $0.prediction.similar.contains { $0.rating >= 9 } })
                section(L("عالية التقييم ولم أشاهدها", "Highly Rated but Unseen"), recs.filter { ($0.item.meta.externalScore ?? 0) >= 8 && !$0.item.isDone })
                section(L("رائج في أنواعي المفضلة", "Popular in My Favorite Genres"), recs.filter { ($0.item.meta.popularity ?? 0) > 50 && !$0.prediction.reasons.isEmpty })
                section(L("خارج منطقة راحتي", "Outside My Comfort Zone"), recs.filter { $0.slots.contains(.newTerritory) })
                section(L("إصدارات جديدة", "New Releases"), recs.filter { ($0.item.year ?? 0) >= Day.cal.component(.year, from: now) - 1 })
                if !upcoming.isEmpty {
                    Shelf(title: L("إصدارات قادمة", "Upcoming Releases"), icon: "calendar.badge.clock") { ForEach(Array(upcoming)) { h in HitCard(hit: h) } }
                }
                if !forgotten.isEmpty {
                    Shelf(title: L("منسية في قائمة الانتظار", "Forgotten Backlog Items"), icon: "hourglass") { ForEach(Array(forgotten)) { PosterCard(item: $0, caption: L("منذ \(Int(now.timeIntervalSince($0.user.addedAt) / 86400)) يومًا", "\(Int(now.timeIntervalSince($0.user.addedAt) / 86400)) days")) } }
                }
                section(L("عودة إلى مفضلة قديمة", "Revisit Recommendations"), recs.filter { $0.slots.contains(.revisit) })
            }
            .padding(.vertical, 12)
        }
        .screenBackground()
        .refreshable { await model.refreshDiscovery() }
        .sheet(item: $randomPick) { r in NavigationStack { RecommendationDetail(rec: r) } }
        .overlay { if loading { ProgressView().controlSize(.large).padding(30).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
    }

    private var kindBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { kind = nil } label: { Chip(text: L("الكل", "All"), selected: kind == nil) }.buttonStyle(.plain)
                ForEach(MediaKind.allCases) { k in Button { kind = k } label: { Chip(text: Theme.kindName(k, plural: true), selected: kind == k, icon: Theme.kindIcon(k)) }.buttonStyle(.plain) }
            }
            .padding(.horizontal, 16)
        }
    }

    private var controls: some View {
        @Bindable var m = model
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { Task { loading = true; await model.refreshDiscovery(); loading = false } } label: { Label(L("تحديث الاكتشافات", "Refresh discoveries"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.borderedProminent)
                Button { random() } label: { Label(L("عشوائي", "Random"), systemImage: "dice") }.buttonStyle(.bordered)
            }
            HStack {
                Text(L("مألوف", "Familiar")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                Slider(value: $m.exploration, in: 0...1)
                Text(L("استكشاف", "Explore")).font(Theme.font(12)).foregroundStyle(Theme.muted)
            }
            if let d = model.library?.discoveryCacheDate { Text(L("آخر تحديث: \(dateText(d, style: .short))", "Last refreshed: \(dateText(d, style: .short))")).font(Theme.font(11)).foregroundStyle(Theme.faint) }
        }
        .padding(.horizontal, 16)
    }

    private func random() {
        var k = SimKnobs(); k.exploration = 0.9; k.kinds = kind.map { [$0] } ?? []
        let recs = Recommender.recommend(candidates: model.candidates + model.items.filter { $0.user.status?.isPlanned == true }, library: model.items, profile: model.profile, state: model.intelligence, knobs: k, limit: 40)
        randomPick = recs.randomElement()
    }

    @ViewBuilder private func section(_ title: String, _ recs: [Recommendation]) -> some View {
        if !recs.isEmpty { Shelf(title: title) { ForEach(recs.prefix(15)) { DiscoverCard(rec: $0) } } }
    }
    private func icon(_ s: PortfolioSlot) -> String {
        switch s {
        case .safe: return "checkmark.shield"; case .highConfidence: return "target"; case .newTerritory: return "map"; case .unexpected: return "wand.and.stars"
        case .hiddenGem: return "diamond"; case .revisit: return "arrow.counterclockwise"; case .short: return "timer"; case .long: return "hourglass"; case .crossMedia: return "arrow.triangle.swap"
        }
    }
}

/// A recommendation card with its explanation and feedback actions.
struct DiscoverCard: View {
    @Environment(AppModel.self) private var model
    let rec: Recommendation
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                PosterView(url: rec.item.poster, kind: rec.item.kind).frame(width: 120, height: 180)
                    .overlay(alignment: .topLeading) { ScoreBadge(value: rec.prediction.value, predicted: true).padding(5) }
                    .overlay(alignment: .bottomTrailing) { Image(systemName: Theme.kindIcon(rec.item.kind)).font(.system(size: 10)).padding(5).background(.black.opacity(0.6), in: Circle()).padding(4) }
                Text(model.privateMode ? "••••" : rec.item.displayTitle).font(Theme.font(13, .semibold)).lineLimit(2).frame(width: 120, alignment: .leading)
                Text(Lang.isArabic ? rec.explanationAr : rec.explanationEn).font(Theme.font(10)).foregroundStyle(Theme.muted).lineLimit(3).frame(width: 120, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .contextMenu { RecActions(rec: rec) }
        .sheet(isPresented: $open) { NavigationStack { RecommendationDetail(rec: rec) } }
    }
}

struct RecActions: View {
    @Environment(AppModel.self) private var model
    let rec: Recommendation
    var body: some View {
        let it = rec.item
        let inLibrary = !it.id.hasPrefix("cand-")
        if !inLibrary {
            Button { Task { await addCandidate(it, status: TrackStatus.options(for: it.kind).first(where: \.isPlanned)) } } label: { Label(L("أضف إلى مكتبتي", "Add to Library"), systemImage: "plus") }
        }
        Button { model.perform(L("سنعرض أكثر مثله", "More like this")) { try $0.feedback(it, .moreLike) } } label: { Label(L("المزيد مثله", "More Like This"), systemImage: "hand.thumbsup") }
        Button { model.perform(L("سنعرض أقل مثله", "Less like this")) { try $0.feedback(it, .lessLike) } } label: { Label(L("أقل مثله", "Less Like This"), systemImage: "hand.thumbsdown") }
        Button { model.perform(L("لن يظهر مجددًا", "Won't show again")) { try $0.feedback(it, .notInterested) } } label: { Label(L("غير مهتم", "Not Interested"), systemImage: "nosign") }
        Button { model.perform(L("أُخفي", "Hidden")) { try $0.feedback(it, .hide) } } label: { Label(L("إخفاء", "Hide"), systemImage: "eye.slash") }
    }
    private func addCandidate(_ it: MediaItem, status: TrackStatus?) async {
        guard let pair = it.meta.ids.first else { return }
        _ = await model.add(SourceHit(source: pair.key, sourceID: pair.value, kind: it.kind, title: it.meta.title, year: it.year), status: status)
        model.perform { try $0.feedback(it, .added) }
    }
}

struct RecommendationDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let rec: Recommendation
    @State private var myRating: Double?
    @State private var added = false
    var body: some View {
        let it = rec.item
        List {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    PosterView(url: it.poster, kind: it.kind).frame(width: 90, height: 135)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(it.displayTitle).font(Theme.font(17, .bold))
                        Text(it.subtitle).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        HStack { ScoreBadge(value: rec.prediction.value, predicted: true); Text(L("ثقة \(Int(rec.prediction.confidence * 100))%", "\(Int(rec.prediction.confidence * 100))% confidence")).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                        FlowRow(items: rec.slots.map { Lang.isArabic ? $0.labelAr : $0.labelEn }) { Text($0).font(Theme.font(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.burgundy, in: Capsule()) }
                    }
                }
                if !it.meta.overview.isEmpty { Text(it.meta.overview).font(Theme.font(13)).lineLimit(6) }
            }
            Section(L("لماذا هذه التوصية", "Why this recommendation")) {
                Text(Lang.isArabic ? rec.explanationAr : rec.explanationEn).font(Theme.font(13))
                if let c = rec.crossMedia, let a = model.item(c.anchorID) {
                    Text(L("تطابق عبر الوسائط مع «\(a.displayTitle)» (\(Theme.kindName(a.kind))) في: ", "Cross-media match with “\(a.displayTitle)” (\(Theme.kindName(a.kind))) on: ") +
                         c.shared.map { Lang.isArabic ? (Concepts.labels[$0]?.ar ?? $0) : (Concepts.labels[$0]?.en ?? $0) }.joined(separator: "، ")).font(Theme.font(12)).foregroundStyle(Theme.gold)
                }
            }
            Section(L("قيّم هذه التوصية", "Rate this recommendation")) {
                HalfPointSlider(value: $myRating)
                Button(L("أرسل التقييم (يؤثر على التوصيات القادمة)", "Submit (shapes future recommendations)")) {
                    if let v = myRating { model.perform(L("شكرًا", "Thanks")) { try $0.feedback(it, .rated, value: v) } }
                }.disabled(myRating == nil)
            }
            Section { RecActions(rec: rec) }
            if !it.id.hasPrefix("cand-") { Section { NavigationLink(value: Route.item(it.id)) { Text(L("افتح في المكتبة", "Open in library")) } } }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("توصية", "Recommendation")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        .navigationDestination(for: Route.self) { r in if case .item(let id) = r { ItemDetailView(itemID: id) } }
    }
}

/// A raw source hit (e.g. an upcoming release) with an add button.
struct HitCard: View {
    @Environment(AppModel.self) private var model
    let hit: SourceHit
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterView(url: hit.poster, kind: hit.kind).frame(width: 112, height: 168)
            Text(hit.title).font(Theme.font(13, .semibold)).lineLimit(2).frame(width: 112, alignment: .leading)
            Button { Task { busy = true; _ = await model.add(hit, status: TrackStatus.options(for: hit.kind).first(where: \.isPlanned)); busy = false } } label: {
                if busy { ProgressView() } else { Label(L("أضف", "Add"), systemImage: "plus") }
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
    }
}
