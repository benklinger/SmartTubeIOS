import Observation
import SwiftUI

// MARK: - AppToastCenter
//
// Fork addition (not upstream): one app-wide toast for short confirmations such
// as "Saved to Watch Later". A video card cannot show its own toast (the pill
// would be clipped to the card), so cards post the text here and RootView shows
// it with the `.toast` modifier.

@MainActor
@Observable
final class AppToastCenter {
    static let shared = AppToastCenter()

    var message: String?

    func show(_ text: String) {
        message = text
    }
}

extension View {
    /// Shows the messages of `AppToastCenter` near the bottom of this view.
    func appToast() -> some View {
        toast(
            message: Binding(
                get: { AppToastCenter.shared.message },
                set: { AppToastCenter.shared.message = $0 }),
            duration: 3, bottomPadding: 96)
    }
}
