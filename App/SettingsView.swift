import SwiftUI
import UniformTypeIdentifiers
import CVVCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var m = model
        NavigationStack {
            Form {
                Section(L("المظهر واللغة", "Appearance & language")) {
                    Picker(L("اللغة", "Language"), selection: $m.lang) { Text("العربية").tag("ar"); Text("English").tag("en") }
                    Toggle(L("العرض الشبكي في المكتبة", "Grid view in library"), isOn: $m.gridView)
                }
                Section {
                    NavigationLink { SourcesSettings() } label: { Label(L("المصادر ومفاتيح API", "Sources & API keys"), systemImage: "antenna.radiowaves.left.and.right") }
                    NavigationLink { BackupSettings() } label: { Label(L("النسخ الاحتياطي والاستعادة", "Backup & restore"), systemImage: "externaldrive") }
                    NavigationLink { PrivacySettings() } label: { Label(L("الخصوصية والقفل", "Privacy & lock"), systemImage: "lock.shield") }
                    NavigationLink { NotificationSettings() } label: { Label(L("الإشعارات", "Notifications"), systemImage: "bell") }
                    NavigationLink { RatingSettings() } label: { Label(L("معايير التقييم وأوزانها", "Rating criteria & weights"), systemImage: "star.leadinghalf.filled") }
                }
                Section(L("قائمتي", "My list")) {
                    NavigationLink { ImportListView() } label: { Label(L("استيراد قائمتي", "Import my list"), systemImage: "square.and.arrow.down") }
                    NavigationLink { ImportReviewView() } label: { Label(L("تأكيد العناوين المعلّقة (\(model.importQueue.filter { !$0.resolved }.count))", "Confirm pending titles (\(model.importQueue.filter { !$0.resolved }.count))"), systemImage: "questionmark.circle") }
                    NavigationLink { ImportReportView() } label: { Label(L("تقرير الاستيراد", "Import report"), systemImage: "doc.text") }
                    if let u = model.upgradeBackup { Text(L("نسخة ما قبل التحديث محفوظة في «الملفات» › cvv Library › Backups: ", "Pre-upgrade backup saved in Files › cvv Library › Backups: ") + u.lastPathComponent).font(Theme.caption).foregroundStyle(Theme.muted) }
                }
                Section(L("الذكاء", "Intelligence")) {
                    Toggle(L("إيقاف التعلم مؤقتًا", "Pause learning"), isOn: Binding(get: { model.intelligence.paused }, set: { v in model.perform { lib in lib.intelligence.paused = v; try lib.saveIntelligence() } }))
                    Button(L("إعادة ضبط التعلم (لا يمس مكتبتك)", "Reset learning (library untouched)"), role: .destructive) { model.perform(L("أُعيد الضبط", "Reset")) { try $0.resetIntelligence() } }
                }
                Section(L("البيانات", "Data")) {
                    NavigationLink { StorageSettings() } label: { Label(L("التخزين والذاكرة المؤقتة", "Storage & image cache"), systemImage: "internaldrive") }
                    NavigationLink { BulkRefreshView() } label: { Label(L("تحديث بيانات المكتبة", "Refresh library metadata"), systemImage: "arrow.clockwise") }
                    NavigationLink { DiagnosticsView() } label: { Label(L("التشخيص", "Diagnostics"), systemImage: "stethoscope") }
                }
                Section { NavigationLink { AboutView() } label: { Label(L("حول التطبيق", "About"), systemImage: "info.circle") } }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("الإعدادات", "Settings")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
    }
}

// MARK: - Sources

struct SourcesSettings: View {
    @Environment(AppModel.self) private var model
    @State private var tmdb = ""
    @State private var igdbID = ""
    @State private var igdbSecret = ""
    @State private var rawg = ""
    @State private var status: [String: String] = [:]

    var body: some View {
        @Bindable var m = model
        Form {
            Section {
                Text(L("المفاتيح تُحفظ في سلسلة مفاتيح الجهاز (Keychain) فقط، ولا تدخل في أي نسخة احتياطية. يُرسَل للمصادر نص البحث ومعرّفات الأعمال فقط — لا تقييماتك ولا مكتبتك.",
                       "Keys are stored only in the device Keychain and never in backups. Sources receive only search text and title IDs — never your ratings or library."))
                    .font(Theme.font(12)).foregroundStyle(Theme.muted)
            }
            sourceSection("tmdb", "TMDB", L("أفلام ومسلسلات. مفتاح مجاني (API Key أو Read Access Token) من themoviedb.org › Settings › API.", "Movies & TV. Free API key or read-access token from themoviedb.org › Settings › API."), link: "https://www.themoviedb.org/settings/api") {
                SecureField(L("مفتاح TMDB", "TMDB key"), text: $tmdb)
            }
            sourceSection("tvmaze", "TVmaze", L("مسلسلات وحلقات وجداول عرض. لا يحتاج مفتاحًا. البيانات بترخيص CC BY-SA.", "TV shows, episodes and schedules. No key needed. Data under CC BY-SA."), link: "https://www.tvmaze.com/api") { EmptyView() }
            sourceSection("igdb", "IGDB", L("ألعاب. يحتاج Client ID و Client Secret من تطبيق Twitch (مجاني) على dev.twitch.tv.", "Games. Needs a Client ID and Secret from a free Twitch application at dev.twitch.tv."), link: "https://api-docs.igdb.com/#account-creation") {
                TextField("Client ID", text: $igdbID).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Client Secret", text: $igdbSecret)
            }
            sourceSection("rawg", "RAWG", L("ألعاب (بديل/مكمّل لـ IGDB، يضيف متوسط مدة اللعب). مفتاح مجاني من rawg.io/apidocs.", "Games (alternative/complement to IGDB; adds average playtime). Free key at rawg.io/apidocs."), link: "https://rawg.io/apidocs") {
                SecureField(L("مفتاح RAWG", "RAWG key"), text: $rawg)
            }
            sourceSection("wikidata", "Wikidata", L("العناوين العربية والأسماء البديلة، عبر معرّفات IMDb/IGDB. لا يحتاج مفتاحًا (CC0).", "Arabic titles and aliases via IMDb/IGDB IDs. No key needed (CC0)."), link: "https://www.wikidata.org") { EmptyView() }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("المصادر", "Sources"))
        .onAppear { tmdb = model.hub.tmdbKey; igdbID = model.hub.igdbID; igdbSecret = model.hub.igdbSecret; rawg = model.hub.rawgKey }
        .onDisappear(perform: saveKeys)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { saveKeys(); model.toast = L("حُفظت المفاتيح", "Keys saved") } } }
        .onChange(of: m.sourceSettings) { _, _ in }
    }

    private func saveKeys() {
        Keychain.set("tmdbKey", tmdb.trimmingCharacters(in: .whitespacesAndNewlines))
        Keychain.set("igdbClientID", igdbID.trimmingCharacters(in: .whitespacesAndNewlines))
        Keychain.set("igdbSecret", igdbSecret.trimmingCharacters(in: .whitespacesAndNewlines))
        Keychain.set("rawgKey", rawg.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func sourceSection<F: View>(_ id: String, _ name: String, _ about: String, link: String, @ViewBuilder fields: () -> F) -> some View {
        Section {
            Toggle(name, isOn: Binding(get: { model.sourceSettings.on(id) }, set: { model.sourceSettings.enabled[id] = $0 }))
            Text(about).font(Theme.font(12)).foregroundStyle(Theme.muted)
            fields()
            HStack {
                Button(L("اختبار الاتصال", "Test connection")) { saveKeys(); Task { status[id] = L("جارٍ…", "Testing…"); status[id] = await model.hub.test(id) } }
                Spacer()
                if let s = status[id] { Text(s).font(Theme.font(12)).foregroundStyle(s.hasPrefix("✗") ? Theme.warn : Theme.ok).lineLimit(2) }
            }
            if let u = URL(string: link) { Link(L("الوثائق الرسمية", "Official documentation"), destination: u).font(Theme.font(12)) }
        }
    }
}

// MARK: - Backup & restore

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupSettings: View {
    @Environment(AppModel.self) private var model
    @State private var exportDoc: BackupDocument?
    @State private var exporting = false
    @State private var encrypt = true
    @State private var password = ""
    @State private var password2 = ""
    @State private var importing = false
    @State private var pendingData: Data?
    @State private var importPassword = ""
    @State private var needsPassword = false
    @State private var plan: Backup.Plan?
    @State private var report: Backup.Report?
    @State private var error: String?
    @State private var confirmRollback = false

    var body: some View {
        Form {
            Section {
                Toggle(L("نسخة مشفّرة (AES-256-GCM)", "Encrypted backup (AES-256-GCM)"), isOn: $encrypt)
                if encrypt {
                    SecureField(L("كلمة المرور (8 أحرف على الأقل)", "Password (8+ characters)"), text: $password)
                    SecureField(L("تأكيد كلمة المرور", "Confirm password"), text: $password2)
                }
                Button { makeExport() } label: { Label(L("تصدير نسخة احتياطية", "Export backup"), systemImage: "square.and.arrow.up") }
                    .disabled(encrypt && (password.count < 8 || password != password2))
            } header: { Text(L("التصدير", "Export")) } footer: {
                Text(L("تشمل كل المكتبة والسجل والقوائم والأهداف والتقييمات وما تعلّمه المحرك. لا تشمل مفاتيح API ولا رمز الدخول. لا يمكن استعادة كلمة المرور إن نسيتها.",
                       "Includes the whole library, history, lists, goals, ratings and learned intelligence. Never includes API keys or the passcode. A forgotten password cannot be recovered."))
            }
            Section {
                Button { importing = true } label: { Label(L("استيراد نسخة احتياطية…", "Import a backup…"), systemImage: "square.and.arrow.down") }
                if model.library?.store.hasRollbackPoint == true {
                    Button(role: .destructive) { confirmRollback = true } label: {
                        Label(L("تراجع إلى ما قبل آخر استيراد", "Roll back the last import"), systemImage: "arrow.uturn.backward")
                    }
                    if let d = model.library?.store.rollbackPointDate { Text(L("نقطة الاسترجاع: \(dateText(d))", "Rollback point: \(dateText(d))")).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                }
            } header: { Text(L("الاستيراد", "Import")) } footer: {
                Text(L("الاستيراد لا يحذف شيئًا من مكتبتك: يضيف الجديد، ويدمج المتطابق مع إبقاء الأحدث، ويمنع التكرار. ترى معاينة قبل أي تغيير، وتُنشأ نقطة استرجاع تلقائيًا.",
                       "Importing never deletes anything: new items are added, matches are merged keeping the newer data, duplicates are prevented. You get a preview first, and a rollback point is created automatically."))
            }
            if let error { Section { Text(error).foregroundStyle(Theme.warn) } }
            if let r = report { Section(L("تقرير التحقق", "Verification report")) { ReportView(report: r) } }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("النسخ الاحتياطي", "Backup"))
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json, defaultFilename: "cvv-library-\(Day.key(Date()))\(encrypt ? "-encrypted" : "")") { r in
            if case .failure(let e) = r { error = e.localizedDescription } else { model.toast = L("صُدّرت النسخة", "Backup exported") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data, .plainText]) { r in
            switch r {
            case .success(let url): readImport(url)
            case .failure(let e): error = e.localizedDescription
            }
        }
        .alert(L("كلمة مرور النسخة", "Backup password"), isPresented: $needsPassword) {
            SecureField(L("كلمة المرور", "Password"), text: $importPassword)
            Button(L("فتح", "Open")) { decryptAndPlan() }
            Button(L("إلغاء", "Cancel"), role: .cancel) { pendingData = nil }
        }
        .sheet(item: Binding(get: { plan.map { PlanBox(plan: $0) } }, set: { if $0 == nil { plan = nil } })) { box in
            ImportPreview(plan: box.plan) { apply(box.plan) }
        }
        .confirmationDialog(L("إرجاع المكتبة إلى ما قبل آخر استيراد؟ أي تغيير بعد الاستيراد سيضيع.", "Restore the library to before the last import? Changes made after it will be lost."), isPresented: $confirmRollback, titleVisibility: .visible) {
            Button(L("تراجع", "Roll back"), role: .destructive) { model.perform(L("تمت الاستعادة", "Restored")) { try $0.rollback() } }
        }
    }

    private func makeExport() {
        error = nil
        guard let lib = model.library else { return }
        do {
            var data = try lib.exportBackup(settings: model.exportableSettings)
            if encrypt { data = try Backup.encrypt(data, password: password) }
            exportDoc = BackupDocument(data: data); exporting = true
        } catch { self.error = error.localizedDescription }
    }

    private func readImport(_ url: URL) {
        error = nil; report = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let d = try Data(contentsOf: url)
            if Backup.isEncrypted(d) { pendingData = d; importPassword = ""; needsPassword = true }
            else { plan = try model.library?.planImport(d) }
        } catch { self.error = error.localizedDescription }
    }

    private func decryptAndPlan() {
        guard let d = pendingData else { return }
        do { plan = try model.library?.planImport(try Backup.decrypt(d, password: importPassword)) } catch { self.error = error.localizedDescription }
        pendingData = nil; importPassword = ""
    }

    private func apply(_ p: Backup.Plan) {
        guard let lib = model.library else { return }
        do { report = try lib.applyImport(p); model.sync(); model.toast = L("اكتمل الاستيراد", "Import complete") }
        catch { self.error = error.localizedDescription }
        plan = nil
    }
}

struct PlanBox: Identifiable { let plan: Backup.Plan; var id: Int { plan.items.count &+ plan.newEvents.count &* 31 } }

struct ImportPreview: View {
    @Environment(\.dismiss) private var dismiss
    let plan: Backup.Plan
    var apply: () -> Void
    var body: some View {
        NavigationStack {
            List {
                Section(L("المعاينة", "Preview")) {
                    LabeledContent(L("عناصر جديدة", "New items"), value: "\(plan.added)")
                    LabeledContent(L("عناصر تُحدَّث (الأحدث يفوز)", "Items updated (newer wins)"), value: "\(plan.updated)")
                    LabeledContent(L("عناصر تبقى كما هي", "Items unchanged"), value: "\(plan.keptLocal + plan.identical)")
                    LabeledContent(L("سجلات نشاط جديدة", "New activity entries"), value: "\(plan.newEvents.count)")
                    LabeledContent(L("سجلات مكررة تُتجاهل", "Duplicate entries skipped"), value: "\(plan.duplicateEvents)")
                    LabeledContent(L("قوائم جديدة", "New lists"), value: "\(plan.newLists)")
                    LabeledContent(L("أهداف جديدة", "New goals"), value: "\(plan.newGoals)")
                    if plan.payload.invalid > 0 { LabeledContent(L("سجلات غير صالحة في الملف", "Invalid records in file"), value: "\(plan.payload.invalid)") }
                    if let d = plan.payload.exportedAt { LabeledContent(L("تاريخ النسخة", "Backup date"), value: dateText(d)) }
                }
                if !plan.conflicts.isEmpty {
                    Section(L("تعارضات (\(plan.conflicts.count))", "Conflicts (\(plan.conflicts.count))")) {
                        ForEach(plan.conflicts.prefix(50)) { c in
                            VStack(alignment: .leading) { Text(c.incoming.title).font(Theme.font(13, .semibold)); Text(c.conflict ?? "").font(Theme.font(12)).foregroundStyle(Theme.muted) }
                        }
                    }
                }
                Section { Text(L("لن يُحذف أي شيء. ستُنشأ نقطة استرجاع قبل الكتابة.", "Nothing will be deleted. A rollback point is created before writing.")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("استيراد", "Import")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("استيراد", "Import")) { apply(); dismiss() } }
            }
        }
    }
}

struct ReportView: View {
    let report: Backup.Report
    var body: some View {
        Label(report.ok ? L("تم التحقق: لم يضع شيء", "Verified: nothing was lost") : L("تحذير: راجع التفاصيل", "Warning: review the details"),
              systemImage: report.ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill").foregroundStyle(report.ok ? Theme.ok : Theme.warn)
        LabeledContent(L("العناصر", "Items"), value: "\(report.itemsBefore) → \(report.itemsAfter)")
        LabeledContent(L("سجلات النشاط", "Activity"), value: "\(report.eventsBefore) → \(report.eventsAfter)")
        LabeledContent(L("القوائم", "Lists"), value: "\(report.listsBefore) → \(report.listsAfter)")
        LabeledContent(L("أُضيف / حُدّث / بقي", "Added / updated / kept"), value: "\(report.added) / \(report.updated) / \(report.unchanged)")
        if !report.missing.isEmpty { Text(L("مفقود بعد الاستيراد: ", "Missing after import: ") + report.missing.joined(separator: "، ")).foregroundStyle(Theme.warn) }
        if !report.lostLocal.isEmpty { Text(L("عناصر محلية اختفت: ", "Local items gone: ") + report.lostLocal.joined(separator: "، ")).foregroundStyle(Theme.warn) }
        if !report.ratingMismatches.isEmpty { Text(L("تقييمات غير متطابقة: ", "Rating mismatches: ") + report.ratingMismatches.joined(separator: "، ")).foregroundStyle(Theme.warn) }
    }
}

// MARK: - Privacy

struct PrivacySettings: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var code2 = ""
    @State private var hasCode = Privacy.hasPasscode
    var body: some View {
        @Bindable var m = model
        Form {
            Section {
                Toggle(L("الوضع الخاص", "Private mode"), isOn: $m.privateMode)
                Toggle(L("إخفاء الصور في الوضع الخاص", "Hide artwork in private mode"), isOn: $m.hideArtworkPref)
            } footer: { Text(L("الوضع الخاص يخفي العناوين والصور (حسب الإعداد) في التطبيق والويدجت والإشعارات، ويغطي التطبيق في مبدّل التطبيقات.", "Private mode hides titles and (optionally) artwork in the app, widgets and notifications, and covers the app in the app switcher.")) }
            Section {
                Toggle(L("قفل التطبيق", "Lock the app"), isOn: Binding(get: { model.lockEnabled }, set: { v in
                    if v { Task { if await Privacy.biometric(reason: L("تفعيل القفل", "Enable the lock")) || Privacy.hasPasscode { model.lockEnabled = true } else { model.toast = L("عيّن رمزًا أو فعّل Face ID أولًا", "Set a passcode or enable Face ID first") } } }
                    else { model.lockEnabled = false }
                }))
                Text(L("يُفتح بـ Face ID / Touch ID / رمز الجهاز، أو برمز خاص بالتطبيق.", "Unlocks with Face ID / Touch ID / device passcode, or an app passcode.")).font(Theme.font(12)).foregroundStyle(Theme.muted)
            }
            Section(L("رمز التطبيق (اختياري)", "App passcode (optional)")) {
                SecureField(L("رمز جديد (4 أرقام أو أكثر)", "New passcode (4+ digits)"), text: $code).keyboardType(.numberPad)
                SecureField(L("تأكيد", "Confirm"), text: $code2).keyboardType(.numberPad)
                Button(L("حفظ الرمز", "Save passcode")) { Privacy.setPasscode(code); hasCode = Privacy.hasPasscode; code = ""; code2 = ""; model.toast = L("حُفظ الرمز", "Passcode saved") }
                    .disabled(code.count < 4 || code != code2)
                if hasCode { Button(L("إزالة الرمز", "Remove passcode"), role: .destructive) { Privacy.setPasscode(nil); hasCode = false } }
            }
            Section(L("البيانات", "Data")) {
                Text(L("• كل بياناتك محفوظة على هذا الجهاز فقط.\n• لا حساب، لا خادم، لا تحليلات ولا تتبّع.\n• التحليل الذكي يجري محليًا.\n• المصادر الخارجية تتلقى نص البحث ومعرّفات الأعمال فقط.",
                       "• All your data stays on this device.\n• No account, no server, no analytics, no tracking.\n• Intelligence runs locally.\n• External sources receive only search text and title IDs."))
                    .font(Theme.font(13))
            }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("الخصوصية", "Privacy"))
    }
}

// MARK: - Notifications

struct NotificationSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var m = model
        Form {
            Section {
                Toggle(L("تفعيل الإشعارات المحلية", "Enable local notifications"), isOn: Binding(get: { model.notificationsOn }, set: { v in
                    if v { Task { if await Notifier.requestPermission() { model.notificationsOn = true } else { model.toast = L("اسمح بالإشعارات من إعدادات iOS", "Allow notifications in iOS Settings") } } }
                    else { model.notificationsOn = false; Task { await Notifier.reschedule(items: [], events: [], goals: [], prefs: NotificationPrefs(episodes: false, movieReleases: false, gameReleases: false, continueWatching: false, backlog: false, goals: false, streak: false), privateMode: true) } }
                }))
            } footer: { Text(L("كل الإشعارات محلية على جهازك، بحد أقصى 50 مجدولة.", "All notifications are local to your device, capped at 50 scheduled.")) }
            if model.notificationsOn {
                Section(L("الأنواع", "Types")) {
                    Toggle(L("حلقات جديدة", "New episodes"), isOn: $m.notificationPrefs.episodes)
                    Toggle(L("أفلام قادمة", "Upcoming movies"), isOn: $m.notificationPrefs.movieReleases)
                    Toggle(L("ألعاب قادمة", "Upcoming games"), isOn: $m.notificationPrefs.gameReleases)
                    Toggle(L("تذكير بإكمال المشاهدة/اللعب", "Continue watching/playing"), isOn: $m.notificationPrefs.continueWatching)
                    Toggle(L("تذكير أسبوعي بقائمة الانتظار", "Weekly backlog reminder"), isOn: $m.notificationPrefs.backlog)
                    Toggle(L("الأهداف", "Goals"), isOn: $m.notificationPrefs.goals)
                    Toggle(L("سلسلة الأيام", "Daily streak"), isOn: $m.notificationPrefs.streak)
                }
            }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("الإشعارات", "Notifications"))
    }
}

// MARK: - Rating criteria

struct RatingSettings: View {
    @Environment(AppModel.self) private var model
    @State private var kind: MediaKind = .game
    @State private var schema = RatingSchema.default
    @State private var newName = ""
    var body: some View {
        Form {
            Picker("", selection: $kind) { ForEach(MediaKind.allCases) { Text(Theme.kindName($0, plural: true)).tag($0) } }.pickerStyle(.segmented)
            Section {
                ForEach(schema.criteria(kind).indices, id: \.self) { i in
                    let c = schema.criteria(kind)[i]
                    VStack(alignment: .leading) {
                        TextField(L("الاسم", "Name"), text: Binding(get: { Lang.isArabic ? c.nameAr : c.name }, set: { v in var list = schema.criteria(kind); if Lang.isArabic { list[i].nameAr = v } else { list[i].name = v }; schema.set(kind, list) }))
                            .font(Theme.font(14, .semibold))
                        Stepper(L("الوزن ×\(fmt1(c.weight))", "Weight ×\(fmt1(c.weight))"), value: Binding(get: { c.weight }, set: { v in var list = schema.criteria(kind); list[i].weight = v; schema.set(kind, list) }), in: 0...5, step: 0.5)
                    }
                }
                .onDelete { idx in var list = schema.criteria(kind); list.remove(atOffsets: idx); schema.set(kind, list) }
                HStack {
                    TextField(L("معيار جديد", "New criterion"), text: $newName)
                    Button(L("أضف", "Add")) {
                        var list = schema.criteria(kind)
                        list.append(Criterion(id: "c" + String(UUID().uuidString.prefix(8)), name: newName, nameAr: newName))
                        schema.set(kind, list); newName = ""
                    }.disabled(newName.isEmpty)
                }
            } footer: { Text(L("تغيير الأوزان لا يعيد كتابة تقييماتك السابقة؛ يظهر الناتج الجديد بجانبها مُعلَّمًا كإعادة حساب.", "Changing weights never rewrites past ratings; the recalculated score is shown beside them, marked as such.")) }
            Button(L("استعادة الافتراضي لهذه الفئة", "Restore defaults for this category")) { schema.set(kind, RatingSchema.default.criteria(kind)) }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("معايير التقييم", "Rating criteria"))
        .onAppear { schema = model.schema }
        .onDisappear { let s = schema; model.perform { lib in lib.schema = s; try lib.saveSchema() } }
    }
}

// MARK: - Storage, bulk refresh, diagnostics, about

struct StorageSettings: View {
    @Environment(AppModel.self) private var model
    @State private var cacheBytes: Int64 = 0
    var body: some View {
        Form {
            LabeledContent(L("قاعدة البيانات", "Database"), value: ByteCountFormatter.string(fromByteCount: model.library?.store.databaseBytes ?? 0, countStyle: .file))
            LabeledContent(L("ذاكرة الصور المؤقتة", "Image cache"), value: ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))
            Button(L("مسح ذاكرة الصور", "Clear image cache")) { Task { await ImageCache.shared.clear(); cacheBytes = await ImageCache.shared.bytes() } }
            Text(L("مسح الذاكرة المؤقتة لا يمس مكتبتك؛ الصور تُحمَّل من جديد عند الحاجة.", "Clearing the cache doesn't touch your library; images reload when needed.")).font(Theme.font(12)).foregroundStyle(Theme.muted)
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("التخزين", "Storage"))
        .task { cacheBytes = await ImageCache.shared.bytes() }
    }
}

struct BulkRefreshView: View {
    @Environment(AppModel.self) private var model
    @State private var running = false
    @State private var done = 0
    @State private var failed = 0
    @State private var total = 0
    var body: some View {
        Form {
            Text(L("يحدّث البيانات العامة لكل عنصر مرتبط بمصدر. تقييماتك وملاحظاتك وسجلك والحقول التي عدّلتها يدويًا لا تتغير.", "Refreshes metadata for every item linked to a source. Your ratings, notes, history and hand-edited fields are untouched.")).font(Theme.font(13))
            if running || done > 0 {
                ProgressView(value: Double(done + failed), total: Double(max(total, 1)))
                Text(L("تم \(done) · فشل \(failed) · من \(total)", "Done \(done) · failed \(failed) · of \(total)")).font(Theme.font(12))
            }
            Button(running ? L("جارٍ…", "Running…") : L("ابدأ", "Start")) { Task { await run() } }.disabled(running)
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("تحديث البيانات", "Refresh metadata"))
    }
    private func run() async {
        running = true; done = 0; failed = 0
        let items = model.items.filter { !$0.meta.sources.isEmpty }
        total = items.count
        for it in items {
            do { let fresh = try await model.hub.refresh(it); model.perform { try $0.update(fresh) }; done += 1 } catch { failed += 1 }
        }
        running = false
    }
}

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @State private var check: String?
    var body: some View {
        Form {
            Section(L("المكتبة", "Library")) {
                LabeledContent(L("العناصر", "Items"), value: "\(model.items.count)")
                LabeledContent(L("سجلات النشاط", "Activity entries"), value: "\(model.events.count)")
                LabeledContent(L("القوائم", "Lists"), value: "\(model.lists.count)")
                LabeledContent(L("إشارات التعلم", "Learning signals"), value: "\(model.taste.itemCount)")
                LabeledContent(L("عناصر بترتيب شخصي", "Items with a personal order"), value: "\(model.items.filter { $0.user.position != nil }.count)")
                LabeledContent(L("ملاحظات التوصيات", "Recommendation feedback"), value: "\(model.intelligence.feedback.count)")
                LabeledContent(L("إصدار المخطط", "Schema version"), value: "\(Store.schemaVersion)")
            }
            Section(L("المصادر", "Sources")) {
                ForEach(["tmdb", "tvmaze", "igdb", "rawg", "wikidata"], id: \.self) { s in
                    LabeledContent(s.uppercased(), value: model.sourceSettings.on(s) ? L("مفعّل", "Enabled") : L("معطّل", "Disabled"))
                }
            }
            Section {
                Button(L("فحص سلامة البيانات", "Check data integrity")) { runCheck() }
                if let check { Text(check).font(Theme.font(12)) }
            }
            Section(L("الإصدار", "Version")) {
                LabeledContent(L("التطبيق", "App"), value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?") + ")")
                LabeledContent("iOS", value: UIDevice.current.systemVersion)
            }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("التشخيص", "Diagnostics"))
    }
    private func runCheck() {
        guard let lib = model.library else { return }
        let raw = lib.store.rawDocuments("items").count, decoded = lib.store.loadItems().count
        let evRaw = lib.store.rawDocuments("events").count, evDec = lib.store.loadEvents().count
        let ids = Set(lib.items.map(\.id))
        let orphans = lib.events.filter { !ids.contains($0.itemID) }.count
        let dup = Duplicates.groups(lib.items).count
        check = L("عناصر: \(decoded)/\(raw) قُرئت · نشاط: \(evDec)/\(evRaw) · نشاط بلا عنصر: \(orphans) · مجموعات مكررة محتملة: \(dup)",
                  "Items: \(decoded)/\(raw) readable · activity: \(evDec)/\(evRaw) · orphan activity: \(orphans) · likely duplicate groups: \(dup)")
    }
}

struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Text("cvv").font(Theme.font(40, .bold)).foregroundStyle(Theme.goldGradient)
                    Text("Library").font(Theme.font(16, .medium)).foregroundStyle(Theme.muted)
                    Text(L("مكتبتك الشخصية للأفلام والمسلسلات والألعاب، بذكاء يعمل على جهازك.", "Your personal library of movies, shows and games, with intelligence that runs on your device.")).font(Theme.font(13)).multilineTextAlignment(.center).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            Section(L("المصادر والإسناد", "Sources & attribution")) {
                Text(TMDB.attribution).font(Theme.font(12))
                Text(TVmaze.attribution).font(Theme.font(12))
                Text("Game data from IGDB.com (Twitch).").font(Theme.font(12))
                Link(RAWG.attribution, destination: URL(string: "https://rawg.io")!).font(Theme.font(12))
                Text(Wikidata.attribution).font(Theme.font(12))
            }
            Section(L("الخط", "Font")) { Text("IBM Plex Sans Arabic — SIL Open Font License 1.1").font(Theme.font(12)) }
        }
        .scrollContentBackground(.hidden).screenBackground()
        .navigationTitle(L("حول", "About"))
    }
}
