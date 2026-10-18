import Foundation
import Testing
@testable import Ryuuji

struct AnimeSeasonTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    func season(on year: Int, _ month: Int, _ day: Int) -> AnimeSeason {
        AnimeSeason.current(now: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!, calendar: calendar)
    }

    @Test func currentSeasonFollowsCalendarQuarters() {
        #expect(season(on: 2026, 1, 1) == AnimeSeason(year: 2026, quarter: .winter))
        #expect(season(on: 2026, 3, 31) == AnimeSeason(year: 2026, quarter: .winter))
        #expect(season(on: 2026, 4, 1) == AnimeSeason(year: 2026, quarter: .spring))
        #expect(season(on: 2026, 8, 15) == AnimeSeason(year: 2026, quarter: .summer))
        #expect(season(on: 2026, 10, 18) == AnimeSeason(year: 2026, quarter: .fall))
        #expect(season(on: 2026, 12, 31) == AnimeSeason(year: 2026, quarter: .fall))
    }

    @Test func nextAndPreviousCrossYears() {
        let fall = AnimeSeason(year: 2025, quarter: .fall)
        #expect(fall.next == AnimeSeason(year: 2026, quarter: .winter))
        #expect(fall.next.previous == fall)
        #expect(AnimeSeason(year: 2026, quarter: .winter).previous == fall)
        #expect(AnimeSeason(year: 2026, quarter: .spring).next == AnimeSeason(year: 2026, quarter: .summer))
    }

    @Test func boundsAndLabels() {
        let expected: [(AnimeSeason.Quarter, String, String)] = [
            (.winter, "2026-01-01", "2026-03-31"),
            (.spring, "2026-04-01", "2026-06-30"),
            (.summer, "2026-07-01", "2026-09-30"),
            (.fall, "2026-10-01", "2026-12-31"),
        ]
        for (quarter, first, last) in expected {
            let season = AnimeSeason(year: 2026, quarter: quarter)
            #expect(season.firstDay == first)
            #expect(season.lastDay == last)
        }
        #expect(AnimeSeason(year: 2025, quarter: .fall).label == "Fall 2025")
    }

    @Test func containsIsInclusive() {
        let spring = AnimeSeason(year: 2026, quarter: .spring)
        #expect(spring.contains("2026-04-01"))
        #expect(spring.contains("2026-06-30"))
        #expect(!spring.contains("2026-03-31"))
        #expect(!spring.contains("2026-07-01"))
        #expect(!spring.contains(nil))
        #expect(!spring.contains(""))
    }
}
