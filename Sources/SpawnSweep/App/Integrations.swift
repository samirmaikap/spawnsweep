import Foundation

/// Agent connections: detection, the Claude Code session-end hook, and the MCP server config.
enum Integrations {
    static let home = Shell.home

    /// Path of this binary, used in hook and MCP commands.
    static var executablePath: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    static var hookCommand: String { "\(Shell.quote(executablePath)) --session-end" }
    static var mcpCommand: String { mcpCommandText(for: .claudeCode) }

    /// What gets merged into ~/.claude/settings.json.
    static var hookSnippet: String {
        """
        "hooks": {
          "SessionEnd": [
            { "hooks": [ { "type": "command", "command": "\(hookCommand.replacingOccurrences(of: "\"", with: "\\\""))" } ] }
          ]
        }
        """
    }

    enum Status: Equatable { case connected(String), available(String), notFound }

    static func status(of agent: Agent) -> Status {
        let fm = FileManager.default
        switch agent {
        case .claudeCode:
            if claudeHookInstalled() { return .connected("Session-end hook installed") }
            return fm.fileExists(atPath: home + "/.claude") ? .available("Session-end hook available") : .notFound
        case .codex, .gemini, .aider:
            return isInstalled(agent) ? .connected("Session tracking enabled") : .notFound
        case .cursor:
            return isInstalled(agent) ? .available("Workspace tracking available") : .notFound
        case .claudeApp:
            return isInstalled(agent) ? .connected("Merged worktrees can be recycled here") : .notFound
        default:
            guard isInstalled(agent) else { return .notFound }
            return .available(agent.tool.tracksSessions ? "Sessions and servers are tracked" : "Installed. Its sessions aren't tracked")
        }
    }

    static var claudeSettingsPath: String { home + "/.claude/settings.json" }

    static func claudeHookInstalled() -> Bool {
        guard let s = try? String(contentsOfFile: claudeSettingsPath, encoding: .utf8) else { return false }
        return s.contains("--session-end") && s.contains("SessionEnd")
    }

    /// Adds the SessionEnd hook to ~/.claude/settings.json, keeping everything else. Writes a .bak first.
    static func installClaudeHook() throws -> String {
        try editClaudeSettings { end in
            end = withoutOurHook(end)
            end.append(["hooks": [["type": "command", "command": hookCommand]]])
        }
    }

    static func removeClaudeHook() throws {
        _ = try editClaudeSettings { end in end = withoutOurHook(end) }
    }

    /// Only SpawnSweep's own entry goes; other tools' hooks, even in the same group, stay.
    static func withoutOurHook(_ groups: [[String: Any]]) -> [[String: Any]] {
        func ours(_ h: [String: Any]) -> Bool {
            guard let c = h["command"] as? String else { return false }
            return c == hookCommand || (c.contains("--session-end") && c.contains("SpawnSweep"))
        }
        return groups.compactMap { group in
            guard let hs = group["hooks"] as? [[String: Any]] else { return group }
            let kept = hs.filter { !ours($0) }
            if kept.count == hs.count { return group }
            if kept.isEmpty { return nil }
            var g = group; g["hooks"] = kept; return g
        }
    }

    /// Reads settings.json, changes only hooks.SessionEnd, and writes it back through any symlink with its
    /// permissions kept. Leaves the file alone if it, `hooks` or `SessionEnd` isn't the shape it expects.
    private static func editClaudeSettings(_ change: (inout [[String: Any]]) -> Void) throws -> String {
        let fm = FileManager.default
        let target = URL(fileURLWithPath: claudeSettingsPath).resolvingSymlinksInPath()
        let refuse = { (why: String) in NSError(domain: "SpawnSweep", code: 1, userInfo: [NSLocalizedDescriptionKey: why + " It was left alone."]) }
        var json: [String: Any] = [:]
        var perms: Any?
        if let data = fm.contents(atPath: target.path) {
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw refuse("settings.json isn't a JSON object.") }
            json = obj
            perms = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions]
            try? fm.removeItem(atPath: claudeSettingsPath + ".bak")
            try fm.copyItem(atPath: target.path, toPath: claudeSettingsPath + ".bak")
        }
        if json["hooks"] != nil && !(json["hooks"] is [String: Any]) { throw refuse("settings.json has hooks in a shape SpawnSweep doesn't know.") }
        var hooks = json["hooks"] as? [String: Any] ?? [:]
        if hooks["SessionEnd"] != nil && !(hooks["SessionEnd"] is [[String: Any]]) { throw refuse("settings.json has SessionEnd hooks in a shape SpawnSweep doesn't know.") }
        var end = hooks["SessionEnd"] as? [[String: Any]] ?? []
        change(&end)
        hooks["SessionEnd"] = end.isEmpty ? nil : end
        json["hooks"] = hooks.isEmpty ? nil : hooks
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let out = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: target, options: .atomic)
        if let perms { try? fm.setAttributes([.posixPermissions: perms], ofItemAtPath: target.path) }
        return claudeSettingsPath + ".bak"
    }

    static func mcpConfigured() -> Bool {
        guard let s = try? String(contentsOfFile: home + "/.claude.json", encoding: .utf8) else { return false }
        return s.contains("\"spawnsweep\"")
    }

    /// Registers the MCP server with Claude Code's CLI, if it's installed.
    static func addMCPToClaudeCode() -> Shell.Result {
        guard Shell.which("claude") != nil else { return Shell.Result(code: 127, out: "", err: "The claude command isn't on this Mac's PATH. Copy the command and run it in a terminal.") }
        return Shell.run("claude", ["mcp", "add", "--scope", "user", "spawnsweep", "--", executablePath, "--mcp"], timeout: 30)
    }

    // MARK: - Claude Code pane plugin (claude-plugin/ in this repo)

    static let paneMarketplace = "samirmaikap/spawnsweep"
    /// Claude Code or the Claude app is on this Mac, so offering the pane makes sense.
    static var claudeOnThisMac: Bool {
        FileManager.default.fileExists(atPath: home + "/.claude") || appPath(Agent.claudeApp.tool) != nil
    }
    static let panePlugin = "spawnsweep@spawnsweep"
    static var paneCommands: String {
        "claude plugin marketplace add \(paneMarketplace)\nclaude plugin install \(panePlugin) --scope user"
    }

    /// Whether Claude Code's user settings have the pane plugin turned on, so a switch flipped in Claude's
    /// /plugin menu shows here too.
    static func panePluginEnabled() -> Bool {
        guard let data = FileManager.default.contents(atPath: claudeSettingsPath),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let plugins = json["enabledPlugins"] as? [String: Any] else { return false }
        return plugins[panePlugin] as? Bool == true
    }

    /// On: adds the marketplace and installs the plugin at user scope. Both are safe to repeat, and installing
    /// a disabled plugin turns it back on. Off: disables it, keeping it installed so on is quick.
    static func setPanePlugin(on: Bool) -> Shell.Result {
        guard Shell.which("claude") != nil else { return Shell.Result(code: 127, out: "", err: "The claude command isn't on this Mac's PATH. Copy the commands and run them in a terminal.") }
        if !on { return Shell.run("claude", ["plugin", "disable", panePlugin, "--scope", "user"], timeout: 60) }
        let added = Shell.run("claude", ["plugin", "marketplace", "add", paneMarketplace], timeout: 120)
        guard added.ok else { return added }
        return Shell.run("claude", ["plugin", "install", panePlugin, "--scope", "user"], timeout: 120)
    }

    // MARK: - Installed tools

    /// Where the tool's app is: /Applications, or the home folder's own Applications.
    static func appPath(_ t: AgentTool, home: String = Shell.home,
                        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String? {
        t.appBundles.flatMap { ["/Applications/\($0)", "\(home)/Applications/\($0)"] }.first(where: exists)
    }

    /// One sign is enough: the tool's app, one of its commands, or one of its folders under home.
    static func installed(_ t: AgentTool, home: String, exists: (String) -> Bool, which: (String) -> String?) -> Bool {
        appPath(t, home: home, exists: exists) != nil
            || t.commands.contains { which($0) != nil }
            || t.homeFolders.contains { exists(home + "/" + $0) }
    }

    private static func isInstalled(_ a: Agent) -> Bool {
        installed(a.tool, home: home, exists: { FileManager.default.fileExists(atPath: $0) }, which: Shell.which)
    }

    /// The AI tools on this Mac, in catalog order. `.claude` has nothing to detect, so it's never listed.
    /// Reads no main-actor state: safe to call off the main thread.
    static func installedTools() -> [Agent] { AgentCatalog.tools.filter(isInstalled) }

    /// The terminal command that adds SpawnSweep's MCP server to the tool or, for a tool without an add command of
    /// its own, the command that runs the server. In that tool's MCP settings the quoted path, without the quotes, is
    /// the command and `--mcp` the argument. Only ever shown: another tool's files are never written.
    static func mcpCommandText(for a: Agent, exe: String = executablePath) -> String {
        guard let template = a.tool.mcpCommand else { return "\(Shell.quote(exe)) --mcp" }
        let server: [String: Any] = ["name": "spawnsweep", "command": exe, "args": ["--mcp"]]
        let data = try! JSONSerialization.data(withJSONObject: server, options: [.sortedKeys, .withoutEscapingSlashes])
        let json = Shell.quote(String(decoding: data, as: UTF8.self))
        // Split at {exe} before filling {json}, so nothing in the path is ever read as a placeholder.
        return template.components(separatedBy: "{exe}")
            .map { $0.replacingOccurrences(of: "{json}", with: json) }
            .joined(separator: Shell.quote(exe))
    }
}
