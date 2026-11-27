import SwiftUI
import Charts
import CVVCore

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var year: Int?   // nil = all time
    @State private var compare = false

    var body: some View {
        let s = StatsEngine.compute(items: model.items, events: model.events, year: year)
        let years = Array(Set(model.events.map { Day.cal.component(.year, from: $0.date) })).sorted(by: >)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { year = nil } label: { Chip(text: L("كل الوقت", "All time"), selected: year == nil) }.buttonStyle(.plain)
                        ForEach(years, id: \.self) { y in Button { year = y } label: { Chip(text: String(y), selected: year == y) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal, 16)
                }
                Text(L("كل الأرقام محسوبة من سجلاتك المحفوظة فقط.", "Every number is computed from your stored records only.")).font(Theme.font(11)).foregroundStyle(Theme.faint).padding(.horizontal, 16)

                group(L("إجمالي", "Overall"), [
                    (hoursText(s.totalMinutes), L("وقت مسجّل", "Logged time"), "clock"),
                    ("\(s.totalEvents)", L("نشاط", "Activities"), "bolt"),
                    ("\(s.byKind[.movie] ?? 0) · \(s.byKind[.tv] ?? 0) · \(s.byKind[.game] ?? 0)", L("أفلام · مسلسلات · ألعاب", "Movies · Shows · Games"), "square.stack.3d.up"),
                ])
                group(L("الأفلام", "Movies"), [
                    ("\(s.moviesWatched)", L("أفلام شوهدت", "Movies watched"), "film"),
                    (hoursText(s.movieMinutes), L("وقت المشاهدة", "Watch time"), "clock"),
                    (s.movieAvgRating.map(fmt1) ?? "—", L("متوسط التقييم", "Average rating"), "star"),
                    ("\(s.movieRewatches)", L("إعادات", "Rewatches"), "arrow.counterclockwise"),
                ])
                group(L("المسلسلات", "TV"), [
                    ("\(s.showsTotal)", L("مسلسلات", "Shows"), "tv"),
                    ("\(s.episodesWatched)", L("حلقات", "Episodes"), "play.rectangle"),
                    (hoursText(s.tvMinutes), L("وقت المشاهدة", "Viewing time"), "clock"),
                    ("\(s.showsCompleted) / \(s.showsAbandoned)", L("مكتمل / متروك", "Completed / abandoned"), "checkmark.seal"),
                ])
                group(L("الألعاب", "Games"), [
                    ("\(s.gamesTotal)", L("ألعاب", "Games"), "gamecontroller"),
                    ("\(s.gamesCompleted)", L("مكتملة", "Completed"), "checkmark.seal"),
                    (hoursText(s.playMinutes), L("وقت اللعب", "Playtime"), "clock"),
                    (s.avgCompletion.map { "\(Int($0))%" } ?? "—", L("متوسط الإكمال", "Avg. completion"), "chart.pie"),
                    ("\(s.platinums)", L("بلاتينيات (مسجّلة)", "Platinums (tracked)"), "trophy"),
                    ("\(s.backlogSize)", L("في الانتظار", "Backlog"), "tray.full"),
                ])

                if !s.byMonth.isEmpty {
                    chartCard(L("النشاط الشهري", "Activity by month")) {
                        Chart(s.byMonth.sorted { $0.key < $1.key }.suffix(24), id: \.key) { row in
                            BarMark(x: .value("Month", row.key), y: .value("Count", row.value)).foregroundStyle(Theme.goldGradient)
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) }
                        .frame(height: 180)
                    }
                    chartCard(L("أيام الأسبوع الأكثر نشاطًا", "Most active days")) {
                        Chart((1...7).map { ($0, s.byWeekday[$0] ?? 0) }, id: \.0) { row in
                            BarMark(x: .value("Day", weekday(row.0)), y: .value("Count", row.1)).foregroundStyle(Theme.copper)
                        }
                        .frame(height: 150)
                    }
                }
                if !s.ratingDistribution.isEmpty {
                    chartCard(L("توزيع التقييمات", "Rating distribution")) {
                        Chart(s.ratingDistribution.sorted { $0.key < $1.key }, id: \.key) { row in
                            BarMark(x: .value("Rating", "★" + starsText(row.key / 2)), y: .value("Count", row.value)).foregroundStyle(Theme.star)
                        }
                        .frame(height: 150)
                    }
                }
                if !s.byKind.isEmpty {
                    chartCard(L("توزيع الفئات", "Category distribution")) {
                        Chart(s.byKind.sorted { $0.key.rawValue < $1.key.rawValue }, id: \.key) { row in
                            SectorMark(angle: .value("Count", row.value), innerRadius: .ratio(0.55)).foregroundStyle(by: .value("Kind", Theme.kindName(row.key, plural: true)))
                        }
                        .chartForegroundStyleScale(range: [Theme.gold, Theme.copper, Theme.wine])
                        .frame(height: 170)
                    }
                }
                counts(L("الأنواع المفضلة", "Favorite genres"), s.genres)
                counts(L("الثيمات المفضلة", "Favorite themes"), s.themes)
                counts(L("المخرجون والصنّاع", "Directors & creators"), s.directors)
                counts(L("الممثلون", "Actors"), s.actors)
                counts(L("المطوّرون", "Developers"), s.developers)
                counts(L("المنصات", "Platforms"), s.platforms)
                topEpisodes(s)
                tasteEvolution
                if years.count >= 2 { yearComparison(years) }
            }
            .padding(.vertical, 12)
        }
        .screenBackground()
    }

    private func weekday(_ i: Int) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en")
        return f.shortWeekdaySymbols[(i - 1) % 7]
    }

    private func group(_ title: String, _ tiles: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: title)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(tiles.indices, id: \.self) { i in StatTile(value: tiles[i].0, label: tiles[i].1, icon: tiles[i].2) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chartCard<C: View>(_ title: String, @ViewBuilder _ chart: () -> C) -> some View {
        Card { Text(title).font(Theme.font(14, .bold)); chart().environment(\.layoutDirection, .leftToRight) }.padding(.horizontal, 16)
    }

    @ViewBuilder private func counts(_ title: String, _ rows: [Count]) -> some View {
        if !rows.isEmpty {
            Card {
                Text(title).font(Theme.font(14, .bold))
                let top = rows.prefix(8)
                let maxC = max(1, top.map(\.count).max() ?? 1)
                ForEach(top) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            if title == L("المخرجون والصنّاع", "Directors & creators") || title == L("الممثلون", "Actors") || title == L("المطوّرون", "Developers") {
                                NavigationLink(value: Route.person(r.name)) { Text(r.name).font(Theme.font(13)) }.buttonStyle(.plain)
                            } else { Text(r.name).font(Theme.font(13)) }
                            Spacer()
                            Text("\(r.count)" + (r.avgRating.map { " · ★\(fmt1($0))" } ?? "")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                        }
                        ProgressBar(value: Double(r.count) / Double(maxC), color: Theme.copper)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func topEpisodes(_ s: Stats) -> some View {
        if !s.topEpisodes.isEmpty || !s.topSeasons.isEmpty {
            Card {
                Text(L("أعلى الحلقات والمواسم تقييمًا", "Highest-rated episodes & seasons")).font(Theme.font(14, .bold))
                ForEach(s.topEpisodes.indices, id: \.self) { i in
                    let e = s.topEpisodes[i]
                    HStack { Text((model.item(e.itemID)?.displayTitle ?? "?") + " · " + L("م\(e.key.season)ح\(e.key.number)", "S\(e.key.season)E\(e.key.number)")).font(Theme.font(13)); Spacer(); ScoreBadge(value: e.rating) }
                }
                ForEach(s.topSeasons.indices, id: \.self) { i in
                    let e = s.topSeasons[i]
                    HStack { Text((model.item(e.itemID)?.displayTitle ?? "?") + " · " + L("الموسم \(e.season)", "Season \(e.season)")).font(Theme.font(13)); Spacer(); ScoreBadge(value: e.rating) }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var tasteEvolution: some View {
        let dims = TasteDNA.dimensions(model.taste).filter { $0.trend != nil }
        if !dims.isEmpty {
            Card {
                Text(L("تطور الذوق (آخر 12 شهرًا مقابل ما قبلها)", "Taste evolution (last 12 months vs before)")).font(Theme.font(14, .bold))
                ForEach(dims) { d in
                    HStack {
                        Text(Lang.isArabic ? d.labelAr : d.labelEn).font(Theme.font(13)); Spacer()
                        let t = d.trend ?? 0
                        Label(fmt1(abs(t)), systemImage: t >= 0 ? "arrow.up.right" : "arrow.down.right").font(Theme.font(12, .semibold)).foregroundStyle(t >= 0 ? Theme.ok : Theme.wine)
                    }
                }
                Text(L("موجب = تقيّم هذه السمة أعلى مؤخرًا.", "Positive = you rate this trait higher lately.")).font(Theme.font(11)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 16)
        }
    }

    private func yearComparison(_ years: [Int]) -> some View {
        let rows = StatsEngine.compareYears(items: model.items, events: model.events, years[0], years[1])
        return Card {
            Text(L("مقارنة \(years[0]) مع \(years[1])", "\(years[0]) vs \(years[1])")).font(Theme.font(14, .bold))
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    Text(Lang.isArabic ? rows[i].labelAr : rows[i].labelEn).font(Theme.font(13)); Spacer()
                    Text("\(rows[i].a)").font(Theme.font(13, .bold)).foregroundStyle(Theme.gold)
                    Text("·").foregroundStyle(Theme.faint)
                    Text("\(rows[i].b)").font(Theme.font(13)).foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.horizontal, 16)
    }
}
