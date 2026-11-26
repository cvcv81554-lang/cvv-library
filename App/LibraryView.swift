import SwiftUI
import CVVCore

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = LibraryFilter()
    @State private var kindSel: MediaKind?
    @State private var query = ""
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var showFilters = false
    @State private var showBatch = false
    @State private var showNewList = false
    @State private var confirmDelete = false
    @State private var section = 0   // 0 items, 1 lists

    var body: some View {
        var f = filter
        f.kinds = kindSel.map { [$0] } ?? []
        f.text = query
        let playMins = Dictionary(grouping: model.events.filter { $0.kind == .play }, by: \.itemID).mapValues { $0.reduce(0) { $0 + ($1.minutes ?? 0) } }
        let shown = f.apply(model.items, playMinutes: playMins)

        return VStack(spacing: 0) {
            Picker("", selection: $section) {
                Text(L("العناصر", "Items")).tag(0)
                Text(L("القوائم", "Lists")).tag(1)
            }
            .pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 8)

            if section == 0 {
                header(count: shown.count)
                if shown.isEmpty {
                    EmptyStateView(icon: "books.vertical", title: L("لا توجد نتائج", "Nothing here"),
                                   message: model.items.isEmpty ? L("أضف أول عمل من زر ＋", "Add your first title with ＋") : L("غيّر الفلاتر أو البحث", "Change the filters or search"))
                    Spacer()
                } else if model.gridView {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 16) {
                            ForEach(shown) { it in cell(it) { PosterCard(item: it, width: 104, caption: it.subtitle) } }
                        }
                        .padding(16)
                    }
                } else {
                    List {
                        ForEach(shown) { it in
                            cell(it) { LibraryRow(item: it, minutes: playMins[it.id]) }
                                .listRowBackground(Theme.bg).listRowSeparatorTint(Theme.line)
                        }
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                }
            } else {
                ListsSection(showNew: $showNewList)
            }
        }
        .screenBackground()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("ابحث في مكتبتك", "Search your library"))
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                if selecting && !selection.isEmpty {
                    HStack {
                        Button(L("تعديل \(selection.count)", "Edit \(selection.count)")) { showBatch = true }
                        Spacer()
                        Button(L("حذف", "Delete"), role: .destructive) { confirmDelete = true }
                    }
                }
            }
        }
        .sheet(isPresented: $showFilters) { FilterSheet(filter: $filter) }
        .sheet(isPresented: $showBatch) { BatchEditSheet(ids: Array(selection)) { selection.removeAll(); selecting = false } }
        .sheet(isPresented: $showNewList) { ListEditor(list: nil) }
        .confirmationDialog(L("حذف \(selection.count) عنصر نهائيًا مع سجلّها؟", "Delete \(selection.count) items and their history permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("حذف", "Delete"), role: .destructive) {
                let ids = Array(selection)
                model.perform(L("حُذف", "Deleted")) { try $0.delete(ids) }
                selection.removeAll(); selecting = false
            }
        }
    }

    private func header(count: Int) -> some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { kindSel = nil } label: { Chip(text: L("الكل", "All"), selected: kindSel == nil) }.buttonStyle(.plain)
                    ForEach(MediaKind.allCases) { k in
                        Button { kindSel = k; filter.statuses = filter.statuses.filter { TrackStatus.options(for: k).contains($0) } } label: {
                            Chip(text: Theme.kindName(k, plural: true), selected: kindSel == k, icon: Theme.kindIcon(k))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            HStack(spacing: 10) {
                Text(L("\(count) عنصر", "\(count) items")).font(Theme.font(13)).foregroundStyle(Theme.muted)
                Spacer()
                Menu {
                    Picker(L("الترتيب", "Sort"), selection: $filter.sort) {
                        Text(L("آخر تعديل", "Recently updated")).tag(SortKey.recentlyUpdated)
                        Text(L("آخر إضافة", "Recently added")).tag(SortKey.recentlyAdded)
                        Text(L("العنوان", "Title")).tag(SortKey.title)
                        Text(L("تقييمي", "My rating")).tag(SortKey.rating)
                        Text(L("تاريخ الإصدار", "Release date")).tag(SortKey.releaseDate)
                        Text(L("المدة", "Runtime")).tag(SortKey.runtime)
                        Text(L("وقت اللعب", "Playtime")).tag(SortKey.playtime)
                        Text(L("تقييم المصدر", "Source score")).tag(SortKey.externalScore)
                    }
                    Toggle(L("تصاعدي", "Ascending"), isOn: $filter.ascending)
                } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel(L("الترتيب", "Sort"))
                Button { showFilters = true } label: {
                    Image(systemName: filterActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }.accessibilityLabel(L("الفلاتر", "Filters"))
                Button { model.gridView.toggle() } label: { Image(systemName: model.gridView ? "list.bullet" : "square.grid.3x3") }
                    .accessibilityLabel(model.gridView ? L("عرض قائمة", "List view") : L("عرض شبكة", "Grid view"))
                Button { selecting.toggle(); if !selecting { selection.removeAll() } } label: {
                    Image(systemName: selecting ? "checkmark.circle.fill" : "checkmark.circle")
                }.accessibilityLabel(L("تحديد متعدد", "Multi-select"))
                Menu {
                    NavigationLink(value: Route.duplicates) { Label(L("كشف التكرار", "Duplicate detection"), systemImage: "square.on.square") }
                    NavigationLink(value: Route.backlog) { Label(L("مخطط قائمة الانتظار", "Backlog planner"), systemImage: "tray.full") }
                    Toggle(L("إظهار المخفي", "Show hidden"), isOn: $filter.includeHidden)
                } label: { Image(systemName: "ellipsis.circle") }
            }
            .font(.system(size: 18)).padding(.horizontal, 16)
        }
        .padding(.bottom, 6)
    }

    private var filterActive: Bool {
        var f = filter; f.sort = .recentlyUpdated; f.ascending = false; f.includeHidden = false
        return !f.isEmpty
    }

    @ViewBuilder private func cell<V: View>(_ it: MediaItem, @ViewBuilder _ content: () -> V) -> some View {
        if selecting {
            Button { if selection.contains(it.id) { selection.remove(it.id) } else { selection.insert(it.id) } } label: {
                content().allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: selection.contains(it.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(Theme.gold).background(Circle().fill(.black.opacity(0.5))).padding(4)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection.contains(it.id) ? .isSelected : [])
        } else {
            content()
        }
    }
}

struct LibraryRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var minutes: Int? = nil
    var body: some View {
        NavigationLink(value: Route.item(item.id)) {
            HStack(spacing: 12) {
                PosterView(url: item.poster, kind: item.kind, corner: 6).frame(width: 46, height: 69)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(15, .semibold)).lineLimit(1)
                    Text(item.subtitle).font(Theme.font(12)).foregroundStyle(Theme.muted).lineLimit(1)
                    HStack(spacing: 6) {
                        if let s = item.user.status { Text(s.label).font(Theme.font(11, .medium)).foregroundStyle(s.color) }
                        if let m = minutes, m > 0 { Text("· " + hoursText(m)).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                    }
                }
                Spacer()
                if let r = item.user.rating { ScoreBadge(value: r) }
            }
        }
        .contextMenu { ItemQuickActions(item: item) }
    }
}

struct FilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: LibraryFilter
    @State private var genreText = ""
    @State private var tagText = ""

    var body: some View {
        let allGenres = Array(Set(model.items.flatMap { $0.meta.genres })).sorted()
        let allTags = Array(Set(model.items.flatMap { $0.user.tags })).sorted()
        let allPlatforms = Array(Set(model.items.compactMap { $0.user.game?.platform } + model.items.filter { $0.kind == .game }.flatMap { $0.meta.platforms })).sorted()
        NavigationStack {
            Form {
                Section(L("الحالة", "Status")) {
                    FlowRow(items: TrackStatus.allCases) { s in
                        Button { toggle(&filter.statuses, s) } label: { Chip(text: s.label, selected: filter.statuses.contains(s)) }.buttonStyle(.plain)
                    }
                    Toggle(L("المفضلة فقط", "Favorites only"), isOn: $filter.favoritesOnly)
                    Toggle(L("لم أُنهِها", "Not finished"), isOn: $filter.notFinished)
                    Toggle(L("أنهيتها", "Finished"), isOn: $filter.finishedOnly)
                }
                if !allGenres.isEmpty {
                    Section(L("الأنواع (يجب أن تتطابق كلها)", "Genres (all must match)")) {
                        FlowRow(items: allGenres) { g in
                            Button { toggleA(&filter.genres, g) } label: { Chip(text: g, selected: filter.genres.contains(g)) }.buttonStyle(.plain)
                        }
                    }
                }
                if !allTags.isEmpty {
                    Section(L("الوسوم", "Tags")) {
                        FlowRow(items: allTags) { t in
                            Button { toggleA(&filter.tags, t) } label: { Chip(text: "#" + t, selected: filter.tags.contains(t)) }.buttonStyle(.plain)
                        }
                    }
                }
                if !allPlatforms.isEmpty {
                    Section(L("المنصة", "Platform")) {
                        FlowRow(items: allPlatforms) { p in
                            Button { toggleA(&filter.platforms, p) } label: { Chip(text: p, selected: filter.platforms.contains(p)) }.buttonStyle(.plain)
                        }
                    }
                }
                Section(L("التقييم والسنة", "Rating & year")) {
                    OptionalStepper(title: L("تقييمي من", "My rating from"), value: $filter.minRating, range: 0...10, step: 0.5)
                    OptionalStepper(title: L("تقييمي حتى", "My rating up to"), value: $filter.maxRating, range: 0...10, step: 0.5)
                    OptionalIntStepper(title: L("من سنة", "From year"), value: $filter.yearFrom, range: 1900...2100, start: 2000)
                    OptionalIntStepper(title: L("حتى سنة", "To year"), value: $filter.yearTo, range: 1900...2100, start: Calendar.current.component(.year, from: Date()))
                    OptionalIntStepper(title: L("أقصى مدة (دقيقة)", "Max runtime (min)"), value: $filter.maxRuntime, range: 5...600, start: 120, step: 5)
                }
                Section { Button(L("مسح الفلاتر", "Clear filters"), role: .destructive) { let s = filter.sort; filter = LibraryFilter(); filter.sort = s } }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("الفلاتر", "Filters")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
    }
    private func toggle<T: Hashable>(_ s: inout Set<T>, _ v: T) { if s.contains(v) { s.remove(v) } else { s.insert(v) } }
    private func toggleA(_ a: inout [String], _ v: String) { if let i = a.firstIndex(of: v) { a.remove(at: i) } else { a.append(v) } }
}

struct OptionalStepper: View {
    let title: String
    @Binding var value: Double?
    let range: ClosedRange<Double>
    var step: Double = 0.5
    var body: some View {
        HStack {
            Toggle(isOn: Binding(get: { value != nil }, set: { value = $0 ? (value ?? 7) : nil })) { Text(title) }
            if let v = value {
                Stepper(fmt1(v), value: Binding(get: { v }, set: { value = $0 }), in: range, step: step).fixedSize()
            }
        }
    }
}

struct OptionalIntStepper: View {
    let title: String
    @Binding var value: Int?
    let range: ClosedRange<Int>
    var start: Int
    var step: Int = 1
    var body: some View {
        HStack {
            Toggle(isOn: Binding(get: { value != nil }, set: { value = $0 ? (value ?? start) : nil })) { Text(title) }
            if let v = value { Stepper(String(v), value: Binding(get: { v }, set: { value = $0 }), in: range, step: step).fixedSize() }
        }
    }
}

struct BatchEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ids: [String]
    var done: () -> Void
    @State private var status: TrackStatus?
    @State private var addTag = ""
    @State private var favorite: Bool?
    @State private var hidden: Bool?
    @State private var listID: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(L("الحالة", "Status")) {
                    Picker(L("الحالة", "Status"), selection: $status) {
                        Text(L("بدون تغيير", "No change")).tag(TrackStatus?.none)
                        ForEach(TrackStatus.allCases, id: \.self) { Text($0.label).tag(TrackStatus?.some($0)) }
                    }
                    Text(L("الحالات التي لا تناسب نوع العنصر تُتجاهل له.", "Statuses that don't fit an item's category are skipped for it.")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                }
                Section(L("وسم", "Tag")) { TextField(L("أضف وسمًا", "Add a tag"), text: $addTag) }
                Section {
                    Picker(L("المفضلة", "Favorite"), selection: $favorite) {
                        Text(L("بدون تغيير", "No change")).tag(Bool?.none); Text(L("نعم", "Yes")).tag(Bool?.some(true)); Text(L("لا", "No")).tag(Bool?.some(false))
                    }
                    Picker(L("مخفي", "Hidden"), selection: $hidden) {
                        Text(L("بدون تغيير", "No change")).tag(Bool?.none); Text(L("نعم", "Yes")).tag(Bool?.some(true)); Text(L("لا", "No")).tag(Bool?.some(false))
                    }
                    Picker(L("أضف إلى قائمة", "Add to list"), selection: $listID) {
                        Text(L("لا شيء", "None")).tag(String?.none)
                        ForEach(model.lists) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تعديل \(ids.count) عنصر", "Edit \(ids.count) items")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("تطبيق", "Apply")) { apply() } }
            }
        }
    }

    private func apply() {
        var b = BatchEdit()
        b.status = status; b.favorite = favorite; b.hidden = hidden
        let t = addTag.trimmingCharacters(in: .whitespaces); if !t.isEmpty { b.addTags = [t] }
        let set = Set(ids)
        model.perform(L("طُبّق التعديل", "Changes applied")) { lib in
            try lib.update(b.apply(to: lib.items.filter { set.contains($0.id) }))
            if let lid = listID, var l = lib.lists.first(where: { $0.id == lid }) {
                for it in lib.items where set.contains(it.id) { l.add(it) }
                try lib.upsert(l)
            }
        }
        done(); dismiss()
    }
}

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let groups = Duplicates.groups(model.items)
        List {
            if groups.isEmpty {
                EmptyStateView(icon: "checkmark.seal", title: L("لا تكرار", "No duplicates"), message: L("لم يُعثر على أعمال مكررة.", "No duplicate titles found.")).listRowBackground(Color.clear)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                Section {
                    ForEach(g) { it in
                        HStack {
                            LibraryRow(item: it)
                            Menu {
                                ForEach(g.filter { $0.id != it.id }) { other in
                                    Button(L("ادمج «\(other.displayTitle)» هنا", "Merge “\(other.displayTitle)” into this")) {
                                        model.perform(L("دُمج بلا فقدان", "Merged without loss")) { try $0.mergeDuplicate(keep: it.id, remove: other.id) }
                                    }
                                }
                            } label: { Image(systemName: "arrow.triangle.merge") }
                        }
                    }
                } footer: { Text(L("الدمج ينقل التقييمات والسجل والقوائم إلى العنصر المُبقى.", "Merging moves ratings, history and list entries to the kept item.")) }
            }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("كشف التكرار", "Duplicates"))
    }
}

struct BacklogView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var m = model
        let ranked = BacklogPlanner.rank(library: model.items, profile: model.profile, weeklyHours: model.weeklyGameHours, mood: model.mood)
        List {
            Section {
                Stepper(L("ساعات اللعب أسبوعيًا: \(Int(model.weeklyGameHours))", "Weekly play hours: \(Int(model.weeklyGameHours))"), value: $m.weeklyGameHours, in: 1...60)
                Picker(L("المزاج", "Mood"), selection: $m.mood) {
                    Text(L("أي مزاج", "Any")).tag(Mood?.none)
                    ForEach(Mood.allCases, id: \.self) { Text(Lang.isArabic ? $0.labelAr : $0.labelEn).tag(Mood?.some($0)) }
                }
            }
            if ranked.isEmpty {
                EmptyStateView(icon: "tray", title: L("لا ألعاب في الانتظار", "No games waiting"), message: L("الألعاب بحالة «قائمة الانتظار» أو «الأمنيات» أو «متوقفة» تظهر هنا.", "Games in Backlog, Wishlist or On Hold appear here.")).listRowBackground(Color.clear)
            }
            ForEach(ranked) { e in
                VStack(alignment: .leading, spacing: 6) {
                    LibraryRow(item: e.item)
                    FlowRow(items: e.parts.map { "\(Lang.isArabic ? $0.labelAr : $0.labelEn) \($0.value >= 0 ? "+" : "")\(fmt1($0.value))" }) { Text($0).font(Theme.font(11)).foregroundStyle(Theme.muted).padding(.horizontal, 8).padding(.vertical, 3).background(Theme.raised, in: Capsule()) }
                }
            }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("قائمة الانتظار الذكية", "Smart Backlog"))
    }
}
