import Foundation
import KazumiCore
import Network
import WebKit

/// A web view never inherits the default store or a different site's login.
@MainActor enum ProviderWebsite {
    static func makeStore(for route: CatalogRoute) throws -> WKWebsiteDataStore {
        let store = WKWebsiteDataStore.nonPersistent()
        switch route {
        case .system: break
        case .invalid: throw NetworkFailure(.policy, proxy: true)
        case .proxy(let proxy):
            store.proxyConfigurations = [try proxy.configuration()]
            guard store.proxyConfigurations.count == 1, store.proxyConfigurations.first?.allowFailover == false
            else { throw NetworkFailure(.policy, proxy: true) }
        }
        return store
    }

    static func store(
        for rule: SourceRule?, address: URL, snapshot: NetworkSnapshot
    ) async throws -> WKWebsiteDataStore {
        let store = try makeStore(for: snapshot.route)
        guard let rule, WebAddress.sameOrigin(rule.base, address) else { return store }
        let cookies = try await RuleConnections.shared.cookies(
            for: rule, at: address, epoch: snapshot.transportEpoch)
        for cookie in cookies { await store.httpCookieStore.setCookie(cookie) }
        try Task.checkCancellation()
        guard CatalogRouting.shared.snapshot.transportEpoch == snapshot.transportEpoch else {
            throw CancellationError()
        }
        return store
    }
}
