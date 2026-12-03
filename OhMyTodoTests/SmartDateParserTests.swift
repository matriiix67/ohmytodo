import XCTest
@testable import OhMyTodo

final class SmartDateParserTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: comps)!
    }

    func testRelativeDurationsAtPrefixAndSuffix() {
        // 2026-12-02 14:00 (Wednesday)
        let now = makeDate(2026, 12, 2, 14, 0)

        let minsPrefix = SmartDateParser.parse("30分钟后 喝水", now: now, calendar: calendar)
        XCTAssertEqual(minsPrefix?.cleanedTitle, "喝水")
        XCTAssertEqual(minsPrefix?.reminderDate, makeDate(2026, 12, 2, 14, 30))

        let hoursSuffix = SmartDateParser.parse("喝水 2小时后", now: now, calendar: calendar)
        XCTAssertEqual(hoursSuffix?.cleanedTitle, "喝水")
        XCTAssertEqual(hoursSuffix?.reminderDate, makeDate(2026, 12, 2, 16, 0))

        let halfHour = SmartDateParser.parse("半小时后 站起来活动", now: now, calendar: calendar)
        XCTAssertEqual(halfHour?.cleanedTitle, "站起来活动")
        XCTAssertEqual(halfHour?.reminderDate, makeDate(2026, 12, 2, 14, 30))

        let hanHour = SmartDateParser.parse("一小时后 复盘会议", now: now, calendar: calendar)
        XCTAssertEqual(hanHour?.cleanedTitle, "复盘会议")
        XCTAssertEqual(hanHour?.reminderDate, makeDate(2026, 12, 2, 15, 0))
    }

    func testDayKeywordAndOptionalClockTime() {
        // 2026-12-02 14:00 is Wednesday
        let now = makeDate(2026, 12, 2, 14, 0)

        let tomorrowColon = SmartDateParser.parse("明天 14:30 产品评审", now: now, calendar: calendar)
        XCTAssertEqual(tomorrowColon?.cleanedTitle, "产品评审")
        XCTAssertEqual(tomorrowColon?.reminderDate, makeDate(2026, 12, 3, 14, 30))

        let suffixPeriodHalf = SmartDateParser.parse("产品评审 明天下午3点半", now: now, calendar: calendar)
        XCTAssertEqual(suffixPeriodHalf?.cleanedTitle, "产品评审")
        XCTAssertEqual(suffixPeriodHalf?.reminderDate, makeDate(2026, 12, 3, 15, 30))

        let tonight = SmartDateParser.parse("今晚 21:00 复盘", now: now, calendar: calendar)
        XCTAssertEqual(tonight?.cleanedTitle, "复盘")
        XCTAssertEqual(tonight?.reminderDate, makeDate(2026, 12, 2, 21, 0))

        let dayAfterTomorrow = SmartDateParser.parse("后天早上9点 出发", now: now, calendar: calendar)
        XCTAssertEqual(dayAfterTomorrow?.cleanedTitle, "出发")
        XCTAssertEqual(dayAfterTomorrow?.reminderDate, makeDate(2026, 12, 4, 9, 0))

        let nextMonday = SmartDateParser.parse("下周一 10:00 周会", now: now, calendar: calendar)
        XCTAssertEqual(nextMonday?.cleanedTitle, "周会")
        XCTAssertEqual(nextMonday?.reminderDate, makeDate(2026, 12, 7, 10, 0))

        let saturday = SmartDateParser.parse("周六 10:00 跑步", now: now, calendar: calendar)
        XCTAssertEqual(saturday?.cleanedTitle, "跑步")
        XCTAssertEqual(saturday?.reminderDate, makeDate(2026, 12, 5, 10, 0))

        let tomorrowDefault = SmartDateParser.parse("明天 提交报销", now: now, calendar: calendar)
        XCTAssertEqual(tomorrowDefault?.cleanedTitle, "提交报销")
        XCTAssertEqual(tomorrowDefault?.reminderDate, makeDate(2026, 12, 3, 9, 0))

        let tonightEight = SmartDateParser.parse("今晚 8点 复盘", now: now, calendar: calendar)
        XCTAssertEqual(tonightEight?.cleanedTitle, "复盘")
        XCTAssertEqual(tonightEight?.reminderDate, makeDate(2026, 12, 2, 20, 0))

        let todayEvening = SmartDateParser.parse("今天晚上 7:30 吃饭", now: now, calendar: calendar)
        XCTAssertEqual(todayEvening?.cleanedTitle, "吃饭")
        XCTAssertEqual(todayEvening?.reminderDate, makeDate(2026, 12, 2, 19, 30))

        let tomorrowNightHalf = SmartDateParser.parse("明晚 9点半 健身", now: now, calendar: calendar)
        XCTAssertEqual(tomorrowNightHalf?.cleanedTitle, "健身")
        XCTAssertEqual(tomorrowNightHalf?.reminderDate, makeDate(2026, 12, 3, 21, 30))

        let tomorrowEveningTen = SmartDateParser.parse("明天晚上 10点 读书", now: now, calendar: calendar)
        XCTAssertEqual(tomorrowEveningTen?.cleanedTitle, "读书")
        XCTAssertEqual(tomorrowEveningTen?.reminderDate, makeDate(2026, 12, 3, 22, 0))

        let tomorrowEarlyMidnight = SmartDateParser.parse("明早 12点 出发", now: now, calendar: calendar)
        XCTAssertEqual(tomorrowEarlyMidnight?.cleanedTitle, "出发")
        XCTAssertEqual(tomorrowEarlyMidnight?.reminderDate, makeDate(2026, 12, 3, 0, 0))
    }

    func testStandaloneClockRollsOverIfPassedToday() {
        let now = makeDate(2026, 12, 2, 14, 0)

        let passedToday = SmartDateParser.parse("10:00 买咖啡", now: now, calendar: calendar)
        XCTAssertEqual(passedToday?.cleanedTitle, "买咖啡")
        XCTAssertEqual(passedToday?.reminderDate, makeDate(2026, 12, 3, 10, 0))

        let upcomingToday = SmartDateParser.parse("18:30 健身", now: now, calendar: calendar)
        XCTAssertEqual(upcomingToday?.cleanedTitle, "健身")
        XCTAssertEqual(upcomingToday?.reminderDate, makeDate(2026, 12, 2, 18, 30))

        let fullWidth = SmartDateParser.parse("１８：３０ 健身", now: now, calendar: calendar)
        XCTAssertEqual(fullWidth?.cleanedTitle, "健身")
        XCTAssertEqual(fullWidth?.reminderDate, makeDate(2026, 12, 2, 18, 30))
    }

    func testNegativeAndNonDestructiveCasesReturnNil() {
        let now = makeDate(2026, 12, 2, 14, 0)

        XCTAssertNil(SmartDateParser.parse("今天总结", now: now, calendar: calendar))
        XCTAssertNil(SmartDateParser.parse("明天", now: now, calendar: calendar))
        XCTAssertNil(SmartDateParser.parse("修复 25:00 bug", now: now, calendar: calendar))
        XCTAssertNil(SmartDateParser.parse("写周报", now: now, calendar: calendar))
        XCTAssertNil(SmartDateParser.parse("   ", now: now, calendar: calendar))
    }
}
