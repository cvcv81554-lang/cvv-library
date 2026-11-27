import SwiftUI
import CoreText
import CVVCore

/// Interface language. Arabic first (RTL), English second (LTR). The root view is rebuilt when it changes.
enum Lang {
    static var isArabic = true
}
func L(_ ar: String, _ en: String) -> String { Lang.isArabic ? ar : en }

/// cvv Library design system (v2).
/// Calm near-black canvas, one violet accent for actions and selection, warm gold reserved for star ratings,
/// a single typeface (IBM Plex Sans Arabic) on a fixed scale, 4-pt spacing. Few cards; whitespace and dividers instead.
enum Theme {
    // Colors
    static let bg = Color(red: 0.043, green: 0.047, blue: 0.059)        // #0B0C0F
    static let surface = Color(red: 0.082, green: 0.090, blue: 0.110)   // #15171C
    static let raised = Color(red: 0.114, green: 0.125, blue: 0.153)    // #1D2027
    static let line = Color.white.opacity(0.07)
    static let text = Color.white.opacity(0.94)
    static let muted = Color.white.opacity(0.56)
    static let faint = Color.white.opacity(0.32)
    static let accent = Color(red: 0.56, green: 0.61, blue: 1.0)        // #8F9BFF
    static let star = Color(red: 0.96, green: 0.76, blue: 0.31)         // #F5C24F
    static let heart = Color(red: 0.98, green: 0.42, blue: 0.47)
    static let ok = Color(red: 0.42, green: 0.82, blue: 0.62)
    static let warn = Color(red: 0.98, green: 0.66, blue: 0.33)
    // Legacy names used by older screens map onto the new palette.
    static let gold = accent
    static let copper = accent.opacity(0.75)
    static let wine = heart
    static let burgundy = accent.opacity(0.35)
    static let charcoal = surface
    static let goldGradient = LinearGradient(colors: [accent, accent], startPoint: .leading, endPoint: .trailing)

    // Spacing (4-pt grid)
    static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 24, s6: CGFloat = 32
    static let radius: CGFloat = 12

    // Typography
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "IBMPlexSansArabic-Bold"
        case .semibold: name = "IBMPlexSansArabic-SemiBold"
        case .medium: name = "IBMPlexSansArabic-Medium"
        default: name = "IBMPlexSansArabic-Regular"
        }
        return .custom(name, size: size, relativeTo: size >= 22 ? .title : size >= 17 ? .headline : size >= 14 ? .body : .caption)
    }
    static var largeTitle: Font { font(28, .bold) }
    static var title: Font { font(20, .bold) }
    static var headline: Font { font(16, .semibold) }
    static var body: Font { font(15) }
    static var caption: Font { font(12) }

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
        case .planning: return L("أخطط لمشاهدته", "Plan to Watch")
        case .watching: return L("أشاهده", "Watching")
        case .completed: return L("أكملته", "Completed")
        case .dropped: return L("تركته", "Dropped")
        case .rewatching: return L("أعيد مشاهدته", "Rewatching")
        case .wishlist: return L("أتمناها", "Wishlist")
        case .backlog: return L("في الانتظار", "Backlog")
        case .playing: return L("ألعبها", "Playing")
        case .completed100: return L("مكتملة 100%", "100% Completed")
        case .replaying: return L("أعيد لعبها", "Replaying")
        case .onHold: return L("متوقف مؤقتًا", "On Hold")
        case .abandoned: return L("تركته", "Abandoned")
        }
    }
    var icon: String {
        if isDone { return "checkmark.circle.fill" }
        if isActive { return "play.circle.fill" }
        if isStopped { return "xmark.circle" }
        if self == .onHold { return "pause.circle" }
        return "bookmark"
    }
    var color: Color {
        if isDone { return Theme.ok }
        if isActive { return Theme.accent }
        if isStopped { return Theme.heart }
        if self == .onHold { return Theme.warn }
        return Theme.muted
    }
}

extension MediaItem {
    var displayTitle: String { meta.displayTitle(arabic: Lang.isArabic) }
    /// One short line: year · first genre (and the most useful kind-specific fact).
    var subtitle: String {
        var p: [String] = []
        if let y = year { p.append(String(y)) }
        if kind == .tv, !meta.seasons.isEmpty { p.append(L("\(meta.seasons.filter { $0.number > 0 }.count) مواسم", "\(meta.seasons.filter { $0.number > 0 }.count) seasons")) }
        if let g = meta.genres.first { p.append(g) }
        return p.joined(separator: " · ")
    }
}

func fmt1(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }
func starsText(_ stars: Double) -> String { fmt1(stars) }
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

// MARK: - Stars (5 stars, half steps). Stored as 0–10 internally: stars = rating / 2.

/// Read-only stars.
struct StarsView: View {
    let stars: Double
    var size: CGFloat = 12
    var color: Color = Theme.star
    var body: some View {
        HStack(spacing: size * 0.15) {
            ForEach(0..<5, id: \.self) { i in
                let v = stars - Double(i)
                Image(systemName: v >= 1 ? "star.fill" : v >= 0.5 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size)).foregroundStyle(v > 0 ? color : Theme.faint)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("\(starsText(stars)) من 5 نجوم", "\(starsText(stars)) of 5 stars"))
    }
}

/// Tap or drag across the stars; the left half of a star gives a half star. Tap the same value again to clear.
struct StarRatingInput: View {
    @Binding var stars: Double?
    var size: CGFloat = 34
    var onCommit: ((Double?) -> Void)? = nil
    @State private var dragging: Double?

    var body: some View {
        let shown = dragging ?? stars ?? 0
        GeometryReader { g in
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { i in
                    let v = shown - Double(i)
                    Image(systemName: v >= 1 ? "star.fill" : v >= 0.5 ? "star.leadinghalf.filled" : "star")
                        .font(.system(size: size, weight: .regular))
                        .foregroundStyle(v > 0 ? Theme.star : Theme.faint)
                        .frame(width: g.size.width / 5, height: g.size.height)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { dragging = value(at: $0.location.x, width: g.size.width) }
                .onEnded { e in
                    let v = value(at: e.location.x, width: g.size.width)
                    let new: Double? = (stars == v && e.translation.width.magnitude < 4) ? nil : v
                    dragging = nil; stars = new
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onCommit?(new)
                })
        }
        .frame(width: size * 5.6, height: size * 1.25)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("تقييمك", "Your rating"))
        .accessibilityValue(stars.map { L("\(starsText($0)) من 5", "\(starsText($0)) of 5") } ?? L("بدون تقييم", "Not rated"))
        .accessibilityAdjustableAction { dir in
            let cur = stars ?? 0
            let nv: Double? = dir == .increment ? min(5, cur + 0.5) : (cur - 0.5 <= 0 ? nil : cur - 0.5)
            stars = nv; onCommit?(nv)
        }
    }
    private func value(at x: CGFloat, width: CGFloat) -> Double {
        let raw = Double(max(0, min(width, x)) / width * 5)
        return max(0.5, min(5, (raw * 2).rounded(.up) / 2))
    }
}

// MARK: - Basic components

struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var perform: (() -> Void)? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.headline).foregroundStyle(Theme.text)
            Spacer()
            if let action, let perform { Button(action, action: perform).font(Theme.font(13, .medium)).foregroundStyle(Theme.accent) }
        }
        .padding(.horizontal, Theme.s4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Legacy alias kept for screens that still use it.
struct SectionTitle: View {
    let title: String
    var icon: String? = nil
    var trailing: String? = nil
    var action: (() -> Void)? = nil
    var body: some View { SectionHeader(title: title, action: trailing, perform: action) }
}

struct Pill: View {
    let text: String
    var selected = false
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
            Text(text).font(Theme.font(13, selected ? .semibold : .regular)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(selected ? Theme.accent : Theme.surface, in: Capsule())
        .foregroundStyle(selected ? Color.black : Theme.text)
    }
}
typealias Chip = Pill

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct EmptyStateView: View {
    let icon: String, title: String, message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(Theme.faint)
            Text(title).font(Theme.headline).multilineTextAlignment(.center)
            if !message.isEmpty { Text(message).font(Theme.font(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
        }
        .padding(Theme.s6).frame(maxWidth: .infinity)
    }
}

/// A number with a label under it (no card).
struct StatTile: View {
    let value: String, label: String
    var icon: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.font(22, .bold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ProgressBar: View {
    let value: Double   // 0…1
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(color).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .frame(height: 4)
        .accessibilityValue("\(Int(value * 100))%")
    }
}

/// Small rating badge for posters: gold stars count.
struct ScoreBadge: View {
    let value: Double          // 0–10 internal scale
    var predicted = false
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: predicted ? "sparkles" : "star.fill").font(.system(size: 8, weight: .bold))
            Text(starsText(value / 2)).font(Theme.font(11, .bold))
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(.black.opacity(0.65), in: Capsule())
        .foregroundStyle(predicted ? Theme.accent : Theme.star)
        .accessibilityLabel(L("\(starsText(value / 2)) نجوم", "\(starsText(value / 2)) stars"))
    }
}

/// Legacy 10-scale stars kept for older screens (renders as 5 stars).
struct RatingStars: View {
    let value: Double
    var size: CGFloat = 12
    var body: some View { StarsView(stars: value / 2, size: size) }
}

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
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
    /// Plain grouped list styling used across the app.
    func plainList() -> some View { scrollContentBackground(.hidden).listStyle(.insetGrouped).screenBackground() }
}
