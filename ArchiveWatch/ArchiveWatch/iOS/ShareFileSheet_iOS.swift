#if os(iOS)
import SwiftUI
import UIKit

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system share sheet for a file, presented from OUTSIDE the list that
/// holds the button. A `ShareLink` in a List row closed itself about two
/// seconds after opening (iPhone Duo, 2026-12-09): the row is rebuilt under it
/// and takes its presentation along, the fault of Decision 183.
struct ShareFileSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
