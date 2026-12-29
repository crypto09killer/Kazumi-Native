import Foundation
import Network
import Synchronization

/// Only coarse, in-memory properties. Two networks with the same characteristics
/// can be indistinguishable, so manual refresh can also invalidate a generation.
public struct NetworkPathFingerprint: Equatable, Sendable {
    public enum Status: Sendable { case satisfied, unsatisfied, requiresConnection }
    public enum Interface: Sendable, Hashable { case wifi, cellular, ethernet, loopback, other }

    public let status: Status
    public let interfaces: Set<Interface>
    public let constrained: Bool
    public let expensive: Bool

    public init(
        status: Status, interfaces: Set<Interface>, constrained: Bool = false, expensive: Bool = false
    ) {
        self.status = status
        self.interfaces = interfaces
        self.constrained = constrained
        self.expensive = expensive
    }

    public init(_ path: NWPath) {
        status =
            path.status == .satisfied
            ? .satisfied : (path.status == .unsatisfied ? .unsatisfied : .requiresConnection)
        var active = Set<Interface>()
        if path.usesInterfaceType(.wifi) { active.insert(.wifi) }
        if path.usesInterfaceType(.cellular) { active.insert(.cellular) }
        if path.usesInterfaceType(.wiredEthernet) { active.insert(.ethernet) }
        if path.usesInterfaceType(.loopback) { active.insert(.loopback) }
        if path.usesInterfaceType(.other) { active.insert(.other) }
        interfaces = active
        constrained = path.isConstrained
        expensive = path.isExpensive
    }

    public var metered: Bool { expensive || interfaces.contains(.cellular) }
}

public struct NetworkEpoch: Hashable, Sendable {
    public fileprivate(set) var generation: UInt64 = 0
    public fileprivate(set) var configurationVersion: UInt64 = 0
}

public struct NetworkSnapshot: Equatable, Sendable {
    public fileprivate(set) var epoch = NetworkEpoch()
    public fileprivate(set) var route: CatalogRoute
    public fileprivate(set) var path: NetworkPathFingerprint?
    public fileprivate(set) var catalogEnabled = true
}

/// Route and epoch are always captured together, including by synchronous HTTP callers.
public final class CatalogRouting: Sendable {
    public static let shared = CatalogRouting()
    private struct State {
        var snapshot: NetworkSnapshot
        var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
    }
    private let state: Mutex<State>

    public init(_ selection: CatalogRoute = .system) {
        state = Mutex(State(snapshot: NetworkSnapshot(route: selection)))
    }

    public var snapshot: NetworkSnapshot { state.withLock { $0.snapshot } }
    public var route: CatalogRoute { snapshot.route }

    public func select(_ route: CatalogRoute) {
        update {
            guard $0.route != route else { return }
            $0.route = route
            $0.epoch.configurationVersion &+= 1
            $0.epoch.generation &+= 1
        }
    }

    public func observe(_ path: NetworkPathFingerprint) {
        update {
            guard $0.path != path else { return }
            // A first online sample usually arrives during the first screen load.
            if $0.path != nil || path.status != .satisfied {
                $0.epoch.generation &+= 1
            }
            $0.path = path
        }
    }

    public func setCatalogEnabled(_ enabled: Bool) {
        update {
            guard $0.catalogEnabled != enabled else { return }
            $0.catalogEnabled = enabled
            $0.epoch.generation &+= 1
        }
    }

    public func resetHealth() {
        update { $0.epoch.generation &+= 1 }
    }

    /// Read the latest snapshot on each signal. Coalescing never replays a stale route.
    public func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { $0.observers[id] = nil }
        }
        state.withLock { $0.observers[id] = continuation }
        continuation.yield()
        return stream
    }

    private func update(_ change: (inout NetworkSnapshot) -> Void) {
        let listeners = state.withLock { value -> [AsyncStream<Void>.Continuation] in
            let previous = value.snapshot
            change(&value.snapshot)
            return previous == value.snapshot ? [] : Array(value.observers.values)
        }
        for listener in listeners { listener.yield() }
    }
}
