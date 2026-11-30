import SwiftUI
import AppKit

/// Persistent preferences: switches for settings, buttons only for immediate actions.
struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @State private var loginOn = LoginItem.isOn
    @State private var loginRefused = false
    @State private var notificationsOff = false

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }

    var body: some View {
        PageScroll {
            PageHeader(title: "Settings", subtitle: subtitle)
            // Without Pro the key field is what someone came for; with it, the license sits after the settings.
            if Edition.hasPro && !model.license.isPro { LicensePanel(compact: true) }
            general
            safety
            notifications
            if model.license.isPro { LicensePanel(compact: true) }
            AboutPanel(version: Self.version)
            Footnote(text: Edition.hasPro ? "Local only. No telemetry. No account required. The only network call checks a Pro license with Dodo Payments."
                                          : "Local only. No telemetry. No account required. This build makes no network calls.",
                     symbol: "checkmark.shield")
        }
        .onAppear { loginOn = LoginItem.isOn }
        // Checked again on return from System Settings.
        .task { notificationsOff = await Notifier.shared.notificationsOff() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { notificationsOff = await Notifier.shared.notificationsOff() }
        }
    }

    /// "SpawnSweep 0.3.0 · Pro"
    private var subtitle: String {
        let edition: String = model.license.isPro ? "Pro" : Edition.hasPro ? "Free" : "Free edition"
        return "SpawnSweep " + Self.version + " · " + edition
    }

    private var general: some View {
        Panel(title: "General") {
            VStack(spacing: 0) {
                loginRow
                Hairline()
                SettingRow(symbol: "command", title: "Command palette", subtitle: "Find a project, port, or session from anywhere.") {
                    Text("⌘⇧L").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.tint, in: Capsule())
                        .accessibilityLabel("Shortcut: Command Shift L")
                }
                Hairline()
                foldersRow
            }
            .rowCard()
        }
    }

    private var loginRow: some View {
        SettingRow(symbol: "power", title: "Launch at login",
                   subtitle: loginRefused ? "macOS didn't allow it. Check System Settings › General › Login Items."
                                          : "Keep an eye on leftovers from the menu bar.") {
            Switch(label: "Launch at login", isOn: Binding(get: { loginOn }, set: { on in
                LoginItem.set(on)
                loginOn = LoginItem.isOn
                loginRefused = on && !loginOn
            }))
        }
    }

    private var foldersRow: some View {
        let custom = model.prefs.devFolders
        let folders = custom.isEmpty ? DiskScanner.defaultDevFolders() : custom
        let list: String = folders.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: ", ")
        var line: String = folders.isEmpty ? "No default folders found. Choose where your projects live."
            : list + ". SpawnSweep looks for repositories here and in agent worktree folders."
        if model.diskScanning { line += " Scanning…" }
        return SettingRow(symbol: "folder", title: "Project folders", subtitle: line) {
            Menu {
                Button("Add Folders…") { model.chooseDevFolders() }
                if folders.count > 1 {
                    Divider()
                    ForEach(folders, id: \.self) { f in
                        Button("Stop Looking in " + (f as NSString).abbreviatingWithTildeInPath) { model.removeDevFolder(f) }
                    }
                }
            } label: {
                Text("Change…")
            }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Change project folders")
        }
    }

    private var safety: some View {
        @Bindable var model = model
        let days = model.prefs.historyDays
        let options: [Int] = Set([7, 30, 90, days]).sorted()
        return Panel(title: "Safety and privacy") {
            VStack(spacing: 0) {
                SettingRow(symbol: "eye", title: "Always preview actions", subtitle: "Review resources before anything is stopped.") {
                    Badge(text: "Always on", style: .success)
                }
                Hairline()
                SettingRow(symbol: "pin", title: "Protected list", subtitle: "Pinned sessions and protected ports you've chosen to keep.") {
                    Button("Manage") { model.go(.safety) }.buttonStyle(.quiet).accessibilityLabel("Manage protected list")
                }
                Hairline()
                SettingRow(symbol: "clock.arrow.circlepath", title: "Local activity history", subtitle: "Keep an on-device record of actions.") {
                    ClayPicker(title: "Local activity history", selection: $model.prefs.historyDays,
                               options: options.map { ($0, "\($0) days") })
                }
            }
            .rowCard()
        }
    }

    private var notifications: some View {
        @Bindable var model = model
        return Panel(title: "Notifications") {
            if notificationsOff {
                HStack(spacing: 12) {
                    WarningBanner(text: "Notifications are turned off for SpawnSweep in System Settings, so none of these arrive.")
                    Button("Open System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=app.spawnsweep.mac")!)
                    }.buttonStyle(.quiet)
                }
            }
            VStack(spacing: 0) {
                toggleRow("bell.badge", "Actionable alerts", "Get a Review or Keep choice when a finished session leaves things running.",
                          $model.prefs.actionableAlerts)
                Hairline()
                toggleRow("gauge.with.dots.needle.67percent", "Budget warnings", "Know when simulators or worktree storage exceed a budget.",
                          $model.prefs.budgetWarnings)
                Hairline()
                toggleRow("square.stack.3d.up", "New sessions", "Know when Claude Code, Codex, Cursor or another agent starts in a folder.",
                          $model.prefs.notifyNewSessions)
                Hairline()
                toggleRow("iphone", "New simulators", "Know when a simulator or Android emulator boots.", $model.prefs.notifyNewSimulators)
                Hairline()
                toggleRow("arrow.triangle.branch", "New worktrees", "Know when a git worktree appears in one of your repos.",
                          $model.prefs.notifyNewWorktrees)
            }
            .rowCard()
        }
    }

    private func toggleRow(_ symbol: String, _ title: String, _ subtitle: String, _ isOn: Binding<Bool>) -> some View {
        SettingRow(symbol: symbol, title: title, subtitle: subtitle) { Switch(label: title, isOn: isOn) }
    }
}

extension AppModel {
    /// Asks which folders hold projects, saves them, and rescans disk. Used by Settings and Welcome.
    func chooseDevFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Choose"
        panel.message = "Choose the folders where your projects live. SpawnSweep only looks inside these."
        panel.directoryURL = URL(fileURLWithPath: Shell.home)
        panel.prompt = "Add"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        // Add to what's there (starting from the defaults if none were chosen yet), skipping duplicates.
        var folders = prefs.devFolders.isEmpty ? DiskScanner.defaultDevFolders() : prefs.devFolders
        for p in panel.urls.map(\.path) where !folders.contains(p) { folders.append(p) }
        prefs.devFolders = folders
        refreshDisk()
    }

    func removeDevFolder(_ path: String) {
        var folders = prefs.devFolders.isEmpty ? DiskScanner.defaultDevFolders() : prefs.devFolders
        folders.removeAll { $0 == path }
        prefs.devFolders = folders
        refreshDisk()
    }
}

// MARK: - Rows

/// Version, source code, and Pro as the way to support the app.
private struct AboutPanel: View {
    @Environment(AppModel.self) private var model
    let version: String

    var body: some View {
        Panel(title: "About") {
            HStack(spacing: 12) {
                AppMark(size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SpawnSweep \(version)").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                    Text(Edition.hasPro ? "Free and open source. Pro unlocks cleaning and automation."
                                        : "Free edition, built from source. SpawnSweep Pro comes with the official download.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 20)
                Button { NSWorkspace.shared.open(License.repoURL) } label: { Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                    .buttonStyle(.quiet)
                if !Edition.hasPro {
                    Button { NSWorkspace.shared.open(URL(string: "https://github.com/samirmaikap/spawnsweep/releases")!) } label: { Label("Official Download", systemImage: "arrow.down.circle") }
                        .buttonStyle(.primary)
                } else if !model.license.isPro {
                    // Pro is the one way to support the app. Quiet: the key field above has this screen's primary.
                    Button { model.go(.pro) } label: { Label("Get Pro", systemImage: "crown.fill") }
                        .buttonStyle(.quiet)
                }
            }
            .padding(.vertical, 12)
            .rowCard()
        }
    }
}

/// One setting on its section's card: icon, name and what it does, and the control at the right.
private struct SettingRow<Control: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, size: 32, tone: .sage)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 20)
            control()
        }
        .padding(.vertical, 12)
    }
}

private struct Switch: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(label, isOn: $isOn).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
    }
}
