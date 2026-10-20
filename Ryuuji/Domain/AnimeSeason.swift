import Foundation

/// A broadcast season: Winter (Jan–Mar), Spring (Apr–Jun), Summer (Jul–Sep), Fall (Oct–Dec).
nonisolated struct AnimeSeason: Hashable, Sendable {
    enum Quarter: Int, CaseIterable, Sendable {
        case winter
        case spring
        case summer
        case fall

        var label: String {
            switch self {
            case .winter: "Winter"
            case .spring: "Spring"
            case .summer: "Summer"
            case .fall: "Fall"
            }
        }

        /// First calendar month of the season.
        var firstMonth: Int { rawValue * 3 + 1 }
    }

    var year: Int
    var quarter: Quarter

    /// The season containing `now` in `calendar`.
    static func current(now: Date = .now, calendar: Calendar = .current) -> AnimeSeason {
        let components = calendar.dateComponents([.year, .month], from: now)
        let month = components.month ?? 1
        return AnimeSeason(year: components.year ?? 2000, quarter: Quarter(rawValue: (month - 1) / 3) ?? .winter)
    }

    var next: AnimeSeason {
        quarter == .fall ? AnimeSeason(year: year + 1, quarter: .winter) : AnimeSeason(year: year, quarter: Quarter(rawValue: quarter.rawValue + 1)!)
    }

    var previous: AnimeSeason {
        quarter == .winter ? AnimeSeason(year: year - 1, quarter: .fall) : AnimeSeason(year: year, quarter: Quarter(rawValue: quarter.rawValue - 1)!)
    }

    /// "Fall 2025"
    var label: String { "\(quarter.label) \(year)" }

    /// First day of the season, "yyyy-MM-dd".
    var firstDay: String {
        String(format: "%04d-%02d-01", year, quarter.firstMonth)
    }

    /// Last day of the season, "yyyy-MM-dd". Every season ends on the 31st (Mar, Jun, Sep, Dec)
    /// except Spring and Summer, which end on the 30th.
    var lastDay: String {
        let lastMonth = quarter.firstMonth + 2
        let day = (lastMonth == 6 || lastMonth == 9) ? 30 : 31
        return String(format: "%04d-%02d-%02d", year, lastMonth, day)
    }

    /// Whether a "yyyy-MM-dd" date falls within the season.
    func contains(_ date: String?) -> Bool {
        guard let date, !date.isEmpty else { return false }
        return date >= firstDay && date <= lastDay
    }
}
