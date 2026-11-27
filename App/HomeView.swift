import SwiftUI
import CVVCore

/// Poster with title; long-press for quick actions.
struct PosterCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var width: CGFloat = 108
    var caption: String? = nil
    var progress: Double? = nil
    var showTitle = true

    var body: some View {
        NavigationLink(value: Route.item(item.id)) {
            VStack(alignment: .leading, spacing: 6) {
                PosterView(url: item.poster, kind: item.kind, title: item.displayTitle)
                    .frame(width: width, height: width * 1.5)
                    .overlay(alignment: .bottomLeading) {
                        if let r = item.user.rating { ScoreBadge(value: r).padding(5) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if item.user.favorite { Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(Theme.heart).padding(5).background(.black.opacity(0.55), in: Circle()).padding(4) }
                    }
                if let progress { ProgressBar(value: progress).frame(width: width) }
                if showTitle {
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(12, .medium)).foregroundStyle(Theme.text).lineLimit(2)
                        .frame(width: width, alignment: .leading)
                }
                if let caption { Text(caption).font(Theme.font(11)).foregroundStyle(Theme.muted).lineLimit(1).frame(width: width, alignment: .leading) }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { ItemQuickActions(item: item) }
        .accessibilityElement(children: .combine)
    }
}

/// Long-press actions: status, favorite, quick log. Ratings are done on the item page (one tap on the stars).
struct ItemQuickActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var body: some View {
        if item.kind == .movie {
            Button { model.perform(L("سُجّلت المشاهدة", "Viewing logged")) { try $0.logViewing(item.id, date: Date()) } } label: { Label(L("شاهدته اليوم", "Watched today"), systemImage: "eye") }
        }
        if item.kind == .tv, let next = TVTracker.progress(item.meta, events: model.events(for: item.id)).next {
            Button { model.perform(L("سُجّلت الحلقة", "Episode logged")) { try $0.setEpisode(item.id, next, watched: true) } } label: {
                Label(L("شاهدت م\(next.season) ح\(next.number)", "Watched S\(next.season)E\(next.number)"), systemImage: "checkmark.circle")
            }
        }
        Button { model.perform { try $0.mutate(item.id) { $0.user.favorite.toggle() } } } label: {
            Label(item.user.favorite ? L("إزالة من المفضلة", "Unfavorite") : L("مفضلة", "Favorite"), systemImage: item.user.favorite ? "heart.slash" : "heart")
        }
        Menu(L("الحالة", "Status")) {
            ForEach(TrackStatus.options(for: item.kind), id: \.self) { s in
                Button(s.label) { model.perform { try $0.setStatus(item.id, s) } }
            }
        }
    }
}

struct Shelf<Content: View>: View {
    let title: String
    var action: String? = nil
    var perform: (() -> Void)? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, action: action, perform: perform)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { content }.padding(.horizontal, Theme.s4)
            }
        }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showAdd = false
    @State private var showImport = false

    var body: some View {
        let now = Date()
        let visible = model.items.filter { !$0.user.hidden }
        let evBy = Dictionary(grouping: model.events, by: \.itemID)
        let lastTouch = evBy.mapValues { $0.map(\.date).max() ?? .distantPast }
        let inProgress = visible.filter { $0.user.status?.isActive == true }
            .sorted { (lastTouch[$0.id] ?? $0.user.updatedAt) > (lastTouch[$1.id] ?? $1.user.updatedAt) }
        let recentlyAdded = visible.sorted { $0.user.addedAt > $1.user.addedAt }.prefix(15)
        let recentlyRated = visible.filter { $0.user.ratingDate != nil && $0.user.rating != nil }.sorted { $0.user.ratingDate! > $1.user.ratingDate! }.prefix(15)
        let year = Day.cal.component(.year, from: now)
        let finishedThisYear = Set(model.events.filter { Day.cal.component(.year, from: $0.date) == year && ($0.kind == .watch || $0.kind == .complete) }.map(\.itemID)).count
        let pendingReview = model.importQueue.filter { !$0.resolved }.count

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                // Overview
                HStack(spacing: Theme.s4) {
                    StatTile(value: "\(visible.filter { $0.kind == .movie }.count)", label: Theme.kindName(.movie, plural: true))
                    StatTile(value: "\(visible.filter { $0.kind == .tv }.count)", label: Theme.kindName(.tv, plural: true))
                    StatTile(value: "\(visible.filter { $0.kind == .game }.count)", label: Theme.kindName(.game, plural: true))
                    StatTile(value: "\(finishedThisYear)", label: L("أُنهي في \(String(year))", "Finished in \(String(year))"))
                }
                .padding(.horizontal, Theme.s4)

                // Shortcuts
                HStack(spacing: Theme.s2) {
                    shortcut(L("إضافة", "Add"), "plus") { showAdd = true }
                    if model.lastImportReport == nil { shortcut(L("استيراد قائمتي", "Import my list"), "square.and.arrow.down") { showImport = true } }
                    NavigationLink(value: Route.taste) { shortcutLabel(L("اسأل عن ذوقي", "Ask about my taste"), "sparkles") }.buttonStyle(.plain)
                }
                .padding(.horizontal, Theme.s4)

                if pendingReview > 0 {
                    NavigationLink(value: Route.importReview) {
                        HStack {
                            Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.warn)
                            Text(L("\(pendingReview) عناوين من قائمتك تحتاج تأكيدك", "\(pendingReview) titles from your list need confirmation")).font(Theme.font(14, .medium))
                            Spacer(); Image(systemName: "chevron.forward").font(.system(size: 12)).foregroundStyle(Theme.faint)
                        }
                        .cardStyle()
                    }
                    .buttonStyle(.plain).padding(.horizontal, Theme.s4)
                }

                if model.items.isEmpty {
                    EmptyStateView(icon: "square.stack", title: L("مكتبتك فارغة", "Your library is empty"),
                                   message: L("أضف فيلمًا أو مسلسلًا أو لعبة، أو استورد قائمتك.", "Add a movie, show or game, or import your list."))
                }

                if !inProgress.isEmpty {
                    Shelf(title: L("أكمل", "Continue")) {
                        ForEach(inProgress.prefix(15)) { it in
                            if it.kind == .tv {
                                let pg = TVTracker.progress(it.meta, events: evBy[it.id] ?? [], today: now)
                                PosterCard(item: it, caption: pg.next.map { L("م\($0.season) ح\($0.number)", "S\($0.season) E\($0.number)") }, progress: pg.total > 0 ? pg.percent / 100 : nil)
                            } else if it.kind == .game {
                                PosterCard(item: it, caption: hoursText(GameTracker.totalMinutes(it, events: evBy[it.id] ?? [])), progress: (it.user.game?.completionPercent).map { $0 / 100 })
                            } else {
                                PosterCard(item: it)
                            }
                        }
                    }
                }
                if !recentlyAdded.isEmpty {
                    Shelf(title: L("أُضيف مؤخرًا", "Recently added")) { ForEach(Array(recentlyAdded)) { PosterCard(item: $0) } }
                }
                if !recentlyRated.isEmpty {
                    Shelf(title: L("قيّمته مؤخرًا", "Recently rated")) { ForEach(Array(recentlyRated)) { PosterCard(item: $0) } }
                }
                recentActivity
            }
            .padding(.vertical, Theme.s3)
        }
        .screenBackground()
        .navigationTitle("cvv Library")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("إضافة", "Add")) }
        }
        .sheet(isPresented: $showAdd) { QuickAddView() }
        .sheet(isPresented: $showImport) { ImportListView() }
    }

    private func shortcutLabel(_ t: String, _ icon: String) -> some View {
        Label(t, systemImage: icon).font(Theme.font(13, .medium)).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.surface, in: Capsule()).foregroundStyle(Theme.text)
    }
    private func shortcut(_ t: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { shortcutLabel(t, icon) }.buttonStyle(.plain)
    }

    @ViewBuilder private var recentActivity: some View {
        let recent = Array(model.events.suffix(6).reversed())
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s2) {
                SectionHeader(title: L("نشاطي الأخير", "Recent activity"))
                VStack(spacing: 0) {
                    ForEach(recent) { e in
                        if let it = model.item(e.itemID) {
                            ActivityRow(event: e, item: it)
                            if e.id != recent.last?.id { Divider().overlay(Theme.line).padding(.leading, 64) }
                        }
                    }
                }
                .padding(.horizontal, Theme.s4)
            }
        }
    }
}

/// One line of activity: poster, title, what happened, date, stars.
struct ActivityRow: View {
    @Environment(AppModel.self) private var model
    let event: ActivityEvent
    let item: MediaItem
    var count = 1
    var body: some View {
        NavigationLink(value: Route.item(item.id)) {
            HStack(spacing: Theme.s3) {
                PosterView(url: item.poster, kind: item.kind, title: item.displayTitle, corner: 6).frame(width: 40, height: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.privateMode ? "••••" : item.displayTitle).font(Theme.font(14, .semibold)).lineLimit(1)
                    Text(describe).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer()
                if let s = item.user.stars { StarsView(stars: s, size: 9) }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private var describe: String {
        let d = dateText(event.date, style: .medium)
        switch event.kind {
        case .watch: return (event.rewatch ? L("أعاد المشاهدة", "Rewatched") : L("شاهد", "Watched")) + " · " + d
        case .episode:
            if count > 1 { return L("\(count) حلقات", "\(count) episodes") + " · " + d }
            return L("م\(event.season ?? 0) ح\(event.episode ?? 0)", "S\(event.season ?? 0) E\(event.episode ?? 0)") + " · " + d
        case .play: return L("لعب ", "Played ") + hoursText(event.minutes ?? 0) + " · " + d
        case .complete: return L("أكمله", "Completed") + " · " + d
        case .note: return L("ملاحظة", "Note") + " · " + d
        }
    }
}
