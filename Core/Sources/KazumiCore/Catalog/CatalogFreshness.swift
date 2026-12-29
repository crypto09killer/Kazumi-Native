import Foundation

public enum CatalogFreshness: Equatable, Sendable {
    case fresh, stale, expired

    public static func state(
        _ date: Date, now: Date = Date(), freshFor: TimeInterval = 900, validUntil: Date? = nil
    ) -> Self {
        let age = now.timeIntervalSince(date)
        guard (0..<86400).contains(age), validUntil.map({ now < $0 }) ?? true else { return .expired }
        return age < freshFor ? .fresh : .stale
    }
}

extension HTTPPayload {
    /// A server deadline also caps stale display. Do not persist responses
    /// requiring revalidation, since the app cache doesn't retain validators.
    func cacheExpiry(at start: Date) -> Date? {
        var expiry: Date?
        let ageSeconds = max(0, Int(age?.trimmed ?? "") ?? 0)
        for raw in (cacheControl ?? "").lowercased().split(separator: ",") {
            let pair = raw.split(separator: "=", maxSplits: 1).map { String($0).trimmed }
            if ["private", "no-store", "no-cache"].contains(pair.first ?? "") { return start }
            if pair.first == "max-age" {
                guard pair.count == 2,
                    let ttl = Int(pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))),
                    ttl > 0
                else { return start }
                let limit = start.addingTimeInterval(Double(max(0, ttl - ageSeconds)))
                expiry = min(expiry ?? limit, limit)
            }
        }
        if let expiry { return expiry }
        if let expires {
            guard let until = NetworkFailure.httpDate(expires) else { return start }
            let reference = serverDate.flatMap(NetworkFailure.httpDate) ?? start
            return start.addingTimeInterval(max(0, until.timeIntervalSince(reference) - Double(ageSeconds)))
        }
        return nil
    }
}
