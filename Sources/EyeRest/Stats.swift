import Foundation

enum StatKind: String, CaseIterable {
    case completed, skipped, postponed, deferred
}

/// Per-day break statistics stored in UserDefaults (kept for 60 days).
enum Stats {
    private static let key = "stats.v1"

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func load() -> [String: [String: Int]] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Int]] ?? [:]
    }

    static func record(_ kind: StatKind, on date: Date = Date()) {
        var all = load()
        let k = dayKey(date)
        var day = all[k] ?? [:]
        day[kind.rawValue, default: 0] += 1
        all[k] = day
        // prune old entries
        if let cutoff = Calendar.current.date(byAdding: .day, value: -60, to: date) {
            let cutoffKey = dayKey(cutoff)
            all = all.filter { $0.key >= cutoffKey }
        }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func counts(for date: Date) -> [StatKind: Int] {
        let day = load()[dayKey(date)] ?? [:]
        var out: [StatKind: Int] = [:]
        for k in StatKind.allCases { out[k] = day[k.rawValue] ?? 0 }
        return out
    }

    static func today() -> [StatKind: Int] { counts(for: Date()) }

    /// Most recent first.
    static func lastDays(_ n: Int) -> [(date: Date, counts: [StatKind: Int])] {
        (0..<n).compactMap { offset in
            guard let d = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) else { return nil }
            return (d, counts(for: d))
        }
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: key) }
}
