import Foundation
import Synchronization

/// One ephemeral connection pool per active playback grant. The delegate
/// enforces response size while receiving data, including chunked responses.
final class HLSHTTPClient: HLSFetching {
    private let receiver = Receiver()
    private let session: URLSession
    private let stopped = Mutex(false)

    init(route: CatalogRoute) throws {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 12
        config.timeoutIntervalForRequest = 9
        config.httpMaximumConnectionsPerHost = 3
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        try route.apply(to: config)
        session = URLSession(configuration: config, delegate: receiver, delegateQueue: nil)
    }

    deinit { stop() }
    func stop() {
        let active = stopped.withLock { closed in
            if closed { return false }
            closed = true
            return true
        }
        if active { session.invalidateAndCancel() }
    }

    func send(_ request: URLRequest, limit: Int) async throws -> HLSResponse {
        let transfer = Mutex<URLSessionTask?>(nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                stopped.withLock { closed in
                    guard !closed, !Task.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    let task = session.dataTask(with: request)
                    receiver.begin(task, limit: limit, continuation: continuation)
                    transfer.withLock { $0 = task }
                    if Task.isCancelled { task.cancel() } else { task.resume() }
                }
            }
        } onCancel: {
            transfer.withLock { $0 }?.cancel()
        }
    }

    private final class Receiver: NSObject, URLSessionDataDelegate, Sendable {
        struct Transfer: Sendable {
            let continuation: CheckedContinuation<HLSResponse, Error>
            let limit: Int
            var bytes = Data()
            var rejected = false
            var observed = false
        }

        private let pending = Mutex<[Int: Transfer]>([:])

        func begin(_ task: URLSessionDataTask, limit: Int, continuation: CheckedContinuation<HLSResponse, Error>) {
            pending.withLock { $0[task.taskIdentifier] = Transfer(continuation: continuation, limit: limit) }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse
        )
            async -> URLSession.ResponseDisposition
        {
            guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
                return .cancel
            }
            return pending.withLock { values in
                let id = dataTask.taskIdentifier
                guard let limit = values[id]?.limit else { return .cancel }
                if response.expectedContentLength > Int64(limit) {
                    values[id]?.rejected = true
                    return .cancel
                }
                return .allow
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let accept = pending.withLock { values in
                let id = dataTask.taskIdentifier
                guard let limit = values[id]?.limit, let count = values[id]?.bytes.count,
                    data.count <= limit - count
                else {
                    values[id]?.rejected = true
                    return false
                }
                values[id]?.bytes.append(data)
                return true
            }
            if !accept { dataTask.cancel() }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics
        ) {
            let connections = metrics.transactionMetrics.filter { $0.resourceFetchType == .networkLoad }
            let observed = !connections.isEmpty && connections.allSatisfy(\.isProxyConnection)
            pending.withLock { $0[task.taskIdentifier]?.observed = observed }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let transfer = pending.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
            let result = transfer.continuation
            if transfer.rejected { result.resume(throwing: MediaError.tooLarge); return }
            guard let http = task.response as? HTTPURLResponse else {
                result.resume(throwing: error ?? MediaError.unexpectedData)
                return
            }
            if let error, [200, 206].contains(http.statusCode) { result.resume(throwing: error); return }
            result.resume(
                returning: HLSResponse(
                    data: transfer.bytes, status: http.statusCode,
                    location: http.value(forHTTPHeaderField: "Location"),
                    contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                    retryAfter: http.value(forHTTPHeaderField: "Retry-After"), proxyObserved: transfer.observed))
        }
    }
}
