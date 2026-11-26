import SwiftUI
import CVVCore

/// Global search: library (titles in every language, people, companies, genres, themes, franchises, lists)
/// + natural language turned into removable filter chips + online sources.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var removed = Set<String>()
    @State private var online: [SourceHit] = []
    @State private var errors: [String: String] = [:]
    @State private var searching = false

    var body: some View {
        let parsed = NLQuery.parse(query, arabic: Lang.isArabic)
        let chips = parsed.chips.filter { !removed.contains($0.id) }
        let useNL = chips.contains { $0.kind != .text }
        let filter: LibraryFilter = { var f = NLQuery.filter(from: chips); f.sort = .rating; return f }()
        let results: [MediaItem] = query.trimmingCharacters(in: .whitespaces).count < 2 ? [] : (useNL ? filter.apply(model.items) : SearchIndex.search(model.items, query))
        let similarBase = parsed.similarTo.flatMap { s in SearchIndex.search(model.items, s, limit: 1).first }
        let people = SearchIndex.people(model.items, query)
        let lists = model.lists.filter { TextNorm.normalize($0.name).contains(TextNorm.normalize(query)) && query.count >= 2 }

        NavigationStack {
            List {
                if !chips.isEmpty && useNL {
                    Section(L("فهمت البحث كالتالي (اضغط لإزالة)", "Understood as (tap to remove)")) {
                        FlowRow(items: chips) { c in
                            Button { removed.insert(c.id) } label: { Chip(text: c.label + " ✕", selected: true) }.buttonStyle(.plain)
                        }
                    }
                }
                if let base = similarBase {
                    Section(L("مشابه لـ «\(base.displayTitle)»", "Similar to “\(base.displayTitle)”")) {
                        let simArr = similar(to: base, kinds: filter.kinds)
                        if simArr.isEmpty { Text(L("لا أعمال مشابهة بما يكفي في مكتبتك أو الاكتشافات.", "Nothing similar enough in your library or discoveries.")).foregroundStyle(Theme.muted) }
                        ForEach(simArr.indices, id: \.self) { i in
                            HStack { LibraryRow(item: simArr[i].0); Text("\(Int(simArr[i].1 * 100))%").font(Theme.font(11)).foregroundStyle(Theme.muted) }
                        }
                    }
                } else if parsed.similarTo != nil {
                    Section { Text(L("لم أجد «\(parsed.similarTo!)» في مكتبتك — أضفه أولًا لأقارن به.", "“\(parsed.similarTo!)” isn't in your library — add it first to compare.")).foregroundStyle(Theme.muted) }
                }
                if !results.isEmpty {
                    Section(L("في مكتبتك (\(results.count))", "In your library (\(results.count))")) { ForEach(results.prefix(100)) { LibraryRow(item: $0) } }
                }
                if !people.isEmpty {
                    Section(L("أشخاص وشركات", "People & companies")) {
                        ForEach(Array(people.prefix(10).indices), id: \.self) { i in
                            NavigationLink(value: Route.person(people[i].name)) { HStack { Text(people[i].name); Spacer(); Text("\(people[i].count)").foregroundStyle(Theme.muted) } }
                        }
                    }
                }
                if !lists.isEmpty {
                    Section(L("القوائم", "Lists")) { ForEach(lists) { l in NavigationLink(value: Route.list(l.id)) { Text(l.name) } } }
                }
                Section(L("المصادر على الإنترنت", "Online sources")) {
                    Button { Task { await searchOnline(parsed) } } label: {
                        HStack { Label(L("ابحث في المصادر عن «\(query)»", "Search sources for “\(query)”"), systemImage: "globe"); if searching { Spacer(); ProgressView() } }
                    }
                    .disabled(query.count < 2 || searching)
                    ForEach(errors.sorted { $0.key < $1.key }, id: \.key) { e in Text("\(e.key): \(e.value)").font(Theme.font(12)).foregroundStyle(Theme.warn) }
                    ForEach(online) { h in SourceHitRow(hit: h) }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("مثال: أفلام نفسية مظلمة قبل 2015", "e.g. dark psychological movies before 2015"))
            .onChange(of: query) { _, _ in removed.removeAll(); online = []; errors = [:] }
            .navigationTitle(L("بحث", "Search")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .item(let id): ItemDetailView(itemID: id)
                case .list(let id): ListDetailView(listID: id)
                case .person(let n): PersonView(name: n)
                case .backlog: BacklogView()
                case .duplicates: DuplicatesView()
                }
            }
        }
    }

    /// Library items and discovery candidates most similar to `base` (feature overlap), best first.
    private func similar(to base: MediaItem, kinds: Set<MediaKind>) -> [(MediaItem, Double)] {
        let f: [String: Double] = Features.of(base)
        var out: [(MediaItem, Double)] = []
        for it in model.items + model.candidates where it.id != base.id {
            if !kinds.isEmpty && !kinds.contains(it.kind) { continue }
            let s: Double = Predictor.similarity(f, Features.of(it))
            if s > 0.1 { out.append((it, s)) }
        }
        out.sort { $0.1 > $1.1 }
        return Array(out.prefix(15))
    }

    private func searchOnline(_ parsed: ParsedQuery) async {
        searching = true; defer { searching = false }
        let kind = parsed.filter.kinds.count == 1 ? parsed.filter.kinds.first : nil
        let text = parsed.chips.first { $0.kind == .text }?.value ?? query
        let r = await model.hub.search(text, kind: kind)
        online = r.hits; errors = r.errors
        if r.hits.isEmpty && r.errors.isEmpty { errors = ["—": L("لا نتائج. تأكد من إعداد المفاتيح في الإعدادات.", "No results. Check your source keys in Settings.")] }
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
            PosterView(url: hit.poster, kind: hit.kind, corner: 6).frame(width: 46, height: 69)
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.title).font(Theme.font(14, .semibold)).lineLimit(2)
                Text([hit.year.map(String.init) ?? "", Theme.kindName(hit.kind), hit.source.uppercased()].filter { !$0.isEmpty }.joined(separator: " · ")).font(Theme.font(11)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if let id = existing?.id ?? addedID {
                NavigationLink(value: Route.item(id)) { Text(L("في مكتبتك", "In library")).font(Theme.font(11)).foregroundStyle(Theme.ok) }.fixedSize()
            } else if busy { ProgressView() } else {
                Menu {
                    ForEach(TrackStatus.options(for: hit.kind), id: \.self) { s in Button(s.label) { add(s) } }
                    Button(L("بدون حالة", "No status")) { add(nil) }
                } label: { Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(Theme.gold) }
                .accessibilityLabel(L("أضف", "Add"))
            }
        }
    }
    private func add(_ s: TrackStatus?) { Task { busy = true; addedID = await model.add(hit, status: s); busy = false } }
}

/// Quick Add: search sources, or create an item by hand (works offline).
struct QuickAddView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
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
                    Picker("", selection: $kind) { ForEach(MediaKind.allCases) { Label(Theme.kindName($0), systemImage: Theme.kindIcon($0)).tag($0) } }.pickerStyle(.segmented)
                    HStack {
                        TextField(L("اسم الفيلم أو المسلسل أو اللعبة", "Movie, show or game title"), text: $query).onSubmit { Task { await search() } }.submitLabel(.search)
                        if busy { ProgressView() } else { Button { Task { await search() } } label: { Image(systemName: "magnifyingglass") }.disabled(query.count < 2) }
                    }
                }
                ForEach(errors.sorted { $0.key < $1.key }, id: \.key) { e in Text("\(e.key): \(e.value)").font(Theme.font(12)).foregroundStyle(Theme.warn) }
                if !hits.isEmpty { Section(L("النتائج", "Results")) { ForEach(hits) { SourceHitRow(hit: $0) } } }
                Section {
                    Button { manual = true } label: { Label(L("أضف يدويًا (بدون إنترنت)", "Add manually (offline)"), systemImage: "square.and.pencil") }
                } footer: { Text(L("للبحث في المصادر أضف مفاتيحها في الإعدادات › المصادر. TVmaze للمسلسلات لا يحتاج مفتاحًا.", "To search sources, add their keys in Settings › Sources. TVmaze (TV) needs no key.")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("إضافة سريعة", "Quick Add")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .sheet(isPresented: $manual) { ManualItemForm(kind: kind, title: query) }
            .navigationDestination(for: Route.self) { r in if case .item(let id) = r { ItemDetailView(itemID: id) } }
        }
    }
    private func search() async {
        busy = true; defer { busy = false }
        let r = await model.hub.search(query, kind: kind)
        hits = r.hits; errors = r.errors
        if r.hits.isEmpty && r.errors.isEmpty { errors = ["—": L("لا نتائج. جرّب الإضافة اليدوية أو أضف مفاتيح المصادر.", "No results. Try adding manually or set up source keys.")] }
    }
}

struct ManualItemForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var kind: MediaKind
    @State var title: String
    @State private var year = ""
    @State private var runtime = ""
    @State private var genres = ""
    @State private var creators = ""
    @State private var platform = ""
    @State private var seasons = 1
    @State private var episodesPerSeason = 10
    @State private var status: TrackStatus?

    var body: some View {
        NavigationStack {
            Form {
                Picker(L("الفئة", "Category"), selection: $kind) { ForEach(MediaKind.allCases) { Text(Theme.kindName($0)).tag($0) } }
                TextField(L("العنوان", "Title"), text: $title)
                TextField(L("سنة الإصدار", "Release year"), text: $year).keyboardType(.numberPad)
                TextField(kind == .game ? L("مدة القصة بالساعات", "Main story hours") : L("المدة بالدقائق", "Runtime (minutes)"), text: $runtime).keyboardType(.numberPad)
                TextField(L("الأنواع (افصل بفاصلة)", "Genres (comma separated)"), text: $genres)
                TextField(kind == .game ? L("المطوّر", "Developer") : kind == .tv ? L("صانع العمل", "Creator") : L("المخرج", "Director"), text: $creators)
                if kind == .game { TextField(L("المنصة", "Platform"), text: $platform) }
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
        if let y = Int(year) { m.releaseDate = "\(y)-01-01" }
        if kind == .game { m.timeToBeatHours = Double(runtime) } else { m.runtime = Int(runtime) }
        m.genres = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let role: CreditRole = kind == .game ? .developer : kind == .tv ? .creator : .director
        m.credits = creators.split(separator: ",").map { Credit(name: $0.trimmingCharacters(in: .whitespaces), role: role) }.filter { !$0.name.isEmpty }
        if kind == .game, !platform.isEmpty { m.platforms = [platform] }
        if kind == .tv { m.seasons = (1...seasons).map { s in SeasonMeta(number: s, episodes: (1...episodesPerSeason).map { EpisodeMeta(season: s, number: $0) }) } }
        m.userEdited = ["title", "releaseDate", "runtime", "genres", "credits"]
        var it = MediaItem(kind: kind, meta: m)
        if kind == .game, !platform.isEmpty { var g = GameProgress(); g.platform = platform; it.user.game = g }
        let st = status
        model.perform(L("أُضيف", "Added")) { _ = try $0.add(it, status: st) }
        dismiss()
    }
}
