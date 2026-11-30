import SwiftUI

/// Main window: glass sidebar, page content, and a dimmed backdrop under dialogs.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False while the window is closed, minimized, on another Space or fully covered. macOS keeps a closed SwiftUI
    /// window alive, so without this the whole glass UI redraws after every scan with nobody looking.
    @State private var isOnScreen = true

    var body: some View {
        Group {
            if isOnScreen { content } else { Theme.bg.ignoresSafeArea().frame(minWidth: 1040, minHeight: 720) }
        }
        .background(WindowVisibility { isOnScreen = $0 })
    }

    private var content: some View {
        ZStack {
            HStack(spacing: 0) {
                Sidebar()
                    .frame(width: 248)
                    .padding(10)
                    .padding(.top, 32)   // the panel floats below the window's close, minimise and zoom buttons
                ZStack(alignment: .topTrailing) {
                    page
                        .transition(.opacity)
                        .id(model.page)
                    // Home has its own search capsule, and a session's buttons sit where the hint would.
                    if model.page != .home { PaletteHint().padding(.top, 16).padding(.trailing, 32) }
                }
            }
            .background(Canvas())   // behind the sidebar too, so its glass has the glows to pick up
            .allowsHitTesting(!isCovered)
            // That stops only the pointer; disabling keeps the keyboard off the page and sidebar too. All three are
            // always applied. `behindDialog` stops the buttons from looking disabled.
            .disabled(isCovered)
            .environment(\.behindDialog, isCovered)

            // The page is only dimmed, by a layer that exists while something is open. A modifier that comes and goes
            // on the page itself would rebuild it, losing its scroll position and state.
            if model.dialog != nil {
                Color.black.opacity(0.22).ignoresSafeArea()
                    .onTapGesture { dismissUnlessRunning() }
                DialogView()
                    .transition(.scale(scale: 0.97).combined(with: .opacity))
            }
            if model.paletteOpen {
                Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { model.paletteOpen = false }
                CommandPalette()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.dialog?.id)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.paletteOpen)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.page)
        .background(Theme.bg)
        .ignoresSafeArea()
        .frame(minWidth: 1040, minHeight: 720)
        .onKeyPress(.escape) {
            if model.paletteOpen { model.paletteOpen = false; return .handled }
            if model.dialog != nil { dismissUnlessRunning(); return .handled }
            return .ignored
        }
        .background(
            Button("") { model.paletteOpen.toggle() }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
        )
    }

    /// A dialog or the command palette is up, over the page and sidebar.
    private var isCovered: Bool { model.dialog != nil || model.paletteOpen }

    /// A backdrop click or Escape leaves a running action on screen, so its result is seen.
    private func dismissUnlessRunning() {
        if case .running = model.dialog?.phase {} else { model.dismissDialog() }
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .home:
            if let folder = model.sessionDetail { SessionDetailPage(folder: folder) } else { HomePage() }
        case .mac: MacOverviewPage()
        case .junk: JunkPage()
        case .largeFiles: LargeFilesPage()
        case .spaceLens: SpaceLensPage()
        case .storage:
            if let repo = model.repoDetail { WorktreeDetailPage(repoPath: repo) } else { StoragePage() }
        case .recycle: RecyclePage()
        case .autopilot: AutopilotPage()
        case .connections: ConnectionsPage()
        case .safety: SafetyPage()
        case .activity: ActivityPage()
        case .settings: SettingsPage()
        case .welcome: WelcomePage()
        case .pro: ProPage()
        }
    }
}

struct PaletteHint: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { model.paletteOpen = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
                Text("⌘ K")
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .clay(radius: 12, glass: true)
        }
        .buttonStyle(.bare)
        .help("Find a project, port, or session")
    }
}

/// Floating glass sidebar: brand, grouped pages, then the storage bar and Settings pinned at the bottom. What sits
/// inside is solid.
struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                AppMark(size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("SpawnSweep").font(.display(18)).tracking(-0.4).foregroundStyle(Theme.text)
                        if model.license.isPro { ProPill() }
                    }
                    Text("Cleanup stays on your Mac.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.leading, 18)
            .padding(.top, 34)
            .padding(.bottom, 16)

            // Scrolls when the window is too short for every section.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Page.sections, id: \.0) { title, pages in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(1.2)
                                .foregroundStyle(Theme.secondary.opacity(0.9))
                                .padding(.leading, 12).padding(.bottom, 4)
                                .accessibilityLabel(title)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(pages) { p in SidebarItem(page: p, selected: model.page.sidebarPage == p) }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)   // room for the last row's selection shadow
            }
            .scrollIndicators(.never)

            if Edition.hasPro && !model.license.isPro { SidebarProCard().padding(.vertical, 6) }
            // No space of its own above: at the 720 minimum height every point counts, and the scroll content ends with 12.
            StorageBar().padding(.horizontal, 12)
            SidebarItem(page: .settings, selected: model.page == .settings)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .clay(radius: 26)
    }
}

struct SidebarItem: View {
    @Environment(AppModel.self) private var model
    let page: Page
    let selected: Bool
    @State private var hover = false

    /// The number beside a page, its colours, and what it counts for VoiceOver. Nothing at zero.
    private var badge: (count: Int, ink: Color, fill: Color, counts: String)? {
        let b: (count: Int, ink: Color, fill: Color, counts: String)
        switch page {
        case .home: b = (model.attentionSessions.count, Theme.accentText, Theme.accentFill, "Need attention")
        case .recycle: b = (model.bin.count, Theme.secondary, Theme.tint, "In the bin")
        case .safety: b = (model.workspace.tunnels.count, .white, Theme.rose, "Open tunnels")
        default: return nil
        }
        return b.count > 0 ? b : nil
    }

    var body: some View {
        let pro = Edition.hasPro && !model.license.isPro && [.mac, .autopilot].contains(page)
        let badge = self.badge
        Button { model.go(page) } label: {
            HStack(spacing: 11) {
                IconTile(symbol: page.symbol, size: 28,
                         tone: ClayTone(fill: selected ? Theme.accentFill : Theme.tint.opacity(0.8),
                                        glyph: selected ? Theme.accentText : Theme.secondary))
                Text(page.title).font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.text.opacity(selected ? 1 : 0.85))
                Spacer(minLength: 4)
                if pro { ProPill() }
                if let badge {
                    Text("\(badge.count)").font(.system(size: 11, weight: page == .safety ? .bold : .semibold)).monospacedDigit()
                        .foregroundStyle(badge.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(badge.fill, in: Capsule())
                }
            }
            .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 4)
            .background {
                if selected || hover {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.surface.opacity(selected ? 0.85 : 0.4))
                        .shadow(color: selected ? Theme.clayShadow : .clear, radius: 8, y: 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .accessibilityLabel(page.title)
        .accessibilityValue([pro ? "Pro" : nil, badge.map { "\($0.counts): \($0.count)" }].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Reports whether the window holding it can be seen at all (`NSWindow.occlusionState`), now and on every change.
struct WindowVisibility: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> Probe { Probe(onChange: onChange) }
    func updateNSView(_ view: Probe, context: Context) { view.onChange = onChange }

    final class Probe: NSView {
        var onChange: (Bool) -> Void
        private var token: NSObjectProtocol?

        init(onChange: @escaping (Bool) -> Void) { self.onChange = onChange; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                           object: window, queue: .main) { [weak self] _ in self?.report() }
            report()
        }

        private func report() {
            guard let window else { return }
            onChange(window.occlusionState.contains(.visible))
        }

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }
}
