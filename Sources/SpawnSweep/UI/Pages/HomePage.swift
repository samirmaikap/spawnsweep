import SwiftUI

/// Home: what's running on this Mac. A placeholder until its lists are built.
struct HomePage: View {
    var body: some View {
        PageScroll {
            Text("Home").heading(30)
            ClaudePaneBanner()
        }
    }
}
