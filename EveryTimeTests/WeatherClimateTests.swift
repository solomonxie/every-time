import Foundation
import Testing
@testable import EveryTime

struct WeatherClimateTests {
    let cal = Calendar(identifier: .gregorian)

    /// Every day from 2021-01-01 to 2024-12-31; `snowOn` lists the winters' first snow days.
    func days(snow: [(Int, Int, Int)], rainMonths: Set<Int> = [7]) -> [WeatherDay] {
        var out: [WeatherDay] = []
        for y in 2021...2025 {
            for m in 1...12 {
                for d in 1...Climate.monthLengths[m - 1] {
                    let isSnow = snow.contains { $0 == (y, m, d) }
                    out.append(WeatherDay(year: y, month: m, day: d,
                                          precipitation: rainMonths.contains(m) && d % 2 == 0 ? 5 : 0,
                                          snowfall: isSnow ? 2 : 0))
                }
            }
        }
        return out
    }

    var today: Date { cal.date(from: DateComponents(year: 2025, month: 12, day: 7))! }

    @Test func monthDayRoundTripsThroughSeasonOffset() {
        for md in [MonthDay(month: 8, day: 1), MonthDay(month: 11, day: 29), MonthDay(month: 1, day: 1), MonthDay(month: 7, day: 31)] {
            #expect(MonthDay(seasonOffset: md.seasonOffset) == md)
        }
        #expect(MonthDay(month: 8, day: 1).seasonOffset == 0)
        #expect(MonthDay(month: 12, day: 1).seasonOffset < MonthDay(month: 1, day: 5).seasonOffset)
    }

    @Test func firstSnowIsMedianAcrossWinters() throws {
        let data = days(snow: [(2021, 11, 7), (2021, 12, 20), (2022, 12, 1), (2023, 11, 4), (2024, 12, 12)])
        let climate = try #require(Climate.compute(from: data, today: today, calendar: cal))
        let snow = try #require(climate.firstSnow)
        #expect(snow.typical == MonthDay(month: 11, day: 19))
        #expect(snow.earliest == MonthDay(month: 11, day: 4))
        #expect(snow.latest == MonthDay(month: 12, day: 12))
        #expect(snow.snowyWinters == 4)
        #expect(snow.winters == 4)
        #expect(climate.thisWinter == nil)
    }

    @Test func thisWinterShowsFirstSnowSoFar() throws {
        let data = days(snow: [(2022, 12, 1), (2025, 11, 20)])
        let climate = try #require(Climate.compute(from: data, today: today, calendar: cal))
        #expect(climate.thisWinter == MonthDay(month: 11, day: 20))
    }

    @Test func noSnowGivesZeroSnowyWinters() throws {
        let climate = try #require(Climate.compute(from: days(snow: []), today: today, calendar: cal))
        #expect(climate.firstSnow?.snowyWinters == 0)
    }

    @Test func rainyDaysPerMonthAndSeason() throws {
        let climate = try #require(Climate.compute(from: days(snow: [], rainMonths: [6, 7, 8]), today: today, calendar: cal))
        #expect(Int(climate.months[6].rainDays.rounded()) == 15)
        #expect(climate.months[0].rainDays == 0)
        #expect(climate.rainySeason == 5...7)
    }

    @Test func snowDaysAreNotRainDays() {
        #expect(WeatherDay(year: 2024, month: 1, day: 1, precipitation: 4, snowfall: 3).isRain == false)
        #expect(WeatherDay(year: 2024, month: 1, day: 1, precipitation: 4, snowfall: 0).isRain)
        #expect(WeatherDay(year: 2024, month: 1, day: 1, precipitation: 0.4, snowfall: 0).isRain == false)
    }

    @Test func decodesOpenMeteoDaily() throws {
        let json = #"{"daily":{"time":["2024-07-01","2024-07-02","2024-07-03"],"precipitation_sum":[1.2,null,0],"snowfall_sum":[0,0,null]}}"#
        let days = try WeatherStore.decodeDays(Data(json.utf8))
        #expect(days.count == 2)
        #expect(days[0] == WeatherDay(year: 2024, month: 7, day: 1, precipitation: 1.2, snowfall: 0))
    }

    @Test func historyURLCoversFiveYears() throws {
        let place = Place(name: "X", country: nil, latitude: 39.9, longitude: 116.4)
        let url = WeatherStore.historyURL(place, today: today, calendar: cal).absoluteString
        #expect(url.contains("start_date=2020-12-04"))
        #expect(url.contains("end_date=2025-12-04"))
    }
}

extension WeatherClimateTests {
    @Test func dailyChanceFollowsRainyMonths() throws {
        let climate = try #require(Climate.compute(from: days(snow: [], rainMonths: [7]), today: today, calendar: cal))
        #expect(climate.rainChance.count == 365)
        #expect(abs(climate.chance(rain: true, month: 7, day: 15) - 0.5) < 0.2)
        #expect(climate.chance(rain: true, month: 1, day: 15) == 0)
        #expect(climate.chance(rain: false, month: 7, day: 15) == 0)
        #expect(climate.chance(rain: true, month: 2, day: 29) == climate.chance(rain: true, month: 2, day: 28))
    }
}
