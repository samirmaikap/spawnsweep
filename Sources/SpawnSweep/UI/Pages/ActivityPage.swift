import SwiftUI

/// Record of cleanups, dry runs and recoveries, newest first by day, each with the ways back it offers.
struct ActivityPage: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all

    private enum Filter: Hashable { case all, cleanups, dryRuns }

    var body: some View {
        let entries = model.activity.filter { e in
            switch filter {
            case .all: return true
            case .cleanups: return e.kind == .cleanup
            case .dryRuns: return e.kind == .dryRun
            }
        }

        PageScroll {
            PageHeader(title: "Activity",
                       subtitle: "What SpawnSweep changed, previewed and restored, with the ways back. Kept for \(model.prefs.historyDays) days on this Mac.")
            ChipTabs(selection: $filter, options: [(.all, "All Activity"), (.cleanups, "Cleanups"), (.dryRuns, "Dry Runs")])
            if entries.isEmpty {
                emptyState
            } else {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(Self.days(entries)) { day(_: $0) }
                }
            }
            Footnote(text: "File removals can be restored during retention. Stopped processes can be relaunched, but their live state cannot be undone.")
        }
        .onAppear { model.reloadFiles() }
    }

    @ViewBuilder private var emptyState: some View {
        switch filter {
        case .all:
            EmptyState(symbol: "clock.arrow.circlepath", title: "Nothing recorded yet.",
                       message: "Cleanups, dry runs and restores appear here. History stays on this Mac for \(model.prefs.historyDays) days.")
        case .cleanups:
            EmptyState(symbol: "moon", title: "No cleanups yet.",
                       message: "When something is put away, it's recorded here with its way back.")
        case .dryRuns:
            EmptyState(symbol: "sparkles", title: "No dry runs yet.",
                       message: "When an Autopilot rule in dry-run mode matches something, it's recorded here. Nothing changes.")
        }
    }

    // MARK: - Days

    struct Day: Identifiable {
        /// The day's midnight.
        let id: Date
        let entries: [ActivityEntry]
    }

    /// Newest day first, and the newest entry first within it.
    static func days(_ entries: [ActivityEntry], calendar: Calendar = .current) -> [Day] {
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in Day(id: day, entries: byDay[day, default: []].sorted { $0.date > $1.date }) }
    }

    /// "Today", "Yesterday", otherwise "Tuesday, November 24" in the Mac's own words.
    static func dayTitle(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private func day(_ day: Day) -> some View {
        Panel(title: Self.dayTitle(day.id)) {
            RowCard(items: day.entries) { entry($0) }
        }
    }

    private func entry(_ e: ActivityEntry) -> some View {
        let time: String = e.date.formatted(date: .omitted, time: .shortened)
        return ResourceRow(symbol: symbol(e), title: e.title, subtitle: e.detail.isEmpty ? time : time + " · " + e.detail) {
            recoveries(e)
        }
        .accessibilityElement(children: .contain)
    }

    /// Up to two ways back sit on the row. More go in a menu, so they never push the words off it.
    @ViewBuilder private func recoveries(_ e: ActivityEntry) -> some View {
        if e.recovery.count > 2 {
            Menu {
                ForEach(Array(e.recovery.enumerated()), id: \.offset) { _, r in
                    Button(Self.menuTitle(r)) { recover(r, from: e) }
                }
            } label: {
                Text("\(e.recovery.count) Ways Back")
            }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("\(e.recovery.count) ways back from \(e.title)")
        } else {
            ForEach(Array(e.recovery.enumerated()), id: \.offset) { _, r in button(r, from: e) }
        }
    }

    @ViewBuilder private func button(_ r: Recovery, from e: ActivityEntry) -> some View {
        let says: String = Self.menuTitle(r) + ", " + e.title
        if case .restoreWorktree = r {
            Button { recover(r, from: e) } label: { Label(Self.buttonTitle(r), systemImage: "arrow.uturn.backward") }
                .buttonStyle(.action)
                .accessibilityLabel(says)
        } else {
            Button(Self.buttonTitle(r)) { recover(r, from: e) }
                .buttonStyle(.quiet)
                .help(Self.menuTitle(r))
                .accessibilityLabel(says)
        }
    }

    private static func buttonTitle(_ r: Recovery) -> String {
        switch r {
        case .relaunch: return "Relaunch"
        case .restoreWorktree: return "Restore"
        case .reinstallDependencies: return "Reinstall Dependencies"
        case .bootSimulator: return "Boot Simulator"
        case .startContainers: return "Start Stack"
        case .reviewRule: return "Review Rule"
        }
    }

    /// The button's words, and what it acts on where that tells two of a kind apart.
    private static func menuTitle(_ r: Recovery) -> String {
        switch r {
        case .relaunch(let command, _): return "Relaunch " + (command.count > 60 ? command.prefix(60) + "…" : command)
        case .reinstallDependencies(let path): return "Reinstall Dependencies in " + (path as NSString).lastPathComponent
        default: return buttonTitle(r)
        }
    }

    /// What the entry is about, read from its way back (or its kind when it has none).
    private func symbol(_ e: ActivityEntry) -> String {
        switch e.recovery.first {
        case .relaunch: return "terminal"
        case .restoreWorktree: return "archivebox"
        case .reinstallDependencies, .startContainers: return "shippingbox"
        case .bootSimulator: return "iphone"
        case .reviewRule: return "sparkles"
        case nil: return e.kind == .dryRun ? "sparkles" : e.kind == .cleanup ? "moon" : "clock"
        }
    }

    // MARK: - Recovery, always through a preview

    private func recover(_ r: Recovery, from e: ActivityEntry) {
        let model = model
        switch r {
        case .reviewRule:
            model.go(.autopilot)
        case .restoreWorktree(let id):
            if let b = model.bin.first(where: { $0.id == id }) {
                model.reviewRestore(b)
            } else {
                model.present(DialogSpec(icon: "archivebox", title: "No longer in the recycle bin.",
                                         subtitle: "This worktree was already restored, or its retention period ended.", confirmTitle: "OK"))
            }
        default:
            var spec = preview(r)
            spec.action = DialogSpec.followUp {
                model.runRecovery(r, from: e)
                model.dismissDialog()
            }
            model.present(spec)
        }
    }

    private func preview(_ r: Recovery) -> DialogSpec {
        func tilde(_ p: String) -> String { (p as NSString).abbreviatingWithTildeInPath }
        switch r {
        case .relaunch(let command, let cwd):
            return DialogSpec(icon: "arrow.clockwise", title: "Relaunch this command?", subtitle: tilde(cwd),
                              notes: ["It runs again in the same folder as a new process. State from the earlier run, such as in-memory data, isn't restored."],
                              confirmTitle: "Relaunch",
                              custom: AnyView(Text(command).font(.mono(12)).foregroundStyle(Theme.text).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))))
        case .reinstallDependencies(let path):
            return DialogSpec(icon: "shippingbox", title: "Reinstall dependencies?", subtitle: tilde(path),
                              notes: ["Runs the project's install command (pnpm, yarn, bun or npm, based on its lockfile) in the background. Source files aren't touched."],
                              confirmTitle: "Reinstall")
        case .bootSimulator(let udid):
            let d = (model.workspace.devices + model.disk.simulatorDevices).first { $0.udid == udid }
            return DialogSpec(icon: "iphone", title: "Boot \(d?.name ?? "this simulator")?", subtitle: d?.runtime ?? udid,
                              notes: ["The simulator starts in the background. Its apps and data are as you left them."],
                              confirmTitle: "Boot simulator")
        case .startContainers(let ids):
            return DialogSpec(icon: "shippingbox", title: "Start the stack again?",
                              subtitle: "\(ids.count) container\(ids.count == 1 ? "" : "s")",
                              notes: ["Docker starts the same containers. Volumes and data are as they were."],
                              confirmTitle: "Start stack")
        case .restoreWorktree, .reviewRule:
            return DialogSpec(title: r.label, subtitle: "", confirmTitle: r.label)   // handled in recover(_:from:)
        }
    }
}
