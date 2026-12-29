import Foundation
import KazumiCore
import WebKit

/// Each resolution uses a new ephemeral web view. Only the app's static script runs in the isolated content world.
@MainActor
final class PageResolver: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private let routing: CatalogRouting
    private var pathChange: Task<Void, Never>?
    private var epoch: NetworkEpoch?

    init(routing: CatalogRouting = .shared) {
        self.routing = routing
        super.init()
    }

    private var continuation: CheckedContinuation<URL, Error>?
    private var webView: WKWebView?
    private var initialNavigation: WKNavigation?
    private var timeout: Task<Void, Never>?
    private let bridge = "kazumiMedia"

    static func direct(_ url: URL) -> Bool {
        url.isFileURL
            || ["mp4", "m4v", "mov", "m3u8", "m3u", "m4a", "mp3", "mpd", "mkv", "webm"].contains(
                url.pathExtension.lowercased())
    }

    func resolve(
        _ address: URL, userAgent: String? = nil, referer: String? = nil, html: String? = nil,
        rule: SourceRule? = nil
    ) async throws -> URL {
        guard WebAddress.allowed(address) else { throw MediaError.badAddress }
        let snapshot = routing.snapshot
        guard snapshot.route != .invalid else { throw PlaybackFailure(.page, .init(.policy, proxy: true)) }
        if Self.direct(address), html == nil { return address }
        let store = try await ProviderWebsite.store(for: rule, address: address, snapshot: snapshot)
        guard snapshot.transportEpoch == routing.snapshot.transportEpoch else { throw CancellationError() }
        epoch = snapshot.transportEpoch
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                let config = WKWebViewConfiguration()
                config.websiteDataStore = store
                pathChange = Task { [weak self, routing] in
                    for await _ in routing.changes() {
                        guard !Task.isCancelled else { return }
                        if snapshot.transportEpoch != routing.snapshot.transportEpoch {
                            self?.complete(.failure(CancellationError()))
                            return
                        }
                    }
                }
                #if os(iOS)
                config.allowsInlineMediaPlayback = true
                #endif
                config.mediaTypesRequiringUserActionForPlayback = .all
                config.preferences.javaScriptCanOpenWindowsAutomatically = false
                let content = config.userContentController
                content.add(self, contentWorld: .defaultClient, name: bridge)
                content.addUserScript(
                    WKUserScript(
                        source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: false,
                        in: .defaultClient))
                let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 720), configuration: config)
                self.webView = view
                view.customUserAgent = userAgent
                view.navigationDelegate = self
                if let html {
                    initialNavigation = view.loadHTMLString(html, baseURL: address)
                } else {
                    var req = URLRequest(url: address, timeoutInterval: 15)
                    if let referer, let from = URL(string: referer), WebAddress.sameOrigin(from, address) {
                        req.setValue(referer, forHTTPHeaderField: "Referer")
                    }
                    initialNavigation = view.load(req)
                }
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(18))
                    guard !Task.isCancelled else { return }
                    self?.complete(.failure(PlaybackFailure(.page, NetworkFailure(.pageTimeout))))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.complete(.failure(CancellationError())) }
        }
    }

    private static let script = #"""
        (() => {
          const seen = new Set();
          function offer(value, media) {
            if (!value || seen.has(value)) return;
            try {
              const u = new URL(value, document.baseURI);
              if (u.protocol !== 'https:' || u.username || u.password || u.hash) return;
              if (!media && !/\.(?:m3u8?|mp4|m4v|mov)$/i.test(u.pathname)) return;
              if (/(?:^|\/)(?:ads?|preroll|vast|advert)(?:[./_-]|$)/i.test(u.pathname)) return;
              seen.add(value);
              window.webkit.messageHandlers.kazumiMedia.postMessage(u.href);
            } catch {}
          }
          function scan() {
            for (const v of document.querySelectorAll('video,video source')) {
              const source = v.currentSrc || v.getAttribute('src');
              if (source) offer(source, true);
              else offer(v.getAttribute('data-src'), false);
            }
            for (const f of document.querySelectorAll('iframe[src]')) offer(f.src, false);
            for (const e of performance.getEntriesByType('resource')) {
              if (e.initiatorType === 'video' || /\.m3u8?(?:[?#]|$)/i.test(e.name)) offer(e.name, false);
            }
          }
          scan();
          const timer = setInterval(scan, 350);
          setTimeout(() => clearInterval(timer), 18000);
        })();
        """#

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard message.webView === webView, message.name == bridge, let value = message.body as? String,
            value.utf8.count <= 16384,
            let url = try? WebAddress.checked(value), url.fragment == nil
        else { return }
        complete(.success(url))
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.absoluteString == "about:blank" { return .allow }
        guard WebAddress.allowed(url), navigationAction.targetFrame != nil else { return .cancel }
        if Self.direct(url) {
            guard url.fragment == nil else { return .cancel }
            complete(.success(url))
            return .cancel
        }
        return .allow
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard let response = navigationResponse.response as? HTTPURLResponse else { return .allow }
        guard let url = response.url, WebAddress.allowed(url) else { return .cancel }
        guard (200...299).contains(response.statusCode) else {
            if navigationResponse.isForMainFrame {
                let reason = NetworkFailure.http(
                    response.statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
                complete(.failure(PlaybackFailure(.page, reason)))
            }
            return .cancel
        }
        let mime = response.mimeType?.lowercased() ?? ""
        if ["application/vnd.apple.mpegurl", "application/x-mpegurl", "video/mp4", "video/quicktime"].contains(mime)
        {
            guard url.fragment == nil else { return .cancel }
            complete(.success(url))
            return .cancel
        }
        return .allow
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        guard let navigation, navigation === initialNavigation else { return }
        if (error as? URLError)?.code != .cancelled { complete(.failure(error)) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        complete(.failure(MediaError.message("网页进程已退出，请重试。")))
    }

    private func complete(_ result: Result<URL, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        timeout = nil
        pathChange?.cancel()
        pathChange = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: bridge, contentWorld: .defaultClient)
        webView?.navigationDelegate = nil
        webView?.stopLoading()
        webView = nil
        initialNavigation = nil
        guard epoch == routing.snapshot.transportEpoch else {
            continuation.resume(throwing: CancellationError())
            return
        }
        continuation.resume(
            with: result.mapError { error in
                if error is CancellationError { return error }
                return PlaybackFailure(.page, error: error)
            })
    }
}
