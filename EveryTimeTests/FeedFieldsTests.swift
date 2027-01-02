import Foundation
import Testing
@testable import EveryTime

struct FeedFieldsTests {
    private func at(_ hour: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + hour * 3600) }

    private func feed(_ type: LaborEvent.Feed, _ hour: Double, ml: Int? = nil, foods: [String]? = nil) -> LaborEvent {
        var e = LaborEvent(kind: .fed, time: at(hour)); e.feed = type; e.level = ml; e.foods = foods
        return e
    }

    @Test func waterIsNotAFeed() {
        let bottle = feed(.formula, 1, ml: 60), water = feed(.solids, 2, ml: 30, foods: ["Water"])
        let soup = feed(.solids, 3, foods: ["Water", "Banana"])
        #expect(water.isWater && !water.isFeed && water.title == "Water · 30 ml" && water.badge == .emoji("💧"))
        #expect(!soup.isWater && soup.isFeed)
        let day = DaySummary(day: at(2), events: [bottle, water], now: at(4), calendar: .current)
        #expect(day.feeds == 1 && day.bottleMl == 60)
        var settings = CareAlarmSettings(); settings.feedOn = true; settings.longerAtNight = false
        #expect(CareAlarmPlan.next(.feed, events: [bottle, water], settings: settings, birth: nil, now: at(2.5)) == at(4))
    }

    @Test func aNewTypeStartsEmptyButBottlesShareTheAmount() {
        var e = feed(.pumped, 1, ml: 65)
        e.setFeed(.formula)
        #expect(e.level == 65)
        e.setFeed(.breast)
        #expect(e.level == nil)
        e.setFeed(.solids); e.toggleFood("Egg"); e.eaten = .most; e.reaction = .rash
        e.setFeed(.formula)
        #expect(e.foods == nil && e.eaten == nil && e.reaction == nil)
    }

    @Test func quickAmountsStartWithTheLastOne() {
        let log = [feed(.formula, 1, ml: 90), feed(.formula, 2, ml: 90), feed(.formula, 3, ml: 70), feed(.formula, 4, ml: 65), feed(.pumped, 5, ml: 20)]
        #expect(feed(.formula, 6).quickAmounts(from: log).map(\.ml) == [65, 70, 90])
        #expect(feed(.formula, 6).quickAmounts(from: log).first?.isLast == true)
        #expect(feed(.formula, 0).quickAmounts(from: log).map(\.ml) == [60, 90, 120])
        #expect(feed(.solids, 6, foods: ["Water"]).quickAmounts(from: log).map(\.ml) == [30, 60, 90])
    }

    @Test func dialsFollowTheFinger() {
        #expect(FeedDial.capacity(level: 0, usual: 65) == 120)
        #expect(FeedDial.capacity(level: 130, usual: 65) == 240)
        #expect(FeedDial.capacity(level: 0, usual: 120) == 240)
        #expect(FeedDial.ml(y: 136, bottom: 204, height: 136, capacity: 120) == 60)
        #expect(FeedDial.ml(y: 0, bottom: 204, height: 136, capacity: 120) == 120)
        #expect(FeedDial.minutes(dx: 40, dy: 0, from: nil) == 15)
        #expect(FeedDial.minutes(dx: 5, dy: -40, from: 58) == 60)
        #expect(FeedDial.minutes(dx: -5, dy: -40, from: 2) == 0)
        #expect(FeedDial.eatenStep(y: 170) == 0 && FeedDial.eatenStep(y: 120) == 3 && FeedDial.eatenStep(y: 0) == 4)
    }

    @Test func theFoodListGrowsFromTheLog() {
        let log = [feed(.solids, 1, foods: ["Dragon fruit"]), feed(.solids, 2, foods: ["Peas", "Egg"])]
        let book = BabyFoodBook(events: log)
        #expect(book.recent().prefix(3).map(\.name) == ["Peas", "Egg", "Dragon fruit"])
        #expect(book.groups.last == .added && book.search("drag").map(\.name) == ["Dragon fruit"])
        #expect(BabyFoodBook(events: log, hidden: ["dragon fruit"]).own.isEmpty)
        #expect(BabyFoodBook(events: log, added: ["Dragon fruit"], hidden: ["dragon fruit"]).own.count == 1)
        #expect(BabyFood.clean("  fish, · pie ") == "Fish pie" && BabyFood.clean("BANANA") == "Banana" && BabyFood.clean(" , ") == nil)
    }

    @Test func firstTimeComesFromTheLog() {
        let log = [feed(.solids, 1, foods: ["Banana"])]
        #expect(feed(.solids, 2, foods: ["Banana", "Egg"]).firstTimers(in: log).map(\.name) == ["Egg"])
        #expect(feed(.solids, 0, foods: ["Banana"]).firstTimers(in: log).count == 1)
    }

    @Test func renamingKeepsEachFoodOnce() {
        var e = feed(.solids, 1, foods: ["Dragon frut", "Banana"])
        e.renameFood("dragon frut", to: "Banana")
        #expect(e.foods == ["Banana"])
    }

    @Test func csvAndOldDataRead() throws {
        var meal = feed(.solids, 1, foods: ["Banana", "Dragon fruit"]); meal.eaten = .taste; meal.liking = .refused; meal.reaction = .tummy
        for event in [meal, feed(.solids, 2, ml: 40, foods: ["Water"]), feed(.solids, 3)] {
            var back = LaborEvent(id: event.id, kind: .fed, time: event.time)
            LaborLogCSV.apply(LaborLogCSV.details(event), to: &back)
            #expect(back == event)
            #expect(try JSONDecoder().decode(LaborEvent.self, from: JSONEncoder().encode(event)) == event)
        }
        var old = LaborEvent(kind: .fed, time: at(1))
        LaborLogCSV.apply("Solids", to: &old)
        #expect(old.feed == .solids && old.foods == nil && old.title == "Baby food")
    }
}
