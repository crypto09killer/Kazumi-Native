import UIKit

/// Only restore an orientation change explicitly requested in this player.
/// Physical device rotation on its own must not change the exit behaviour.
@MainActor final class PlaybackRotation {
    weak var scene: UIWindowScene?
    private var original: UIInterfaceOrientation?
    private var request = UUID()

    private static func mask(for orientation: UIInterfaceOrientation) -> UIInterfaceOrientationMask {
        switch orientation {
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        default: .portrait
        }
    }

    func toggle(onFailure: @escaping @MainActor () -> Void) {
        guard let scene, scene.traitCollection.userInterfaceIdiom == .phone,
            scene.activationState == .foregroundActive
        else { onFailure(); return }
        let current = scene.effectiveGeometry.interfaceOrientation
        guard current != .unknown else { onFailure(); return }

        let prior = original
        let mask: UIInterfaceOrientationMask
        if let original, original.isLandscape != current.isLandscape {
            mask = Self.mask(for: original)
            self.original = nil
        } else {
            original = current
            mask = current.isLandscape ? .portrait : .landscape
        }
        let id = UUID()
        request = id
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { [weak self] _ in
            guard let self, self.request == id else { return }
            self.original = prior
            onFailure()
        }
    }

    func restore() {
        request = UUID()
        defer { original = nil }
        guard let original, let scene, scene.activationState == .foregroundActive else { return }
        let current = scene.effectiveGeometry.interfaceOrientation
        guard current != .unknown, current.isLandscape != original.isLandscape else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: Self.mask(for: original))) { _ in }
    }
}
