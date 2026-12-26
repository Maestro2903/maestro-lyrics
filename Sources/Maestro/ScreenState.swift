import Foundation
import Combine

/// Observable lock state, so the overlay can react to locking without the
/// window controller and the SwiftUI layer knowing about each other.
@MainActor
final class ScreenState: ObservableObject {
    static let shared = ScreenState()
    @Published private(set) var locked = false
    func set(locked value: Bool) { locked = value }
}
