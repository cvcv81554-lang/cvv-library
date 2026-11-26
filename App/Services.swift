import SwiftUI
import Security
import CryptoKit
import CommonCrypto
import LocalAuthentication
import UserNotifications
import WidgetKit
import CVVCore

// MARK: - Keychain (API credentials and the passcode hash live only here — never in backups or the database)

enum Keychain {
    static let service = "com.cvvlibrary.app"
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    @discardableResult
    static func set(_ key: String, _ value: String?) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let v = value, !v.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(v.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

// MARK: - Images (disk + memory cache; only official source hosts load automatically)

actor ImageCache {
    static let shared = ImageCache()
    private let mem = NSCache<NSString, UIImage>()
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    static let trustedHosts = ["image.tmdb.org", "static.tvmaze.com", "images.igdb.com", "media.rawg.io", "upload.wikimedia.org"]
    nonisolated static func isTrusted(_ u: URL) -> Bool {
        guard u.scheme == "https", let h = u.host?.lowercased() else { return false }
        return trustedHosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    func key(_ url: String) -> String { SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined() }

    func image(_ url: String) async -> UIImage? {
        if let m = mem.object(forKey: url as NSString) { return m }
        let file = dir.appendingPathComponent(key(url))
        if let d = try? Data(contentsOf: file), let img = UIImage(data: d) { mem.setObject(img, forKey: url as NSString); return img }
        if url.hasPrefix("file:") {
            let local = AppModel.userImagesDir.appendingPathComponent(String(url.dropFirst(5)))
            return UIImage(contentsOfFile: local.path)
        }
        guard let u = URL(string: url), ImageCache.isTrusted(u) else { return nil }
        if let t = inflight[url] { return await t.value }
        let t = Task<UIImage?, Never> {
            guard let res = try? await URLSession.shared.data(from: u), (res.1 as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: res.0) else { return nil }
            try? res.0.write(to: file, options: .atomic)
            return img
        }
        inflight[url] = t
        let img = await t.value
        inflight[url] = nil
        if let img { mem.setObject(img, forKey: url as NSString) }
        return img
    }

    func clear() { mem.removeAllObjects(); try? FileManager.default.removeItem(at: dir); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    func bytes() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

struct PosterView: View {
    @Environment(AppModel.self) private var model
    let url: String?
    var kind: MediaKind = .movie
    var corner: CGFloat = 10
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image, !model.hideArtwork {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Theme.raised, Theme.charcoal], startPoint: .top, endPoint: .bottom)
                Image(systemName: model.hideArtwork ? "eye.slash" : Theme.kindIcon(kind)).font(.system(size: 22)).foregroundStyle(Theme.faint)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .task(id: url) {
            image = nil
            if let url, !model.hideArtwork { image = await ImageCache.shared.image(url) }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Sources hub (search, details, refresh, discovery)

struct SourceSettings: Codable, Equatable {
    var enabled: [String: Bool] = ["tmdb": true, "tvmaze": true, "igdb": true, "rawg": true, "wikidata": true]
    func on(_ s: String) -> Bool { enabled[s] ?? true }
}

@MainActor
final class SourceHub {
    let transport = URLSessionTransport()
    let igdbCache = IGDBTokenCache()
    var settings = SourceSettings()

    var tmdbKey: String { Keychain.get("tmdbKey") ?? "" }
    var rawgKey: String { Keychain.get("rawgKey") ?? "" }
    var igdbID: String { Keychain.get("igdbClientID") ?? "" }
    var igdbSecret: String { Keychain.get("igdbSecret") ?? "" }

    var tmdb: TMDB? { settings.on("tmdb") && !tmdbKey.isEmpty ? TMDB(key: tmdbKey, transport: transport) : nil }
    var tvmaze: TVmaze? { settings.on("tvmaze") ? TVmaze(transport: transport) : nil }
    var igdb: IGDB? { settings.on("igdb") && !igdbID.isEmpty && !igdbSecret.isEmpty ? IGDB(clientID: igdbID, secret: igdbSecret, transport: transport, cache: igdbCache) : nil }
    var rawg: RAWG? { settings.on("rawg") && !rawgKey.isEmpty ? RAWG(key: rawgKey, transport: transport) : nil }
    var wikidata: Wikidata? { settings.on("wikidata") ? Wikidata(transport: transport) : nil }

    struct SearchResult { var hits: [SourceHit] = []; var errors: [String: String] = [:] }

    /// Searches every enabled source that fits the kind. Only the query text is sent — never library data.
    func search(_ q: String, kind: MediaKind?) async -> SearchResult {
        var r = SearchResult()
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return r }
        let lang = Lang.isArabic ? "ar" : "en-US"
        if kind != .game {
            if let t = tmdb { do { r.hits += try await t.search(q, language: lang).filter { kind == nil || $0.kind == kind } } catch { r.errors["TMDB"] = error.localizedDescription } }
            if (kind == .tv || kind == nil), tmdb == nil, let tv = tvmaze { do { r.hits += try await tv.search(q) } catch { r.errors["TVmaze"] = error.localizedDescription } }
        }
        if kind == nil || kind == .game {
            if let g = igdb { do { r.hits += try await g.search(q) } catch { r.errors["IGDB"] = error.localizedDescription } }
            else if let rw = rawg { do { r.hits += try await rw.search(q) } catch { r.errors["RAWG"] = error.localizedDescription } }
        }
        return r
    }

    /// Full metadata for a hit, enriched with an Arabic title from Wikidata when available.
    func details(_ h: SourceHit) async throws -> Metadata {
        var m: Metadata
        switch h.source {
        case "tmdb": guard let t = tmdb else { throw SourceError.missingCredentials("TMDB") }; m = try await t.details(h.kind, id: h.sourceID)
        case "tvmaze": guard let t = tvmaze else { throw SourceError.missingCredentials("TVmaze") }; m = try await t.details(id: h.sourceID)
        case "igdb": guard let g = igdb else { throw SourceError.missingCredentials("IGDB") }; m = try await g.details(id: h.sourceID)
        case "rawg": guard let r = rawg else { throw SourceError.missingCredentials("RAWG") }; m = try await r.details(id: h.sourceID)
        default: throw SourceError.notFound
        }
        // A TMDB show without episode lists: borrow them from TVmaze by IMDb ID.
        if h.kind == .tv, m.allEpisodes.isEmpty, let imdb = m.ids["imdb"], let tv = tvmaze, let id = try? await tv.lookup(imdb: imdb),
           let tm = try? await tv.details(id: id) { m = MetadataMerge.fillGaps(m, with: tm) }
        // RAWG/IGDB complement each other (time to beat, tags).
        if h.source == "igdb", let r = rawg, let hit = try? await r.search(h.title).first(where: { $0.year == h.year }), let rm = try? await r.details(id: hit.sourceID) {
            m = MetadataMerge.fillGaps(m, with: rm)
        }
        if let w = wikidata { m = await w.enrich(m, kind: h.kind) }
        return m
    }

    /// Refresh an item's metadata from the source it came from (user edits and personal data are untouched).
    func refresh(_ it: MediaItem) async throws -> MediaItem {
        let order = ["tmdb", "igdb", "tvmaze", "rawg"]
        guard let src = order.first(where: { it.meta.ids[$0] != nil }), let id = it.meta.ids[src] else { throw SourceError.notFound }
        let fresh = try await details(SourceHit(source: src, sourceID: id, kind: it.kind, title: it.meta.title, year: it.year))
        var out = it
        out.meta = MetadataMerge.refresh(it.meta, with: fresh)
        return out
    }

    /// Candidates for Discover: recommendations seeded by the user's favorites, plus trending, top-rated and upcoming.
    func discover(seeds: [MediaItem]) async -> SearchResult {
        var r = SearchResult()
        if let t = tmdb {
            for s in seeds.filter({ $0.kind != .game && $0.meta.ids["tmdb"] != nil }).prefix(8) {
                if let h = try? await t.recommendations(s.kind, id: s.meta.ids["tmdb"]!) { r.hits += h }
            }
            for k in [MediaKind.movie, .tv] {
                do { r.hits += try await t.trending(k); r.hits += try await t.topRated(k) } catch { r.errors["TMDB"] = error.localizedDescription }
            }
            if let up = try? await t.upcomingMovies() { r.hits += up }
        }
        if let g = igdb {
            for s in seeds.filter({ $0.kind == .game && $0.meta.ids["igdb"] != nil }).prefix(6) {
                if let h = try? await g.similar(to: s.meta.ids["igdb"]!) { r.hits += h }
            }
            do { r.hits += try await g.topRated(); r.hits += try await g.upcoming() } catch { r.errors["IGDB"] = error.localizedDescription }
        }
        return r
    }

    /// "Test connection" in Settings.
    func test(_ source: String) async -> String {
        do {
            switch source {
            case "tmdb": guard let t = tmdb else { return L("لا يوجد مفتاح", "No key") }; let n = try await t.search("Inception").count; return L("متصل ✓ (\(n) نتيجة)", "Connected ✓ (\(n) results)")
            case "tvmaze": guard let t = tvmaze else { return L("معطّل", "Disabled") }; let n = try await t.search("Friends").count; return L("متصل ✓ (\(n) نتيجة)", "Connected ✓ (\(n) results)")
            case "igdb": guard let g = igdb else { return L("لا توجد بيانات اعتماد", "No credentials") }; let n = try await g.search("Zelda").count; return L("متصل ✓ (\(n) نتيجة)", "Connected ✓ (\(n) results)")
            case "rawg": guard let r = rawg else { return L("لا يوجد مفتاح", "No key") }; let n = try await r.search("Zelda").count; return L("متصل ✓ (\(n) نتيجة)", "Connected ✓ (\(n) results)")
            case "wikidata": guard let w = wikidata else { return L("معطّل", "Disabled") }; let q = try await w.entity(property: "P345", value: "tt0903747"); return q != nil ? L("متصل ✓", "Connected ✓") : L("لا نتيجة", "No result")
            default: return "?"
            }
        } catch { return "✗ " + error.localizedDescription }
    }
}

// MARK: - Privacy: passcode (PBKDF2 hash in Keychain) + Face ID / device authentication

enum Privacy {
    static func hash(_ code: String, salt: Data) -> String {
        var key = [UInt8](repeating: 0, count: 32)
        let pw = Array(code.utf8)
        _ = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { Int8(bitPattern: $0) }, pw.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 150_000, &key, 32)
        }
        return Data(key).base64EncodedString()
    }
    static func setPasscode(_ code: String?) {
        guard let code, code.count >= 4 else { Keychain.set("passcode", nil); return }
        var salt = Data(count: 16); _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        Keychain.set("passcode", salt.base64EncodedString() + ":" + hash(code, salt: salt))
    }
    static var hasPasscode: Bool { Keychain.get("passcode") != nil }
    static func check(_ code: String) -> Bool {
        guard let v = Keychain.get("passcode"), let i = v.firstIndex(of: ":"), let salt = Data(base64Encoded: String(v[..<i])) else { return false }
        return hash(code, salt: salt) == String(v[v.index(after: i)...])
    }
    static func biometric(reason: String) async -> Bool {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { return false }
        return (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

// MARK: - Local notifications (opt-in, configurable, capped)

struct NotificationPrefs: Codable, Equatable {
    var episodes = true, movieReleases = true, gameReleases = true, continueWatching = true, backlog = false, goals = true, streak = false
}

enum Notifier {
    static let prefix = "cvv."
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuilds all pending reminders from current data. Max ~50 so iOS's 64 limit is never hit.
    static func reschedule(items: [MediaItem], events: [ActivityEvent], goals: [Goal], prefs: NotificationPrefs, privateMode: Bool, now: Date = Date()) async {
        let c = UNUserNotificationCenter.current()
        let settings = await c.notificationSettings()
        let pending = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        c.removePendingNotificationRequests(withIdentifiers: pending)
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        var reqs: [UNNotificationRequest] = []
        func title(_ it: MediaItem) -> String { privateMode ? L("عنصر في مكتبتك", "An item in your library") : it.displayTitle }
        func at(_ day: Date, hour: Int) -> DateComponents { var d = Day.cal.dateComponents([.year, .month, .day], from: day); d.hour = hour; return d }
        func add(_ id: String, _ t: String, _ b: String, _ comps: DateComponents) {
            let n = UNMutableNotificationContent(); n.title = t; n.body = b; n.sound = .default
            reqs.append(UNNotificationRequest(identifier: prefix + id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
        let horizon = now.addingTimeInterval(45 * 86400)
        if prefs.episodes {
            for it in items where it.kind == .tv && (it.user.status?.isActive == true || it.user.status == .planning || it.user.status == .onHold) {
                for e in TVTracker.upcoming(it.meta, today: now).prefix(2) {
                    guard let d = Day.parse(e.airDate), d < horizon else { continue }
                    add("ep.\(it.id).\(e.key)", L("حلقة جديدة", "New episode"), "\(title(it)) — " + L("م\(e.season) ح\(e.number)", "S\(e.season)E\(e.number)"), at(d, hour: 18))
                }
            }
        }
        for it in items where it.user.status?.isPlanned == true {
            guard let d = Day.parse(it.meta.releaseDate), d > now, d < horizon else { continue }
            if (it.kind == .movie && prefs.movieReleases) || (it.kind == .game && prefs.gameReleases) {
                add("rel.\(it.id)", it.kind == .movie ? L("فيلم يصدر اليوم", "Movie out today") : L("لعبة تصدر اليوم", "Game out today"), title(it), at(d, hour: 10))
            }
        }
        if prefs.continueWatching {
            let last = Dictionary(grouping: events, by: \.itemID).mapValues { $0.map(\.date).max()! }
            for it in items where it.user.status == .watching || it.user.status == .playing {
                if let l = last[it.id], now.timeIntervalSince(l) > 7 * 86400 {
                    add("cont.\(it.id)", L("أكمل من حيث توقفت", "Pick up where you left off"), title(it), at(now.addingTimeInterval(86400), hour: 20))
                }
            }
        }
        if prefs.backlog {
            var comps = DateComponents(); comps.weekday = 6; comps.hour = 20   // Friday evening
            let n = UNMutableNotificationContent(); n.title = L("قائمة الانتظار", "Your backlog"); n.body = L("افتح «اكتشف» لترى ما يناسب وقتك هذا الأسبوع.", "Open Discover to see what fits your week.")
            reqs.append(UNNotificationRequest(identifier: prefix + "backlog", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
        if prefs.goals, !goals.isEmpty {
            var comps = DateComponents(); comps.weekday = 7; comps.hour = 11  // Saturday
            let n = UNMutableNotificationContent(); n.title = L("أهدافك", "Your goals"); n.body = L("راجع تقدمك في «يومياتي».", "Check your progress in Journal.")
            reqs.append(UNNotificationRequest(identifier: prefix + "goals", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
        if prefs.streak {
            let today = Day.key(now)
            if !events.contains(where: { Day.key($0.date) == today }) {
                add("streak", L("حافظ على سلسلتك", "Keep your streak"), L("لم تسجّل نشاطًا اليوم بعد.", "Nothing logged today yet."), at(now, hour: 21))
            }
        }
        for r in reqs.prefix(50) { try? await c.add(r) }
    }
}

// MARK: - Widget snapshot (shared through the app group; titles hidden in private mode)

struct WidgetSnapshot: Codable {
    struct Entry: Codable { var title: String; var subtitle: String; var kind: String; var progress: Double? }
    var todaysPick: Entry?
    var watching: [Entry] = []
    var playing: [Entry] = []
    var upcomingEpisode: Entry?
    var upcomingRelease: Entry?
    var goal: Entry?
    var recent: [Entry] = []
    var privateMode = false
    var updated = Date()
    static let group = "group.com.cvvlibrary.app"
}

enum WidgetPublisher {
    static func publish(_ s: WidgetSnapshot) {
        guard let d = UserDefaults(suiteName: WidgetSnapshot.group), let data = try? JSONEncoder().encode(s) else { return }
        d.set(data, forKey: "snapshot")
        WidgetCenter.shared.reloadAllTimelines()
    }
}
