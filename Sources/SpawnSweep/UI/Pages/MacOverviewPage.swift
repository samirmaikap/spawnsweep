import SwiftUI
import AppKit

/// This Mac: how full the disk and memory are, the ways to clean up, and what's using the most memory.
struct MacOverviewPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageScroll {
            PageHeader(title: "This Mac", subtitle: macLine)
            if !model.license.isPro {
                let found = model.junk.totalBytes + model.largeFiles.staleBytes
                ProBanner(title: "Clean your whole Mac from here.",
                          line: found > 0 ? "SpawnSweep already found \(Fmt.bytes(model.junk.totalBytes)) of junk and \(Fmt.bytes(model.largeFiles.staleBytes)) in files you haven't opened in months. Pro clears them with a preview first and the same safety rules, so you don't need a second cleaner."
                                          : "Disk, memory, junk and forgotten files, next to your agent leftovers. Pro clears them with a preview first and the same safety rules, so you don't need a second cleaner.",
                          button: "See Pro", prominent: true)
            }
            gauges
            memoryWarning
            quickWins
            appsPanel
        }
        .onAppear { model.system.refresh() }
    }

    /// "macOS 26.6 · 36 GB memory"
    private var macLine: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let os: String = "macOS \(v.majorVersion).\(v.minorVersion)"
        let total = model.system.memory.total
        return total > 0 ? os + " · " + mem(total) + " memory" : os
    }

    private var junkMeasuring: Bool { model.junk.scanning || model.junk.scannedAt == nil }
    private var largeMeasuring: Bool { model.largeFiles.scanning || model.largeFiles.scannedAt == nil }
    /// Worktree dependencies plus unused simulators. Xcode DerivedData is left out only when Pro's Junk counts it,
    /// so the same gigabytes aren't counted twice; the free edition has no Junk and adds it here.
    private var devLeftovers: Int64 {
        let base = model.disk.slimBytes + model.disk.unusedDeviceBytes
        return Edition.hasPro ? base : base + model.disk.derivedData.reduce(0) { $0 + $1.bytes }
    }
    private var devMeasuring: Bool { model.diskUpdatedAt == nil && (model.disk.inProgress || model.diskScanning) }

    /// Memory reads in binary units, like Activity Monitor ("16 GB", not "17.2 GB").
    private func mem(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .memory) }

    // MARK: - Storage and memory

    private var gauges: some View {
        HStack(alignment: .top, spacing: 16) {
            storageGauge
            memoryGauge
        }
        .fixedSize(horizontal: false, vertical: true)   // both cards as tall as the taller one
    }

    private var storageGauge: some View {
        let v = model.system.volume
        let junk = junkMeasuring ? 0 : model.junk.totalBytes
        let large = largeMeasuring ? 0 : model.largeFiles.staleBytes
        let reclaim = (Edition.hasPro ? junk + large : 0) + (devMeasuring ? 0 : devLeftovers)
        let known = v.total > 0
        return Gauge(title: "Storage", symbol: "internaldrive",
                     value: known ? "\(Fmt.bytes(v.free)) free" : "Measuring…",
                     fraction: known ? Double(v.used) / Double(v.total) : 0,
                     lines: known ? ["\(Fmt.bytes(v.used)) of \(Fmt.bytes(v.total)) used", storageInsight(v, reclaim: reclaim)] : [])
    }

    private func storageInsight(_ v: VolumeStats, reclaim: Int64) -> String {
        let tight = Double(v.free) < Double(v.total) * 0.1
        switch (tight, reclaim > 0) {
        case (true, true): return Edition.hasPro ? "Space is tight. Junk, old files, and developer leftovers could give back about \(Fmt.bytes(reclaim))."
                                                 : "Space is tight. Developer leftovers could give back about \(Fmt.bytes(reclaim))."
        case (true, false): return "Space is tight. macOS works best with at least 10% free."
        case (false, true): return Edition.hasPro ? "About \(Fmt.bytes(reclaim)) of the used space is junk, old files, or developer leftovers."
                                                  : "About \(Fmt.bytes(reclaim)) of the used space is developer leftovers."
        case (false, false): return "Plenty of room. Nothing much is piling up."
        }
    }

    private var memoryGauge: some View {
        let m = model.system.memory
        let free = max(0, m.total - m.used - m.cached)
        let figures: [(String, Int64)] = [("App", m.app), ("Wired", m.wired), ("Compressed", m.compressed),
                                          ("Cached", m.cached), ("Free", free)]
        // A name and its figure never wrap apart.
        let parts: [String] = figures.map { "\($0.0) \(mem($0.1))".replacingOccurrences(of: " ", with: "\u{00a0}") }
        let swap: String = m.swapUsed > 0 ? "\(mem(m.swapUsed)) of swap in use." : "No swap in use."
        let known = m.total > 0
        return Gauge(title: "Memory", symbol: "memorychip",
                     value: known ? "\(mem(m.used)) of \(mem(m.total))" : "Measuring…",
                     fraction: known ? Double(m.used) / Double(m.total) : 0,
                     lines: known ? [swap, parts.joined(separator: " · ")] : [],
                     badge: known ? pressureBadge(m.pressure) : nil)
    }

    private func pressureBadge(_ p: MemoryStats.Pressure) -> Badge {
        switch p {
        case .normal: return Badge(text: "Pressure normal", style: .success, symbol: "checkmark")
        case .warning: return Badge(text: "Under pressure", style: .warning, symbol: "exclamationmark.triangle")
        case .critical: return Badge(text: "Heavy pressure", style: .warning, symbol: "exclamationmark.triangle.fill")
        }
    }

    @ViewBuilder private var memoryWarning: some View {
        switch model.system.memory.pressure {
        case .critical: WarningBanner(text: "Memory is under heavy pressure. Quit apps you're not using. That helps more than any 'free memory' button.")
        case .warning: WarningBanner(text: "Memory is under pressure. Closing apps you're not using helps more than any 'free memory' button.")
        case .normal: EmptyView()
        }
    }

    // MARK: - Quick wins

    /// Each card shows a total and one line of what's inside. Clicking opens its page.
    private var quickWins: some View {
        let junkTop = model.junk.categories.filter { $0.bytes > 0 && !$0.unreadable }.sorted { $0.bytes > $1.bytes }.prefix(2)
            .map { "\($0.title) \(Fmt.bytes($0.bytes))" }.joined(separator: " · ")
        let files = model.largeFiles.files
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: Edition.hasPro ? 2 : 1)
        return Panel(title: "Clean up this Mac", subtitle: "Open a card to see what's inside.") {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                if Edition.hasPro {
                    card(.junk, title: "Junk", value: junkMeasuring ? "Measuring…" : Fmt.bytes(model.junk.totalBytes),
                         caption: junkMeasuring || junkTop.isEmpty ? "Caches, logs, and leftovers apps don't clean up." : junkTop)
                    card(.largeFiles, title: "Large & old files", value: largeMeasuring ? "Measuring…" : Fmt.bytes(model.largeFiles.totalBytes),
                         caption: largeMeasuring ? "Big files you haven't opened in a while."
                            : "\(files.count) file\(files.count == 1 ? "" : "s") · \(Fmt.bytes(model.largeFiles.staleBytes)) not opened in 6 months")
                    card(.spaceLens, title: "Space Lens", value: "Explore", caption: "See what fills your disk, folder by folder.")
                }
                card(.storage, symbol: "hammer", title: "Developer leftovers", value: devMeasuring ? "Measuring…" : Fmt.bytes(devLeftovers),
                     caption: "Dependencies and build output your projects can rebuild.")
            }
        }
    }

    private func card(_ page: Page, symbol: String? = nil, title: String, value: String, caption: String) -> some View {
        Button { model.go(page) } label: { CardLabel(symbol: symbol ?? page.symbol, title: title, value: value, caption: caption) }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(title), \(value)")
            .accessibilityHint(caption)
    }

    // MARK: - Top apps

    private var appsPanel: some View {
        let apps = model.system.topApps
        let running = NSWorkspace.shared.runningApplications
        return Panel(title: "Using the most memory") {
            if apps.isEmpty {
                SkeletonRows()
            } else {
                VStack(spacing: 0) {
                    ForEach(apps) { a in
                        if a.id != apps.first?.id { Hairline() }
                        appRow(a, gui: a.bundleID.flatMap { id in running.first { $0.bundleIdentifier == id && $0.activationPolicy == .regular } })
                    }
                    leftoversRow
                }
                .rowCard()
            }
        }
    }

    private func appRow(_ a: AppMemory, gui: NSRunningApplication?) -> some View {
        ResourceRow(symbol: a.bundleID != nil ? "app" : "gearshape.2", title: a.name,
                    subtitle: gui != nil ? "Open app" : a.bundleID != nil ? "Running in the background" : "System or command-line process",
                    value: mem(a.bytes), image: gui?.icon) {
            // Graceful quit: the app may ask to save first.
            if let gui, gui != .current {
                Button("Quit") { gui.terminate() }.buttonStyle(.quiet).accessibilityLabel("Quit \(a.name)")
            }
        }
    }

    @ViewBuilder private var leftoversRow: some View {
        let leftovers = model.workspace.allResources.reduce(Int64(0)) { $0 + $1.memoryBytes }
        if leftovers > 0 {
            Hairline()
            ResourceRow(symbol: Page.home.symbol, title: "Agent leftovers", subtitle: "Servers and tools agents left running.",
                        value: mem(leftovers)) {
                Button("Review on Home") { model.go(.home) }.buttonStyle(.quiet)
            }
        }
    }
}

/// One figure on a glass card: what it measures, how much, a bar for the used share and what that means.
private struct Gauge: View {
    let title: String
    let symbol: String
    let value: String
    let fraction: Double
    let lines: [String]
    var badge: Badge?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, size: 30, tone: .sage)
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                badge
            }
            Text(value).font(.system(size: 28, weight: .medium)).tracking(-0.5).monospacedDigit().foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
            bar
            ForEach(lines, id: \.self) { line in
                Text(line).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clay(radius: 22)
        .accessibilityElement(children: .combine)
    }

    private var bar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.barTrack)
                Capsule().fill(LinearGradient(colors: [Theme.barNeutralLight, Theme.barNeutral], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)   // the figures carry it
    }
}

/// What a quick-win card shows: tile, name, figure and a line, with a chevron.
private struct CardLabel: View {
    let symbol: String
    let title: String
    let value: String
    let caption: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: symbol, size: 44, tone: .mint)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                Text(value).font(.system(size: 24, weight: .medium)).monospacedDigit().foregroundStyle(Theme.text)
                    .lineLimit(1).contentTransition(.numericText())
                Text(caption).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .lineLimit(2, reservesSpace: true)   // cards in a row stay the same height
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clay(radius: 22)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
