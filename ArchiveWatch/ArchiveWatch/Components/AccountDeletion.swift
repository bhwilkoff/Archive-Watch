import SwiftUI

/// What Delete Account says when the iCloud copy could not be deleted. The
/// person stays signed in, so trying again is possible.
struct AccountDeletionFailed: ViewModifier {
    @Binding var message: String?
    let retry: () -> Void

    func body(content: Content) -> some View {
        content.alert("Your account was not deleted",
                      isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Try Again", action: retry)
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(message ?? "")
        }
    }
}

extension AccountStore {
    /// Delete the iCloud copy, then sign out. Returns why not, when it failed.
    func deleteAccount() async -> String? {
        guard await CloudKitSyncService.shared.deleteAllCloudData() else {
            return CloudKitSyncService.shared.lastError ?? "iCloud could not be reached."
        }
        signOut()
        return nil
    }
}
