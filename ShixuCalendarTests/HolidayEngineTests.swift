import XCTest
@testable import ShixuCalendar

final class HolidayEngineTests: XCTestCase {
    private func calendar(_ zone: String = "Asia/Shanghai") -> Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: zone)!
        return result
    }
    private func date(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar? = nil) -> Date {
        (calendar ?? self.calendar()).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    private func holidays(_ year: Int, _ month: Int, _ day: Int) -> [CalendarHoliday] {
        HolidayEngine.holidays(on: date(year, month, day), calendar: calendar())
    }

    func testEveryYearSnapshotAndInternationalRulesAreInApplicationBundle() throws {
        let catalog = try XCTUnwrap(HolidayEngine.catalog)
        XCTAssertGreaterThanOrEqual(catalog.countries.count, 240)
        XCTAssertGreaterThanOrEqual(catalog.subdivisionCount, 600)
        XCTAssertGreaterThanOrEqual(HolidayEngine.internationalRules.count, 200)
        for year in catalog.startYear...catalog.endYear {
            XCTAssertTrue(HolidayEngine.hasSnapshot(for: year), "Missing bundled year: \(year)")
        }
        XCTAssertFalse(HolidayEngine.hasSnapshot(for: catalog.endYear + 1))
    }

    func testLunarDateAndNewMoonMonthLabel() {
        XCTAssertEqual(CalendarEngine.lunarText(for: date(2026, 12, 16), calendar: calendar()), "初八")
        XCTAssertEqual(CalendarEngine.lunarText(for: date(2026, 12, 16), calendar: calendar(), fullDate: true), "冬月初八")
        XCTAssertEqual(CalendarEngine.lunarText(for: date(2026, 2, 17), calendar: calendar()), "正月")
        XCTAssertEqual(CalendarEngine.lunarText(for: date(2026, 2, 17), calendar: calendar(), fullDate: true), "正月初一")
    }

    func testLeapMonthDoesNotRepeatTraditionalFestival() {
        XCTAssertEqual(CalendarEngine.lunarText(for: date(2025, 7, 25), calendar: calendar(), fullDate: true), "闰六月初一")
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = calendar().timeZone
        let leap = lunar.dateComponents([.month, .isLeapMonth], from: date(2023, 3, 23))
        XCTAssertEqual(leap.month, 2)
        XCTAssertEqual(leap.isLeapMonth, true)
        XCTAssertFalse(HolidayEngine.traditionalHolidays(on: date(2023, 3, 23), calendar: calendar()).contains { $0.name == "龙抬头" })
    }

    func testLunarAndHolidayDatesRespectSelectedZoneAcrossMidnight() {
        let instant = ISO8601DateFormatter().date(from: "2026-02-16T18:00:00Z")!
        let shanghai = calendar()
        let newYork = calendar("America/New_York")
        XCTAssertEqual(CalendarEngine.lunarText(for: instant, calendar: shanghai, fullDate: true), "正月初一")
        XCTAssertEqual(CalendarEngine.lunarText(for: instant, calendar: newYork, fullDate: true), "腊月廿九")
        XCTAssertTrue(HolidayEngine.holidays(on: instant, calendar: shanghai).contains { $0.name == "春节" && $0.country == "CN" })
        XCTAssertTrue(HolidayEngine.holidays(on: instant, calendar: newYork).contains { $0.name == "除夕" })
        XCTAssertFalse(HolidayEngine.traditionalHolidays(on: instant, calendar: newYork).contains { $0.name == "春节" })
    }

    func testNewYearsEveUsesLastLunarDayRatherThanAlwaysDayThirty() {
        XCTAssertTrue(holidays(2026, 2, 16).contains { $0.name == "除夕" })
        XCTAssertTrue(holidays(2024, 2, 9).contains { $0.name == "除夕" })
        XCTAssertFalse(holidays(2026, 2, 15).contains { $0.name == "除夕" })
    }

    func testChineseTraditionalFestivalsAndNationalHoliday() {
        XCTAssertTrue(holidays(2026, 3, 3).contains { $0.name == "元宵节" })
        XCTAssertTrue(holidays(2026, 4, 5).contains { $0.name == "清明节" && $0.country == "CN" })
        XCTAssertTrue(holidays(2026, 6, 19).contains { $0.name == "端午节" })
        XCTAssertTrue(holidays(2026, 9, 25).contains { $0.name == "中秋节" })
        XCTAssertTrue(holidays(2026, 10, 1).contains { $0.name == "国庆节" && $0.country == "CN" })
    }

    func testForeignMovableHolidaysAndObservedDate() {
        XCTAssertTrue(holidays(2026, 4, 5).contains { $0.name == "复活节" })
        XCTAssertTrue(holidays(2026, 11, 26).contains { $0.name == "感恩节" && $0.country == "US" })
        XCTAssertTrue(holidays(2026, 7, 4).contains { $0.name == "独立日" && $0.country == "US" })
        XCTAssertTrue(holidays(2026, 7, 3).contains { $0.name == "独立日（补假）" && $0.country == "US" })
        XCTAssertTrue(holidays(2026, 5, 10).contains { $0.name == "母亲节" })
        XCTAssertTrue(holidays(2026, 6, 21).contains { $0.name == "父亲节" })
    }

    func testManyHolidaysOnOneDateStayDistinctAndCarryCountryAndRegion() {
        let christmas = holidays(2026, 12, 25)
        XCTAssertGreaterThan(christmas.filter { $0.name == "圣诞节" }.count, 50)
        XCTAssertEqual(Set(christmas.map(\.id)).count, christmas.count)
        let stateHoliday = holidays(2026, 2, 17).first { $0.country == "US" && $0.name == "Mardi Gras" }
        XCTAssertEqual(stateHoliday?.regions, ["LA"])
    }

    func testInternationalMovingDaysAndFiveYearInterval() {
        XCTAssertTrue(holidays(2026, 9, 24).contains { $0.name == "世界海事日" })
        XCTAssertFalse(holidays(2026, 9, 26).contains { $0.name == "世界海事日" })
        XCTAssertTrue(holidays(2026, 10, 5).contains { $0.name == "世界人居日" })
        XCTAssertTrue(holidays(2026, 11, 15).contains { $0.name == "世界道路交通事故受害者纪念日" })
        XCTAssertTrue(holidays(2026, 11, 19).contains { $0.name == "世界哲学日" })
        XCTAssertFalse(holidays(2026, 10, 20).contains { $0.name == "世界统计日" })
        XCTAssertTrue(holidays(2030, 10, 20).contains { $0.name == "世界统计日" })
    }

    func testInternationalWeeksCoverEveryDayAndStopAtExclusiveEnd() {
        for day in 4...10 { XCTAssertTrue(holidays(2026, 10, day).contains { $0.name.hasPrefix("世界空间周") }) }
        XCTAssertFalse(holidays(2026, 10, 11).contains { $0.name.hasPrefix("世界空间周") })
    }

    @MainActor func testCalendarDefaultsRepairMissingKeysAndPreserveExplicitOptOut() {
        let name = "HolidayEngineTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        AppSettings.registerCalendarDisplayDefaults(in: defaults)
        XCTAssertTrue(defaults.bool(forKey: "showLunar"))
        XCTAssertTrue(defaults.bool(forKey: "showHolidays"))
        defaults.set(false, forKey: "showLunar")
        defaults.set(false, forKey: "showHolidays")
        AppSettings.registerCalendarDisplayDefaults(in: defaults)
        XCTAssertFalse(defaults.bool(forKey: "showLunar"))
        XCTAssertFalse(defaults.bool(forKey: "showHolidays"))
    }
}
