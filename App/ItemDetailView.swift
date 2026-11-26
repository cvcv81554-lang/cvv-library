import SwiftUI
import CVVCore

struct ItemDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let itemID: String
    @State private var tab = 0
    @State private var showRate = false
    @State private var showPersonal = false
    @State private var showLists = false
    @State private var showMeta = false
    @State private var confirmDelete = false
    @State private var refreshing = false

    var body: some View {
        if let it = model.item(itemID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    DetailHeader(item: it)
                    actionRow(it)
                    PredictionStrip(item: it)
                    Picker("", selection: $tab) {
                        Text(L("نظرة عامة", "Overview")).tag(0)
                        Text(L("التتبع", "Tracking")).tag(1)
                        Text(L("شخصي", "Personal")).tag(2)
                    }
                    .pickerStyle(.segmented).padding(.horizontal, 16)
                    switch tab {
                    case 0: OverviewSection(item: it)
                    case 1:
                        switch it.kind {
                        case .movie: MovieTrackingSection(item: it)
                        case .tv: TVTrackingSection(item: it)
                        case .game: GameTrackingSection(item: it)
                        }
                    default: PersonalSection(item: it, edit: { showPersonal = true }, rate: { showRate = true })
                    }
                }
                .padding(.bottom, 30)
            }
            .screenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { Task { refreshing = true; await model.refreshMetadata(it.id); refreshing = false } } label: { Label(L("تحديث البيانات من المصدر", "Refresh metadata"), systemImage: "arrow.clockwise") }
                            .disabled(it.meta.sources.isEmpty)
                        Button { showMeta = true } label: { Label(L("تعديل البيانات / التطابق", "Edit metadata / match"), systemImage: "square.and.pencil") }
                        Button { model.perform { try $0.mutate(it.id) { $0.user.hidden.toggle() } } } label: {
                            Label(it.user.hidden ? L("إظهار", "Unhide") : L("إخفاء", "Hide"), systemImage: it.user.hidden ? "eye" : "eye.slash")
                        }
                        Button { model.perform(L("لن يُستخدم في التعلم", "Excluded from learning")) { lib in
                            if lib.intelligence.excludedItems.contains(it.id) { lib.intelligence.excludedItems.removeAll { $0 == it.id } } else { lib.intelligence.excludedItems.append(it.id) }
                            try lib.saveIntelligence()
                        } } label: { Label(model.intelligence.excludedItems.contains(it.id) ? L("استخدمه في التعلم", "Use for learning") : L("لا تتعلم منه", "Don't learn from this"), systemImage: "brain") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label(L("حذف", "Delete"), systemImage: "trash") }
                    } label: { Image(systemName: refreshing ? "hourglass" : "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showRate) { RatingEditor(item: it) }
            .sheet(isPresented: $showPersonal) { PersonalEditor(item: it) }
            .sheet(isPresented: $showLists) { AddToListSheet(item: it) }
            .sheet(isPresented: $showMeta) { MetadataEditor(item: it) }
            .confirmationDialog(L("حذف «\(it.displayTitle)» وكل سجله نهائيًا؟", "Delete “\(it.displayTitle)” and all its history permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("حذف", "Delete"), role: .destructive) { model.perform(L("حُذف", "Deleted")) { try $0.delete([it.id]) }; dismiss() }
            }
        } else {
            EmptyStateView(icon: "questionmark.folder", title: L("العنصر غير موجود", "Item not found"), message: "")
        }
    }

    private func actionRow(_ it: MediaItem) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(TrackStatus.options(for: it.kind), id: \.self) { s in
                        Button { model.perform { try $0.setStatus(it.id, s) } } label: { if it.user.status == s { Label(s.label, systemImage: "checkmark") } else { Text(s.label) } }
                    }
                    Button(L("بدون حالة", "No status")) { model.perform { try $0.setStatus(it.id, nil) } }
                } label: { Chip(text: it.user.status?.label ?? L("أضف حالة", "Set status"), selected: it.user.status != nil, icon: "flag") }
                Button { showRate = true } label: { Chip(text: it.user.rating.map { fmt1($0) } ?? L("قيّم", "Rate"), selected: it.user.rating != nil, icon: "star") }.buttonStyle(.plain)
                Button { model.perform { try $0.mutate(it.id) { $0.user.favorite.toggle() } } } label: { Chip(text: L("مفضلة", "Favorite"), selected: it.user.favorite, icon: it.user.favorite ? "heart.fill" : "heart") }.buttonStyle(.plain)
                Button { showLists = true } label: { Chip(text: L("قائمة", "List"), icon: "text.badge.plus") }.buttonStyle(.plain)
                if it.kind == .movie {
                    Button { model.perform(L("سُجّلت المشاهدة", "Viewing logged")) { try $0.logViewing(it.id, date: Date()) } } label: { Chip(text: L("شاهدته اليوم", "Watched today"), icon: "eye") }.buttonStyle(.plain)
                }
                if it.kind == .tv, let n = TVTracker.progress(it.meta, events: model.events(for: it.id)).next {
                    Button { model.perform(L("سُجّلت الحلقة", "Episode logged")) { try $0.setEpisode(it.id, n, watched: true) } } label: { Chip(text: L("شاهدت م\(n.season) ح\(n.number)", "Watched S\(n.season)E\(n.number)"), icon: "checkmark.circle") }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct DetailHeader: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PosterView(url: item.meta.backdrop ?? item.poster, kind: item.kind, corner: 0)
                .frame(height: 220).frame(maxWidth: .infinity).clipped()
                .overlay(LinearGradient(colors: [.clear, Theme.bg.opacity(0.7), Theme.bg], startPoint: .top, endPoint: .bottom))
            HStack(alignment: .bottom, spacing: 14) {
                PosterView(url: item.poster, kind: item.kind).frame(width: 100, height: 150)
                    .shadow(color: .black.opacity(0.6), radius: 10, y: 4)
                VStack(alignment: .leading, spacing: 4) {
                    Label(Theme.kindName(item.kind), systemImage: Theme.kindIcon(item.kind)).font(Theme.font(11, .medium)).foregroundStyle(Theme.gold)
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(22, .bold)).lineLimit(3)
                    if let o = item.meta.originalTitle, o != item.displayTitle, !model.privateMode { Text(o).font(Theme.font(13)).foregroundStyle(Theme.muted).lineLimit(1) }
                    else if item.displayTitle != item.meta.title, !model.privateMode { Text(item.meta.title).font(Theme.font(13)).foregroundStyle(Theme.muted).lineLimit(1) }
                    Text(item.subtitle).font(Theme.font(12)).foregroundStyle(Theme.muted)
                    if let r = item.user.rating { HStack(spacing: 6) { RatingStars(value: r); Text(fmt1(r)).font(Theme.font(13, .bold)).foregroundStyle(Theme.gold) } }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Predicted rating for unrated items — always shown apart from (and never stored as) a real rating.
struct PredictionStrip: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var expanded = false
    var body: some View {
        if item.user.rating == nil, model.profile.itemCount >= 3 {
            let w = Insights.why(item, profile: model.profile)
            let p = w.prediction
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation { expanded.toggle() } } label: {
                    HStack {
                        Image(systemName: "sparkles").foregroundStyle(Theme.gold)
                        Text(L("تقييمك المتوقع", "Your predicted rating")).font(Theme.font(14, .semibold))
                        Spacer()
                        ScoreBadge(value: p.value, predicted: true)
                        Text(L("ثقة \(Int(p.confidence * 100))%", "\(Int(p.confidence * 100))% conf.")).font(Theme.font(11)).foregroundStyle(Theme.muted)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                }
                .buttonStyle(.plain)
                if expanded {
                    if !p.reasons.isEmpty {
                        Text(L("لماذا قد يعجبك", "Why you may like it")).font(Theme.font(12, .bold)).foregroundStyle(Theme.ok)
                        ForEach(p.reasons, id: \.feature) { r in
                            Text("• " + Features.label(r.feature, arabic: Lang.isArabic) + L(" (\(r.evidence) دليل)", " (\(r.evidence) items)")).font(Theme.font(12))
                        }
                    }
                    if !p.mismatches.isEmpty {
                        Text(L("ما قد لا يناسبك", "Possible mismatches")).font(Theme.font(12, .bold)).foregroundStyle(Theme.wine)
                        ForEach(p.mismatches, id: \.feature) { r in Text("• " + Features.label(r.feature, arabic: Lang.isArabic)).font(Theme.font(12)) }
                    }
                    let refs = p.similar.compactMap { s in model.item(s.id).map { "\($0.displayTitle) (\(fmt1(s.rating)))" } }
                    if !refs.isEmpty { Text(L("يشبه: ", "Similar to: ") + refs.joined(separator: "، ")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                    Text(L("تقدير من مكتبتك فقط، وليس تقييمًا فعليًا.", "An estimate from your library only — not a real rating.")).font(Theme.font(11)).foregroundStyle(Theme.faint)
                }
            }
            .cardStyle().padding(.horizontal, 16)
            .onAppear { if let lib = model.library { Predictor.log(p, for: item, state: &lib.intelligence); try? lib.saveIntelligence() } }
        }
    }
}

struct OverviewSection: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        let m = item.meta
        VStack(alignment: .leading, spacing: 14) {
            if !m.overview.isEmpty { Text(m.overview).font(Theme.font(14)).foregroundStyle(.white.opacity(0.88)).padding(.horizontal, 16) }
            if !(m.genres + m.themes).isEmpty {
                FlowRow(items: m.genres + m.themes.filter { !m.genres.contains($0) }) { Chip(text: $0) }.padding(.horizontal, 16)
            }
            peopleBlock(L("الإخراج", "Director"), m.people(.director))
            peopleBlock(L("الكتابة", "Writers"), m.people(.writer))
            peopleBlock(L("الإنشاء", "Creators"), m.people(.creator))
            peopleBlock(L("التطوير", "Developers"), m.people(.developer))
            peopleBlock(L("النشر", "Publishers"), m.people(.publisher))
            peopleBlock(L("الشبكة", "Networks"), m.people(.network))
            if !m.people(.cast).isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: L("طاقم التمثيل", "Cast"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(m.credits.filter { $0.role == .cast }.prefix(20), id: \.self) { c in
                                NavigationLink(value: Route.person(c.name)) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.name).font(Theme.font(12, .semibold)).lineLimit(1)
                                        if let ch = c.character, !ch.isEmpty { Text(ch).font(Theme.font(11)).foregroundStyle(Theme.muted).lineLimit(1) }
                                    }
                                    .frame(width: 120, alignment: .leading).padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            Card {
                facts(L("الإصدار", "Release"), m.releaseDate)
                if item.kind == .tv { facts(L("آخر عرض", "Last aired"), m.endDate); facts(L("الحالة", "Status"), m.airStatus) }
                facts(L("المدة", "Runtime"), m.runtime.map { L("\($0) دقيقة", "\($0) min") })
                facts(L("مدة القصة الرئيسية", "Main story"), m.timeToBeatHours.map { L("\(fmt1($0)) ساعة", "\(fmt1($0)) h") })
                facts(L("السلسلة", "Franchise"), m.franchise)
                facts(L("المجموعة", "Collection"), m.collection)
                facts(L("المنصات", "Platforms"), m.platforms.isEmpty ? nil : m.platforms.joined(separator: "، "))
                facts(L("أنماط اللعب", "Game modes"), m.gameModes.isEmpty ? nil : m.gameModes.joined(separator: "، "))
                facts(L("الدول", "Countries"), m.countries.isEmpty ? nil : m.countries.joined(separator: "، "))
                facts(L("اللغات", "Languages"), m.languages.isEmpty ? nil : m.languages.joined(separator: "، "))
                facts(L("التصنيف العمري", "Age rating"), m.ageRating)
                facts(L("تقييم المصدر", "Source score"), m.externalScore.map { fmt1($0) + "/10" + (m.externalVotes.map { " (\($0))" } ?? "") })
                if let t = m.trailer, let u = URL(string: t) { Link(destination: u) { Label(L("الإعلان الرسمي", "Official trailer"), systemImage: "play.rectangle.fill") }.font(Theme.font(14, .semibold)) }
                if let w = m.website, let u = URL(string: w) { Link(destination: u) { Label(L("الموقع الرسمي", "Official website"), systemImage: "safari") }.font(Theme.font(14)) }
            }
            .padding(.horizontal, 16)
            if !m.relatedTitles.isEmpty { peopleBlock(L("أعمال ذات صلة", "Related"), m.relatedTitles, link: false) }
            SourcesFooter(meta: m).padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func peopleBlock(_ title: String, _ names: [String], link: Bool = true) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Theme.font(12, .bold)).foregroundStyle(Theme.muted)
                FlowRow(items: Array(names.prefix(12))) { n in
                    if link { NavigationLink(value: Route.person(n)) { Chip(text: n) }.buttonStyle(.plain) } else { Chip(text: n) }
                }
            }
            .padding(.horizontal, 16)
        }
    }
    @ViewBuilder private func facts(_ k: String, _ v: String?) -> some View {
        if let v, !v.isEmpty {
            HStack(alignment: .top) { Text(k).font(Theme.font(13)).foregroundStyle(Theme.muted); Spacer(); Text(v).font(Theme.font(13, .medium)).multilineTextAlignment(.trailing) }
        }
    }
}

/// Source attribution and provenance (required by TMDB/RAWG/TVmaze terms; also shows when data was fetched).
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
            if meta.sources.isEmpty { Text(L("أُضيف يدويًا", "Added manually")).font(Theme.font(11)).foregroundStyle(Theme.faint) }
            if !meta.userEdited.isEmpty { Text(L("حقول عدّلتها يدويًا (لا يغيّرها التحديث): ", "Fields you edited (refresh keeps them): ") + meta.userEdited.joined(separator: ", ")).font(Theme.font(10)).foregroundStyle(Theme.faint) }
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
        let rated = items.compactMap(\.user.rating)
        List {
            Section {
                LabeledContent(L("في مكتبتك", "In your library"), value: "\(items.count)")
                if !rated.isEmpty { LabeledContent(L("متوسط تقييمك", "Your average"), value: fmt1(rated.reduce(0, +) / Double(rated.count))) }
                Button {
                    model.perform(L("حُفظ", "Saved")) { lib in for it in items { try lib.mutate(it.id) { if !$0.user.favoritePeople.contains(name) { $0.user.favoritePeople.append(name) } } } }
                } label: { Label(L("أضف إلى أشخاصي المفضلين", "Mark as a favorite person"), systemImage: "person.crop.circle.badge.checkmark") }
            }
            ForEach(items) { LibraryRow(item: $0) }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(name)
    }
}
