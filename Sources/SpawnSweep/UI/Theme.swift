import SwiftUI
import AppKit

// MARK: - Colors (Design guidelines §1)

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

/// Light only: every role is one fixed colour.
enum Theme {
    /// The hex values the self-test checks for contrast, each written once.
    enum Hex {
        static let bg: UInt32 = 0xFBF6F0, text: UInt32 = 0x3A2A20, secondary: UInt32 = 0x6F5A4C
        static let accent: UInt32 = 0xCC4A0E, onAccent: UInt32 = 0xFFFFFF
        static let accentText: UInt32 = 0xB33F0B, accentFill: UInt32 = 0xFFE2CC
        static let lilacText: UInt32 = 0x5B4B9A, lilacFill: UInt32 = 0xEAE4F7
        static let keepText: UInt32 = 0x6F6258, tint: UInt32 = 0xF2EAE2
        static let roseText: UInt32 = 0x9E3527, roseFill: UInt32 = 0xFBE3DF, rose: UInt32 = 0xB83A2B
    }

    /// The canvas runs from `bg` at the top to `bgBottom`.
    static let bg = Color(hex: Hex.bg)
    static let bgBottom = Color(hex: 0xF6EEE6)
    static let sidebar = Color(hex: 0xF6EEE6)
    static let surface = Color(hex: 0xFFFFFF)
    static let text = Color(hex: Hex.text)
    static let secondary = Color(hex: Hex.secondary)
    static let border = Color(hex: 0xEADFD4)
    /// Orange primary: button and switch fill. Labels on it are white (4.6:1).
    static let accent = Color(hex: Hex.accent)
    /// Brighter orange for dots and bars. Never under text.
    static let accentBright = Color(hex: 0xF0661A)
    static let onAccent = Color(hex: Hex.onAccent)
    /// The orange as text or a glyph (links, checkmarks, icons on tints), and its tinted fill.
    static let accentText = Color(hex: Hex.accentText)
    static let accentFill = Color(hex: Hex.accentFill)
    /// To review.
    static let lilacText = Color(hex: Hex.lilacText)
    static let lilacFill = Color(hex: Hex.lilacFill)
    /// Protected items and neutral chips: `keepText` on `tint`. `tint` also fills banners and segmented tracks.
    static let keepText = Color(hex: Hex.keepText)
    static let tint = Color(hex: Hex.tint)
    /// Security and warnings; `rose` is the button fill.
    static let roseText = Color(hex: Hex.roseText)
    static let roseFill = Color(hex: Hex.roseFill)
    static let rose = Color(hex: Hex.rose)

    static let tintStrong = Color(hex: 0xEADFD4)
    static let activeText = accentText
    /// Attention counts and ended sessions.
    static let amberFill = accentFill
    static let amberText = accentText
    static let warningFill = roseFill
    static let destructive = Color(nsColor: .systemRed)

    /// Clay depth: a soft colored drop shadow, a bright upper-left edge and a darker lower-right edge.
    static let clayShadow = Color(hex: 0x9A6A48).opacity(0.18)
    static let clayHighlight = Color.white.opacity(0.9)
    static let clayShade = Color(hex: 0x9A6A48).opacity(0.14)
    /// Glass on clay: a thin bright rim and a soft sheen across the top of translucent cards.
    static let glassRim = Color.white.opacity(0.55)
    static let glassSheen = Color.white.opacity(0.35)

    /// Storage bars: the empty track reads as a recessed slot, "everything else" as a solid neutral.
    static let barTrack = text.opacity(0.08)
    static let barNeutral = Color(hex: 0xA48A78)

    /// Soft color fields behind the content, so the glass has something to pick up.
    static let glow1 = Color(hex: 0xFFD6BC)
    static let glow2 = Color(hex: 0xFFE9C9)
    static let glow3 = Color(hex: 0xF6D3CC)

    /// The warm tint that marks a hero card, passed as `clay(tint:)`.
    static let heroTint = Color(hex: 0xFF9A55).opacity(0.10)

    /// WCAG contrast ratio between two opaque sRGB colours, from 1 to 21.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            let c = [16, 8, 0].map { shift -> Double in
                let v = Double((hex >> shift) & 0xFF) / 255
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Pastel clay palette for large icons: a fill and a matching glyph color.
/// The names date from the first palette; each one stands for a colour role.
struct ClayTone: Equatable {
    let fill: Color
    let glyph: Color

    static let mint = ClayTone(fill: Theme.accentFill, glyph: Theme.accentText)
    static let peach = mint
    static let lilac = ClayTone(fill: Theme.lilacFill, glyph: Theme.lilacText)
    static let sage = ClayTone(fill: Theme.tint, glyph: Theme.keepText)
    static let sky = sage
    static let sand = sage
    static let rose = ClayTone(fill: Theme.roseFill, glyph: Theme.roseText)

    /// A tone for common symbols, so the same kind of thing always has the same color.
    static func forSymbol(_ s: String) -> ClayTone {
        if s.contains("branch") { return .sand }
        if s.contains("iphone") || s.contains("ipad") { return .lilac }
        if s.contains("shippingbox") || s.contains("cube") { return .sky }
        if s.contains("eye") || s.contains("sparkles") || s.contains("leaf") { return .mint }
        if s.contains("globe") || s.contains("antenna") || s.contains("network") || s.contains("point.3") { return .sky }
        if s.contains("archivebox") || s.contains("trash") || s.contains("exclamation") { return .peach }
        if s.contains("doc") || s.contains("internaldrive") || s.contains("folder") { return .sand }
        if s.contains("bubble") || s.contains("cursorarrow") { return .lilac }
        return .sage
    }
}

extension Page {
    var tone: ClayTone {
        switch self {
        case .home, .safety, .welcome: return .sage
        case .connections: return .sky
        case .settings: return .lilac
        case .mac: return .sky
        case .junk: return .peach
        case .largeFiles: return .sand
        case .spaceLens: return .sky
        case .pro: return .lilac
        case .storage, .activity: return .sand
        case .recycle: return .peach
        case .autopilot: return .mint
        }
    }

    /// Sidebar groups (§6 order kept within and across groups).
    static let sections: [(String, [Page])] = [
        ("Overview", [.home, .mac]),
        ("Clean up", [.storage, .recycle]),
        ("Automate", [.autopilot, .connections]),
        ("Trust", [.safety, .activity])
    ]
}

// MARK: - Type (Design guidelines §2)

extension Font {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static let body13 = Font.system(size: 13)
    static let meta = Font.system(size: 12)
    static func mono(_ size: CGFloat = 12) -> Font { .system(size: size, design: .monospaced) }
}

extension View {
    /// Large headings: medium weight, slightly tight.
    func heading(_ size: CGFloat) -> some View {
        font(.display(size)).tracking(-size * 0.025).foregroundStyle(Theme.text)
    }
}

// MARK: - Clay glass material

#if DEBUG
/// Screenshots: `SPAWNSWEEP_REDUCE_TRANSPARENCY=1` forces that look without changing the Mac's setting.
private let forceReduceTransparency = ProcessInfo.processInfo.environment["SPAWNSWEEP_REDUCE_TRANSPARENCY"] == "1"
#endif

private struct InsideGlassKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True inside a clay card or the menu bar popover. Whatever is drawn there stays solid: never glass inside glass.
    var insideGlass: Bool {
        get { self[InsideGlassKey.self] }
        set { self[InsideGlassKey.self] = newValue }
    }

    /// The Mac's Reduce Transparency setting.
    var reducesTransparency: Bool {
        #if DEBUG
        if forceReduceTransparency { return true }
        #endif
        return accessibilityReduceTransparency
    }
}

/// The three glass paths: Liquid Glass on macOS 26 and later, a material under the fill on macOS 14 and 15,
/// and the fill alone, nearly solid, with Reduce Transparency. Cards and quiet buttons draw it behind their content.
private struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    var fill = AnyShapeStyle(Theme.surface)
    var tint: Color?
    var shadow = Theme.clayShadow
    var shadowRadius: CGFloat = 22
    var shadowY: CGFloat = 12
    @Environment(\.reducesTransparency) private var reduceTransparency

    var body: some View {
        // The macOS 15 SDK, which CI builds with, has no glassEffect, so the compiler is checked as well as the system.
        #if compiler(>=6.2)
        if #available(macOS 26, *), !reduceTransparency {
            ZStack {
                // A pale wash of the fill behind the glass casts the clay shadow.
                shape.fill(fill).opacity(0.35).shadow(color: shadow, radius: shadowRadius, y: shadowY)
                Color.clear.glassEffect(.regular.tint(tint), in: shape)
            }
            .contentShape(shape)   // neither layer takes clicks, so without this they reach whatever is behind a card
        } else {
            frosted
        }
        #else
        frosted
        #endif
    }

    private var frosted: some View {
        ZStack {
            if !reduceTransparency { shape.fill(.regularMaterial) }
            shape.fill(fill).opacity(reduceTransparency ? 0.85 : 0.6)
            if let tint { shape.fill(tint) }
            shape.strokeBorder(Theme.glassRim, lineWidth: 1)
        }
        .shadow(color: shadow, radius: shadowRadius, y: shadowY)
    }
}

/// Claymorphic surface with a broad colored drop shadow. Cards are glass. Dense tiles (`glass: false`), and
/// anything already inside a card, are solid clay: an inner highlight at the upper left, a shade at the lower right.
struct ClayBackground: View {
    var radius: CGFloat = 24
    var fill = AnyShapeStyle(Theme.surface)
    var tint: Color?
    var glass = true
    var raised = true
    var inset = false
    @Environment(\.reducesTransparency) private var reduceTransparency
    @Environment(\.insideGlass) private var insideGlass

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if inset {
            shape.fill(fill.shadow(.inner(color: Theme.clayShade, radius: 5, x: 2, y: 3))
                           .shadow(.inner(color: Theme.clayHighlight, radius: 4, x: -2, y: -2)))
                .clipShape(shape.inset(by: 1))
        } else if glass && !insideGlass {
            GlassSurface(shape: shape, fill: fill, tint: tint, shadow: raised ? Theme.clayShadow : .clear)
        } else {
            ZStack {
                shape.fill(fill.shadow(.inner(color: Theme.clayHighlight, radius: 7, x: 3, y: 4))
                               .shadow(.inner(color: Theme.clayShade, radius: 10, x: -4, y: -6)))
                if let tint { shape.fill(tint) }
                if !reduceTransparency {
                    shape.fill(LinearGradient(colors: [Theme.glassSheen, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.38)))
                    shape.strokeBorder(Theme.glassRim, lineWidth: 1)
                }
            }
            // A fill with inner shadows leaves a bright fringe on the curved edge pixels (seen on large
            // corners). Trimming 1pt off the edge removes it.
            .clipShape(shape.inset(by: 1))
            .shadow(color: raised ? Theme.clayShadow : .clear, radius: raised ? 22 : 0, x: 0, y: raised ? 12 : 0)
        }
    }
}

extension View {
    func clay(radius: CGFloat = 24, fill: some ShapeStyle = Theme.surface, tint: Color? = nil, glass: Bool = true, raised: Bool = true) -> some View {
        environment(\.insideGlass, true)
            .background(ClayBackground(radius: radius, fill: AnyShapeStyle(fill), tint: tint, glass: glass, raised: raised))
    }

    func clayInset(radius: CGFloat = 16, fill: some ShapeStyle = Theme.tint) -> some View {
        background(ClayBackground(radius: radius, fill: AnyShapeStyle(fill), glass: false, raised: false, inset: true))
    }
}

/// The content canvas: a warm gradient with three soft glows, so the glass has something to pick up.
struct Canvas: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bg, Theme.bgBottom], startPoint: .top, endPoint: .bottom)
            Circle().fill(Theme.glow1.opacity(0.75)).frame(width: 520).blur(radius: 120).offset(x: 360, y: -300)
            Circle().fill(Theme.glow2.opacity(0.8)).frame(width: 460).blur(radius: 110).offset(x: -380, y: 260)
            Circle().fill(Theme.glow3.opacity(0.55)).frame(width: 380).blur(radius: 110).offset(x: 420, y: 380)
        }
        .clipped()   // the glows stay inside what the canvas covers
        .allowsHitTesting(false)   // decoration only; clipping alone doesn't limit clicks
        .ignoresSafeArea()
    }
}

// MARK: - Page scaffold

/// Page header: a large clay icon for the page, eyebrow, heading, subtitle, optional primary action.
struct PageHeader<Trailing: View>: View {
    var eyebrow: String?
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            IconTile(symbol: model.page.symbol, size: 64, tone: model.page.tone)
            VStack(alignment: .leading, spacing: 0) {
                Text((eyebrow ?? model.page.title).uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.8)
                    .foregroundStyle(model.page.tone.glyph)
                    .padding(.bottom, 6)
                Text(title).heading(30)
                Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.secondary).padding(.top, 6)
            }
            Spacer(minLength: 24)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(eyebrow: String? = nil, title: String, subtitle: String) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

/// Scrollable page body with the standard inset and footer.
struct PageScroll<Content: View>: View {
    @Environment(AppModel.self) private var model
    var spacing: CGFloat = 30
    var footer = true
    var insets = EdgeInsets(top: 40, leading: 36, bottom: 28, trailing: 36)
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
                if footer { Footer() }
            }
            .padding(insets)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

extension EdgeInsets {
    /// Home and the session detail, as in the mockups: clear of the window buttons, closer to the sidebar.
    static let home = EdgeInsets(top: 60, leading: 22, bottom: 32, trailing: 32)
}

struct Footer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 5)) { _ in
                Text(model.scanning ? "Scanning…" : "Updated \(Fmt.ago(model.workspace.scannedAt))")
            }
            Button("Rescan") { model.refresh(withStats: true); model.refreshDisk() }
                .buttonStyle(.link).foregroundStyle(Theme.accentText)
            Spacer()
            Button("Welcome & setup") { model.go(.welcome) }.buttonStyle(.plain)
        }
        .font(.meta)
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .clayInset(radius: 14, fill: Theme.tint.opacity(0.6))
    }
}

// MARK: - Surfaces (Design guidelines §4)

/// Content section: a glass clay card with an optional title row.
/// A titled section: heading and content straight on the page, because what's inside is usually clay tiles,
/// and a card around cards looks heavy. An untitled Panel is a single clay card. `boxed: true` keeps the card
/// for a titled section whose content isn't tiles (a form, a chart, a paragraph with a button).
struct Panel<Content: View, Trailing: View>: View {
    var title: String?
    var boxed: Bool?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        if boxed ?? (title == nil) {
            VStack(alignment: .leading, spacing: 16) {
                if let title { header(title, size: 16) }
                content()
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clay(radius: 26)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if let title { header(title, size: 18) }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func header(_ title: String, size: CGFloat) -> some View {
        HStack {
            Text(title).font(.system(size: size, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            trailing()
        }
    }
}

extension Panel where Trailing == EmptyView {
    init(title: String? = nil, boxed: Bool? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, boxed: boxed, trailing: { EmptyView() }, content: content)
    }
}

/// Tinted clay card used for page heroes and summaries.
struct HeroCard<Content: View>: View {
    var padding: CGFloat = 40
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clay(radius: 30, tint: Theme.heroTint)
    }
}

/// Clay icon tile: a flat tone with a bright rim and a small soft shadow. `tone` picks a pastel; without it
/// the tone follows the symbol.
struct IconTile: View {
    let symbol: String
    var size: CGFloat = 44
    var tone: ClayTone?

    init(symbol: String, size: CGFloat = 44, tone: ClayTone? = nil) {
        self.symbol = symbol; self.size = size; self.tone = tone
    }

    /// Older call sites passed explicit colors; they map onto a tone with the same fill.
    init(symbol: String, size: CGFloat = 44, tint: Color, fg: Color = Theme.accentText) {
        self.symbol = symbol; self.size = size; self.tone = ClayTone(fill: tint, glyph: fg)
    }

    var body: some View {
        let t = tone ?? ClayTone.forSymbol(symbol)
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(t.glyph)
            .frame(width: size, height: size)
            .background(shape.fill(t.fill).shadow(color: Theme.clayShadow, radius: 3, y: 2))
            .overlay(shape.strokeBorder(.white.opacity(0.85), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Status badge. Color always comes with a label (§1).
struct Badge: View {
    enum Style { case neutral, active, ended, pinned, warning, success }
    let text: String
    var style: Style = .neutral
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if style == .active { Circle().fill(Theme.activeText).frame(width: 7, height: 7) }
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            if style == .pinned && symbol == nil { Image(systemName: "pin.fill").font(.system(size: 9)) }
            Text(text)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .foregroundStyle(fg)
        .background(bg, in: Capsule())
    }

    private var fg: Color {
        switch style {
        case .ended, .warning: return Theme.amberText
        case .active, .success: return Theme.activeText
        default: return Theme.keepText
        }
    }
    private var bg: Color {
        switch style {
        case .ended, .warning: return Theme.amberFill
        case .success: return Theme.accentFill
        default: return Theme.tint
        }
    }
}

/// How safe an item is to clean. Colour never carries it alone: each tier has its own words and symbol.
struct TierTag: View {
    enum Kind { case safe, review, keep }
    let kind: Kind

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: look.symbol).font(.system(size: 9.5)).accessibilityHidden(true)
            Text(look.text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(look.ink)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(look.fill, in: Capsule())
    }

    private var look: (text: String, symbol: String, ink: Color, fill: Color) {
        switch kind {
        case .safe: return ("Safe", "checkmark.shield.fill", Theme.accentText, Theme.accentFill)
        case .review: return ("To review", "questionmark.circle.fill", Theme.lilacText, Theme.lilacFill)
        case .keep: return ("Protected", "lock.fill", Theme.keepText, Theme.tint)
        }
    }
}

extension Session {
    /// "Claude Code · feature/email-flow"
    var agentAndBranch: String { [agent.rawValue, branch].compactMap { $0 }.joined(separator: " · ") }

    var badge: Badge {
        if pinned { return Badge(text: "Pinned", style: .pinned) }
        switch state {
        case .active: return Badge(text: "Active", style: .active)
        case .idle(let since): return Badge(text: "Idle · \(Fmt.duration(Date().timeIntervalSince(since)))")
        case .ended: return Badge(text: "Ended", style: resources.isEmpty ? .neutral : .ended)
        }
    }
}

// MARK: - Tiles (lists render as card grids)

enum RowLayout { case row, tile }

private struct RowLayoutKey: EnvironmentKey { static let defaultValue = RowLayout.row }
extension EnvironmentValues {
    var rowLayout: RowLayout {
        get { self[RowLayoutKey.self] }
        set { self[RowLayoutKey.self] = newValue }
    }
}

/// Icon → name → context → value → action (§7). Inside a RowList it renders as a clay tile.
struct ResourceRow<Action: View>: View {
    let symbol: String
    let title: String
    var subtitle: String = ""
    var value: String?
    var valueCaption: String?
    var monoTitle = false
    @ViewBuilder var action: () -> Action
    @Environment(\.rowLayout) private var layout

    var body: some View {
        if layout == .tile { tile } else { row }
    }

    private var row: some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(monoTitle ? .mono(14) : .system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 16)
            if let value {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(value).font(.system(size: 15)).monospacedDigit().foregroundStyle(Theme.text)
                    if let valueCaption { Text(valueCaption).font(.meta).foregroundStyle(Theme.secondary) }
                }
            }
            action()
        }
        .padding(.vertical, 12)
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                IconTile(symbol: symbol, size: 50)
                Spacer(minLength: 10)
                if let value {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(value).font(.system(size: 20)).tracking(-0.3).monospacedDigit().foregroundStyle(Theme.text)
                        if let valueCaption { Text(valueCaption).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
                    }
                }
            }
            Text(title).font(monoTitle ? .mono(14) : .system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                .lineLimit(2).truncationMode(.middle)
                .padding(.top, 16)
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 5)
            }
            Spacer(minLength: 14)
            HStack { action(); Spacer(minLength: 0) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .clay(radius: 22, glass: false)
    }
}

extension ResourceRow where Action == EmptyView {
    init(symbol: String, title: String, subtitle: String = "", value: String? = nil, valueCaption: String? = nil) {
        self.init(symbol: symbol, title: title, subtitle: subtitle, value: value, valueCaption: valueCaption, action: { EmptyView() })
    }
}

/// A collection shown as a grid of clay tiles (no plain lists, by design).
struct RowList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item) -> Row

    private let columns = [GridItem(.adaptive(minimum: 236, maximum: 420), spacing: 16, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(items) { item in
                row(item).environment(\.rowLayout, .tile)
            }
        }
    }
}

// MARK: - Buttons (§7)

/// A capsule's icon sits a size under its text.
private struct CapsuleIconLabelStyle: LabelStyle {
    let large: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: large ? 13 : 10.5, weight: .bold)).accessibilityHidden(true)
            configuration.title
        }
    }
}

/// What every button capsule shares: type, padding, and the pressed and disabled states. It's a view rather than
/// part of each style, so it reads the environment even when a dialog wraps its style in `AnyButtonStyle`.
private struct CapsuleLabel<Fill: View>: View {
    let configuration: ButtonStyleConfiguration
    let ink: Color
    var weight = Font.Weight.semibold
    var large = false
    var disabledOpacity = 0.5
    @ViewBuilder let fill: (_ enabled: Bool) -> Fill
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .labelStyle(CapsuleIconLabelStyle(large: large))
            .font(.system(size: large ? 15 : 12.5, weight: weight))
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)   // squeezed, it would wrap into a round blob
            .foregroundStyle(ink)
            .padding(.horizontal, large ? 20 : 12).padding(.vertical, large ? 11 : 6)
            .background { fill(enabled) }
            .contentShape(Capsule())
            .opacity(enabled ? 1 : disabledOpacity)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The one main action on a screen: solid orange.
struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        // Disabled dims only the capsule, so the label stays legible.
        CapsuleLabel(configuration: configuration, ink: Theme.onAccent, large: large, disabledOpacity: 1) { enabled in
            Capsule().fill(Theme.accent)
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: Theme.accent.opacity(pressed ? 0.15 : 0.35), radius: pressed ? 4 : 12, y: pressed ? 2 : 6)
                .opacity(enabled ? 1 : 0.45)
        }
    }
}

/// Secondary actions, and any action on an active session.
struct QuietButtonStyle: ButtonStyle {
    var destructive = false
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        CapsuleLabel(configuration: configuration, ink: destructive ? Theme.roseText : Theme.text, weight: .medium, large: large) { _ in
            QuietCapsule(pressed: configuration.isPressed)
        }
    }
}

/// Glass on the page, a solid light capsule inside a card.
private struct QuietCapsule: View {
    let pressed: Bool
    @Environment(\.insideGlass) private var insideGlass

    var body: some View {
        if insideGlass {
            // A little see-through, so it shows on a white tile and on the popover's cream alike.
            Capsule().fill(Theme.tintStrong.opacity(pressed ? 1 : 0.7))
        } else {
            GlassSurface(shape: Capsule(), shadowRadius: 6, shadowY: 3)
                .overlay(Capsule().fill(Theme.tintStrong.opacity(pressed ? 0.6 : 0)))
        }
    }
}

/// Stop, Shut Down and Stop All Idle: orange-tinted, always with an icon.
struct ActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CapsuleLabel(configuration: configuration, ink: Theme.accentText) { _ in
            Capsule().fill(Theme.accentFill)
                .overlay(Capsule().fill(Theme.accentBright.opacity(configuration.isPressed ? 0.15 : 0)))
                .overlay(Capsule().strokeBorder(Theme.accentBright.opacity(0.35), lineWidth: 1))
        }
    }
}

/// Security actions such as Stop Tunnel: solid rose.
struct DangerButtonStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        CapsuleLabel(configuration: configuration, ink: Theme.onAccent, large: large) { _ in
            Capsule().fill(Theme.rose)
                .overlay(Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)))
                .shadow(color: Theme.rose.opacity(0.3), radius: 8, y: 4)
        }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var primaryLarge: PrimaryButtonStyle { PrimaryButtonStyle(large: true) }
}
extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    static var quietLarge: QuietButtonStyle { QuietButtonStyle(large: true) }
}
extension ButtonStyle where Self == ActionButtonStyle {
    static var action: ActionButtonStyle { ActionButtonStyle() }
}
extension ButtonStyle where Self == DangerButtonStyle {
    static var danger: DangerButtonStyle { DangerButtonStyle() }
}

/// "‹ Storage": back to the page a detail page opened from. ⌘[ works too.
struct BackLink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(title)
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accentText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityLabel("Back to \(title)")
    }
}

/// Minimal-chrome navigation link: "View session ›".
struct NavLink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { Text(title); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)) }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accentText)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Banners, stats, segments

struct InfoBanner: View {
    let text: String
    var symbol = "checkmark.shield"
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconTile(symbol: symbol, size: 32, tone: .sage)
            Text(text).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .clayInset(radius: 18)
    }
}

struct WarningBanner: View {
    let text: String
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconTile(symbol: "exclamationmark.triangle", size: 32, tone: .rose)
            Text(text).foregroundStyle(Theme.roseText).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .clayInset(radius: 18, fill: Theme.roseFill)
    }
}

/// Big number with a caption, for stat tiles.
struct StatBlock: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value).font(.system(size: 30, weight: .regular)).tracking(-0.6).monospacedDigit().foregroundStyle(Theme.text)
                .contentTransition(.numericText())
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.secondary)
        }
    }
}

/// One number in its own clay tile, a clay icon above it. Shared by session detail and Space Lens.
struct SessionStatTile<Content: View>: View {
    let symbol: String
    let tone: ClayTone
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            IconTile(symbol: symbol, size: 44, tone: tone)
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clay(radius: 22, glass: false)
    }
}

/// Segmented clay control: a pressed-in track with the selected segment raised.
struct ChipTabs<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { value, label in
                let on = selection == value
                Button { withAnimation(.easeOut(duration: 0.18)) { selection = value } } label: {
                    Text(label)
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.text : Theme.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Theme.surface.shadow(.inner(color: Theme.clayHighlight, radius: 3, x: 1, y: 2)))
                                    .shadow(color: Theme.clayShadow, radius: 6, y: 3)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .clayInset(radius: 14)
        .fixedSize()
    }
}

/// Dropdown in the clay style: a raised pill showing the current value. The menu that opens stays native,
/// with a checkmark on the current choice.
struct ClayPicker<T: Hashable>: View {
    let title: String
    @Binding var selection: T
    let options: [(T, String)]
    var fullWidth = false

    var body: some View {
        let current = options.first { $0.0 == selection }?.1 ?? "\(selection)"
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.0) { value, label in Text(label).tag(value) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(current).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                if fullWidth { Spacer(minLength: 8) }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 13).padding(.vertical, 7)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .combine)   // one control for VoiceOver, not text + chevron
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Theme.surface.shadow(.inner(color: Theme.clayHighlight, radius: 3, x: 1, y: 2))
                                       .shadow(.inner(color: Theme.clayShade, radius: 4, x: -1, y: -2)))
                    .shadow(color: Theme.clayShadow.opacity(0.8), radius: 6, y: 3)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize(horizontal: !fullWidth, vertical: true)
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }
}

/// "Show 3 more · 40 GB ⌄" / "Show fewer ⌃": a centered clay pill under a grid that's cut short.
struct ShowMoreButton: View {
    let expanded: Bool
    let hiddenCount: Int
    var detail: String?
    let toggle: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button { withAnimation(.easeOut(duration: 0.2)) { toggle() } } label: {
                HStack(spacing: 8) {
                    Text(expanded ? "Show fewer" : "Show \(hiddenCount) more" + (detail.map { " · " + $0 } ?? ""))
                        .monospacedDigit()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 6)
            }
            .buttonStyle(.quiet)
            Spacer()
        }
        .padding(.top, 4)
    }
}

/// Small pill used for chips like "localhost" or "1.8 GB".
struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Theme.tint.shadow(.inner(color: Theme.clayShade, radius: 2, x: 1, y: 1))))
    }
}

/// Loading placeholder: the shape of what's coming, no looping animation (§9).
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat = 12
    var body: some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous).fill(Theme.tint)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

struct SkeletonRows: View {
    var count = 3
    private let columns = [GridItem(.adaptive(minimum: 236, maximum: 420), spacing: 16)]
    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(0..<count, id: \.self) { i in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.tint).frame(width: 50, height: 50)
                    SkeletonBlock(width: 150 - CGFloat(i * 16), height: 13)
                    SkeletonBlock(width: 190 - CGFloat(i * 20), height: 11)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                .clay(radius: 22, glass: false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// Empty, loading and all-clear states.
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            IconTile(symbol: symbol, size: 64)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).padding(.top, 6)
            Text(message).font(.system(size: 13)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .clayInset(radius: 24, fill: Theme.tint.opacity(0.45))   // a quiet recess, not another card
    }
}

// MARK: - The moon (§5). Decorative only, never a gauge.

struct Moon: View {
    var size: CGFloat = 250
    /// The soft light around it. Off where the frame is too small to hold it and would cut it into a square.
    var glow = true

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(hex: 0xFFF1E3), Color(hex: 0xF4B588)], center: UnitPoint(x: 0.35, y: 0.3),
                                         startRadius: 1, endRadius: size * 0.72))
            crater(0.42, width: 0.2, x: 0.14, y: 0.1)
            crater(0.32, width: 0.12, x: -0.16, y: 0.18)
            crater(0.28, width: 0.09, x: -0.05, y: -0.2)
        }
        .frame(width: size, height: size)
        .shadow(color: Color(hex: 0xE07A3A).opacity(glow ? 0.28 : 0), radius: size * 0.22, y: size * 0.1)
        .accessibilityHidden(true)
    }

    /// Width and offsets are fractions of the moon's size.
    private func crater(_ opacity: Double, width: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle().fill(Color(hex: 0xE89A6A).opacity(opacity)).frame(width: size * width).offset(x: size * x, y: size * y)
    }
}

/// The app's mark: the apricot moon and its soft glow. Sidebar, menu bar popover, Settings, the Pro page and
/// the app icon.
struct AppMark: View {
    var size: CGFloat = 42
    var body: some View { Moon(size: size) }
}

/// The moon on its own, sized for the menu bar. Kept in color, like the app icon.
@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        let r = ImageRenderer(content: Moon(size: 15, glow: false).frame(width: 18, height: 18))
        r.scale = 2
        let img = r.nsImage ?? NSImage()
        img.size = NSSize(width: 18, height: 18)
        img.isTemplate = false
        return img
    }()
}

// MARK: - Glass

/// NSVisualEffectView for the menu bar popover. Falls back to opaque with Reduce Transparency.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blending
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
