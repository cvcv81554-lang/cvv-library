import SwiftUI
import CVVCore

struct JournalView: View {
    @Environment(AppModel.self) private var model
    @State private var mode = 0         // 0 diary, 1 calendar, 2 summaries, 3 goals
    @State private var kind: MediaKind?
    @State private var selectedDay: String?
    @State private var showGoal = false

    var body: some View {
        let kinds = Dictionary(model.items.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
        let ev = model.events.filter { kind == nil || kinds[$0.itemID] == kind }
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text(L("اليوميات", "Diary")).tag(0); Text(L("التقويم", "Calendar")).tag(1); Text(L("الملخصات", "Summaries")).tag(2); Text(L("الأهداف", "Goals")).tag(3)
            }
            .pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 8)
            if mode != 3 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { kind = nil } label: { Chip(text: L("الكل", "All"), selected: kind == nil) }.buttonStyle(.plain)
                        ForEach(MediaKind.allCases) { k in Button { kind = k } label: { Chip(text: Theme.kindName(k, plural: true), selected: kind == k) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 8)
            }
            switch mode {
            case 0: DiaryList(events: ev, onlyDay: nil)
            case 1: calendar(ev)
            case 2: SummariesView(events: ev)
            default: goals
            }
        }
        .screenBackground()
        .sheet(isPresented: $showGoal) { GoalEditor() }
    }

    private func calendar(_ ev: [ActivityEvent]) -> some View {
        let streak = Journal.streaks(ev)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    StatTile(value: "\(streak.current)", label: L("السلسلة الحالية", "Current streak"), icon: "flame")
                    StatTile(value: "\(streak.longest)", label: L("أطول سلسلة", "Longest streak"), icon: "trophy")
                    StatTile(value: "\(Set(ev.map { Day.key($0.date) }).count)", label: L("أيام نشطة", "Active days"), icon: "calendar")
                }
                .padding(.horizontal, 16)
                Card {
                    Text(L("نشاط آخر سنة", "Last 12 months")).font(Theme.font(14, .bold))
                    Heatmap(events: ev, selected: $selectedDay)
                    Text(L("اضغط مربعًا لعرض اليوم.", "Tap a square to see that day.")).font(Theme.font(11)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 16)
                if let d = selectedDay {
                    SectionTitle(title: d)
                    DiaryList(events: ev, onlyDay: d, embedded: true)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var goals: some View {
        List {
            Button { showGoal = true } label: { Label(L("هدف جديد", "New goal"), systemImage: "plus.circle") }
            if model.goals.isEmpty { Text(L("حدد أهدافًا مثل «50 فيلمًا هذه السنة» أو «10 ساعات لعب هذا الشهر».", "Set goals like “50 movies this year” or “10 hours played this month”.")).foregroundStyle(Theme.muted) }
            ForEach(model.goals) { g in
                GoalRow(goal: g).listRowBackground(Color.clear)
                    .swipeActions { Button(role: .destructive) { model.perform { try $0.deleteGoal(g.id) } } label: { Label(L("حذف", "Delete"), systemImage: "trash") } }
            }
        }
        .scrollContentBackground(.hidden)
    }
}

/// GitHub-style activity grid (weeks as columns, oldest first).
struct Heatmap: View {
    let events: [ActivityEvent]
    @Binding var selected: String?
    var body: some View {
        let days = Journal.heatmap(events, days: 364)
        let maxC = max(1, days.map(\.count).max() ?? 1)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 3) {
                ForEach(0..<52, id: \.self) { w in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { d in
                            let i = w * 7 + d
                            if i < days.count {
                                let c = days[i].count
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(c == 0 ? Color.white.opacity(0.06) : Theme.gold.opacity(0.25 + 0.75 * Double(c) / Double(maxC)))
                                    .frame(width: 11, height: 11)
                                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(selected == days[i].day ? Color.white : .clear, lineWidth: 1))
                                    .onTapGesture { selected = days[i].day }
                                    .accessibilityLabel("\(days[i].day): \(c)")
                            }
                        }
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .defaultScrollAnchor(.trailing)
    }
}

struct DiaryList: View {
    @Environment(AppModel.self) private var model
    let events: [ActivityEvent]
    let onlyDay: String?
    var embedded = false
    var body: some View {
        let days = Journal.days(onlyDay == nil ? events : events.filter { Day.key($0.date) == onlyDay })
        let content = ForEach(days.prefix(onlyDay == nil ? 120 : 1)) { d in
            VStack(alignment: .leading, spacing: 8) {
                Text(Day.parse(d.day).map { dateText($0, style: .full) } ?? d.day).font(Theme.font(13, .bold)).foregroundStyle(Theme.gold).padding(.horizontal, 16)
                ForEach(groupEpisodes(d.events), id: \.first!.id) { group in DiaryEntry(events: group).padding(.horizontal, 16) }
            }
        }
        if embedded {
            VStack(alignment: .leading, spacing: 16) { content }
        } else if days.isEmpty {
            EmptyStateView(icon: "calendar", title: L("اليوميات فارغة", "Your journal is empty"), message: L("سجّل مشاهدة أو حلقة أو جلسة لعب لتظهر هنا.", "Log a viewing, an episode or a play session to see it here."))
            Spacer()
        } else {
            ScrollView { LazyVStack(alignment: .leading, spacing: 18) { content }.padding(.vertical, 8) }
        }
    }
    /// Consecutive episodes of the same show on the same day become one entry.
    private func groupEpisodes(_ ev: [ActivityEvent]) -> [[ActivityEvent]] {
        var out: [[ActivityEvent]] = []
        for e in ev {
            if e.kind == .episode, let last = out.last, last.first?.kind == .episode, last.first?.itemID == e.itemID { out[out.count - 1].append(e) }
            else { out.append([e]) }
        }
        return out
    }
}

struct DiaryEntry: View {
    @Environment(AppModel.self) private var model
    let events: [ActivityEvent]
    @State private var edit: ActivityEvent?
    var body: some View {
        let e = events[0]
        if let it = model.item(e.itemID) {
            NavigationLink(value: Route.item(it.id)) {
                HStack(spacing: 12) {
                    PosterView(url: it.poster, kind: it.kind, corner: 6).frame(width: 40, height: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.privateMode ? "••••" : it.displayTitle).font(Theme.font(14, .semibold)).lineLimit(1)
                        Text(describe(e, it)).font(Theme.font(12)).foregroundStyle(Theme.muted).lineLimit(2)
                        if !e.note.isEmpty { Text(e.note).font(Theme.font(12)).lineLimit(2) }
                        if !e.favoriteMoment.isEmpty { Text("★ " + e.favoriteMoment).font(Theme.font(11)).foregroundStyle(Theme.gold).lineLimit(1) }
                    }
                    Spacer()
                    if let r = it.user.rating { ScoreBadge(value: r) }
                }
                .cardStyle()
            }
            .buttonStyle(.plain)
            .contextMenu {
                if events.count == 1 { Button(L("تصحيح السجل", "Correct entry")) { edit = e } }
                Button(L("حذف", "Delete"), role: .destructive) { let ids = events.map(\.id); model.perform { try $0.removeEvents(ids) } }
            }
            .sheet(item: $edit) { ev in LogEventSheet(item: it, kind: ev.kind, existing: ev) }
        }
    }
    private func describe(_ e: ActivityEvent, _ it: MediaItem) -> String {
        switch e.kind {
        case .watch: return e.rewatch ? L("أعاد المشاهدة", "Rewatched") : L("شاهد الفيلم", "Watched")
        case .episode:
            let keys = events.compactMap(\.episodeKey).sorted()
            if keys.count == 1, let k = keys.first { return L("حلقة م\(k.season) ح\(k.number)", "Episode S\(k.season)E\(k.number)") }
            return L("\(keys.count) حلقات", "\(keys.count) episodes") + (keys.first.map { L(" (من م\($0.season)ح\($0.number))", " (from S\($0.season)E\($0.number))") } ?? "")
        case .play: return L("لعب ", "Played ") + hoursText(e.minutes ?? 0) + (e.platform.map { " · \($0)" } ?? "")
        case .complete: return L("أكمله 🎉", "Completed 🎉")
        case .note: return L("ملاحظة", "Note")
        }
    }
}

struct SummariesView: View {
    @Environment(AppModel.self) private var model
    let events: [ActivityEvent]
    @State private var period = 1  // 0 week, 1 month, 2 year
    @State private var offset = 0
    var body: some View {
        let comp: Calendar.Component = period == 0 ? .weekOfYear : period == 1 ? .month : .year
        let anchor = Day.cal.date(byAdding: comp, value: -offset, to: Date())!
        let iv = Day.cal.dateInterval(of: comp, for: anchor)!
        let s = Journal.summary(events, from: iv.start, to: iv.end)
        let f: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en"); f.calendar = Calendar(identifier: .gregorian)
            f.dateFormat = period == 2 ? "yyyy" : period == 1 ? "MMMM yyyy" : "d MMM yyyy"; return f }()
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("", selection: $period) { Text(L("أسبوعي", "Weekly")).tag(0); Text(L("شهري", "Monthly")).tag(1); Text(L("سنوي", "Yearly")).tag(2) }
                    .pickerStyle(.segmented).onChange(of: period) { _, _ in offset = 0 }
                HStack {
                    Button { offset += 1 } label: { Image(systemName: "chevron.backward") }
                    Spacer()
                    Text(f.string(from: iv.start)).font(Theme.font(16, .bold))
                    Spacer()
                    Button { offset = max(0, offset - 1) } label: { Image(systemName: "chevron.forward") }.disabled(offset == 0)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(value: "\(s.moviesWatched)", label: L("مشاهدات أفلام", "Movie viewings"), icon: "film")
                    StatTile(value: "\(s.episodes)", label: L("حلقات", "Episodes"), icon: "tv")
                    StatTile(value: hoursText(s.playMinutes), label: L("وقت اللعب", "Playtime"), icon: "gamecontroller")
                    StatTile(value: "\(s.completed)", label: L("أعمال مكتملة", "Completed"), icon: "checkmark.seal")
                    StatTile(value: "\(s.activeDays)", label: L("أيام نشطة", "Active days"), icon: "calendar")
                }
                if !s.topItemIDs.isEmpty {
                    Text(L("الأكثر حضورًا", "Most time spent")).font(Theme.font(14, .bold))
                    ForEach(s.topItemIDs, id: \.self) { id in if let it = model.item(id) { LibraryRow(item: it) } }
                }
            }
            .padding(16)
        }
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var metric = Goal.Metric.moviesWatched
    @State private var period = Goal.Period.year
    @State private var target = 50
    var body: some View {
        NavigationStack {
            Form {
                Picker(L("المقياس", "Metric"), selection: $metric) {
                    Text(L("أفلام مشاهدة", "Movies watched")).tag(Goal.Metric.moviesWatched)
                    Text(L("حلقات مشاهدة", "Episodes watched")).tag(Goal.Metric.episodesWatched)
                    Text(L("مسلسلات مكتملة", "Shows completed")).tag(Goal.Metric.showsCompleted)
                    Text(L("ألعاب مكتملة", "Games completed")).tag(Goal.Metric.gamesCompleted)
                    Text(L("ساعات لعب", "Hours played")).tag(Goal.Metric.hoursPlayed)
                    Text(L("أعمال منتهية", "Titles finished")).tag(Goal.Metric.itemsFinished)
                }
                Picker(L("الفترة", "Period"), selection: $period) {
                    Text(L("أسبوع", "Week")).tag(Goal.Period.week); Text(L("شهر", "Month")).tag(Goal.Period.month); Text(L("سنة", "Year")).tag(Goal.Period.year)
                }
                Stepper(L("الهدف: \(target)", "Target: \(target)"), value: $target, in: 1...10000)
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("هدف جديد", "New goal")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { let g = Goal(metric: metric, period: period, target: target); model.perform { try $0.upsert(g) }; dismiss() } }
            }
        }
    }
}
