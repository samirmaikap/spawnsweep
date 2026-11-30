import SwiftUI
import AppKit

/// One repository's worktrees as rows: status, size, what it's made of, and the one safe next step.
struct WorktreeDetailPage: View {
    let repoPath: String
    @Environment(AppModel.self) private var model
    @State private var sort: Sort = .size

    private enum Sort: String, CaseIterable { case size = "Size", used = "Last used", name = "Name" }

    var body: some View {
        let repo = model.disk.repos.first { $0.path == repoPath }
        PageScroll {
            header(repo)
            if let repo {
                toolbar(repo)
                list(repo)
                Footnote(text: "Local changes are preserved. Unmerged branches need a verified push before removal.")
            } else if model.disk.inProgress || model.diskScanning {
                SkeletonRows()
            } else {
                EmptyState(symbol: "arrow.triangle.branch", title: "No worktrees here anymore",
                           message: "This repository has no extra worktrees in the latest scan.")
            }
        }
    }

    // MARK: - Header

    private func header(_ repo: RepoGroup?) -> some View {
        PageHeader(back: ("Storage", { model.repoDetail = nil }),
                   title: repo?.name ?? (repoPath as NSString).lastPathComponent, subtitle: subtitle(repo),
                   path: (repoPath as NSString).abbreviatingWithTildeInPath) {
            // Both act on the whole repo, so they sit up here rather than beside the filters. Not before sizes are known.
            if let repo, repo.totalBytes > 0 { BulkWorktreeActions(worktrees: repo.worktrees, large: true) }
            Button("Open in Terminal") { Self.openTerminal(repoPath) }.buttonStyle(.quietLarge)
        }
    }

    /// "53 worktrees · 31 GB on disk · 18 GB dependencies · default branch main"
    private func subtitle(_ repo: RepoGroup?) -> String {
        guard let repo else { return "" }
        var parts = ["\(repo.worktrees.count) worktree\(repo.worktrees.count == 1 ? "" : "s")"]
        if repo.totalBytes > 0 { parts.append("\(Fmt.bytes(repo.totalBytes)) on disk") }
        if repo.slimBytes > 0 { parts.append("\(Fmt.bytes(repo.slimBytes)) dependencies") }
        // Only the remote's name comes off: a branch such as release/v2 keeps its slash.
        if let main = repo.worktrees.compactMap(\.defaultBranch).first {
            parts.append("default branch \(main.trimmingPrefix("origin/"))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Filter and sort

    private func toolbar(_ repo: RepoGroup) -> some View {
        let sortPicker = ClayPicker(title: "Sort worktrees", selection: $sort,
                                    options: Sort.allCases.map { ($0, "Sort: " + $0.rawValue) })
            .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { filterChips(repo).fixedSize(); Spacer(minLength: 0); sortPicker }
            VStack(alignment: .leading, spacing: 10) { filterChips(repo); sortPicker }
        }
    }

    private func filterChips(_ repo: RepoGroup) -> some View {
        let counts = Dictionary(WorktreeFilter.allCases.map { f in (f, repo.worktrees.filter { f.matches($0.status) }.count) },
                                uniquingKeysWith: { a, _ in a })
        return ChipTabs(selection: Binding(get: { activeFilter(repo) }, set: { model.worktreeFilter = $0 }),
                        options: WorktreeFilter.allCases.compactMap { f in
                            let n = counts[f] ?? 0
                            return f == .all || n > 0 ? (f, "\(f.title) \(n)") : nil
                        })
            .monospacedDigit()
    }

    /// The shared filter, or All when nothing in this repo matches it.
    private func activeFilter(_ repo: RepoGroup) -> WorktreeFilter {
        let f = model.worktreeFilter
        return f == .all || repo.worktrees.contains { f.matches($0.status) } ? f : .all
    }

    private func sorted(_ ws: [Worktree]) -> [Worktree] {
        switch sort {
        case .size: return ws.sorted { ($0.sizeBytes ?? -1) > ($1.sizeBytes ?? -1) }
        case .used: return ws.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
        case .name: return ws.sorted { ($0.branch ?? $0.head).localizedStandardCompare($1.branch ?? $1.head) == .orderedAscending }
        }
    }

    // MARK: - Rows

    private func list(_ repo: RepoGroup) -> some View {
        let f = activeFilter(repo)
        let list = sorted(repo.worktrees.filter { f.matches($0.status) })
        return RowCard(items: list) { WorktreeCard(worktree: $0) }
            .animation(.easeOut(duration: 0.2), value: list.map(\.id))
    }

    static func openTerminal(_ path: String) {
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }
}

/// A worktree's row on the repository card: branch and status, what it's made of, size and the one safe action.
struct WorktreeCard: View {
    let worktree: Worktree
    @Environment(AppModel.self) private var model

    var body: some View {
        let w = worktree
        ResourceRow(symbol: "arrow.triangle.branch", title: w.branch ?? "Detached at \(w.head.prefix(7))",
                    subtitle: detail(w), value: w.sizeBytes.map(Fmt.bytes) ?? "Measuring…",
                    monoTitle: w.branch == nil, tag: AnyView(status(w))) {
            primaryAction(w)
            more(w)
        }
        .help(w.path)
        .contextMenu { menu(w) }
    }

    private func more(_ w: Worktree) -> some View {
        Menu {
            menu(w)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondary)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More actions for \(w.branch ?? "this worktree")")
    }

    @ViewBuilder private func status(_ w: Worktree) -> some View {
        switch w.status {
        case .merged: Badge(text: "Merged", style: .success, symbol: "checkmark")
        case .pushedNotMerged: Badge(text: "Pushed · not merged", symbol: "arrow.up")
        case .unpushed(let n): Badge(text: "\(n) unpushed commit\(n == 1 ? "" : "s")", style: .warning)
        case .uncommitted(let n): Badge(text: "\(n) uncommitted file\(n == 1 ? "" : "s")", style: .warning)
        case .inUse: Badge(text: "In use", style: .active)
        case .unknown: Badge(text: "Checking…")
        }
    }

    /// "Claude app · 900 MB dependencies · 300 MB code & other · Used today · 1 .env file"
    private func detail(_ w: Worktree) -> String {
        var parts: [String] = []
        if let agent = w.agent { parts.append(w.appMadeBy?.rawValue ?? agent.rawValue) }
        if let total = w.sizeBytes, total > 0 {
            let deps = min(w.slimBytes ?? 0, total)
            parts.append(deps > 0 ? "\(Fmt.bytes(deps)) dependencies · \(Fmt.bytes(total - deps)) code & other"
                                  : "No dependencies to slim")
        }
        if let used = w.lastUsed { parts.append("Used " + (Calendar.current.isDateInToday(used) ? "today" : Fmt.ago(used))) }
        if !w.envFiles.isEmpty { parts.append("\(w.envFiles.count) .env file\(w.envFiles.count == 1 ? "" : "s")") }
        if w.appMadeBy == .claude && w.status != .merged && w.status != .inUse { parts.append("slim until merged") }
        return parts.joined(separator: " · ")
    }

    private func canSlim(_ w: Worktree) -> Bool { w.status != .inUse && (w.slimBytes ?? 0) > 0 }

    /// Mirrors what Actions.pushAndRecycle accepts, so the button never leads to a guaranteed refusal.
    private func canPush(_ w: Worktree) -> Bool {
        guard case .unpushed = w.status, w.appMadeBy != .claude, let b = w.branch else { return false }
        let defaultName = w.defaultBranch?.split(separator: "/").last.map(String.init)
        return b != defaultName && !["main", "master"].contains(b)
    }

    /// One action per row: removal when it's safe, push first when it isn't pushed, otherwise slim.
    @ViewBuilder private func primaryAction(_ w: Worktree) -> some View {
        let name: String = w.branch ?? "this worktree"
        if w.status == .inUse {
            Label("Something is running here", systemImage: "lock").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                .fixedSize()
        } else if Actions.canRecycle(w) == nil {
            Button { model.reviewRecycle(w) } label: { Label("Move to Recycle Bin", systemImage: "archivebox") }
                .buttonStyle(.action)
                .accessibilityLabel("Move \(name) to the recycle bin…")
        } else if canPush(w) {
            Button("Push & Remove…") { model.reviewPushRemove(w) }.buttonStyle(.quiet)
                .accessibilityLabel("Push and remove \(name)…")
        } else if canSlim(w) {
            Button { model.reviewSlim(w) } label: { Label("Slim · \(Fmt.bytes(w.slimBytes ?? 0))", systemImage: "scissors") }
                .buttonStyle(.action)
                .accessibilityLabel("Slim \(name), \(Fmt.bytes(w.slimBytes ?? 0))…")
        } else {
            Text("Nothing to clean").font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize()
        }
    }

    @ViewBuilder private func menu(_ w: Worktree) -> some View {
        if canSlim(w) { Button("Slim Worktree…") { model.reviewSlim(w) } }
        if Actions.canRecycle(w) == nil { Button("Move to Recycle Bin…") { model.reviewRecycle(w) } }
        if canPush(w) { Button("Push & Remove…") { model.reviewPushRemove(w) } }
        Divider()
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: w.path)]) }
        Button("Open in Terminal") { WorktreeDetailPage.openTerminal(w.path) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(w.path, forType: .string)
        }
    }
}

/// Bulk actions for a set of worktrees: one preview each, every item re-checked when it runs.
struct BulkWorktreeActions: View {
    let worktrees: [Worktree]
    /// The set is every worktree there is, so slimming it is "Slim All".
    var allTitle = false
    var large = false

    var body: some View {
        HStack(spacing: 8) {
            RecycleAllButton(worktrees: worktrees, large: large)
            SlimAllButton(worktrees: worktrees, allTitle: allTitle, large: large)
        }
        .fixedSize()
    }
}

/// Moves every worktree that can go to the recycle bin; absent when none can.
struct RecycleAllButton: View {
    let worktrees: [Worktree]
    var large = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let recycle = worktrees.filter { Actions.canRecycle($0) == nil }
        // Pushed-but-unmerged worktrees are eligible too; only say "merged" when it's true.
        let merged = recycle.allSatisfy { $0.status == .merged }
        let title: String = merged ? "Recycle \(recycle.count) Merged" : "Recycle \(recycle.count)"
        if !recycle.isEmpty {
            Button { model.reviewBulkRecycle(worktrees) } label: { Label(title, systemImage: "archivebox") }
                .buttonStyle(ActionButtonStyle(large: large))
                .monospacedDigit()
                .accessibilityLabel(title + " worktree\(recycle.count == 1 ? "" : "s")…")
        }
    }
}

/// Slims every worktree that has something to slim; absent when none has.
struct SlimAllButton: View {
    let worktrees: [Worktree]
    var allTitle = false
    var large = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let slim = worktrees.filter { $0.status != .inUse && ($0.slimBytes ?? 0) > 0 }
        let bytes = Fmt.bytes(slim.reduce(Int64(0)) { $0 + ($1.slimBytes ?? 0) })
        let title: String = "Slim " + (allTitle ? "All" : "\(slim.count)") + " · " + bytes
        if !slim.isEmpty {
            Button { model.reviewBulkSlim(worktrees) } label: { Label(title, systemImage: "scissors") }
                .buttonStyle(ActionButtonStyle(large: large))
                .monospacedDigit()
                .accessibilityLabel("Slim \(slim.count) worktree\(slim.count == 1 ? "" : "s"), \(bytes)…")
        }
    }
}
