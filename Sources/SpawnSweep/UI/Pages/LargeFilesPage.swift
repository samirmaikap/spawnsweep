import SwiftUI
import AppKit

/// Big files the user may not need, with the reason each one stands out. Nothing moves without a preview.
struct LargeFilesPage: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all
    @State private var sort: Sort = .size

    private var store: LargeFileStore { model.largeFiles }

    private enum Filter: String, CaseIterable {
        case all = "All", stale = "Not opened in 6 months", downloads = "Downloads", videos = "Videos", installers = "Installers & archives"
        func matches(_ f: LargeFile) -> Bool {
            switch self {
            case .all: return true
            case .stale: return f.stale
            case .downloads: return f.inDownloads
            case .videos: return f.kind == .video
            case .installers: return f.kind == .installer || f.kind == .archive
            }
        }
    }
    private enum Sort: String, CaseIterable { case size = "Size", oldest = "Oldest first" }
    private static let sizes: [(Int64, String)] = [(50_000_000, "50 MB"), (100_000_000, "100 MB"), (500_000_000, "500 MB"), (1_000_000_000, "1 GB")]

    var body: some View {
        let all = store.files
        let f = all.contains(where: filter.matches) ? filter : .all
        let list = sort == .size ? all.filter(f.matches)
            : all.filter(f.matches).sorted { ($0.touched ?? .distantFuture) < ($1.touched ?? .distantFuture) }
        PageScroll {
            header
            if store.scannedAt == nil {
                SkeletonRows(count: 6)
            } else if all.isEmpty {
                EmptyState(symbol: "checkmark.seal", title: "No large files here",
                           message: "Nothing over \(label(store.minBytes)) turned up in your home folder. Try a smaller size.")
            } else {
                if !model.license.isPro && store.staleBytes > 0 {
                    ProBanner(title: "\(Fmt.bytes(store.staleBytes)) you haven't opened in months",
                              line: "Look through everything here for free. Pro sends what you pick to the Trash, with a preview first and nothing deleted for good.")
                }
                toolbar(all, active: f, visible: list)
                files(list)
            }
            Footnote(text: "Found with Spotlight in your home folder. Library, apps, and hidden folders are skipped. Nothing moves without a preview.",
                     symbol: "magnifyingglass")
        }
        .safeAreaInset(edge: .bottom) { selectionBar }
        .animation(.easeOut(duration: 0.2), value: store.selected.isEmpty)
    }

    private func label(_ b: Int64) -> String { Self.sizes.first { $0.0 == b }?.1 ?? Fmt.bytes(b) }

    // MARK: - Header

    private var header: some View {
        // Redrawn on a timer, so "Checked just now" gets older.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            PageHeader(back: ("This Mac", { model.go(.mac) }), title: "Large & old files", subtitle: subtitle) {
                ClayPicker(title: "Minimum size", selection: Binding(get: { store.minBytes }, set: { store.minBytes = $0; store.scan() }),
                           options: Self.sizes.map { ($0.0, "Over " + $0.1) })
                Button(store.scanning ? "Scanning…" : "Scan Again") { store.scan() }
                    .buttonStyle(.quietLarge).disabled(store.scanning)
            }
        }
    }

    private var subtitle: String {
        let line: String = "Files over \(label(store.minBytes)) in your home folder, \(sort == .size ? "biggest" : "oldest") first."
        return store.scannedAt == nil ? line + " Looking…" : line + " Checked \(Fmt.ago(store.scannedAt))."
    }

    // MARK: - Filter, sort, select

    private func toolbar(_ all: [LargeFile], active: Filter, visible: [LargeFile]) -> some View {
        let paths = visible.map(\.path)
        let allPicked = !paths.isEmpty && store.selected.isSuperset(of: paths)
        let controls = HStack(spacing: 10) {
            Button(allPicked ? "Clear Selection" : "Select All") {
                if allPicked { store.selected.subtract(paths) } else { store.selected.formUnion(paths) }
            }
            .buttonStyle(.quiet)
            ClayPicker(title: "Sort files", selection: $sort, options: Sort.allCases.map { ($0, "Sort: " + $0.rawValue) })
        }
        .fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { filterChips(all, active: active).fixedSize(); Spacer(minLength: 0); controls }
            VStack(alignment: .leading, spacing: 10) { filterChips(all, active: active); controls }
        }
    }

    /// "All · 38 GB", then each filter that matches something, with how many.
    private func filterChips(_ all: [LargeFile], active: Filter) -> some View {
        ChipTabs(selection: Binding(get: { active }, set: { filter = $0 }),
                 options: Filter.allCases.compactMap { f in
                     if f == .all { return (f, "All · \(Fmt.bytes(store.totalBytes))") }
                     let n = all.filter(f.matches).count
                     return n > 0 ? (f, "\(f.rawValue) · \(n)") : nil
                 })
            .monospacedDigit()
    }

    // MARK: - Rows

    private func files(_ list: [LargeFile]) -> some View {
        RowCard(items: list) { file in
            LargeFileCard(file: file, selected: store.selected.contains(file.path),
                          toggle: { store.selected.formSymmetricDifference([file.path]) },
                          trash: { model.reviewTrash([file]) })
        }
        .animation(.easeOut(duration: 0.2), value: list.map(\.id))
    }

    @ViewBuilder private var selectionBar: some View {
        let picked = store.files.filter { store.selected.contains($0.path) }
        if !picked.isEmpty {
            let bytes = picked.reduce(Int64(0)) { $0 + $1.bytes }
            BottomBar(title: "\(picked.count) selected · \(Fmt.bytes(bytes))",
                      subtitle: "They go to the Trash, so you can put any back.") {
                Button("Clear") { store.selected = [] }.buttonStyle(.quietLarge).accessibilityLabel("Clear selection")
                Button { model.reviewTrash(picked) } label: {
                    Label(model.license.isPro ? "Move to Trash…" : "Clean with Pro", systemImage: model.license.isPro ? "trash" : "lock.fill")
                }
                .buttonStyle(.primaryLarge)
            }
            .padding(.leading, EdgeInsets.home.leading).padding(.trailing, EdgeInsets.home.trailing).padding(.bottom, 16)
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// One large file as a row: tick it, what it is, where and why it may be worth removing, how big, and Reveal.
/// Everything left of Reveal ticks it.
struct LargeFileCard: View {
    let file: LargeFile
    let selected: Bool
    let toggle: () -> Void
    let trash: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) { facts }
                .buttonStyle(.plain)
                .accessibilityLabel(selected ? "Deselect \(file.name)" : "Select \(file.name)")
                .accessibilityValue([Fmt.bytes(file.bytes), file.folder, file.insight].filter { !$0.isEmpty }.joined(separator: ", "))
                .accessibilityAddTraits(selected ? .isSelected : [])
            Button("Reveal") { reveal() }.buttonStyle(.quiet).accessibilityLabel("Reveal \(file.name) in Finder")
            more
        }
        .help(file.path)
        .contextMenu { menu }
    }

    private var facts: some View {
        HStack(spacing: 12) {
            CheckBox(on: selected)
            IconTile(symbol: file.kind.symbol, size: 34, tone: .sage)
            text
            Spacer(minLength: 0)
            Text(Fmt.bytes(file.bytes)).font(.system(size: 13.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.text)
                .lineLimit(1).fixedSize().frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(file.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                .lineLimit(1).truncationMode(.middle)
            HStack(spacing: 0) {
                Text(file.folder).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                if !file.insight.isEmpty {
                    Text(" · " + file.insight)
                        .fontWeight(file.strong ? .medium : .regular)
                        .foregroundStyle(file.strong ? Theme.amberText : Theme.secondary)
                        .lineLimit(1).layoutPriority(1)   // the reason stays whole; the folder gives way
                }
            }
            .font(.system(size: 12))
        }
    }

    private var more: some View {
        Menu { menu } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondary)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("More actions for \(file.name)")
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)]) }

    @ViewBuilder private var menu: some View {
        Button("Reveal in Finder") { reveal() }
        Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: file.path)) }
        Divider()
        Button("Move to Trash…", action: trash)
    }
}

extension AppModel {
    /// One preview for a set of large files. Each is checked again before it moves to the Trash.
    func reviewTrash(_ list: [LargeFile]) {
        let n = list.count, total = list.reduce(Int64(0)) { $0 + $1.bytes }
        var spec = DialogSpec(icon: "trash",
                              title: n == 1 ? "Move \(list[0].name) to the Trash?" : "Move \(n) large files to the Trash?",
                              subtitle: "About \(Fmt.bytes(total)) comes back once you empty the Trash.",
                              items: list.map { DialogItem(id: $0.path, label: $0.name, detail: ([Fmt.bytes($0.bytes)] + $0.reasons.prefix(1)).joined(separator: " · ")) },
                              notes: ["They stay in the Trash until you empty it, so you can still put any back."],
                              confirmTitle: "Move to Trash")
        spec.activityTitle = "Moved \(n) large file\(n == 1 ? "" : "s") to the Trash"
        spec.runningNote = "Checking each file again before it moves."
        let store = largeFiles
        spec.action = { chosen in
            let o = Edition.pro?.trash(list.filter { chosen.contains($0.path) }) ?? Actions.Outcome()
            let gone = Set(chosen.filter { !FileManager.default.fileExists(atPath: $0) })
            Task { @MainActor in store.remove(gone) }
            return o
        }
        spec.lockForPro(self)
        present(spec)
    }
}
