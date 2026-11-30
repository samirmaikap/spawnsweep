import Foundation

/// Command-line modes of the same binary:
/// `--session-end` is the Claude Code SessionEnd hook, `--mcp` is a stdio MCP server, `--scan` prints a summary.
enum CLI {
    static func scanNow() -> Workspace {
        let state = Store.loadState()
        let r = Scanner.scan(prefs: state.prefs, marks: state.marks, withStats: false)
        var s = Store.loadState()
        s.marks = r.marks
        Store.saveState(s)
        return r.workspace
    }

    // MARK: - Hook

    /// Claude Code calls this when a session ends, with JSON on stdin ({ "cwd": …, "session_id": … }).
    /// Stops what that session started in its folder. Pinned sessions and protected ports are kept.
    static func sessionEnd() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let json = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
        // /clear also ends a session, but the person is still working: leave everything running.
        if (json["reason"] as? String) == "clear" { return }
        guard let cwd = json["cwd"] as? String ?? ProcessInfo.processInfo.environment["PWD"] else { return }
        let folder = Scanner.sessionRoot(cwd)
        let state = Store.loadState()
        let ws = scanNow()
        guard let session = ws.sessions.first(where: { $0.folder == folder }), !session.pinned else { return }
        // Another agent still working in this folder may be using these servers.
        let mine = Set(ProcessTable().ancestors(of: getpid()))
        if session.agentPids.contains(where: { !mine.contains($0) && kill($0, 0) == 0 }) { return }
        let targets = session.resources.filter { r in
            r.link == .strong && [.server, .watcher, .browser, .tunnel].contains(r.kind)
                && !r.ports.contains(where: state.prefs.protectedPorts.contains)
        }
        guard !targets.isEmpty else { return }
        let o = Actions.stopAll(targets)
        Store.log(ActivityEntry(kind: .cleanup, title: "Closed a finished \(session.agent.rawValue) session",
                                detail: "\(session.project): " + targets.map(\.title).joined(separator: ", ") + ". " + o.summary,
                                recovery: o.recovery), historyDays: state.prefs.historyDays)
    }

    // MARK: - MCP server

    /// Minimal MCP server over stdio (newline-delimited JSON-RPC). Read-only: it reports, never stops anything.
    static func mcp() {
        setvbuf(stdout, nil, _IOLBF, 0)
        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            let id = msg["id"]
            let params = msg["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize":
                reply(id, ["protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                           "capabilities": ["tools": [String: Any]()],
                           "serverInfo": ["name": "spawnsweep", "version": "1.0.0"]])
            case "ping":
                reply(id, [String: Any]())
            case "tools/list":
                reply(id, ["tools": [
                    ["name": "running_for_repo",
                     "description": "Lists dev servers, watchers, simulators and Docker stacks already running for a project folder, with their ports. Call this before starting a dev server, and reuse a running one instead of starting another.",
                     "inputSchema": ["type": "object", "properties": ["path": ["type": "string", "description": "Absolute path of the project or worktree"]], "required": ["path"]]],
                    ["name": "list_sessions",
                     "description": "Lists AI agent sessions on this Mac and what each one still has running.",
                     "inputSchema": ["type": "object", "properties": [String: Any]()]]
                ]])
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let args = params["arguments"] as? [String: Any] ?? [:]
                let text: String
                switch name {
                case "running_for_repo": text = runningFor(path: args["path"] as? String ?? "")
                case "list_sessions": text = listSessions()
                default: text = "Unknown tool \(name)."
                }
                reply(id, ["content": [["type": "text", "text": text]]])
            default:
                if id != nil { error(id, code: -32601, message: "Method not found") }
            }
        }
    }

    static func runningFor(path: String) -> String {
        let root = path.isEmpty ? "" : Scanner.sessionRoot(path)
        let ws = scanNow()
        let matches = ws.allResources.filter { r in
            guard let cwd = r.cwd else { return false }
            return !root.isEmpty && (cwd.hasPrefix(root) || root.hasPrefix(cwd))
        }
        guard !matches.isEmpty else { return "Nothing is running for \(root.isEmpty ? "that path" : root). It's fine to start a dev server." }
        return matches.map { r in
            let url = r.ports.first.map { " http://localhost:\($0)" } ?? ""
            return "- \(r.title)\(url) · \(r.detail)"
        }.joined(separator: "\n") + "\nReuse a running server instead of starting a new one."
    }

    static func listSessions() -> String {
        let ws = scanNow()
        guard !ws.sessions.isEmpty else { return "No agent sessions with running resources." }
        return ws.sessions.map { s in
            let state: String
            switch s.state {
            case .active: state = "active"
            case .idle(let since): state = "idle \(Fmt.duration(Date().timeIntervalSince(since)))"
            case .ended: state = "ended"
            }
            let rs = s.resources.map(\.title).joined(separator: ", ")
            return "- \(s.project) (\(s.agent.rawValue), \(state)\(s.pinned ? ", pinned" : "")): \(rs.isEmpty ? "nothing running" : rs)"
        }.joined(separator: "\n")
    }

    private static func send(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: data, encoding: .utf8) else { return }
        print(s)
    }
    private static func reply(_ id: Any?, _ result: Any) { send(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result]) }
    private static func error(_ id: Any?, code: Int, message: String) {
        send(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]])
    }

    // MARK: - Debug

    static func printScan() {
        let ws = scanNow()
        for s in ws.sessions {
            print("SESSION \(s.project) [\(s.agent.rawValue)] \(s.state) pinned=\(s.pinned) folder=\(s.folder)")
            for r in s.resources { print("   \(r.kind.rawValue) \(r.title) · \(r.detail) · \(Fmt.bytes(r.memoryBytes)) · link=\(r.link)") }
        }
        print("UNATTACHED")
        for r in ws.unattached { print("   \(r.kind.rawValue) \(r.title) · \(r.detail) · cwd=\(r.cwd ?? "-")") }
        print("DEVICES booted=\(ws.devices.filter(\.booted).map(\.name))  STACKS=\(ws.stacks.map { "\($0.project)(\($0.containers.count))" })  TUNNELS=\(ws.tunnels.count)")
        // The two numbers every screen shows, so they can be checked against the app.
        print("RUNNING \(ws.allResources.count)  DEV PORTS \(ws.openPorts.count) \(ws.openPorts.sorted())")
    }

    /// `--lens`: Space Lens's whole-disk map, top level only, so its numbers can be checked against the disk.
    static func printLens() {
        guard let pro = Edition.pro else { print("Space Lens is part of SpawnSweep Pro."); return }
        let started = Date(), scan = LensScan()
        let map = pro.lensMap(scan: scan) { _ in }
        for n in pro.lensLevel("/", map: map, scan: scan) {
            print(String(format: "%10@  %@%@", Fmt.bytes(n.bytes), n.name, n.locked ? "  (not measured)" : ""))
        }
        print("DISK \(Fmt.bytes(map.diskUsed)) used of \(Fmt.bytes(map.diskTotal))  FULL DISK ACCESS \(LensAccess.full ? "yes" : "no")  LOCKED \(map.locked.count)  FOLDERS \(map.sizes.count)  \(Int(Date().timeIntervalSince(started)))s")
    }
}

extension CLI {
    /// `--selftest`: checks that rules saved before modes existed still load with the same behaviour.
    static func selfTest() {
        func rule(_ json: String) -> Rule { try! JSONDecoder().decode(Rule.self, from: Data(json.utf8)) }
        let kind = #""kind":{"simulatorIdle":{"hours":2}}"#
        assert(rule(#"{"name":"a",\#(kind),"dryRun":true}"#).mode == .dryRun)
        assert(rule(#"{"name":"a",\#(kind),"dryRun":false}"#).mode == .auto)
        assert(rule(#"{"name":"a",\#(kind),"mode":"ask","enabled":false}"#).mode == .ask)
        let r = Rule(name: "b", kind: .onBattery, mode: .ask)
        assert(try! JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(r)) == r)
        // A mode only acts when this build has Pro and the license is valid.
        assert(RuleMode.auto.effective(hasPro: false, licensed: true) == .dryRun, "a free build would act")
        assert(RuleMode.ask.effective(hasPro: true, licensed: false) == .dryRun, "acted without a license")
        assert(RuleMode.auto.effective(hasPro: true, licensed: true) == .auto)
        assert(RuleMode.dryRun.effective(hasPro: true, licensed: true) == .dryRun)
        assert(Fmt.hour(19) == "7 PM" && Fmt.hour(0) == "12 AM" && Fmt.hour(12) == "12 PM")

        // The text and fill pairs of the colour roles stay readable (4.5:1 or more).
        typealias Hex = Theme.Hex
        assert(Theme.contrast(Hex.text, Hex.bg) >= 4.5, "text on background")
        assert(Theme.contrast(Hex.secondary, Hex.bg) >= 4.5, "secondary text on background")
        assert(Theme.contrast(Hex.onAccent, Hex.accent) >= 4.5, "white on the orange button")
        assert(Theme.contrast(Hex.accentText, Hex.accentFill) >= 4.5, "orange text on orange tint")
        assert(Theme.contrast(Hex.lilacText, Hex.lilacFill) >= 4.5, "lilac text on lilac tint")
        assert(Theme.contrast(Hex.roseText, Hex.roseFill) >= 4.5, "rose text on rose tint")
        assert(Theme.contrast(Hex.keepText, Hex.tint) >= 4.5, "keep text on neutral tint")
        assert(Theme.contrast(Hex.onAccent, Hex.rose) >= 4.5, "white on the rose button")
        assert(Theme.contrast(Hex.linkText, Hex.glowPeach) >= 4.5, "a link on the peach glow")
        assert(Theme.contrast(Hex.linkText, Hex.glowPink) >= 4.5, "a link on the pink glow")
        // "Merged" and unsaved work share the worktree list, so a warning is rose and never looks like good news.
        let caution = Badge(text: "", style: .warning), gone = Badge(text: "", style: .ended)
        assert(caution.fg == Theme.roseText && caution.bg == Theme.roseFill, "a warning badge isn't rose")
        assert(gone.fg == Theme.amberText && gone.bg == Theme.amberFill, "an ended badge isn't orange")
        // Space Lens writes sizes in secondary text on its moons.
        for fill in [Hex.accentFill, Hex.lilacFill, Hex.moonProject, Hex.moonNeutral, Hex.tint] {
            assert(Theme.contrast(Hex.secondary, fill) >= 4.5, "secondary text on a moon")
        }

        // Activity lists newest first, by day.
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        func logged(_ title: String, _ time: TimeInterval) -> ActivityEntry {
            ActivityEntry(date: Date(timeIntervalSince1970: time), kind: .info, title: title, detail: "")
        }
        let days = ActivityPage.days([logged("old", 1_000), logged("early", 90_000), logged("late", 100_000)], calendar: utc)
        let titles: [[String]] = days.map { $0.entries.map(\.title) }
        assert(titles == [["late", "early"], ["old"]], "activity order: \(titles)")
        let noon = Date(timeIntervalSince1970: 86_400 + 43_200)
        assert(ActivityPage.dayTitle(days[0].id, now: noon, calendar: utc) == "Today")
        assert(ActivityPage.dayTitle(days[1].id, now: noon, calendar: utc) == "Yesterday")

        // The recycle bin says what it saved.
        assert(RecyclePage.savedLine([]) == nil)
        assert(RecyclePage.savedLine([".env"]) == ".env saved")
        assert(RecyclePage.savedLine(["app/.env", "keys.pem"]) == ".env and 1 other file saved")
        assert(RecyclePage.savedLine([".env", "a", "b"]) == ".env and 2 other files saved")
        assert(RecyclePage.savedLine(["dev.sqlite", "keys.pem"]) == "2 files saved")

        // Prefs: every field survives a round trip (catches a field missing from the tolerant decoder) ...
        var full = Prefs()
        full.devFolders = ["/a"]; full.pinnedFolders = ["/b"]; full.protectedPorts = [3000]; full.retentionDays = 3
        full.historyDays = 9; full.actionableAlerts = false; full.budgetWarnings = false
        full.budgetSimulators = 5; full.budgetWorktreeGB = 77; full.rules = [r]; full.onboarded = true
        full.notifyNewSessions = false; full.notifyNewSimulators = false; full.notifyNewWorktrees = false
        full.claudePaneBannerDismissed = true
        full.snoozedUntil = ["x": Date(timeIntervalSince1970: 1000)]
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        let once = try! enc.encode(full)
        assert(try! enc.encode(JSONDecoder().decode(Prefs.self, from: once)) == once, "a Prefs field isn't decoded")
        // ... an old file missing keys keeps what it has, and a rule kind this build doesn't know is skipped.
        let old = try! JSONDecoder().decode(Store.State.self, from: Data(#"""
            {"prefs":{"appearance":"dark","devFolders":["/keep"],"rules":[{"name":"ok",\#(kind)},{"name":"future","kind":{"teleport":{}}}]}}
            """#.utf8))
        assert(old.prefs.devFolders == ["/keep"] && old.prefs.historyDays == 30)
        assert(old.prefs.rules.map(\.name) == ["ok"])

        // A natively installed Claude Code (binary named by version) is still recognised as a live agent.
        let table = ProcessTable()
        func proc(_ exe: String, _ cmd: String) -> Proc {
            Proc(pid: 999_999, ppid: 1, rssBytes: 0, cpu: 0, elapsed: 0, command: cmd, exe: exe, start: 0)
        }
        assert(Scanner.agent(of: proc(Shell.home + "/.local/share/claude/versions/2.1.173", "claude --resume"), table: table) == .claudeCode,
               "native Claude Code wasn't recognised")
        assert(Scanner.agent(of: proc("/usr/bin/python3", "/usr/bin/python3 app.py"), table: table) == nil)
        // Servers the Claude app's preview or the Codex app start have no agent process above them; the app itself is the link.
        func p(_ pid: Int32, _ ppid: Int32, _ exe: String, _ cmd: String = "") -> Proc {
            Proc(pid: pid, ppid: ppid, rssBytes: 0, cpu: 0, elapsed: 0, command: cmd.isEmpty ? exe : cmd, exe: exe, start: 0)
        }
        let codex = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        let fake = ProcessTable([
            p(10, 1, "/Applications/Claude.app/Contents/MacOS/Claude"),
            p(11, 10, "/Applications/Claude.app/Contents/Helpers/disclaimer"), p(12, 11, "/bin/bash"), p(13, 12, "/usr/local/bin/node"),
            p(20, 1, "/Applications/ChatGPT.app/Contents/MacOS/ChatGPT"), p(21, 20, codex, codex + " -c x=1 app-server"),
            p(22, 21, "/usr/local/bin/npm"), p(23, 22, "/usr/local/bin/node"),
            p(30, 1, "/bin/zsh"), p(31, 30, "/usr/local/bin/codex"), p(32, 31, "/usr/local/bin/node"),
            p(40, 1, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"), p(41, 40, "/bin/zsh"), p(42, 41, "/usr/local/bin/node"),
            p(50, 1, "/Applications/Visual Studio Code.app/Contents/MacOS/Code"),
            p(51, 50, "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)"),
            p(52, 51, "/bin/zsh"), p(53, 52, "/usr/local/bin/node"),
            p(60, 1, Shell.home + "/Applications/Antigravity.app/Contents/MacOS/Antigravity"), p(61, 60, "/bin/zsh"), p(62, 61, "/usr/local/bin/node"),
            p(70, 1, Shell.home + "/Applications/Claude.app/Contents/MacOS/Claude"), p(71, 70, "/usr/local/bin/claude")
        ])
        let claudeHost = Scanner.hostApp(13, fake), codexHost = Scanner.hostApp(23, fake)
        assert(claudeHost?.agent == .claudeApp && claudeHost?.pid == 10, "Claude app preview server not linked")
        assert(codexHost?.agent == .codex && codexHost?.pid == 21, "Codex app server not linked")
        assert(Scanner.hostApp(32, fake) == nil, "a terminal Codex CLI is a live agent, not a host app")
        assert(Scanner.hostApp(42, fake) == nil, "a server started in Terminal belongs to no app")
        assert(Scanner.hostApp(53, fake)?.agent == .vscode, "VS Code terminal server not linked to VS Code")
        assert(Scanner.hostApp(62, fake)?.agent == .antigravity, "~/Applications app not matched")
        assert(Scanner.matchesBundle("/Applications/Claude.app/Contents/MacOS/Claude", "Claude.app"))
        assert(!Scanner.matchesBundle("/Applications/Claude.app.bak/Contents/MacOS/Claude", "Claude.app"))
        assert(Scanner.agent(of: proc("/usr/local/bin/opencode", "opencode"), table: table) == .opencode)
        // "copilot" is also the AWS Copilot CLI's command, so the name alone claims nothing: no session, nothing to sweep.
        assert(Scanner.agent(of: proc("/opt/homebrew/bin/copilot", "copilot svc deploy"), table: table) == nil,
               "a process named copilot was claimed")
        assert(Scanner.agent(of: proc("/usr/local/bin/node", "node /usr/local/bin/copilot"), table: table) == nil)
        // Copilot CLI still counts as installed, by its command or its folder.
        let copilot = Agent.copilotCLI.tool
        // ... but Connections must not claim to track it, unlike a tool with a process name or an app.
        assert(!copilot.tracksSessions && Agent.codex.tool.tracksSessions && Agent.antigravity.tool.tracksSessions)
        assert(Integrations.installed(copilot, home: "/Users/t", exists: { $0 == "/Users/t/.copilot" }, which: { _ in nil }))
        assert(Integrations.installed(copilot, home: "/Users/t", exists: { _ in false },
                                      which: { $0 == "copilot" ? "/opt/homebrew/bin/copilot" : nil }))
        assert(Scanner.worktreeFolder(Shell.home + "/conductor/workspaces/app/feat/src")?.1 == .conductor)
        assert(Scanner.worktreeFolder("/w/app/.claude/worktrees/feat/src")?.0 == "/w/app/.claude/worktrees/feat")
        assert(Scanner.agent(of: fake[71]!, table: fake) == .claudeApp, "Claude app in ~/Applications not recognised")
        let plain = Shell.home + "/code/app", inTree = plain + "/.cursor/worktrees/feat/web"
        assert([Agent.vscode, .cursor, .windsurf, .antigravity, .kiro].allSatisfy { !Scanner.countsForSimulatorTiming($0, cwd: plain) },
               "an editor's server would claim a simulator")
        assert([Agent.vscode, .cursor].allSatisfy { Scanner.countsForSimulatorTiming($0, cwd: inTree) },
               "a worktree server stopped protecting its session's simulator")
        assert(!Scanner.countsForSimulatorTiming(.conductor, cwd: plain), "a newly recognised app would claim a simulator")
        assert([Agent.claudeApp, .codex].allSatisfy { Scanner.countsForSimulatorTiming($0, cwd: plain) })
        assert(Scanner.mayGetAppLink(Shell.home + "/code/app") && !Scanner.mayGetAppLink("/") && !Scanner.mayGetAppLink(Shell.home))
        assert(!Scanner.mayGetAppLink(Shell.home + "/Library/Application Support/Code"), "an app's own folder would become a session")
        // A sweep's group rows stand for strongly linked resources only; a weak one is stopped by ticking its own row.
        let swept = [ResourceKind.server, .watcher, .browser, .tunnel].flatMap { k in
            [LinkStrength.strong, .weak].map { l in Resource(id: "\(l) \(k)", kind: k, title: "", detail: "", link: l) }
        }
        assert(AppModel.sweepPick(swept, chosen: ["server", "watcher", "tunnel"]) == swept.filter { $0.link == .strong },
               "a group row selected a weak resource")
        assert(AppModel.sweepPick(swept, chosen: ["weak server"]).map(\.id) == ["weak server"], "a weak resource's own row didn't select it")
        assert(!Scanner.holdsSessionOpen(.vscode, hasStrongLink: true) && Scanner.holdsSessionOpen(.vscode, hasStrongLink: false)
               && Scanner.holdsSessionOpen(.claudeApp, hasStrongLink: true), "an editor's server hid an agent's leftovers")
        // A server run in an editor's terminal is only weakly linked, so an idle session of those isn't finished work.
        func linked(_ state: SessionState, _ link: LinkStrength, pinned: Bool = false) -> Session {
            Session(folder: "/s", project: "s", agent: .vscode, state: state,
                    resources: [Resource(id: "r", kind: .server, title: "", detail: "", link: link)],
                    agentPids: [], pinned: pinned, isWorktree: false)
        }
        let idle = SessionState.idle(since: Date()), ended = SessionState.ended(since: nil)
        assert(!linked(idle, .weak).needsAttention, "an editor terminal's server read as a finished session")
        assert(linked(idle, .strong).needsAttention && linked(ended, .strong).needsAttention && linked(ended, .weak).needsAttention)
        assert(!linked(.active, .strong).needsAttention && !linked(ended, .strong, pinned: true).needsAttention)
        // Space Lens scanning: each gathering moon starts hidden, arrives, and fades; the time tile reads sensibly.
        let s0 = GatherMoons.stage(0), sMid = GatherMoons.stage(0.55), sEnd = GatherMoons.stage(0.999)
        assert(s0.opacity == 0 && s0.travel == 0 && sMid.travel == 1 && sMid.opacity == 1 && sEnd.opacity < 0.01)
        assert(SpaceLensPage.clock(48) == "48s" && SpaceLensPage.clock(125) == "2m 05s")
        assert(SpaceLensPage.timeLeft(elapsed: 3, done: 0.5) == "Working out time left")
        assert(SpaceLensPage.timeLeft(elapsed: 60, done: 0.5) == "About 1 minute left")
        assert(SpaceLensPage.timeLeft(elapsed: 120, done: 0.9) == "Less than a minute left")
        // Folder boundaries: a Docker stack in /app-db doesn't belong to a session in /app.
        assert(Scanner.inside("/s/app", "/s/app") && Scanner.inside("/s/app/api", "/s/app") && !Scanner.inside("/s/app-db", "/s/app"))
        // Space Lens Remove works like a cleaner app: only macOS, other accounts, your home and its standard folders,
        // keys, a project's .git on its own, the Trash, and busy folders are locked. The rest goes with a preview warning.
        let fakeHome = NSTemporaryDirectory() + "lens-\(UUID().uuidString)", fm0 = FileManager.default
        for d in ["Documents", "Library/Caches/x", "Library/Application Support/x", "Library/Mobile Documents/x", "Library/Keychains/x",
                  ".ssh/keys", ".npm/_cacache", ".gradle/caches", ".Trash/old", "code/repo/.git/objects", "code/repo/src",
                  "code/repo/node_modules/x", "code/plain"] {
            try? fm0.createDirectory(atPath: fakeHome + "/" + d, withIntermediateDirectories: true)
        }
        func refused(_ rel: String, busy: [String] = []) -> Bool { Actions.trashRefusal(fakeHome + "/" + rel, home: fakeHome, busy: busy) != nil }
        func warning(_ rel: String) -> String { Actions.trashWarning(fakeHome + "/" + rel, home: fakeHome) ?? "" }
        assert(Actions.trashRefusal("/System/Library", home: fakeHome, busy: []) != nil, "part of macOS was allowed")
        assert(Actions.trashRefusal("/Applications/Utilities", home: fakeHome, busy: []) != nil, "a folder in Applications was allowed")
        assert(Actions.trashRefusal("/Applications/NoSuchApp.app", home: fakeHome, busy: []) == nil, "an app that isn't open was refused")
        assert(Actions.trashRefusal(fakeHome, home: fakeHome, busy: []) != nil, "the home folder itself was allowed")
        assert(refused("Documents") && refused(".ssh") && refused(".ssh/keys") && refused("Library/Keychains/x") && refused(".Trash"),
               "a standard folder, keys or the Trash was allowed")
        assert(refused("code/repo/.git") && refused("code/repo/.git/objects"), "a project's history on its own was allowed")
        assert(refused("code/plain", busy: [fakeHome + "/code/plain/app"]), "a folder something runs in was allowed")
        for rel in ["Library/Caches/x", "Library/Application Support/x", "code", "code/repo", "code/repo/src", "code/repo/node_modules",
                    ".gradle", ".npm", "code/plain", "Documents/notes.txt"] {
            assert(!refused(rel), "\(rel) was refused")
        }
        assert(warning("Library/Caches/x").isEmpty && warning("code/repo/node_modules").isEmpty && warning(".npm").isEmpty
               && warning("Documents/notes.txt").isEmpty, "something safe to clear got a warning")
        assert(warning("Library/Application Support/x").hasPrefix("App data") && warning("Library/Mobile Documents/x").contains("iCloud"))
        assert(warning(".gradle").hasPrefix("Settings") && warning("code/repo/src").hasPrefix("Part of repo"), "a tool folder or project file wasn't flagged")
        assert(warning("code").contains("isn't committed or pushed in repo"), "a folder of projects with unsaved work wasn't flagged")
        assert(Actions.gitRepos(under: fakeHome + "/code").map { ($0 as NSString).lastPathComponent } == ["repo"]
               && Actions.gitRepos(under: fakeHome + "/Documents").isEmpty, "projects under a folder weren't found")
        // Unsaved work: a real clone is clean only once its commit is pushed, and an untracked file makes it unsaved again.
        let git = { (args: [String]) in _ = Shell.run("git", ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"] + args, timeout: 20) }
        git(["init", "-q", "--bare", fakeHome + "/remote.git"]); git(["clone", "-q", fakeHome + "/remote.git", fakeHome + "/clean"])
        fm0.createFile(atPath: fakeHome + "/clean/a.txt", contents: Data("a".utf8))
        git(["-C", fakeHome + "/clean", "add", "."]); git(["-C", fakeHome + "/clean", "commit", "-qm", "a"])
        assert(Actions.hasUnsavedWork(fakeHome + "/clean"), "a commit that isn't pushed counted as saved")
        git(["-C", fakeHome + "/clean", "push", "-q", "origin", "HEAD"])
        assert(!Actions.hasUnsavedWork(fakeHome + "/clean"), "a clean, pushed clone counted as unsaved")
        fm0.createFile(atPath: fakeHome + "/clean/b.txt", contents: Data("b".utf8))
        assert(Actions.hasUnsavedWork(fakeHome + "/clean"), "an untracked file counted as saved")
        // Simulator folders show the device, not the UUID.
        let sim = Device(udid: "ABC-123", name: "iPhone 16 Pro", runtime: "iOS 18.2", booted: false, dataBytes: 0, lastUsed: nil)
        let named = LensStore.named([LensNode(path: "/d/ABC-123", name: "ABC-123", isDir: true, bytes: 1, kind: .appData),
                                     LensNode(path: "/d/other", name: "other", isDir: true, bytes: 1, kind: .appData)], devices: [sim])
        assert(named.map(\.name) == ["iPhone 16 Pro · iOS 18.2", "other"], "a simulator folder kept its UUID name")
        try? fm0.removeItem(atPath: fakeHome)
        // Moons never overlap, and the same sizes always pack the same way.
        let radii: [CGFloat] = (0..<30).map { (i: Int) -> CGFloat in CGFloat((i * 37) % 41 + 4) }.sorted(by: >)
        let pts = Pack.positions(radii, gap: 4)
        for i in 0..<30 { for j in (i + 1)..<30 {
            let apart: CGFloat = hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y)
            let needed: CGFloat = radii[i] + radii[j] + 3.99
            assert(apart >= needed, "moons overlap")
        } }
        assert(Pack.positions(radii, gap: 4) == pts, "packing isn't deterministic")
        // A results dialog folds repeated skips into one line per category and reason, in first-seen order.
        let skips = (1...3).map { "Skipped DerivedData · Runner-\($0): Xcode is open. Quit it first." }
        assert(DialogView.grouped(skips + ["Skipped Caches · Foo: it changed since the scan.", "Docker didn't stop.",
                                           "Couldn't remove a.dmg: denied", "Couldn't remove b.dmg: denied"])
               == ["Skipped 3 DerivedData items: Xcode is open. Quit it first.", "Skipped Caches · Foo: it changed since the scan.",
                   "Docker didn't stop.", "Couldn't remove 2 items: denied"], "repeated skips weren't grouped")
        assert(DialogView.grouped(["Skipped A · x: changed", "Skipped B · y: changed"]).count == 2, "different categories were merged")
        // A preview scrolls once it's long, or once enough rows are tall with warnings to push the buttons off screen.
        func rows(_ n: Int, warned: Int) -> [DialogItem] {
            (0..<n).map { DialogItem(id: "\($0)", label: "", warning: $0 < warned ? "w" : nil) }
        }
        assert(DialogView.scrolls(rows(7, warned: 0)) && !DialogView.scrolls(rows(6, warned: 3)))
        assert(DialogView.scrolls(rows(4, warned: 4)), "warned rows would push Cancel and Run now off screen")
        // The sidebar: Home stands where the three overview pages stood.
        assert(Page.sections.map(\.0) == ["Overview", "Clean up", "Automate", "Trust"])
        assert(Page.sections.flatMap(\.1) == [.home, .mac, .storage, .recycle, .autopilot, .connections, .safety, .activity])
        assert(Page(rawValue: "sessions") == nil && Page(rawValue: "ports") == nil && Page(rawValue: "resources") == nil)
        // The storage bar: sizes as Finder writes them, "low" under 10% free, and never a freeable part bigger than
        // what's used or below zero. Before the volume is read it shows no numbers at all.
        let gb: Int64 = 1_000_000_000
        assert(StorageBar.caption(total: 994 * gb, free: 291 * gb, freeable: 186 * gb) == "703 GB used · 186 GB can be freed")
        assert(StorageBar.caption(total: 994 * gb, free: 291 * gb, freeable: 0) == "703 GB used")
        assert(StorageBar.isLow(total: 994 * gb, free: 90 * gb) && !StorageBar.isLow(total: 994 * gb, free: 291 * gb))
        assert(StorageBar.caption(total: 994 * gb, free: 291 * gb, freeable: 900 * gb) == "703 GB used · 703 GB can be freed")
        assert(StorageBar.caption(total: 994 * gb, free: 291 * gb, freeable: -gb) == "703 GB used")
        assert(StorageBar.caption(total: 0, free: 0, freeable: 5 * gb) == "Checking space…" && !StorageBar.isLow(total: 0, free: 0))
        // Every screen counts ports from one list: Docker stacks' ports included, each port once, sorted by first port.
        var ws = Workspace()
        ws.unattached = [Resource(id: "stack:db", kind: .stack, title: "db stack", detail: "", ports: [5431, 8080]),
                         Resource(id: "srv", kind: .server, title: "Vite :3101", detail: "", ports: [3101]),
                         Resource(id: "dup", kind: .server, title: "Node :3101", detail: "", ports: [3101]),
                         Resource(id: "sim:1", kind: .simulator, title: "iPhone", detail: "")]
        assert(ws.openPorts == [3101, 5431, 8080], "a Docker port or a shared port was miscounted")
        assert(ws.portResources.map(\.id) == ["srv", "dup", "stack:db"], "port list isn't every resource with a port, by port")
        // Removing the hook takes only SpawnSweep's entry; another tool's hook in the same group stays.
        let other: [String: Any] = ["type": "command", "command": "/usr/local/bin/notify --done"]
        let groups: [[String: Any]] = [["hooks": [["type": "command", "command": Integrations.hookCommand], other]],
                                       ["hooks": [["type": "command", "command": Integrations.hookCommand]]]]
        let left = Integrations.withoutOurHook(groups)
        assert(left.count == 1 && ((left[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "/usr/local/bin/notify --done",
               "another tool's hook was removed")
        // Installed tools: one app, command or home folder is enough, and Antigravity's ~/.gemini isn't Gemini CLI.
        let toolHome = "/Users/t"
        func on(_ paths: Set<String>) -> [Agent] {
            AgentCatalog.tools.filter { $0 != .claude && Integrations.installed($0.tool, home: toolHome, exists: { paths.contains($0) }, which: { _ in nil }) }
        }
        assert(on(["/Users/t/.gemini/antigravity"]) == [.antigravity], "Antigravity's folder made Gemini CLI look installed")
        assert(on(["/Users/t/Applications/Visual Studio Code.app"]) == [.vscode])
        assert(on(["/Applications/Claude.app"]) == [.claudeApp])
        assert(on([]).isEmpty)
        assert(Integrations.installed(Agent.aider.tool, home: toolHome, exists: { _ in false }, which: { $0 == "aider" ? "/bin/aider" : nil }),
               "a command on PATH didn't count")
        assert(!Integrations.installed(Agent.claude.tool, home: toolHome, exists: { _ in true }, which: { $0 }), "Claude worktrees read as a tool")
        assert(Integrations.appPath(Agent.cursor.tool, home: toolHome, exists: { $0.hasPrefix(toolHome) }) == "/Users/t/Applications/Cursor.app",
               "an app in ~/Applications can't be opened")
        assert(ConnectionsPage.listed(installed: []) == [.claudeCode, .claudeApp, .codex, .cursor, .gemini])
        assert(ConnectionsPage.listed(installed: [.vscode, .aider]) == [.claudeCode, .claudeApp, .codex, .cursor, .vscode, .gemini, .aider])
        assert(Integrations.mcpCommandText(for: .aider).hasSuffix(" --mcp"))
        assert(Integrations.mcpCommand == "claude mcp add --scope user spawnsweep -- \(Shell.quote(Integrations.executablePath)) --mcp")
        // VS Code takes the server as one JSON argument: it has to come out of a real shell intact, whatever the path holds.
        for exe in [Integrations.executablePath, #"/Users/t/Sam's "Apps" $HOME `x` \n {exe} {json}/SpawnSweep"#] {
            let command = Integrations.mcpCommandText(for: .vscode, exe: exe), start = "code --add-mcp "
            assert(command.hasPrefix(start))
            let printed = Shell.run("/bin/sh", ["-c", "printf %s " + command.dropFirst(start.count)]).out
            let server = (try? JSONSerialization.jsonObject(with: Data(printed.utf8))) as? [String: Any]
            assert(server?["command"] as? String == exe && server?["name"] as? String == "spawnsweep" && server?["args"] as? [String] == ["--mcp"],
                   "VS Code's server definition didn't survive the shell")
        }
        // Licensing: weekly re-check, two weeks of offline grace, and how Dodo's answers are read.
        let day: TimeInterval = 86400, now = Date()
        func rec(validated: Double, checked: Double) -> License.Record {
            License.Record(key: "k-1234", instanceID: "lki_1", environment: License.environment, email: nil,
                           activatedAt: now.addingTimeInterval(-60 * day),
                           lastValidated: now.addingTimeInterval(-validated * day), lastChecked: now.addingTimeInterval(-checked * day))
        }
        assert(!License.isPro(nil, now: now))
        assert(License.isPro(rec(validated: 1, checked: 1), now: now))
        assert(License.isPro(rec(validated: 20, checked: 0.5), now: now), "offline grace ended too early")
        assert(!License.isPro(rec(validated: 22, checked: 0.5), now: now), "Pro outlived the offline grace")
        var elsewhere = rec(validated: 1, checked: 1)
        elsewhere.environment = License.environment == License.Environment.test ? .live : .test
        assert(!License.isPro(elsewhere, now: now), "a key from the other Dodo environment unlocked Pro")
        assert(!License.needsCheck(rec(validated: 3, checked: 3), now: now))
        assert(License.needsCheck(rec(validated: 8, checked: 2), now: now))
        assert(!License.needsCheck(rec(validated: 8, checked: 0.1), now: now), "retried more than once a day while offline")
        assert(License.verdict(status: 200, body: Data(#"{"valid":true}"#.utf8)) == .valid)
        assert(License.verdict(status: 200, body: Data(#"{"valid":false}"#.utf8)) == .invalid)
        assert(License.verdict(status: 404, body: nil) == .invalid)
        assert(License.verdict(status: 503, body: nil) == .unreachable, "a Dodo outage would have removed Pro")
        assert(License.verdict(status: nil, body: nil) == .unreachable, "being offline would have removed Pro")
        assert(License.verdict(status: 200, body: Data("<html>".utf8)) == .unreachable)
        let act = try! JSONDecoder().decode(License.Activation.self, from: Data(#"""
            {"id":"lki_9","business_id":"b","name":"Mac","license_key_id":"lk","created_at":"2026-10-29T10:00:00Z",
             "product":{"product_id":"p"},"customer":{"customer_id":"c","name":"Sam","email":"sam@example.com"}}
            """#.utf8))
        assert(act.id == "lki_9" && act.customer?.email == "sam@example.com")
        assert(License.activationError(status: 422).contains("maximum"))
        // A key copied from an email or web page often ends in line breaks; a one-line field would show only the empty last line.
        assert(License.cleanKey("ABCD-1234-EF\n\n") == "ABCD-1234-EF", "line breaks kept in a pasted key")
        assert(License.cleanKey(" ab cd\t\r\n") == "abcd")

        // Start notifications: the first scan is quiet, a newcomer waits out the settle time, and a key that goes away
        // is announced again when it comes back. Something seen in only one scan never is.
        var seen = Arrivals()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
        assert(seen.update(["a", "b"], at: at(0)).isEmpty, "the first scan announced what was already running")
        assert(seen.update(["a", "b", "c"], at: at(8)).isEmpty, "announced before the settle time")
        assert(seen.update(["a", "b", "c"], at: at(10)).isEmpty, "a rescan inside the settle time announced")
        assert(seen.update(["a", "b", "c"], at: at(16)) == ["c"], "a settled newcomer wasn't announced")
        assert(seen.update(["a", "b", "c"], at: at(24)).isEmpty, "announced twice")
        assert(seen.update(["a", "b", "x"], at: at(32)).isEmpty && seen.update(["a", "b"], at: at(40)).isEmpty,
               "something seen in one scan only was announced")
        _ = seen.update(["a", "b", "c"], at: at(48))
        assert(seen.update(["a", "b", "c"], at: at(56)) == ["c"], "a restart wasn't announced")

        Edition.pro?.selfTest()
        AgentCatalog.selfTest()
        DiskScanner.selfTestWorktrees()
        selfTestScanJSON()
        selfTestHome()
        print("selftest OK")
    }
}

extension CLI {
    /// Home's two lists, and the sweep behind "Stop All Idle", which has to stop exactly what Idle lists.
    static func selfTestHome() {
        let gb: Int64 = 1_000_000_000
        func server(_ id: String, _ ports: [Int], _ memory: Int64, link: LinkStrength = .strong, protected: Bool = false) -> Resource {
            Resource(id: id, kind: .server, title: "Node server :\(ports[0])", detail: "node", ports: ports, memoryBytes: memory,
                     link: link, protected: protected)
        }
        func session(_ project: String, _ agent: Agent, _ state: SessionState, _ resources: [Resource], pinned: Bool = false) -> Session {
            Session(folder: "/w/" + project, project: project, agent: agent, state: state, resources: resources, agentPids: [],
                    pinned: pinned, isWorktree: false)
        }
        func device(_ udid: String, bootedMinutes: Double = 180) -> Device {
            var d = Device(udid: udid, name: "iPhone 16", runtime: "iOS 26.0", booted: true, dataBytes: 0, lastUsed: nil)
            d.bootedAt = Date(timeIntervalSinceNow: -bootedMinutes * 60 - 5)
            return d
        }
        func simulator(_ udid: String) -> Resource {
            Resource(id: "sim:\(udid)", kind: .simulator, title: "iPhone 16 · iOS 26.0", detail: "Booted", memoryBytes: gb, udid: udid)
        }
        /// The ids a row stands for, by the same function the view reads them with.
        func listed(_ row: HomeRow, _ ws: Workspace, idle: Bool) -> [String] {
            HomeSections.resources(of: row, idle: idle, in: ws).map(\.id)
        }
        /// Every id the two lists show between them, repeats included.
        func shown(_ ws: Workspace, _ idleSims: [Device]) -> [String] {
            let home = HomeSections.split(ws, finished: ws.sessions.filter(\.isFinished), idleSims: idleSims)
            return (home.running.flatMap { listed($0, ws, idle: false) } + home.idle.flatMap { listed($0, ws, idle: true) }).sorted()
        }
        let ended = SessionState.ended(since: Date(timeIntervalSinceNow: -7200)), open = SessionState.idle(since: Date())
        let decize = session("decize-webapp", .claudeCode, .active, [server("d", [3000], 2 * gb)])
        let codex = session("fittworks-react", .codex, ended, [server("c", [5173], gb)])
        let editor = session("lp-site", .antigravity, open, [server("e", [4321], 600_000_000, link: .weak)])
        let node = server("n", [8080, 8081, 8082], 300_000_000)
        let sim = device("S1")
        // As the scanner files it: a booted simulator no session owns is in `devices` and in `unattached`.
        let ws = Workspace(sessions: [codex, decize, editor], unattached: [node, simulator("S1")], devices: [sim], scannedAt: Date())

        let (scanned, running, idle) = HomeSections.split(ws, finished: [codex], idleSims: [sim])
        assert(scanned)
        assert(running.map(\.title) == ["decize-webapp", "lp-site", "Not tied to a session"], "running: \(running.map(\.title))")
        assert(idle.map(\.title).contains("fittworks-react") && idle.contains { if case .device = $0.kind { return true }; return false })
        assert(!idle.contains { $0.title == "lp-site" }, "an editor-hosted server went Idle while the editor is open")
        assert(running.first { $0.title == "Not tied to a session" }!.visibleChips == [":8080", ":8081", "+1"])
        assert(HomeSections.split(Workspace(), finished: [], idleSims: []).scanned == false)
        assert(shown(ws, [sim]) == ws.allResources.map(\.id).sorted(), "listed: \(shown(ws, [sim]))")
        assert(idle.contains { listed($0, ws, idle: true) == ["sim:S1"] }, "the idle simulator isn't under Idle")
        let simDetail: String = idle.first { $0.id == "device:S1" }?.detail ?? ""
        assert(simDetail == "Booted 3h 0m ago, not tied to a session", "idle simulator row claims too much: \(simDetail)")
        assert(running[1].detail == "Antigravity · Editor open", "editor row: \(running[1].detail)")
        assert(running[1].live)
        assert(HomeRow.capped([":1", ":2"]) == [":1", ":2"])

        // Nothing but Idle's rows is swept: not an open session, a pinned one, a protected port or an owned simulator.
        let waiting = session("idle-open", .claudeCode, open,
                              [server("w", [4000], gb), server("ww", [4001], gb, link: .weak), simulator("S3")])
        let pinned = session("pinned", .codex, ended, [server("p", [4100], gb)], pinned: true)
        let mixed = session("mixed", .codex, ended, [server("m", [4200], 400_000_000), server("kept", [5432], gb, protected: true),
                                                     server("named", [4201], gb, link: .weak), simulator("S2")])
        var full = ws
        full.sessions += [waiting, pinned, mixed]
        full.devices += [device("S2"), device("S3")]
        let finished = full.sessions.filter(\.isFinished)
        let lists = HomeSections.split(full, finished: finished, idleSims: full.devices)
        let set = HomeSections.idleSet(full, finished: finished, idleSims: full.devices)
        let spec = AppModel.sweepDialog(set)
        let ticked = Set(spec.items.filter(\.checked).map(\.id))
        let stopped = AppModel.sweepPick(set.all, chosen: ticked).map(\.id).sorted()
        assert(stopped == lists.idle.flatMap { listed($0, full, idle: true) }.sorted(), "the sweep and Idle disagree: \(stopped)")
        assert(stopped == ["c", "m", "sim:S1", "sim:S2"], "swept: \(stopped)")
        assert(Set(set.all.map(\.id)).isDisjoint(with: ["d", "e", "n", "w", "ww", "p", "kept", "sim:S3"]),
               "the sweep could stop something that isn't idle")
        assert(spec.title == "Put away 2 sessions and 1 idle simulator?", "sweep title: \(spec.title)")
        assert(spec.action != nil)
        let order: [String] = lists.running.map(\.title)
        assert(order == ["decize-webapp", "pinned", "idle-open", "mixed", "lp-site", "Not tied to a session"],
               "active, then pinned, then by memory: \(order)")
        let mixedRow = lists.idle.first { $0.title == "mixed" }!
        let mixedBytes: Int64 = gb + 400_000_000
        assert(mixedRow.chips == [":4200", "iPhone 16"], "an idle row lists more than it stops: \(mixedRow.chips)")
        assert(mixedRow.memoryBytes == mixedBytes)
        assert(mixedRow.detail.hasSuffix("2 more stay running"), "kept resources aren't mentioned: \(mixedRow.detail)")
        assert(shown(full, full.devices) == full.allResources.map(\.id).sorted(), "listed: \(shown(full, full.devices))")

        // An agent's leftover beside a server in a code editor's terminal, and one beside a protected port: the scanner
        // calls such a session ended, yet what a sweep leaves has to stay under Running now.
        let beside = session("beside-editor", .codex, ended, [server("left", [6001], gb), server("term", [6002], 500_000_000, link: .weak)])
        let guarded = session("beside-protected", .codex, ended,
                              [server("gone", [6101], gb), server("db", [6102], 200_000_000, protected: true)])
        let leftovers = Workspace(sessions: [beside, guarded], scannedAt: Date())
        let both = HomeSections.split(leftovers, finished: leftovers.sessions, idleSims: [])
        let everything: [String] = shown(leftovers, [])
        assert(everything == ["db", "gone", "left", "term"], "something running is missing from Home or listed twice: \(everything)")
        let term = both.running.first { $0.id == "kept:/w/beside-editor" }
        assert(term?.chips == [":6002"], "the editor's server has no row under Running now")
        assert(term?.memoryBytes == 500_000_000, "its memory isn't counted")
        assert(term?.live == false)
        let db = both.running.first { $0.id == "kept:/w/beside-protected" }
        assert(db?.chips == [":6102"], "the protected port left Home")
        let guardedRow: [Bool] = db.map { HomeSections.resources(of: $0, idle: false, in: leftovers).map(\.protected) } ?? []
        assert(guardedRow == [true], "its row wouldn't show Protected: \(guardedRow)")
        assert(both.idle.map(\.chips).sorted { $0[0] < $1[0] } == [[":6001"], [":6101"]], "an idle row lists what a sweep leaves")

        // With only simulators idle the sweep still acts, and says what it will do.
        let simsOnly = AppModel.sweepDialog(HomeSections.idleSet(ws, finished: [], idleSims: [sim]))
        assert(simsOnly.action != nil, "nothing to confirm with only simulators idle")
        assert(simsOnly.title == "Shut down 1 idle simulator?", "sims only: \(simsOnly.title)")
        assert(simsOnly.items.map(\.id) == ["sim:S1"])
        assert(simsOnly.items[0].checked)
        let nothing = AppModel.sweepDialog(HomeSections.idleSet(ws, finished: [], idleSims: []))
        assert(nothing.action == nil)
        assert(nothing.items.isEmpty)

        // A simulator no session owns is ticked only when nothing says it may be in use.
        let now = Date()
        func hold(_ minutes: Double?, agents: Bool = false) -> String? {
            var d = device("S9")
            d.bootedAt = minutes.map { now.addingTimeInterval(-$0 * 60) }
            return HomeSections.holdReason(d, agentsRunning: agents, now: now)
        }
        assert(hold(180) == nil)
        assert(hold(180, agents: true) == "an agent is running")
        assert(hold(1) == "booted 1 minute ago")
        assert(hold(29.5) == "booted 29 minutes ago")
        assert(hold(30) == nil)
        assert(hold(nil) == "boot time unknown", "an unknown boot time counted as old")

        // Held while an agent runs: listed as idle, offered unticked, and every word stays true with nothing ticked.
        var busy = ws
        busy.agentRunning = true
        let heldSet = HomeSections.idleSet(busy, finished: [], idleSims: [sim])
        let held = AppModel.sweepDialog(heldSet)
        assert(HomeSections.split(busy, finished: [], idleSims: [sim]).idle.count == 1, "a held simulator left Idle")
        assert(heldSet.resources.isEmpty, "the menu bar would count a simulator the preview leaves unticked")
        assert(held.items.map(\.checked) == [false], "ticked while an agent runs")
        assert(held.items.map(\.detail) == ["an agent is running"])
        assert(held.title == "Choose what to shut down", "nothing ticked: \(held.title)")
        assert(held.subtitle.hasPrefix("Nothing is ticked"), "nothing ticked: \(held.subtitle)")
        assert(held.confirmTitle == "Shut Down", "nothing ticked: \(held.confirmTitle)")
        assert(held.activityTitle == "End-of-day sweep", "nothing ticked: \(held.activityTitle ?? "")")
        assert(held.action != nil, "a held simulator can't be ticked and shut down")
        assert(AppModel.sweepPick(heldSet.all, chosen: ["sim:S1"]).map(\.id) == ["sim:S1"], "ticking it would do nothing")

        // Any agent process holds that simulator, going by the scanner's own pass over the process table. One that makes
        // no session (in the home folder, or the Codex app's app-server) may still be the one driving it.
        func look(_ exe: String, _ command: String, in cwd: String) -> (folders: Int, hold: String?) {
            let p = Proc(pid: 7, ppid: 1, rssBytes: 0, cpu: 0, elapsed: 0, command: command, exe: exe, start: 0)
            let live = Scanner.liveAgents(ProcessTable([p], cwds: [7: cwd]))
            var seen = ws
            seen.agentRunning = live.any
            let found = HomeSections.idleSet(seen.applying(Prefs()), finished: [], idleSims: [sim])
            return (live.folders.count, found.simulators.first?.hold)
        }
        let atHome = look("/usr/local/bin/claude", "claude", in: Shell.home)
        assert(atHome.hold == "an agent is running", "an agent in the home folder doesn't hold the simulator")
        assert(atHome.folders == 0, "an agent in the home folder got a session folder")
        let appServer = look("/Applications/ChatGPT.app/Contents/Resources/codex", "codex app-server", in: "/")
        assert(appServer.hold == "an agent is running", "the Codex app-server doesn't hold the simulator")
        let tree = Shell.home + "/code/app/.claude/worktrees/feat"
        assert(look("/usr/local/bin/codex", "codex app-server", in: tree).folders == 0, "the Codex app-server got a session folder")
        let noAgent = look("/usr/local/bin/node", "node server.js", in: tree)
        assert(noAgent.hold == nil && noAgent.folders == 0, "held with no agent process: \(noAgent)")
        let inTree = look("/usr/local/bin/claude", "claude", in: tree)
        assert(inTree.hold == "an agent is running" && inTree.folders == 1, "a worktree agent: \(inTree)")

        // Something ticked and something held: the words count only what is ticked.
        let part = AppModel.sweepDialog(HomeSections.idleSet(busy, finished: [codex], idleSims: [sim]))
        assert(part.title == "Put away 1 session?", "session and held simulator: \(part.title)")
        assert(part.confirmTitle == "Stop Ticked", "session and held simulator: \(part.confirmTitle)")
        assert(part.activityTitle == "End-of-day sweep", "session and held simulator: \(part.activityTitle ?? "")")
        var two = ws
        two.unattached.append(simulator("S4"))
        let some = AppModel.sweepDialog(HomeSections.idleSet(two, finished: [], idleSims: [sim, device("S4", bootedMinutes: 5)]))
        assert(some.items.map(\.checked) == [true, false], "a simulator booted minutes ago is ticked")
        assert(some.items.map(\.detail) == ["1 device", "booted 5 minutes ago"])
        assert(some.title == "Shut down 1 idle simulator?", "one of two held: \(some.title)")
        assert(some.activityTitle == "End-of-day sweep", "one of two held: \(some.activityTitle ?? "")")

        // A pin or a protected port counts at once, without waiting for the next scan.
        var prefs = Prefs()
        prefs.protectedPorts = [5173]
        prefs.pinnedFolders = ["/w/mixed", "/w/pinned"]
        assert(full.applying(prefs).sessions.filter(\.isFinished).isEmpty, "a just-protected port or pinned session could be swept")

        // Close session never offers a protected port, and leaves weak links unticked.
        let close = AppModel.closeItems(mixed)
        let offered: [String] = close.map(\.id), checks: [Bool] = close.map(\.checked)
        assert(offered == ["m", "named", "sim:S2"], "close offers: \(offered)")
        assert(checks == [true, false, true])

        // Close session refuses a pinned or an active session, whichever screen asks.
        let refused = AppModel.closeDialog(pinned)
        assert(refused.action == nil, "Close session would stop a pinned session")
        assert(refused.confirmTitle == "OK", "a pinned session: \(refused.confirmTitle)")
        let reason: String = refused.warning ?? ""
        assert(reason.hasPrefix("pinned is pinned, so it stays running."), "a pinned session: \(reason)")
        let working = AppModel.closeDialog(decize)
        assert(working.action == nil, "Close session would stop an active session")
        assert(working.warning == "This session is active. Close it in Claude Code first.")
        assert(AppModel.closeDialog(codex).action != nil, "an ended session can't be closed")

        // The menu bar popover: at most three of Home's rows, running first, with one place kept for Idle.
        func rows(_ n: Int, _ tag: String) -> [HomeRow] {
            (0..<n).map { HomeRow(id: tag + String($0), title: tag, detail: "", who: "", symbol: "moon", chips: [], memoryBytes: 0,
                                  live: false, kind: .session(tag)) }
        }
        func picks(_ running: Int, _ idle: Int) -> [String] {
            HomeSections.popoverLines(running: rows(running, "r"), idle: rows(idle, "i")).map(\.row.id)
        }
        assert(picks(3, 3) == ["r0", "r1", "i0"], "popover lines: \(picks(3, 3))")
        assert(picks(1, 4) == ["r0", "i0", "i1"], "popover lines: \(picks(1, 4))")
        assert(picks(0, 4) == ["i0", "i1", "i2"], "popover lines: \(picks(0, 4))")
        assert(picks(5, 0) == ["r0", "r1", "r2"], "popover lines: \(picks(5, 0))")
        assert(picks(0, 0).isEmpty)
        let marked: [Bool] = HomeSections.popoverLines(running: rows(3, "r"), idle: rows(3, "i")).map(\.idle)
        assert(marked == [false, false, true], "a running line would offer Stop: \(marked)")

        // Each line says who and what in a few words, and the figures are Home's.
        let briefs: [String] = running.map { $0.brief() }
        assert(briefs == ["Claude Code · :3000", "Antigravity · :4321", "Node server · :8080 · :8081 · +1"], "running: \(briefs)")
        let idleBriefs: [String] = idle.map { $0.brief() }
        assert(idleBriefs == ["Booted 3h 0m ago · iOS 26.0", "Codex ended · :5173"], "idle: \(idleBriefs)")
        let keptBrief: String = term?.brief() ?? ""
        assert(keptBrief == "Codex ended, stays running · :6002", "kept: \(keptBrief)")
        let narrow: String = running[2].brief(chips: 1)
        assert(narrow == "Node server · :8080 · +2", "a line too long for the popover: \(narrow)")
        func figures(_ scanned: Bool, _ running: Int, _ idle: Int, _ freeable: Int64, _ measured: Bool) -> [String] {
            HomeSections.popoverStats(scanned: scanned, running: running, idle: idle, freeable: freeable, measured: measured).map(\.value)
        }
        let labels: [String] = HomeSections.popoverStats(scanned: true, running: 0, idle: 0, freeable: 0, measured: true).map(\.label)
        assert(labels == ["Running", "Idle", "Can be freed"], "popover labels: \(labels)")
        assert(figures(true, 3, 2, 186 * gb, true) == ["3", "2", "186 GB"])
        assert(figures(false, 0, 0, 0, false) == ["…", "…", "…"], "a zero shown before anything was measured")
        assert(figures(true, 0, 0, 0, true) == ["0", "0", "0 MB"])
        assert(figures(true, 1, 0, 5 * gb, false) == ["1", "0", "5.0 GB"], "what the first disk scan has found is hidden")

        // Protected means no Stop, on Home and in the popover alike.
        func isOff(_ row: HomeRow?, _ ws: Workspace, _ ports: [Int]) -> Bool? {
            row.map { HomeSections.isProtected(HomeSections.resources(of: $0, idle: false, in: ws), of: $0, in: ws, ports: ports) }
        }
        assert(isOff(lists.running.first { $0.title == "pinned" }, full, []) == true, "a pinned session offers Stop")
        assert(isOff(db, leftovers, [6102]) == true, "a protected port offers Stop")
        assert(isOff(running.first, ws, [6102]) == false)

        // A narrow Ports tile shows one port and still says how many more.
        assert(HomeRow.capped([":1", ":2", ":3"], 1) == [":1", "+2"])
        assert(HomeRow.capped([":1"], 1) == [":1"])
    }
}
