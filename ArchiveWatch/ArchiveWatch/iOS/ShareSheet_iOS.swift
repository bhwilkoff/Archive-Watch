#if os(iOS)
import SwiftUI
import UIKit

/// Opens the system share sheet for a link or a file (Decision 190).
///
/// Every share button uses this, never `ShareLink`: in the Library tab a
/// `ShareLink`'s sheet closed itself within a second of opening, from a row, a
/// menu, a toolbar or a film page (iPhone Duo, iOS 27.1, 2026-12-10), with no
/// view of ours rebuilt. One `.sheet` outside the navigation stack holds.
struct ShareAction {
    fileprivate var present: (URL) -> Void = { _ in assertionFailure("no presentsShareSheet() above") }
    func callAsFunction(_ url: URL) { present(url) }
}

extension EnvironmentValues {
    @Entry var share = ShareAction()
}

extension View {
    /// Goes on each navigation stack, and on a modal that has a share button.
    func presentsShareSheet() -> some View { modifier(ShareSheetPresenter()) }
}

/// For a modal that presents its own share sheet: the action is read below
/// `presentsShareSheet()`, which the modal's own view is not.
struct ShareButton<Content: View>: View {
    let url: URL
    @ViewBuilder let label: () -> Content
    @Environment(\.share) private var share

    var body: some View { Button { share(url) } label: { label() } }
}

private struct ShareSheetPresenter: ViewModifier {
    private struct Shared: Identifiable {
        let url: URL
        let id = UUID()
    }
    @State private var shared: Shared?

    func body(content: Content) -> some View {
        content
            .environment(\.share, ShareAction { shared = Shared(url: $0) })
            .sheet(item: $shared) { ActivitySheet(url: $0.url).ignoresSafeArea() }
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#if DEBUG && SHOTS
// The screenshot copy's Gallery opens these; the views stay private to the app.
@MainActor func shotsActivity(_ url: URL) -> some View { ActivitySheet(url: url) }
#endif

#endif
