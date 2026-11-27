import SwiftUI
import CVVCore

/// Activity: the diary (grouped by month), a year heatmap with streaks, and goals.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var mode = 0
    @State private var kind: MediaKind?
    @State private var showGoal = false

    var body: some View {
        let kinds = Dictionary(model.items.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
        let ev = model.events.filter { kind == nil || kinds[$0.itemID] == kind }
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text(L("اليوميات", "Diary")).tag(0); Text(L("التقويم", "Calendar")).tag(1); Text(L("الأهداف", "Goals")).tag(2)
            }
            .pickerStyle(.segmented).padding(.horizontal, Theme.s4)
            if mode != 2 {
                Picker(L("الفئة", "Category"), selection: $kind) {
                    Text(L("الكل", "All")).tag(MediaKind?.none)
                    ForEach(MediaKind.allCases) { Text(Theme.kindName($0, plural: true)).tag(MediaKind?.some($0)) }
                }
                .pickerStyle(.segmented).padding(.horizontal, Theme.s4).padding(.top, Theme.s2)
            }
            switch mode {
            case 0: DiaryList(events: ev)
            case 1: CalendarView(events: ev)
            default: goals
            }
        }
        .padding(.top, Theme.s2)
        .screenBackground()
        .navigationTitle(L("النشاط", "Activity"))
        .sheet(isPresented: $showGoal) { GoalEditor() }
    }

    private var goals: some View {
        List {
            Button { showGoal = true } label: { Label(L("هدف جديد", "New goal"), systemImage: "plus") }
            if model.goals.isEmpty { Text(L("مثل «50 فيلمًا هذه السنة» أو «10 ساعات لعب هذا الشهر».", "Like “50 movies this year” or “10 hours played this month”.")).foregroundStyle(Theme.muted) }
            ForEach(model.goals) { g in
                GoalRow(goal: g)
                    .swipeActions { Button(role: .destructive) { model.perform { try $0.deleteGoal(g.id) } } label: { Label(L("حذف", "Delete"), systemImage: "trash") } }
            }
        }
        .plainList()
    }
}

struct GoalRow: View {
    @Environment(AppModel.self) private var model
    let goal: Goal
    var body: some View {
        let p = Journal.progress(goal, items: model.items, events: model.events)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(GoalText.title(goal)).font(Theme.font(14, .semibold))
                Spacer()
                Text("\(p) / \(goal.target)").font(Theme.font(13, .bold)).foregroundStyle(p >= goal.target ? Theme.ok : Theme.accent)
            }
            ProgressBar(value: Double(p) / Double(max(1, goal.target)), color: p >= goal.target ? Theme.ok : Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Diary grouped by month, newest first. Consecutive episodes of one show on one day collapse into one row.
struct DiaryList: View {
    @Environment(AppModel.self) private var model
    let events: [ActivityEvent]
    var body: some View {
        let months = Dictionary(grouping: events) { String(Day.key($0.date).prefix(7)) }.sorted { $0.key > $1.key }
        if events.isEmpty {
            EmptyStateView(icon: "calendar", title: L("لا نشاط بعد", "No activity yet"),
                           message: L("سجّل مشاهدة أو حلقة أو جلسة لعب لتظهر هنا. لا نضيف تواريخ من عندنا.", "Log a viewing, an episode or a play session to see it here. Dates are never invented."))
            Spacer()
        } else {
            List {
                ForEach(months.prefix(36), id: \.key) { month, evs in
                    Section(monthTitle(month)) {
                        ForEach(groups(evs.sorted { $0.date > $1.date }), id: \.first!.id) { g in
                            if let it = model.item(g[0].itemID) {
                                DiaryEntry(events: g, item: it)
                            }
                        }
                    }
                }
            }
            .plainList()
        }
    }
    private func monthTitle(_ ym: String) -> String {
        guard let d = Day.parse(ym + "-01") else { return ym }
        let f = DateFormatter(); f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "MMMM yyyy"
        return f.string(from: d)
    }
    private func groups(_ ev: [ActivityEvent]) -> [[ActivityEvent]] {
        var out: [[ActivityEvent]] = []
        for e in ev {
            if e.kind == .episode, let last = out.last, last[0].kind == .episode, last[0].itemID == e.itemID, Day.key(last[0].date) == Day.key(e.date) { out[out.count - 1].append(e) }
            else { out.append([e]) }
        }
        return out
    }
}

struct DiaryEntry: View {
    @Environment(AppModel.self) private var model
    let events: [ActivityEvent]
    let item: MediaItem
    @State private var edit: ActivityEvent?
    var body: some View {
        let e = events[0]
        HStack(spacing: Theme.s3) {
            VStack(spacing: 0) {
                Text("\(Day.cal.component(.day, from: e.date))").font(Theme.font(18, .bold))
                Text(weekday(e.date)).font(Theme.font(10)).foregroundStyle(Theme.muted)
            }
            .frame(width: 34)
            ActivityRow(event: e, item: item, count: events.count)
            if e.rewatch { Image(systemName: "arrow.counterclockwise").font(.system(size: 11)).foregroundStyle(Theme.accent).accessibilityLabel(L("إعادة", "Rewatch")) }
        }
        .contextMenu {
            if events.count == 1 { Button(L("تصحيح", "Correct")) { edit = e } }
            Button(L("حذف من اليوميات", "Delete from diary"), role: .destructive) { let ids = events.map(\.id); model.perform { try $0.removeEvents(ids) } }
        }
        .sheet(item: $edit) { ev in LogEventSheet(item: item, kind: ev.kind, existing: ev) }
    }
    private func weekday(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en"); f.dateFormat = "EEE"; return f.string(from: d)
    }
}

struct CalendarView: View {
    let events: [ActivityEvent]
    @State private var selected: String?
    var body: some View {
        let streak = Journal.streaks(events)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                HStack {
                    StatTile(value: "\(streak.current)", label: L("السلسلة الحالية", "Current streak"))
                    StatTile(value: "\(streak.longest)", label: L("أطول سلسلة", "Longest streak"))
                    StatTile(value: "\(Set(events.map { Day.key($0.date) }).count)", label: L("أيام نشطة", "Active days"))
                }
                .padding(.horizontal, Theme.s4)
                VStack(alignment: .leading, spacing: Theme.s2) {
                    SectionHeader(title: L("آخر 12 شهرًا", "Last 12 months"))
                    Heatmap(events: events, selected: $selected).padding(.horizontal, Theme.s4)
                }
                if let d = selected {
                    let dayEv = events.filter { Day.key($0.date) == d }
                    SectionHeader(title: Day.parse(d).map { dateText($0, style: .full) } ?? d)
                    if dayEv.isEmpty { Text(L("لا نشاط في هذا اليوم.", "Nothing on this day.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4) }
                    ForEach(dayEv) { e in DayEventRow(event: e).padding(.horizontal, Theme.s4) }
                }
            }
            .padding(.vertical, Theme.s3)
        }
    }
}

private struct DayEventRow: View {
    @Environment(AppModel.self) private var model
    let event: ActivityEvent
    var body: some View { if let it = model.item(event.itemID) { ActivityRow(event: event, item: it) } }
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
                                    .fill(c == 0 ? Color.white.opacity(0.06) : Theme.accent.opacity(0.25 + 0.75 * Double(c) / Double(maxC)))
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
