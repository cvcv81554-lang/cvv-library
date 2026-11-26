import SwiftUI
import CVVCore

// MARK: - Movies: diary of viewings (each with its own date and notes)

struct MovieTrackingSection: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var showLog = false
    var body: some View {
        let views = MovieTracker.viewings(model.events(for: item.id)).reversed()
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StatTile(value: "\(views.count)", label: L("مشاهدات", "Viewings"), icon: "eye")
                StatTile(value: "\(max(0, views.count - 1))", label: L("إعادات", "Rewatches"), icon: "arrow.counterclockwise")
            }
            .padding(.horizontal, 16)
            Button { showLog = true } label: { Label(L("سجّل مشاهدة", "Log a viewing"), systemImage: "plus") }.buttonStyle(.borderedProminent).padding(.horizontal, 16)
            ForEach(Array(views)) { e in EventRow(event: e).padding(.horizontal, 16) }
            if views.isEmpty { Text(L("لا مشاهدات مسجّلة.", "No viewings logged.")).font(Theme.font(13)).foregroundStyle(Theme.muted).padding(.horizontal, 16) }
        }
        .sheet(isPresented: $showLog) { LogEventSheet(item: item, kind: .watch) }
    }
}

/// A journal entry row with edit/delete (manual correction of history).
struct EventRow: View {
    @Environment(AppModel.self) private var model
    let event: ActivityEvent
    @State private var edit = false
    @State private var confirm = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.gold).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(dateText(event.date)).font(Theme.font(13, .semibold))
                    if event.rewatch { Text(L("إعادة", "Rewatch")).font(Theme.font(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.burgundy, in: Capsule()) }
                    if let s = event.season, let e = event.episode { Text(L("م\(s) ح\(e)", "S\(s)E\(e)")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                    if let m = event.minutes, event.kind == .play { Text(hoursText(m)).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                    if let p = event.platform { Text(p).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                }
                if !event.note.isEmpty { Text(event.note).font(Theme.font(13)) }
                if !event.favoriteMoment.isEmpty { Text("★ " + event.favoriteMoment).font(Theme.font(12)).foregroundStyle(Theme.gold) }
                if !event.mood.isEmpty || !event.watchedWith.isEmpty {
                    Text([event.mood, event.watchedWith.isEmpty ? "" : L("مع ", "with ") + event.watchedWith.joined(separator: "، ")].filter { !$0.isEmpty }.joined(separator: " · ")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            Menu {
                Button(L("تعديل", "Edit")) { edit = true }
                Button(L("حذف", "Delete"), role: .destructive) { confirm = true }
            } label: { Image(systemName: "ellipsis").padding(6) }
        }
        .cardStyle()
        .sheet(isPresented: $edit) { if let it = model.item(event.itemID) { LogEventSheet(item: it, kind: event.kind, existing: event) } }
        .confirmationDialog(L("حذف هذا السجل؟", "Delete this entry?"), isPresented: $confirm) {
            Button(L("حذف", "Delete"), role: .destructive) { model.perform { try $0.removeEvents([event.id]) } }
        }
    }
    private var icon: String {
        switch event.kind { case .watch: return "film"; case .episode: return "tv"; case .play: return "gamecontroller"; case .complete: return "checkmark.seal"; case .note: return "note.text" }
    }
}

/// Add or correct a viewing / play session / journal note.
struct LogEventSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    let kind: EventKind
    var existing: ActivityEvent? = nil
    @State private var date = Date()
    @State private var minutes = 60
    @State private var note = ""
    @State private var mood = ""
    @State private var with = ""
    @State private var moment = ""
    @State private var platform = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("التاريخ", "Date"), selection: $date, in: ...Date().addingTimeInterval(86400))
                if kind == .play {
                    Stepper(L("المدة: ", "Duration: ") + hoursText(minutes), value: $minutes, in: 5...1440, step: 5)
                    TextField(L("المنصة", "Platform"), text: $platform)
                }
                Section(L("تفاصيل", "Details")) {
                    TextField(L("ملاحظات", "Notes"), text: $note, axis: .vertical)
                    TextField(L("لحظة مفضلة", "Favorite moment"), text: $moment)
                    if kind != .play {
                        TextField(L("المزاج", "Mood"), text: $mood)
                        TextField(L("شاهدته مع (افصل بفاصلة)", "Watched with (comma separated)"), text: $with)
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(existing == nil ? L("تسجيل", "Log") : L("تعديل السجل", "Edit entry")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() } }
            }
            .onAppear {
                if let e = existing {
                    date = e.date; minutes = e.minutes ?? 60; note = e.note; mood = e.mood; with = e.watchedWith.joined(separator: ", "); moment = e.favoriteMoment; platform = e.platform ?? ""
                } else { platform = item.user.game?.platform ?? "" }
            }
        }
    }

    private func save() {
        let people = with.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if var e = existing {
            e.date = date; e.note = note; e.mood = mood; e.watchedWith = people; e.favoriteMoment = moment
            if kind == .play { e.minutes = minutes; e.platform = platform.isEmpty ? nil : platform }
            model.perform(L("حُفظ", "Saved")) { try $0.log([e]) }
        } else {
            switch kind {
            case .watch: model.perform(L("سُجّلت المشاهدة", "Viewing logged")) { lib in
                try lib.logViewing(item.id, date: date, note: note, mood: mood, with: people)
                if !moment.isEmpty, var e = lib.events(for: item.id).filter({ $0.kind == .watch }).max(by: { $0.date < $1.date }) { e.favoriteMoment = moment; try lib.log([e]) }
            }
            case .play: model.perform(L("سُجّلت الجلسة", "Session logged")) { lib in
                try lib.logPlay(item.id, minutes: minutes, date: date, platform: platform.isEmpty ? nil : platform, note: note)
            }
            default: model.perform { try $0.log([ActivityEvent(itemID: item.id, kind: kind, date: date, note: note, mood: mood, watchedWith: people, favoriteMoment: moment)]) }
            }
        }
        dismiss()
    }
}

// MARK: - TV: Show → Seasons → Episodes

struct TVTrackingSection: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var expanded: Set<Int> = []
    @State private var preview: (season: Int?, keys: [EpisodeKey])?
    @State private var episodeSheet: EpisodeMeta?

    var body: some View {
        let evs = model.events(for: item.id)
        let pg = TVTracker.progress(item.meta, events: evs)
        let todayKey = Day.key(Date())
        VStack(alignment: .leading, spacing: 14) {
            Card {
                HStack {
                    Text(L("التقدم", "Progress")).font(Theme.font(15, .bold))
                    Spacer()
                    Text("\(pg.watched.count) / \(pg.total) · \(Int(pg.percent))%").font(Theme.font(13, .semibold)).foregroundStyle(Theme.gold)
                }
                ProgressBar(value: pg.percent / 100)
                if let n = pg.next {
                    HStack {
                        Text(L("التالي: م\(n.season) ح\(n.number)", "Next: S\(n.season)E\(n.number)")).font(Theme.font(13))
                        Spacer()
                        Button(L("شاهدتها", "Watched")) { model.perform(L("سُجّلت الحلقة", "Episode logged")) { try $0.setEpisode(item.id, n, watched: true) } }.buttonStyle(.borderedProminent).controlSize(.small)
                    }
                } else if pg.total > 0 { Text(L("شاهدت كل الحلقات المعروضة.", "You're up to date with aired episodes.")).font(Theme.font(13)).foregroundStyle(Theme.ok) }
                if let l = pg.lastWatched { Text(L("آخر حلقة: م\(l.season) ح\(l.number)", "Last watched: S\(l.season)E\(l.number)")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                Text(L("متبقٍ \(pg.remaining) حلقة", "\(pg.remaining) episodes remaining")).font(Theme.font(12)).foregroundStyle(Theme.muted)
                if let avg = TVTracker.averageEpisodeRating(item.user) { Text(L("متوسط تقييم حلقاتك: \(fmt1(avg))", "Your episode average: \(fmt1(avg))")).font(Theme.font(12)).foregroundStyle(Theme.muted) }
                Button(L("علّم المسلسل كله كمُشاهد…", "Mark whole show watched…")) { preview = (nil, TVTracker.preview(markSeason: nil, meta: item.meta, events: evs)) }
                    .font(Theme.font(13)).disabled(pg.remaining == 0)
            }
            .padding(.horizontal, 16)

            if item.meta.seasons.isEmpty {
                Text(L("لا توجد بيانات حلقات. حدّث البيانات من المصدر (TMDB أو TVmaze).", "No episode data. Refresh metadata from a source (TMDB or TVmaze).")).font(Theme.font(13)).foregroundStyle(Theme.muted).padding(.horizontal, 16)
            }
            ForEach(item.meta.seasons.sorted { $0.number < $1.number }, id: \.number) { s in
                let sp = pg.seasons[s.number]
                VStack(alignment: .leading, spacing: 0) {
                    Button { if expanded.contains(s.number) { expanded.remove(s.number) } else { expanded.insert(s.number) } } label: {
                        HStack {
                            Text(s.number == 0 ? L("حلقات خاصة", "Specials") : (s.name.isEmpty ? L("الموسم \(s.number)", "Season \(s.number)") : s.name)).font(Theme.font(15, .semibold))
                            Spacer()
                            if let r = item.user.seasonRatings[String(s.number)] { ScoreBadge(value: r) }
                            if let sp { Text("\(sp.watched)/\(sp.total)").font(Theme.font(12)).foregroundStyle(sp.watched == sp.total && sp.total > 0 ? Theme.ok : Theme.muted) }
                            Image(systemName: expanded.contains(s.number) ? "chevron.up" : "chevron.down").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                        .padding(14)
                    }
                    .buttonStyle(.plain)
                    if expanded.contains(s.number) {
                        HStack {
                            Button(L("علّم الموسم كمُشاهد…", "Mark season watched…")) { preview = (s.number, TVTracker.preview(markSeason: s.number, meta: item.meta, events: evs)) }
                            Spacer()
                            Menu(L("قيّم الموسم", "Rate season")) {
                                ForEach(Array(stride(from: 10.0, through: 0.5, by: -0.5)), id: \.self) { v in
                                    Button(fmt1(v)) { model.perform { try $0.mutate(item.id) { $0.user.seasonRatings[String(s.number)] = v } } }
                                }
                                Button(L("إزالة", "Clear")) { model.perform { try $0.mutate(item.id) { $0.user.seasonRatings[String(s.number)] = nil } } }
                            }
                        }
                        .font(Theme.font(13)).padding(.horizontal, 14).padding(.bottom, 8)
                        ForEach(s.episodes.sorted { $0.number < $1.number }, id: \.number) { e in
                            EpisodeRow(item: item, episode: e, watched: pg.watched.contains(EpisodeKey(season: e.season, number: e.number)),
                                       aired: (e.airDate ?? "0000") <= todayKey || e.airDate == nil) { episodeSheet = e }
                        }
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }
        }
        .confirmationDialog(previewTitle, isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } }), titleVisibility: .visible) {
            if let p = preview, !p.keys.isEmpty {
                Button(L("علّم \(p.keys.count) حلقة بتاريخ اليوم", "Mark \(p.keys.count) episodes today")) { let k = p.keys; model.perform(L("سُجّلت", "Logged")) { try $0.markEpisodes(item.id, keys: k, date: Date()) } }
            }
        } message: {
            if let p = preview {
                Text(p.keys.isEmpty ? L("لا حلقات جديدة لتعليمها.", "Nothing new to mark.") :
                        L("ستُضاف: ", "Will add: ") + p.keys.prefix(12).map { L("م\($0.season)ح\($0.number)", "S\($0.season)E\($0.number)") }.joined(separator: "، ") + (p.keys.count > 12 ? " …" : ""))
            }
        }
        .sheet(item: Binding(get: { episodeSheet.map { IdentifiedEpisode(e: $0) } }, set: { episodeSheet = $0?.e })) { w in EpisodeSheet(item: item, episode: w.e) }
    }
    private var previewTitle: String { preview?.season.map { L("الموسم \($0)", "Season \($0)") } ?? L("المسلسل كاملًا", "Whole show") }
}

struct IdentifiedEpisode: Identifiable { let e: EpisodeMeta; var id: String { e.key } }

struct EpisodeRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let episode: EpisodeMeta
    let watched: Bool
    let aired: Bool
    var open: () -> Void
    var body: some View {
        let note = item.user.episodeNotes[episode.key]
        HStack(spacing: 10) {
            Button {
                model.perform { try $0.setEpisode(item.id, EpisodeKey(season: episode.season, number: episode.number), watched: !watched) }
            } label: {
                Image(systemName: watched ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(watched ? Theme.gold : Theme.faint)
            }
            .buttonStyle(.plain).disabled(!aired)
            .accessibilityLabel(watched ? L("مُشاهدة", "Watched") : L("غير مُشاهدة", "Not watched"))
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("\(episode.number). " + (episode.title.isEmpty ? L("حلقة", "Episode") : episode.title)).font(Theme.font(13, .medium)).lineLimit(1)
                        if note?.favorite == true { Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(Theme.wine) }
                    }
                    Text([episode.airDate ?? "", episode.runtime.map { L("\($0) د", "\($0)m") } ?? "", aired ? "" : L("لم تُعرض", "Not aired")].filter { !$0.isEmpty }.joined(separator: " · ")).font(Theme.font(11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if let r = note?.rating { ScoreBadge(value: r) }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .opacity(aired ? 1 : 0.5)
    }
}

struct EpisodeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    let episode: EpisodeMeta
    @State private var rating: Double?
    @State private var note = ""
    @State private var favorite = false
    var body: some View {
        let key = EpisodeKey(season: episode.season, number: episode.number)
        let watches = model.events(for: item.id).filter { $0.kind == .episode && $0.episodeKey == key }
        NavigationStack {
            Form {
                if !episode.overview.isEmpty { Section { Text(episode.overview).font(Theme.font(13)) } }
                Section(L("تقييمك", "Your rating")) {
                    HalfPointSlider(value: $rating)
                    Toggle(L("حلقة مفضلة", "Favorite episode"), isOn: $favorite)
                    TextField(L("ملاحظات", "Notes"), text: $note, axis: .vertical)
                }
                Section(L("سجل المشاهدة", "Watch history")) {
                    if watches.isEmpty { Text(L("لم تُشاهد بعد", "Not watched yet")).foregroundStyle(Theme.muted) }
                    ForEach(watches) { w in Text(dateText(w.date)) }
                    Button(L("سجّل مشاهدة (أو إعادة) اليوم", "Log a (re)watch today")) {
                        model.perform { try $0.log([ActivityEvent(itemID: item.id, kind: .episode, date: Date(), minutes: episode.runtime ?? item.meta.runtime, season: key.season, episode: key.number, rewatch: !watches.isEmpty)]) }
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("م\(episode.season) ح\(episode.number)", "S\(episode.season)E\(episode.number)") + (episode.title.isEmpty ? "" : " · " + episode.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    let n = EpisodeNote(rating: rating, note: note, favorite: favorite)
                    model.perform { try $0.mutate(item.id) { $0.user.episodeNotes[episode.key] = n.isEmpty ? nil : n } }
                    dismiss()
                } }
            }
            .onAppear { let n = item.user.episodeNotes[episode.key]; rating = n?.rating; note = n?.note ?? ""; favorite = n?.favorite ?? false }
        }
    }
}

// MARK: - Games

struct GameTrackingSection: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var showSession = false
    @State private var showProgress = false
    @State private var showAchievement = false
    @State private var confirmComplete: Bool?

    var body: some View {
        let evs = model.events(for: item.id)
        let g = item.user.game ?? GameProgress()
        let total = GameTracker.totalMinutes(item, events: evs)
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTile(value: hoursText(total), label: L("وقت اللعب", "Playtime"), icon: "clock")
                StatTile(value: g.completionPercent.map { "\(Int($0))%" } ?? "—", label: L("الإكمال", "Completion"), icon: "chart.pie")
                StatTile(value: g.achievementPercent.map { "\(Int($0))%" } ?? "—", label: L("الإنجازات", "Achievements"), icon: g.platinum ? "trophy.fill" : "trophy")
            }
            .padding(.horizontal, 16)
            HStack {
                Button { showSession = true } label: { Label(L("سجّل جلسة", "Log session"), systemImage: "plus") }.buttonStyle(.borderedProminent)
                Button { showProgress = true } label: { Label(L("التقدم", "Progress"), systemImage: "slider.horizontal.3") }.buttonStyle(.bordered)
                Menu {
                    Button(L("أكملت القصة", "Completed")) { confirmComplete = false }
                    Button(L("أكملتها 100%", "100% completed")) { confirmComplete = true }
                } label: { Label(L("إكمال", "Complete"), systemImage: "checkmark.seal") }.buttonStyle(.bordered)
            }
            .padding(.horizontal, 16)
            Card {
                row(L("المنصة", "Platform"), g.platform)
                row(L("البداية", "Started"), g.startDate.map { dateText($0) })
                row(L("الإكمال", "Completed"), g.completionDate.map { dateText($0) })
                row(L("القصة الرئيسية", "Main story"), g.mainStoryDone ? L("مكتملة", "Done") : nil)
                row(L("المحتوى الجانبي", "Side content"), g.sideContentPercent.map { "\(Int($0))%" })
                row(L("المحتوى الإضافي", "DLC"), g.dlcStatus.isEmpty ? nil : g.dlcStatus)
                row(L("الصعوبة", "Difficulty"), g.difficulty.isEmpty ? nil : g.difficulty)
                row(L("New Game+", "New Game+"), g.newGamePlus ? L("نعم", "Yes") : nil)
                row(L("مرات الإعادة", "Replays"), g.replayCount > 0 ? "\(g.replayCount)" : nil)
                row(L("وقت مسجّل يدويًا", "Manual playtime"), g.baselineMinutes > 0 ? hoursText(g.baselineMinutes) : nil)
                if let h = item.meta.timeToBeatHours { row(L("متوسط مدة القصة", "Typical main story"), L("\(fmt1(h)) ساعة", "\(fmt1(h)) h")) }
            }
            .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(title: L("الإنجازات والجوائز", "Achievements & Trophies"), icon: "trophy")
                    Button { showAchievement = true } label: { Image(systemName: "plus.circle") }.padding(.trailing, 16)
                }
                Text(L("تتبّع يدوي — لا مزامنة تلقائية مع PlayStation أو Xbox (لا يوجد تكامل رسمي متاح).", "Manual tracking — no automatic PlayStation/Xbox sync (no supported official integration).")).font(Theme.font(11)).foregroundStyle(Theme.faint).padding(.horizontal, 16)
                ForEach(g.achievements) { a in AchievementRow(item: item, achievement: a).padding(.horizontal, 16) }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: L("جلسات اللعب", "Play sessions"), icon: "calendar")
                ForEach(evs.filter { $0.kind == .play || $0.kind == .complete }.reversed()) { EventRow(event: $0).padding(.horizontal, 16) }
            }
        }
        .sheet(isPresented: $showSession) { LogEventSheet(item: item, kind: .play) }
        .sheet(isPresented: $showProgress) { GameProgressEditor(item: item) }
        .sheet(isPresented: $showAchievement) { AchievementEditor(item: item, existing: nil) }
        .confirmationDialog(L("تسجيل الإكمال بتاريخ اليوم؟", "Record completion today?"), isPresented: Binding(get: { confirmComplete != nil }, set: { if !$0 { confirmComplete = nil } })) {
            Button(L("تأكيد", "Confirm")) { let h = confirmComplete ?? false; model.perform(L("مبروك!", "Congrats!")) { try $0.completeGame(item.id, hundred: h, date: Date()) } }
        }
    }
    @ViewBuilder private func row(_ k: String, _ v: String?) -> some View {
        if let v { HStack { Text(k).font(Theme.font(13)).foregroundStyle(Theme.muted); Spacer(); Text(v).font(Theme.font(13, .medium)) } }
    }
}

struct AchievementRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let achievement: Achievement
    @State private var edit = false
    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.perform { try $0.mutate(item.id) { it in
                    if let i = it.user.game?.achievements.firstIndex(where: { $0.id == achievement.id }) {
                        it.user.game!.achievements[i].unlockedAt = achievement.unlockedAt == nil ? Date() : nil
                    }
                } }
            } label: { Image(systemName: achievement.unlockedAt == nil ? "lock" : "lock.open.fill").foregroundStyle(achievement.unlockedAt == nil ? Theme.faint : tierColor) }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.name).font(Theme.font(13, .semibold))
                if !achievement.detail.isEmpty { Text(achievement.detail).font(Theme.font(11)).foregroundStyle(Theme.muted) }
                if let d = achievement.unlockedAt { Text(dateText(d, style: .short)).font(Theme.font(11)).foregroundStyle(Theme.gold) }
            }
            Spacer()
            Button { edit = true } label: { Image(systemName: "pencil") }.buttonStyle(.plain).foregroundStyle(Theme.muted)
        }
        .cardStyle()
        .sheet(isPresented: $edit) { AchievementEditor(item: item, existing: achievement) }
    }
    private var tierColor: Color {
        switch achievement.tier { case .platinum: return .white; case .gold: return Theme.gold; case .silver: return .gray; case .bronze: return Theme.copper; case .achievement: return Theme.gold }
    }
}

struct AchievementEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    let existing: Achievement?
    @State private var name = ""
    @State private var detail = ""
    @State private var tier = Achievement.Tier.achievement
    @State private var unlocked = false
    @State private var date = Date()
    @State private var note = ""
    @State private var total = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField(L("الاسم", "Name"), text: $name)
                TextField(L("الوصف", "Description"), text: $detail)
                Picker(L("النوع", "Type"), selection: $tier) {
                    Text(L("إنجاز", "Achievement")).tag(Achievement.Tier.achievement)
                    Text(L("برونزية", "Bronze")).tag(Achievement.Tier.bronze)
                    Text(L("فضية", "Silver")).tag(Achievement.Tier.silver)
                    Text(L("ذهبية", "Gold")).tag(Achievement.Tier.gold)
                    Text(L("بلاتينية", "Platinum")).tag(Achievement.Tier.platinum)
                }
                Toggle(L("مفتوح", "Unlocked"), isOn: $unlocked)
                if unlocked { DatePicker(L("تاريخ الفتح", "Unlock date"), selection: $date) }
                TextField(L("ملاحظة", "Note"), text: $note)
                Section(L("العدد الكلي للإنجازات في اللعبة (اختياري)", "Total achievements in the game (optional)")) { TextField("0", text: $total).keyboardType(.numberPad) }
                if existing != nil {
                    Button(L("حذف الإنجاز", "Delete achievement"), role: .destructive) {
                        model.perform { try $0.mutate(item.id) { $0.user.game?.achievements.removeAll { $0.id == existing!.id } } }; dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(existing == nil ? L("إنجاز جديد", "New achievement") : L("تعديل", "Edit")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) { save() }.disabled(name.isEmpty) }
            }
            .onAppear {
                total = item.user.game?.achievementsTotal.map(String.init) ?? ""
                if let a = existing { name = a.name; detail = a.detail; tier = a.tier; unlocked = a.unlockedAt != nil; date = a.unlockedAt ?? Date(); note = a.note }
            }
        }
    }
    private func save() {
        var a = existing ?? Achievement(name: name)
        a.name = name; a.detail = detail; a.tier = tier; a.unlockedAt = unlocked ? date : nil; a.note = note
        let t = Int(total)
        model.perform { try $0.mutate(item.id) { it in
            var g = it.user.game ?? GameProgress()
            if let i = g.achievements.firstIndex(where: { $0.id == a.id }) { g.achievements[i] = a } else { g.achievements.append(a) }
            g.achievementsTotal = t
            it.user.game = g
        } }
        dismiss()
    }
}

struct GameProgressEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var g = GameProgress()
    @State private var hasStart = false
    @State private var hasEnd = false
    @State private var baselineHours = 0.0

    var body: some View {
        let platforms = ["PlayStation 5", "PlayStation 4", "Xbox Series X|S", "Xbox One", "Nintendo Switch", "PC"] + item.meta.platforms
        NavigationStack {
            Form {
                Section(L("المنصة", "Platform")) {
                    Picker(L("المنصة", "Platform"), selection: Binding(get: { g.platform ?? "" }, set: { g.platform = $0.isEmpty ? nil : $0 })) {
                        Text("—").tag("")
                        ForEach(Array(NSOrderedSet(array: platforms)) as? [String] ?? platforms, id: \.self) { Text($0).tag($0) }
                    }
                    TextField(L("منصة أخرى", "Other platform"), text: Binding(get: { g.platform ?? "" }, set: { g.platform = $0.isEmpty ? nil : $0 }))
                }
                Section(L("التواريخ", "Dates")) {
                    Toggle(L("تاريخ البدء", "Start date"), isOn: $hasStart)
                    if hasStart { DatePicker("", selection: Binding(get: { g.startDate ?? Date() }, set: { g.startDate = $0 }), displayedComponents: .date) }
                    Toggle(L("تاريخ الإكمال", "Completion date"), isOn: $hasEnd)
                    if hasEnd { DatePicker("", selection: Binding(get: { g.completionDate ?? Date() }, set: { g.completionDate = $0 }), displayedComponents: .date) }
                }
                Section(L("التقدم", "Progress")) {
                    PercentSlider(title: L("نسبة الإكمال", "Completion"), value: $g.completionPercent)
                    Toggle(L("أكملت القصة الرئيسية", "Main story completed"), isOn: $g.mainStoryDone)
                    PercentSlider(title: L("المحتوى الجانبي", "Side content"), value: $g.sideContentPercent)
                    TextField(L("حالة المحتوى الإضافي (DLC)", "DLC status"), text: $g.dlcStatus)
                    TextField(L("الصعوبة (أو رقم 1–5)", "Difficulty (or 1–5)"), text: $g.difficulty)
                    Toggle("New Game+", isOn: $g.newGamePlus)
                    Stepper(L("مرات الإعادة: \(g.replayCount)", "Replays: \(g.replayCount)"), value: $g.replayCount, in: 0...99)
                }
                Section {
                    Stepper(L("وقت لعب سابق: \(fmt1(baselineHours)) ساعة", "Earlier playtime: \(fmt1(baselineHours)) h"), value: $baselineHours, in: 0...5000, step: 0.5)
                } footer: { Text(L("للوقت الذي لعبته قبل استخدام التطبيق (مثلًا من إحصائيات المنصة). الجلسات المسجّلة تُضاف إليه.", "For time played before using the app (e.g. from your console's stats). Logged sessions are added to it.")) }
                Section(L("الاهتمام (لترتيب قائمة الانتظار)", "Interest (backlog priority)")) {
                    Picker(L("الاهتمام", "Interest"), selection: Binding(get: { item.user.interest ?? 0 }, set: { v in model.perform { try $0.mutate(item.id) { $0.user.interest = v == 0 ? nil : v } } })) {
                        Text("—").tag(0); ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تقدم اللعبة", "Game progress")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    var x = g
                    if !hasStart { x.startDate = nil }
                    if !hasEnd { x.completionDate = nil }
                    x.baselineMinutes = Int(baselineHours * 60)
                    model.perform(L("حُفظ", "Saved")) { try $0.mutate(item.id) { $0.user.game = x } }
                    dismiss()
                } }
            }
            .onAppear {
                g = item.user.game ?? GameProgress()
                hasStart = g.startDate != nil; hasEnd = g.completionDate != nil; baselineHours = Double(g.baselineMinutes) / 60
            }
        }
    }
}

struct PercentSlider: View {
    let title: String
    @Binding var value: Double?
    var body: some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text(value.map { "\(Int($0))%" } ?? "—").foregroundStyle(Theme.gold) }
            Slider(value: Binding(get: { value ?? 0 }, set: { value = $0 }), in: 0...100, step: 1)
        }
    }
}
