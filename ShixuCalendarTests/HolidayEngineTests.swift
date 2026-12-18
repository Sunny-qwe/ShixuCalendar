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

    func testCommonHolidayDatesAreIncludedInApplicationBundle() throws {
        struct DatedFestivals: Decodable {
            let startYear: Int
            let endYear: Int
            let dates: [String: [String]]
        }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "common-holidays", withExtension: "json"))
        let catalog = try JSONDecoder().decode(DatedFestivals.self, from: Data(contentsOf: url))
        XCTAssertEqual(catalog.startYear, 2020)
        XCTAssertEqual(catalog.endYear, 2035)
        for year in catalog.startYear...catalog.endYear {
            let records = catalog.dates.filter { $0.key.hasPrefix("\(year)-") }.flatMap { $0.value }
            XCTAssertEqual(records.sorted(), ["冬至", "复活节", "清明节", "耶稣受难日", "复活节星期一"].sorted(), "Missing dates for \(year)")
        }
        for (key, names) in catalog.dates {
            let parts = key.split(separator: "-").map { Int($0)! }
            let actual = holidays(parts[0], parts[1], parts[2]).map(\.name)
            for name in names { XCTAssertTrue(actual.contains(name), "Missing \(name) on \(key)") }
        }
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
        XCTAssertTrue(HolidayEngine.holidays(on: instant, calendar: shanghai).contains { $0.name == "春节" })
        XCTAssertTrue(HolidayEngine.holidays(on: instant, calendar: newYork).contains { $0.name == "除夕" })
        XCTAssertFalse(HolidayEngine.traditionalHolidays(on: instant, calendar: newYork).contains { $0.name == "春节" })
    }

    func testNewYearsEveUsesLastLunarDayRatherThanAlwaysDayThirty() {
        XCTAssertTrue(holidays(2026, 2, 16).contains { $0.name == "除夕" })
        XCTAssertTrue(holidays(2024, 2, 9).contains { $0.name == "除夕" })
        XCTAssertFalse(holidays(2026, 2, 15).contains { $0.name == "除夕" })
    }

    func testFixedAndDatedFestivalsRespectSelectedZoneAcrossMidnight() {
        let shanghai = calendar()
        let newYork = calendar("America/New_York")
        let formatter = ISO8601DateFormatter()
        let christmas = formatter.date(from: "2026-12-24T18:00:00Z")!
        XCTAssertEqual(HolidayEngine.holidays(on: christmas, calendar: shanghai).map(\.name), ["圣诞节"])
        XCTAssertEqual(HolidayEngine.holidays(on: christmas, calendar: newYork).map(\.name), ["平安夜"])
        let qingming = formatter.date(from: "2026-04-04T18:00:00Z")!
        let names = HolidayEngine.holidays(on: qingming, calendar: shanghai).map(\.name)
        XCTAssertTrue(names.contains("清明节"))
        XCTAssertTrue(names.contains("复活节"))
        XCTAssertFalse(HolidayEngine.holidays(on: qingming, calendar: newYork).contains { ["清明节", "复活节"].contains($0.name) })
    }

    func testChineseTraditionalFestivalsAndNationalHoliday() {
        XCTAssertTrue(holidays(2026, 3, 3).contains { $0.name == "元宵节" })
        XCTAssertTrue(holidays(2026, 4, 5).contains { $0.name == "清明节" })
        XCTAssertTrue(holidays(2026, 6, 19).contains { $0.name == "端午节" })
        XCTAssertTrue(holidays(2026, 9, 25).contains { $0.name == "中秋节" })
        XCTAssertTrue(holidays(2026, 10, 1).contains { $0.name == "国庆节" })
    }

    func testCommonMovableHolidaysUseTheirFestivalDates() {
        XCTAssertTrue(holidays(2024, 4, 4).contains { $0.name == "清明节" })
        XCTAssertTrue(holidays(2025, 4, 4).contains { $0.name == "清明节" })
        XCTAssertFalse(holidays(2025, 4, 5).contains { $0.name == "清明节" })
        XCTAssertTrue(holidays(2026, 4, 5).contains { $0.name == "复活节" })
        XCTAssertTrue(holidays(2027, 3, 28).contains { $0.name == "复活节" })
        XCTAssertTrue(holidays(2026, 11, 26).contains { $0.name == "感恩节" })
        XCTAssertFalse(holidays(2026, 11, 19).contains { $0.name == "感恩节" })
        XCTAssertTrue(holidays(2026, 5, 10).contains { $0.name == "母亲节" })
        XCTAssertTrue(holidays(2026, 6, 21).contains { $0.name == "父亲节" })
        XCTAssertTrue(holidays(2027, 5, 9).contains { $0.name == "母亲节" })
        XCTAssertTrue(holidays(2027, 6, 20).contains { $0.name == "父亲节" })
        XCTAssertTrue(holidays(2027, 11, 25).contains { $0.name == "感恩节" })
    }

    func testAddedCommonDomesticAndInternationalHolidays() {
        for (month, day, name) in [(1, 10, "中国人民警察节"), (3, 14, "白色情人节"),
                                   (3, 17, "圣帕特里克节"), (4, 22, "世界地球日"),
                                   (5, 12, "护士节"), (6, 5, "世界环境日"),
                                   (7, 4, "美国独立日"), (7, 14, "法国国庆日"),
                                   (9, 18, "九一八纪念日"), (9, 30, "烈士纪念日"),
                                   (10, 24, "联合国日"), (11, 11, "光棍节"),
                                   (12, 13, "国家公祭日"), (12, 26, "节礼日"), (12, 31, "跨年夜")] {
            XCTAssertTrue(holidays(2026, month, day).contains { $0.name == name }, "Missing \(name)")
        }
        XCTAssertTrue(holidays(2026, 5, 24).contains { $0.name == "佛诞节" })
        XCTAssertTrue(holidays(2026, 8, 6).contains { $0.name == "火把节" })
        XCTAssertTrue(holidays(2026, 1, 19).contains { $0.name == "马丁·路德·金日" })
        XCTAssertTrue(holidays(2026, 9, 7).contains { $0.name == "美国劳动节" })
        XCTAssertTrue(holidays(2026, 11, 27).contains { $0.name == "黑色星期五" })
        XCTAssertTrue(holidays(2026, 4, 3).contains { $0.name == "耶稣受难日" })
        XCTAssertTrue(holidays(2026, 4, 6).contains { $0.name == "复活节星期一" })
        XCTAssertTrue(holidays(2026, 12, 22).contains { $0.name == "冬至" })
        XCTAssertTrue(holidays(2026, 5, 20).contains { $0.name == "520表白日" })
        XCTAssertTrue(holidays(2026, 8, 8).contains { $0.name == "全民健身日" })
        XCTAssertTrue(holidays(2026, 11, 8).contains { $0.name == "中国记者节" })
    }

    func testTwentyFourSolarTerms() {
        XCTAssertEqual(HolidayEngine.solarTerm(on: date(2026, 2, 4), calendar: calendar()), "立春")
        XCTAssertEqual(HolidayEngine.solarTerm(on: date(2026, 4, 5), calendar: calendar()), "清明")
        XCTAssertEqual(HolidayEngine.solarTerm(on: date(2026, 6, 21), calendar: calendar()) ?? HolidayEngine.solarTerm(on: date(2026, 6, 22), calendar: calendar()), "夏至")
        XCTAssertEqual(HolidayEngine.solarTerm(on: date(2026, 9, 23), calendar: calendar()), "秋分")
        XCTAssertEqual(HolidayEngine.solarTerm(on: date(2026, 12, 22), calendar: calendar()), "冬至")
        XCTAssertNil(HolidayEngine.solarTerm(on: date(2026, 12, 25), calendar: calendar()))
    }

    func testChristmasAppearsOnceWithoutCountryVariants() {
        let christmas = holidays(2026, 12, 25)
        XCTAssertEqual(christmas.map(\.name), ["圣诞节"])
        XCTAssertEqual(Set(christmas.map(\.id)).count, christmas.count)
    }

    func testPublicHolidayBreaksDoNotRepeatTheFestivalName() {
        XCTAssertTrue(holidays(2026, 1, 1).contains { $0.name == "元旦" })
        XCTAssertTrue(holidays(2026, 5, 1).contains { $0.name == "劳动节" })
        XCTAssertTrue(holidays(2026, 10, 1).contains { $0.name == "国庆节" })
        XCTAssertFalse(holidays(2026, 1, 2).contains { $0.name == "元旦" })
        XCTAssertFalse(holidays(2026, 5, 2).contains { $0.name == "劳动节" })
        XCTAssertFalse(holidays(2026, 10, 2).contains { $0.name == "国庆节" })
    }

    func testUncommonInternationalAndRegionalHolidaysAreExcluded() {
        for (month, day) in [(2, 2), (7, 3), (9, 24), (10, 5), (11, 19)] {
            XCTAssertTrue(holidays(2026, month, day).isEmpty, "Unexpected holiday on \(month)-\(day)")
        }
        XCTAssertEqual(holidays(2026, 2, 17).map(\.name), ["春节"])
    }

    func testCommonFestivalListStaysSmallAndDeduplicatedAcrossYears() {
        let civil = calendar()
        for year in 2020...2035 {
            var current = date(year, 1, 1)
            let end = date(year + 1, 1, 1)
            var count = 0
            while current < end {
                let records = HolidayEngine.holidays(on: current, calendar: civil)
                XCTAssertEqual(Set(records.map(\.name)).count, records.count)
                XCTAssertFalse(records.contains { ["上巳节", "寒衣节", "下元节", "世界海事日", "Mardi Gras"].contains($0.name) })
                count += records.count
                current = civil.date(byAdding: .day, value: 1, to: current)!
            }
            XCTAssertGreaterThanOrEqual(count, 65, "Missing common festivals in \(year)")
            XCTAssertLessThanOrEqual(count, 80, "Holiday list became too broad in \(year)")
        }
    }

    func testStatutoryRestAndWorkdays2026And2027() {
        // 国办发明电〔2025〕7号 (2026) / 国办发明电〔2026〕10号 (2027)
        for (y,m,d) in [(2026,1,1),(2026,1,3),(2026,2,15),(2026,2,23),(2026,4,6),(2026,5,5),(2026,6,21),(2026,9,27),(2026,10,7),
                        (2027,1,3),(2027,2,5),(2027,2,13),(2027,4,5),(2027,5,5),(2027,6,9),(2027,9,15),(2027,10,7)] {
            XCTAssertEqual(HolidayEngine.statutoryKind(on: date(y,m,d), calendar: calendar()), .rest, "\(y)-\(m)-\(d) should be 休")
        }
        for (y,m,d) in [(2026,1,4),(2026,2,14),(2026,2,28),(2026,5,9),(2026,9,20),(2026,10,10),
                        (2027,1,31),(2027,2,14),(2027,5,8),(2027,9,26),(2027,10,9)] {
            XCTAssertEqual(HolidayEngine.statutoryKind(on: date(y,m,d), calendar: calendar()), .work, "\(y)-\(m)-\(d) should be 班")
        }
        for (y,m,d) in [(2026,1,5),(2026,2,24),(2026,10,8),(2027,6,10),(2027,9,16),(2028,1,1)] {
            XCTAssertNil(HolidayEngine.statutoryKind(on: date(y,m,d), calendar: calendar()), "\(y)-\(m)-\(d) should have no badge")
        }
        // Totals: 2026 rest 33 / work 6; 2027 rest 29 / work 5.
        for (year, rest, work) in [(2026,33,6),(2027,29,5)] {
            var r=0, w=0, current=date(year,1,1); let end=date(year+1,1,1)
            while current < end {
                switch HolidayEngine.statutoryKind(on: current, calendar: calendar()) {
                case .rest: r+=1; case .work: w+=1; case nil: break
                }
                current = calendar().date(byAdding: .day, value: 1, to: current)!
            }
            XCTAssertEqual(r, rest, "\(year) rest days"); XCTAssertEqual(w, work, "\(year) workdays")
        }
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
