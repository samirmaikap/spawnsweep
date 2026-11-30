import SwiftUI

/// Menu bar companion: Home in brief. Open tunnels, how full the disk is, what's running and what's idle, and the way
/// into Home. Its stop buttons are Home's, and open the same previews in the main window.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    /// The solid fill behind the figures and lines. Not glass: the popover already is.
    private static let wash = Theme.surface.opacity(0.55)

    var body: some View {
        let home = model.homeSections
        VStack(alignment: .leading, spacing: 14) {
            header
            // Security first: something here is reachable from the internet.
            ForEach(model.workspace.tunnels) { tunnel($0) }
            StorageBar(bare: true, run: open)
            stats(home.scanned, running: home.running.count, idle: home.idle.count)
            lines(home.scanned, HomeSections.popoverLines(running: home.running, idle: home.idle))
            if !model.license.isPro && model.junk.totalBytes > 1_000_000_000 { proCard }
            Button { open { model.go(.home) } } label: { Label("Free Up Space", systemImage: "sparkles") }
                .buttonStyle(.primaryLarge)
                .frame(maxWidth: .infinity)
            footer(idle: home.idle.count)
        }
        .padding(18)
        .frame(width: 380)
        .environment(\.insideGlass, true)   // the popover is glass itself
        .onAppear { model.system.refresh() }
        .background {
            ZStack {
                VisualEffect(material: .popover, blending: .behindWindow)
                LinearGradient(colors: [Theme.bg.opacity(0.85), Theme.sidebar.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    // MARK: - Pieces

    private var header: some View {
        HStack(spacing: 10) {
            AppMark(size: 30)
            Text("SpawnSweep").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { open { model.go(.settings) } } label: {
                Image(systemName: "gearshape").font(.system(size: 15)).foregroundStyle(Theme.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -6)   // the glyph, not its click area, lines up with the edge below
            .help("Open Settings")
            .accessibilityLabel("Open Settings")
        }
    }

    private func tunnel(_ t: Tunnel) -> some View {
        Button { open { model.go(.safety) } } label: {
            Label("Public tunnel open: \(t.tool)" + (t.targetPort.map { " → :\($0)" } ?? ""), systemImage: "antenna.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.roseText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.roseFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Safety")
    }

    private func stats(_ scanned: Bool, running: Int, idle: Int) -> some View {
        let figures = HomeSections.popoverStats(scanned: scanned, running: running, idle: idle,
                                                freeable: model.reclaimableDisk, measured: model.diskUpdatedAt != nil)
        return HStack(spacing: 10) {
            ForEach(figures, id: \.label) { figure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(figure.label).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    Text(figure.value).font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                }
                .lineLimit(1)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Up to three of Home's rows, or why there are none.
    private func lines(_ scanned: Bool, _ picked: [(row: HomeRow, idle: Bool)]) -> some View {
        VStack(spacing: 0) {
            if picked.isEmpty {
                Text(scanned ? "Nothing is running." : "Looking for what's running…")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
            }
            ForEach(picked, id: \.row.id) { line in
                if line.row.id != picked.first?.row.id { Rectangle().fill(Theme.border).frame(height: 1) }
                PopoverLine(row: line.row, idle: line.idle, open: open)
            }
        }
        .padding(.horizontal, 12)
        .background(Self.wash, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var proCard: some View {
        Button { open { model.go(.pro) } } label: {
            HStack(spacing: 10) {
                IconTile(symbol: "crown.fill", size: 26, tone: .lilac)
                Text("\(Fmt.bytes(model.junk.totalBytes)) of junk ready to clean").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
                Spacer()
                ProPill()
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(ClayBackground(radius: 14, tint: Theme.heroTint, glass: false, raised: false))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func footer(idle: Int) -> some View {
        HStack(spacing: 8) {
            if idle > 0 {
                StopAllIdleButton(count: idle) { review in open { model.go(.home); review() } }
            }
            Spacer(minLength: 0)
            Button { NSApp.terminate(nil) } label: {
                Text("Quit").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quit SpawnSweep")
            Button("Open SpawnSweep") { open { model.go(.home) } }.buttonStyle(.quiet)
        }
    }

    private func open(_ then: @escaping () -> Void) {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { then() }
    }
}

/// One of Home's rows in two short lines. A session's line opens the session. Only an Idle line has a button, so nothing
/// under Running now stops from here, and what's protected says so.
private struct PopoverLine: View {
    @Environment(AppModel.self) private var model
    let row: HomeRow
    let idle: Bool
    let open: (@escaping () -> Void) -> Void

    private var isProtected: Bool {
        let listed = HomeSections.resources(of: row, idle: idle, in: model.workspace)
        return HomeSections.isProtected(listed, of: row, in: model.workspace, ports: model.prefs.protectedPorts)
    }

    var body: some View {
        HStack(spacing: 8) {
            if case .session(let folder) = row.kind {
                Button { open { model.openSession(folder) } } label: { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the session")
            } else {
                summary.accessibilityElement(children: .combine)
            }
            if isProtected {
                Badge(text: "Protected", symbol: "lock.fill")
            } else if idle {
                RowStopButton(row: row, run: open)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            IconTile(symbol: row.symbol, size: 28, tone: row.live ? .mint : .sage)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                // Fewer chips before any port gets cut in half.
                ViewThatFits(in: .horizontal) {
                    Text(row.brief())
                    Text(row.brief(chips: 1))
                }
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
