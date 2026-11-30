import SwiftUI
import AppKit

/// One session: what it started, where its code lives, and how to put it away.
struct SessionDetailPage: View {
    @Environment(AppModel.self) private var model
    let folder: String
    @State private var uncommitted = 0
    @State private var prMessage: String?

    private static let hasGH = Shell.which("gh") != nil

    var body: some View {
        PageScroll(spacing: 22, insets: .home) {
            if let s = model.session(folder) {
                content(s)
            } else {
                back
                EmptyState(symbol: "moon", title: "This session is put away.", message: "Nothing it started is running anymore.")
            }
        }
        .task(id: folder) {
            let folder = folder
            uncommitted = await Task.detached {
                let r = Shell.run("git", ["-C", folder, "status", "--porcelain"], timeout: 10)
                return r.ok ? r.out.split(separator: "\n").count : 0
            }.value
        }
    }

    private var back: some View { BackLink(title: "Home") { model.go(.home) } }

    @ViewBuilder private func content(_ s: Session) -> some View {
        let kept = s.pinned || s.state.isActive
        header(s)
        stats(s)
        running(s, kept: kept)
        source(s, kept: kept)
    }

    private func header(_ s: Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                back
                Spacer(minLength: 12)
                jumpButtons(s)
            }
            Text(s.project).heading(30)
            Text(Self.summary(s)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.secondary)
                .textSelection(.enabled)
            if let prMessage {
                Text(prMessage).font(.meta).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func jumpButtons(_ s: Session) -> some View {
        HStack(spacing: 8) {
            Button { Self.openInEditor(s.folder, agent: s.agent) } label: {
                Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            Button { _ = Self.open(s.folder, with: "com.apple.Terminal") } label: { Label("Terminal", systemImage: "terminal") }
            Button { NSWorkspace.shared.open(URL(fileURLWithPath: s.folder)) } label: { Label("Finder", systemImage: "folder") }
            if s.isWorktree, Self.hasGH {
                Button { openPullRequest(s.folder) } label: { Label("Pull Request", systemImage: "arrow.triangle.pull") }
            }
        }
        .buttonStyle(.quiet)
        .fixedSize()
    }

    /// "Claude Code · active, working now · branch main · ~/Sites/app"
    private static func summary(_ s: Session) -> String {
        let state: String
        switch s.state {
        case _ where s.pinned: state = "pinned, always kept"
        case .active: state = "active, working now"
        case .idle(let since): state = "idle for " + Fmt.duration(Date().timeIntervalSince(since))
        case .ended(let since): state = "session ended" + (since.map { " " + Fmt.ago($0) } ?? "")
        }
        var parts: [String] = [s.agent.rawValue, state]
        if let branch = s.branch { parts.append("branch " + branch) }
        parts.append((s.folder as NSString).abbreviatingWithTildeInPath)
        return parts.joined(separator: " · ")
    }

    private func stats(_ s: Session) -> some View {
        let ports: [String] = Set(s.resources.flatMap(\.ports)).sorted().map { ":" + String($0) }
        return HStack(spacing: 16) {
            stat("Memory", Fmt.bytes(s.memoryBytes))
            stat("Ports", ports.isEmpty ? "None" : HomeRow.capped(ports).joined(separator: " "),
                 narrow: ports.isEmpty ? nil : HomeRow.capped(ports, 1).joined(separator: " "))
            if let start = s.resources.compactMap(\.startedAt).min() {
                stat("Running for", Fmt.duration(Date().timeIntervalSince(start)))
            }
            if let size = worktree(for: s)?.sizeBytes { stat("Folder", Fmt.bytes(size)) }
        }
    }

    /// `narrow` stands in where `value` doesn't fit the tile, so the end of a list is never cut off.
    private func stat(_ label: String, _ value: String, narrow: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            ViewThatFits(in: .horizontal) {
                Text(value)
                Text(narrow ?? value)
            }
            .font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clay(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private func running(_ s: Session, kept: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "What it's running", subtitle: Self.runningNote(s)) {
                Button(s.pinned ? "Unpin Session" : "Pin Session") { model.togglePin(s.folder) }.buttonStyle(.quiet)
                if !kept && !s.resources.isEmpty {
                    Button("Review Close Session") { model.reviewClose(s) }.buttonStyle(.primary)
                }
            }
            if s.resources.isEmpty {
                EmptyState(symbol: "checkmark", title: "Nothing running.", message: "This session has no servers, stacks, or devices left.")
            } else {
                RowCard(items: s.resources) { resourceRow($0, kept: kept) }
            }
        }
    }

    private static func runningNote(_ s: Session) -> String {
        if s.pinned { return "This session is pinned. Sweeps and Autopilot will leave it running." }
        switch s.state {
        case .active: return "This agent is actively working, so sweeps leave these running. Right-click one to stop it. It asks first."
        case .idle: return "This session is still open, so Stop All Idle leaves it running. Stopping any of these asks first."
        case .ended: return "Stopping any of these asks first."
        }
    }

    private func resourceRow(_ r: Resource, kept: Bool) -> some View {
        let tip: String = r.command ?? r.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? r.title
        return LineRow(symbol: r.kind.symbol, title: r.title,
                detail: r.link == .weak ? r.detail + " · linked by name or timing" : r.detail, note: r.restartNote,
                chips: HomeRow.capped(r.ports.map { ":" + String($0) }), value: Fmt.bytes(r.memoryBytes))
            .accessibilityElement(children: .combine)
            .overlay(alignment: .trailing) { resourceAction(r, kept: kept) }
            .contextMenu { Button("Stop…") { model.reviewStop(r) } }   // works for kept sessions too; the preview says why it may not
            .help(tip)
    }

    @ViewBuilder private func resourceAction(_ r: Resource, kept: Bool) -> some View {
        if kept || r.ports.contains(where: model.isProtected(port:)) {
            Badge(text: "Protected", symbol: "lock.fill")
        } else {
            let device = r.kind == .simulator || r.kind == .emulator
            Button { model.reviewStop(r) } label: { Label(Self.stopLabel(r), systemImage: device ? "power" : "stop.fill") }
                .buttonStyle(.action)
                .accessibilityLabel(Self.stopLabel(r) + ", " + r.title)
        }
    }

    private func source(_ s: Session, kept: Bool) -> some View {
        let tree = worktree(for: s)
        var detail: String = (s.folder as NSString).abbreviatingWithTildeInPath
        if uncommitted > 0 {
            detail += " · \(uncommitted) file\(uncommitted == 1 ? "" : "s") changed, not committed. Closing the session leaves changes in place."
        }
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: s.isWorktree ? "Its worktree" : "Its folder")
            LineRow(symbol: s.isWorktree ? "arrow.triangle.branch" : "folder",
                    title: s.branch ?? (s.folder as NSString).lastPathComponent, detail: detail,
                    detailLines: nil,   // the sentence about uncommitted changes is never cut off
                    value: tree?.sizeBytes.map(Fmt.bytes) ?? "")
                .textSelection(.enabled)
                .overlay(alignment: .trailing) {
                    if !kept, let tree, tree.slimBytes != 0 {
                        Button("Slim Worktree") { model.reviewSlim(tree) }.buttonStyle(.quiet)
                    }
                }
                .rowCard()
        }
    }

    private func worktree(for s: Session) -> Worktree? {
        let path = (s.folder as NSString).standardizingPath
        return model.disk.worktrees.first { ($0.path as NSString).standardizingPath == path }
    }

    private func openPullRequest(_ folder: String) {
        prMessage = nil
        Task {
            let r = await Task.detached { Shell.run("gh", ["pr", "view", "--web"], cwd: folder, timeout: 20) }.value
            if !r.ok {
                let why = r.err.split(separator: "\n").first.map(String.init) ?? ""
                prMessage = why.isEmpty ? "No pull request found for this branch." : "Couldn’t open a pull request: " + why
            }
        }
    }

    static func stopLabel(_ r: Resource) -> String {
        switch r.kind {
        case .server where !r.ports.isEmpty: return "Free Port"
        case .stack: return "Stop Stack"
        case .simulator, .emulator: return "Shut Down"
        default: return "Stop"
        }
    }

    @discardableResult
    private static func open(_ folder: String, with bundleID: String) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// The session's own editor when it is one and its app is in an Applications folder. Otherwise VS Code (Cursor
    /// first for Cursor sessions), falling back to Finder.
    private static func openInEditor(_ folder: String, agent: Agent) {
        if agent.tool.editorSupportFolder != nil, let app = Integrations.appPath(agent.tool) {
            NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: URL(fileURLWithPath: app),
                                    configuration: NSWorkspace.OpenConfiguration())
            return
        }
        let cursor = "com.todesktop.230313mxl4ozz", vscode = "com.microsoft.VSCode"
        let ids = agent == .cursor ? [cursor, vscode] : [vscode, cursor]
        if !ids.contains(where: { open(folder, with: $0) }) { NSWorkspace.shared.open(URL(fileURLWithPath: folder)) }
    }
}
