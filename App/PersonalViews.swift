import SwiftUI
import CVVCore

/// 10-scale optional rating edited with stars (used by episode ratings).
struct HalfPointSlider: View {
    @Binding var value: Double?   // 0–10
    var body: some View {
        HStack {
            StarRatingInput(stars: Binding(get: { value.map { $0 / 2 } }, set: { value = $0.map { $0 * 2 } }), size: 26)
            Spacer()
        }
    }
}

/// A simple full-screen text editor (reviews).
struct TextEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    @State var text: String
    var save: (String) -> Void
    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text).font(Theme.body).scrollContentBackground(.hidden).padding(Theme.s3)
                if text.isEmpty { Text(placeholder).font(Theme.body).foregroundStyle(Theme.faint).padding(Theme.s4 + 4).allowsHitTesting(false) }
            }
            .screenBackground()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() } }
                if !text.isEmpty { ToolbarItem(placement: .bottomBar) { Button(L("حذف النص", "Clear"), role: .destructive) { text = "" } } }
            }
        }
    }
}

/// Short private notes plus optional personal details.
struct NotesEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var notes = ""
    @State private var tags = ""
    @State private var with = ""
    @State private var moments = ""
    @State private var characters = ""
    @State private var quotes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(L("ملاحظة خاصة", "Private note")) { TextField(L("لا تظهر إلا لك", "Only for you"), text: $notes, axis: .vertical).lineLimit(2...8) }
                Section(L("وسوم", "Tags")) { TextField(L("افصل بفاصلة", "Comma separated"), text: $tags) }
                Section {
                    if item.kind != .game { TextField(L("شاهدته مع", "Watched with"), text: $with) }
                    TextField(L("لحظات مفضلة (سطر لكل واحدة)", "Favorite moments (one per line)"), text: $moments, axis: .vertical)
                    TextField(L("شخصيات مفضلة", "Favorite characters"), text: $characters, axis: .vertical)
                    TextField(L("اقتباسات", "Quotes"), text: $quotes, axis: .vertical)
                } header: { Text(L("اختياري", "Optional")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("ملاحظات", "Notes")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() } }
            }
            .onAppear {
                let u = item.user
                notes = u.notes; tags = u.tags.joined(separator: ", "); with = u.watchedWith.joined(separator: ", ")
                moments = u.favoriteScenes.joined(separator: "\n"); characters = u.favoriteCharacters.joined(separator: "\n"); quotes = u.favoriteQuotes.joined(separator: "\n")
            }
        }
    }
    private func split(_ s: String, _ sep: Character) -> [String] { s.split(separator: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private func save() {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines), t = split(tags, ","), w = split(with, ","), m = split(moments, "\n"), c = split(characters, "\n"), q = split(quotes, "\n")
        model.perform { try $0.mutate(item.id) { $0.user.notes = n; $0.user.tags = t; $0.user.watchedWith = w; $0.user.favoriteScenes = m; $0.user.favoriteCharacters = c; $0.user.favoriteQuotes = q } }
        dismiss()
    }
}

/// Optional per-criterion stars. Never required, never changes the overall rating.
struct CriteriaEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var values: [String: Double] = [:]
    var body: some View {
        let crit = model.schema.criteria(item.kind)
        NavigationStack {
            Form {
                Section {
                    ForEach(crit) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Lang.isArabic ? c.nameAr : c.name).font(Theme.font(14, .medium))
                            StarRatingInput(stars: Binding(get: { values[c.id].map { $0 / 2 } }, set: { values[c.id] = $0.map { $0 * 2 } }), size: 24)
                        }
                    }
                } footer: { Text(L("اختياري تمامًا. التقييم العام يبقى كما وضعته.", "Entirely optional. Your overall rating stays as you set it.")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تقييم مفصّل", "Detailed rating")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    let v = values
                    model.perform { try $0.rate(item.id, overall: item.user.rating, criteria: v) }
                    dismiss()
                } }
            }
            .onAppear { values = item.user.criteria }
        }
    }
}

/// Manual metadata correction + inspecting/correcting the source match.
struct MetadataEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var m = Metadata(title: "")
    @State private var genres = ""
    @State private var query = ""
    @State private var hits: [SourceHit] = []
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section(L("البيانات", "Metadata")) {
                    TextField(L("العنوان", "Title"), text: $m.title)
                    TextField(L("العنوان العربي", "Arabic title"), text: Binding(get: { m.localizedTitle ?? "" }, set: { m.localizedTitle = $0.isEmpty ? nil : $0 }))
                    TextField(L("سنة أو تاريخ الإصدار", "Release year or date"), text: Binding(get: { m.releaseDate ?? "" }, set: { m.releaseDate = $0.isEmpty ? nil : $0 }))
                    TextField(L("الأنواع (افصل بفاصلة)", "Genres (comma separated)"), text: $genres)
                    TextField(L("الملخص", "Overview"), text: $m.overview, axis: .vertical).lineLimit(3...8)
                    TextField(L("رابط صورة الغلاف (https)", "Poster URL (https)"), text: Binding(get: { m.poster ?? "" }, set: { m.poster = $0.isEmpty ? nil : $0 }))
                }
                Section {
                    HStack { TextField(L("ابحث لإعادة الربط", "Search to re-match"), text: $query).onSubmit { Task { await search() } }; if busy { ProgressView() } }
                    ForEach(hits) { h in
                        Button { Task { await rematch(h) } } label: {
                            VStack(alignment: .leading) { Text("\(h.title) (\(h.year.map(String.init) ?? "?"))").font(Theme.font(14, .semibold)); Text(h.source.uppercased()).font(Theme.caption).foregroundStyle(Theme.muted) }
                        }
                    }
                } header: { Text(L("تصحيح التطابق", "Correct the match")) } footer: { Text(L("يستبدل البيانات العامة فقط؛ تقييمك وسجلك وترتيبك وعنوانك الأصلي تبقى.", "Replaces metadata only; your rating, history, order and original title stay.")) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تصحيح البيانات", "Fix metadata")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() } }
            }
            .onAppear { m = item.meta; genres = m.genres.joined(separator: ", "); query = item.meta.title }
        }
    }

    private func save() {
        var x = m
        x.genres = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var edited = Set(x.userEdited)
        let o = item.meta
        if x.title != o.title { edited.insert("title") }
        if x.localizedTitle != o.localizedTitle { edited.insert("localizedTitle") }
        if x.overview != o.overview { edited.insert("overview") }
        if x.poster != o.poster { edited.insert("poster") }
        if x.releaseDate != o.releaseDate { edited.insert("releaseDate") }
        if x.genres != o.genres { edited.insert("genres") }
        x.userEdited = edited.sorted()
        model.perform(L("حُفظ", "Saved")) { try $0.mutate(item.id) { $0.meta = x } }
        dismiss()
    }
    private func search() async { busy = true; hits = await model.hub.search(query, kind: item.kind).hits; busy = false }
    private func rematch(_ h: SourceHit) async {
        busy = true; defer { busy = false }
        do {
            var meta = try await model.hub.details(h)
            meta.userEdited = []
            model.perform(L("أُعيد الربط", "Re-matched")) { try $0.mutate(item.id) { $0.meta = meta } }
            dismiss()
        } catch { model.toast = error.localizedDescription }
    }
}
