import MetalKit

/// Observe the window that is actually showing the movie. The application
/// can remain active in a different window or iPad scene.
@MainActor
final class SDRVideoSurface: MTKView {
    var onChange: (() -> Void)?

    var pixels: CGSize {
        guard let window, !bounds.isEmpty else { return .zero }
        #if os(macOS)
        guard !isHiddenOrHasHiddenAncestor, window.occlusionState.contains(.visible) else { return .zero }
        let scale = window.backingScaleFactor
        #else
        guard !isHidden, !window.isHidden, !deactivating,
            window.windowScene?.activationState == .foregroundActive
        else { return .zero }
        let scale = contentScaleFactor
        #endif
        return CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    #if os(macOS)
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        let name = NSWindow.didChangeOcclusionStateNotification
        center.removeObserver(self, name: name, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(visibilityChanged), name: name, object: window)
        }
        onChange?()
    }

    @objc private func visibilityChanged(_ note: Notification) { onChange?() }

    override func viewDidHide() { super.viewDidHide(); onChange?() }
    override func viewDidUnhide() { super.viewDidUnhide(); onChange?() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); onChange?() }
    override func layout() { super.layout(); onChange?() }
    #else
    private var deactivating = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        deactivating = false
        let center = NotificationCenter.default
        for name in [UIScene.willDeactivateNotification, UIScene.didActivateNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let scene = window?.windowScene {
                center.addObserver(self, selector: #selector(visibilityChanged), name: name, object: scene)
            }
        }
        onChange?()
    }

    @objc private func visibilityChanged(_ note: Notification) {
        deactivating = note.name == UIScene.willDeactivateNotification
        onChange?()
    }

    override var isHidden: Bool { didSet { onChange?() } }
    override func layoutSubviews() { super.layoutSubviews(); onChange?() }
    #endif
}
