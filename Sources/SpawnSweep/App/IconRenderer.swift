import SwiftUI
import AppKit

/// Renders the app icon (the AppMark's apricot moon on a cream-to-peach tile) to a 1024 px PNG. Used by scripts/bundle.sh.
enum IconRenderer {
    static func render(to path: String) {
        MainActor.assumeIsolated {
            // macOS icon grid: an 824 px tile centered on a 1024 px canvas, with room for its shadow.
            let tile = RoundedRectangle(cornerRadius: 824 * 0.235, style: .continuous)
            let view = tile.fill(LinearGradient(colors: [Theme.bg, Theme.glow1], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
                .overlay(AppMark(size: 824 * 0.58).frame(width: 824, height: 824).clipShape(tile))   // the glow stays on the tile
                .frame(width: 824, height: 824)
                .frame(width: 1024, height: 1024)
                .environment(\.colorScheme, .light)
            let r = ImageRenderer(content: view)
            r.scale = 1
            guard let img = r.nsImage, let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
