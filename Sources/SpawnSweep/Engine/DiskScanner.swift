import Foundation

/// The slow scan: worktrees, their status and size, leftover branches, build data, AI app storage.
enum DiskScanner {
    /// Folder names Slim may delete, and only when git ignores them in that worktree.
    static let slimNames: Set<String> = ["node_modules", ".next", ".turbo", ".expo", ".svelte-kit", ".nuxt",
                                         ".parcel-cache", ".angular", ".output", "dist", "build", ".cache",
                                         "target", "DerivedData", ".gradle", "Pods", ".venv", "__pycache__"]
    static let home = Shell.home

    /// Shared, locked accumulator for the concurrent parts of the scan.
    final class Box: @unchecked Sendable {
        var snap: DiskSnapshot
        var done = 0
        let lock = NSLock()
        init(_ s: DiskSnapshot) { snap = s }
        func copy() -> DiskSnapshot { lock.lock(); defer { lock.unlock() }; return snap }
    }

    static func defaultDevFolders() -> [String] {
        ["Sites", "Apps", "Developer", "Projects", "code", "src", "repos", "dev", "work", "GitHub"]
            .map { home + "/" + $0 }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// Calls `update` with partial results as they come in, then once more when done.
    static func scan(prefs: Prefs, busyFolders: [String], update: @escaping (DiskSnapshot) -> Void) {
        var snap = DiskSnapshot()
        snap.inProgress = true

        // 1. Find repos and their worktrees (fast).
        var repoPaths = findRepos(prefs)
        for agentDir in agentWorktreeHomes(home: home) {
            for wt in subfolders(agentDir, depth: 2) {
                let common = Shell.run("git", ["-C", wt, "rev-parse", "--path-format=absolute", "--git-common-dir"], timeout: 5).out
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if common.hasSuffix("/.git") { repoPaths.insert(String(common.dropLast(5))) }
            }
        }

        var repos: [RepoGroup] = []
        var branches: [AgentBranches] = []
        for repo in repoPaths.sorted() {
            let wts = worktrees(of: repo)
            let defaultBranch = defaultBranch(repo)
            if !wts.isEmpty {
                repos.append(RepoGroup(name: (repo as NSString).lastPathComponent, path: repo,
                                       worktrees: wts.map { var w = $0; w.defaultBranch = defaultBranch; return w }))
            }
            if let d = defaultBranch {
                let checkedOut = Set(wts.compactMap(\.branch))
                let merged = mergedAgentBranches(repo, into: d).filter { !checkedOut.contains($0) }
                if !merged.isEmpty {
                    branches.append(AgentBranches(repoPath: repo, repoName: (repo as NSString).lastPathComponent, branches: merged))
                }
            }
        }
        snap.repos = repos.sorted { $0.worktrees.count > $1.worktrees.count }
        snap.agentBranches = branches
        update(snap)

        // 2. Status, env files and slim candidates per worktree (medium).
        let box = Box(snap)
        for (ri, repo) in snap.repos.enumerated() {
            DispatchQueue.concurrentPerform(iterations: repo.worktrees.count) { wi in
                var w = repo.worktrees[wi]
                w.status = status(w, busy: busyFolders)
                w.lastUsed = Scanner.lastActivity(w.path)
                w.envFiles = envFiles(w.path)
                w.slimDirs = slimCandidates(w.path)
                box.lock.lock(); box.snap.repos[ri].worktrees[wi] = w; box.lock.unlock()
            }
            update(box.copy())
        }

        // 3. Sizes (slow). Four worktrees at a time.
        let all = box.snap.repos.enumerated().flatMap { ri, r in r.worktrees.indices.map { (ri, $0) } }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        for (ri, wi) in all {
            queue.addOperation {
                let w = box.copy().repos[ri].worktrees[wi]
                let size = Shell.du(w.path)
                let slim = w.slimDirs.reduce(Int64(0)) { $0 + (Shell.du($1) ?? 0) }
                box.lock.lock()
                box.snap.repos[ri].worktrees[wi].sizeBytes = size
                box.snap.repos[ri].worktrees[wi].slimBytes = slim
                box.done += 1
                let emit = box.done % 4 == 0
                let copy = box.snap
                box.lock.unlock()
                if emit { update(copy) }
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        snap = box.copy()
        update(snap)

        // 4. Build data, simulators, AI app storage.
        snap.derivedData = derivedData()
        snap.simulatorDevices = Scanner.simulators(ProcessTable())
        update(snap)
        snap.aiApps = aiApps()
        snap.inProgress = false
        snap.scannedAt = Date()
        update(snap)
    }

    // MARK: - Git

    /// Where agent apps keep the worktrees they make. A repo found only through one of these is scanned too.
    static func agentWorktreeHomes(home: String) -> [String] {
        AgentCatalog.tools.compactMap { a in a.tool.worktreeHome.map { home + "/" + $0 } }
    }

    /// `git branch --list` patterns for the branches agents create. Must never be empty (the self-test pins the list):
    /// with no pattern git lists every branch, and merged ones are offered for deletion.
    static func agentBranchPatterns() -> [String] {
        AgentCatalog.tools.flatMap(\.tool.branchPrefixes).map { $0 + "*" }
    }

    /// Local agent branches already merged into `defaultBranch`: what the cleanup list offers to delete. The default
    /// branch is merged into itself and can carry an agent's prefix, so it is taken out by name.
    static func mergedAgentBranches(_ repo: String, into defaultBranch: String) -> [String] {
        Shell.run("git", ["-C", repo, "branch", "--format=%(refname:short)", "--merged", defaultBranch,
                          "--list"] + agentBranchPatterns(), timeout: 10).out
            .split(separator: "\n").map(String.init)
            .filter { !Worktree.isMainOrDefault($0, defaultBranch: defaultBranch) }
    }

    /// Repos in the dev folders: the folder itself, directly inside, or one level deeper (e.g. ~/Sites/client/repo).
    /// Only reads directories, so the fast scan can call it too.
    static func findRepos(_ prefs: Prefs) -> Set<String> {
        let devFolders = prefs.devFolders.isEmpty ? defaultDevFolders() : prefs.devFolders
        var repoPaths = Set<String>()
        for folder in devFolders {
            if isRepo(folder) { repoPaths.insert(folder) }
            for child in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !child.hasPrefix(".") {
                let p = folder + "/" + child
                if isRepo(p) { repoPaths.insert(p); continue }
                for grand in (try? FileManager.default.contentsOfDirectory(atPath: p)) ?? [] where !grand.hasPrefix(".") && grand != "node_modules" {
                    if isRepo(p + "/" + grand) { repoPaths.insert(p + "/" + grand) }
                }
            }
        }
        return repoPaths
    }

    /// Each repo's linked worktrees, read straight from `.git/worktrees` so no git process runs: cheap enough for
    /// every fast scan, where `worktrees(of:)` waits for the disk scan. Only path, branch and head are filled in.
    static func linkedWorktrees(repos: Set<String>) -> [Worktree] {
        let fm = FileManager.default
        func read(_ path: String) -> String? {
            (try? String(contentsOfFile: path, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var out: [Worktree] = []
        for repo in repos {
            let admin = repo + "/.git/worktrees"
            for id in (try? fm.contentsOfDirectory(atPath: admin)) ?? [] {
                let dir = admin + "/" + id
                // `gitdir` names the worktree's .git file; newer git can write it relative to this folder.
                guard let gitdir = read(dir + "/gitdir") else { continue }
                let file = gitdir.hasPrefix("/") ? gitdir : URL(fileURLWithPath: dir + "/" + gitdir).standardizedFileURL.path
                let path = (file as NSString).deletingLastPathComponent
                guard fm.fileExists(atPath: path) else { continue }   // folder deleted, git just hasn't pruned it
                let head = read(dir + "/HEAD") ?? ""
                out.append(Worktree(path: path, repoPath: repo, repoName: (repo as NSString).lastPathComponent,
                                    branch: head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst(16)) : nil, head: head))
            }
        }
        return out
    }

    static func isRepo(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path + "/.git", isDirectory: &dir) && dir.boolValue
    }

    static func subfolders(_ path: String, depth: Int) -> [String] {
        guard depth > 0, let kids = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [] }
        var out: [String] = []
        for k in kids where !k.hasPrefix(".") {
            let p = path + "/" + k
            if FileManager.default.fileExists(atPath: p + "/.git") { out.append(p) }
            else { out += subfolders(p, depth: depth - 1) }
        }
        return out
    }

    static func worktrees(of repo: String) -> [Worktree] {
        let r = Shell.run("git", ["-C", repo, "worktree", "list", "--porcelain"], timeout: 10)
        var out: [Worktree] = []
        var path: String?, head = "", branch: String?, seenMain = false
        func flush() {
            defer { path = nil; head = ""; branch = nil }
            guard let p = path else { return }
            // The first record is always the main working tree. The path check also catches a symlinked or re-cased repo path.
            if !seenMain { seenMain = true; return }
            if !samePath(p, repo), FileManager.default.fileExists(atPath: p) {
                out.append(Worktree(path: p, repoPath: repo, repoName: (repo as NSString).lastPathComponent,
                                    branch: branch, head: head, agent: Scanner.worktreeFolder(p + "/")?.1))
            }
        }
        for line in r.out.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("worktree ") { path = String(line.dropFirst(9)) }
            else if line.hasPrefix("HEAD ") { head = String(line.dropFirst(5)) }
            else if line.hasPrefix("branch ") { branch = String(line.dropFirst(7)).replacingOccurrences(of: "refs/heads/", with: "") }
        }
        flush()
        return out
    }

    /// True for the repo's main checkout (git always lists it first), and when git can't say.
    static func isMainWorktree(_ path: String, repo: String) -> Bool {
        let r = Shell.run("git", ["-C", repo, "worktree", "list", "--porcelain"], timeout: 10)
        guard r.ok, let first = r.out.split(separator: "\n").first, first.hasPrefix("worktree ") else { return true }
        return samePath(path, String(first.dropFirst(9))) || samePath(path, repo)
    }

    /// Same folder through symlinks (/var is /private/var) and case. Lowercasing errs toward "same", the safe side for both callers.
    static func samePath(_ a: String, _ b: String) -> Bool {
        func norm(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().path.lowercased() }
        return norm(a) == norm(b)
    }

    static func defaultBranch(_ repo: String) -> String? {
        let r = Shell.run("git", ["-C", repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD"], timeout: 5).out
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty { return r }
        for b in ["main", "master", "develop"] where Shell.run("git", ["-C", repo, "rev-parse", "--verify", "-q", b], timeout: 5).ok {
            return b
        }
        return nil
    }

    static func status(_ w: Worktree, busy: [String]) -> WorktreeStatus {
        if busy.contains(where: { $0 == w.path || $0.hasPrefix(w.path + "/") }) { return .inUse }
        // Every untracked file whatever status.showUntrackedFiles says. A failed or timed-out git is never "clean".
        let st = Shell.run("git", ["-C", w.path, "status", "--porcelain", "--untracked-files=all", "--ignore-submodules=none"], timeout: 20)
        guard st.ok else { return .unknown }
        let changes = st.out.split(separator: "\n").count
        if changes > 0 { return .uncommitted(changes) }
        let rl = Shell.run("git", ["-C", w.path, "rev-list", "--count", "HEAD", "--not", "--remotes"], timeout: 10)
        guard rl.ok, let ahead = Int(rl.out.trimmingCharacters(in: .whitespacesAndNewlines)) else { return .unknown }
        if let d = w.defaultBranch {
            if Shell.run("git", ["-C", w.path, "merge-base", "--is-ancestor", "HEAD", d], timeout: 10).ok { return .merged }
            // Rebased or cherry-picked onto main: every commit's patch already exists there.
            // ponytail: squash merges with a rewritten combined patch aren't detected; patch-id over the whole range would catch them.
            let cherry = Shell.run("git", ["-C", w.path, "cherry", d, "HEAD"], timeout: 10).out.split(separator: "\n")
            if !cherry.isEmpty && cherry.allSatisfy({ $0.hasPrefix("-") }) { return .merged }
        }
        return ahead > 0 ? .unpushed(ahead) : .pushedNotMerged
    }

    // MARK: - Files

    static func envFiles(_ root: String) -> [String] {
        var out: [String] = []
        walk(root, maxDepth: 3) { path, name, isDir in
            if isDir { return !slimNames.contains(name) && name != ".git" }
            if name.hasPrefix(".env") && !name.hasSuffix(".example") && !name.hasSuffix(".sample") && !name.hasSuffix(".template") {
                out.append(path)
            }
            return false
        }
        return out
    }

    /// Ignored files and folders in a worktree that a rebuild won't bring back (databases, keys, local config, nested clones),
    /// as relative paths. Nil when git can't list them, so a failure never reads as "nothing to save".
    static func keepers(_ root: String) -> [String]? {
        let r = Shell.run("git", ["-C", root, "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"], timeout: 60)
        guard r.ok else { return nil }
        let all = r.out.split(separator: "\0").map(String.init)
        // git also lists untracked folders that merely hold ignored files ("apps/" next to "apps/api/.env"): keep only the leaves.
        return all.filter { e in !(e.hasSuffix("/") && all.contains { $0 != e && $0.hasPrefix(e) }) }
            .filter { !$0.split(separator: "/").contains { slimNames.contains(String($0)) || $0 == ".DS_Store" } }
            .map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
    }

    /// Rebuildable folders in a worktree that git ignores by their own name. Never returns tracked folders,
    /// or a folder that is only ignored because it sits inside an ignored one (data/ ignored ⇒ data/target).
    static func slimCandidates(_ root: String) -> [String] {
        var found: [String] = []
        walk(root, maxDepth: 4) { path, name, isDir in
            guard isDir, name != ".git" else { return false }
            if slimNames.contains(name) { found.append(path); return false }
            return true
        }
        guard !found.isEmpty else { return [] }
        let rel = found.map { String($0.dropFirst(root.count + 1)) }
        // -v -z records: source NUL linenum NUL pattern NUL path NUL. -v also reports negations ("!dist/"), which un-ignore.
        let f = Shell.run("git", ["-C", root, "check-ignore", "-v", "-z", "--stdin"], timeout: 10,
                          input: rel.joined(separator: "\0") + "\0").out
            .split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        var ignored = Set<String>()
        for i in stride(from: 0, to: f.count - 3, by: 4) {
            let pattern = f[i + 2], path = f[i + 3]
            let own = (pattern.hasSuffix("/") ? String(pattern.dropLast()) : pattern).split(separator: "/").last.map(String.init)
            if !pattern.hasPrefix("!"), own == (path as NSString).lastPathComponent { ignored.insert(path) }
        }
        return found.filter { ignored.contains(String($0.dropFirst(root.count + 1))) }
    }

    /// Depth-limited directory walk. `visit` returns true to descend into a directory.
    static func walk(_ root: String, maxDepth: Int, visit: (String, String, Bool) -> Bool) {
        func go(_ dir: String, _ depth: Int) {
            guard depth <= maxDepth, let kids = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
            for k in kids {
                let p = dir + "/" + k
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else { continue }
                if visit(p, k, isDir.boolValue) && isDir.boolValue { go(p, depth + 1) }
            }
        }
        go(root, 1)
    }

    // MARK: - Build data and apps

    static func derivedData() -> [DerivedDataEntry] {
        let base = home + "/Library/Developer/Xcode/DerivedData"
        let kids = (try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []
        return kids.filter { !$0.hasPrefix(".") && $0 != "ModuleCache.noindex" }.map { k in
            let p = base + "/" + k
            let plist = NSDictionary(contentsOfFile: p + "/info.plist")
            let ws = plist?["WorkspacePath"] as? String
            return DerivedDataEntry(path: p, workspace: ws, bytes: Shell.du(p) ?? 0,
                                    orphan: ws.map { !FileManager.default.fileExists(atPath: $0) } ?? false)
        }.sorted { $0.bytes > $1.bytes }
    }

    /// One row per catalog data folder, named for its tool. A tool's later folders add their folder name.
    static func aiAppCandidates(home: String) -> [(name: String, path: String, note: String)] {
        AgentCatalog.tools.flatMap { a in
            a.tool.dataFolders.enumerated().map { i, f in
                (name: i == 0 ? a.rawValue : a.rawValue + " · " + (f.path as NSString).lastPathComponent,
                 path: home + "/" + f.path, note: f.note)
            }
        }
    }

    static func aiApps() -> [AppStorage] {
        aiAppCandidates(home: home).compactMap { name, path, note in
            guard FileManager.default.fileExists(atPath: path), let b = Shell.du(path, timeout: 300) else { return nil }
            return AppStorage(name: name, path: path, bytes: b, note: note)
        }.sorted { $0.bytes > $1.bytes }
    }

    // MARK: - Self-test

    /// `--selftest`: a scratch repo with one worktree checks what Slim may delete, what Recycle saves, how status reads,
    /// and that the main checkout is never listed. Further repos, each with a local bare remote, check where Push &
    /// Remove's push goes. Never calls recycle/restore, so the real recycle bin is untouched.
    static func selfTestWorktrees() {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("lo-wt-selftest-\(UUID().uuidString)").path
        defer { try? fm.removeItem(atPath: base) }
        let repo = base + "/repo", wt = base + "/wt"
        @discardableResult func git(_ dir: String, _ args: String...) -> String {
            let r = Shell.run("git", ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false",
                                      "-c", "core.hooksPath=/dev/null"] + args, timeout: 30)
            assert(r.ok, "git \(args.joined(separator: " ")) failed: \(r.err)")
            return r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func write(_ rel: String, in dir: String, _ text: String = "x\n") {
            let p = dir + "/" + rel
            try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try! text.write(toFile: p, atomically: true, encoding: .utf8)
        }
        try! fm.createDirectory(atPath: repo, withIntermediateDirectories: true)
        git(repo, "init", "-q")
        write(".gitignore", in: repo, "node_modules/\ndata/\n*.sqlite3\nconfig/master.key\n.env\n")
        write("README.md", in: repo)
        git(repo, "add", ".")
        git(repo, "commit", "-qm", "init")
        git(repo, "worktree", "add", "-q", "-b", "feature", "--", wt)
        for f in ["node_modules/x", "data/target/y", "db/dev.sqlite3", "config/master.key", "apps/api/config/.env"] { write(f, in: wt) }

        // The fast scan reads the same worktree from .git/worktrees, without running git.
        let linked = linkedWorktrees(repos: [repo])
        assert(linked.count == 1 && samePath(linked[0].path, wt) && linked[0].branch == "feature", "linked worktrees: \(linked)")
        assert(linked.map(\.path) == worktrees(of: repo).map(\.path), "fast and git worktree lists disagree")

        // Slim: node_modules is ignored by its own pattern; data/target only because data/ is.
        let slim = slimCandidates(wt).map { String($0.dropFirst(wt.count + 1)) }
        assert(slim == ["node_modules"], "slim candidates: \(slim)")

        // Recycle saves what a rebuild won't bring back, and nothing from node_modules.
        let keep = keepers(wt) ?? []
        for k in ["db/dev.sqlite3", "config/master.key", "data", "apps/api/config/.env"] {
            assert(keep.contains(k), "keepers miss \(k): \(keep)")
        }
        assert(!keep.contains { $0.hasPrefix("node_modules") }, "keepers include node_modules: \(keep)")
        assert(!keep.contains("apps") && !keep.contains("db"), "keepers list folders that only hold ignored files: \(keep)")

        // Status sees untracked files whatever the user's config says, and a failed git is never "clean".
        let w = Worktree(path: wt, repoPath: repo, repoName: "repo", branch: "feature", head: "")
        git(wt, "config", "status.showUntrackedFiles", "no")
        write("new.txt", in: wt)
        assert(status(w, busy: []) == .uncommitted(1), "status with an untracked file: \(status(w, busy: []))")
        try! fm.createDirectory(atPath: base + "/plain", withIntermediateDirectories: true)
        let plain = Worktree(path: base + "/plain", repoPath: repo, repoName: "repo", branch: nil, head: "")
        assert(status(plain, busy: []) == .unknown, "status of a non-repo: \(status(plain, busy: []))")

        // The main checkout is never listed, even via a symlink (the temp folder is /var, git reports /private/var).
        try! fm.createSymbolicLink(atPath: base + "/link", withDestinationPath: repo)
        for r in [repo, base + "/link"] {
            let wts = worktrees(of: r)
            assert(wts.count == 1 && samePath(wts[0].path, wt), "worktrees(of: \(r)): \(wts.map(\.path))")
        }
        assert(isMainWorktree(base + "/link", repo: repo) && !isMainWorktree(wt, repo: repo), "isMainWorktree")

        // What the scan looks for comes from the catalog.
        let h = "/Users/t"
        assert(agentWorktreeHomes(home: h) == ["/Users/t/.codex/worktrees", "/Users/t/.cursor/worktrees", "/Users/t/conductor/workspaces"])
        assert(agentBranchPatterns() == ["claude/*", "codex/*", "cursor/*"])
        let c = aiAppCandidates(home: h)
        assert(c.contains { $0.path == "/Users/t/.gemini/antigravity" && $0.name == "Antigravity" })
        assert(c.contains { $0.path == "/Users/t/Library/Application Support/Claude" && $0.note.contains("Claude › Settings › Storage") })
        assert(Set(c.map(\.path)).count == c.count, "a folder listed twice")
        // A tool's later folders carry their folder name, and every row name still starts with its own tool (the row icon).
        assert(c.filter { $0.name.hasPrefix("Cursor") }.map(\.name) == ["Cursor", "Cursor · .cursor"])
        for a in c {
            let owner = Agent.allCases.first { a.name.hasPrefix($0.rawValue) }
            assert(owner?.tool.dataFolders.contains { h + "/" + $0.path == a.path } == true, "\(a.name) would show another tool's icon")
        }

        // A saved chat may point at any agent app's worktree, so Autopilot leaves them all.
        do {
            func wt(_ p: String, _ s: WorktreeStatus) -> Worktree { var w = Worktree(path: p, repoPath: "/r", repoName: "r", head: ""); w.status = s; return w }
            assert(wt("/w/app/.claude/worktrees/feat", .merged).appMadeBy == .claude)
            assert(wt(Shell.home + "/.codex/worktrees/ab12/app", .merged).appMadeBy == .codex)
            assert(wt(Shell.home + "/conductor/workspaces/app/feat", .merged).appMadeBy == .conductor)
            assert(wt("/w/app-feature", .merged).appMadeBy == nil)
            assert(!wt(Shell.home + "/.codex/worktrees/ab12/app", .merged).autopilotMayRecycle, "Autopilot would recycle a Codex app worktree")
            assert(wt("/w/app-feature", .merged).autopilotMayRecycle)
            assert(Actions.canRecycle(wt("/w/app/.claude/worktrees/feat", .pushedNotMerged))?.contains("Claude") == true)
            // Claude's unmerged refusal also holds for a Claude worktree inside another app's.
            assert(wt(Shell.home + "/conductor/workspaces/app/feat/.claude/worktrees/x", .merged).appMadeBy == .claude)
            // A person may still remove another app's worktree, and is told which app's chat may point at it.
            let warning = wt(Shell.home + "/.codex/worktrees/ab12/app", .merged).savedChatWarning
            assert(warning?.contains("Codex") == true && warning?.contains("Claude") == false, "Codex worktree warning: \(warning ?? "none")")
            assert(wt("/w/app-feature", .merged).savedChatWarning == nil)
            assert(Actions.canRecycle(wt(Shell.home + "/.codex/worktrees/ab12/app", .pushedNotMerged)) == nil)
        }

        // Push & Remove refuses main, master and the stored default branch, whose name may hold a slash. There is no folder
        // at this path, so nothing can be pushed: a branch that isn't refused by name stops at the status check.
        do {
            func answer(_ branch: String, _ defaultBranch: String?) -> String {
                var w = Worktree(path: base + "/none", repoPath: base + "/none", repoName: "r", branch: branch, head: "")
                w.defaultBranch = defaultBranch
                guard case .failure(let why) = Actions.pushAndRecycle(w) else { return "" }
                return why.description
            }
            let remote = "origin/release/v2"
            let refused: [(String, String?)] = [
                ("release/v2", remote), ("release/v2", "remotes/origin/release/v2"), ("release/v2", "refs/remotes/origin/release/v2"),
                ("team/trunk", "team/trunk"), ("develop", "develop"), ("main", remote), ("master", remote), ("main", nil), ("master", nil)]
            let allowed: [(String, String?)] = [("feature/x", remote), ("v2", remote), ("trunk", "team/trunk"), ("feature/x", nil)]
            let wrong = refused.filter { answer($0.0, $0.1) != "SpawnSweep never pushes to \($0.0)." }
                + allowed.filter { !answer($0.0, $0.1).hasPrefix("Couldn't read this worktree's git status") }
            assert(wrong.isEmpty, "wrong push answer for (branch, default branch): \(wrong)")
        }

        // The merged-branch cleanup leaves out the stored default branch, even one named like an agent's branch.
        git(repo, "branch", "claude/old")
        git(repo, "branch", "claude/trunk")
        git(repo, "update-ref", "refs/remotes/origin/claude/trunk", "HEAD")
        let offered = mergedAgentBranches(repo, into: "origin/claude/trunk")
        assert(offered == ["claude/old"], "merged branches offered for deletion: \(offered)")

        // Push & Remove's push moves only the remote branch with the worktree branch's own name, whatever git's settings
        // or a leading "+" say. The remote is a local bare repo. core.hooksPath doesn't stop hooks that are set up in
        // git's config, so git also skips the developer's global and system files here.
        do {
            setenv("GIT_CONFIG_GLOBAL", "/dev/null", 1); setenv("GIT_CONFIG_NOSYSTEM", "1", 1)
            defer { unsetenv("GIT_CONFIG_GLOBAL"); unsetenv("GIT_CONFIG_NOSYSTEM") }
            let cases = [(branch: "feature", key: "push.default", value: "upstream"),
                         (branch: "feature", key: "remote.origin.push", value: "refs/heads/feature:refs/heads/release/v2"),
                         (branch: "+release/v2", key: "push.default", value: "simple")]
            var wrong: [String] = []
            for (i, c) in cases.enumerated() {
                let clone = base + "/push\(i)", remote = clone + ".git", tree = clone + "-wt"
                git(base, "init", "-q", "--bare", remote)
                git(remote, "config", "core.hooksPath", "/dev/null")
                git(base, "init", "-q", clone)
                for (key, value) in [("user.name", "t"), ("user.email", "t@t"), ("commit.gpgsign", "false"),
                                     ("core.hooksPath", "/dev/null"), ("push.default", "simple")] { git(clone, "config", key, value) }
                git(clone, "symbolic-ref", "HEAD", "refs/heads/release/v2")
                git(clone, "commit", "-qm", "init", "--allow-empty")
                git(clone, "remote", "add", "origin", remote)
                git(clone, "push", "-q", "origin", "release/v2")
                git(clone, "worktree", "add", "-q", "-b", c.branch, "--", tree, "release/v2")
                git(clone, "branch", "--set-upstream-to=origin/release/v2", "--", c.branch)
                git(tree, "commit", "-qm", "work", "--allow-empty")
                // The local default is rewritten, so pushing it could only move the remote's by force.
                git(clone, "commit", "-qm", "rewritten", "--amend", "--allow-empty")
                git(clone, "config", c.key, c.value)
                let before = git(remote, "rev-parse", "release/v2"), head = git(tree, "rev-parse", "HEAD")
                let pushed = Actions.push(tree, remote: "origin", branch: c.branch)
                let after = git(remote, "for-each-ref", "--format=%(refname) %(objectname)")
                if !pushed.ok || after != "refs/heads/\(c.branch) \(head)\nrefs/heads/release/v2 \(before)" {
                    wrong.append("\(c.branch), \(c.key)=\(c.value): was release/v2 \(before), head \(head), now \(after) \(pushed.err)")
                }
            }
            assert(wrong.isEmpty, "the push didn't go to the branch's own name only:\n\(wrong.joined(separator: "\n"))")
        }
    }
}
