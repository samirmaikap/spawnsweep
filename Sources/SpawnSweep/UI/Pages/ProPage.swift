import SwiftUI
import AppKit

extension AppModel {
    /// Runs `action` with Pro; without it, opens the Pro page instead. The one gate every Pro button goes through.
    func requirePro(_ action: () -> Void) {
        if license.isPro { action() } else { dismissDialog(); go(.pro) }
    }

    /// Clean-ups Autopilot previewed in the last week: what Pro would have done for you.
    var previewsThisWeek: Int {
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        return activity.filter { $0.kind == .dryRun && $0.date > weekAgo }.count
    }
}

extension DialogSpec {
    /// Without Pro, a cleaning preview still lists everything (that's the value) but its button opens the Pro page.
    @MainActor mutating func lockForPro(_ model: AppModel) {
        guard !model.license.isPro, action != nil else { return }
        confirmTitle = "Unlock Pro to clean"
        destructive = false
        notes.insert("Cleaning is part of SpawnSweep Pro. Nothing here changes until you unlock it.", at: 0)
        action = DialogSpec.followUp { model.dismissDialog(); model.go(.pro) }
    }
}

/// Small "PRO" capsule for sidebar items and headings.
struct ProPill: View {
    var body: some View {
        if Edition.hasPro {
            Text("PRO").font(.system(size: 9.5, weight: .heavy)).tracking(0.8)
                .foregroundStyle(Theme.lilacText)
                .padding(.horizontal, 6).padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.lilacFill.shadow(.inner(color: Theme.clayHighlight, radius: 1.5, x: 0.5, y: 1))))
                .accessibilityLabel("Pro")
        }
    }
}

/// A contextual Pro pitch: a headline that names the problem, this Mac's real numbers, one button.
struct ProBanner: View {
    @Environment(AppModel.self) private var model
    let title: String
    let line: String
    var button = "Unlock Pro"
    /// Solid only on a screen with no other main action.
    var prominent = false

    var body: some View {
        if Edition.hasPro {
            HStack(alignment: .center, spacing: 16) {
                IconTile(symbol: "crown.fill", size: 44, tone: .lilac)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) { ProPill(); Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text) }
                    Text(line).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(button) { model.go(.pro) }
                    .buttonStyle(prominent ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(QuietButtonStyle()))
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clay(radius: 22, tint: Theme.heroTint)
        }
    }
}

/// Bottom of the sidebar while Pro isn't on: what Pro would do on this Mac right now.
struct SidebarProCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if Edition.hasPro {
            let junk = model.junk.totalBytes
            let selected = model.page == .pro
            Button { model.go(.pro) } label: {
                HStack(spacing: 10) {
                    IconTile(symbol: "crown.fill", size: 30, tone: .lilac)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("SpawnSweep Pro").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(junk > 1_000_000_000 ? "\(Fmt.bytes(junk)) ready to clean" : "Clean up and automate")
                            .font(.system(size: 11)).foregroundStyle(Theme.lilacText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 9)
                .background(ClayBackground(radius: 16, tint: Theme.heroTint, glass: false, raised: selected))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.lilacText.opacity(selected ? 0.5 : 0.2)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .accessibilityLabel("SpawnSweep Pro")
        }
    }
}

/// What Pro adds, shown with this Mac's own numbers, then how to get it.
struct ProPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pro = model.license.isPro
        PageScroll {
            PageHeader(title: "SpawnSweep Pro",
                       subtitle: pro ? "Pro is on. Everything below is unlocked on this Mac."
                                     : "Everything you use today stays free. Pro cleans the rest of your Mac and lets Autopilot do the work.")
            hero(pro: pro)
            rightNow
            features
            comparison
            trust
            LicensePanel(compact: true)
        }
    }

    private func hero(pro: Bool) -> some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { ProPill(); Text(pro ? "Unlocked" : "One-time purchase").font(.meta).foregroundStyle(Theme.secondary) }
                Text(pro ? "Clean, automate, and forget about it." : "One app for agent leftovers and your whole Mac.")
                    .heading(30).fixedSize(horizontal: false, vertical: true)
                buyButton(pro: pro).padding(.top, 8)
            }
            Spacer(minLength: 0)
            Moon(size: 130).frame(width: 150)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clay(radius: 26, tint: Theme.heroTint)
    }

    @ViewBuilder private func buyButton(pro: Bool) -> some View {
        if pro {
            Button("Open This Mac") { model.go(.mac) }.buttonStyle(.primaryLarge)
        } else if let url = License.checkoutURL {
            Button { NSWorkspace.shared.open(url) } label: { Label("Get SpawnSweep Pro", systemImage: "sparkles") }
                .buttonStyle(.primaryLarge)
        } else {
            Button("Get SpawnSweep Pro") {}.buttonStyle(.primaryLarge).disabled(true)
                .help("Checkout opens when Pro goes on sale.")
        }
    }

    private var rightNow: some View {
        let junk = model.junk, large = model.largeFiles
        let measuring = junk.scannedAt == nil || large.scannedAt == nil
        return Panel(title: "On this Mac right now") {
            HStack(spacing: 16) {
                valueTile(measuring && junk.totalBytes == 0 ? "…" : Fmt.bytes(junk.totalBytes),
                          "of junk ready to clean", "Caches, logs, developer caches, Xcode leftovers.") { model.go(.junk) }
                valueTile(measuring && large.staleBytes == 0 ? "…" : Fmt.bytes(large.staleBytes),
                          "in files untouched for 6 months", "Big files you can review and send to the Trash.") { model.go(.largeFiles) }
                valueTile("\(model.previewsThisWeek)",
                          "clean-ups Autopilot only previewed", "In the last week. With Pro, rules can ask or just do them.") { model.go(.autopilot) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func valueTile(_ value: String, _ label: String, _ note: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                Text(value).font(.system(size: 24, weight: .medium)).monospacedDigit().foregroundStyle(Theme.text)
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clay(radius: 18)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private struct Feature: Identifiable {
        var id: String { title }
        let symbol: String
        let title: String
        let text: String
    }

    private static let featureList: [Feature] = [
        Feature(symbol: "bubbles.and.sparkles", title: "Junk cleaner",
                text: "Caches, logs, npm/Yarn/Gradle caches, Xcode leftovers and old installers. Open apps and IDE history are left alone."),
        Feature(symbol: "doc.text.magnifyingglass", title: "Large & old files",
                text: "Big files you haven't opened in months, with the reason for each. They go to the Trash, so nothing is lost."),
        Feature(symbol: "laptopcomputer", title: "Instead of another cleaner",
                text: "Disk, memory and junk in the same calm place as your agent leftovers. One app, one set of safety rules."),
        Feature(symbol: "bell.badge", title: "Autopilot asks first", text: "A notification when a rule matches. One click opens the preview."),
        Feature(symbol: "bolt", title: "Autopilot acts on its own",
                text: "Rules stop leftovers and tidy worktrees by themselves, and log a way back for each change."),
        Feature(symbol: "clock", title: "Rules that run themselves",
                text: "Clean up at the end of the day, battery saver when unplugged, room to breathe when the disk runs low.")
    ]

    private var features: some View {
        Panel(title: "What Pro adds") {
            RowCard(items: Self.featureList) { ResourceRow(symbol: $0.symbol, title: $0.title, subtitle: $0.text) }
        }
    }

    private var comparison: some View {
        let rows: [(String, Bool)] = [
            ("Home and the menu bar", true),
            ("Worktrees: slim, recycle, restore", true),
            ("Disk and memory overview, junk and large-file scans", true),
            ("Autopilot dry runs and Run now", true),
            ("Clean junk and large & old files", false),
            ("Autopilot Ask first and Automatic", false),
            ("End-of-day, battery and low-disk rules acting on their own", false)
        ]
        return Panel(title: "Free and Pro") {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Text("Free").frame(width: 70)
                    HStack(spacing: 4) { ProPill() }.frame(width: 70)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
                .padding(.vertical, 10)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Hairline()
                    comparisonRow(row.0, free: row.1)
                }
            }
            .rowCard()
        }
    }

    private func comparisonRow(_ title: String, free: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer()
            mark(free).frame(width: 70)
            mark(true).frame(width: 70)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "minus")
            .font(.system(size: on ? 15 : 12, weight: .semibold))
            .foregroundStyle(on ? Theme.activeText : Theme.secondary.opacity(0.6))
            .accessibilityLabel(on ? "Included" : "Not included")
    }

    private var trust: some View {
        VStack(alignment: .leading, spacing: 8) {
            Footnote(text: "Same safety: preview first, recycle bin, nothing outside its folder", symbol: "lock.shield")
            Footnote(text: "Works offline for weeks between checks", symbol: "wifi.slash")
            Footnote(text: "Supports the free, open-source app", symbol: "heart")
        }
    }
}
