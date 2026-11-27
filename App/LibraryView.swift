import SwiftUI
import CVVCore

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = LibraryFilter()
    @State private var kindSel: MediaKind?
    @State private var statusGroup: StatusGroup = .all
    @State private var showFilters = false
    @State private var showAdd = false
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var showBatch = false
    @State private var confirmDelete = false

    enum StatusGroup: String, CaseIterable { case all, active, done, planned, favorites
        var label: String {
            switch self {
            case .all: return L("الكل", "All")
            case .active: return L("جارٍ", "In progress")
            case .done: return L("منتهٍ", "Finished")
            case .planned: return L("لاحقًا", "Later")
            case .favorites: return L("المفضلة", "Favorites")
            }
        }
    }

    var body: some View {
        let shown = items()
        VStack(spacing: 0) {
            header(count: shown.count)
            if shown.isEmpty {
                EmptyStateView(icon: "square.grid.2x2", title: L("لا شيء هنا", "Nothing here"),
                               message: model.items.isEmpty ? L("أضف أول عمل من زر ＋", "Add your first title with ＋") : L("غيّر الفلتر", "Try another filter"))
                Spacer()
            } else if model.gridView {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 18) {
                        ForEach(shown) { it in cell(it) { PosterCard(item: it, width: 104) } }
                    }
                    .padding(Theme.s4)
                }
            } else {
                List {
                    ForEach(shown) { it in cell(it) { LibraryRow(item: it) }.listRowBackground(Theme.bg).listRowSeparatorTint(Theme.line) }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
            }
        }
        .screenBackground()
        .navigationTitle(L("المكتبة", "Library"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("إضافة", "Add")) }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Picker(L("الترتيب", "Sort"), selection: $filter.sort) {
                        Text(L("ترتيبي الشخصي", "My order")).tag(SortKey.myOrder)
                        Text(L("آخر إضافة", "Recently added")).tag(SortKey.recentlyAdded)
                        Text(L("العنوان", "Title")).tag(SortKey.title)
                        Text(L("تقييمي", "My rating")).tag(SortKey.rating)
                        Text(L("سنة الإصدار", "Release year")).tag(SortKey.releaseDate)
                    }
                    Divider()
                    Button { model.gridView.toggle() } label: { Label(model.gridView ? L("عرض قائمة", "List view") : L("عرض شبكة", "Grid view"), systemImage: model.gridView ? "list.bullet" : "square.grid.3x3") }
                    Button { selecting.toggle(); selection.removeAll() } label: { Label(selecting ? L("إنهاء التحديد", "Done selecting") : L("تحديد", "Select"), systemImage: "checkmark.circle") }
                    NavigationLink(value: Route.lists) { Label(L("القوائم", "Lists"), systemImage: "list.bullet.rectangle") }
                    NavigationLink(value: Route.backlog) { Label(L("أولويات قائمة الانتظار", "Backlog priorities"), systemImage: "tray.full") }
                    NavigationLink(value: Route.duplicates) { Label(L("كشف التكرار", "Find duplicates"), systemImage: "square.on.square") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(L("خيارات", "Options"))
            }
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
        .sheet(isPresented: $showAdd) { QuickAddView() }
        .sheet(isPresented: $showBatch) { BatchEditSheet(ids: Array(selection)) { selection.removeAll(); selecting = false } }
        .confirmationDialog(L("حذف \(selection.count) عنصر نهائيًا مع سجلّها؟", "Delete \(selection.count) items and their history permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("حذف", "Delete"), role: .destructive) {
                let ids = Array(selection)
                model.perform(L("حُذف", "Deleted")) { try $0.delete(ids) }
                selection.removeAll(); selecting = false
            }
        }
    }

    private func items() -> [MediaItem] {
        var f = filter
        f.kinds = kindSel.map { [$0] } ?? []
        var out = f.apply(model.items)
        switch statusGroup {
        case .all: break
        case .active: out = out.filter { $0.user.status?.isActive == true }
        case .done: out = out.filter { $0.isDone }
        case .planned: out = out.filter { $0.user.status?.isPlanned == true || $0.user.status == .onHold }
        case .favorites: out = out.filter { $0.user.favorite }
        }
        return out
    }

    private var filterActive: Bool {
        var f = filter; f.sort = .myOrder; f.ascending = false; f.includeHidden = false
        return !f.isEmpty
    }

    private func header(count: Int) -> some View {
        VStack(spacing: Theme.s2) {
            Picker(L("الفئة", "Category"), selection: $kindSel) {
                Text(L("الكل", "All")).tag(MediaKind?.none)
                ForEach(MediaKind.allCases) { Text(Theme.kindName($0, plural: true)).tag(MediaKind?.some($0)) }
            }
            .pickerStyle(.segmented).padding(.horizontal, Theme.s4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.s2) {
                    ForEach(StatusGroup.allCases, id: \.self) { g in
                        Button { statusGroup = g } label: { Pill(text: g.label, selected: statusGroup == g) }.buttonStyle(.plain)
                    }
                    Button { showFilters = true } label: { Pill(text: L("فلاتر", "Filters"), selected: filterActive, icon: "line.3.horizontal.decrease") }.buttonStyle(.plain)
                }
                .padding(.horizontal, Theme.s4)
            }
            HStack {
                Text(L("\(count) عنصر", "\(count) titles")).font(Theme.caption).foregroundStyle(Theme.muted)
                Spacer()
                if filter.sort != .myOrder { Text(L("مرتّب مؤقتًا — ترتيبك محفوظ", "Temporary sort — your order is kept")).font(Theme.caption).foregroundStyle(Theme.faint) }
            }
            .padding(.horizontal, Theme.s4)
        }
        .padding(.vertical, Theme.s2)
    }

    @ViewBuilder private func cell<V: View>(_ it: MediaItem, @ViewBuilder _ content: () -> V) -> some View {
        if selecting {
            Button { if selection.contains(it.id) { selection.remove(it.id) } else { selection.insert(it.id) } } label: {
                content().allowsHitTesting(false)
                    .overlay(alignment: .topLeading) {
                        Image(systemName: selection.contains(it.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(Theme.accent).background(Circle().fill(.black.opacity(0.5))).padding(4)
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
            HStack(spacing: Theme.s3) {
                PosterView(url: item.poster, kind: item.kind, title: item.displayTitle, corner: 6).frame(width: 44, height: 66)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(15, .semibold)).lineLimit(1)
                    Text(item.subtitle).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    HStack(spacing: 6) {
                        if let s = item.user.status { Label(s.label, systemImage: s.icon).font(Theme.font(11, .medium)).foregroundStyle(s.color).labelStyle(.titleAndIcon) }
                        if item.user.favorite { Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(Theme.heart) }
                    }
                }
                Spacer()
                if let s = item.user.stars { StarsView(stars: s, size: 10) }
            }
        }
        .contextMenu { ItemQuickActions(item: item) }
    }
}

struct FilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: LibraryFilter

    var body: some View {
        let allGenres = Array(Set(model.items.flatMap { $0.meta.genres })).sorted()
        NavigationStack {
            Form {
                Section(L("التقييم", "Rating")) {
                    Picker(L("على الأقل", "At least"), selection: Binding(get: { filter.minRating.map { $0 / 2 } ?? 0 }, set: { filter.minRating = $0 == 0 ? nil : $0 * 2 })) {
                        Text(L("أي تقييم", "Any")).tag(0.0)
                        ForEach([1.0, 2, 3, 3.5, 4, 4.5, 5], id: \.self) { Text("★ \(starsText($0))+").tag($0) }
                    }
                    Toggle(L("المفضلة فقط", "Favorites only"), isOn: $filter.favoritesOnly)
                }
                Section(L("الحالة", "Status")) {
                    Toggle(L("لم أُنهِها", "Not finished"), isOn: $filter.notFinished)
                    Toggle(L("أنهيتها", "Finished"), isOn: $filter.finishedOnly)
                    Toggle(L("إظهار المخفي", "Include hidden"), isOn: $filter.includeHidden)
                }
                Section(L("سنة الإصدار", "Release year")) {
                    OptionalIntStepper(title: L("من", "From"), value: $filter.yearFrom, range: 1900...2100, start: 2000)
                    OptionalIntStepper(title: L("إلى", "To"), value: $filter.yearTo, range: 1900...2100, start: Calendar.current.component(.year, from: Date()))
                }
                if !allGenres.isEmpty {
                    Section(L("النوع", "Genre")) {
                        FlowRow(items: allGenres) { g in
                            Button { if let i = filter.genres.firstIndex(of: g) { filter.genres.remove(at: i) } else { filter.genres.append(g) } } label: { Pill(text: g, selected: filter.genres.contains(g)) }.buttonStyle(.plain)
                        }
                    }
                }
                Section { Button(L("مسح الفلاتر", "Clear filters"), role: .destructive) { let s = filter.sort; filter = LibraryFilter(); filter.sort = s } }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("الفلاتر", "Filters")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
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
    @State private var listID: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker(L("الحالة", "Status"), selection: $status) {
                    Text(L("بدون تغيير", "No change")).tag(TrackStatus?.none)
                    ForEach(TrackStatus.allCases, id: \.self) { Text($0.label).tag(TrackStatus?.some($0)) }
                }
                Picker(L("المفضلة", "Favorite"), selection: $favorite) {
                    Text(L("بدون تغيير", "No change")).tag(Bool?.none); Text(L("نعم", "Yes")).tag(Bool?.some(true)); Text(L("لا", "No")).tag(Bool?.some(false))
                }
                Picker(L("أضف إلى قائمة", "Add to list"), selection: $listID) {
                    Text(L("لا شيء", "None")).tag(String?.none)
                    ForEach(model.lists) { Text($0.name).tag(String?.some($0.id)) }
                }
                TextField(L("أضف وسمًا", "Add a tag"), text: $addTag)
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تعديل \(ids.count)", "Edit \(ids.count)")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("تطبيق", "Apply")) { apply() } }
            }
        }
    }

    private func apply() {
        var b = BatchEdit()
        b.status = status; b.favorite = favorite
        let t = addTag.trimmingCharacters(in: .whitespaces); if !t.isEmpty { b.addTags = [t] }
        let set = Set(ids)
        model.perform(L("طُبّق", "Applied")) { lib in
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
                EmptyStateView(icon: "checkmark.seal", title: L("لا تكرار", "No duplicates"), message: "").listRowBackground(Color.clear)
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
                } footer: { Text(L("الدمج ينقل التقييم والسجل والقوائم إلى العنصر المُبقى.", "Merging moves rating, history and list entries to the kept item.")) }
            }
        }
        .plainList()
        .navigationTitle(L("كشف التكرار", "Duplicates"))
    }
}

struct BacklogView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var m = model
        let ranked = BacklogPlanner.rank(library: model.items, profile: model.taste, weeklyHours: model.weeklyGameHours, mood: nil)
        List {
            Section {
                Stepper(L("ساعات اللعب أسبوعيًا: \(Int(model.weeklyGameHours))", "Weekly play hours: \(Int(model.weeklyGameHours))"), value: $m.weeklyGameHours, in: 1...60)
            } footer: { Text(L("ترتيب ألعابك المؤجلة حسب اهتمامك وتقييمك المتوقع ومدتها ووقتك. لا يضيف ألعابًا جديدة.", "Orders your own backlog by interest, expected rating, length and your time. It never adds new games.")) }
            if ranked.isEmpty {
                EmptyStateView(icon: "tray", title: L("لا ألعاب في الانتظار", "No games waiting"), message: "").listRowBackground(Color.clear)
            }
            ForEach(ranked) { e in LibraryRow(item: e.item) }
        }
        .plainList()
        .navigationTitle(L("قائمة الانتظار", "Backlog"))
    }
}
