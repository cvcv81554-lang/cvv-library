import SwiftUI
import CVVCore

enum Tab: String, CaseIterable, Identifiable {
    case home, library, search, activity, profile
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return L("الرئيسية", "Home")
        case .library: return L("المكتبة", "Library")
        case .search: return L("بحث", "Search")
        case .activity: return L("النشاط", "Activity")
        case .profile: return L("ملفي", "Profile")
        }
    }
    var icon: String {
        switch self {
        case .home: return "house"
        case .library: return "square.grid.2x2"
        case .search: return "magnifyingglass"
        case .activity: return "calendar"
        case .profile: return "person.crop.circle"
        }
    }
}

/// Destinations pushed on any tab's navigation stack.
enum Route: Hashable {
    case item(String)
    case list(String)
    case person(String)
    case backlog
    case duplicates
    case lists
    case reviews
    case stats
    case recap(Int)
    case taste
    case importReview
    case importReport
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .item(let id): ItemDetailView(itemID: id)
        case .list(let id): ListDetailView(listID: id)
        case .person(let name): PersonView(name: name)
        case .backlog: BacklogView()
        case .duplicates: DuplicatesView()
        case .lists: AllListsView()
        case .reviews: ReviewsView()
        case .stats: StatsView().navigationTitle(L("الإحصائيات", "Statistics"))
        case .recap(let y): YearRecapView(year: y)
        case .taste: TasteView()
        case .importReview: ImportReviewView()
        case .importReport: ImportReportView()
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .home

    var body: some View {
        ZStack(alignment: .bottom) {
            if let err = model.loadError {
                EmptyStateView(icon: "exclamationmark.triangle", title: L("تعذّر فتح قاعدة البيانات", "Couldn't open the database"), message: err)
            } else {
                TabView(selection: $tab) {
                    ForEach(Tab.allCases) { t in
                        NavigationStack {
                            screen(t)
                                .navigationDestination(for: Route.self) { RouteView(route: $0) }
                                .toolbarBackground(Theme.bg, for: .navigationBar)
                        }
                        .tabItem { Label(t.title, systemImage: t.icon) }
                        .tag(t)
                    }
                }
            }
            if let t = model.toast {
                Text(t).font(Theme.font(14, .medium)).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.raised, in: Capsule())
                    .padding(.bottom, 70).transition(.opacity)
                    .task(id: t) { try? await Task.sleep(nanoseconds: 2_400_000_000); model.toast = nil }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .screenBackground()
        .overlay { if model.obscured { PrivacyCover() } }
        .overlay { if model.locked { LockView() } }
    }

    @ViewBuilder private func screen(_ t: Tab) -> some View {
        switch t {
        case .home: HomeView()
        case .library: LibraryView()
        case .search: SearchView()
        case .activity: ActivityView()
        case .profile: ProfileView()
        }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            Text("cvv").font(Theme.font(40, .bold)).foregroundStyle(Theme.accent)
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var failed = 0
    @State private var lockedUntil: Date?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock").font(.system(size: 32, weight: .light)).foregroundStyle(Theme.accent)
                Text("cvv Library").font(Theme.title)
                if Privacy.hasPasscode {
                    SecureField(L("رمز الدخول", "Passcode"), text: $code)
                        .keyboardType(.numberPad).textContentType(.password)
                        .multilineTextAlignment(.center).font(Theme.font(20))
                        .padding().background(Theme.surface, in: RoundedRectangle(cornerRadius: 12)).frame(maxWidth: 240)
                        .onSubmit(check)
                        .disabled(lockedUntil.map { $0 > Date() } ?? false)
                    Button(L("فتح", "Unlock"), action: check).buttonStyle(.borderedProminent)
                    if failed > 0 { Text(L("رمز غير صحيح (\(failed))", "Wrong passcode (\(failed))")).font(Theme.caption).foregroundStyle(Theme.heart) }
                }
                Button { Task { await biometric() } } label: { Label(L("Face ID / رمز الجهاز", "Face ID / device passcode"), systemImage: "faceid") }
                    .buttonStyle(.bordered)
            }
            .padding()
        }
        .task { await biometric() }
    }

    private func check() {
        if let u = lockedUntil, u > Date() { return }
        if Privacy.check(code) { model.locked = false; failed = 0 } else {
            failed += 1; code = ""
            if failed >= 5 { lockedUntil = Date().addingTimeInterval(Double(min(300, 30 * (failed - 4)))) }
        }
    }
    private func biometric() async {
        if await Privacy.biometric(reason: L("فتح مكتبتك", "Unlock your library")) { model.locked = false }
    }
}
