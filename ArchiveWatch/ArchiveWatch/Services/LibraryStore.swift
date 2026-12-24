import SwiftData
import SwiftUI

/// Opens the SwiftData library. When no store on disk opens, the app still
/// launches on a temporary one and says so: nothing from that run is kept, and
/// nothing may treat its empty tables as the truth.
@MainActor
enum LibraryStore {
    private(set) static var isTemporary = false

    static func open(_ schema: Schema, _ configurations: [ModelConfiguration]) -> ModelContainer {
        for configuration in configurations {
            do {
                return try ModelContainer(for: schema, configurations: configuration)
            } catch {
                print("[library] store did not open: \(error)")
            }
        }
        isTemporary = true
        return try! ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}

/// The one warning for a temporary library, shown once over the first screen.
struct LibraryStoreWarning: ViewModifier {
    @State private var shown = LibraryStore.isTemporary

    func body(content: Content) -> some View {
        content.alert("Your library could not be opened", isPresented: $shown) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Changes to favorites, playlists, and progress will not be saved this time. "
                 + "Restart Archive Watch to try again.")
        }
    }
}
