import Foundation

struct RuleSnapshot: Sendable, Codable {
    let data: Data
    let source: RuleEndpoint
    let digest: String
    let date: Date
    let validUntil: Date?

    func usable(at now: Date) -> Bool {
        (0..<(7 * 86400)).contains(now.timeIntervalSince(date))
            && (validUntil.map { now < $0 } ?? true)
    }
}

/// Only the public default index goes here. Installed rules use RuleStore
/// and remain available even if this file is cleared, corrupt or expired.
public actor RuleSnapshotStore {
    private let file: URL
    private var generation = 0
    private var latest: UInt64 = 0
    private var request: UInt64 = 0

    struct Ticket: Sendable {
        fileprivate let generation: Int
        fileprivate let request: UInt64
        let previous: RuleSnapshot?
        // Never serve a stale publication after expiry. Keep its version floor
        // for rollback protection until the next accepted update or cache clear.
        let baseline: RuleSnapshot?
    }

    public init(file: URL) { self.file = file }

    func begin(at date: Date) -> Ticket {
        request &+= 1
        var baseline: RuleSnapshot?
        let file = URL(fileURLWithPath: self.file.path)
        if let attributes = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        ),
            attributes.isRegularFile == true, attributes.isSymbolicLink == false,
            let size = attributes.fileSize, size <= 2 << 20, let data = try? Data(contentsOf: file),
            let value = try? JSONDecoder().decode(RuleSnapshot.self, from: data), value.data.count <= 1 << 20,
            RulePublication.digest(value.data) == value.digest
        {
            baseline = value
        }
        return Ticket(
            generation: generation, request: request, previous: baseline.flatMap { $0.usable(at: date) ? $0 : nil },
            baseline: baseline)
    }

    func store(_ value: RuleSnapshot, ticket: Ticket, routing: CatalogRouting, epoch: NetworkEpoch) throws {
        guard !Task.isCancelled, generation == ticket.generation, ticket.request > latest,
            routing.snapshot.epoch == epoch
        else { return }
        if let limit = value.validUntil, limit <= value.date {
            try remove()
        } else {
            let data = try JSONEncoder().encode(value)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        latest = ticket.request
    }

    public func clear() throws {
        generation &+= 1
        try remove()
    }

    private func remove() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    public func bytes() -> Int64 {
        Int64((try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
