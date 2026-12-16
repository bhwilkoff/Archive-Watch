#if !os(tvOS)
import SwiftUI

/// The button roles on iPhone, iPad and Mac, by the same names as Apple TV's
/// (tvOS-DESIGN §5.3, iOS-DESIGN §7.1a). System styles, one color.
extension View {
    /// The one thing this page is for. Without the tint it was accent blue.
    func primaryButton() -> some View { buttonStyle(.borderedProminent).tint(Brand.primary) }
    /// Any other button with words.
    func secondaryButton() -> some View { buttonStyle(.bordered).tint(.primary) }
}
#endif
