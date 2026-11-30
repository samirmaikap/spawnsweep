import SwiftUI

/// How full the startup disk is, and how much of the used part can be freed. The whole panel is a button to Home.
/// It reads `model` from the environment and takes the width it's given, so it also works outside the sidebar.
struct StorageBar: View {
    @Environment(AppModel.self) private var model
    /// The menu bar popover shows the title row and the bar alone: no caption and no panel.
    var bare = false
    /// Wraps the click, so the popover can bring the main window forward first.
    var run: (@escaping () -> Void) -> Void = { $0() }

    var body: some View {
        let v = model.system.volume
        // `total` stays 0 until the volume has been read; "0 free" would be wrong, so no figure is shown before that.
        let known = v.total > 0
        let free = "\(Self.size(v.free)) free"
        let caption = Self.caption(total: v.total, free: v.free, freeable: model.reclaimableDisk)
        let summary = known ? "\(free) of \(Self.size(v.total))" : caption
        Button { run { model.go(.home) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Macintosh HD").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if known { Text(free).font(.system(size: 11.5, weight: .medium)) }
                }
                .foregroundStyle(Theme.text)
                bar(v, freeable: Self.freeable(model.reclaimableDisk, used: v.used))
                if !bare {
                    // Finder's sizes can carry two decimals, too wide for the sidebar on one line.
                    ViewThatFits(in: .horizontal) {
                        Text(caption)
                        Text(caption.replacingOccurrences(of: " · ", with: "\n"))
                    }
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
            }
            .monospacedDigit()
            .padding(bare ? 0 : 14)
            .background(Theme.surface.opacity(bare ? 0 : 0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(summary)
        .accessibilityLabel("Macintosh HD, \(summary)")
        .accessibilityValue(known ? caption : "")
        .accessibilityHint("Opens Home")
    }

    /// Used space from the left, with the part that can be freed laid over its right end.
    private func bar(_ v: VolumeStats, freeable: Int64) -> some View {
        let low = Self.isLow(total: v.total, free: v.free)
        return GeometryReader { geo in
            let point = geo.size.width / CGFloat(max(v.total, 1))   // the width of one byte
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.barTrack)
                Capsule().fill(LinearGradient(colors: low ? [Theme.accentBright] : [Theme.barNeutralLight, Theme.barNeutral],
                                              startPoint: .leading, endPoint: .trailing))
                    .frame(width: point * CGFloat(v.used))
                if freeable > 0 {
                    // On a low disk the used part is already bright orange, so a white wash marks this part instead.
                    Capsule().fill(low ? Theme.surface.opacity(0.55) : Theme.accentBright.opacity(0.6))
                        .frame(width: point * CGFloat(freeable))
                        .offset(x: point * CGFloat(v.used - freeable))
                }
            }
        }
        .frame(height: 8)
    }

    /// Decimal units, as Finder writes them.
    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// What can be freed is part of what's used, so it's never shown larger than that or below zero.
    private static func freeable(_ bytes: Int64, used: Int64) -> Int64 { min(max(bytes, 0), used) }

    static func caption(total: Int64, free: Int64, freeable: Int64) -> String {
        guard total > 0 else { return "Checking space…" }
        let used = VolumeStats(total: total, free: free).used
        let part = Self.freeable(freeable, used: used)
        return "\(size(used)) used" + (part > 0 ? " · \(size(part)) can be freed" : "")
    }

    /// Under 10% free.
    static func isLow(total: Int64, free: Int64) -> Bool { total > 0 && free < total / 10 }
}
