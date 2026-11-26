import SwiftUI
import CVVCore

struct PosterCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var width: CGFloat = 112
    var caption: String? = nil
    var progress: Double? = nil
    var predicted: Double? = nil

    var body: some View {
        NavigationLink(value: Route.item(item.id)) {
            VStack(alignment: .leading, spacing: 6) {
                PosterView(url: item.poster, kind: item.kind)
                    .frame(width: width, height: width * 1.5)
                    .overlay(alignment: .topLeading) {
                        if let r = item.user.rating { ScoreBadge(value: r).padding(5) }
                        else if let p = predicted { ScoreBadge(value: p, predicted: true).padding(5) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if item.user.favorite { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(Theme.wine).padding(6).background(.black.opacity(0.6), in: Circle()).padding(4) }
                    }
                if let progress { ProgressBar(value: progress).frame(width: width) }
                Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(13, .semibold)).lineLimit(2).frame(width: width, alignment: .leading)
                if let caption { Text(caption).font(Theme.font(11)).foregroundStyle(Theme.muted).lineLimit(1).frame(width: width, alignment: .leading) }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { ItemQuickActions(item: item) }
        .accessibilityElement(children: .combine)
    }
}

/// Long-press actions available on any poster (quick logging from anywhere).
struct ItemQuickActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        if item.id.hasPrefix("cand-") {
            EmptyView()
        } else {
            Button { model.perform(L("سُجّلت المشاهدة", "Viewing logged")) { try $0.logViewing(item.id, date: Date()) } } label: { Label(L("سجّل مشاهدة اليوم", "Log a viewing today"), systemImage: "eye") }
                .disabled(item.kind != .movie)
            if item.kind == .tv, let next = TVTracker.progress(item.meta, events: model.events(for: item.id)).next {
                Button { model.perform(L("سُجّلت الحلقة", "Episode logged")) { try $0.setEpisode(item.id, next, watched: true) } } label: {
                    Label(L("شاهدت م\(next.season) ح\(next.number)", "Watched S\(next.season)E\(next.number)"), systemImage: "checkmark.circle")
                }
            }
            Button { model.perform { try $0.mutate(item.id) { $0.user.favorite.toggle() } } } label: {
                Label(item.user.favorite ? L("إزالة من المفضلة", "Remove favorite") : L("أضف للمفضلة", "Favorite"), systemImage: item.user.favorite ? "heart.slash" : "heart")
            }
            Menu(L("الحالة", "Status")) {
                ForEach(TrackStatus.options(for: item.kind), id: \.self) { s in
                    Button(s.label) { model.perform { try $0.setStatus(item.id, s) } }
                }
            }
        }
    }
}

struct Shelf<Content: View>: View {
    let title: String
    var icon: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title, icon: icon)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { content }.padding(.horizontal, 16)
            }
        }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var pick: TodaysPick?
    @State private var showWhy = false

    var body: some View {
        let now = Date()
        let evBy = Dictionary(grouping: model.events, by: \.itemID)
        let lastTouch = evBy.mapValues { $0.map(\.date).max() ?? .distantPast }
        let visible = model.items.filter { !$0.user.hidden }
        let watching = visible.filter { $0.kind == .tv && ($0.user.status == .watching || $0.user.status == .rewatching) }
            .sorted { (lastTouch[$0.id] ?? $0.user.updatedAt) > (lastTouch[$1.id] ?? $1.user.updatedAt) }
        let playing = visible.filter { $0.kind == .game && ($0.user.status == .playing || $0.user.status == .replaying) }
        let recentEv = model.events.reversed()
        let recentlyWatched = uniqueItems(recentEv.filter { $0.kind == .watch || $0.kind == .episode }.map(\.itemID)).prefix(12)
        let recentlyPlayed = uniqueItems(recentEv.filter { $0.kind == .play }.map(\.itemID)).prefix(12)
        let completed = uniqueItems(recentEv.filter { $0.kind == .complete || ($0.kind == .watch && !$0.rewatch) }.map(\.itemID)).prefix(12)

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if model.items.isEmpty {
                    EmptyStateView(icon: "sparkles.tv", title: L("مكتبتك فارغة", "Your library is empty"),
                                   message: L("اضغط ＋ لإضافة فيلم أو مسلسل أو لعبة، أو استورد نسخة احتياطية من الإعدادات.", "Tap ＋ to add a movie, show or game, or import a backup from Settings."))
                }
                todaysPickCard
                if !watching.isEmpty {
                    Shelf(title: L("أكمل المشاهدة", "Continue Watching"), icon: "play.tv") {
                        ForEach(watching.prefix(15)) { it in
                            let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now)
                            PosterCard(item: it, caption: pg.next.map { L("التالي م\($0.season) ح\($0.number)", "Next S\($0.season)E\($0.number)") } ?? L("لا حلقات جديدة", "Up to date"), progress: pg.percent / 100)
                        }
                    }
                }
                if !playing.isEmpty {
                    Shelf(title: L("أكمل اللعب", "Continue Playing"), icon: "gamecontroller") {
                        ForEach(playing) { it in PosterCard(item: it, caption: hoursText(GameTracker.totalMinutes(it, events: evBy[it.id] ?? [])), progress: (it.user.game?.completionPercent).map { $0 / 100 }) }
                    }
                }
                itemShelf(L("شوهد مؤخرًا", "Recently Watched"), "eye", Array(recentlyWatched))
                itemShelf(L("لُعب مؤخرًا", "Recently Played"), "clock.arrow.circlepath", Array(recentlyPlayed))
                itemShelf(L("أُكمل مؤخرًا", "Recently Completed"), "checkmark.seal", Array(completed))
                upcomingSection(visible, now: now)
                idsShelf(L("الأعلى تقييمًا", "Highest Rated"), "star", visible.filter { $0.user.rating != nil }.sorted { $0.user.rating! > $1.user.rating! }.prefix(15).map(\.id))
                idsShelf(L("أُضيف مؤخرًا", "Recently Added"), "plus.square.on.square", visible.sorted { $0.user.addedAt > $1.user.addedAt }.prefix(15).map(\.id))
                idsShelf(L("مفضلاتي", "Personal Favorites"), "heart", visible.filter(\.user.favorite).prefix(20).map(\.id))
                idsShelf(L("أفلام لأشاهدها", "Movies to Watch"), "film", visible.filter { $0.kind == .movie && $0.user.status == .wantToWatch }.prefix(20).map(\.id))
                idsShelf(L("مسلسلات قيد المتابعة", "TV Shows in Progress"), "tv", visible.filter { $0.kind == .tv && ($0.user.status?.isActive == true || $0.user.status == .onHold) }.prefix(20).map(\.id))
                backlogShelf
                discoveryShelf
                goalsSection
                monthlyActivity
                insightCard
            }
            .padding(.vertical, 12).padding(.bottom, 20)
        }
        .screenBackground()
        .task(id: model.items.count + model.events.count) { computePick() }
        .sheet(isPresented: $showWhy) { if let p = pick { WhyPickSheet(pick: p) } }
    }

    private func uniqueItems(_ ids: [String]) -> [MediaItem] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.compactMap { model.item($0) }.filter { !$0.user.hidden }
    }

    private func computePick() {
        pick = TodayPicker.pick(library: model.items, events: model.events, candidates: model.candidates, profile: model.profile, state: model.intelligence,
                                availableMinutes: model.availableMinutes, mood: model.mood)
        if let p = pick, let lib = model.library, lib.intelligence.recentPicks[p.item.id].map({ !Day.cal.isDateInToday($0) }) ?? true {
            lib.intelligence.recentPicks[p.item.id] = Date()
            lib.intelligence.recentPicks = lib.intelligence.recentPicks.filter { Date().timeIntervalSince($0.value) < 14 * 86400 }
            try? lib.saveIntelligence()
        }
    }

    @ViewBuilder private var todaysPickCard: some View {
        if let p = pick {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: L("اختيار اليوم", "Today’s Pick"), icon: "sparkles")
                HStack(alignment: .top, spacing: 14) {
                    PosterView(url: p.item.poster, kind: p.item.kind).frame(width: 96, height: 144)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.privateMode ? "••••" : p.item.displayTitle).font(Theme.font(19, .bold)).lineLimit(2)
                        Text(p.item.subtitle).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        if let e = p.episode { Text(L("الحلقة \(e.number) — الموسم \(e.season)", "S\(e.season)E\(e.number)")).font(Theme.font(13, .medium)).foregroundStyle(Theme.gold) }
                        Text((Lang.isArabic ? p.reasonsAr : p.reasonsEn).prefix(3).joined(separator: " · ")).font(Theme.font(12)).foregroundStyle(Theme.muted).lineLimit(3)
                        HStack {
                            if !p.item.id.hasPrefix("cand-") {
                                NavigationLink(value: Route.item(p.item.id)) { Text(L("افتح", "Open")) }.buttonStyle(.borderedProminent)
                            }
                            Button(L("لماذا؟", "Why?")) { showWhy = true }.buttonStyle(.bordered)
                        }
                        .font(Theme.font(13, .semibold))
                    }
                }
                .padding(14)
                .background(LinearGradient(colors: [Theme.burgundy.opacity(0.55), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
                moodRow
            }
        }
    }

    private var moodRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach([30, 45, 60, 90, 120, 180, 240], id: \.self) { m in Button(hoursText(m)) { model.availableMinutes = m; computePick() } }
                } label: { Chip(text: L("وقتي: ", "Time: ") + hoursText(model.availableMinutes), icon: "clock") }
                ForEach(Mood.allCases, id: \.self) { m in
                    Button { model.mood = model.mood == m ? nil : m; computePick() } label: { Chip(text: Lang.isArabic ? m.labelAr : m.labelEn, selected: model.mood == m) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func itemShelf(_ title: String, _ icon: String, _ items: [MediaItem]) -> some View {
        if !items.isEmpty { Shelf(title: title, icon: icon) { ForEach(items) { PosterCard(item: $0) } } }
    }
    @ViewBuilder private func idsShelf(_ title: String, _ icon: String, _ ids: [String]) -> some View {
        itemShelf(title, icon, ids.compactMap { model.item($0) })
    }

    @ViewBuilder private func upcomingSection(_ visible: [MediaItem], now: Date) -> some View {
        let eps = visible.filter { $0.kind == .tv && ($0.user.status?.isActive == true || $0.user.status == .planning || $0.user.status == .onHold) }
            .flatMap { it in TVTracker.upcoming(it.meta, today: now).prefix(2).map { (it, $0) } }
            .sorted { ($0.1.airDate ?? "") < ($1.1.airDate ?? "") }.prefix(10)
        let movies = visible.filter { $0.kind == .movie && $0.user.status?.isPlanned == true && (Day.parse($0.meta.releaseDate) ?? .distantPast) > now }
        let games = visible.filter { $0.kind == .game && $0.user.status?.isPlanned == true && (Day.parse($0.meta.releaseDate) ?? .distantPast) > now }
        if !eps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: L("حلقات قادمة", "Upcoming Episodes"), icon: "calendar.badge.clock")
                ForEach(Array(eps.enumerated()), id: \.offset) { _, row in
                    NavigationLink(value: Route.item(row.0.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.privateMode ? "••••" : row.0.displayTitle).font(Theme.font(14, .semibold))
                                Text(L("م\(row.1.season) ح\(row.1.number)", "S\(row.1.season)E\(row.1.number)") + (row.1.title.isEmpty ? "" : " · \(row.1.title)")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Text(row.1.airDate ?? "").font(Theme.font(12, .medium)).foregroundStyle(Theme.gold)
                        }
                        .cardStyle()
                    }
                    .buttonStyle(.plain).padding(.horizontal, 16)
                }
            }
        }
        itemShelf(L("أفلام قادمة", "Upcoming Movies"), "film.stack", movies.sorted { ($0.meta.releaseDate ?? "") < ($1.meta.releaseDate ?? "") })
        itemShelf(L("ألعاب قادمة", "Upcoming Games"), "gamecontroller", games.sorted { ($0.meta.releaseDate ?? "") < ($1.meta.releaseDate ?? "") })
    }

    @ViewBuilder private var backlogShelf: some View {
        let ranked = BacklogPlanner.rank(library: model.items, profile: model.profile, weeklyHours: model.weeklyGameHours, mood: model.mood)
        if !ranked.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(title: L("قائمة انتظار الألعاب", "Gaming Backlog"), icon: "tray.full")
                    NavigationLink(value: Route.backlog) { Text(L("الكل", "All")).font(Theme.font(13, .medium)) }.padding(.trailing, 16)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) { ForEach(ranked.prefix(12)) { PosterCard(item: $0.item, caption: L("أولوية \(fmt1($0.score))", "Priority \(fmt1($0.score))")) } }.padding(.horizontal, 16)
                }
            }
        }
    }

    @ViewBuilder private var discoveryShelf: some View {
        let recs = Recommender.recommend(candidates: model.candidates, library: model.items, profile: model.profile, state: model.intelligence, limit: 12)
        if !recs.isEmpty {
            Shelf(title: L("اكتشافات لك", "Discovery Recommendations"), icon: "sparkle.magnifyingglass") {
                ForEach(recs) { r in DiscoverCard(rec: r) }
            }
        }
    }

    @ViewBuilder private var goalsSection: some View {
        if !model.goals.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: L("أهدافي", "Entertainment Goals"), icon: "target")
                ForEach(model.goals) { g in GoalRow(goal: g).padding(.horizontal, 16) }
            }
        }
    }

    private var monthlyActivity: some View {
        let cal = Day.cal
        let start = cal.dateInterval(of: .month, for: Date())!.start
        let s = Journal.summary(model.events, from: start, to: Date().addingTimeInterval(86400))
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: L("نشاط هذا الشهر", "Monthly Activity"), icon: "chart.line.uptrend.xyaxis")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTile(value: "\(s.moviesWatched)", label: L("مشاهدات أفلام", "Movie viewings"))
                StatTile(value: "\(s.episodes)", label: L("حلقات", "Episodes"))
                StatTile(value: hoursText(s.playMinutes), label: L("لعب", "Played"))
                StatTile(value: "\(s.completed)", label: L("أعمال مكتملة", "Completed"))
                StatTile(value: "\(s.activeDays)", label: L("أيام نشطة", "Active days"))
                StatTile(value: "\(Journal.streaks(model.events).current)", label: L("سلسلة الأيام", "Day streak"))
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var insightCard: some View {
        let ins = (Insights.hiddenPatterns(model.profile) + Insights.shifts(model.profile)).first
        if let i = ins {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: L("رؤية شخصية", "Personal Insight"), icon: "lightbulb")
                Card {
                    Text(Lang.isArabic ? i.titleAr : i.titleEn).font(Theme.font(15, .bold))
                    Text(Lang.isArabic ? i.detailAr : i.detailEn).font(Theme.font(13)).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 16)
            }
        }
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
                Text("\(p) / \(goal.target)").font(Theme.font(13, .bold)).foregroundStyle(p >= goal.target ? Theme.ok : Theme.gold)
            }
            ProgressBar(value: Double(p) / Double(max(1, goal.target)), color: p >= goal.target ? Theme.ok : Theme.gold)
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

struct WhyPickSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let pick: TodaysPick
    var body: some View {
        NavigationStack {
            List {
                Section(L("لماذا اخترته اليوم", "Why it was picked today")) {
                    ForEach(Lang.isArabic ? pick.reasonsAr : pick.reasonsEn, id: \.self) { Text($0) }
                    LabeledContent(L("الثقة", "Confidence"), value: "\(Int(pick.confidence * 100))%")
                }
                let w = Insights.why(pick.item, profile: model.profile)
                if !w.evidenceItems.isEmpty {
                    Section(L("أعمال في مكتبتك تدعم ذلك", "Items in your library behind it")) {
                        ForEach(w.evidenceItems, id: \.self) { id in if let it = model.item(id) { Text(it.displayTitle + (it.user.rating.map { " — \(fmt1($0))" } ?? "")) } }
                    }
                }
                Section { Text(L("الاختيار يتغير حسب وقتك ومزاجك، ولا يتكرر نفس العمل خلال 3 أيام.", "The pick follows your time and mood, and won't repeat the same title within 3 days.")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(pick.item.displayTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
        }
    }
}
