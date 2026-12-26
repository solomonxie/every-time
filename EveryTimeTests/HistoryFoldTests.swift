import Foundation
import Testing
@testable import EveryTime

struct HistoryFoldTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ day: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: h))!
    }

    @Test func lastSevenDaysStayOpen() {
        let fold = HistoryFold(now: at(20, 9), opened: [], calendar: calendar)
        #expect(fold.isOpen(at(20)))
        #expect(fold.isOpen(at(14)))
        #expect(!fold.isOpen(at(13)))
    }

    @Test func tappingOpensAnOldDayAndFoldsItAgain() {
        var opened: Set<Date> = []
        opened.toggle(at(2))
        #expect(HistoryFold(now: at(20), opened: opened, calendar: calendar).isOpen(at(2)))
        opened.toggle(at(2))
        #expect(!HistoryFold(now: at(20), opened: opened, calendar: calendar).isOpen(at(2)))
    }

    @Test func groupsByDayKeepingOrder() {
        let days = HistoryFold.days([at(20, 9), at(20, 7), at(18, 23)], calendar: calendar) { $0 }
        #expect(days.map(\.day) == [at(20), at(18)])
        #expect(days.map(\.items.count) == [2, 1])
    }

    @Test func cacheFollowsNewDataAndSkipsUnreadable() {
        let key = "test.\(UUID())"
        #expect(DecodedCache.value([Int].self, from: Data("[1]".utf8), key: key) == [1])
        #expect(DecodedCache.value([Int].self, from: Data("[1,2]".utf8), key: key) == [1, 2])
        #expect(DecodedCache.value([Int].self, from: Data("oops".utf8), key: key) == nil)
    }
}
