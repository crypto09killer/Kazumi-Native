import Foundation
import Network
import Synchronization

/// A per-item HLS origin on 127.0.0.1. There is no general forwarding API.
public final class PlaybackRelay: Sendable {
    public let token: PlaybackToken
    public let epoch: NetworkEpoch
    public var failure: PlaybackFailure? { state.withLock { $0.failure } }
    public var resumeResult: Result<Void, PlaybackFailure>? { registry.resumeResult.withLock { $0 } }

    private struct Channel: Sendable {
        let connection: NWConnection
        var job: Task<Void, Never>?
    }

    private struct State: Sendable {
        var stopped = false
        var failure: PlaybackFailure?
        var channels: [ObjectIdentifier: Channel] = [:]
        var monitor: Task<Void, Never>?
    }

    private let state = Mutex(State())
    private let listener: NWListener
    private let queue = DispatchQueue(label: "Kazumi.PlaybackRelay", qos: .userInitiated)
    private let origin: HLSOrigin
    private let registry: HLSRegistry

    public var localURL: URL? {
        guard !state.withLock({ $0.stopped }), origin.routing.snapshot.transportEpoch == epoch,
            let port = listener.port
        else { return nil }
        return URL(string: "http://127.0.0.1:" + String(port.rawValue) + registry.rootPath)
    }

    public static func open(_ grant: HLSGrant) async throws -> PlaybackRelay {
        let client = try HLSHTTPClient(route: grant.snapshot.route)
        let origin = HLSOrigin(grant: grant, routing: .shared, client: client)
        return try await open(origin: origin)
    }

    static func open(origin: HLSOrigin) async throws -> PlaybackRelay {
        try origin.check()
        let relay = try PlaybackRelay(origin)
        do {
            try await withTaskCancellationHandler {
                relay.observe()
                try await relay.registry.prepare()
                try await relay.listen()
                try origin.check()
                guard relay.localURL != nil else { throw CancellationError() }
            } onCancel: {
                relay.stop()
            }
            return relay
        } catch {
            relay.stop()
            throw error
        }
    }

    private init(_ origin: HLSOrigin) throws {
        self.origin = origin
        self.token = origin.grant.token
        self.epoch = origin.grant.snapshot.transportEpoch
        registry = HLSRegistry(origin: origin)
        let options = NWParameters.tcp
        options.requiredInterfaceType = .loopback
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        options.includePeerToPeer = false
        listener = try NWListener(using: options)
    }

    deinit { stop() }

    /// Invalidate the routes and close sockets synchronously. No caller
    /// waiting for a late origin response can revive a retired grant.
    public func stop() {
        let retired: State? = state.withLock { value in
            guard !value.stopped else { return nil }
            let active = value
            value = State(stopped: true, failure: active.failure)
            return active
        }
        // An epoch change and the player can retire the same grant together.
        // Both must close admission upstream before returning, even if the
        // other caller took ownership of listener and channel cleanup.
        origin.client.stop()
        guard let retired else { return }
        listener.cancel()
        retired.monitor?.cancel()
        for channel in retired.channels.values {
            channel.job?.cancel()
            channel.connection.cancel()
        }
        Task { [registry] in await registry.stop() }
    }

    private func observe() {
        let monitor = Task { [weak self, routing = origin.routing, epoch] in
            for await _ in routing.changes() {
                if Task.isCancelled { return }
                if routing.snapshot.transportEpoch != epoch {
                    self?.stop()
                    return
                }
            }
        }
        state.withLock { value in
            if value.stopped { monitor.cancel() } else { value.monitor = monitor }
        }
    }

    private func listen() async throws {
        try origin.check()
        let (stream, ready) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingOldest(1))
        listener.stateUpdateHandler = { [weak self] status in
            switch status {
            case .ready: ready.yield(true); ready.finish()
            case .failed, .cancelled:
                ready.finish()
                self?.stop()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            self.accept(connection)
        }
        guard !state.withLock({ $0.stopped }) else { throw CancellationError() }
        listener.start(queue: queue)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(3))
            ready.finish()
        }
        defer { timeout.cancel() }
        var events = stream.makeAsyncIterator()
        guard await events.next() == true else {
            try origin.check()
            throw PlaybackFailure(.preparing, .init(.policy))
        }
    }

    private func accept(_ connection: NWConnection) {
        guard case .hostPort(.ipv4(let address), _) = connection.endpoint,
            address == .loopback, let port = listener.port?.rawValue,
            origin.routing.snapshot.transportEpoch == epoch
        else { connection.cancel(); return }
        let id = ObjectIdentifier(connection)
        let accepted = state.withLock { value in
            guard !value.stopped, value.channels.count < 6 else { return false }
            value.channels[id] = Channel(connection: connection)
            return true
        }
        guard accepted else { connection.cancel(); return }
        connection.stateUpdateHandler = { [weak self] status in
            switch status {
            case .failed, .cancelled: self?.close(id)
            default: break
            }
        }
        connection.start(queue: queue)
        // Bound slow readers and incomplete requests. Don't retain a completed
        // connection through this timer or close a reused object identifier.
        queue.asyncAfter(deadline: .now() + 16) { [weak self, weak connection] in
            if let connection { self?.close(ObjectIdentifier(connection)) }
        }
        receive(connection, port: port, partial: Data())
    }

    private func close(_ id: ObjectIdentifier) {
        guard let channel = state.withLock({ $0.channels.removeValue(forKey: id) }) else { return }
        channel.job?.cancel()
        channel.connection.cancel()
    }

    private func receive(_ connection: NWConnection, port: UInt16, partial: Data) {
        let id = ObjectIdentifier(connection)
        connection.receive(minimumIncompleteLength: 1, maximumLength: HLSLocalRequest.headerLimit - partial.count) {
            [weak self, weak connection] data, _, ended, error in
            guard let self, let connection else { return }
            guard let data, error == nil else { self.close(id); return }
            let raw = partial + data
            if !ended && raw.count < HLSLocalRequest.headerLimit && raw.range(of: Data("\r\n\r\n".utf8)) == nil {
                self.receive(connection, port: port, partial: raw)
                return
            }
            let job = Task { [weak self, registry = self.registry] in
                let reply: Data
                do {
                    let request = try HLSLocalRequest(raw, port: port)
                    reply = try await registry.respond(request)
                } catch is CancellationError {
                    self?.close(id)
                    return
                } catch {
                    if let failure = error as? PlaybackFailure {
                        self?.state.withLock { value in
                            if !value.stopped { value.failure = failure }
                        }
                    }
                    reply = HLSLocalRequest.reject(error)
                }
                guard !Task.isCancelled else { return }
                self?.send(reply, to: id)
            }
            self.state.withLock { state in
                if state.channels[id] == nil { job.cancel() } else { state.channels[id]?.job = job }
            }
        }
    }

    private func send(_ reply: Data, to id: ObjectIdentifier) {
        guard origin.routing.snapshot.transportEpoch == epoch, let channel = state.withLock({ $0.channels[id] })
        else { close(id); return }
        channel.connection.send(
            content: reply, contentContext: .finalMessage, isComplete: true,
            completion: .contentProcessed { [weak self] _ in self?.close(id) })
    }
}
