import SwiftUI
import CVVCore

enum Tab: String, CaseIterable, Identifiable {
    case home, library, discover, journal, stats, intelligence
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return L("الرئيسية", "Home")
        case .library: return L("مكتبتي", "My Library")
        case .discover: return L("اكتشف", "Discover")
        case .journal: return L("يومياتي", "Journal")
        case .stats: return L("إحصائياتي", "Statistics")
        case .intelligence: return L("الذكاء", "Intelligence")
        }
    }
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "books.vertical.fill"
        case .discover: return "sparkle.magnifyingglass"
        case .journal: return "calendar"
        case .stats: return "chart.bar.fill"
        case .intelligence: return "brain.head.profile"
        }
    }
}

/// Destinations pushed on the navigation stack.
enum Route: Hashable {
    case item(String)
    case list(String)
    case person(String)
    case backlog
    case duplicates
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .home
    @State private var paths: [Tab: NavigationPath] = [:]
    @State private var showSearch = false
    @State private var showAdd = false
    @State private var showSettings = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if let err = model.loadError {
                EmptyStateView(icon: "exclamationmark.triangle", title: L("تعذّر فتح قاعدة البيانات", "Couldn't open the database"), message: err)
            } else {
                content
            }
            if let t = model.toast {
                Text(t).font(Theme.font(14, .medium)).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.raised, in: Capsule()).overlay(Capsule().stroke(Theme.gold.opacity(0.4)))
                    .padding(.bottom, 96).transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t) { try? await Task.sleep(nanoseconds: 2_600_000_000); withAnimation { model.toast = nil } }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.spring(duration: 0.3), value: model.toast)
        .screenBackground()
        .overlay { if model.obscured { PrivacyCover() } }
        .overlay { if model.locked { LockView() } }
        .sheet(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $showAdd) { QuickAddView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            NavigationStack(path: binding(for: tab)) {
                screen(tab)
                    .navigationTitle(tab.title)
                    .navigationBarTitleDisplayMode(.large)
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel(L("الإعدادات", "Settings"))
                            if model.privateMode { Image(systemName: "eye.slash.fill").foregroundStyle(Theme.wine).accessibilityLabel(L("الوضع الخاص", "Private mode")) }
                        }
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel(L("بحث", "Search"))
                            Button { showAdd = true } label: { Image(systemName: "plus.circle.fill").symbolRenderingMode(.hierarchical) }.accessibilityLabel(L("إضافة سريعة", "Quick Add"))
                        }
                    }
                    .navigationDestination(for: Route.self) { r in
                        switch r {
                        case .item(let id): ItemDetailView(itemID: id)
                        case .list(let id): ListDetailView(listID: id)
                        case .person(let name): PersonView(name: name)
                        case .backlog: BacklogView()
                        case .duplicates: DuplicatesView()
                        }
                    }
                    .toolbarBackground(Theme.bg, for: .navigationBar)
            }
            TabBar(tab: $tab) { t in
                if t == tab { paths[t] = NavigationPath() }   // tapping the current tab pops to its root
                tab = t
            }
        }
    }

    private func binding(for t: Tab) -> Binding<NavigationPath> {
        Binding(get: { paths[t] ?? NavigationPath() }, set: { paths[t] = $0 })
    }

    @ViewBuilder private func screen(_ t: Tab) -> some View {
        switch t {
        case .home: HomeView()
        case .library: LibraryView()
        case .discover: DiscoverView()
        case .journal: JournalView()
        case .stats: StatsView()
        case .intelligence: IntelligenceView()
        }
    }
}

/// Six sections in one bar (the system TabView would fold the sixth into "More").
struct TabBar: View {
    @Binding var tab: Tab
    var select: (Tab) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases) { t in
                Button { select(t) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 18, weight: t == tab ? .semibold : .regular))
                        Text(t.title).font(Theme.font(10, t == tab ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .foregroundStyle(t == tab ? AnyShapeStyle(Theme.goldGradient) : AnyShapeStyle(Theme.faint))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(Theme.charcoal.opacity(0.98).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 10) {
                Text("cvv").font(Theme.font(44, .bold)).foregroundStyle(Theme.goldGradient)
                Text("Library").font(Theme.font(16, .medium)).foregroundStyle(Theme.muted)
            }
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
                Image(systemName: "lock.fill").font(.system(size: 36)).foregroundStyle(Theme.goldGradient)
                Text("cvv Library").font(Theme.font(24, .bold))
                if Privacy.hasPasscode {
                    SecureField(L("رمز الدخول", "Passcode"), text: $code)
                        .keyboardType(.numberPad).textContentType(.password)
                        .multilineTextAlignment(.center).font(Theme.font(20))
                        .padding().background(Theme.surface, in: RoundedRectangle(cornerRadius: 12)).frame(maxWidth: 240)
                        .onSubmit(check)
                        .disabled(lockedUntil.map { $0 > Date() } ?? false)
                    Button(L("فتح", "Unlock"), action: check).buttonStyle(.borderedProminent)
                    if failed > 0 { Text(L("رمز غير صحيح (\(failed))", "Wrong passcode (\(failed))")).font(Theme.font(13)).foregroundStyle(Theme.wine) }
                }
                Button { Task { await biometric() } } label: { Label(L("فتح بـ Face ID / رمز الجهاز", "Unlock with Face ID / device passcode"), systemImage: "faceid") }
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
