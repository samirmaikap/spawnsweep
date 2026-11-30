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
        static let linkText: UInt32 = 0xA83A09, glowPeach: UInt32 = 0xFFD6BC, glowPink: UInt32 = 0xF6D3CC
        static let moonLight: UInt32 = 0xFFF7F0, moonProject: UInt32 = 0xF8E6BF, moonNeutral: UInt32 = 0xEFE4DA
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
    /// The orange a shade darker, for a link straight on the canvas or on a glass dialog, where something can lie behind it.
    static let linkText = Color(hex: Hex.linkText)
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
    static let barNeutralLight = Color(hex: 0xC9B4A4)
    /// Space Lens: the legend dot for projects. The other kinds use the role colours.
    static let projectDot = Color(hex: 0xB98A2E)

    /// Soft color fields behind the content, so the glass has something to pick up.
    static let glow1 = Color(hex: Hex.glowPeach)
    static let glow2 = Color(hex: 0xFFE9C9)
    static let glow3 = Color(hex: Hex.glowPink)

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
private struct BehindDialogKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True on the page and sidebar while a dialog or the palette is up. They are disabled then, to keep the keyboard
    /// off them, but shouldn't look it: the dim already says so.
    var behindDialog: Bool {
        get { self[BehindDialogKey.self] }
        set { self[BehindDialogKey.self] = newValue }
    }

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

/// Page header: a plain title, one line of facts and, at the right, the page's actions. A page opened from another
/// one has the way back above its title.
struct PageHeader<Trailing: View>: View {
    var back: (title: String, action: () -> Void)?
    let title: String
    let subtitle: String
    /// A folder, kept to one line of its own so a long one shortens in the middle instead of wrapping.
    var path: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                if let back { BackLink(title: back.title, action: back.action) }
                Text(title).heading(30).lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let path {
                    Text(path).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) { trailing() }.fixedSize()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(back: (title: String, action: () -> Void)? = nil, title: String, subtitle: String) {
        self.init(back: back, title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

/// Scrollable page body with the standard inset.
struct PageScroll<Content: View>: View {
    var spacing: CGFloat = 22
    var insets = EdgeInsets.home
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(insets)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

extension EdgeInsets {
    /// Every page's inset, as in the mockups: clear of the window buttons, closer to the sidebar.
    static let home = EdgeInsets(top: 60, leading: 22, bottom: 32, trailing: 32)
}

// MARK: - Surfaces (Design guidelines §4)

/// A titled section: heading, a line about it and an action straight on the page, and the content under them.
/// An untitled Panel is a single glass card. `boxed: true` keeps the card for a titled section whose content isn't
/// a card itself (a form, say).
struct Panel<Content: View, Trailing: View>: View {
    var title: String?
    var subtitle = ""
    var boxed: Bool?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        if boxed ?? (title == nil) {
            section.padding(18).clay(radius: 22)
        } else {
            section
        }
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { SectionHeading(title: title, subtitle: subtitle, trailing: trailing) }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Panel where Trailing == EmptyView {
    init(title: String? = nil, subtitle: String = "", boxed: Bool? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, boxed: boxed, trailing: { EmptyView() }, content: content)
    }
}

/// Tinted clay card used for page heroes and summaries.
struct HeroCard<Content: View>: View {
    var padding: CGFloat = 28
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clay(radius: 26, tint: Theme.heroTint)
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

    var fg: Color {
        switch style {
        case .ended: return Theme.amberText
        case .warning: return Theme.roseText
        case .active, .success: return Theme.activeText
        default: return Theme.keepText
        }
    }
    var bg: Color {
        switch style {
        case .ended: return Theme.amberFill
        case .warning: return Theme.roseFill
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

// MARK: - Rows (lists are rows on one glass card)

/// Tile → name and context → value → action (§7).
struct ResourceRow<Action: View>: View {
    let symbol: String
    let title: String
    var subtitle: String = ""
    var value: String?
    var valueCaption: String?
    var monoTitle = false
    var tone = ClayTone.sage
    /// An app's own icon, in place of the symbol.
    var image: NSImage?
    /// A badge after the name.
    var tag: AnyView?
    @ViewBuilder var action: () -> Action

    var body: some View {
        HStack(spacing: 12) {
            icon
            text
            Spacer(minLength: 0)
            if let value { figure(value) }
            action()
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var icon: some View {
        if let image {
            Image(nsImage: image).resizable().frame(width: 34, height: 34).accessibilityHidden(true)
        } else {
            IconTile(symbol: symbol, size: 34, tone: tone)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Text(title).font(monoTitle ? .mono(14) : .system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                    .lineLimit(2).truncationMode(.middle)
                if let tag { tag.fixedSize() }
            }
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary)
                    .lineLimit(3).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func figure(_ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value).font(.system(size: 13.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.text)
            if let valueCaption { Text(valueCaption).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 64, alignment: .trailing)
    }
}

extension ResourceRow where Action == EmptyView {
    init(symbol: String, title: String, subtitle: String = "", value: String? = nil, valueCaption: String? = nil,
         tone: ClayTone = .sage, tag: AnyView? = nil) {
        self.init(symbol: symbol, title: title, subtitle: subtitle, value: value, valueCaption: valueCaption,
                  tone: tone, tag: tag, action: { EmptyView() })
    }
}

/// A collection shown as rows on one glass card.
struct RowList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item) -> Row

    var body: some View { RowCard(items: items, row: row) }
}

/// A tick box, drawn the same in every list.
struct CheckBox: View {
    let on: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        shape.fill(on ? Theme.accent : Color.clear)
            .overlay(shape.strokeBorder(on ? Color.clear : Theme.secondary.opacity(0.6), lineWidth: 1.5))
            .overlay {
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.onAccent) }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}

/// What the ticked or safe items add up to, and the page's one main action on them.
struct BottomBar<Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 10) { actions() }.fixedSize()
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .clay(radius: 24)
    }
}

/// A quiet line under a section, straight on the page.
struct Footnote: View {
    let text: String
    var symbol = "info.circle"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.secondary)
        .accessibilityElement(children: .combine)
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

/// Hands a button the enabled state to draw. Behind a dialog that is how it looked before the dialog opened, so only
/// a button disabled for its own reason looks disabled.
private struct EnabledLook<Content: View>: View {
    @ViewBuilder let content: (_ enabled: Bool) -> Content
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.behindDialog) private var behindDialog
    @State private var before = true

    var body: some View {
        content(behindDialog ? before : isEnabled)
            .onChange(of: [isEnabled, behindDialog], initial: true) { if !behindDialog { before = isEnabled } }
    }
}

/// `.plain` for the page and sidebar. The system's `.plain` fades its label whenever it's disabled, which would wash
/// them out behind a dialog.
struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EnabledLook { enabled in
            configuration.label.opacity(!enabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
        }
    }
}

extension ButtonStyle where Self == BareButtonStyle {
    static var bare: BareButtonStyle { BareButtonStyle() }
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

    var body: some View {
        EnabledLook { enabled in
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

/// Row actions that change something, such as Stop, Restore and Slim: orange-tinted, always with an icon.
struct ActionButtonStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        CapsuleLabel(configuration: configuration, ink: Theme.accentText, large: large) { _ in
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
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.linkText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare)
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
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.linkText)
        }
        .buttonStyle(.bare)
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
        .clay(radius: 22)
    }
}

/// A row of capsule chips, one of them chosen. A filter is tinted; a setting's choice (`solid`) is filled.
struct ChipTabs<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var solid = false

    var body: some View {
        // Scrolls only where the chips don't fit, such as a narrow window with long names.
        ViewThatFits(in: .horizontal) {
            chips
            ScrollView(.horizontal, showsIndicators: false) { chips }
        }
    }

    private var chips: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.0) { value, label in chip(value, label) }
        }
        .fixedSize()
    }

    private func chip(_ value: T, _ label: String) -> some View {
        let on = selection == value
        let ink: Color = !on ? Theme.text : solid ? Theme.onAccent : Theme.accentText
        let fill: Color = !on ? Theme.tint : solid ? Theme.accent : Theme.accentFill
        return Button { withAnimation(.easeOut(duration: 0.18)) { selection = value } } label: {
            Text(label)
                .font(.system(size: 12.5, weight: on ? .semibold : .medium))
                .foregroundStyle(ink)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.bare)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Dropdown as a quiet capsule showing the current value. The menu that opens stays native,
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
                Text(current).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                if fullWidth { Spacer(minLength: 8) }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .combine)   // one control for VoiceOver, not text + chevron
            .background { QuietCapsule(pressed: false) }
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.bare).menuIndicator(.hidden)
        .fixedSize(horizontal: !fullWidth, vertical: true)
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }
}

/// "Show 3 More · 40 GB ⌄" / "Show Fewer ⌃": a centered capsule under a list that's cut short.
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
                    Text(expanded ? "Show Fewer" : "Show \(hiddenCount) More" + (detail.map { " · " + $0 } ?? ""))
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

/// Rows of what's coming, on their card.
struct SkeletonRows: View {
    var count = 3

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                if i > 0 { Hairline() }
                placeholder(CGFloat(i % 3))
            }
        }
        .rowCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    private func placeholder(_ i: CGFloat) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.tint).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 8) {
                SkeletonBlock(width: 150 - i * 18, height: 11)
                SkeletonBlock(width: 110 + i * 14, height: 10)
            }
            Spacer(minLength: 0)
            SkeletonBlock(width: 56, height: 20)
            SkeletonBlock(width: 64, height: 11)
        }
        .padding(.vertical, 13)
    }
}

/// Empty, loading and all-clear states.
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            IconTile(symbol: symbol, size: 44)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).padding(.top, 4)
            Text(message).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18).padding(.vertical, 26)
        .clay(radius: 22)
        .accessibilityElement(children: .combine)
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
