import AVKit
import MetalKit

/// Own one mount per native video host. The host remains responsible for its
/// AVPlayerLayer and the decision to enable this optional display path.
@MainActor
final class SDRVideoMount {
    #if os(macOS)
    typealias Host = NSView
    #else
    typealias Host = UIView
    #endif

    private let overlay: SDRVideoOverlay
    private weak var host: Host?
    private weak var player: AVPlayer?
    private weak var video: AVPlayerLayer?
    private weak var item: AVPlayerItem?
    private weak var picture: AVPictureInPictureController?
    private var source: SDRVideoSource?
    private var pending: Task<Void, Never>?
    private var revision = 0

    init(overlay: SDRVideoOverlay) {
        self.overlay = overlay
    }

    /// Call after installing the native layer. Repeated layout passes update
    /// cropping without restarting the feed. A nil source selects native video.
    func display(
        in host: Host, video: AVPlayerLayer, source: SDRVideoSource?, picture: AVPictureInPictureController?
    ) {
        guard let source, let player = video.player, let item = player.currentItem,
            item.status == .readyToPlay, item.videoComposition == nil,
            video.videoGravity == .resizeAspect || video.videoGravity == .resizeAspectFill,
            let parent = video.superlayer, parent === host.layer
        else { remove(); return }

        let fill = video.videoGravity == .resizeAspectFill
        if self.host === host, self.player === player, self.video === video,
            self.item === item, self.source == source, self.picture === picture
        {
            overlay.fill = fill
            return
        }

        remove()
        overlay.fill = fill
        self.host = host
        self.player = player
        self.video = video
        self.item = item
        self.source = source
        self.picture = picture
        let key = revision
        let view = overlay.view
        view.frame = host.bounds
        #if os(macOS)
        view.autoresizingMask = [.width, .height]
        #else
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif
        host.addSubview(view)
        pending = Task { [weak self, weak player, weak item, weak video, weak host, weak picture, overlay] in
            guard !Task.isCancelled else { return }
            var attached = false
            if let player, let item, player.currentItem === item {
                attached = await overlay.attach(player: player, source: source, picture: picture)
            }
            guard let self, revision == key else { return }
            pending = nil
            guard attached, let host, let video, let player, let item,
                video.player === player, player.currentItem === item,
                let parent = video.superlayer, parent === host.layer, overlay.view.superview === host
            else {
                // Keep the failed identity until the host changes its selection.
                // Ordinary SwiftUI updates must not repeatedly probe unsupported media.
                overlay.detach()
                overlay.view.removeFromSuperview()
                return
            }
        }
    }

    func remove() {
        guard source != nil else { return }
        revision += 1
        pending?.cancel()
        pending = nil
        overlay.detach()
        overlay.view.removeFromSuperview()
        host = nil
        player = nil
        video = nil
        item = nil
        source = nil
        picture = nil
    }

    isolated deinit { remove() }
}
