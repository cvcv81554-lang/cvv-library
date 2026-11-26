import SwiftUI
import CVVCore

struct ListsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var showNew: Bool
    var body: some View {
        List {
            Button { showNew = true } label: { Label(L("قائمة جديدة", "New list"), systemImage: "plus.rectangle.on.rectangle") }
                .listRowBackground(Theme.surface)
            if model.lists.isEmpty {
                EmptyStateView(icon: "list.star", title: L("لا قوائم بعد", "No lists yet"),
                               message: L("أنشئ قوائم مثل «أفضل الأفلام» أو «ألعاب لأكملها» — يمكن أن تجمع أفلامًا ومسلسلات وألعابًا معًا.", "Create lists like “Best Movies Ever” or “Games to Finish” — a list can mix movies, shows and games."))
                    .listRowBackground(Color.clear)
            }
            ForEach(model.lists) { l in
                NavigationLink(value: Route.list(l.id)) {
                    HStack(spacing: 12) {
                        ListArtwork(list: l).frame(width: 54, height: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l.name).font(Theme.font(15, .semibold))
                            Text(listSubtitle(l)).font(Theme.font(12)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                .listRowBackground(Theme.bg)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
    }
    private func listSubtitle(_ l: CustomList) -> String {
        let n = model.library?.listItems(l).count ?? l.itemIDs.count
        var p = [L("\(n) عنصر", "\(n) items")]
        p.append(l.category.map { Theme.kindName($0, plural: true) } ?? L("مختلطة", "Mixed"))
        if l.rule != nil { p.append(L("تلقائية", "Smart")) }
        return p.joined(separator: " · ")
    }
}

struct ListArtwork: View {
    @Environment(AppModel.self) private var model
    let list: CustomList
    var body: some View {
        let posters = (list.artwork.map { [$0] } ?? []) + (model.library?.listItems(list).prefix(4).compactMap(\.poster) ?? [])
        ZStack {
            Theme.raised
            if posters.isEmpty { Image(systemName: "list.star").foregroundStyle(Theme.gold) }
            else { PosterView(url: posters.first, corner: 8) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct ListDetailView: View {
    @Environment(AppModel.self) private var model
    let listID: String
    @State private var edit = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let l = model.lists.first(where: { $0.id == listID }) {
            let items = model.library?.listItems(l) ?? []
            List {
                Section {
                    if !l.details.isEmpty { Text(l.details).font(Theme.font(14)) }
                    if !l.notes.isEmpty { Text(l.notes).font(Theme.font(13)).foregroundStyle(Theme.muted) }
                    if !l.tags.isEmpty { Text(l.tags.map { "#" + $0 }.joined(separator: " ")).font(Theme.font(12)).foregroundStyle(Theme.gold) }
                    if l.rule != nil { Label(L("قائمة تلقائية: تُضاف العناصر المطابقة للقاعدة تلقائيًا بعد العناصر اليدوية.", "Smart list: items matching the rule follow the manual ones."), systemImage: "wand.and.stars").font(Theme.font(12)).foregroundStyle(Theme.muted) }
                }
                Section(L("العناصر", "Items")) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                        HStack {
                            Text("\(i + 1)").font(Theme.font(13, .bold)).foregroundStyle(Theme.gold).frame(width: 26)
                            LibraryRow(item: it)
                        }
                        .swipeActions {
                            if l.itemIDs.contains(it.id) {
                                Button(role: .destructive) { var x = l; x.itemIDs.removeAll { $0 == it.id }; model.perform { try $0.upsert(x) } } label: { Label(L("إزالة", "Remove"), systemImage: "minus.circle") }
                            }
                        }
                    }
                    .onMove { from, to in
                        var x = l
                        guard from.allSatisfy({ $0 < x.itemIDs.count }), to <= x.itemIDs.count else { return }  // only manual entries reorder
                        x.move(from: from, to: to)
                        model.perform { try $0.upsert(x) }
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(l.name)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { EditButton() }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(L("تعديل القائمة", "Edit list")) { edit = true }
                        Button(L("حذف القائمة", "Delete list"), role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $edit) { ListEditor(list: l) }
            .confirmationDialog(L("حذف القائمة؟ العناصر نفسها تبقى في مكتبتك.", "Delete the list? The items stay in your library."), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("حذف", "Delete"), role: .destructive) { model.perform { try $0.deleteList(listID) }; dismiss() }
            }
        } else {
            EmptyStateView(icon: "questionmark", title: L("القائمة غير موجودة", "List not found"), message: "")
        }
    }
}

struct ListEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let list: CustomList?
    @State private var name = ""
    @State private var details = ""
    @State private var notes = ""
    @State private var tags = ""
    @State private var category: MediaKind?
    @State private var smart = false
    @State private var rule = LibraryFilter()
    @State private var ruleText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("الاسم", "Name"), text: $name)
                    TextField(L("الوصف", "Description"), text: $details, axis: .vertical)
                    TextField(L("ملاحظات", "Notes"), text: $notes, axis: .vertical)
                    TextField(L("وسوم (افصل بفاصلة)", "Tags (comma separated)"), text: $tags)
                }
                Section(L("الفئة", "Category")) {
                    Picker(L("الفئة", "Category"), selection: $category) {
                        Text(L("مختلطة", "Mixed")).tag(MediaKind?.none)
                        ForEach(MediaKind.allCases) { Text(Theme.kindName($0, plural: true)).tag(MediaKind?.some($0)) }
                    }
                }
                Section {
                    Toggle(L("قائمة تلقائية", "Smart list (automatic rule)"), isOn: $smart)
                    if smart {
                        TextField(L("القاعدة", "Rule"), text: $ruleText).onSubmit { rule = NLQuery.parse(ruleText, arabic: Lang.isArabic).filter }
                        Button(L("حوّل إلى فلاتر", "Convert to filters")) { rule = NLQuery.parse(ruleText, arabic: Lang.isArabic).filter }
                        let chips = NLQuery.parse(ruleText, arabic: Lang.isArabic).chips
                        if !chips.isEmpty { FlowRow(items: chips.map(\.label)) { Chip(text: $0) } }
                    }
                } footer: {
                    Text(L("اكتب القاعدة بلغة طبيعية، مثل: «ألعاب عالم مفتوح تقييمها فوق 8» — تُحوَّل إلى فلاتر يمكنك مراجعتها.", "Describe the rule in plain words, e.g. “open world games rated above 8” — it becomes filters you can review."))
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(list == nil ? L("قائمة جديدة", "New list") : L("تعديل القائمة", "Edit list")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .onAppear {
                guard let l = list else { return }
                name = l.name; details = l.details; notes = l.notes; tags = l.tags.joined(separator: ", "); category = l.category
                smart = l.rule != nil; rule = l.rule ?? LibraryFilter(); ruleText = l.rule?.text ?? ""
            }
        }
    }

    private func save() {
        var l = list ?? CustomList(name: name)
        l.name = name.trimmingCharacters(in: .whitespaces); l.details = details; l.notes = notes; l.category = category
        l.tags = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if smart && !ruleText.isEmpty && rule.isEmpty { rule = NLQuery.parse(ruleText, arabic: Lang.isArabic).filter }
        l.rule = smart ? rule : nil
        l.updatedAt = Date()
        if let c = category { l.itemIDs = l.itemIDs.filter { id in model.item(id)?.kind == c } }
        model.perform(L("حُفظت القائمة", "List saved")) { try $0.upsert(l) }
        dismiss()
    }
}

/// Sheet to add one item to lists (from the detail screen).
struct AddToListSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var showNew = false
    var body: some View {
        NavigationStack {
            List {
                ForEach(model.lists) { l in
                    let has = l.itemIDs.contains(item.id)
                    let fits = l.category == nil || l.category == item.kind
                    Button {
                        var x = l
                        if has { x.itemIDs.removeAll { $0 == item.id } } else { x.add(item) }
                        model.perform { try $0.upsert(x) }
                    } label: {
                        HStack { Text(l.name); Spacer(); if has { Image(systemName: "checkmark").foregroundStyle(Theme.gold) } }
                    }
                    .disabled(!fits && !has)
                }
                Button { showNew = true } label: { Label(L("قائمة جديدة", "New list"), systemImage: "plus") }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("أضف إلى قائمة", "Add to list")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .sheet(isPresented: $showNew) { ListEditor(list: nil) }
        }
    }
}
