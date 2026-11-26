import WidgetKit
import SwiftUI

/// Same shape the app writes to the shared app group (see App/Services.swift › WidgetSnapshot).
struct Snapshot: Codable {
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

    static func load() -> Snapshot? {
        guard let d = UserDefaults(suiteName: "group.com.cvvlibrary.app")?.data(forKey: "snapshot") else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: d)
    }
}

struct SnapEntry: TimelineEntry { let date: Date; let snap: Snapshot? }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> SnapEntry { SnapEntry(date: Date(), snap: nil) }
    func getSnapshot(in context: Context, completion: @escaping (SnapEntry) -> Void) { completion(SnapEntry(date: Date(), snap: Snapshot.load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapEntry>) -> Void) {
        completion(Timeline(entries: [SnapEntry(date: Date(), snap: Snapshot.load())], policy: .after(Date().addingTimeInterval(3 * 3600))))
    }
}

let gold = Color(red: 0.89, green: 0.73, blue: 0.40)
let muted = Color.white.opacity(0.6)
var isArabic: Bool { Locale.preferredLanguages.first?.hasPrefix("ar") ?? true }
func T(_ ar: String, _ en: String) -> String { isArabic ? ar : en }

func icon(_ kind: String) -> String { ["movie": "film", "tv": "tv", "game": "gamecontroller", "goal": "target"][kind] ?? "sparkles" }

struct Header: View {
    let title: String, symbol: String
    var body: some View {
        HStack(spacing: 4) { Image(systemName: symbol); Text(title).lineLimit(1) }.font(.caption2.weight(.bold)).foregroundStyle(gold)
    }
}

struct EntryView: View {
    let e: Snapshot.Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) { Image(systemName: icon(e.kind)).font(.caption2).foregroundStyle(gold); Text(e.title).font(.subheadline.weight(.semibold)).lineLimit(2) }
            if !e.subtitle.isEmpty { Text(e.subtitle).font(.caption2).foregroundStyle(muted).lineLimit(2) }
            if let p = e.progress { ProgressView(value: max(0, min(1, p))).tint(gold) }
        }
    }
}

struct Empty: View {
    let text: String
    var body: some View { Text(text).font(.caption).foregroundStyle(muted) }
}

struct Base<C: View>: View {
    let title: String, symbol: String
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { Header(title: title, symbol: symbol); content; Spacer(minLength: 0) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { LinearGradient(colors: [Color(red: 0.12, green: 0.05, blue: 0.08), .black], startPoint: .topLeading, endPoint: .bottomTrailing) }
    }
}

struct PickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cvv.pick", provider: Provider()) { e in
            Base(title: T("اختيار اليوم", "Today’s Pick"), symbol: "sparkles") {
                if let p = e.snap?.todaysPick { EntryView(e: p) } else { Empty(text: T("افتح التطبيق", "Open the app")) }
            }
        }
        .configurationDisplayName("Today’s Pick").description(T("اقتراح اليوم من مكتبتك", "Today’s suggestion from your library")).supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ContinueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cvv.continue", provider: Provider()) { e in
            Base(title: T("أكمل", "Continue"), symbol: "play.circle") {
                let rows = (e.snap?.watching ?? []) + (e.snap?.playing ?? [])
                if rows.isEmpty { Empty(text: T("لا شيء قيد المتابعة", "Nothing in progress")) }
                ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, r in EntryView(e: r) }
            }
        }
        .configurationDisplayName("Continue Watching / Playing").description(T("ما تشاهده وتلعبه الآن", "What you're watching and playing")).supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct UpcomingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cvv.upcoming", provider: Provider()) { e in
            Base(title: T("قادم", "Upcoming"), symbol: "calendar.badge.clock") {
                if let ep = e.snap?.upcomingEpisode { EntryView(e: ep) }
                if let r = e.snap?.upcomingRelease { EntryView(e: r) }
                if e.snap?.upcomingEpisode == nil && e.snap?.upcomingRelease == nil { Empty(text: T("لا شيء قريب", "Nothing soon")) }
            }
        }
        .configurationDisplayName("Upcoming").description(T("الحلقة والإصدار القادم", "Next episode and release")).supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct GoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cvv.goal", provider: Provider()) { e in
            Base(title: T("هدفي", "My goal"), symbol: "target") {
                if let g = e.snap?.goal { EntryView(e: g) } else { Empty(text: T("أضف هدفًا من «يومياتي»", "Add a goal in Journal")) }
            }
        }
        .configurationDisplayName("Entertainment Goal").description(T("تقدم هدفك", "Your goal progress")).supportedFamilies([.systemSmall])
    }
}

struct RecentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cvv.recent", provider: Provider()) { e in
            Base(title: T("نشاط حديث", "Recent activity"), symbol: "clock") {
                let rows = e.snap?.recent ?? []
                if rows.isEmpty { Empty(text: T("لا نشاط بعد", "No activity yet")) }
                ForEach(Array(rows.prefix(4).enumerated()), id: \.offset) { _, r in EntryView(e: r) }
            }
        }
        .configurationDisplayName("Recent Activity").description(T("آخر ما سجّلته", "What you logged last")).supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct CVVWidgets: WidgetBundle {
    var body: some Widget {
        PickWidget()
        ContinueWidget()
        UpcomingWidget()
        GoalWidget()
        RecentWidget()
    }
}
