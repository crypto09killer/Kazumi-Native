import KazumiCore
import SwiftUI
import WebKit

/// Only an explicit user action opens this sheet. No extraction script,
/// challenge solver, credentials or search terms are injected into the site.
struct ProviderVerification: View {
    let rule: SourceRule
    let retry: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var site = VerificationSite()

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Label(rule.base.host() ?? rule.name, systemImage: "lock.shield").font(.headline)
                Text("请在原站手动完成验证。点“完成并重试”后，仅本规则可临时使用该站点的 Cookie。无需输入个人账号。")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                if let issue = site.issue {
                    ContentUnavailableView(
                        "无法继续验证", systemImage: "exclamationmark.shield", description: Text(issue))
                } else if let view = site.web {
                    VerificationBrowser(web: view)
                } else {
                    ProgressView()
                    Spacer()
                }
            }
            .navigationTitle("原站验证")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成并重试") {
                        Task {
                            guard await site.finish(rule) else { return }
                            dismiss()
                            retry()
                        }
                    }.disabled(!site.ready || site.saving)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 440)
        #endif
        .task { await site.open(rule) }
        .onDisappear { site.close() }
    }
}

@MainActor @Observable private final class VerificationSite: NSObject, WKNavigationDelegate {
    var web: WKWebView?
    var ready = false
    var saving = false
    var issue: String?
    private var base: URL?
    private var mainNavigation: WKNavigation?
    private let snapshot = CatalogRouting.shared.snapshot

    func open(_ rule: SourceRule) async {
        do {
            let root = try WebAddress.checked("/", relativeTo: rule.base)
            let config = WKWebViewConfiguration()
            config.websiteDataStore = try await ProviderWebsite.store(for: rule, address: root, snapshot: snapshot)
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            config.mediaTypesRequiringUserActionForPlayback = .all
            try Task.checkCancellation()
            let view = WKWebView(frame: .zero, configuration: config)
            base = root
            web = view
            view.customUserAgent = rule.userAgent
            view.navigationDelegate = self
            mainNavigation = view.load(
                URLRequest(url: root, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
            for await _ in CatalogRouting.shared.changes() {
                if Task.isCancelled { break }
                if snapshot.transportEpoch != CatalogRouting.shared.snapshot.transportEpoch {
                    close()
                    issue = "网络设置已变化，请重新打开原站验证。"
                    break
                }
            }
        } catch {
            if !Task.isCancelled { issue = NetworkFailure.classify(error).localizedDescription }
        }
    }

    func close() {
        web?.stopLoading()
        web?.navigationDelegate = nil
        web = nil
        mainNavigation = nil
        ready = false
    }

    func finish(_ rule: SourceRule) async -> Bool {
        guard ready, !saving, let web, let base, let current = web.url, WebAddress.sameOrigin(base, current)
        else { return false }
        saving = true
        defer { saving = false }
        let values = await web.configuration.websiteDataStore.httpCookieStore.allCookies()
        guard self.web === web, ready, !Task.isCancelled else { return false }
        do {
            try await RuleConnections.shared.acceptVerification(
                values, for: rule, at: base, epoch: snapshot.transportEpoch)
            return self.web === web && snapshot.transportEpoch == CatalogRouting.shared.snapshot.transportEpoch
        } catch {
            issue = "无法沿用本次验证，请重新打开原站。"
            close()
            return false
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy
    {
        guard web === webView, let base, let target = action.targetFrame, let url = action.request.url,
            CatalogRouting.shared.snapshot.transportEpoch == snapshot.transportEpoch
        else { return .cancel }
        if target.isMainFrame {
            guard WebAddress.sameOrigin(base, url) else { return .cancel }
            ready = false
            return .allow
        }
        if WebAddress.sameOrigin(base, url) { return .allow }
        guard action.sourceFrame.isMainFrame, let parent = action.sourceFrame.request.url,
            WebAddress.sameOrigin(base, parent), action.request.httpMethod == "GET",
            WebAddress.allowed(url) || url.absoluteString == "about:blank"
        else { return .cancel }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if web === webView { mainNavigation = navigation }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard web === webView, let navigation, navigation === mainNavigation, let base, let url = webView.url else {
            return
        }
        ready = WebAddress.sameOrigin(base, url)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        guard web === webView, let navigation, navigation === mainNavigation,
            (error as? URLError)?.code != .cancelled
        else { return }
        issue = NetworkFailure.classify(error, proxy: snapshot.route != .system).localizedDescription
        close()
    }
}

#if os(macOS)
private struct VerificationBrowser: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#else
private struct VerificationBrowser: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
