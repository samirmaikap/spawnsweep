import SwiftUI

/// Onboarding: choose folders, optionally connect an agent and allow notifications, then explore.
struct WelcomePage: View {
    @Environment(AppModel.self) private var model
    @State private var notifications: Bool?   // nil until asked; the answer only arrives after a request

    var body: some View {
        PageScroll {
            hero
            Panel(title: "Three steps") {
                HStack(alignment: .top, spacing: 16) {
                    foldersStep
                    toolsStep
                    notificationsStep
                }
                .fixedSize(horizontal: false, vertical: true)   // the three cards as tall as the tallest
            }
            Button("Explore Workspace") {
                model.prefs.onboarded = true
                model.go(.home)
                model.refreshDisk()
            }
            .buttonStyle(.primaryLarge)
        }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            Moon(size: 120).padding(.top, 10)
            Text("Welcome to SpawnSweep").font(.system(size: 34, weight: .medium)).tracking(-0.8).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("SpawnSweep finds agent leftovers locally. Every cleanup starts with a preview.")
                .font(.system(size: 15)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .clay(radius: 26, tint: Theme.heroTint)
    }

    private var foldersStep: some View {
        let folders = model.prefs.devFolders
        let text: String = folders.isEmpty ? "SpawnSweep looks for repositories in the folders you pick."
            : "\(folders.count) folder\(folders.count == 1 ? "" : "s") chosen: "
                + folders.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        return StepCard(symbol: "folder", title: "Choose your project folders", text: text,
                        badge: folders.isEmpty ? Badge(text: "Required") : Badge(text: "Chosen", style: .success)) {
            Button { model.chooseDevFolders() } label: { Label("Add Folders…", systemImage: "plus") }.buttonStyle(.action)
        }
    }

    private var toolsStep: some View {
        let tools = Integrations.installedTools()
        let text: String = tools.isEmpty ? "No AI coding tools found on this Mac yet."
            : "Found on this Mac: " + tools.map(\.rawValue).joined(separator: ", ") + "."
        return StepCard(symbol: "powerplug", title: "Your AI tools", text: text,
                        badge: tools.isEmpty ? Badge(text: "Optional") : Badge(text: "Found \(tools.count)")) {
            Button("See Connections") { model.go(.connections) }.buttonStyle(.quiet)
        }
    }

    private var notificationsStep: some View {
        StepCard(symbol: "bell", title: "Notifications", text: notificationText, badge: notificationBadge) {
            Button("Allow") { Notifier.shared.requestPermission { notifications = $0 } }
                .buttonStyle(.quiet)
                .disabled(notifications == true)
                .accessibilityLabel("Allow notifications")
        }
    }

    private var notificationBadge: Badge {
        switch notifications {
        case nil: return Badge(text: "Optional")
        case true?: return Badge(text: "On", style: .success)
        case false?: return Badge(text: "Off")
        }
    }

    private var notificationText: String {
        switch notifications {
        case nil: return "Review idle resources without opening the app."
        case true?: return "You'll get a Review or Keep choice when a finished session leaves things running."
        case false?: return "Notifications are off. Turn them on in System Settings › Notifications."
        }
    }
}

/// One of the three setup steps: tile and state, what it is, and its one button at the bottom.
private struct StepCard<Action: View>: View {
    let symbol: String
    let title: String
    let text: String
    let badge: Badge
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                IconTile(symbol: symbol, size: 40, tone: .mint)
                Spacer(minLength: 8)
                badge
            }
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(5)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            action()
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity, alignment: .topLeading)
        .clay(radius: 22)
    }
}
