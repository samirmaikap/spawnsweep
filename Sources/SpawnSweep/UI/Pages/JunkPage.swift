import SwiftUI
import AppKit

/// This Mac › Junk: what each kind holds, its own preview, and one button for the safe kinds.
struct JunkPage: View {
    @Environment(AppModel.self) private var model
    private var junk: JunkStore { model.junk }
    private var firstScan: Bool { junk.scanning && junk.scannedAt == nil }

    /// Opens a cleaning preview. Without Pro it still lists everything, and its button leads to Pro.
    private func open(_ ids: [String]) {
        var spec = model.junk.review(ids)
        spec.lockForPro(model)
        model.present(spec)
    }

    var body: some View {
        PageScroll {
            header
            if !model.license.isPro && model.junk.safeBytes > 0 {
                ProBanner(title: "\(Fmt.bytes(model.junk.safeBytes)) of junk, ready when you are",
                          line: "Pro clears it with a preview first and leaves open apps and IDE history alone. No second cleaner needed.")
            }
            if firstScan {
                SkeletonRows(count: 6)
            } else if junk.categories.isEmpty {
                EmptyState(symbol: "sparkles", title: "Nothing to clear.", message: "No caches, logs, or leftovers worth cleaning right now.")
            } else {
                VStack(spacing: 0) {
                    ForEach(junk.categories) { c in
                        if c.id != junk.categories.first?.id { Hairline() }
                        row(c)
                    }
                }
                .rowCard()
            }
            notes
            if !firstScan && !junk.categories.isEmpty { bar }
        }
    }

    private var header: some View {
        // Redrawn on a timer, so "Scanned just now" gets older.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            PageHeader(back: ("This Mac", { model.go(.mac) }), title: "Junk", subtitle: subtitle) {
                Button { junk.scan() } label: { Label(junk.scanning ? "Scanning…" : "Rescan", systemImage: "arrow.clockwise") }
                    .buttonStyle(.quietLarge)
                    .disabled(junk.scanning)
            }
        }
    }

    private var subtitle: String {
        if firstScan { return "Measuring caches, logs, and leftovers…" }
        let total: String = junk.totalBytes > 0 ? "\(Fmt.bytes(junk.totalBytes)) of caches" : "Caches"
        let line = total + ", logs and leftovers apps don't clean up."
        return junk.scanning ? line + " Scanning…" : line + " Scanned \(Fmt.ago(junk.scannedAt))."
    }

    private func row(_ c: JunkCategory) -> some View {
        let count: String = "\(c.items.count) item\(c.items.count == 1 ? "" : "s") · "
        return ResourceRow(symbol: c.symbol, title: c.title, subtitle: (c.unreadable ? "" : count) + c.note,
                           value: c.unreadable ? "Private" : Fmt.bytes(c.bytes)) {
            if c.unreadable {
                Button("Open Trash") { NSWorkspace.shared.open(URL(fileURLWithPath: Shell.home + "/.Trash")) }.buttonStyle(.quiet)
            } else {
                Button(c.id == "trash" ? "Empty Trash" : "Review") { open([c.id]) }
                    .buttonStyle(QuietButtonStyle(destructive: c.id == "trash"))
                    .disabled(junk.scanning)
                    .accessibilityLabel(c.id == "trash" ? "Empty Trash…" : "Review \(c.title)")
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Footnote(text: "SpawnSweep only cleans things apps and tools can rebuild. Documents, photos and projects are never touched here.",
                     symbol: "checkmark.shield")
            // Totals differ between cleaners because each counts different things; say what this one counts.
            Footnote(text: "Other cleaners may show a different total. SpawnSweep counts developer caches (npm, Yarn, Gradle, Homebrew) that most skip, and leaves out system caches that need an admin password, Apple's own caches, open apps' caches, and IDE local history.")
        }
    }

    private var bar: some View {
        let groups = junk.categories.filter { JunkStore.safeIDs.contains($0.id) && $0.bytes > 0 }.count
        let bytes = Fmt.bytes(junk.safeBytes)
        let title: String = junk.safeBytes > 0 ? "\(groups) safe group\(groups == 1 ? "" : "s") · \(bytes)"
                                               : "Nothing rebuildable to clean right now."
        return BottomBar(title: title, subtitle: "Apps and tools rebuild them as needed. Old installers and Trash stay until you review them.") {
            Button { open(JunkStore.safeIDs) } label: {
                Label(junk.safeBytes > 0 ? "Clean \(bytes)" : "Clean", systemImage: model.license.isPro ? "sparkles" : "lock.fill")
            }
            .buttonStyle(.primaryLarge)
            .disabled(junk.scanning || junk.safeBytes == 0)
            .accessibilityLabel("Clean safe junk")
        }
    }
}
