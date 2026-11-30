import SwiftUI
import AppKit

/// This Mac › Space Lens: the whole disk, measured once, as a cluster of moons beside a list with tick boxes.
/// Tick what you don't need and Remove sends it to the Trash through a preview. Locked rows say why they can't go.
struct SpaceLensPage: View {
    @Environment(AppModel.self) private var model
    private var lens: LensStore { model.lens }

    var body: some View {
        PageScroll {
            PageHeader(back: ("This Mac", { model.go(.mac) }), title: "Space Lens",
                       subtitle: "Your whole disk, sized by what it holds. Click a moon to look inside.") {
                if lens.phase == .ready {
                    Button { lens.start() } label: { Label("Start Over", systemImage: "arrow.counterclockwise") }.buttonStyle(.quietLarge)
                }
            }
            switch lens.phase {
            case .idle: startCard
            case .scanning: scanningCard
            case .ready: results
            }
        }
        .onAppear { lens.refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in lens.refreshAccess() }
    }

    // MARK: - Start and scanning

    /// Words and the app's pill button on the left, the moon on the right.
    private var startCard: some View {
        HeroCard {
            HStack(spacing: 32) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Map your whole disk").heading(26)
                    Text(lens.stoppedEarly ? "Stopped. Scan again whenever you like."
                         : "Space Lens measures everything on Macintosh HD once, then you can look through it instantly. It takes a few minutes.")
                        .font(.system(size: 14)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                    if !lens.hasAccess {
                        Label("Needs Full Disk Access. Scan opens the switch in System Settings.", systemImage: "lock.fill")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.amberText)
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.amberFill))
                            .padding(.top, 16)
                    }
                    Button { lens.start() } label: {
                        HStack(spacing: 8) { Text("Scan Disk"); Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)) }
                    }
                    .buttonStyle(.primaryLarge)
                    .padding(.top, 24)
                }
                Spacer(minLength: 0)
                Moon(size: 130).frame(width: 190, height: 150)
            }
        }
    }

    private var scanningCard: some View {
        VStack(spacing: 16) {
            HeroCard {
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Measuring your disk…").heading(26)
                        Text(lens.progress.path.isEmpty ? "Starting…" : lens.progress.path)
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondary)
                            .lineLimit(1).truncationMode(.middle).padding(.top, 14)
                        progressBar.padding(.top, 12)
                        Button { lens.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                            .buttonStyle(.quiet).padding(.top, 20)
                            .accessibilityLabel("Stop measuring")
                    }
                    GatherMoons().frame(width: 290, height: 180)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                scanTiles(elapsed: ctx.date.timeIntervalSince(lens.startedAt))
            }
        }
    }

    private var progressBar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.barTrack)
                Capsule().fill(Theme.accentBright).frame(width: max(8, g.size.width * lens.done))
            }
        }
        .frame(height: 7)
        .animation(.easeOut(duration: 0.4), value: lens.done)
    }

    /// Stat tiles: what's measured, how far through the disk, and time.
    private func scanTiles(elapsed: TimeInterval) -> some View {
        let percent: String = "\(Int(lens.done * 100))%"
        let of: String = lens.diskUsed > 0 ? "Of \(Fmt.bytes(lens.diskUsed)) in use" : "Of your disk"
        return HStack(spacing: 16) {
            SessionStatTile(symbol: "internaldrive", tone: .sage) {
                StatBlock(value: Fmt.bytes(lens.progress.bytes), label: "Measured so far")
            }
            SessionStatTile(symbol: "folder", tone: .sky) { StatBlock(value: percent, label: of) }
            SessionStatTile(symbol: "clock", tone: .sand) {
                StatBlock(value: Self.clock(elapsed), label: Self.timeLeft(elapsed: elapsed, done: lens.done))
            }
        }
    }

    /// "48s", "2m 05s".
    static func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s < 60 ? "\(s)s" : String(format: "%dm %02ds", s / 60, s % 60)
    }

    /// A rough finish time from the pace so far, once there's enough of it to go on.
    static func timeLeft(elapsed: TimeInterval, done: Double) -> String {
        guard done >= 0.05, elapsed >= 5 else { return "Working out time left" }
        let left: Double = elapsed * (1 - done) / done
        if left < 60 { return "Less than a minute left" }
        let minutes = Int((left / 60).rounded())
        return "About \(minutes) minute\(minutes == 1 ? "" : "s") left"
    }

    // MARK: - Results

    private static let resultHeight: CGFloat = 560

    private var results: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                moons
                    .frame(maxWidth: .infinity).frame(height: Self.resultHeight)
                    .clay(radius: 22)
                panel
                    .frame(width: 320, height: Self.resultHeight)
                    .clay(radius: 22)
            }
            legend
        }
    }

    /// The folder the moons show: its name and size, what's in it with tick boxes, and what to do with the ticked ones.
    private var panel: some View {
        let deeper = lens.stack.count > 1 || !lens.forward.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            if deeper { pathBar.padding(.bottom, 14) }   // at the top of the disk there's nowhere to go back or forward to
            Text(Self.title(lens.current)).font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle)
            Text(sizeLine).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary).padding(.top, 3)
            Hairline().padding(.top, 12)
            list
            Hairline()
            actions.padding(.top, 14)
        }
        .padding(16)
    }

    /// "703 GB used of 994 GB" for the whole disk, otherwise the folder's own size.
    private var sizeLine: String {
        if lens.current == "/" {
            let used = lens.map?.diskUsed ?? 0, total = lens.map?.diskTotal ?? 0
            return "\(Fmt.bytes(used)) used of \(Fmt.bytes(total))"
        }
        let nodes = lens.levels[lens.current]
        guard let bytes = lens.map?.sizes[lens.current] ?? nodes?.reduce(Int64(0), { $0 + $1.bytes }) else { return "Measuring…" }
        return Fmt.bytes(bytes) + (nodes.map { " · \($0.count) item\($0.count == 1 ? "" : "s")" } ?? "")
    }

    @ViewBuilder private var list: some View {
        if let nodes = lens.levels[lens.current] {
            if nodes.isEmpty {
                Text("Nothing here takes up space.").font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.vertical, 20)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(nodes) { row($0) } }.padding(.vertical, 8)
                }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Measuring \(Self.title(lens.current))…").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 20)
            Spacer(minLength: 0)
        }
    }

    private var pathBar: some View {
        HStack(spacing: 8) {
            navButton("chevron.left", says: "Back", enabled: lens.stack.count > 1) { lens.back() }
            navButton("chevron.right", says: "Forward", enabled: !lens.forward.isEmpty) { lens.goForward() }
            // Deep folders run past the edge, so the crumbs always scroll to the folder you're in.
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(lens.stack.enumerated()), id: \.offset) { i, path in
                            if i > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary) }
                            let last = i == lens.stack.count - 1
                            Button { lens.up(to: i) } label: {
                                Text(Self.title(path)).font(.system(size: 12, weight: last ? .semibold : .medium))
                                    .foregroundStyle(last ? Theme.text : Theme.secondary).lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(lens.stack.count - 1, anchor: .trailing) }
                .onChange(of: lens.stack) { _, stack in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(stack.count - 1, anchor: .trailing) }
                }
            }
        }
    }

    private func navButton(_ symbol: String, says: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(enabled ? Theme.text : Theme.secondary.opacity(0.5))
                .frame(width: 30, height: 28)
                .background(Theme.tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .accessibilityLabel(says)
    }

    private func row(_ n: LensNode) -> some View {
        let canOpen = n.isDir && !n.locked
        return HStack(spacing: 8) {
            tick(n)
            Circle()
                .fill(LensMoon.gradient(n.kind, radius: 18))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(Theme.secondary.opacity(0.25), lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(n.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle)
                Text(Self.describe(n)).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(Self.describe(n))
            }
            Spacer(minLength: 4)
            Text(n.locked ? "—" : Fmt.bytes(n.bytes)).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(Theme.text).lineLimit(1).fixedSize()
            Button { if canOpen { lens.open(n.path) } } label: {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(canOpen ? Theme.secondary : .clear).frame(width: 18, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(!canOpen)
            .accessibilityLabel("Open \(n.name)")
            .accessibilityHidden(!canOpen)
        }
        .padding(.horizontal, 6).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(lens.hovered == n.path ? Theme.tint : .clear))
        .contentShape(Rectangle())
        .onHover { inside in if inside { lens.hovered = n.path } else if lens.hovered == n.path { lens.hovered = nil } }
        .onTapGesture(count: 2) { if canOpen { lens.open(n.path) } }
        .contextMenu {
            if canOpen { Button("Open") { lens.open(n.path) } }
            if n.kind != .unmeasured {
                Button("Show in Finder") { Self.showInFinder(n.path) }
            }
        }
    }

    /// The tick box, or a lock that says why the item can't go.
    @ViewBuilder private func tick(_ n: LensNode) -> some View {
        if let refusal = lens.refusals[n.path] {
            Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.secondary.opacity(0.6))
                .frame(width: 22).help(refusal)
                .accessibilityLabel(refusal)
        } else {
            let isChecked = lens.checked[n.path] != nil
            Button { lens.toggle(n) } label: {
                CheckBox(on: isChecked).frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isChecked ? "Untick \(n.name)" : "Tick \(n.name) for removal")
        }
    }

    private static func showInFinder(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }

    /// The packed layout, scaled to the card. Hover and ticks only restyle moons; nothing is repacked.
    private var moons: some View {
        GeometryReader { geo in
            if let layout = lens.layouts[lens.current], !layout.moons.isEmpty {
                let w = geo.size.width, h = geo.size.height, b = layout.bounds
                let k = min((w - 56) / max(1, b.width), (h - 56) / max(1, b.height))
                ZStack {
                    ForEach(Array(layout.moons.enumerated()), id: \.element.path) { i, n in
                        LensMoon(node: n, r: layout.radii[i] * k, hovered: lens.hovered == n.path,
                                 dimmed: lens.hovered != nil && lens.hovered != n.path, checked: lens.checked[n.path] != nil)
                            .position(x: w / 2 + (layout.points[i].x - b.midX) * k, y: h / 2 + (layout.points[i].y - b.midY) * k)
                            .onHover { inside in if inside { lens.hovered = n.path } else if lens.hovered == n.path { lens.hovered = nil } }
                            .onTapGesture { if n.isDir && !n.locked { lens.open(n.path) } }
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.78), value: lens.hovered)
            }
        }
    }

    private var actions: some View {
        let n = lens.checked.count
        return VStack(alignment: .leading, spacing: 10) {
            Text(n == 0 ? "Tick what you don't need" : "\(n) item\(n == 1 ? "" : "s") · \(Fmt.bytes(lens.checkedBytes)) to the Trash")
                .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.secondary)
            HStack(spacing: 10) {
                Button { model.reviewLensRemove(Array(lens.checked.values)) } label: { Label("Move to Trash", systemImage: "trash") }
                    .buttonStyle(.primary).disabled(n == 0)
                Button("Show in Finder") { Self.showInFinder(lens.current) }.buttonStyle(.quiet)
                    .accessibilityLabel("Show \(Self.title(lens.current)) in Finder")
            }
        }
    }

    /// What the moons' colors stand for.
    private var legend: some View {
        let unmeasured = lens.levels[lens.current]?.contains { $0.kind == .unmeasured } == true
        return HStack(spacing: 14) {
            legendEntry(.rebuildable, "Safe to clear")
            legendEntry(.project, "Projects")
            legendEntry(.yourFiles, "Your files")
            legendEntry(.appData, "Apps, app data and macOS")
            if unmeasured { legendEntry(.unmeasured, "Not measured") }
        }
    }

    private func legendEntry(_ kind: LensKind, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(LensMoon.dot(kind)).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Theme.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: kind == .unmeasured ? [2, 2] : [])))
                .accessibilityHidden(true)
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Words

    static func title(_ path: String) -> String {
        path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent
    }

    /// One line under each name: what it is, in plain words.
    static func describe(_ n: LensNode) -> String {
        if n.locked { return "Needs Full Disk Access to measure" }
        let home = Shell.home
        let known: [String: String] = [
            "/Users": "Your home folder and other accounts", "/System": "macOS itself", "/Applications": "Your apps",
            "/Library": "Shared app data for every account", "/private": "System caches, logs and swap",
            "/opt": "Homebrew and other tools", "/usr": "Command-line tools", "/bin": "macOS command-line tools",
            "/sbin": "macOS system tools", "/cores": "Crash dumps",
            home: "Your home folder", home + "/Library": "Your apps' data and settings", home + "/Applications": "Apps just for you",
            home + "/.npm": "npm download cache. Rebuilt on demand", home + "/.cache": "Tool caches. Rebuilt on demand",
            home + "/.cocoapods": "CocoaPods cache. Rebuilt on demand", home + "/.gradle": "Gradle settings and caches",
            home + "/.android": "Android SDK and emulators", home + "/.claude": "Claude Code data", home + "/.codex": "Codex data",
            home + "/.docker": "Docker settings", home + "/.cursor": "Cursor data", home + "/.vscode": "VS Code extensions",
            home + "/.gemini": "Antigravity and Gemini data", home + "/.antigravity": "Antigravity extensions",
            home + "/.codeium": "Windsurf data", home + "/.kiro": "Kiro data", home + "/.copilot": "Copilot data",
        ]
        if let k = known[n.path] { return k }
        if (n.path as NSString).deletingLastPathComponent == home + "/Library/Developer/CoreSimulator/Devices" {
            return "Simulator. Xcode can make a new one any time"
        }
        switch n.kind {
        case .unmeasured: return LensAccess.full ? "Snapshots, purgeable and hidden system data"
                                                 : "Folders skipped without Full Disk Access, snapshots and system data"
        case .rebuildable: return "Safe to clear. Rebuilt on demand"
        case .project: return "Project"
        case .apps: return n.isDir ? "App" : "File"
        case .appData: return "App data"
        case .system: return "Part of macOS"
        case .yourFiles, .other: return n.isDir ? "Folder" : "File"
        }
    }
}

/// A folder or file as a pale moon in the color of what it is.
struct LensMoon: View {
    let node: LensNode
    let r: CGFloat
    var hovered = false
    var dimmed = false
    var checked = false

    /// Lit from the upper left: a near-white highlight into the kind's pale fill.
    static func palette(_ k: LensKind) -> [UInt32] {
        let fill: UInt32
        switch k {
        case .rebuildable: fill = Theme.Hex.accentFill
        case .project: fill = Theme.Hex.moonProject
        case .yourFiles: fill = Theme.Hex.lilacFill
        case .appData, .apps, .system, .other: fill = Theme.Hex.moonNeutral
        case .unmeasured: fill = Theme.Hex.tint
        }
        return [Theme.Hex.moonLight, fill]
    }

    /// The kind's stronger color, for the legend.
    static func dot(_ k: LensKind) -> Color {
        switch k {
        case .rebuildable: return Theme.accentBright
        case .project: return Theme.projectDot
        case .yourFiles: return Theme.lilacText
        case .appData, .apps, .system, .other: return Theme.keepText
        case .unmeasured: return Theme.tintStrong
        }
    }

    static func gradient(_ k: LensKind, radius: CGFloat) -> RadialGradient {
        RadialGradient(colors: palette(k).map { Color(hex: $0) }, center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: radius)
    }

    var body: some View {
        ZStack {
            disc
            if r > 36 {
                label
            } else if hovered {
                tag
            }
            if checked {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.onAccent, Theme.accent)
                    .offset(x: r * 0.62, y: -r * 0.62)
            }
        }
        .scaleEffect(hovered ? 1.1 : 1)
        .opacity(dimmed ? 0.55 : 1)
        .zIndex(hovered ? 2 : 0)
        .contentShape(Circle())
        .help("\(node.name) · \(node.locked ? "not measured" : Fmt.bytes(node.bytes))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(node.name), \(node.locked ? "not measured" : Fmt.bytes(node.bytes))")
    }

    private var disc: some View {
        let dashed = node.kind == .unmeasured
        let rim: Color = checked || hovered ? Theme.accentBright : dashed ? Theme.secondary.opacity(0.45) : .white.opacity(0.7)
        return Circle()
            .fill(Self.gradient(node.kind, radius: r * 1.4))
            .overlay(Circle().strokeBorder(rim, style: StrokeStyle(lineWidth: checked || hovered ? 2.5 : 1, dash: dashed ? [5, 4] : [])))
            .frame(width: r * 2, height: r * 2)
            .shadow(color: Theme.clayShadow, radius: hovered ? 16 : 10, y: hovered ? 10 : 6)
    }

    private var label: some View {
        VStack(spacing: 3) {
            Text(node.name).font(.system(size: r > 90 ? 15 : r > 55 ? 13 : 11, weight: .semibold)).foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(node.locked ? "Not measured" : Fmt.bytes(node.bytes)).font(.system(size: r > 90 ? 13 : 11)).monospacedDigit()
                .foregroundStyle(Theme.secondary)
            if hovered && node.kind == .rebuildable {
                Text("Safe to clear").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accentText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.surface)).padding(.top, 4)
            }
        }
        .frame(width: max(r * 1.6, hovered ? 120 : 0))
    }

    /// Too small to hold its own label: a readable tag above the moon instead.
    private var tag: some View {
        VStack(spacing: 2) {
            Text(node.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            Text(node.locked ? "Not measured" : Fmt.bytes(node.bytes)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface)
            .shadow(color: Theme.clayShadow, radius: 6, y: 3))
        .fixedSize()
        .offset(y: -r - 26)
    }
}

/// While Space Lens measures, small moons in the colors of what it finds drift out from behind the app's moon
/// and settle into a cluster, a hint of the map to come. Still with Reduce Motion. The app's only looping motion,
/// and only while it's working.
struct GatherMoons: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let moons: [(kind: LensKind, size: CGFloat, x: CGFloat, y: CGFloat)] = [
        (.yourFiles, 30, 106, -40), (.appData, 22, 124, 6), (.apps, 26, 100, 48),
        (.rebuildable, 18, -92, 44), (.system, 20, -86, -50), (.project, 14, 58, -72)
    ]
    static let period = 6.0

    /// One moon's trip, `f` from 0 to 1: out from behind the big moon (first 55%), a gentle bob, then a fade.
    static func stage(_ f: Double) -> (travel: Double, opacity: Double, scale: Double, bob: Double) {
        let x: Double = min(1, f / 0.55)
        let travel: Double = x * x * (3 - 2 * x)
        let opacity: Double = f < 0.15 ? f / 0.15 : f > 0.85 ? (1 - f) / 0.15 : 1
        let shrink: Double = f > 0.85 ? 0.1 * (f - 0.85) / 0.15 : 0
        let bob: Double = f > 0.55 ? -4 * sin(min(1, (f - 0.55) / 0.3) * .pi) : 0
        return (travel, opacity, 0.2 + 0.8 * travel - shrink, bob)
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let breathe: CGFloat = reduceMotion ? 1 : 1 + 0.015 * CGFloat(sin(t * 2 * .pi / 3.2))
            ZStack {
                ForEach(0..<Self.moons.count, id: \.self) { i in
                    moon(i, t: t)
                }
                Moon(size: 110).scaleEffect(breathe)
            }
        }
        .accessibilityHidden(true)
    }

    private func moon(_ i: Int, t: Double) -> some View {
        let m = Self.moons[i]
        let f: Double = (t - Double(i)).truncatingRemainder(dividingBy: Self.period) / Self.period
        let s = reduceMotion ? (travel: 1.0, opacity: 1.0, scale: 1.0, bob: 0.0) : Self.stage(f)
        return Circle()
            .fill(LensMoon.gradient(m.kind, radius: m.size))
            .frame(width: m.size, height: m.size)
            .shadow(color: Theme.clayShadow, radius: 4, x: 1, y: 3)
            .scaleEffect(s.scale)
            .opacity(s.opacity)
            .offset(x: m.x * CGFloat(s.travel), y: m.y * CGFloat(s.travel) + CGFloat(s.bob))
    }
}
