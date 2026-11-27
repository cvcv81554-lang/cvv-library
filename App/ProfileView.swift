import SwiftUI
import PhotosUI
import CVVCore

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var showEdit = false
    @State private var showSettings = false
    @State private var pickFor: MediaKind?

    var body: some View {
        let p = model.profile
        let visible = model.items.filter { !$0.user.hidden }
        let year = Day.cal.component(.year, from: Date())
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                header(p)
                HStack(spacing: Theme.s4) {
                    StatTile(value: "\(visible.filter { $0.kind == .movie && $0.isDone }.count)", label: L("أفلام شاهدتها", "Films watched"))
                    StatTile(value: "\(visible.filter { $0.kind == .tv && $0.isDone }.count)", label: L("مسلسلات أكملتها", "Shows completed"))
                    StatTile(value: "\(visible.filter { $0.kind == .game && $0.isDone }.count)", label: L("ألعاب أنهيتها", "Games finished"))
                    StatTile(value: "\(visible.filter { $0.user.rating != nil }.count)", label: L("تقييمات", "Ratings"))
                }
                .padding(.horizontal, Theme.s4)

                if p.shows(.favorites) {
                    ForEach(MediaKind.allCases) { k in favoritesRow(k, p) }
                }
                if p.shows(.genres) { genresRow(p) }
                if p.shows(.activity) { recent }
                VStack(spacing: 0) {
                    if p.shows(.diary) { link(L("اليوميات", "Diary"), "calendar", count: model.events.count) { ActivityView() } }
                    if p.shows(.reviews) { routeLink(L("المراجعات", "Reviews"), "text.quote", count: model.items.filter { !$0.user.review.isEmpty }.count, .reviews) }
                    if p.shows(.lists) { routeLink(L("القوائم", "Lists"), "list.bullet.rectangle", count: model.lists.count, .lists) }
                    if p.shows(.stats) { routeLink(L("الإحصائيات", "Statistics"), "chart.bar", count: nil, .stats) }
                    if p.shows(.recap) { routeLink(L("حصاد \(String(year))", "\(String(year)) in review"), "sparkles.rectangle.stack", count: nil, .recap(year)) }
                    if p.shows(.taste) { routeLink(L("ذوقي (الذكاء)", "My taste (AI)"), "sparkles", count: nil, .taste) }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
                .padding(.horizontal, Theme.s4)
                Text(L("ملفك خاص ومحلي على جهازك فقط.", "Your profile is private and stays on this device.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4)
            }
            .padding(.bottom, Theme.s6)
        }
        .screenBackground()
        .navigationTitle(L("ملفي", "Profile"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { showEdit = true } label: { Text(L("تعديل", "Edit")) } }
            ToolbarItem(placement: .topBarLeading) { Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel(L("الإعدادات", "Settings")) }
        }
        .sheet(isPresented: $showEdit) { EditProfileView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: Binding(get: { pickFor.map { KindBox(kind: $0) } }, set: { pickFor = $0?.kind })) { b in FavoritesPicker(kind: b.kind) }
    }

    private func header(_ p: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let d = p.coverJPEG, let img = UIImage(data: d), !model.hideArtwork { Image(uiImage: img).resizable().scaledToFill() }
                else { LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.bg], startPoint: .topLeading, endPoint: .bottomTrailing) }
            }
            .frame(height: 150).frame(maxWidth: .infinity).clipped()
            .overlay(LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom))
            HStack(alignment: .bottom, spacing: Theme.s3) {
                avatar(p).frame(width: 84, height: 84).clipShape(Circle()).overlay(Circle().stroke(Theme.bg, lineWidth: 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.displayName.isEmpty ? L("اسمك", "Your name") : p.displayName).font(Theme.title).foregroundStyle(p.displayName.isEmpty ? Theme.faint : Theme.text)
                    if !p.username.isEmpty { Text("@" + p.username).font(Theme.caption).foregroundStyle(Theme.muted) }
                }
                Spacer()
            }
            .padding(.horizontal, Theme.s4).offset(y: -36).padding(.bottom, -36)
            if !p.bio.isEmpty { Text(p.bio).font(Theme.body).foregroundStyle(Theme.text.opacity(0.85)).padding(.horizontal, Theme.s4).padding(.top, Theme.s3) }
        }
    }

    @ViewBuilder private func avatar(_ p: UserProfile) -> some View {
        if let d = p.avatarJPEG, let img = UIImage(data: d) { Image(uiImage: img).resizable().scaledToFill() }
        else {
            ZStack { Theme.raised; Text(String((p.displayName.isEmpty ? "cvv" : p.displayName).prefix(1)).uppercased()).font(Theme.font(32, .bold)).foregroundStyle(Theme.accent) }
        }
    }

    private func favoritesRow(_ k: MediaKind, _ p: UserProfile) -> some View {
        let ids = p.favorites(k).filter { model.item($0) != nil }
        let title = k == .movie ? L("أفلامي المفضلة", "Favorite films") : k == .tv ? L("مسلسلاتي المفضلة", "Favorite shows") : L("ألعابي المفضلة", "Favorite games")
        return VStack(alignment: .leading, spacing: Theme.s2) {
            SectionHeader(title: title, action: L("اختر", "Choose")) { pickFor = k }
            HStack(spacing: Theme.s2) {
                ForEach(0..<4, id: \.self) { i in
                    if i < ids.count, let it = model.item(ids[i]) {
                        PosterCard(item: it, width: 80, showTitle: false)
                    } else {
                        Button { pickFor = k } label: {
                            RoundedRectangle(cornerRadius: 8).fill(Theme.surface).frame(width: 80, height: 120)
                                .overlay(Image(systemName: "plus").foregroundStyle(Theme.faint))
                        }
                        .buttonStyle(.plain).accessibilityLabel(L("اختر مفضلة", "Choose a favorite"))
                    }
                }
            }
            .padding(.horizontal, Theme.s4)
        }
    }

    private func genresRow(_ p: UserProfile) -> some View {
        // Chosen genres first; otherwise the genres you finish and rate most (from your records).
        let auto = StatsEngine.compute(items: model.items, events: model.events).genres.prefix(6).map(\.name)
        let genres = p.favoriteGenres.isEmpty ? Array(auto) : p.favoriteGenres
        return VStack(alignment: .leading, spacing: Theme.s2) {
            SectionHeader(title: L("أنواعي المفضلة", "Favorite genres"))
            if genres.isEmpty { Text(L("تظهر بعد إضافة أعمال لها أنواع.", "Appears once your titles have genres.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4) }
            FlowRow(items: genres) { Pill(text: $0) }.padding(.horizontal, Theme.s4)
            if p.favoriteGenres.isEmpty && !genres.isEmpty { Text(L("محسوبة من مكتبتك — يمكنك اختيارها من «تعديل».", "Computed from your library — pick your own in Edit.")).font(Theme.caption).foregroundStyle(Theme.faint).padding(.horizontal, Theme.s4) }
        }
    }

    @ViewBuilder private var recent: some View {
        let ev = Array(model.events.suffix(4).reversed())
        if !ev.isEmpty {
            VStack(alignment: .leading, spacing: Theme.s2) {
                SectionHeader(title: L("النشاط الأخير", "Recent activity"))
                VStack(spacing: 0) { ForEach(ev) { e in if let it = model.item(e.itemID) { ActivityRow(event: e, item: it) } } }.padding(.horizontal, Theme.s4)
            }
        }
    }

    private func rowLabel(_ title: String, _ icon: String, _ count: Int?) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 24).foregroundStyle(Theme.accent)
            Text(title).font(Theme.font(15))
            Spacer()
            if let count { Text("\(count)").font(Theme.font(14)).foregroundStyle(Theme.muted) }
            Image(systemName: "chevron.forward").font(.system(size: 12)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, Theme.s4).padding(.vertical, 14).contentShape(Rectangle())
    }
    private func routeLink(_ title: String, _ icon: String, count: Int?, _ r: Route) -> some View {
        NavigationLink(value: r) { rowLabel(title, icon, count) }.buttonStyle(.plain)
    }
    private func link<D: View>(_ title: String, _ icon: String, count: Int?, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: { rowLabel(title, icon, count) }.buttonStyle(.plain)
    }
}

struct KindBox: Identifiable { let kind: MediaKind; var id: String { kind.rawValue } }

/// Choose up to 4 favorites for a category, in order.
struct FavoritesPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: MediaKind
    @State private var chosen: [String] = []
    @State private var query = ""
    var body: some View {
        let pool = LibraryFilter.myOrder(model.items.filter { $0.kind == kind && !$0.user.hidden })
        let shown = query.isEmpty ? pool : SearchIndex.search(pool, query)
        NavigationStack {
            List {
                Section(L("المختارة (\(chosen.count)/4) — اسحب لإعادة الترتيب", "Chosen (\(chosen.count)/4) — drag to reorder")) {
                    ForEach(chosen, id: \.self) { id in if let it = model.item(id) { Text(it.displayTitle) } }
                        .onMove { chosen.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { chosen.remove(atOffsets: $0) }
                }
                Section {
                    ForEach(shown) { it in
                        Button {
                            if let i = chosen.firstIndex(of: it.id) { chosen.remove(at: i) } else if chosen.count < 4 { chosen.append(it.id) }
                        } label: {
                            HStack {
                                Text(it.displayTitle).foregroundStyle(Theme.text)
                                Spacer()
                                if chosen.contains(it.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .disabled(!chosen.contains(it.id) && chosen.count >= 4)
                    }
                }
            }
            .plainList()
            .searchable(text: $query)
            .environment(\.editMode, .constant(.active))
            .navigationTitle(Theme.kindName(kind, plural: true)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    var p = model.profile; p.setFavorites(kind, chosen); model.saveProfile(p); dismiss()
                } }
            }
            .onAppear { chosen = model.profile.favorites(kind) }
        }
    }
}

struct EditProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var p = UserProfile()
    @State private var avatarItem: PhotosPickerItem?
    @State private var coverItem: PhotosPickerItem?
    @State private var genres = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(L("الصور", "Images")) {
                    PhotosPicker(selection: $avatarItem, matching: .images) { Label(p.avatarJPEG == nil ? L("اختر صورة شخصية", "Choose a profile picture") : L("غيّر الصورة الشخصية", "Change profile picture"), systemImage: "person.crop.circle") }
                    PhotosPicker(selection: $coverItem, matching: .images) { Label(p.coverJPEG == nil ? L("اختر صورة غلاف", "Choose a cover image") : L("غيّر صورة الغلاف", "Change cover image"), systemImage: "photo") }
                    if p.avatarJPEG != nil { Button(L("إزالة الصورة الشخصية", "Remove profile picture"), role: .destructive) { p.avatarJPEG = nil } }
                    if p.coverJPEG != nil { Button(L("إزالة الغلاف", "Remove cover"), role: .destructive) { p.coverJPEG = nil } }
                }
                Section(L("عنك", "About you")) {
                    TextField(L("الاسم الظاهر", "Display name"), text: $p.displayName)
                    TextField(L("اسم المستخدم (محلي)", "Username (local)"), text: $p.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(L("نبذة", "Bio"), text: $p.bio, axis: .vertical).lineLimit(2...5)
                    TextField(L("أنواعك المفضلة (افصل بفاصلة)", "Favorite genres (comma separated)"), text: $genres)
                }
                Section(L("الأقسام الظاهرة", "Visible sections")) {
                    ForEach(UserProfile.Section.allCases, id: \.self) { s in
                        Toggle(sectionName(s), isOn: Binding(get: { !p.hiddenSections.contains(s) }, set: { on in
                            if on { p.hiddenSections.removeAll { $0 == s } } else if !p.hiddenSections.contains(s) { p.hiddenSections.append(s) }
                        }))
                    }
                }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(L("تعديل الملف", "Edit profile")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save")) {
                    p.favoriteGenres = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    model.saveProfile(p); dismiss()
                } }
            }
            .onAppear { p = model.profile; genres = p.favoriteGenres.joined(separator: ", ") }
            .onChange(of: avatarItem) { _, v in Task { if let d = await load(v, maxSide: 512) { p.avatarJPEG = d } } }
            .onChange(of: coverItem) { _, v in Task { if let d = await load(v, maxSide: 1400) { p.coverJPEG = d } } }
        }
    }

    /// Downscaled JPEG so the profile stays small (it is stored locally and included in backups).
    private func load(_ item: PhotosPickerItem?, maxSide: CGFloat) async -> Data? {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let out = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.82)
    }
    private func sectionName(_ s: UserProfile.Section) -> String {
        switch s {
        case .favorites: return L("المفضلات", "Favorites")
        case .genres: return L("الأنواع المفضلة", "Favorite genres")
        case .activity: return L("النشاط الأخير", "Recent activity")
        case .reviews: return L("المراجعات", "Reviews")
        case .lists: return L("القوائم", "Lists")
        case .diary: return L("اليوميات", "Diary")
        case .stats: return L("الإحصائيات", "Statistics")
        case .recap: return L("حصاد السنة", "Year in review")
        case .taste: return L("الذوق (الذكاء)", "Taste (AI)")
        }
    }
}

/// All written reviews, newest rating first.
struct ReviewsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let items = model.items.filter { !$0.user.review.isEmpty }.sorted { ($0.user.ratingDate ?? $0.user.updatedAt) > ($1.user.ratingDate ?? $1.user.updatedAt) }
        List {
            if items.isEmpty { EmptyStateView(icon: "text.quote", title: L("لا مراجعات بعد", "No reviews yet"), message: L("اكتب مراجعة من صفحة أي عمل.", "Write one from any title's page.")).listRowBackground(Color.clear) }
            ForEach(items) { it in
                NavigationLink(value: Route.item(it.id)) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(it.displayTitle).font(Theme.font(15, .semibold))
                            if let y = it.year { Text(String(y)).font(Theme.caption).foregroundStyle(Theme.muted) }
                            Spacer()
                            if let s = it.user.stars { StarsView(stars: s, size: 10) }
                        }
                        Text(it.user.review).font(Theme.font(14)).foregroundStyle(Theme.text.opacity(0.85)).lineLimit(5)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .plainList()
        .navigationTitle(L("المراجعات", "Reviews"))
    }
}

struct AllListsView: View {
    @State private var showNew = false
    var body: some View {
        ListsSection(showNew: $showNew)
            .screenBackground()
            .navigationTitle(L("القوائم", "Lists"))
            .sheet(isPresented: $showNew) { ListEditor(list: nil) }
    }
}

/// Year in review, computed from your records (only things with real dates count).
struct YearRecapView: View {
    @Environment(AppModel.self) private var model
    @State var year: Int
    var body: some View {
        let r = YearRecap.compute(year: year, items: model.items, events: model.events)
        let years = Array(Set(model.events.map { Day.cal.component(.year, from: $0.date) } + [Day.cal.component(.year, from: Date())])).sorted(by: >)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s5) {
                Picker(L("السنة", "Year"), selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, Theme.s4)
                if r.isEmpty {
                    EmptyStateView(icon: "calendar.badge.exclamationmark", title: L("لا نشاط مؤرخ في \(String(year))", "No dated activity in \(String(year))"),
                                   message: L("الحصاد يُبنى من المشاهدات والجلسات والتقييمات المؤرخة فقط. العناصر المستوردة بلا تواريخ لا تُحتسب.", "The recap uses only dated viewings, sessions and ratings. Imported items without dates aren't counted."))
                } else {
                    Text(summary(r)).font(Theme.font(17, .medium)).padding(.horizontal, Theme.s4)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.s4) {
                        StatTile(value: "\(r.moviesWatched)", label: L("مشاهدات أفلام", "Film viewings"))
                        StatTile(value: "\(r.episodes)", label: L("حلقات", "Episodes"))
                        StatTile(value: "\(r.gamesCompleted)", label: L("ألعاب أُنهيت", "Games finished"))
                        StatTile(value: hoursText(r.minutesWatched), label: L("مشاهدة", "Watched"))
                        StatTile(value: hoursText(r.minutesPlayed), label: L("لعب", "Played"))
                        StatTile(value: "\(r.activeDays)", label: L("أيام نشطة", "Active days"))
                    }
                    .padding(.horizontal, Theme.s4)
                    if !r.topRated.isEmpty {
                        Shelf(title: L("الأعلى تقييمًا هذه السنة", "Top rated this year")) { ForEach(r.topRated, id: \.self) { id in if let it = model.item(id) { PosterCard(item: it, width: 96) } } }
                    }
                    if !r.topGenres.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.s2) {
                            SectionHeader(title: L("الأنواع الأكثر حضورًا", "Most-watched genres"))
                            FlowRow(items: r.topGenres.map { "\($0.name) · \($0.count)" }) { Pill(text: $0) }.padding(.horizontal, Theme.s4)
                        }
                    }
                }
            }
            .padding(.vertical, Theme.s3)
        }
        .screenBackground()
        .navigationTitle(L("حصاد السنة", "Year in review"))
    }
    private func summary(_ r: YearRecap) -> String {
        var ar: [String] = [], en: [String] = []
        if let m = r.busiestMonth {
            let f = DateFormatter(); f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en")
            let name = f.monthSymbols[m.month - 1]
            ar.append("أنشط شهر كان \(name) (\(m.count) نشاط)."); en.append("Your busiest month was \(name) (\(m.count) entries).")
        }
        if let a = r.averageStars { ar.append("متوسط تقييماتك \(starsText(a)) من 5 على \(r.ratingsGiven) تقييم."); en.append("You averaged \(starsText(a))/5 across \(r.ratingsGiven) ratings.") }
        if r.rewatches > 0 { ar.append("أعدت مشاهدة \(r.rewatches) أفلام."); en.append("You rewatched \(r.rewatches) films.") }
        if let f = r.firstEntry, let it = model.item(f) { ar.append("بدأت السنة بـ«\(it.displayTitle)»."); en.append("You opened the year with “\(it.displayTitle)”.") }
        return (Lang.isArabic ? ar : en).joined(separator: " ")
    }
}
