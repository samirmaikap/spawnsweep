import SwiftUI
import AppKit

/// Worktrees, leftover branches, build output, simulators and AI app storage, each a card of rows.
struct StoragePage: View {
    @Environment(AppModel.self) private var model
    @State private var showAllRepos = false
    @State private var showAllDevices = false

    /// Longer lists show this many and fold the rest.
    private static let shown = 5
    private static let buildsID = "builds"

    private var measuring: Bool { model.disk.inProgress || model.diskScanning }

    var body: some View {
        ScrollViewReader { proxy in
            PageScroll {
                header(proxy)
                worktreesSection
                buildsSection.id(Self.buildsID)
                branchesSection
                devicesSection
                appsSection
            }
        }
    }

    private func header(_ proxy: ScrollViewProxy) -> some View {
        // Redrawn on a timer, so "Measured just now" gets older.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            PageHeader(title: "Storage", subtitle: subtitle) {
                if model.reclaimableDisk > 0 {
                    Button("Review Cleanup") { reviewCleanup(proxy) }.buttonStyle(.quietLarge)
                }
            }
        }
    }

    private var subtitle: String {
        var line = "Worktrees, build output and simulators your projects can rebuild."
        let bytes = model.disk.worktreeBytes, repos = model.disk.repos.count
        if bytes > 0 { line += " \(Fmt.bytes(bytes)) in worktrees across \(repos) repo\(repos == 1 ? "" : "s")." }
        // The status wraps as a whole, never between "2h" and "0m".
        if let status = scanStatus { line += " " + status.replacingOccurrences(of: " ", with: "\u{00a0}") }
        return line
    }

    /// "Updating · measured 34 of 81." while scanning, "Measured 5m ago." when idle.
    private var scanStatus: String? {
        let n = model.diskMeasured, of = model.diskTotal
        guard measuring else { return model.diskUpdatedAt.map { "Measured \(Fmt.ago($0))." } }
        if model.diskUpdatedAt != nil { return of > 0 ? "Updating · measured \(n) of \(of)." : "Updating…" }
        return of > 0 ? "Measured \(n) of \(of) worktree\(of == 1 ? "" : "s")." : "Looking for worktrees…"
    }

    /// Opens the repo with the most to slim; otherwise shows the build output, where the rest of the reclaimable
    /// space lives.
    private func reviewCleanup(_ proxy: ScrollViewProxy) {
        if let repo = model.disk.repos.max(by: { $0.slimBytes < $1.slimBytes }), repo.slimBytes > 0 {
            model.openRepo(repo.path)
        } else {
            withAnimation { proxy.scrollTo(Self.buildsID, anchor: .top) }
        }
    }

    // MARK: - Worktrees

    private func count(_ f: WorktreeFilter) -> Int { model.disk.worktrees.filter { f.matches($0.status) }.count }

    /// The chosen filter, or All once nothing matches it anymore (its chip is hidden then).
    private var activeFilter: WorktreeFilter {
        let f = model.worktreeFilter
        return f == .all || count(f) > 0 ? f : .all
    }

    /// Every repo, or only repos with matching worktrees, each holding just those worktrees.
    private var visibleRepos: [RepoGroup] {
        let f = activeFilter
        guard f != .all else { return model.disk.repos }
        return model.disk.repos.compactMap { r in
            let ws = r.worktrees.filter { f.matches($0.status) }
            return ws.isEmpty ? nil : RepoGroup(name: r.name, path: r.path, worktrees: ws)
        }
    }

    private var worktreesSection: some View {
        let repos = visibleRepos
        let scope = repos.flatMap(\.worktrees)
        return Panel(title: "Worktrees", subtitle: repos.isEmpty ? "" : worktreesNote(scope.count, repos: repos.count), trailing: {
            BulkWorktreeActions(worktrees: scope, allTitle: activeFilter == .all)
        }) {
            if repos.isEmpty {
                if measuring { SkeletonRows() }
                else {
                    EmptyState(symbol: "arrow.triangle.branch", title: "No worktrees found",
                               message: "SpawnSweep looks for git worktrees in your development folders and agent worktree folders.")
                }
            } else {
                filterChips
                repoCard(repos)
            }
        }
    }

    /// "41 merged worktrees in 6 repos. Slimming removes …"
    private func worktreesNote(_ n: Int, repos: Int) -> String {
        "\(activeFilter.describe(n)) in \(repos) repo\(repos == 1 ? "" : "s"). "
            + "Slimming removes node_modules and build output and keeps your source, local edits and .env files."
    }

    private var filterChips: some View {
        ChipTabs(selection: Binding(get: { activeFilter }, set: { model.worktreeFilter = $0 }),
                 options: WorktreeFilter.allCases.compactMap { f in
                     let n = count(f)
                     return f == .all || n > 0 ? (f, "\(f.title) \(n)") : nil
                 })
            .monospacedDigit()
    }

    private func repoCard(_ repos: [RepoGroup]) -> some View {
        // Folding a single repo would save nothing.
        let folds = repos.count > Self.shown + 1
        let visible = folds && !showAllRepos ? Array(repos.prefix(Self.shown)) : repos
        return LazyVStack(spacing: 0) {
            ForEach(visible) { r in
                if r.id != visible.first?.id { Hairline() }
                repoRow(r)
            }
            if folds {
                Hairline()
                foldRow(Array(repos.dropFirst(Self.shown)))
            }
        }
        .rowCard()
    }

    /// "7 more repos", or the way to fold them again.
    private func foldRow(_ rest: [RepoGroup]) -> some View {
        let n = rest.count, trees = rest.reduce(0) { $0 + $1.worktrees.count }
        let bytes = rest.reduce(Int64(0)) { $0 + $1.totalBytes }
        return ResourceRow(symbol: "ellipsis", title: "\(n) more repo\(n == 1 ? "" : "s")",
                           subtitle: "\(trees) worktree\(trees == 1 ? "" : "s")",
                           value: bytes > 0 ? Fmt.bytes(bytes) : nil) {
            Button(showAllRepos ? "Show Fewer" : "Show All") { showAllRepos.toggle() }.buttonStyle(.quiet)
                .accessibilityLabel(showAllRepos ? "Show fewer repos" : "Show all repos")
        }
    }

    /// One repo per row; the whole row opens its worktrees, as does its Review button.
    private func repoRow(_ r: RepoGroup) -> some View {
        let unsized = r.worktrees.filter { $0.sizeBytes == nil }.count
        return HStack(spacing: 12) {
            Button { model.openRepo(r.path) } label: {
                ResourceRow(symbol: "folder", title: r.name, subtitle: repoDetail(r, unsized: unsized),
                            value: unsized == r.worktrees.count ? "Measuring…" : Fmt.bytes(r.totalBytes))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the repository")
            Button("Review") { model.openRepo(r.path) }.buttonStyle(.quiet)
                .accessibilityLabel("Review \(r.name), \(r.worktrees.count) worktrees")
        }
        .help(r.path)
    }

    private func repoDetail(_ r: RepoGroup, unsized: Int) -> String {
        let n = r.worktrees.count
        var parts = ["\(n) worktree\(n == 1 ? "" : "s")"]
        if r.slimBytes > 0 { parts.append("\(Fmt.bytes(r.slimBytes)) dependencies") }
        else if unsized == 0 { parts.append("no dependencies to slim") }
        let other = r.totalBytes - r.slimBytes
        if other > 0 { parts.append("\(Fmt.bytes(other)) code & other") }
        if unsized > 0 { parts.append("measuring…") }
        let unpushed = r.worktrees.filter { if case .unpushed = $0.status { return true }; return false }.count
        if unpushed > 0 { parts.append("\(unpushed) with unpushed commits") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Leftover agent branches

    @ViewBuilder private var branchesSection: some View {
        if !model.disk.agentBranches.isEmpty {
            Panel(title: "Leftover agent branches") {
                RowCard(items: model.disk.agentBranches) { g in
                    ResourceRow(symbol: "arrow.triangle.branch", title: g.repoName, subtitle: branchDetail(g),
                                value: "\(g.branches.count) branch\(g.branches.count == 1 ? "" : "es")") {
                        Button { model.reviewDeleteBranches(g) } label: { Label("Delete…", systemImage: "trash") }
                            .buttonStyle(.action)
                            .accessibilityLabel("Delete merged branches in \(g.repoName)…")
                    }
                    .help(g.repoPath)
                }
            }
        }
    }

    private func branchDetail(_ g: AgentBranches) -> String {
        let prefixes = Set(g.branches.compactMap { $0.split(separator: "/").first.map { "\($0)/*" } }).sorted().joined(separator: ", ")
        let n = g.branches.count
        return "\(n) merged \(prefixes) branch\(n == 1 ? "" : "es") · no linked worktrees"
    }

    // MARK: - Build output and simulators

    private struct SummaryRow: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let subtitle: String
        let bytes: Int64
        var remove: (() -> Void)?
    }

    private var buildsSection: some View {
        let dd = model.disk.derivedData
        let orphans = dd.filter(\.orphan), current = dd.filter { !$0.orphan }
        let sims = model.disk.simulatorDevices, unused = model.disk.unusedDevices
        let rows = buildRows(orphans: orphans, current: current, sims: sims, unused: unused)
        return Panel(title: "Build output") {
            if rows.isEmpty {
                if measuring { SkeletonRows(count: 2) }
                else {
                    EmptyState(symbol: "hammer", title: "No build data found",
                               message: "Xcode DerivedData and simulator devices appear here.")
                }
            } else {
                RowCard(items: rows) { buildRow($0) }
            }
        }
    }

    private func buildRow(_ row: SummaryRow) -> some View {
        ResourceRow(symbol: row.symbol, title: row.title, subtitle: row.subtitle, value: Fmt.bytes(row.bytes)) {
            if let remove = row.remove {
                Button(action: remove) { Label("Remove", systemImage: "trash") }.buttonStyle(.action)
                    .accessibilityLabel("Remove \(row.title)")
            }
        }
    }

    /// Largest first; the biggest are listed, the rest fold.
    @ViewBuilder private var devicesSection: some View {
        let sorted = model.disk.unusedDevices.sorted { $0.dataBytes > $1.dataBytes }
        if !sorted.isEmpty {
            let rest = sorted.dropFirst(Self.shown)
            let visible = showAllDevices ? sorted : Array(sorted.prefix(Self.shown))
            let total = sorted.reduce(Int64(0)) { $0 + $1.dataBytes }
            let restBytes = rest.reduce(Int64(0)) { $0 + $1.dataBytes }
            Panel(title: "Unused simulators", subtitle: "Not booted for 30 days or more. Apps and data on them are lost if deleted.", trailing: {
                if sorted.count > 1 {
                    Button("Review All · \(Fmt.bytes(total))") { model.reviewDeleteDevices(model.disk.unusedDevices) }
                        .buttonStyle(.quiet).monospacedDigit()
                        .accessibilityLabel("Review all unused simulators, \(Fmt.bytes(total))")
                }
            }) {
                RowCard(items: visible) { deviceRow($0) }
                if !rest.isEmpty {
                    ShowMoreButton(expanded: showAllDevices, hiddenCount: rest.count, detail: Fmt.bytes(restBytes)) { showAllDevices.toggle() }
                }
            }
        }
    }

    private func deviceRow(_ d: Device) -> some View {
        ResourceRow(symbol: "iphone", title: d.runtime.isEmpty ? d.name : "\(d.name) · \(d.runtime)",
                    subtitle: d.lastUsed.map { "Last used \(Fmt.ago($0)) · not booted" } ?? "No recorded use · not booted",
                    value: Fmt.bytes(d.dataBytes)) {
            Button("Review") { model.reviewDeleteDevice(d) }.buttonStyle(.quiet)
                .accessibilityLabel("Review removal of \(d.name)")
        }
    }

    private func buildRows(orphans: [DerivedDataEntry], current: [DerivedDataEntry], sims: [Device], unused: [Device]) -> [SummaryRow] {
        func folders(_ n: Int) -> String { "\(n) folder\(n == 1 ? "" : "s")" }
        func sum(_ es: [DerivedDataEntry]) -> Int64 { es.reduce(0) { $0 + $1.bytes } }
        var rows: [SummaryRow] = []
        if !orphans.isEmpty {
            rows.append(SummaryRow(id: "orphan", symbol: "hammer", title: "Orphan Xcode DerivedData",
                                   subtitle: "\(folders(orphans.count)) whose project folder no longer exists",
                                   bytes: sum(orphans), remove: { reviewOrphans(orphans) }))
        }
        if !current.isEmpty {
            rows.append(SummaryRow(id: "derived", symbol: "hammer", title: "Xcode DerivedData",
                                   subtitle: "\(folders(current.count)) for projects still on this Mac · kept for faster builds",
                                   bytes: sum(current)))
        }
        if !sims.isEmpty {
            let n = sims.count
            rows.append(SummaryRow(id: "sims", symbol: "iphone", title: "Simulator devices",
                                   subtitle: "\(n) device\(n == 1 ? "" : "s") · " + (unused.isEmpty ? "all used in the last 30 days"
                                                                                     : "\(unused.count) unused for more than 30 days"),
                                   bytes: sims.reduce(0) { $0 + $1.dataBytes }))
        }
        return rows
    }

    private func reviewOrphans(_ entries: [DerivedDataEntry]) {
        let n = entries.count
        var spec = DialogSpec(icon: "hammer",
                              title: "Remove \(n) orphan DerivedData folder\(n == 1 ? "" : "s")?",
                              subtitle: "Their Xcode projects no longer exist on this Mac.",
                              items: entries.map { e in
                                  DialogItem(id: e.path, label: e.workspace.map { ($0 as NSString).lastPathComponent } ?? (e.path as NSString).lastPathComponent,
                                             detail: Fmt.bytes(e.bytes))
                              },
                              notes: ["Only build products and indexes inside ~/Library/Developer/Xcode/DerivedData are deleted. No source code is touched, and Xcode rebuilds this data if the project comes back."],
                              confirmTitle: "Remove build data")
        spec.action = { chosen in OrphanDerivedData.remove(Array(chosen)) }
        model.present(spec)
    }

    // MARK: - AI app storage

    private var appsSection: some View {
        let apps = model.disk.aiApps
        return Panel(title: "AI app storage", subtitle: "App-managed worktrees go through that app's cleanup. SpawnSweep won't bypass it.") {
            if apps.isEmpty {
                if measuring { SkeletonRows(count: 2) }
                else {
                    EmptyState(symbol: "sparkles", title: "No AI app storage found",
                               message: "Storage for your AI coding tools appears here when they're installed.")
                }
            } else {
                RowCard(items: apps) { appRow($0) }
            }
        }
    }

    private func appRow(_ a: AppStorage) -> some View {
        ResourceRow(symbol: Agent.allCases.first { a.name.hasPrefix($0.rawValue) }?.symbol ?? "folder",
                    title: a.name, subtitle: a.note, value: Fmt.bytes(a.bytes)) {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) }
                .buttonStyle(.quiet)
                .accessibilityLabel("Show \(a.name) in Finder")
        }
        .help(a.path)
    }
}

// MARK: - Orphan DerivedData removal

/// Deletes DerivedData folders whose Xcode project is gone. Re-checks every condition at run time,
/// so a stale preview can't delete anything else.
enum OrphanDerivedData {
    static let base = Shell.home + "/Library/Developer/Xcode/DerivedData"

    static func remove(_ paths: [String]) -> Actions.Outcome {
        var o = Actions.Outcome()
        for path in paths {
            if let why = refusal(path) { o.failures.append(why); continue }
            let size = Shell.du(path) ?? 0
            do {
                try FileManager.default.removeItem(atPath: path)
                o.freedDisk += size
            } catch {
                o.failures.append("Couldn't remove \((path as NSString).lastPathComponent): \(error.localizedDescription)")
            }
        }
        return o
    }

    /// Why a path must not be deleted, or nil when it is a real orphan folder directly inside DerivedData.
    static func refusal(_ path: String) -> String? {
        let ns = path as NSString
        let name = ns.lastPathComponent
        guard ns.deletingLastPathComponent == base, !name.isEmpty, !name.hasPrefix("."), name != "ModuleCache.noindex" else {
            return "\(path) isn't inside Xcode's DerivedData folder, so it stays."
        }
        // attributesOfItem doesn't follow symlinks, so a link pointing elsewhere is refused here.
        guard (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory else {
            return "\(name) is no longer a folder, so it stays."
        }
        guard let ws = NSDictionary(contentsOfFile: path + "/info.plist")?["WorkspacePath"] as? String else {
            return "\(name) has no project record, so it stays."
        }
        if FileManager.default.fileExists(atPath: ws) { return "\((ws as NSString).lastPathComponent) exists again, so its build data stays." }
        return nil
    }
}

// MARK: - Shared pieces

/// Inline loading state for a panel.
struct ProgressLine: View {
    var text = "Measuring…"
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
    }
}
