import Foundation

/// How freely a tool's data may be cleaned up.
enum CleanupTier: String, Codable { case safe, check, keep }

struct DataFolder: Hashable {
    /// Relative to the home folder.
    let path: String
    let tier: CleanupTier
    let note: String
}

/// What SpawnSweep knows about one AI coding tool. An empty field means the tool has nothing of that kind.
struct AgentTool {
    /// SF Symbol used in rows and session tiles.
    var symbol = ""
    /// App names as they appear in an Applications folder, such as "Visual Studio Code.app".
    var appBundles: [String] = []
    /// Command-line programs the tool installs.
    var commands: [String] = []
    /// Home-relative folders the tool keeps for itself.
    var homeFolders: [String] = []
    /// Process names of its running agent. No two tools share one.
    var processNames: [String] = []
    /// Part of a path that marks a worktree this tool made, with a slash at both ends.
    var worktreeMarker: String? = nil
    /// Home-relative folder of its worktrees, scanned to find repos.
    var worktreeHome: String? = nil
    /// How the branches it creates start.
    var branchPrefixes: [String] = []
    /// The tool creates worktrees on its own.
    var appMadeWorktrees = false
    var dataFolders: [DataFolder] = []
    /// Folder under ~/Library/Application Support, for editors in the VS Code family.
    var editorSupportFolder: String? = nil
    /// Terminal command that adds SpawnSweep's MCP server to the tool. `{exe}` stands for SpawnSweep's executable
    /// path, and `{json}` for the server definition as one JSON argument: name "spawnsweep", command that path,
    /// args ["--mcp"]. Each is filled in already shell-quoted, so a template puts no quotes around either.
    var mcpCommand: String? = nil
    /// Whether the tool's data folders may ever be cleaned up. The table below says what earns it.
    var verified = false

    /// Whether a running process can be traced to this tool, by its own name or the app that started it.
    var tracksSessions: Bool { !processNames.isEmpty || !appBundles.isEmpty }
}

/// Every tool's facts live here. Adding a tool is a new `Agent` case and its entry below.
///
/// `verified`: claudeCode, claudeApp, claude and codex are marked because their detection already ships in released
/// SpawnSweep and is covered by self-tests. No new live check was run for them. VS Code, Antigravity and the rest
/// await a live check on a real install. Plan 4 only cleans data folders of verified tools.
extension Agent {
    var symbol: String { tool.symbol }

    var tool: AgentTool {
        switch self {
        case .claudeCode:
            return AgentTool(
                symbol: "asterisk", commands: ["claude"], homeFolders: [".claude"], processNames: ["claude"],
                dataFolders: [DataFolder(path: ".claude", tier: .keep, note: "Conversation history, settings and project memory.")],
                mcpCommand: "claude mcp add --scope user spawnsweep -- {exe} --mcp",
                verified: true)
        case .claudeApp:
            return AgentTool(
                symbol: "bubble.left", appBundles: ["Claude.app"],
                dataFolders: [DataFolder(path: "Library/Application Support/Claude", tier: .keep,
                                         note: "Clean up worktrees and caches from Claude › Settings › Storage.")],
                verified: true)
        case .claude:
            return AgentTool(symbol: "asterisk", worktreeMarker: "/.claude/worktrees/", branchPrefixes: ["claude/"],
                             appMadeWorktrees: true, verified: true)
        case .codex:
            return AgentTool(
                symbol: "terminal", commands: ["codex"], homeFolders: [".codex"], processNames: ["codex"],
                worktreeMarker: "/.codex/worktrees/", worktreeHome: ".codex/worktrees", branchPrefixes: ["codex/"],
                appMadeWorktrees: true,
                dataFolders: [DataFolder(path: ".codex", tier: .keep, note: "Sessions, memories, worktrees and logs.")],
                mcpCommand: "codex mcp add spawnsweep -- {exe} --mcp",
                verified: true)
        case .cursor:
            return AgentTool(
                symbol: "cursorarrow", appBundles: ["Cursor.app"], commands: ["cursor-agent"], homeFolders: [".cursor"],
                processNames: ["cursor-agent"],
                worktreeMarker: "/.cursor/worktrees/", worktreeHome: ".cursor/worktrees", branchPrefixes: ["cursor/"],
                appMadeWorktrees: true,
                dataFolders: [DataFolder(path: "Library/Application Support/Cursor", tier: .keep, note: "Editor state and caches."),
                              DataFolder(path: ".cursor", tier: .keep, note: "Agent worktrees and extensions.")],
                editorSupportFolder: "Cursor")
        case .vscode:
            return AgentTool(
                symbol: "chevron.left.forwardslash.chevron.right", appBundles: ["Visual Studio Code.app"], commands: ["code"],
                dataFolders: [DataFolder(path: "Library/Application Support/Code", tier: .keep, note: "Editor state, chat and caches."),
                              DataFolder(path: ".vscode", tier: .keep, note: "Extensions.")],
                editorSupportFolder: "Code",
                mcpCommand: "code --add-mcp {json}")
        case .antigravity:
            return AgentTool(
                symbol: "sparkle", appBundles: ["Antigravity.app"], homeFolders: [".gemini/antigravity", ".antigravity"],
                dataFolders: [DataFolder(path: ".gemini/antigravity", tier: .keep, note: "Agent conversations, brain and knowledge."),
                              DataFolder(path: ".antigravity", tier: .keep, note: "Extensions."),
                              DataFolder(path: "Library/Application Support/Antigravity", tier: .keep, note: "Editor state and caches.")],
                editorSupportFolder: "Antigravity")
        case .windsurf:
            return AgentTool(
                symbol: "wind", appBundles: ["Windsurf.app"], homeFolders: [".codeium/windsurf"],
                dataFolders: [DataFolder(path: ".codeium/windsurf", tier: .keep, note: "Cascade history and settings.")],
                editorSupportFolder: "Windsurf")
        case .kiro:
            return AgentTool(
                symbol: "hexagon", appBundles: ["Kiro.app"], homeFolders: [".kiro"],
                dataFolders: [DataFolder(path: ".kiro", tier: .keep, note: "Specs, steering and settings.")],
                editorSupportFolder: "Kiro")
        case .gemini:
            return AgentTool(symbol: "terminal", commands: ["gemini"], processNames: ["gemini"],
                             mcpCommand: "gemini mcp add --scope user spawnsweep {exe} --mcp")
        case .copilotCLI:
            // No process name: "copilot" is also the AWS Copilot CLI, whose processes must never be claimed or swept.
            return AgentTool(
                symbol: "terminal", commands: ["copilot"], homeFolders: [".copilot"],
                dataFolders: [DataFolder(path: ".copilot", tier: .keep, note: "Sessions, settings and logs.")])
        case .aider:
            return AgentTool(symbol: "terminal", commands: ["aider"], processNames: ["aider"])
        case .opencode:
            return AgentTool(
                symbol: "terminal", commands: ["opencode"], homeFolders: [".local/share/opencode", ".config/opencode"],
                processNames: ["opencode"],
                dataFolders: [DataFolder(path: ".local/share/opencode", tier: .keep, note: "Sessions and settings.")])
        case .conductor:
            return AgentTool(
                symbol: "rectangle.3.group", appBundles: ["Conductor.app"], homeFolders: ["conductor"],
                worktreeMarker: "/conductor/workspaces/", worktreeHome: "conductor/workspaces", appMadeWorktrees: true)
        case .terminal:
            return AgentTool(symbol: "terminal")
        }
    }
}

enum AgentCatalog {
    /// Every AI tool. Terminal is a place an agent runs, not a tool.
    static let tools = Agent.allCases.filter { $0 != .terminal }

    /// `--selftest`: the entries hold what the scanners rely on, and saved state still decodes.
    static func selfTest() {
        var names = Set<String>()
        for a in Agent.allCases {
            let t = a.tool
            for f in t.dataFolders {
                assert(f.tier == .keep, "\(a.rawValue): nothing is cleanable before Plan 4")
                assert(!f.path.hasPrefix("/") && !f.path.contains(".."), "\(a.rawValue): \(f.path) must be home-relative")
            }
            if let m = t.worktreeMarker { assert(m.hasPrefix("/") && m.hasSuffix("/"), "\(a.rawValue) marker") }
            assert(t.appBundles.allSatisfy { $0.hasSuffix(".app") && !$0.contains("/") })
            for p in t.processNames { assert(names.insert(p).inserted, "\(p) claimed by two tools") }
        }
        assert(!AgentCatalog.tools.contains(.terminal))
        assert(Agent.allCases.filter { $0.tool.verified } == [.claudeCode, .claudeApp, .claude, .codex],
               "the verified tools changed; their data folders are what Plan 4 may clean")
        let saved = try! JSONDecoder().decode([Agent].self, from: Data(#"["Claude","Codex","Claude Code"]"#.utf8))
        assert(saved == [.claude, .codex, .claudeCode], "raw values changed; saved state would break")
    }
}
