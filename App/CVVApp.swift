import SwiftUI
import CVVCore

@main
struct CVVApp: App {
    @State private var model = AppModel.load()
    @Environment(\.scenePhase) private var phase

    init() { Theme.registerFonts() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.layoutDirection, model.arabic ? .rightToLeft : .leftToRight)
                .environment(\.locale, Locale(identifier: model.arabic ? "ar" : "en"))
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
                .font(Theme.font(15))
                .id(model.lang)
        }
        .onChange(of: phase) { _, p in model.scenePhase(p) }
    }
}

/// The app state. Every write goes through `Library` (CVVCore) and is saved immediately; views read the mirrored arrays.
@MainActor @Observable
final class AppModel {
    nonisolated static let dataDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("cvvLibrary", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var u = d; var rv = URLResourceValues(); rv.isExcludedFromBackup = false; try? u.setResourceValues(rv)
        return d
    }()
    nonisolated static var userImagesDir: URL { dataDir.appendingPathComponent("images", isDirectory: true) }

    let library: Library?
    let loadError: String?
    let hub = SourceHub()

    // Mirrors of the library (observed by views)
    var items: [MediaItem] = []
    var events: [ActivityEvent] = []
    var lists: [CustomList] = []
    var goals: [Goal] = []
    var intelligence = IntelligenceState()
    var schema = RatingSchema.default
    var profile: TasteProfile
    var discovery: [SourceHit] = []

    // Preferences (UserDefaults — no secrets)
    var lang: String { didSet { UserDefaults.standard.set(lang, forKey: "lang"); Lang.isArabic = lang == "ar" } }
    var privateMode: Bool { didSet { save("privateMode", privateMode); publishWidgets() } }
    var hideArtworkPref: Bool { didSet { save("hideArtwork", hideArtworkPref) } }
    var gridView: Bool { didSet { save("gridView", gridView) } }
    var lockEnabled: Bool { didSet { save("lockEnabled", lockEnabled) } }
    var availableMinutes: Int { didSet { save("availableMinutes", availableMinutes) } }
    var weeklyGameHours: Double { didSet { save("weeklyGameHours", weeklyGameHours) } }
    var exploration: Double { didSet { save("exploration", exploration) } }
    var notificationPrefs: NotificationPrefs { didSet { saveCodable("notificationPrefs", notificationPrefs); scheduleNotifications() } }
    var notificationsOn: Bool { didSet { save("notificationsOn", notificationsOn); scheduleNotifications() } }
    var sourceSettings: SourceSettings { didSet { saveCodable("sourceSettings", sourceSettings); hub.settings = sourceSettings } }
    var mood: Mood?

    // Session state
    var locked = false
    var obscured = false
    var toast: String?

    var arabic: Bool { lang == "ar" }
    var hideArtwork: Bool { privateMode && hideArtworkPref }

    private init(library: Library?, error: String?) {
        self.library = library; loadError = error
        let d = UserDefaults.standard
        lang = d.string(forKey: "lang") ?? (Locale.preferredLanguages.first?.hasPrefix("ar") == false ? "en" : "ar")
        privateMode = d.bool(forKey: "privateMode")
        hideArtworkPref = d.object(forKey: "hideArtwork") as? Bool ?? true
        gridView = d.object(forKey: "gridView") as? Bool ?? true
        lockEnabled = d.bool(forKey: "lockEnabled")
        availableMinutes = d.object(forKey: "availableMinutes") as? Int ?? 120
        weeklyGameHours = d.object(forKey: "weeklyGameHours") as? Double ?? 8
        exploration = d.object(forKey: "exploration") as? Double ?? 0.3
        notificationsOn = d.bool(forKey: "notificationsOn")
        notificationPrefs = AppModel.loadCodable("notificationPrefs") ?? NotificationPrefs()
        sourceSettings = AppModel.loadCodable("sourceSettings") ?? SourceSettings()
        profile = TasteEngine.build(items: [], events: [], state: IntelligenceState())
        Lang.isArabic = lang == "ar"
        hub.settings = sourceSettings
        locked = lockEnabled
        sync()
    }

    static func load() -> AppModel {
        // UI tests run against a fresh, throw-away library and a chosen language.
        let args = ProcessInfo.processInfo.arguments
        var dir = dataDir
        if args.contains("-uitest") {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("cvv-uitest-\(UUID().uuidString)", isDirectory: true)
            UserDefaults.standard.set(false, forKey: "lockEnabled")
            UserDefaults.standard.set(false, forKey: "privateMode")
        }
        if let i = args.firstIndex(of: "-lang"), i + 1 < args.count { UserDefaults.standard.set(args[i + 1], forKey: "lang") }
        do { return AppModel(library: Library(store: try Store(directory: dir)), error: nil) }
        catch { return AppModel(library: nil, error: error.localizedDescription) }
    }

    private func save(_ k: String, _ v: Any) { UserDefaults.standard.set(v, forKey: k) }
    private func saveCodable<T: Encodable>(_ k: String, _ v: T) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: k) }
    private static func loadCodable<T: Decodable>(_ k: String) -> T? { UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    /// Copies library state into observed properties and rebuilds the taste profile.
    func sync() {
        guard let lib = library else { return }
        items = lib.items; events = lib.events; lists = lib.lists; goals = lib.goals
        intelligence = lib.intelligence; schema = lib.schema
        discovery = lib.discoveryCache
        if !intelligence.paused { profile = lib.profile() }
        if !intelligence.paused {
            var st = lib.intelligence
            TasteEngine.updateMemory(&st, profile: profile)
            lib.intelligence = st; intelligence = st
            try? lib.saveIntelligence()
        }
        publishWidgets()
    }

    /// Runs a write, reports failures as a toast, then refreshes.
    func perform(_ success: String? = nil, _ body: (Library) throws -> Void) {
        guard let lib = library else { return }
        do { try body(lib); if let s = success { toast = s } } catch { toast = L("تعذّر الحفظ: ", "Couldn't save: ") + error.localizedDescription }
        sync()
        scheduleNotifications()
    }

    func item(_ id: String) -> MediaItem? { items.first { $0.id == id } }
    func events(for id: String) -> [ActivityEvent] { events.filter { $0.itemID == id } }
    var candidates: [MediaItem] { discovery.map { $0.stub() } }

    // MARK: Adding from a source

    func add(_ hit: SourceHit, status: TrackStatus?) async -> String? {
        do {
            let meta = try await hub.details(hit)
            let it = MediaItem(kind: hit.kind, meta: meta)
            var result: Library.AddResult?
            perform { result = try $0.add(it, status: status) }
            switch result {
            case .added(let id)?: toast = L("أُضيف إلى مكتبتك", "Added to your library"); return id
            case .duplicate(let id)?: toast = L("موجود مسبقًا في مكتبتك", "Already in your library"); return id
            case nil: return nil
            }
        } catch {
            toast = error.localizedDescription
            return nil
        }
    }

    func refreshMetadata(_ id: String) async {
        guard let it = item(id) else { return }
        do { let fresh = try await hub.refresh(it); perform(L("حُدّثت البيانات", "Metadata refreshed")) { try $0.update(fresh) } }
        catch { toast = error.localizedDescription }
    }

    func refreshDiscovery() async {
        guard let lib = library else { return }
        let seeds = profile.signals.filter { $0.value > 0.6 }.sorted { $0.value > $1.value }.map(\.item)
        let r = await hub.discover(seeds: seeds)
        if !r.hits.isEmpty { try? lib.setDiscoveryCache(r.hits); discovery = lib.discoveryCache }
        if let e = r.errors.first { toast = "\(e.key): \(e.value)" }
    }

    // MARK: Privacy, widgets, notifications

    func scenePhase(_ p: ScenePhase) {
        obscured = p != .active && privateMode
        if p == .background && lockEnabled { locked = true }
        if p == .active { scheduleNotifications() }
    }

    func publishWidgets() {
        let now = Date()
        let evBy = Dictionary(grouping: events, by: \.itemID)
        func name(_ it: MediaItem) -> String { privateMode ? "••••" : it.displayTitle }
        var s = WidgetSnapshot(privateMode: privateMode, updated: now)
        if let p = TodayPicker.pick(library: items, events: events, candidates: [], profile: profile, state: intelligence, availableMinutes: availableMinutes, mood: mood, now: now) {
            s.todaysPick = .init(title: name(p.item), subtitle: p.reasonsAr.dropFirst().first.map { arabic ? $0 : (p.reasonsEn.dropFirst().first ?? "") } ?? "", kind: p.item.kind.rawValue, progress: nil)
        }
        for it in items where it.kind == .tv && it.user.status?.isActive == true {
            let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now)
            if let n = pg.next { s.watching.append(.init(title: name(it), subtitle: L("التالي: م\(n.season) ح\(n.number)", "Next: S\(n.season)E\(n.number)"), kind: "tv", progress: pg.percent / 100)) }
        }
        for it in items where it.kind == .game && it.user.status?.isActive == true {
            s.playing.append(.init(title: name(it), subtitle: hoursText(GameTracker.totalMinutes(it, events: evBy[it.id] ?? [])), kind: "game", progress: (it.user.game?.completionPercent).map { $0 / 100 }))
        }
        let ups = items.filter { $0.kind == .tv && ($0.user.status?.isActive == true || $0.user.status == .planning) }
            .compactMap { it in TVTracker.upcoming(it.meta, today: now).first.map { (it, $0) } }.sorted { ($0.1.airDate ?? "") < ($1.1.airDate ?? "") }
        if let u = ups.first { s.upcomingEpisode = .init(title: name(u.0), subtitle: "\(u.1.airDate ?? "") · " + L("م\(u.1.season) ح\(u.1.number)", "S\(u.1.season)E\(u.1.number)"), kind: "tv", progress: nil) }
        let rel = items.filter { $0.user.status?.isPlanned == true && (Day.parse($0.meta.releaseDate) ?? .distantPast) > now }.sorted { ($0.meta.releaseDate ?? "") < ($1.meta.releaseDate ?? "") }
        if let r = rel.first { s.upcomingRelease = .init(title: name(r), subtitle: r.meta.releaseDate ?? "", kind: r.kind.rawValue, progress: nil) }
        if let g = goals.first {
            let p = Journal.progress(g, items: items, events: events, now: now)
            s.goal = .init(title: GoalText.title(g), subtitle: "\(p) / \(g.target)", kind: "goal", progress: Double(p) / Double(max(1, g.target)))
        }
        for e in events.suffix(5).reversed() { if let it = item(e.itemID) { s.recent.append(.init(title: name(it), subtitle: dateText(e.date, style: .short), kind: it.kind.rawValue, progress: nil)) } }
        WidgetPublisher.publish(s)
    }

    func scheduleNotifications() {
        guard notificationsOn else { return }
        let i = items, e = events, g = goals, p = notificationPrefs, pm = privateMode
        Task { await Notifier.reschedule(items: i, events: e, goals: g, prefs: p, privateMode: pm) }
    }

    /// Non-secret preferences included in backups.
    var exportableSettings: [String: JSONValue] {
        ["lang": .string(lang), "gridView": .bool(gridView), "availableMinutes": .int(Int64(availableMinutes)),
         "weeklyGameHours": .double(weeklyGameHours), "exploration": .double(exploration)]
    }
}

enum GoalText {
    static func title(_ g: Goal) -> String {
        let period = ["week": L("هذا الأسبوع", "this week"), "month": L("هذا الشهر", "this month"), "year": L("هذه السنة", "this year")][g.period.rawValue]!
        switch g.metric {
        case .moviesWatched: return L("أفلام \(period)", "Movies \(period)")
        case .episodesWatched: return L("حلقات \(period)", "Episodes \(period)")
        case .showsCompleted: return L("مسلسلات مكتملة \(period)", "Shows completed \(period)")
        case .gamesCompleted: return L("ألعاب مكتملة \(period)", "Games completed \(period)")
        case .hoursPlayed: return L("ساعات لعب \(period)", "Hours played \(period)")
        case .itemsFinished: return L("أعمال منتهية \(period)", "Titles finished \(period)")
        }
    }
}
