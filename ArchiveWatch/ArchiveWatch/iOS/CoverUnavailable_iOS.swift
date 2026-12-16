#if os(iOS)
import SwiftUI

/// A full-screen cover with nothing to play. A cover has no bar and no swipe, so
/// without a button here the only way out was to quit the app.
struct CoverUnavailable: View {
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "tv.slash")
        } actions: {
            Button("Close") { dismiss() }.secondaryButton()
        }
    }
}
#endif
