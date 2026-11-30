import Foundation

/// One line on Home: a session, a running thing no session owns, or an idle simulator.
struct HomeRow: Identifiable {
    enum Kind { case session(String), resource(Resource), device(Device) }
    let id: String
    let title: String
    let detail: String
    /// Who or what, in the menu bar popover's few words: "Codex ended".
    let who: String
    let symbol: String
    let chips: [String]
    let memoryBytes: Int64
    /// The session's agent, or the app that started its servers, is still there.
    let live: Bool
    let kind: Kind

    var visibleChips: [String] { Self.capped(chips) }
    /// The popover's one line under the name: "Codex ended · :5173". One chip is for a line too long for it.
    func brief(chips limit: Int = 2) -> String { ([who] + Self.capped(chips, limit)).joined(separator: " · ") }
    /// The row for what a finished session leaves running; its Idle row has what a sweep stops.
    var isLeftOut: Bool { id.hasPrefix("kept:") }

    /// At most two chips, then "+N", so a row fits the narrowest window.
    static func capped(_ chips: [String], _ limit: Int = 2) -> [String] {
        chips.count > limit ? Array(chips.prefix(limit)) + ["+\(chips.count - limit)"] : chips
    }
}

/// What nothing seems to be using. Home's Idle section lists it and the sweep ("Stop All Idle") previews it, so the two
/// share this.
struct IdleSet {
    /// Ended sessions with something a sweep may stop.
    var sessions: [Session] = []
    /// Booted simulators no listed session owns, each with the resource that shuts it down and, when it may be in use
    /// after all, why a sweep leaves it unticked.
    var simulators: [(device: Device, resource: Resource, hold: String?)] = []

    /// What a sweep stops with the rows it ticks by default.
    var resources: [Resource] { sessions.flatMap(\.sweepable) + simulators.filter { $0.hold == nil }.map(\.resource) }
    /// Linked to one of those sessions by name or timing only: offered unticked.
    var weak: [Resource] { sessions.flatMap { $0.resources.filter { $0.link == .weak && !$0.protected } } }
    /// Everything a sweep's preview can stop.
    var all: [Resource] { sessions.flatMap(\.sweepable) + simulators.map(\.resource) + weak }
}

/// Splits a scan into Home's "Running now" and "Idle". Every running resource is listed by exactly one row.
enum HomeSections {
    static func idleSet(_ ws: Workspace, finished: [Session], idleSims: [Device]) -> IdleSet {
        // The scanner files a booted simulator under `unattached` only when no listed session owns it.
        let loose = Dictionary(ws.unattached.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let agentsRunning = !ws.agentFolders.isEmpty, now = Date()
        var set = IdleSet(sessions: finished.filter(\.isFinished))
        set.simulators = idleSims.compactMap { d in
            loose["sim:\(d.udid)"].map { (device: d, resource: $0, hold: holdReason(d, agentsRunning: agentsRunning, now: now)) }
        }
        return set
    }

    /// Why a sweep leaves a simulator no session owns unticked, or nil to tick it. The scanner ties a simulator to a
    /// session only through a server that session started around its boot, so an agent doing native work, or a person
    /// who just booted one, looks the same as nobody. An unknown boot time counts as recent.
    static func holdReason(_ d: Device, agentsRunning: Bool, now: Date) -> String? {
        if agentsRunning { return "an agent is running" }
        guard let booted = d.bootedAt else { return "boot time unknown" }
        let minutes = Int(now.timeIntervalSince(booted) / 60)
        return minutes < 30 ? "booted \(minutes) minute\(minutes == 1 ? "" : "s") ago" : nil
    }

    /// What a row stands for: what it lists, and what its button and menu may act on.
    static func resources(of row: HomeRow, idle: Bool, in ws: Workspace) -> [Resource] {
        switch row.kind {
        case .session(let folder):
            guard let s = ws.sessions.first(where: { $0.folder == folder }) else { return [] }
            if idle { return s.sweepable }
            return row.isLeftOut ? leftOut(s) : s.resources
        case .resource(let r): return [r]
        case .device(let d): return ws.unattached.filter { $0.id == "sim:\(d.udid)" }
        }
    }

    /// What a sweep leaves of a finished session: weak links, such as a server in a code editor's terminal, and
    /// protected ports.
    private static func leftOut(_ s: Session) -> [Resource] {
        let swept = s.sweepable
        return s.resources.filter { !swept.contains($0) }
    }

    static func split(_ ws: Workspace, finished: [Session], idleSims: [Device]) -> (scanned: Bool, running: [HomeRow], idle: [HomeRow]) {
        let set = idleSet(ws, finished: finished, idleSims: idleSims)
        let idleFolders = Set(set.sessions.map(\.folder))
        let idleLoose = Set(set.simulators.map(\.resource.id))
        // Active first, then pinned, then the rest; each group by memory.
        var ranked: [(rank: Int, row: HomeRow)] = ws.sessions.filter { !idleFolders.contains($0.folder) }
            .map { s -> (rank: Int, row: HomeRow) in
                let rank: Int = s.state.isActive ? 0 : s.pinned ? 1 : 2
                return (rank, runningRow(s))
            }
        ranked += set.sessions.filter { !leftOut($0).isEmpty }.map { (rank: 2, row: leftOutRow($0)) }
        ranked += ws.unattached.filter { !idleLoose.contains($0.id) }.map { (rank: 2, row: looseRow($0)) }
        ranked.sort { a, b in a.rank != b.rank ? a.rank < b.rank : bigger(a.row, b.row) }
        let idle = set.sessions.map(idleRow) + set.simulators.map { simulatorRow($0.device, $0.resource) }
        return (ws.scannedAt != .distantPast, ranked.map(\.row), idle.sorted(by: bigger))
    }

    /// A pinned session, or something the row lists on a protected port: Home and the menu bar popover show "Protected"
    /// there and offer nothing to press.
    static func isProtected(_ listed: [Resource], of row: HomeRow, in ws: Workspace, ports: [Int]) -> Bool {
        if case .session(let folder) = row.kind, ws.sessions.first(where: { $0.folder == folder })?.pinned == true { return true }
        return listed.contains { $0.ports.contains(where: ports.contains) }
    }

    /// The menu bar popover's lines: at most three of Home's rows, running first, with one place kept for Idle so a Stop
    /// shows however much is running.
    static func popoverLines(running: [HomeRow], idle: [HomeRow]) -> [(row: HomeRow, idle: Bool)] {
        let top = running.prefix(idle.isEmpty ? 3 : 2)
        return top.map { (row: $0, idle: false) } + idle.prefix(3 - top.count).map { (row: $0, idle: true) }
    }

    /// The popover's three figures. One that nothing has measured yet reads "…": a zero would look like a result.
    static func popoverStats(scanned: Bool, running: Int, idle: Int, freeable: Int64, measured: Bool) -> [(label: String, value: String)] {
        let unknown = "…"
        return [(label: "Running", value: scanned ? String(running) : unknown),
                (label: "Idle", value: scanned ? String(idle) : unknown),
                (label: "Safe to clean", value: measured || freeable > 0 ? Fmt.bytes(freeable) : unknown)]
    }

    /// More memory first. Equal sizes keep one order, so rows don't swap places between scans.
    private static func bigger(_ a: HomeRow, _ b: HomeRow) -> Bool {
        a.memoryBytes != b.memoryBytes ? a.memoryBytes > b.memoryBytes : a.id < b.id
    }

    private static func runningRow(_ s: Session) -> HomeRow {
        let who: String = s.state.isEnded ? "\(s.agent.rawValue) ended" : s.agent.rawValue
        return HomeRow(id: "session:" + s.folder, title: s.project, detail: "\(s.agent.rawValue) · \(state(s))", who: who,
                       symbol: s.agent.symbol, chips: chips(s.resources), memoryBytes: s.memoryBytes, live: !s.state.isEnded,
                       kind: .session(s.folder))
    }

    /// Lists only what a sweep stops, and says when the session leaves something else running.
    private static func idleRow(_ s: Session) -> HomeRow {
        let stops = s.sweepable
        let kept = s.resources.count - stops.count
        var detail: String = "\(s.agent.rawValue) session ended"
        if case .ended(let since?) = s.state { detail += " " + Fmt.ago(since) }
        if kept > 0 { detail += " · \(kept) more \(kept == 1 ? "stays" : "stay") running" }
        return HomeRow(id: "session:" + s.folder, title: s.project, detail: detail, who: "\(s.agent.rawValue) ended",
                       symbol: s.agent.symbol, chips: chips(stops),
                       memoryBytes: stops.reduce(Int64(0)) { $0 + $1.memoryBytes }, live: false, kind: .session(s.folder))
    }

    /// Under Running now, beside the session's Idle row: nothing running may drop off Home.
    private static func leftOutRow(_ s: Session) -> HomeRow {
        let rs = leftOut(s)
        return HomeRow(id: "kept:" + s.folder, title: s.project, detail: "\(s.agent.rawValue) session ended · stays running",
                       who: "\(s.agent.rawValue) ended, stays running", symbol: s.agent.symbol, chips: chips(rs),
                       memoryBytes: rs.reduce(Int64(0)) { $0 + $1.memoryBytes }, live: false, kind: .session(s.folder))
    }

    private static func looseRow(_ r: Resource) -> HomeRow {
        // The port is on its own chip.
        let name: String = r.ports.first.map { r.title.replacingOccurrences(of: " :\($0)", with: "") } ?? r.title
        let place: String = r.cwd.map { ($0 as NSString).lastPathComponent } ?? r.detail
        return HomeRow(id: "resource:" + r.id, title: "Not tied to a session", detail: "\(name) · \(place)", who: name,
                       symbol: "questionmark",
                       chips: chips([r]).filter { $0.hasPrefix(":") || !name.contains($0) },   // no chip repeating the name
                       memoryBytes: r.memoryBytes, live: false, kind: .resource(r))
    }

    private static func simulatorRow(_ d: Device, _ r: Resource) -> HomeRow {
        let booted: String = d.bootedAt.map { "Booted \(Fmt.ago($0))" } ?? "Booted"
        return HomeRow(id: "device:" + d.udid, title: d.name, detail: booted + ", not tied to a session", who: booted,
                       symbol: r.kind.symbol,
                       chips: d.runtime.isEmpty ? [] : [d.runtime], memoryBytes: r.memoryBytes, live: false, kind: .device(d))
    }

    private static func state(_ s: Session) -> String {
        if s.pinned { return "Pinned" }
        // Only weak links from a code editor: these are servers run in its terminal, and the editor is still open.
        if !s.state.isEnded, s.agent.tool.editorSupportFolder != nil, s.resources.allSatisfy({ $0.link == .weak }) {
            return "Editor open"
        }
        switch s.state {
        case .active: return "Active"
        case .idle(let since): return "Idle " + Fmt.duration(Date().timeIntervalSince(since))
        case .ended(let since): return "Session ended" + (since.map { " " + Fmt.ago($0) } ?? "")
        }
    }

    /// Ports first (each once), then whatever a port doesn't name: devices, stacks, browsers, watchers and tunnels.
    private static func chips(_ resources: [Resource]) -> [String] {
        var ports: [String] = [], others: [String] = []
        for r in resources {
            for p in r.ports where !ports.contains(":\(p)") { ports.append(":\(p)") }
            switch r.kind {
            case .simulator, .emulator: others.append(r.title.components(separatedBy: " · ")[0])
            case .stack: others.append("Docker stack")
            case .watcher, .browser: others.append(r.title)
            case .server, .tunnel: if r.ports.isEmpty { others.append(r.title) }
            }
        }
        return ports + others
    }
}
