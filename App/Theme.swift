import SwiftUI
import CoreText
import CVVCore

/// Interface language. Arabic first (RTL), English second (LTR). The root view is rebuilt when it changes.
enum Lang {
    static var isArabic = true
}
func L(_ ar: String, _ en: String) -> String { Lang.isArabic ? ar : en }

/// cvv Library identity: cinema-dark (black & charcoal), gold and copper accents, a touch of burgundy.
enum Theme {
    static let bg = Color(red: 0.035, green: 0.035, blue: 0.04)
    static let charcoal = Color(red: 0.09, green: 0.09, blue: 0.10)
    static let surface = Color(red: 0.12, green: 0.115, blue: 0.125)
    static let raised = Color(red: 0.16, green: 0.15, blue: 0.16)
    static let line = Color.white.opacity(0.08)
    static let gold = Color(red: 0.89, green: 0.73, blue: 0.40)
    static let copper = Color(red: 0.80, green: 0.50, blue: 0.32)
    static let burgundy = Color(red: 0.42, green: 0.09, blue: 0.16)
    static let wine = Color(red: 0.62, green: 0.18, blue: 0.27)
    static let muted = Color.white.opacity(0.58)
    static let faint = Color.white.opacity(0.35)
    static let ok = Color(red: 0.46, green: 0.78, blue: 0.56)
    static let warn = Color(red: 0.95, green: 0.62, blue: 0.30)
    static let goldGradient = LinearGradient(colors: [gold, copper], startPoint: .topLeading, endPoint: .bottomTrailing)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "IBMPlexSansArabic-Bold"
        case .semibold: name = "IBMPlexSansArabic-SemiBold"
        case .medium: name = "IBMPlexSansArabic-Medium"
        default: name = "IBMPlexSansArabic-Regular"
        }
        return .custom(name, size: size, relativeTo: size >= 20 ? .title2 : size >= 15 ? .body : .caption)
    }

    static func registerFonts() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func kindIcon(_ k: MediaKind) -> String { ["movie": "film", "tv": "tv", "game": "gamecontroller"][k.rawValue]! }
    static func kindName(_ k: MediaKind, plural: Bool = false) -> String {
        switch k {
        case .movie: return plural ? L("أفلام", "Movies") : L("فيلم", "Movie")
        case .tv: return plural ? L("مسلسلات", "TV Shows") : L("مسلسل", "TV Show")
        case .game: return plural ? L("ألعاب", "Games") : L("لعبة", "Game")
        }
    }
}

extension TrackStatus {
    var label: String {
        switch self {
        case .wantToWatch: return L("أريد مشاهدته", "Want to Watch")
        case .watched: return L("شاهدته", "Watched")
        case .rewatched: return L("أعدت مشاهدته", "Rewatched")
        case .planning: return L("أخطط لمشاهدته", "Planning to Watch")
        case .watching: return L("أشاهده", "Watching")
        case .completed: return L("مكتمل", "Completed")
        case .dropped: return L("تركته", "Dropped")
        case .rewatching: return L("أعيد مشاهدته", "Rewatching")
        case .wishlist: return L("قائمة الأمنيات", "Wishlist")
        case .backlog: return L("قائمة الانتظار", "Backlog")
        case .playing: return L("ألعبها", "Currently Playing")
        case .completed100: return L("مكتملة 100%", "100% Completed")
        case .replaying: return L("أعيد لعبها", "Replaying")
        case .onHold: return L("متوقف مؤقتًا", "On Hold")
        case .abandoned: return L("تركته", "Abandoned")
        }
    }
    var color: Color {
        if isDone { return Theme.ok }
        if isActive { return Theme.gold }
        if isStopped { return Theme.wine }
        if self == .onHold { return Theme.warn }
        return Theme.muted
    }
}

extension MediaItem {
    var displayTitle: String { meta.displayTitle(arabic: Lang.isArabic) }
    var subtitle: String {
        var p: [String] = []
        if let y = year { p.append(String(y)) }
        if kind == .movie, let r = meta.runtime { p.append(L("\(r) د", "\(r) min")) }
        if kind == .tv, !meta.seasons.isEmpty { p.append(L("\(meta.seasons.filter { $0.number > 0 }.count) مواسم", "\(meta.seasons.filter { $0.number > 0 }.count) seasons")) }
        if kind == .game, let h = meta.timeToBeatHours { p.append(L("\(Int(h)) ساعة", "\(Int(h)) h")) }
        if let g = meta.genres.first { p.append(g) }
        return p.joined(separator: " · ")
    }
}

func fmt1(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }
func hoursText(_ minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return L("\(m) د", "\(m)m") }
    return m == 0 ? L("\(h) س", "\(h)h") : L("\(h) س \(m) د", "\(h)h \(m)m")
}
func dateText(_ d: Date, style: DateFormatter.Style = .medium) -> String {
    let f = DateFormatter(); f.dateStyle = style; f.timeStyle = .none
    f.locale = Locale(identifier: Lang.isArabic ? "ar" : "en")
    f.calendar = Calendar(identifier: .gregorian)
    return f.string(from: d)
}

// MARK: - Components

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line))
    }
}

struct SectionTitle: View {
    let title: String
    var icon: String? = nil
    var trailing: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).foregroundStyle(Theme.gold).font(.system(size: 14, weight: .semibold)) }
            Text(title).font(Theme.font(17, .bold))
            Spacer()
            if let trailing, let action {
                Button(trailing, action: action).font(Theme.font(13, .medium)).foregroundStyle(Theme.gold)
            }
        }
        .padding(.horizontal, 16)
    }
}

/// Half-point rating on a 0–10 scale, drawn as five stars (each star = 2 points).
struct RatingStars: View {
    let value: Double
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                let v = value / 2 - Double(i)
                Image(systemName: v >= 1 ? "star.fill" : v >= 0.5 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size)).foregroundStyle(Theme.gold)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityLabel(L("التقييم \(fmt1(value)) من 10", "Rating \(fmt1(value)) of 10"))
    }
}

struct ScoreBadge: View {
    let value: Double
    var predicted = false
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: predicted ? "sparkles" : "star.fill").font(.system(size: 9, weight: .bold))
            Text(fmt1(value)).font(Theme.font(12, .bold))
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(predicted ? AnyShapeStyle(Theme.burgundy.opacity(0.85)) : AnyShapeStyle(Color.black.opacity(0.7)), in: Capsule())
        .foregroundStyle(predicted ? Color.white : Theme.gold)
        .accessibilityLabel(predicted ? L("تقييم متوقع \(fmt1(value))", "Predicted \(fmt1(value))") : L("تقييمي \(fmt1(value))", "My rating \(fmt1(value))"))
    }
}

struct Chip: View {
    let text: String
    var selected = false
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 11)) }
            Text(text).font(Theme.font(13, selected ? .semibold : .regular)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(selected ? AnyShapeStyle(Theme.goldGradient) : AnyShapeStyle(Theme.surface), in: Capsule())
        .foregroundStyle(selected ? Color.black : Color.white)
        .overlay(Capsule().stroke(selected ? Color.clear : Theme.line))
    }
}

struct EmptyStateView: View {
    let icon: String, title: String, message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.goldGradient)
            Text(title).font(Theme.font(18, .bold)).multilineTextAlignment(.center)
            Text(message).font(Theme.font(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .padding(28).frame(maxWidth: .infinity)
    }
}

struct StatTile: View {
    let value: String, label: String
    var icon: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let icon { Image(systemName: icon).foregroundStyle(Theme.gold).font(.system(size: 14)) }
            Text(value).font(Theme.font(22, .bold)).foregroundStyle(Theme.goldGradient).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.font(12)).foregroundStyle(Theme.muted).lineLimit(2)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ProgressBar: View {
    let value: Double   // 0…1
    var color: Color = Theme.gold
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(color).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .frame(height: 5)
    }
}

/// Wrapping row of chips.
struct FlowRow<Item: Hashable, V: View>: View {
    let items: [Item]
    var spacing: CGFloat = 6
    @ViewBuilder var content: (Item) -> V
    var body: some View {
        FlowLayout(spacing: spacing) { ForEach(items, id: \.self) { content($0) } }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > w && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
        return CGSize(width: w, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

extension View {
    func screenBackground() -> some View { background(Theme.bg.ignoresSafeArea()) }
    func cardStyle() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
