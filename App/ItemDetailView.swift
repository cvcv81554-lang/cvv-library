import SwiftUI
import CVVCore

struct ItemDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let itemID: String
    @State private var showReview = false
    @State private var showNotes = false
    @State private var showCriteria = false
    @State private var showLists = false
    @State private var showMeta = false
    @State private var showLog = false
    @State private var showMore = false
    @State private var confirmDelete = false
    @State private var refreshing = false

    var body: some View {
        if let it = model.item(itemID) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.s5) {
                    DetailHeader(item: it)
                    yourSection(it)
                    trackingSection(it)
                    listsSection(it)
                    aboutSection(it)
                }
                .padding(.bottom, Theme.s6)
            }
            .screenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { Task { refreshing = true; await model.refreshMetadata(it.id); refreshing = false } } label: { Label(L("تحديث البيانات", "Refresh metadata"), systemImage: "arrow.clockwise") }
                        Button { showMeta = true } label: { Label(L("تصحيح البيانات / التطابق", "Fix metadata / match"), systemImage: "square.and.pencil") }
                        Button { showCriteria = true } label: { Label(L("تقييم مفصّل (اختياري)", "Detailed rating (optional)"), systemImage: "slider.horizontal.3") }
                        Button { model.perform { try $0.mutate(it.id) { $0.user.hidden.toggle() } } } label: {
                            Label(it.user.hidden ? L("إظهار", "Unhide") : L("إخفاء", "Hide"), systemImage: it.user.hidden ? "eye" : "eye.slash")
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label(L("حذف", "Delete"), systemImage: "trash") }
                    } label: { Image(systemName: refreshing ? "hourglass" : "ellipsis.circle") }
                    .accessibilityLabel(L("خيارات", "Options"))
                }
            }
            .sheet(isPresented: $showReview) { TextEditorSheet(title: L("مراجعتي", "My review"), placeholder: L("رأيك في العمل (اختياري)", "What you thought (optional)"), text: it.user.review) { t in model.perform { try $0.mutate(it.id) { $0.user.review = t } } } }
            .sheet(isPresented: $showNotes) { NotesEditor(item: it) }
            .sheet(isPresented: $showCriteria) { CriteriaEditor(item: it) }
            .sheet(isPresented: $showLists) { AddToListSheet(item: it) }
            .sheet(isPresented: $showMeta) { MetadataEditor(item: it) }
            .sheet(isPresented: $showLog) { LogEventSheet(item: it, kind: it.kind == .game ? .play : .watch) }
            .confirmationDialog(L("حذف «\(it.displayTitle)» وكل سجله نهائيًا؟", "Delete “\(it.displayTitle)” and all its history permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("حذف", "Delete"), role: .destructive) { model.perform(L("حُذف", "Deleted")) { try $0.delete([it.id]) }; dismiss() }
            }
        } else {
            EmptyStateView(icon: "questionmark.folder", title: L("العنصر غير موجود", "Item not found"), message: "")
        }
    }

    // MARK: Your rating, favorite, status, review, notes — five separate things.
    private func yourSection(_ it: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: Theme.s4) {
            HStack(alignment: .center) {
                StarRatingInput(stars: Binding(get: { it.user.stars }, set: { _ in }), size: 30) { new in
                    model.perform(new == nil ? L("أُزيل التقييم", "Rating removed") : nil) { try $0.rate(it.id, overall: new.map { $0 * 2 }, criteria: it.user.criteria) }
                }
                Spacer()
                Button { model.perform { try $0.mutate(it.id) { $0.user.favorite.toggle() } } } label: {
                    Image(systemName: it.user.favorite ? "heart.fill" : "heart").font(.system(size: 24)).foregroundStyle(it.user.favorite ? Theme.heart : Theme.muted)
                }
                .accessibilityLabel(it.user.favorite ? L("إزالة من المفضلة", "Remove favorite") : L("أضف للمفضلة", "Add to favorites"))
            }
            Text(it.user.stars.map { L("تقييمك \(starsText($0)) من 5 — اضغط نفس النجمة لإزالته", "You rated \(starsText($0))/5 — tap the same star to clear") } ?? L("اضغط النجوم للتقييم (أنصاف النجوم مدعومة)", "Tap the stars to rate (half stars supported)"))
                .font(Theme.caption).foregroundStyle(Theme.muted)

            HStack(spacing: Theme.s2) {
                Menu {
                    ForEach(TrackStatus.options(for: it.kind), id: \.self) { s in
                        Button { model.perform { try $0.setStatus(it.id, s) } } label: { if it.user.status == s { Label(s.label, systemImage: "checkmark") } else { Text(s.label) } }
                    }
                    if it.user.status != nil { Button(L("بدون حالة", "No status"), role: .destructive) { model.perform { try $0.setStatus(it.id, nil) } } }
                } label: { Pill(text: it.user.status?.label ?? L("الحالة", "Status"), selected: it.user.status != nil, icon: it.user.status?.icon ?? "bookmark") }
                Button { showLog = true } label: { Pill(text: it.kind == .game ? L("سجّل جلسة", "Log session") : L("سجّل مشاهدة", "Log a viewing"), icon: "plus") }.buttonStyle(.plain)
                    .opacity(it.kind == .tv ? 0 : 1).disabled(it.kind == .tv)
            }

            Button { showReview = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("مراجعتي", "My review")).font(Theme.font(12, .semibold)).foregroundStyle(Theme.muted)
                    Text(it.user.review.isEmpty ? L("اكتب مراجعة (اختياري)", "Write a review (optional)") : it.user.review)
                        .font(Theme.body).foregroundStyle(it.user.review.isEmpty ? Theme.faint : Theme.text).lineLimit(6).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button { showNotes = true } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("ملاحظات خاصة", "Private notes")).font(Theme.font(12, .semibold)).foregroundStyle(Theme.muted)
                    Text(it.user.notes.isEmpty ? L("أضف ملاحظة قصيرة (اختياري)", "Add a short note (optional)") : it.user.notes)
                        .font(Theme.body).foregroundStyle(it.user.notes.isEmpty ? Theme.faint : Theme.text).lineLimit(4).multilineTextAlignment(.leading)
                    if !it.user.tags.isEmpty { Text(it.user.tags.map { "#" + $0 }.joined(separator: " ")).font(Theme.caption).foregroundStyle(Theme.accent) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if !it.user.criteria.isEmpty {
                let crit = model.schema.criteria(it.kind)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("تقييم مفصّل", "Detailed rating")).font(Theme.font(12, .semibold)).foregroundStyle(Theme.muted)
                    ForEach(crit) { c in
                        if let v = it.user.criteria[c.id] {
                            HStack { Text(Lang.isArabic ? c.nameAr : c.name).font(Theme.font(13)); Spacer(); StarsView(stars: v / 2, size: 10) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.s4)
    }

    @ViewBuilder private func trackingSection(_ it: MediaItem) -> some View {
        let ev = model.events(for: it.id)
        VStack(alignment: .leading, spacing: Theme.s2) {
            switch it.kind {
            case .movie:
                let views = MovieTracker.viewings(ev).reversed()
                SectionHeader(title: L("مشاهداتي", "My viewings") + (views.isEmpty ? "" : " (\(views.count))"))
                if views.isEmpty { Text(L("لا مشاهدات مؤرخة — لا نضيف تواريخ من عندنا.", "No dated viewings — dates are never invented.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4) }
                ForEach(Array(views)) { e in EventRow(event: e).padding(.horizontal, Theme.s4) }
            case .tv:
                let pg = TVTracker.progress(it.meta, events: ev)
                SectionHeader(title: L("الحلقات", "Episodes"))
                NavigationLink { ScrollView { TVTrackingSection(item: it).padding(.vertical) }.screenBackground().navigationTitle(it.displayTitle) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(pg.total > 0 ? L("\(pg.watched.count) من \(pg.total) حلقة", "\(pg.watched.count) of \(pg.total) episodes") : L("لا توجد قائمة حلقات بعد", "No episode list yet"))
                                .font(Theme.font(14, .medium))
                            Spacer()
                            if let n = pg.next { Text(L("التالي م\(n.season) ح\(n.number)", "Next S\(n.season)E\(n.number)")).font(Theme.caption).foregroundStyle(Theme.accent) }
                            Image(systemName: "chevron.forward").font(.system(size: 12)).foregroundStyle(Theme.faint)
                        }
                        if pg.total > 0 { ProgressBar(value: pg.percent / 100) }
                    }
                    .cardStyle()
                }
                .buttonStyle(.plain).padding(.horizontal, Theme.s4)
                if it.user.status == .completed && pg.watched.isEmpty {
                    Text(L("مكتمل حسب قائمتك؛ لم تُسجَّل حلقات بعينها.", "Completed per your list; no individual episodes were logged.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4)
                }
            case .game:
                SectionHeader(title: L("اللعب", "Play"))
                NavigationLink { ScrollView { GameTrackingSection(item: it).padding(.vertical) }.screenBackground().navigationTitle(it.displayTitle) } label: {
                    HStack {
                        Text(L("وقت اللعب: ", "Playtime: ") + hoursText(GameTracker.totalMinutes(it, events: ev))).font(Theme.font(14, .medium))
                        if let p = it.user.game?.completionPercent { Text("· \(Int(p))%").font(Theme.font(14)).foregroundStyle(Theme.muted) }
                        Spacer(); Image(systemName: "chevron.forward").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    }
                    .cardStyle()
                }
                .buttonStyle(.plain).padding(.horizontal, Theme.s4)
            }
        }
    }

    private func listsSection(_ it: MediaItem) -> some View {
        let inLists = model.lists.filter { $0.itemIDs.contains(it.id) }
        return VStack(alignment: .leading, spacing: Theme.s2) {
            SectionHeader(title: L("القوائم", "Lists"), action: L("أضف", "Add")) { showLists = true }
            if inLists.isEmpty { Text(L("ليس في أي قائمة.", "Not in any list.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4) }
            else {
                FlowRow(items: inLists.map(\.id)) { id in
                    if let l = model.lists.first(where: { $0.id == id }) { NavigationLink(value: Route.list(id)) { Pill(text: l.name, icon: "list.bullet") }.buttonStyle(.plain) }
                }
                .padding(.horizontal, Theme.s4)
            }
        }
    }

    private func aboutSection(_ it: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            SectionHeader(title: L("عن العمل", "About"))
            VStack(alignment: .leading, spacing: Theme.s2) {
                if !it.meta.overview.isEmpty {
                    Text(it.meta.overview).font(Theme.body).foregroundStyle(Theme.text.opacity(0.85)).lineLimit(showMore ? nil : 4)
                    Button(showMore ? L("أقل", "Less") : L("المزيد", "More")) { showMore.toggle() }.font(Theme.font(13, .medium))
                } else {
                    Text(L("لا يوجد ملخص. أضف مفتاح مصدر من الإعدادات ثم «تحديث البيانات».", "No overview yet. Add a source key in Settings, then “Refresh metadata”.")).font(Theme.caption).foregroundStyle(Theme.faint)
                }
                if let input = it.user.importTitle, input != it.meta.title, input != it.meta.localizedTitle {
                    Text(L("كما كتبته في قائمتك: «\(input)»", "As written in your list: “\(input)”")).font(Theme.caption).foregroundStyle(Theme.muted)
                }
                if showMore { SourcesFooter(meta: it.meta) }
            }
            .padding(.horizontal, Theme.s4)
        }
    }
}

struct DetailHeader: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        let people = item.meta.people(.director) + item.meta.people(.creator) + item.meta.people(.developer)
        VStack(alignment: .leading, spacing: Theme.s3) {
            HStack(alignment: .top, spacing: Theme.s4) {
                PosterView(url: item.poster, kind: item.kind, title: item.displayTitle).frame(width: 110, height: 165)
                VStack(alignment: .leading, spacing: 6) {
                    Text(Theme.kindName(item.kind)).font(Theme.font(11, .semibold)).foregroundStyle(Theme.accent)
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.title).lineLimit(4)
                    if !model.privateMode {
                        if let o = item.meta.originalTitle, o != item.displayTitle { Text(o).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(2) }
                        else if item.displayTitle != item.meta.title { Text(item.meta.title).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(2) }
                    }
                    Text([item.year.map(String.init), item.meta.genres.prefix(2).joined(separator: "، ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.caption).foregroundStyle(Theme.muted)
                    if let p = people.first { NavigationLink(value: Route.person(p)) { Text(p).font(Theme.caption).foregroundStyle(Theme.text.opacity(0.8)) }.buttonStyle(.plain) }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Theme.s4).padding(.top, Theme.s2)
    }
}

/// Source attribution and provenance (required by TMDB/RAWG/TVmaze terms).
struct SourcesFooter: View {
    let meta: Metadata
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(meta.sources, id: \.self) { s in
                Text("\(name(s.source)) #\(s.id) · \(dateText(s.fetchedAt, style: .short))").font(Theme.font(11)).foregroundStyle(Theme.faint)
            }
            if meta.sources.contains(where: { $0.source == "tmdb" }) { Text(TMDB.attribution).font(Theme.font(10)).foregroundStyle(Theme.faint) }
            if meta.sources.contains(where: { $0.source == "tvmaze" }) { Text(TVmaze.attribution).font(Theme.font(10)).foregroundStyle(Theme.faint) }
            if meta.sources.contains(where: { $0.source == "rawg" }) { Link(RAWG.attribution, destination: URL(string: "https://rawg.io")!).font(Theme.font(10)) }
            if meta.sources.contains(where: { $0.source == "igdb" }) { Text("Game data from IGDB.com").font(Theme.font(10)).foregroundStyle(Theme.faint) }
            if meta.sources.contains(where: { $0.source == "wikidata" }) { Text(Wikidata.attribution).font(Theme.font(10)).foregroundStyle(Theme.faint) }
            if meta.sources.isEmpty { Text(L("غير مرتبط بمصدر بعد.", "Not linked to a source yet.")).font(Theme.font(11)).foregroundStyle(Theme.faint) }
        }
    }
    private func name(_ s: String) -> String { ["tmdb": "TMDB", "tvmaze": "TVmaze", "igdb": "IGDB", "rawg": "RAWG", "wikidata": "Wikidata"][s] ?? s }
}

/// Everything in the library connected to one person or company.
struct PersonView: View {
    @Environment(AppModel.self) private var model
    let name: String
    var body: some View {
        let items = model.items.filter { $0.meta.credits.contains { $0.name == name } }
        let stars = items.compactMap(\.user.stars)
        List {
            Section {
                LabeledContent(L("في مكتبتك", "In your library"), value: "\(items.count)")
                if !stars.isEmpty { LabeledContent(L("متوسط تقييمك", "Your average"), value: "★ " + starsText((stars.reduce(0, +) / Double(stars.count) * 2).rounded() / 2)) }
            }
            ForEach(items) { LibraryRow(item: $0) }
        }
        .plainList()
        .navigationTitle(name)
    }
}
