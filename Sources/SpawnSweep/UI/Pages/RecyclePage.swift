import SwiftUI

/// Removed worktrees waiting to be restored, and how long they wait.
struct RecyclePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let days = model.prefs.retentionDays
        let wait: String = "\(days) day\(days == 1 ? "" : "s")"
        PageScroll {
            PageHeader(title: "Recycle bin",
                       subtitle: "Removed worktrees wait here for \(wait) with their saved files, so you can put them back.")
            if model.bin.isEmpty {
                EmptyState(symbol: "archivebox", title: "Nothing in the recycle bin",
                           message: "Worktrees you remove wait here for \(wait), ready to restore.")
            } else {
                RowCard(items: model.bin) { e in BinRow(entry: e, retentionDays: days) { model.reviewRestore(e) } }
                Footnote(text: "Saved with each worktree: branch, commit, .env files and other ignored files that can't be rebuilt.",
                         symbol: "archivebox")
            }
            retention(days)
        }
    }

    private func retention(_ days: Int) -> some View {
        // Keep a value set elsewhere selectable, so a chip is always chosen.
        let options: [Int] = Set([3, 7, 14, 30, days]).sorted()
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Keep removed worktrees for")
            ChipTabs(selection: Binding(get: { model.prefs.retentionDays }, set: { model.prefs.retentionDays = $0 }),
                     options: options.map { ($0, "\($0) day\($0 == 1 ? "" : "s")") }, solid: true)
            Footnote(text: "Restore returns a worktree to its recorded commit and puts its saved .env files back. "
                         + "After this time, saved .env files are deleted. The branch stays in git.")
        }
    }

    /// What was kept besides git's own copy: ".env and 3 other files saved". Nil when nothing was.
    static func savedLine(_ files: [String]) -> String? {
        guard !files.isEmpty else { return nil }
        let n = files.count
        guard files.contains(where: { ($0 as NSString).lastPathComponent == ".env" }) else { return "\(n) file\(n == 1 ? "" : "s") saved" }
        return n == 1 ? ".env saved" : ".env and \(n - 1) other file\(n == 2 ? "" : "s") saved"
    }
}

/// "repo / branch", when it was removed, what was saved, time left and the commit, its size and Restore.
private struct BinRow: View {
    let entry: BinEntry
    let retentionDays: Int
    let restore: () -> Void

    var body: some View {
        let name: String = "\(entry.repoName) / \(entry.branch ?? "detached")"
        let parts: [String?] = [removed, RecyclePage.savedLine(entry.savedFiles), left, "commit " + String(entry.commit.prefix(7))]
        ResourceRow(symbol: "arrow.triangle.branch", title: name, subtitle: parts.compactMap { $0 }.joined(separator: " · "),
                    value: entry.sizeBytes > 0 ? Fmt.bytes(entry.sizeBytes) : nil) {
            Button(action: restore) { Label("Restore", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.action)
                .accessibilityLabel("Restore \(name)…")
        }
        .help(entry.worktreePath)
    }

    private var removed: String {
        let cal = Calendar.current
        if cal.isDateInToday(entry.removedAt) { return "Removed today" }
        if cal.isDateInYesterday(entry.removedAt) { return "Removed yesterday" }
        return "Removed \(Fmt.ago(entry.removedAt))"
    }

    private var left: String {
        let secs = entry.removedAt.addingTimeInterval(Double(retentionDays) * 86400).timeIntervalSinceNow
        if secs <= 0 { return "leaving soon" }
        if secs < 86400 { return "last day" }
        return "\(Int((secs / 86400).rounded(.up))) days left"
    }
}
