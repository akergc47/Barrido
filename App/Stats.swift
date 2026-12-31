import Foundation

/// Lo que llevas liberado y los días que has barrido. Se guarda en el iPhone.
struct Stats: Codable {
    var totalBytes: Int64 = 0
    var totalItems = 0
    /// Bytes liberados por mes («2026-12»).
    var months: [String: Int64] = [:]
    /// Días en que barriste algo («2026-12-31»).
    var days: [String] = []
    var bestStreak = 0

    static let key = "stats"

    static func load() -> Stats {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(Stats.self, from: data) else { return Stats() }
        return saved
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Stats.key)
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let monthFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM"
        return f
    }()

    static func dayKey(_ date: Date = Date()) -> String { dayFormat.string(from: date) }
    static func monthKey(_ date: Date = Date()) -> String { monthFormat.string(from: date) }

    var monthBytes: Int64 { months[Stats.monthKey()] ?? 0 }
    var activeToday: Bool { days.last == Stats.dayKey() }

    /// Días seguidos barriendo. Si hoy aún no barres, la racha sigue viva desde ayer.
    var streak: Int {
        let set = Set(days)
        let calendar = Calendar(identifier: .gregorian)
        var day = Date()
        if !set.contains(Stats.dayKey(day)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while set.contains(Stats.dayKey(day)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    mutating func touch() {
        let today = Stats.dayKey()
        guard days.last != today else { return }
        days.append(today)
        if days.count > 800 { days.removeFirst(days.count - 800) }
        bestStreak = max(bestStreak, streak)
    }

    mutating func freed(_ bytes: Int64, items: Int) {
        guard bytes > 0 || items > 0 else { return }
        totalBytes += max(0, bytes)
        totalItems += items
        months[Stats.monthKey(), default: 0] += max(0, bytes)
        touch()
    }
}
