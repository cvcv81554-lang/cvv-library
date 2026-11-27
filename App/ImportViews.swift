import SwiftUI
import UniformTypeIdentifiers
import CVVCore

/// Import the user's own ordered list file (cvv-seed). One tap after picking the file; safe to repeat.
struct ImportListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var plan: PersonalImport.Plan?
    @State private var done: ImportReport?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(L("اختر ملف قائمتك (cvv-my-library.json). يحافظ الاستيراد على ترتيبك بالضبط، ولا يضيف تقييمات أو تواريخ من عنده، ولا يكرر شيئًا إن أعدته، ويمكن التراجع عنه.",
                           "Pick your list file (cvv-my-library.json). The import keeps your exact order, never invents ratings or dates, never duplicates if run again, and can be undone."))
                        .font(Theme.font(14))
                    Button { picking = true } label: { Label(L("اختر الملف…", "Choose the file…"), systemImage: "doc") }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.warn) } }
                if let p = plan, done == nil {
                    Section(L("المعاينة", "Preview")) {
                        LabeledContent(L("سيُضاف", "Will be added"), value: "\(p.add.count)")
                        LabeledContent(L("موجود مسبقًا (يُربط بلا تغيير)", "Already in library (linked, unchanged)"), value: "\(p.report.count(outcome: .linkedExisting))")
                        LabeledContent(L("مستورد سابقًا", "Imported before"), value: "\(p.report.count(outcome: .alreadyImported))")
                        LabeledContent(L("يحتاج تأكيدك", "Needs your confirmation"), value: "\(p.review.count)")
                    }
                    Section {
                        Button { apply(p) } label: { Label(L("استورد الآن", "Import now"), systemImage: "square.and.arrow.down") }.font(Theme.font(16, .semibold))
                    } footer: { Text(L("تُنشأ نقطة استرجاع قبل الكتابة.", "A rollback point is created before anything is written.")) }
                }
                if let r = done {
                    Section(L("تم", "Done")) {
                        LabeledContent(L("في مكتبتك الآن", "Now in your library"), value: "\(r.inLibrary) / \(r.lines.count)")
                        LabeledContent(L("ينتظر تأكيدك", "Waiting for you"), value: "\(r.count(outcome: .review))")
                        NavigationLink(value: Route.importReport) { Text(L("التقرير الكامل", "Full report")) }
                        if r.count(outcome: .review) > 0 { NavigationLink(value: Route.importReview) { Text(L("راجع العناوين المعلّقة", "Review pending titles")) } }
                    }
                    Section {
                        LinkImportedButton()
                    } footer: { Text(L("يربط العناوين بـ TMDB / TVmaze لجلب الملصقات والملخصات. لا يغيّر ترتيبك أو حالتك أو عنوانك الأصلي. يتطلب الإنترنت (ومفتاح TMDB للأفلام).", "Links titles to TMDB / TVmaze for posters and overviews. Never changes your order, status or original title. Needs internet (and a TMDB key for movies).")) }
                }
            }
            .plainList()
            .navigationTitle(L("استيراد قائمتي", "Import my list")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("إغلاق", "Close")) { dismiss() } } }
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .data, .plainText]) { r in
                switch r {
                case .success(let url): read(url)
                case .failure(let e): error = e.localizedDescription
                }
            }
        }
    }

    private func read(_ url: URL) {
        error = nil; done = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let entries = try PersonalImport.parse(try Data(contentsOf: url))
            plan = PersonalImport.plan(entries, library: model.items, today: Date())
        } catch { self.error = error.localizedDescription }
    }
    private func apply(_ p: PersonalImport.Plan) {
        var rep: ImportReport?
        model.perform(L("اكتمل الاستيراد", "Import complete")) { rep = try $0.applyPersonalImport(p) }
        done = rep
    }
}

struct LinkImportedButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let p = model.linkProgress {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(p.done), total: Double(max(1, p.total)))
                Text(L("رُبط \(p.linked) · بلا تطابق واضح \(p.unmatched) · من \(p.total)", "Linked \(p.linked) · no clear match \(p.unmatched) · of \(p.total)")).font(Theme.caption).foregroundStyle(Theme.muted)
            }
        } else {
            Button { Task { await model.linkImported() } } label: { Label(L("اربط العناوين بالمصادر", "Link titles to sources"), systemImage: "link") }
        }
    }
}

/// Entries that need a decision: ambiguous, unreleased, unidentified or reclassified.
struct ImportReviewView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let pending = model.importQueue.filter { !$0.resolved }.sorted { ($0.entry.list, $0.entry.pos) < ($1.entry.list, $1.entry.pos) }
        List {
            if pending.isEmpty { EmptyStateView(icon: "checkmark.seal", title: L("لا شيء معلّق", "Nothing pending"), message: "").listRowBackground(Color.clear) }
            ForEach(pending) { r in ReviewRow(item: r) }
        }
        .plainList()
        .navigationTitle(L("تأكيد العناوين", "Confirm titles"))
    }
}

private struct ReviewRow: View {
    @Environment(AppModel.self) private var model
    let item: ImportReviewItem
    var body: some View {
        let e = item.entry
        let status: TrackStatus = (e.list == "shows" ? .completed : .watched)
        VStack(alignment: .leading, spacing: Theme.s2) {
            HStack {
                Text("#\(e.pos)").font(Theme.font(12, .bold)).foregroundStyle(Theme.muted)
                Text("«\(e.input)»").font(Theme.font(15, .semibold))
                Spacer()
                Text(e.list == "shows" ? L("مسلسلات", "Shows") : L("أفلام", "Movies")).font(Theme.caption).foregroundStyle(Theme.faint)
            }
            Text(reason).font(Theme.caption).foregroundStyle(Theme.warn)
            if !e.note.isEmpty { Text(e.note).font(Theme.font(13)).foregroundStyle(Theme.muted) }
            ForEach(e.candidates.indices, id: \.self) { i in
                let c = e.candidates[i]
                Button {
                    model.perform(L("أُضيف في مكانه", "Added in its place")) { try $0.resolveImport(item.id, candidate: c, status: item.reason == .unreleased ? nil : status) }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.title + (c.year.map { " (\($0))" } ?? "")).font(Theme.font(14, .medium))
                            if !c.note.isEmpty { Text(c.note).font(Theme.caption).foregroundStyle(Theme.muted) }
                        }
                        Spacer()
                        Text(Theme.kindName(c.kind)).font(Theme.caption).foregroundStyle(Theme.faint)
                    }
                }
            }
            HStack {
                if item.reason == .unreleased {
                    Button(L("شاهدته (صدر)", "I watched it (released)")) { model.perform { try $0.resolveImport(item.id, candidate: nil, status: status) } }.buttonStyle(.bordered)
                    Button(L("أضفه بلا حالة", "Add without status")) { model.perform { try $0.resolveImport(item.id, candidate: nil, status: nil) } }.buttonStyle(.bordered)
                } else if e.candidates.isEmpty {
                    Button(L("أضفه كما كتبته", "Add as written")) { model.perform { try $0.resolveImport(item.id, candidate: nil, status: status) } }.buttonStyle(.bordered)
                }
                Spacer()
                Button(L("تخطَّ", "Skip"), role: .destructive) { model.perform { try $0.skipImport(item.id) } }
            }
            .font(Theme.font(13))
        }
        .padding(.vertical, 4)
    }
    private var reason: String {
        switch item.reason {
        case .ambiguous: return L("العنوان يحتمل أكثر من عمل — اختر الصحيح", "This title could mean more than one work — pick the right one")
        case .unreleased: return L("لم نتأكد من صدوره بتاريخ الاستيراد — لن يُعلَّم كمُشاهد دون تأكيدك", "Release not confirmed at import time — it won't be marked watched without you")
        case .unidentified: return L("لم نتعرف عليه", "Couldn't identify it")
        case .reclassify: return L("هذا ليس مسلسلًا — سيُضاف إلى الفئة الصحيحة مع حفظ ترتيبه الأصلي", "Not a TV show — it will go to the right category, keeping its original position")
        }
    }
}

/// The full import report: every entry with what happened to it.
struct ImportReportView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = 0
    var body: some View {
        if let r = model.lastImportReport {
            let lines = r.lines.filter { l in
                switch filter {
                case 1: return l.outcome == .review
                case 2: return l.resolution == .context || l.resolution == .typo
                case 3: return l.reclassified
                default: return true
                }
            }
            List {
                Section {
                    LabeledContent(L("الإجمالي", "Total entries"), value: "\(r.lines.count)")
                    LabeledContent(L("في المكتبة", "In library"), value: "\(r.inLibrary)")
                    LabeledContent(L("مطابقة مؤكدة", "Exact matches"), value: "\(r.count(resolution: .exact))")
                    LabeledContent(L("حُسمت من سياق القائمة", "Resolved from list context"), value: "\(r.count(resolution: .context))")
                    LabeledContent(L("تصحيح إملائي", "Spelling corrected"), value: "\(r.count(resolution: .typo))")
                    LabeledContent(L("غامضة (تحتاج اختيارك)", "Ambiguous (need your choice)"), value: "\(r.count(resolution: .review))")
                    LabeledContent(L("غير صادرة / غير مؤكدة", "Unreleased / unconfirmed"), value: "\(r.count(resolution: .unreleased))")
                    LabeledContent(L("غير معروفة", "Unidentified"), value: "\(r.count(resolution: .unidentified))")
                    LabeledContent(L("نوع مختلف", "Different media type"), value: "\(r.reclassified.count)")
                    LabeledContent(L("ما زال معلقًا", "Still pending"), value: "\(r.count(outcome: .review))")
                    LabeledContent(L("تخطيته", "Skipped"), value: "\(r.count(outcome: .skipped))")
                }
                Picker("", selection: $filter) {
                    Text(L("الكل", "All")).tag(0); Text(L("معلّق", "Pending")).tag(1); Text(L("مُصحّح", "Corrected")).tag(2); Text(L("نوع مختلف", "Reclassified")).tag(3)
                }
                .pickerStyle(.segmented)
                ForEach(lines) { l in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(l.list == "shows" ? "TV" : "M") #\(l.pos)").font(Theme.font(11, .bold)).foregroundStyle(Theme.muted)
                            Text(l.input).font(Theme.font(14, .medium)).lineLimit(1)
                            Spacer()
                            Text(outcome(l.outcome)).font(Theme.caption).foregroundStyle(l.outcome == .review ? Theme.warn : l.outcome == .skipped ? Theme.faint : Theme.ok)
                        }
                        if l.title != l.input || l.year != nil { Text("→ " + l.title + (l.year.map { " (\($0))" } ?? "")).font(Theme.caption).foregroundStyle(Theme.muted) }
                        if !l.note.isEmpty { Text(l.note).font(Theme.font(11)).foregroundStyle(Theme.faint) }
                    }
                }
            }
            .plainList()
            .navigationTitle(L("تقرير الاستيراد", "Import report"))
        } else {
            EmptyStateView(icon: "doc.text", title: L("لا يوجد تقرير", "No report yet"), message: L("استورد قائمتك أولًا.", "Import your list first."))
        }
    }
    private func outcome(_ o: ImportReportLine.Outcome) -> String {
        switch o {
        case .added: return L("أُضيف", "Added")
        case .alreadyImported: return L("موجود", "Already there")
        case .linkedExisting: return L("رُبط بموجود", "Linked to existing")
        case .review: return L("ينتظر تأكيدك", "Needs confirmation")
        case .skipped: return L("تُخطّي", "Skipped")
        }
    }
}
