import SwiftUI
import CVVCore

/// Unified search across your collection: titles (any language, aliases, your typed title), people,
/// lists, reviews and notes. Natural-language phrases become filter chips you can remove.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var removed = Set<String>()
    @State private var scope: Scope = .all
    @State private var showAdd = false

    enum Scope: String, CaseIterable { case all, movie, tv, game, lists, reviews
        var label: String {
            switch self {
            case .all: return L("الكل", "All")
            case .movie: return L("أفلام", "Movies")
            case .tv: return L("مسلسلات", "Shows")
            case .game: return L("ألعاب", "Games")
            case .lists: return L("القوائم", "Lists")
            case .reviews: return L("المراجعات والملاحظات", "Reviews & notes")
            }
        }
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let parsed = NLQuery.parse(q, arabic: Lang.isArabic)
        let chips = parsed.chips.filter { !removed.contains($0.id) }
        let useNL = chips.contains { $0.kind != .text }
        let results = q.count < 2 ? [] : itemResults(q, chips: chips, useNL: useNL)
        let lists = q.count < 2 ? [] : model.lists.filter { TextNorm.normalize($0.name + " " + $0.details).contains(TextNorm.normalize(q)) }
        let notes = q.count < 2 ? [] : model.items.filter { TextNorm.normalize($0.user.review + " " + $0.user.notes).contains(TextNorm.normalize(q)) }
        let people = q.count < 2 ? [] : SearchIndex.people(model.items, q)

        List {
            Section {
                Picker("", selection: $scope) { ForEach(Scope.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.menu)
                if useNL {
                    FlowRow(items: chips) { c in
                        Button { removed.insert(c.id) } label: { Pill(text: c.label + "  ✕", selected: true) }.buttonStyle(.plain)
                    }
                    Text(L("فهمت البحث كالتالي (اضغط لإزالة)", "Understood as (tap to remove)")).font(Theme.caption).foregroundStyle(Theme.muted)
                }
            }
            if q.count < 2 {
                Section {
                    Text(L("جرّب: «أفلام شاهدتها قبل 2015» أو «مسلسلات تقييمها فوق 4» أو اسم ممثل أو كلمة من ملاحظاتك.",
                           "Try: “movies before 2015”, “shows rated above 8”, an actor's name, or a word from your notes."))
                        .font(Theme.font(13)).foregroundStyle(Theme.muted)
                }
            }
            if [.all, .movie, .tv, .game].contains(scope) && !results.isEmpty {
                Section(L("في مكتبتك (\(results.count))", "In your library (\(results.count))")) { ForEach(results.prefix(150)) { LibraryRow(item: $0) } }
            }
            if scope == .all && !people.isEmpty {
                Section(L("أشخاص وشركات", "People & companies")) {
                    ForEach(Array(people.prefix(8).indices), id: \.self) { i in
                        NavigationLink(value: Route.person(people[i].name)) { HStack { Text(people[i].name); Spacer(); Text("\(people[i].count)").foregroundStyle(Theme.muted) } }
                    }
                }
            }
            if (scope == .all || scope == .lists) && !lists.isEmpty {
                Section(L("القوائم", "Lists")) { ForEach(lists) { l in NavigationLink(value: Route.list(l.id)) { Text(l.name) } } }
            }
            if (scope == .all || scope == .reviews) && !notes.isEmpty {
                Section(L("في مراجعاتك وملاحظاتك", "In your reviews & notes")) {
                    ForEach(notes.prefix(50)) { it in
                        NavigationLink(value: Route.item(it.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.displayTitle).font(Theme.font(14, .semibold))
                                Text(snippet(it.user.review.isEmpty ? it.user.notes : it.user.review, q)).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(2)
                            }
                        }
                    }
                }
            }
            if q.count >= 2 && results.isEmpty && lists.isEmpty && notes.isEmpty && people.isEmpty {
                Section {
                    Text(L("لا نتائج في مكتبتك.", "Nothing in your library.")).foregroundStyle(Theme.muted)
                    Button { showAdd = true } label: { Label(L("أضف «\(q)» إلى مكتبتك", "Add “\(q)” to your library"), systemImage: "plus") }
                }
            }
        }
        .plainList()
        .navigationTitle(L("بحث", "Search"))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("عنوان، شخص، نوع، ملاحظة…", "Title, person, genre, note…"))
        .onChange(of: query) { _, _ in removed.removeAll() }
        .sheet(isPresented: $showAdd) { QuickAddView(initialQuery: query) }
    }

    private func itemResults(_ q: String, chips: [QueryChip], useNL: Bool) -> [MediaItem] {
        var f = NLQuery.filter(from: chips)
        if [.movie, .tv, .game].contains(scope) { f.kinds = [MediaKind(rawValue: scope.rawValue)!] }
        if useNL { return f.apply(model.items) }
        var out = SearchIndex.search(model.items, q)
        // Also match the title exactly as it was typed in an imported list.
        let n = TextNorm.normalize(q)
        for it in model.items where !out.contains(where: { $0.id == it.id }) && TextNorm.normalize(it.user.importTitle ?? "").contains(n) { out.append(it) }
        if !f.kinds.isEmpty { out = out.filter { f.kinds.contains($0.kind) } }
        return out
    }

    private func snippet(_ text: String, _ q: String) -> String {
        guard let r = text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(text.prefix(120)) }
        let start = text.index(r.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(r.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + String(text[start..<end]) + (end < text.endIndex ? "…" : "")
    }
}

struct SourceHitRow: View {
    @Environment(AppModel.self) private var model
    let hit: SourceHit
    @State private var busy = false
    @State private var addedID: String?
    var body: some View {
        let existing = model.items.first { MetadataMerge.matches(hit, $0) }
        HStack(spacing: 12) {
            PosterView(url: hit.poster, kind: hit.kind, title: hit.title, corner: 6).frame(width: 44, height: 66)
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.title).font(Theme.font(14, .semibold)).lineLimit(2)
                Text([hit.year.map(String.init) ?? "", Theme.kindName(hit.kind), hit.source.uppercased()].filter { !$0.isEmpty }.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            if let id = existing?.id ?? addedID {
                NavigationLink(value: Route.item(id)) { Text(L("في مكتبتك", "In library")).font(Theme.caption).foregroundStyle(Theme.ok) }.fixedSize()
            } else if busy { ProgressView() } else {
                Menu {
                    ForEach(TrackStatus.options(for: hit.kind), id: \.self) { s in Button(s.label) { add(s) } }
                    Button(L("بدون حالة", "No status")) { add(nil) }
                } label: { Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(Theme.accent) }
                .accessibilityLabel(L("أضف", "Add"))
            }
        }
    }
    private func add(_ s: TrackStatus?) { Task { busy = true; addedID = await model.add(hit, status: s); busy = false } }
}

/// Add something to the library: search official sources, or create it by hand (works offline).
struct QuickAddView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var initialQuery = ""
    @State private var kind: MediaKind = .movie
    @State private var query = ""
    @State private var hits: [SourceHit] = []
    @State private var errors: [String: String] = [:]
    @State private var busy = false
    @State private var manual = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("", selection: $kind) { ForEach(MediaKind.allCases) { Text(Theme.kindName($0)).tag($0) } }.pickerStyle(.segmented)
                    HStack {
                        TextField(L("اسم الفيلم أو المسلسل أو اللعبة", "Movie, show or game title"), text: $query).onSubmit { Task { await search() } }.submitLabel(.search)
                        if busy { ProgressView() } else { Button { Task { await search() } } label: { Image(systemName: "magnifyingglass") }.disabled(query.count < 2) }
                    }
                }
                ForEach(errors.sorted { $0.key < $1.key }, id: \.key) { e in Text("\(e.key): \(e.value)").font(Theme.caption).foregroundStyle(Theme.warn) }
                if !hits.isEmpty { Section(L("النتائج", "Results")) { ForEach(hits) { SourceHitRow(hit: $0) } } }
                Section {
                    Button { manual = true } label: { Label(L("أضف يدويًا (بدون إنترنت)", "Add manually (offline)"), systemImage: "square.and.pencil") }
                } footer: { Text(L("البحث في المصادر يحتاج مفاتيحها من الإعدادات. TVmaze للمسلسلات بلا مفتاح.", "Searching sources needs their keys in Settings. TVmaze (TV) needs no key.")) }
            }
            .plainList()
            .navigationTitle(L("إضافة", "Add")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .sheet(isPresented: $manual) { ManualItemForm(kind: kind, title: query) }
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .onAppear { if query.isEmpty { query = initialQuery } }
        }
    }
    private func search() async {
        busy = true; defer { busy = false }
        let r = await model.hub.search(query, kind: kind)
        hits = r.hits; errors = r.errors
        if r.hits.isEmpty && r.errors.isEmpty { errors = ["—": L("لا نتائج. جرّب الإضافة اليدوية أو أضف مفاتيح المصادر.", "No results. Add it manually or set up source keys.")] }
    }
}

struct ManualItemForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var kind: MediaKind
    @State var title: String
    @State private var year = ""
    @State private var genres = ""
    @State private var seasons = 1
    @State private var episodesPerSeason = 10
    @State private var status: TrackStatus?

    var body: some View {
        NavigationStack {
            Form {
                Picker(L("الفئة", "Category"), selection: $kind) { ForEach(MediaKind.allCases) { Text(Theme.kindName($0)).tag($0) } }
                TextField(L("العنوان", "Title"), text: $title)
                TextField(L("سنة الإصدار", "Release year"), text: $year).keyboardType(.numberPad)
                TextField(L("الأنواع (افصل بفاصلة)", "Genres (comma separated)"), text: $genres)
                if kind == .tv {
                    Stepper(L("المواسم: \(seasons)", "Seasons: \(seasons)"), value: $seasons, in: 1...60)
                    Stepper(L("حلقات لكل موسم: \(episodesPerSeason)", "Episodes per season: \(episodesPerSeason)"), value: $episodesPerSeason, in: 1...200)
                }
                Picker(L("الحالة", "Status"), selection: $status) {
                    Text("—").tag(TrackStatus?.none)
                    ForEach(TrackStatus.options(for: kind), id: \.self) { Text($0.label).tag(TrackStatus?.some($0)) }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("إضافة يدوية", "Manual item")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("أضف", "Add")) { save() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .onChange(of: kind) { _, _ in status = nil }
        }
    }
    private func save() {
        var m = Metadata(title: title.trimmingCharacters(in: .whitespaces))
        if let y = Int(year) { m.releaseDate = String(y) }
        m.genres = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if kind == .tv { m.seasons = (1...seasons).map { s in SeasonMeta(number: s, episodes: (1...episodesPerSeason).map { EpisodeMeta(season: s, number: $0) }) } }
        m.userEdited = ["title", "releaseDate", "genres"]
        let it = MediaItem(kind: kind, meta: m)
        let st = status
        model.perform(L("أُضيف", "Added")) { _ = try $0.add(it, status: st) }
        dismiss()
    }
}
