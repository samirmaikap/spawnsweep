import SwiftUI

/// Home: what's running on this Mac and what nothing is using, with the action that stops each.
struct HomePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let home = model.homeSections
        PageScroll(spacing: 22, footer: false, insets: .home) {
            HomeHeader()
            ForEach(model.workspace.tunnels) { TunnelBanner(tunnel: $0) }
            // Plan 1 usage banner goes here
            ClaudePaneBanner()
            FreeSpaceCard()
            if !home.scanned {
                LookingForRunning()
            } else if home.running.isEmpty && home.idle.isEmpty {
                NothingRunning()
            } else {
                if !home.running.isEmpty { runningNow(home.running) }
                if !home.idle.isEmpty { idle(home.idle) }
            }
        }
    }

    private func runningNow(_ rows: [HomeRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Running now", subtitle: "Active sessions. Stopping one asks first.")
            RowCard(items: rows) { HomeRowView(row: $0, idle: false) }
        }
    }

    private func idle(_ rows: [HomeRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Idle", subtitle: "Still running, but nothing is using them.") {
                StopAllIdleButton(count: rows.count)
            }
            RowCard(items: rows) { HomeRowView(row: $0, idle: true) }
        }
    }
}

/// Title, how busy the Mac is, a rescan and the way into the command palette.
private struct HomeHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Home").heading(30)
                Text(summary).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 12)
            // Only the disk scan changes the label: the quick one runs every few seconds and would make it flicker.
            Button { model.refresh(withStats: true); model.refreshDisk() } label: {
                Label(model.diskScanning ? "Scanning…" : "Scan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.quietLarge)
            .accessibilityLabel("Scan")
            .accessibilityValue(model.diskScanning ? "Scanning" : "")
            search
        }
    }

    private var search: some View {
        Button { model.paletteOpen = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                Text("Projects, ports, sessions").lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            .frame(width: 220)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .clay(radius: 20)
        }
        .buttonStyle(.plain)
        .help("Find a project, port, or session (⌘K)")
        .accessibilityLabel("Open the command palette")
    }

    /// "2 sessions active · Memory 21 of 36 GB". Says nothing about sessions before the first scan.
    private var summary: String {
        var parts: [String] = []
        if model.workspace.scannedAt != .distantPast {
            let n = model.workspace.sessions.filter(\.state.isActive).count
            parts.append(n == 0 ? "No sessions active" : "\(n) session\(n == 1 ? "" : "s") active")
        }
        let memory = model.system.memory
        if memory.total > 0 {
            let used: String = Fmt.memory(memory.used), total: String = Fmt.memory(memory.total)
            // One "GB" is enough when both figures use it.
            let first = total.hasSuffix(" GB") ? used.replacingOccurrences(of: " GB", with: "") : used
            parts.append("Memory \(first) of \(total)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Something is reachable from the internet: what, who started it, and the button that stops it.
private struct TunnelBanner: View {
    @Environment(AppModel.self) private var model
    let tunnel: Tunnel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).fontWeight(.semibold)
                Text(origin).font(.system(size: 12))
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button { model.reviewStop(tunnel.resource) } label: { Label("Stop Tunnel", systemImage: "stop.fill") }
                .buttonStyle(.danger)
                .accessibilityLabel("Stop the \(tunnel.tool) tunnel")
        }
        .font(.system(size: 13)).foregroundStyle(Theme.roseText)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Theme.roseFill.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var headline: String {
        (tunnel.targetPort.map { "localhost:" + String($0) } ?? "A local port") + " is open to the internet"
    }

    /// "cloudflared started it 40m ago from decize-webapp."
    private var origin: String {
        var line: String = tunnel.tool + (tunnel.resource.startedAt.map { " started it " + Fmt.ago($0) } ?? " is running it")
        if let owner = model.workspace.session(for: tunnel.resource) { line += " from " + owner.project }
        return line + "."
    }
}

/// How much disk space can come back, and where to look. Plan 4 replaces this card with the tiered scan.
private struct FreeSpaceCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                heading
                figure.padding(.top, 6)
                HStack(spacing: 12) {
                    Button("Review") { model.go(.storage) }.buttonStyle(.primaryLarge).accessibilityLabel("Review storage")
                    Button("Explore Disk…") { model.go(.spaceLens) }.buttonStyle(.quietLarge)
                }
                .padding(.top, 18)
            }
            Spacer(minLength: 0)
            Moon(size: 112).frame(width: 136).allowsHitTesting(false)
        }
        .padding(24)
        .clay(radius: 26, tint: Theme.heroTint)
    }

    /// Redrawn on a timer: nothing else changes while "Scanned just now" gets older.
    private var heading: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let note: String = model.diskUpdatedAt.map { "Scanned " + Fmt.ago($0) } ?? "First scan running"
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Free up space").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("· " + note).font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        }
    }

    /// Until the first scan is complete the figure only counts what it has found, and never shows a zero as a result.
    private var figure: some View {
        let bytes = model.reclaimableDisk
        let measured = model.diskUpdatedAt != nil
        let waiting = !measured && bytes == 0
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(waiting ? "Measuring…" : Fmt.bytes(bytes))
                .font(.system(size: 44, weight: .medium)).tracking(-1).monospacedDigit().foregroundStyle(Theme.text)
                .contentTransition(.numericText())
            if !waiting {
                Text(measured ? "can be freed" : "found so far").font(.system(size: 16)).foregroundStyle(Theme.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Rows

/// A Home row and its action. A session's row opens the session; the action lies on top of it.
private struct HomeRowView: View {
    @Environment(AppModel.self) private var model
    let row: HomeRow
    let idle: Bool

    /// The row's session as the latest scan has it.
    private var session: Session? {
        if case .session(let folder) = row.kind { return model.session(folder) }
        return nil
    }

    private var listed: [Resource] { HomeSections.resources(of: row, idle: idle, in: model.workspace) }

    private var isProtected: Bool {
        HomeSections.isProtected(listed, of: row, in: model.workspace, ports: model.prefs.protectedPorts)
    }

    /// Where it runs: a session's folder and branch, or a loose resource's command or folder.
    private var tooltip: String {
        guard case .session(let folder) = row.kind else { return listed.first.flatMap { $0.command ?? $0.cwd } ?? row.title }
        let path: String = (folder as NSString).abbreviatingWithTildeInPath
        guard let branch = session?.branch else { return path }
        return path + " · branch " + branch
    }

    var body: some View {
        line
            .overlay(alignment: .trailing) { action }
            .contextMenu { protectMenu }
    }

    @ViewBuilder private var line: some View {
        let content = LineRow(symbol: row.symbol, live: row.live, title: row.title, detail: row.detail,
                              note: listed.compactMap(\.restartNote).first, chips: row.visibleChips,
                              value: row.memoryBytes > 0 ? Fmt.bytes(row.memoryBytes) : "")
        if case .session(let folder) = row.kind {
            Button { model.openSession(folder) } label: { content }
                .buttonStyle(.plain)
                .help(tooltip)
                .accessibilityHint("Opens the session")
        } else {
            content.accessibilityElement(children: .combine).help(tooltip)
        }
    }

    @ViewBuilder private var action: some View {
        if isProtected {
            Badge(text: "Protected", symbol: "lock.fill").allowsHitTesting(false)   // a click on it still opens the session
        } else if !idle, case .session = row.kind {
            if let s = session { runningButton(s) }
        } else {
            RowStopButton(row: row)
        }
    }

    /// A session under Running now: quiet, and it always asks first.
    @ViewBuilder private func runningButton(_ s: Session) -> some View {
        if !s.state.isActive && !row.isLeftOut {
            Button("Stop…") { model.reviewClose(s) }.buttonStyle(.quiet).accessibilityLabel("Stop \(s.project)…")
        } else if listed.count == 1 {
            Button("Stop…") { model.reviewStop(listed[0]) }.buttonStyle(.quiet).accessibilityLabel("Stop \(listed[0].title)…")
        } else {
            // An active session, or what a sweep leaves, is never closed as a whole ("Close session" would tick what
            // this row doesn't list): pick one thing, then its own preview asks.
            Menu {
                ForEach(listed) { r in Button(r.title + "…") { model.reviewStop(r) } }
            } label: {
                Text("Stop…")
            }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Stop something in \(s.project)…")
        }
    }

    @ViewBuilder private var protectMenu: some View {
        let ports: [Int] = Set(listed.flatMap(\.ports)).sorted()
        ForEach(ports, id: \.self) { port in
            Button((model.isProtected(port: port) ? "Unprotect Port :" : "Protect Port :") + String(port)) {
                model.toggleProtected(port: port)
            }
        }
    }
}

// MARK: - Stop actions, shared with the menu bar popover

/// Stop or Shut Down for one row: a session under Idle closes, and a loose resource or a simulator stops on its own.
/// Each opens its preview. `run` lets the popover bring the main window forward first.
/// Not for a session under Running now, which only gets the quiet "Stop…".
struct RowStopButton: View {
    @Environment(AppModel.self) private var model
    let row: HomeRow
    var run: (@escaping () -> Void) -> Void = { $0() }

    var body: some View {
        if case .session(let folder) = row.kind {
            // "Close session" ticks exactly what an Idle row lists, and offers weak links unticked.
            if let s = model.session(folder) {
                button("Stop", "stop.fill", says: "Stop what \(s.project) left running") { model.reviewClose(s) }
            }
        } else if let r = HomeSections.resources(of: row, idle: false, in: model.workspace).first {
            let device = r.kind == .simulator || r.kind == .emulator
            button(device ? "Shut Down" : "Stop", device ? "power" : "stop.fill",
                   says: (device ? "Shut down " : "Stop ") + r.title) { model.reviewStop(r) }
        }
    }

    private func button(_ title: String, _ symbol: String, says: String, _ review: @escaping () -> Void) -> some View {
        Button { run(review) } label: { Label(title, systemImage: symbol) }
            .buttonStyle(.action)
            .accessibilityLabel(says)
    }
}

/// The sweep of everything under Idle. The count is Idle's rows, simulators a sweep leaves unticked included; the
/// preview decides what is ticked.
struct StopAllIdleButton: View {
    @Environment(AppModel.self) private var model
    let count: Int
    var run: (@escaping () -> Void) -> Void = { $0() }

    var body: some View {
        Button { run { model.reviewSweep() } } label: { Label("Stop All Idle · \(count)", systemImage: "stop.fill") }
            .buttonStyle(.action)
    }
}

// MARK: - Shared rows

/// One line in a glass list: tile, name and detail, chips and memory. Its action is laid over the space kept at the
/// right end, so the line itself can be a button. Shared with the session detail.
struct LineRow: View {
    let symbol: String
    var live = false
    let title: String
    let detail: String
    /// How many lines the detail may take; nil shows all of it.
    var detailLines: Int? = 2
    var note: String?
    var chips: [String] = []
    var value = ""

    /// Fits the widest action, "Shut Down" or "Slim Worktree".
    static let actionWidth: CGFloat = 110

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, size: 34, tone: live ? .mint : .sage)
            text
            Spacer(minLength: 0)
            ForEach(Array(chips.enumerated()), id: \.offset) { chip($0.element) }
            Text(value).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.secondary).lineLimit(1)
                .frame(width: 64, alignment: .trailing)
            Color.clear.frame(width: Self.actionWidth, height: 1)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle)
            HStack(spacing: 5) {
                if live { Circle().fill(Theme.accentBright).frame(width: 6, height: 6).accessibilityHidden(true) }
                Text(detail).lineLimit(detailLines).fixedSize(horizontal: false, vertical: detailLines == nil)
            }
            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
            if let note {
                Label(note, systemImage: "arrow.clockwise").font(.system(size: 12)).foregroundStyle(Theme.amberText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Ports and "+N" are never cut short; a long device or watcher name is.
    private func chip(_ text: String) -> some View {
        let port = text.hasPrefix(":")
        return Text(text)
            .font(.system(size: 11.5, design: port ? .monospaced : .default))
            .foregroundStyle(Theme.text.opacity(0.85))
            .lineLimit(1).truncationMode(.middle)
            .fixedSize(horizontal: port || text.hasPrefix("+"), vertical: false)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Theme.tint.opacity(0.9), in: Capsule())
    }
}

/// A section's title and one line about it, with an optional action at the right.
struct SectionHeading<Trailing: View>: View {
    let title: String
    var subtitle = ""
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension SectionHeading where Trailing == EmptyView {
    init(title: String, subtitle: String = "") {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

/// A glass card of rows with hairlines between them.
struct RowCard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Hairline() }
                row(item)
            }
        }
        .rowCard()
    }
}

private struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.border).frame(height: 1) }
}

extension View {
    /// The glass card rows sit on.
    func rowCard() -> some View {
        padding(.horizontal, 18).padding(.vertical, 6).clay(radius: 22)
    }
}

// MARK: - Before the first scan, and nothing running

/// The shape of what's coming, without a looping animation (§9).
private struct LookingForRunning: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Running now", subtitle: "Looking for what's running…")
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    if i > 0 { Hairline() }
                    placeholder(CGFloat(i))
                }
            }
            .rowCard()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Looking for what's running…")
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

private struct NothingRunning: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Running now")
            HStack(spacing: 16) {
                Image(systemName: "moon.zzz").font(.system(size: 26, weight: .light)).foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nothing is running.").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                    Text("Agent sessions, dev servers, simulators and Docker stacks show up here as they start.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .clay(radius: 22)
            .accessibilityElement(children: .combine)
        }
    }
}
