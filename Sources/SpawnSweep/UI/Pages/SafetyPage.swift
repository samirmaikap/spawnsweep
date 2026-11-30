import SwiftUI

/// Public tunnels, environment-file locations (never contents), and what's protected.
struct SafetyPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageScroll {
            PageHeader(title: "Safety", subtitle: "Things that expose your work, and the things you've told SpawnSweep to keep.")
            tunnelsSection
            secretsSection
            protectedSection
            Footnote(text: "Only file locations and counts appear here. Secret values are never shown.", symbol: "checkmark.shield")
        }
    }

    // MARK: - Tunnels

    private var tunnelsSection: some View {
        let tunnels = model.workspace.tunnels
        let n = tunnels.count
        return Panel(title: "Open to the internet", subtitle: n == 0 ? "" : "\(n) public tunnel\(n == 1 ? "" : "s")") {
            if tunnels.isEmpty {
                EmptyState(symbol: "antenna.radiowaves.left.and.right", title: "No public tunnels.",
                           message: "Nothing on this Mac is shared through ngrok, cloudflared or a similar tool right now.")
            } else {
                RowCard(items: tunnels) { tunnelRow($0) }
            }
        }
    }

    private func tunnelRow(_ t: Tunnel) -> some View {
        let port: String = t.targetPort.map { "localhost:" + String($0) } ?? "A local port"
        return ResourceRow(symbol: "exclamationmark.shield.fill", title: port + " via " + t.tool,
                           subtitle: context(t) + " · anyone with the link can reach it", tone: .rose) {
            Button { model.reviewStop(t.resource) } label: { Label("Stop Tunnel", systemImage: "stop.fill") }
                .buttonStyle(.danger)
                .accessibilityLabel("Stop the \(t.tool) tunnel")
        }
    }

    // MARK: - Environment copies

    private struct ProjectCopies: Identifiable {
        var id: Int
        let repo: String
        let files: [String]
        let worktrees: Int
    }

    private var secretsSection: some View {
        let env = model.disk.envCopies
        let copies = env.reduce(0) { $0 + $1.files.count }
        let worktrees = env.reduce(0) { $0 + $1.worktrees }
        let rows = env.enumerated().map { ProjectCopies(id: $0.offset, repo: $0.element.repo, files: $0.element.files, worktrees: $0.element.worktrees) }
        let across: String = "\(copies) cop\(copies == 1 ? "y" : "ies") across \(worktrees) worktree\(worktrees == 1 ? "" : "s") "
            + "in \(env.count) project\(env.count == 1 ? "" : "s"). Each stays on disk until its worktree goes."
        return Panel(title: "Copied secrets", subtitle: env.isEmpty ? "" : across, trailing: {
            if !env.isEmpty {
                Button("Review All Copies") { showFiles(env.flatMap(\.files), worktrees: worktrees, project: nil) }.buttonStyle(.quiet)
            }
        }) {
            if env.isEmpty {
                if model.disk.scannedAt == nil {
                    EmptyState(symbol: "magnifyingglass", title: "Looking through worktrees…",
                               message: "Environment-file copies appear here when the storage scan finishes.")
                } else {
                    EmptyState(symbol: "lock.doc", title: "No environment copies.",
                               message: "No worktree in your development folders has its own .env file.")
                }
            } else {
                RowCard(items: rows) { copiesRow($0) }
            }
        }
    }

    private func copiesRow(_ g: ProjectCopies) -> some View {
        let names: String = Set(g.files.map { ($0 as NSString).lastPathComponent }).sorted().joined(separator: ", ")
        let n = g.files.count
        return ResourceRow(symbol: "key", title: g.repo,
                           subtitle: "\(names) in \(g.worktrees) worktree\(g.worktrees == 1 ? "" : "s")",
                           value: "\(n) cop\(n == 1 ? "y" : "ies")") {
            Button("Review Copies") { showFiles(g.files, worktrees: g.worktrees, project: g.repo) }
                .buttonStyle(.quiet)
                .accessibilityLabel("Review \(g.repo) environment copies")
        }
    }

    // MARK: - Protected

    private enum Kept: Identifiable {
        case folder(String), port(Int)
        var id: String {
            switch self {
            case .folder(let f): return "folder:" + f
            case .port(let p): return "port:\(p)"
            }
        }
    }

    private var protectedSection: some View {
        let kept: [Kept] = model.prefs.pinnedFolders.map(Kept.folder) + model.prefs.protectedPorts.sorted().map(Kept.port)
        return Panel(title: "Protected",
                     subtitle: "Pinned sessions stay out of sweeps and Autopilot cleanup. Protected ports are kept when a Claude Code session ends.",
                     trailing: {
            if !kept.isEmpty {
                Button("Manage") { manage() }.buttonStyle(.quiet).accessibilityLabel("Manage protected resources")
            }
        }) {
            if kept.isEmpty {
                EmptyState(symbol: "pin", title: "Nothing is protected.",
                           message: "Pin a session from its detail view, or right-click a row on Home to protect its port.")
            } else {
                RowCard(items: kept) { keptRow($0) }
            }
        }
    }

    @ViewBuilder private func keptRow(_ item: Kept) -> some View {
        let tag = AnyView(TierTag(kind: .keep))
        switch item {
        case .folder(let f):
            ResourceRow(symbol: "pin.fill", title: folderTitle(f),
                        subtitle: "Pinned session · " + (f as NSString).abbreviatingWithTildeInPath, tag: tag)
        case .port(let p):
            ResourceRow(symbol: "lock.fill", title: "localhost:" + String(p), subtitle: portContext(p), tag: tag)
        }
    }

    // MARK: - Row text

    private func context(_ t: Tunnel) -> String {
        guard let s = model.workspace.session(for: t.resource) else {
            return "Not linked to an agent session" + (t.resource.startedAt.map { " · running \(Fmt.duration(Date().timeIntervalSince($0)))" } ?? "")
        }
        switch s.state {
        case .active: return "\(s.project) · session active"
        case .idle(let since): return "\(s.project) · session idle \(Fmt.duration(Date().timeIntervalSince(since)))"
        case .ended(let since): return "\(s.project) · session ended" + (since.map { " \(Fmt.ago($0))" } ?? "")
        }
    }

    private func folderTitle(_ folder: String) -> String {
        if let s = model.workspace.sessions.first(where: { $0.folder.hasPrefix(folder) }) {
            return s.project + (s.branch.map { " / \($0)" } ?? "")
        }
        return (folder as NSString).lastPathComponent
    }

    private func portContext(_ port: Int) -> String {
        guard let r = model.workspace.portResources.first(where: { $0.ports.contains(port) }) else {
            return "Protected port · nothing is listening right now"
        }
        return "Protected port · \(r.title)" + (model.workspace.session(for: r).map { " · \($0.project)" } ?? "")
    }

    // MARK: - Dialogs

    /// Lists file paths only. Contents are never read; the date comes from file attributes.
    private func showFiles(_ files: [String], worktrees: Int, project: String?) {
        let n = files.count
        let counts = "\(n) cop\(n == 1 ? "y" : "ies") across \(worktrees) worktree\(worktrees == 1 ? "" : "s")"
        model.present(DialogSpec(icon: "lock.doc", title: "Environment copies, in view.",
                                 subtitle: (project.map { "\($0) · " } ?? "") + counts + ". Values stay private.",
                                 notes: ["Environment files stay in place when a worktree is slimmed, and are saved with it when it moves to the recycle bin."],
                                 confirmTitle: "Done",
                                 custom: AnyView(EnvFileList(paths: files.sorted()))))
    }

    private func manage() {
        let model = model
        let draft = ProtectDraft(folders: Set(model.prefs.pinnedFolders), ports: Set(model.prefs.protectedPorts))
        var spec = DialogSpec(icon: "pin", title: "Always keep these running.",
                              subtitle: "Pinned sessions stay out of sweeps and Autopilot cleanup. Protected ports are kept when a Claude Code session ends.",
                              confirmTitle: "Save protected list",
                              custom: AnyView(ProtectList(draft: draft, folders: model.prefs.pinnedFolders,
                                                          ports: model.prefs.protectedPorts.sorted(), title: folderTitle)))
        spec.action = DialogSpec.followUp {
            var p = model.prefs
            p.pinnedFolders.removeAll { !draft.folders.contains($0) }
            p.protectedPorts.removeAll { !draft.ports.contains($0) }
            model.prefs = p
            model.refresh()
            model.dismissDialog()
        }
        model.present(spec)
    }
}

// MARK: - Dialog bodies

private struct EnvFileList: View {
    let paths: [String]

    var body: some View {
        if paths.count > 4 {
            ScrollView { list }.frame(height: 280)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(paths.enumerated()), id: \.offset) { i, p in
                if i > 0 { Rectangle().fill(Theme.border).frame(height: 1) }
                HStack(spacing: 12) {
                    IconTile(symbol: "lock.doc", size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text((p as NSString).lastPathComponent).font(.mono(13)).foregroundStyle(Theme.text)
                        Text(((p as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                            .font(.mono(11)).foregroundStyle(Theme.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 12)
                    if let d = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date {
                        Text(Fmt.ago(d)).font(.meta).foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.vertical, 10)
                .textSelection(.enabled)
            }
        }
    }
}

@MainActor @Observable
private final class ProtectDraft {
    var folders: Set<String>
    var ports: Set<Int>
    init(folders: Set<String>, ports: Set<Int>) { self.folders = folders; self.ports = ports }
}

private struct ProtectList: View {
    @Bindable var draft: ProtectDraft
    let folders: [String]
    let ports: [Int]
    let title: (String) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(folders, id: \.self) { f in
                check(title(f), "Session", on: draft.folders.contains(f)) {
                    if draft.folders.contains(f) { draft.folders.remove(f) } else { draft.folders.insert(f) }
                }
            }
            ForEach(ports, id: \.self) { p in
                check("localhost:\(p)", "Port", on: draft.ports.contains(p)) {
                    if draft.ports.contains(p) { draft.ports.remove(p) } else { draft.ports.insert(p) }
                }
            }
            Text("Pin more from a session's detail view, or right-click a row on Home to protect a port.")
                .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                .padding(.top, 16)
        }
    }

    private func check(_ label: String, _ detail: String, on: Bool, toggle: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.square.fill" : "square")
                        .font(.system(size: 18)).foregroundStyle(on ? Theme.accentText : Theme.secondary)
                    Text(label).font(.system(size: 14)).foregroundStyle(Theme.text)
                    Spacer()
                    Text(detail).font(.meta).foregroundStyle(Theme.secondary)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(on ? "Kept" : "Not kept")
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}
