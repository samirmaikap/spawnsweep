import SwiftUI
import AppKit

enum Page: String, CaseIterable, Identifiable {
    case home, mac, junk, largeFiles, spaceLens, storage, recycle, autopilot, connections, safety, activity, settings, welcome, pro
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .mac: return "This Mac"
        case .junk: return "Junk"
        case .largeFiles: return "Large & old files"
        case .spaceLens: return "Space Lens"
        case .storage: return "Storage"
        case .recycle: return "Recycle bin"
        case .autopilot: return "Autopilot"
        case .connections: return "Connections"
        case .safety: return "Safety"
        case .activity: return "Activity"
        case .settings: return "Settings"
        case .welcome: return "Welcome & setup"
        case .pro: return "SpawnSweep Pro"
        }
    }

    /// Junk, Large & old files and Space Lens open from This Mac, so the sidebar keeps This Mac selected there.
    var sidebarPage: Page {
        switch self {
        case .junk, .largeFiles, .spaceLens: return .mac
        default: return self
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .mac: return "laptopcomputer"
        case .junk: return "bubbles.and.sparkles"
        case .largeFiles: return "doc.text.magnifyingglass"
        case .spaceLens: return "circle.hexagongrid"
        case .storage: return "internaldrive"
        case .recycle: return "archivebox"
        case .autopilot: return "sparkles"
        case .connections: return "powerplug"
        case .safety: return "checkmark.shield"
        case .activity: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        case .welcome: return "moon"
        case .pro: return "crown.fill"
        }
    }

    /// Every page the sidebar lists, top to bottom.
    static let sidebar: [Page] = sections.flatMap(\.1) + [.settings]
}

/// One checkable line in a preview dialog.
struct DialogItem: Identifiable, Hashable {
    let id: String
    var label: String
    var detail: String = ""
    var checked = true
    var required = false
    /// A caution shown under the label, like "Part of decize-webapp, with changes that aren't committed."
    var warning: String?
}

/// A resource-changing action, shown as a preview first. Phases: preview → running → result.
struct DialogSpec: Identifiable {
    enum Phase { case preview, running, done(summary: String, failures: [String]) }

    let id = UUID()
    var icon = "moon"
    var title: String
    var subtitle: String
    var items: [DialogItem] = []
    var notes: [String] = []
    var warning: String?
    var confirmTitle: String
    /// Title for the Activity log ("Freed :3000 · decize-webapp"). Falls back to the dialog title.
    var activityTitle: String?
    var destructive = false
    var phase: Phase = .preview
    /// Receives the ids of the checked items. Runs off the main thread.
    var action: (@Sendable (Set<String>) -> Actions.Outcome)?
    /// Shown while the action runs.
    var runningNote = "Checking each item again before it changes."
    /// Custom body for dialogs that aren't a checklist (setup steps, lists, forms).
    var custom: AnyView?
}

@MainActor
@Observable
final class AppModel {
    /// DEBUG builds only: `SPAWNSWEEP_PAGE=storage` picks the first page shown, for screenshots.
    nonisolated static var debugPage: Page? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["SPAWNSWEEP_PAGE"].flatMap(Page.init(rawValue:))
        #else
        return nil
        #endif
    }

    var page: Page = AppModel.debugPage ?? .home
    var sessionDetail: String?          // session folder
    var repoDetail: String?             // repo path
    var worktreeFilter: WorktreeFilter = .all
    var workspace = Workspace()
    var disk = DiskSnapshot()
    var bin: [BinEntry] = []
    var activity: [ActivityEntry] = []
    var state = Store.loadState()
    var dialog: DialogSpec?
    var paletteOpen = false
    var scanning = false
    var diskScanning = false
    /// Fresh measurements in the running disk scan, for "Measured 34 of 81".
    var diskMeasured = 0
    var diskTotal = 0
    /// When the numbers on screen were last fully measured.
    var diskUpdatedAt: Date?
    private var lastCompleteDisk: DiskSnapshot?

    private var timer: Timer?
    private var rescanQueued = false
    /// Stopped resources hidden until a scan that started after the stop confirms they're gone.
    private var hiddenSince: [String: Date] = [:]
    /// Ports stopped from SpawnSweep, to explain when an agent starts them again.
    private var stoppedPorts: [Int: Date] = [:]
    private var tick = 0
    var notified = Set<String>()
    /// Whole-Mac figures: disk, memory, junk, and large or old files.
    let system = SystemMonitor()
    let junk = JunkStore()
    let largeFiles = LargeFileStore()
    let lens = LensStore()
    /// SpawnSweep Pro (Dodo Payments license, kept in the Keychain).
    let license = LicenseStore()
    var autopilotBusy = false
    /// When each session was first seen ended. Rules count "after the session ends" from here, not from the
    /// folder's last change, so quitting an agent after a quiet hour doesn't stop its leftovers right away.
    var endedSeen: [String: Date] = [:]
    /// What's already been seen, for start notifications.
    var sessionArrivals = Arrivals()
    var deviceArrivals = Arrivals()
    var worktreeArrivals = Arrivals()

    var prefs: Prefs {
        get { state.prefs }
        set { state.prefs = newValue; Store.saveState(state) }
    }

    // MARK: - Derived numbers used across pages

    var attentionSessions: [Session] { workspace.sessions.filter(\.needsAttention) }
    /// What nothing seems to be using right now: Home's Idle section, and what a sweep previews.
    var idleSet: IdleSet { HomeSections.idleSet(workspace, finished: finishedSessions, idleSims: idleSimulators) }
    /// Home's two lists as the latest scan has them. Home and the menu bar popover both read these, so they agree.
    var homeSections: (scanned: Bool, running: [HomeRow], idle: [HomeRow]) {
        HomeSections.split(workspace, finished: finishedSessions, idleSims: idleSimulators)
    }
    /// What a sweep stops with the rows it ticks by default.
    var sweepResources: [Resource] { idleSet.resources }
    var reclaimableDisk: Int64 { disk.slimBytes + disk.buildBytes }
    var protectedCount: Int { workspace.sessions.filter { $0.pinned || $0.state.isActive }.count }

    func session(_ folder: String) -> Session? { workspace.sessions.first { $0.folder == folder } }
    func isProtected(port: Int) -> Bool { prefs.protectedPorts.contains(port) }

    // MARK: - Lifecycle

    func start() {
        guard timer == nil else { return }
        if Edition.hasPro {   // the free edition never touches the license
            license.load()
            license.recheckIfDue()
        }
        Actions.purgeBin(retentionDays: prefs.retentionDays)
        if let cached = Store.loadDisk() {
            disk = cached
            lastCompleteDisk = cached
            diskUpdatedAt = cached.scannedAt
        }
        reloadFiles()
        system.refresh()   // the storage bar has numbers at launch, not only from the first tick
        refresh(withStats: true)
        refreshDisk()
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.tick += 1
                self.system.refresh()
                if Edition.hasPro { self.license.recheckIfDue() }   // only reaches the network once a week
                self.refresh(withStats: self.tick % 8 == 0)
                if self.tick % 225 == 0 { self.refreshDisk() }   // every 30 minutes
            }
        }
        Notifier.shared.setUp(model: self)
    }

    func reloadFiles() {
        bin = Store.loadBin()
        activity = Store.loadActivity()
    }

    func refresh(withStats: Bool = false) {
        guard !scanning else { rescanQueued = true; return }
        scanning = true
        let startedAt = Date()
        let prefs = prefs, marks = state.marks
        let knownRepos = Set(disk.repos.map(\.path))   // includes repos the disk scan found through agent worktree folders
        Task.detached {
            let result = Scanner.scan(prefs: prefs, marks: marks, withStats: withStats)
            let worktrees = prefs.notifyNewWorktrees ? DiskScanner.linkedWorktrees(repos: DiskScanner.findRepos(prefs).union(knownRepos)) : []
            await MainActor.run {
                self.workspace = self.annotate(result.workspace, scanStartedAt: startedAt)
                self.state.marks = result.marks
                Store.saveState(self.state)
                self.scanning = false
                self.reloadFiles()
                self.runAutopilot()
                self.checkBudgetsAndAlerts()
                self.noticeStarts(worktrees: worktrees)
                if self.rescanQueued { self.rescanQueued = false; self.refresh() }
            }
        }
    }

    /// Drops resources stopped after this scan began, notes servers something restarted, and applies current pins and
    /// protected ports.
    private func annotate(_ ws: Workspace, scanStartedAt: Date) -> Workspace {
        hiddenSince = hiddenSince.filter { $0.value > scanStartedAt }   // a later scan already confirmed these
        stoppedPorts = stoppedPorts.filter { Date().timeIntervalSince($0.value) < 3600 }
        func fix(_ r: Resource, owner: Session?) -> Resource? {
            if hiddenSince[r.id] != nil { return nil }
            var r = r
            if let start = r.startedAt, let stoppedAt = r.ports.compactMap({ stoppedPorts[$0] }).max(), start > stoppedAt {
                let who = owner.map { $0.agentPids.isEmpty ? "something" : "its \($0.agent.rawValue) session" } ?? "something"
                r.restartNote = "Started again by \(who) \(Fmt.duration(start.timeIntervalSince(stoppedAt))) after you stopped it."
            }
            return r
        }
        var out = ws.applying(prefs)   // a scan that began before a pin or a protected port changed has the old ones
        out.sessions = out.sessions.compactMap { s in
            var s = s
            s.resources = s.resources.compactMap { fix($0, owner: s) }
            return s.resources.isEmpty ? nil : s
        }
        out.unattached = out.unattached.compactMap { fix($0, owner: nil) }
        out.tunnels = ws.tunnels.filter { hiddenSince[$0.resource.id] == nil }
        return out
    }

    /// Removes stopped resources from what's on screen right away.
    func hide(_ ids: [String], ports: [Int]) {
        guard !ids.isEmpty else { return }
        let now = Date()
        for id in ids { hiddenSince[id] = now }
        for p in ports { stoppedPorts[p] = now }
        workspace = annotate(workspace, scanStartedAt: .distantPast)
    }

    func refreshDisk() {
        guard !diskScanning else { return }
        diskScanning = true
        let prefs = prefs
        Task.detached {
            let busy = Actions.busyFolders()
            DiskScanner.scan(prefs: prefs, busyFolders: busy) { snap in
                Task { @MainActor in self.applyDisk(snap) }
            }
            await MainActor.run {
                self.diskScanning = false
                self.system.refreshNow()   // the storage bar is up to date when the scan is
            }
        }
    }

    /// Shows a partial scan on top of the last complete one, so numbers never start from zero.
    private func applyDisk(_ fresh: DiskSnapshot) {
        let all = fresh.worktrees
        diskTotal = all.count
        diskMeasured = all.filter { $0.sizeBytes != nil }.count
        if !fresh.inProgress {
            disk = fresh
            lastCompleteDisk = fresh
            diskUpdatedAt = fresh.scannedAt
            Store.saveDisk(fresh)
            return
        }
        guard let old = lastCompleteDisk else { disk = fresh; return }
        let previous = Dictionary(old.worktrees.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var merged = fresh
        for ri in merged.repos.indices {
            for wi in merged.repos[ri].worktrees.indices {
                guard let p = previous[merged.repos[ri].worktrees[wi].path] else { continue }
                if merged.repos[ri].worktrees[wi].sizeBytes == nil {
                    merged.repos[ri].worktrees[wi].sizeBytes = p.sizeBytes
                    merged.repos[ri].worktrees[wi].slimBytes = p.slimBytes
                }
                if merged.repos[ri].worktrees[wi].status == .unknown { merged.repos[ri].worktrees[wi].status = p.status }
                if merged.repos[ri].worktrees[wi].slimDirs.isEmpty { merged.repos[ri].worktrees[wi].slimDirs = p.slimDirs }
                if merged.repos[ri].worktrees[wi].lastUsed == nil { merged.repos[ri].worktrees[wi].lastUsed = p.lastUsed }
            }
        }
        if merged.derivedData.isEmpty { merged.derivedData = old.derivedData }
        if merged.simulatorDevices.isEmpty { merged.simulatorDevices = old.simulatorDevices }
        if merged.aiApps.isEmpty { merged.aiApps = old.aiApps }
        disk = merged
    }

    // MARK: - Navigation

    func go(_ p: Page) {
        // The free edition has no Junk, Large & old files, Space Lens or Pro page: those links land on This Mac.
        if !Edition.hasPro, [.junk, .largeFiles, .spaceLens, .pro].contains(p) { return go(.mac) }
        page = p
        sessionDetail = nil
        repoDetail = nil
        // Whole-Mac scans are slower and touch protected folders, so they run when someone looks, then every 30 minutes.
        let stale = { (d: Date?) in d.map { Date().timeIntervalSince($0) > 1800 } ?? true }
        if Edition.hasPro, [.mac, .junk, .pro].contains(p), stale(junk.scannedAt), !junk.scanning { junk.scan() }
        if Edition.hasPro, [.mac, .largeFiles, .pro].contains(p), stale(largeFiles.scannedAt), !largeFiles.scanning { largeFiles.scan() }
    }

    func openSession(_ folder: String) { page = .home; sessionDetail = folder }
    func openRepo(_ path: String) { page = .storage; repoDetail = path }

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for w in NSApp.windows where w.identifier?.rawValue.contains("main") == true || w.title == "SpawnSweep" {
            w.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Pins and protection

    func togglePin(_ folder: String) {
        if prefs.pinnedFolders.contains(folder) { prefs.pinnedFolders.removeAll { $0 == folder } }
        else { prefs.pinnedFolders.append(folder) }
        workspace = workspace.applying(prefs)
        refresh()
    }

    func toggleProtected(port: Int) {
        if prefs.protectedPorts.contains(port) { prefs.protectedPorts.removeAll { $0 == port } }
        else { prefs.protectedPorts.append(port) }
        workspace = workspace.applying(prefs)
        refresh()
    }

    // MARK: - Running a dialog

    func present(_ spec: DialogSpec) { dialog = spec }
    func dismissDialog() { dialog = nil }

    func confirmDialog() {
        guard var spec = dialog, let action = spec.action else { dialog = nil; return }
        let chosen = Set(spec.items.filter(\.checked).map(\.id))
        spec.phase = .running
        dialog = spec
        let title = spec.activityTitle ?? spec.title.replacingOccurrences(of: "?", with: "")
        Task.detached {
            let outcome = action(chosen)
            await MainActor.run {
                self.hide(outcome.stoppedIDs, ports: outcome.stoppedPorts)
                if outcome.stopped > 0 || outcome.freedDisk > 0 || outcome.trashedBytes > 0 || outcome.freedMemory > 0 || !outcome.recovery.isEmpty {
                    Store.log(ActivityEntry(kind: .cleanup, title: title,
                                            detail: outcome.summary, recovery: outcome.recovery),
                              historyDays: self.prefs.historyDays)
                }
                if var s = self.dialog, s.id == spec.id {
                    s.phase = .done(summary: outcome.summary, failures: outcome.failures)
                    self.dialog = s
                }
                self.refresh()
                self.system.refreshNow()   // the storage bar shows what the clean freed
                if outcome.freedDisk > 0 { self.refreshDisk() }
            }
        }
    }

    func toggleItem(_ id: String) {
        guard var spec = dialog, let i = spec.items.firstIndex(where: { $0.id == id }), !spec.items[i].required else { return }
        spec.items[i].checked.toggle()
        dialog = spec
    }

    func runRecovery(_ r: Recovery, from entry: ActivityEntry) {
        Task.detached {
            let ok = Actions.recover(r)
            await MainActor.run {
                Store.log(ActivityEntry(kind: .info, title: ok ? "\(r.label) started" : "\(r.label) didn't work",
                                        detail: entry.title), historyDays: self.prefs.historyDays)
                self.reloadFiles()
                self.refresh()
                if case .restoreWorktree = r { self.refreshDisk() }
            }
        }
    }

    // MARK: - Previews for every resource-changing action

    func reviewSweep() { present(Self.sweepDialog(idleSet)) }

    /// The sweep's preview: what Home's Idle section lists, ticked unless a simulator may be in use, plus the weak links
    /// of those sessions, unticked.
    nonisolated static func sweepDialog(_ idle: IdleSet) -> DialogSpec {
        let rs = idle.sessions.flatMap(\.sweepable)
        func count(_ kinds: Set<ResourceKind>) -> [Resource] { rs.filter { kinds.contains($0.kind) } }
        var items: [DialogItem] = []
        let servers = count([.server]), watchers = count([.watcher, .browser]), stacks = count([.stack])
        let sims = count([.simulator, .emulator]), tunnels = count([.tunnel])
        if !servers.isEmpty { items.append(DialogItem(id: "server", label: "Dev servers & process groups", detail: "\(servers.count) server\(servers.count == 1 ? "" : "s")")) }
        if !watchers.isEmpty { items.append(DialogItem(id: "watcher", label: "Watchers and headless browsers", detail: "\(watchers.count) process\(watchers.count == 1 ? "" : "es")")) }
        for s in stacks { items.append(DialogItem(id: s.id, label: s.title, detail: "\(s.containerIDs.count) containers")) }
        for d in sims { items.append(DialogItem(id: d.id, label: d.title, detail: "1 device")) }
        for sim in idle.simulators {   // one that may be in use is offered unticked, saying why
            items.append(DialogItem(id: sim.resource.id, label: sim.resource.title, detail: sim.hold ?? "1 device", checked: sim.hold == nil))
        }
        if !tunnels.isEmpty { items.append(DialogItem(id: "tunnel", label: "Public tunnels", detail: "\(tunnels.count)")) }
        for w in idle.weak { items.append(DialogItem(id: w.id, label: w.title, detail: "linked by name or timing", checked: false)) }
        // The words count only what is ticked.
        let n = idle.sessions.count, m = idle.simulators.filter { $0.hold == nil }.count
        let held = idle.simulators.count - m
        var parts: [String] = []
        if n > 0 { parts.append("\(n) session\(n == 1 ? "" : "s")") }
        if m > 0 { parts.append("\(m) idle simulator\(m == 1 ? "" : "s")") }
        let what: String = parts.joined(separator: " and ")
        let simulatorsOnly = n == 0
        let title: String = simulatorsOnly ? "Shut down \(what)?" : "Put away \(what)?"
        let subtitle: String = simulatorsOnly ? "Their apps and data stay." : "Stop the resources they started. Keep every line of work."
        let confirm: String = simulatorsOnly ? "Shut Down" : held == 0 ? "Stop All Idle" : "Stop Ticked"
        var spec = DialogSpec(title: title, subtitle: subtitle, items: items,
                              notes: ["Only what finished sessions left and idle simulators are included. Open, active and pinned sessions keep running. Worktrees, source files, and uncommitted changes remain."],
                              confirmTitle: confirm)
        // With something held, the person decides what goes, so the log's title gives no count.
        spec.activityTitle = held == 0 ? "End-of-day sweep · \(what)" : "End-of-day sweep"
        let all = idle.all
        spec.action = { chosen in Actions.stopAll(Self.sweepPick(all, chosen: chosen)) }
        if what.isEmpty && held > 0 {
            spec.title = "Choose what to shut down"
            spec.subtitle = "Nothing is ticked yet. Tick a simulator to shut it down; its apps and data stay."
        } else if what.isEmpty {
            spec.title = "Nothing to put away"
            spec.subtitle = "No finished session has anything left to stop, and no simulator is idle."
            spec.action = nil
            spec.confirmTitle = "Done"
        }
        return spec
    }

    /// What a sweep stops for the ticked rows. A group row stands for strongly linked resources only; a weakly linked
    /// one is stopped only when its own row is ticked.
    nonisolated static func sweepPick(_ all: [Resource], chosen: Set<String>) -> [Resource] {
        all.filter { r in
            chosen.contains(r.id) || (r.link == .strong && (
                (r.kind == .server && chosen.contains("server")) ||
                ([.watcher, .browser].contains(r.kind) && chosen.contains("watcher")) ||
                (r.kind == .tunnel && chosen.contains("tunnel"))))
        }
    }

    /// What "Close session" offers: strong links ticked, weak ones unticked, and nothing on a protected port.
    nonisolated static func closeItems(_ s: Session) -> [DialogItem] {
        s.resources.filter { !$0.protected }
            .map { DialogItem(id: $0.id, label: $0.title, detail: Fmt.bytes($0.memoryBytes), checked: $0.link == .strong) }
    }

    func reviewClose(_ s: Session) { present(Self.closeDialog(s)) }

    /// Why a pinned session isn't stopped, whichever action asked.
    nonisolated private static func pinnedReason(_ s: Session) -> String {
        "\(s.project) is pinned, so it stays running. Unpin the session first if you want to stop it."
    }

    /// "Close session"'s preview. A pinned or an active session gets the reason and no action.
    nonisolated static func closeDialog(_ s: Session) -> DialogSpec {
        let items = closeItems(s)
        var spec = DialogSpec(title: "Close \(s.project)?",
                              subtitle: "Stop what this session started. Your code and local changes stay in place.",
                              items: items,
                              notes: ["The worktree, source files and uncommitted changes remain. Stopped processes can be relaunched, but their live state can't be restored."],
                              confirmTitle: "Close session")
        let kept = s.resources.filter(\.protected)
        if !kept.isEmpty { spec.notes.append("On a protected port, so it keeps running: " + kept.map(\.title).joined(separator: ", ") + ".") }
        if s.pinned || s.state.isActive {
            spec.warning = s.pinned ? pinnedReason(s) : "This session is active. Close it in \(s.agent.rawValue) first."
            spec.confirmTitle = "OK"
            return spec
        }
        spec.activityTitle = "Closed \(s.project) · \(s.agent.rawValue)"
        let rs = s.resources.filter { !$0.protected }
        spec.action = { chosen in Actions.stopAll(rs.filter { chosen.contains($0.id) }) }
        if items.isEmpty { spec.action = nil; spec.confirmTitle = "OK" }
        return spec
    }

    func reviewStop(_ r: Resource) {
        let isPort = r.kind == .server && !r.ports.isEmpty
        let owner = workspace.session(for: r)
        var spec = DialogSpec(icon: isPort ? "point.3.connected.trianglepath.dotted" : "moon",
                              title: isPort ? "Free port :\(r.ports.first!)?" : "Stop \(r.title)?",
                              subtitle: [owner.map { "\($0.project) · \($0.agent.rawValue)" }, r.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath }]
                                .compactMap { $0 }.first ?? r.detail,
                              items: [DialogItem(id: r.id, label: r.title, detail: Fmt.bytes(r.memoryBytes), required: true)],
                              notes: [r.kind == .stack ? "Containers stop; volumes and data stay. Start the stack again any time."
                                      : r.kind == .simulator ? "The simulator shuts down. Its apps and data stay."
                                      : "The process and its child processes stop. Relaunch runs the same command again, but live state is lost."],
                              confirmTitle: isPort ? "Free port" : r.kind == .stack ? "Stop stack" : r.kind == .simulator ? "Shut down" : "Stop")
        spec.activityTitle = (isPort ? "Freed :\(r.ports.first!)" : "Stopped \(r.title)") + " · "
            + (owner?.project ?? r.cwd.map { ($0 as NSString).lastPathComponent } ?? "not tied to a session")
        if let o = owner, !o.agentPids.isEmpty {
            spec.warning = "The \(o.agent.rawValue) session that started this is still open" + (o.state.isActive ? " and working" : "")
                + ", so it may start it again. To keep it stopped, finish that session in \(o.agent.rawValue) first."
        }
        if r.ports.contains(where: isProtected(port:)) || (owner?.pinned ?? false) {
            spec.warning = (owner?.pinned ?? false)
                ? Self.pinnedReason(owner!)
                : "Port :\(r.ports.first { isProtected(port: $0) } ?? 0) is protected. Remove it from the protected list on the Safety page first."
            spec.action = nil
            spec.confirmTitle = "OK"
        } else {
            spec.action = { _ in Actions.stop(r) }
        }
        present(spec)
    }

    func reviewSlim(_ w: Worktree) {
        let names = Set(w.slimDirs.map { ($0 as NSString).lastPathComponent }).sorted().joined(separator: ", ")
        var spec = DialogSpec(icon: "leaf", title: "Slim \(w.branch ?? (w.path as NSString).lastPathComponent)?",
                              subtitle: "Remove rebuildable folders: \(names.isEmpty ? "none found" : names).",
                              items: [DialogItem(id: "slim", label: "Delete dependencies and build output", detail: w.slimBytes.map(Fmt.bytes) ?? "measuring", required: true)],
                              notes: ["Source files, local edits, and .env files stay in place. Reinstall dependencies when you need them."],
                              confirmTitle: "Slim worktree")
        spec.activityTitle = "Slimmed \(w.repoName) / \(w.branch ?? "worktree")"
        if w.status == .inUse { spec.warning = "Something is running in this worktree. Stop it first."; spec.action = nil; spec.confirmTitle = "OK" }
        else if w.slimDirs.isEmpty { spec.action = nil; spec.confirmTitle = "OK" }
        else { spec.action = { _ in Actions.slim(w) } }
        present(spec)
    }

    func reviewRecycle(_ w: Worktree) {
        var spec = DialogSpec(icon: "archivebox", title: "Move \(w.branch ?? "worktree") to the recycle bin?",
                              subtitle: "\(w.repoName) · \(w.status.label)",
                              items: [DialogItem(id: "env", label: "Save ignored files that can't be rebuilt", detail: ".env, keys, local databases", required: true),
                                      DialogItem(id: "remove", label: "Remove the worktree with git", detail: w.sizeBytes.map(Fmt.bytes) ?? "", required: true),
                                      DialogItem(id: "keep", label: "Keep the branch and commit", detail: String(w.head.prefix(7)), required: true)],
                              notes: ["Restore returns it to commit \(w.head.prefix(7)) and puts its saved files back for \(prefs.retentionDays) days. Dependencies like node_modules aren't saved; reinstall them."],
                              confirmTitle: "Move to recycle bin")
        spec.activityTitle = "Moved \(w.repoName) / \(w.branch ?? "worktree") to the recycle bin"
        if let why = Actions.canRecycle(w) { spec.warning = why; spec.action = nil; spec.confirmTitle = "OK" }
        else {
            spec.warning = w.savedChatWarning
            spec.action = { _ in Self.outcome(Actions.recycle(w), freed: w.sizeBytes) }
        }
        present(spec)
    }

    func reviewPushRemove(_ w: Worktree) {
        let ahead: Int = { if case .unpushed(let n) = w.status { return n }; return 0 }()
        var spec = DialogSpec(title: "Push first. Then put it away.",
                              subtitle: "\(w.branch ?? "This worktree") has \(ahead) commit\(ahead == 1 ? "" : "s") that \(ahead == 1 ? "is" : "are") not on origin.",
                              items: [DialogItem(id: "push", label: "Push branch to origin", detail: "\(ahead) commit\(ahead == 1 ? "" : "s")", required: true),
                                      DialogItem(id: "verify", label: "Verify remote commit matches", detail: "Required", required: true),
                                      DialogItem(id: "bin", label: "Move worktree to recycle bin", detail: "\(prefs.retentionDays) days", required: true)],
                              notes: ["If the push or verification fails, the worktree stays exactly where it is."],
                              confirmTitle: "Push & remove")
        spec.activityTitle = "Pushed and removed \(w.repoName) / \(w.branch ?? "worktree")"
        if w.appMadeBy == .claude { spec.warning = Actions.canRecycle(w); spec.action = nil; spec.confirmTitle = "OK" }
        else { spec.warning = w.savedChatWarning; spec.action = { _ in Self.outcome(Actions.pushAndRecycle(w), freed: w.sizeBytes) } }
        present(spec)
    }

    func reviewRestore(_ e: BinEntry) {
        var spec = DialogSpec(icon: "arrow.uturn.backward", title: "Restore \(e.branch ?? "worktree")?",
                              subtitle: "\(e.repoName) · commit \(e.commit.prefix(7))",
                              items: [DialogItem(id: "wt", label: "Recreate the worktree", detail: (e.worktreePath as NSString).abbreviatingWithTildeInPath, required: true),
                                      DialogItem(id: "env", label: "Put saved files back", detail: "\(e.savedFiles.count) file\(e.savedFiles.count == 1 ? "" : "s")", required: true)],
                              notes: ["Dependencies aren't restored. Reinstall them when you need them."],
                              confirmTitle: "Restore worktree")
        spec.activityTitle = "Restored \(e.repoName) / \(e.branch ?? "worktree")"
        spec.action = { _ in
            switch Actions.restore(e) {
            case .success: var o = Actions.Outcome(); o.stopped = 0; o.recovery = [.reinstallDependencies(path: e.worktreePath)]; o.freedDisk = 0; return o
            case .failure(let err): var o = Actions.Outcome(); o.failures = [err.description]; return o
            }
        }
        present(spec)
    }

    func reviewDeleteDevice(_ d: Device) {
        var spec = DialogSpec(icon: "iphone", title: "Delete \(d.name)?",
                              subtitle: "\(d.runtime) · last used \(Fmt.ago(d.lastUsed))",
                              items: [DialogItem(id: d.udid, label: "Delete simulator device and its data", detail: Fmt.bytes(d.dataBytes), required: true)],
                              notes: ["Apps installed on this simulator and their data are deleted. This can't be undone; Xcode can create a fresh device any time."],
                              confirmTitle: "Delete device", destructive: true)
        spec.activityTitle = "Deleted simulator \(d.name)"
        spec.action = { _ in Actions.deleteDevice(d) }
        present(spec)
    }

    func reviewDeleteBranches(_ g: AgentBranches) {
        var spec = DialogSpec(icon: "arrow.triangle.branch", title: "Delete \(g.branches.count) merged branch\(g.branches.count == 1 ? "" : "es")?",
                              subtitle: "\(g.repoName) · their work is already in the main branch",
                              items: g.branches.map { DialogItem(id: $0, label: $0) },
                              notes: ["Git refuses to delete any branch that isn't fully merged."],
                              confirmTitle: "Delete branches")
        spec.activityTitle = "Deleted merged branches · \(g.repoName)"
        let repo = g.repoPath
        spec.action = { chosen in Actions.deleteMergedBranches(repo: repo, names: Array(chosen)) }
        present(spec)
    }

    // MARK: - Bulk previews: one preview, every item re-checked when it runs

    func reviewBulkRecycle(_ ws: [Worktree]) {
        let list = ws.filter { Actions.canRecycle($0) == nil }
        let total = list.reduce(Int64(0)) { $0 + ($1.sizeBytes ?? 0) }
        let allMerged = list.allSatisfy { $0.status == .merged }
        let noun = (allMerged ? "merged " : "") + "worktree\(list.count == 1 ? "" : "s")"
        var spec = DialogSpec(icon: "archivebox",
                              title: "Move \(list.count) \(noun) to the recycle bin?",
                              subtitle: "\(Fmt.bytes(total)) · " + (allMerged ? "their work is already on the main branch."
                                                                   : "every commit is merged or pushed, so nothing exists only here."),
                              items: list.map { DialogItem(id: $0.path, label: "\($0.repoName) / \($0.branch ?? "detached")", detail: $0.sizeBytes.map(Fmt.bytes) ?? "") },
                              notes: ["Each worktree's ignored files that can't be rebuilt (.env, keys, local databases) are saved first, and its branch and commit stay in git. Restore any of them for \(prefs.retentionDays) days."],
                              confirmTitle: "Move to recycle bin")
        if list.contains(where: { $0.appMadeBy != nil }) {
            spec.warning = "Some of these were made by an agent app. A saved chat that points to one won't find its files until you restore it."
        }
        spec.activityTitle = "Moved \(list.count) \(noun) to the recycle bin"
        spec.runningNote = "Saving ignored files and removing each worktree with git."
        let byPath = Dictionary(list.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        spec.action = { chosen in
            var o = Actions.Outcome()
            for path in chosen.sorted() { if let w = byPath[path] { o.merge(Self.outcome(Actions.recycle(w), freed: w.sizeBytes)) } }
            return o
        }
        if list.isEmpty {
            spec.title = "Nothing to move"; spec.subtitle = "None of these worktrees are merged and free to remove."
            spec.action = nil; spec.confirmTitle = "OK"; spec.warning = nil
        }
        present(spec)
    }

    func reviewBulkSlim(_ ws: [Worktree]) {
        let list = ws.filter { $0.status != .inUse && ($0.slimBytes ?? 0) > 0 }
        let total = list.reduce(Int64(0)) { $0 + ($1.slimBytes ?? 0) }
        var spec = DialogSpec(icon: "leaf", title: "Slim \(list.count) worktree\(list.count == 1 ? "" : "s")?",
                              subtitle: "Frees about \(Fmt.bytes(total)) of dependencies and build output.",
                              items: list.map { DialogItem(id: $0.path, label: "\($0.repoName) / \($0.branch ?? "detached")", detail: Fmt.bytes($0.slimBytes ?? 0)) },
                              notes: ["Source files, local edits, and .env files stay in place. Reinstall dependencies when you need them."],
                              confirmTitle: "Slim worktrees")
        spec.activityTitle = "Slimmed \(list.count) worktree\(list.count == 1 ? "" : "s")"
        spec.runningNote = "Deleting dependency folders. Large ones can take a minute."
        let byPath = Dictionary(list.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        spec.action = { chosen in
            var o = Actions.Outcome()
            for path in chosen.sorted() { if let w = byPath[path] { o.merge(Actions.slim(w)) } }
            return o
        }
        if list.isEmpty {
            spec.title = "Nothing to slim"; spec.subtitle = "These worktrees have no dependencies or build output to remove."
            spec.action = nil; spec.confirmTitle = "OK"
        }
        present(spec)
    }

    // MARK: - Space Lens

    /// Remove in Space Lens: the ticked items, previewed, then to the Trash. Each is checked again as it goes.
    func reviewLensRemove(_ nodes: [LensNode]) {
        let list = nodes.sorted { $0.bytes > $1.bytes }
        guard !list.isEmpty else { return }
        // Warnings run git and walk folders, so they're worked out off the main thread before the preview opens.
        Task.detached {
            let warnings = list.map { Actions.trashWarning($0.path) }
            await MainActor.run { self.presentLensRemove(list, warnings: warnings) }
        }
    }

    private func presentLensRemove(_ list: [LensNode], warnings: [String?]) {
        let total = list.reduce(Int64(0)) { $0 + $1.bytes }
        var spec = DialogSpec(icon: "trash",
                              title: list.count == 1 ? "Move \(list[0].name) to the Trash?" : "Move \(list.count) items to the Trash?",
                              subtitle: "About \(Fmt.bytes(total)) comes back once you empty the Trash.",
                              items: zip(list, warnings).map { n, warning in
                                  let folder = (n.path as NSString).deletingLastPathComponent.replacingOccurrences(of: Shell.home, with: "~")
                                  return DialogItem(id: n.path, label: n.name, detail: "\(Fmt.bytes(n.bytes)) · \(folder)", warning: warning)
                              },
                              notes: ["Each item is checked again first. They stay in the Trash until you empty it, so you can put any back."],
                              confirmTitle: "Move to Trash")
        spec.activityTitle = "Moved \(list.count) item\(list.count == 1 ? "" : "s") to the Trash"
        spec.runningNote = "Checking each item again, then moving it."
        let lens = self.lens
        spec.action = { chosen in
            let picked = list.filter { chosen.contains($0.path) }
            let o = Actions.trash(picked.map { ($0.path, $0.bytes) })
            let gone = picked.filter { !FileManager.default.fileExists(atPath: $0.path) }
            Task { @MainActor in lens.removed(gone) }
            return o
        }
        spec.lockForPro(self)
        present(spec)
    }

    func reviewDeleteDevices(_ ds: [Device]) {
        let list = ds.filter { !$0.booted && !$0.android }.sorted { $0.dataBytes > $1.dataBytes }
        let total = list.reduce(Int64(0)) { $0 + $1.dataBytes }
        var spec = DialogSpec(icon: "iphone", title: "Delete \(list.count) unused simulator device\(list.count == 1 ? "" : "s")?",
                              subtitle: "\(Fmt.bytes(total)) · none used in the last 30 days.",
                              items: list.map { DialogItem(id: $0.udid, label: "\($0.name) · \($0.runtime)", detail: Fmt.bytes($0.dataBytes)) },
                              notes: ["Apps and data on these simulators are deleted. This can't be undone; Xcode can create a fresh device any time."],
                              confirmTitle: "Delete devices", destructive: true)
        spec.activityTitle = "Deleted \(list.count) unused simulator device\(list.count == 1 ? "" : "s")"
        let byID = Dictionary(list.map { ($0.udid, $0) }, uniquingKeysWith: { a, _ in a })
        spec.action = { chosen in
            var o = Actions.Outcome()
            for id in chosen.sorted() { if let d = byID[id] { o.merge(Actions.deleteDevice(d)) } }
            return o
        }
        present(spec)
    }

    nonisolated static func outcome(_ r: Result<BinEntry, Actions.WorktreeError>, freed: Int64?) -> Actions.Outcome {
        var o = Actions.Outcome()
        switch r {
        case .success(let e): o.freedDisk = freed ?? 0; o.recovery = [.restoreWorktree(binID: e.id)]
        case .failure(let err): o.failures = [err.description]
        }
        return o
    }

    // MARK: - Autopilot, budgets, alerts

    private func checkBudgetsAndAlerts() {
        let now = Date()
        func snoozed(_ k: String) -> Bool { (prefs.snoozedUntil[k] ?? .distantPast) > now }
        if prefs.actionableAlerts {
            let stale = workspace.sessions.filter { s in
                s.state.isEnded && !s.sweepable.isEmpty && now.timeIntervalSince(s.lastActivity ?? now) > 30 * 60
            }
            let key = "ended:" + stale.map(\.folder).sorted().joined(separator: "|")
            if !stale.isEmpty, !notified.contains(key), !snoozed("ended") {
                notified.insert(key)
                Notifier.shared.post(id: "ended", title: "\(stale.count) finished session\(stale.count == 1 ? "" : "s") still \(stale.count == 1 ? "has" : "have") resources running.",
                                     body: stale.map(\.project).joined(separator: ", "), actionable: true)
            }
        }
        if prefs.budgetWarnings {
            let booted = workspace.devices.filter(\.booted).count
            if booted > prefs.budgetSimulators, !notified.contains("sims:\(booted)"), !snoozed("budget") {
                notified.insert("sims:\(booted)")
                Notifier.shared.post(id: "sims", title: "\(booted) simulators are running.", body: "Your budget is \(prefs.budgetSimulators).", actionable: false)
            }
            let gb = Int(disk.worktreeBytes / 1_000_000_000)
            if disk.scannedAt != nil, gb > prefs.budgetWorktreeGB, !notified.contains("wt"), !snoozed("budget") {
                notified.insert("wt")
                Notifier.shared.post(id: "wt", title: "Worktrees use \(gb) GB.", body: "Your budget is \(prefs.budgetWorktreeGB) GB. \(Fmt.bytes(disk.slimBytes)) can be slimmed.", actionable: false)
            }
        }
    }
}
