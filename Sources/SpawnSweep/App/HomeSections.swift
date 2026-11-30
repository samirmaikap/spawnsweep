import Foundation

/// One line on Home: a session, a running thing no session owns, or an idle simulator.
struct HomeRow: Identifiable {
    enum Kind { case session(String), resource(Resource), device(Device) }
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let chips: [String]
    let memoryBytes: Int64
    /// The session's agent, or the app that started its servers, is still there.
    let live: Bool
    let kind: Kind

    var visibleChips: [String] { Self.capped(chips) }

    /// At most two chips, then "+N", so a row fits the narrowest window.
    static func capped(_ chips: [String]) -> [String] {
        chips.count > 2 ? Array(chips.prefix(2)) + ["+\(chips.count - 2)"] : chips
    }
}

/// What nothing is using. Home's Idle section lists it and the sweep ("Stop All Idle") stops it, so the two share this.
struct IdleSet {
    /// Ended sessions with something a sweep may stop.
    var sessions: [Session] = []
    /// Booted simulators no listed session owns, each with the resource that shuts it down.
    var simulators: [(device: Device, resource: Resource)] = []

    /// What a sweep stops with the rows it ticks by default.
    var resources: [Resource] { sessions.flatMap(\.sweepable) + simulators.map(\.resource) }
    /// Linked to one of those sessions by name or timing only: offered unticked.
    var weak: [Resource] { sessions.flatMap { $0.resources.filter { $0.link == .weak && !$0.protected } } }
    /// Everything a sweep's preview can stop.
    var all: [Resource] { resources + weak }
}

/// Splits a scan into Home's "Running now" and "Idle". Everything running is in exactly one of them.
enum HomeSections {
    static func idleSet(_ ws: Workspace, finished: [Session], idleSims: [Device]) -> IdleSet {
        // The scanner files a booted simulator under `unattached` only when no listed session owns it.
        let loose = Dictionary(ws.unattached.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return IdleSet(sessions: finished.filter(\.isFinished),
                       simulators: idleSims.compactMap { d in loose["sim:\(d.udid)"].map { (device: d, resource: $0) } })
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
        ranked += ws.unattached.filter { !idleLoose.contains($0.id) }.map { (rank: 2, row: looseRow($0)) }
        ranked.sort { a, b in a.rank != b.rank ? a.rank < b.rank : bigger(a.row, b.row) }
        let idle = set.sessions.map(idleRow) + set.simulators.map { simulatorRow($0.device, $0.resource) }
        return (ws.scannedAt != .distantPast, ranked.map(\.row), idle.sorted(by: bigger))
    }

    /// More memory first. Equal sizes keep one order, so rows don't swap places between scans.
    private static func bigger(_ a: HomeRow, _ b: HomeRow) -> Bool {
        a.memoryBytes != b.memoryBytes ? a.memoryBytes > b.memoryBytes : a.id < b.id
    }

    private static func runningRow(_ s: Session) -> HomeRow {
        HomeRow(id: "session:" + s.folder, title: s.project, detail: "\(s.agent.rawValue) · \(state(s))", symbol: s.agent.symbol,
                chips: chips(s.resources), memoryBytes: s.memoryBytes, live: !s.state.isEnded, kind: .session(s.folder))
    }

    /// Lists only what a sweep stops, and says when the session leaves something else running.
    private static func idleRow(_ s: Session) -> HomeRow {
        let stops = s.sweepable
        let kept = s.resources.count - stops.count
        var detail: String = "\(s.agent.rawValue) session ended"
        if case .ended(let since?) = s.state { detail += " " + Fmt.ago(since) }
        if kept > 0 { detail += " · \(kept) more \(kept == 1 ? "stays" : "stay") running" }
        return HomeRow(id: "session:" + s.folder, title: s.project, detail: detail, symbol: s.agent.symbol, chips: chips(stops),
                       memoryBytes: stops.reduce(Int64(0)) { $0 + $1.memoryBytes }, live: false, kind: .session(s.folder))
    }

    private static func looseRow(_ r: Resource) -> HomeRow {
        // The port is on its own chip.
        let name: String = r.ports.first.map { r.title.replacingOccurrences(of: " :\($0)", with: "") } ?? r.title
        let place: String = r.cwd.map { ($0 as NSString).lastPathComponent } ?? r.detail
        return HomeRow(id: "resource:" + r.id, title: "Not tied to a session", detail: "\(name) · \(place)", symbol: "questionmark",
                       chips: chips([r]).filter { $0.hasPrefix(":") || !name.contains($0) },   // no chip repeating the name
                       memoryBytes: r.memoryBytes, live: false, kind: .resource(r))
    }

    private static func simulatorRow(_ d: Device, _ r: Resource) -> HomeRow {
        let booted: String = d.bootedAt.map { "Booted \(Fmt.ago($0))" } ?? "Booted"
        return HomeRow(id: "device:" + d.udid, title: d.name, detail: booted + ", no session is using it", symbol: r.kind.symbol,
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
