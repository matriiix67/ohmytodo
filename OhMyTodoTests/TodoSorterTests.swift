import XCTest
@testable import OhMyTodo

final class TodoSorterTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: comps)!
    }

    func testSortOrdersOverdueTodayFutureUndatedCompleted() {
        let now = makeDate(2026, 12, 1, 14, 0)

        let completed = TodoItem(
            title: "Completed",
            isCompleted: true,
            reminderDate: makeDate(2026, 12, 1, 9, 0),
            createdAt: makeDate(2026, 12, 1, 8, 0),
            completedAt: makeDate(2026, 12, 1, 13, 0)
        )
        let undatedOlder = TodoItem(
            title: "Undated older",
            createdAt: makeDate(2026, 12, 1, 8, 0)
        )
        let undatedNewer = TodoItem(
            title: "Undated newer",
            createdAt: makeDate(2026, 12, 1, 12, 0)
        )
        let future = TodoItem(
            title: "Tomorrow",
            reminderDate: makeDate(2026, 12, 2, 9, 0),
            createdAt: makeDate(2026, 12, 1, 10, 0)
        )
        let dueToday = TodoItem(
            title: "Today 18:00",
            reminderDate: makeDate(2026, 12, 1, 18, 0),
            createdAt: makeDate(2026, 12, 1, 10, 0)
        )
        let overdue = TodoItem(
            title: "Overdue 10:00",
            reminderDate: makeDate(2026, 12, 1, 10, 0),
            createdAt: makeDate(2026, 12, 1, 7, 0)
        )

        let sorted = TodoSorter.sort(
            [completed, undatedOlder, future, undatedNewer, dueToday, overdue],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(
            sorted.map(\.title),
            ["Overdue 10:00", "Today 18:00", "Tomorrow", "Undated newer", "Undated older", "Completed"]
        )
    }

    func testBadgeCountModesAndMidnightBoundary() {
        let now = makeDate(2026, 12, 1, 22, 0)

        let overdue = TodoItem(title: "Overdue", reminderDate: makeDate(2026, 12, 1, 9, 0))
        let endOfToday = TodoItem(title: "23:59", reminderDate: makeDate(2026, 12, 1, 23, 59, 0))
        let nextMidnight = TodoItem(title: "00:00 next day", reminderDate: makeDate(2026, 12, 2, 0, 0, 0))
        let undated = TodoItem(title: "Undated")
        let completedDated = TodoItem(title: "Done", isCompleted: true, reminderDate: makeDate(2026, 12, 1, 10, 0))

        let items = [overdue, endOfToday, nextMidnight, undated, completedDated]

        XCTAssertEqual(
            TodoSorter.badgeCount(for: items, mode: .todayAndOverdue, now: now, calendar: calendar),
            2
        )
        XCTAssertEqual(
            TodoSorter.badgeCount(for: items, mode: .allDated, now: now, calendar: calendar),
            3
        )
    }

    func testSnoozedDateAlwaysLandsInFuture() {
        let now = makeDate(2026, 12, 1, 14, 0)
        let overdueDate = makeDate(2026, 12, 1, 9, 0)
        let futureDate = makeDate(2026, 12, 1, 15, 0)

        let snoozedOverdue = TodoSorter.snoozedDate(from: overdueDate, minutes: 10, now: now)
        XCTAssertEqual(snoozedOverdue, makeDate(2026, 12, 1, 14, 10))

        let snoozedFuture = TodoSorter.snoozedDate(from: futureDate, minutes: 10, now: now)
        XCTAssertEqual(snoozedFuture, makeDate(2026, 12, 1, 15, 10))
    }

    func testPresetDatesNeverReturnPastDates() {
        let lateNight = makeDate(2026, 12, 5, 22, 30) // Saturday night
        let presets = TodoSorter.presetDates(now: lateNight, calendar: calendar)
        XCTAssertEqual(presets.count, 4)
        XCTAssertEqual(Set(presets.map(\.date)).count, 4)
        for preset in presets {
            XCTAssertGreaterThan(preset.date, lateNight, "Preset \(preset.label) must be in the future")
        }
    }

    func testVisualStateClassification() {
        let now = makeDate(2026, 12, 1, 14, 0)
        let overdue = TodoItem(title: "A", reminderDate: makeDate(2026, 12, 1, 13, 0))
        let today = TodoItem(title: "B", reminderDate: makeDate(2026, 12, 1, 18, 0))
        let upcoming = TodoItem(title: "C", reminderDate: makeDate(2026, 12, 2, 9, 0))
        let undated = TodoItem(title: "D")
        let done = TodoItem(title: "E", isCompleted: true, reminderDate: makeDate(2026, 12, 1, 10, 0))

        XCTAssertEqual(TodoSorter.visualState(for: overdue, now: now, calendar: calendar), .overdue)
        XCTAssertEqual(TodoSorter.visualState(for: today, now: now, calendar: calendar), .dueToday)
        XCTAssertEqual(TodoSorter.visualState(for: upcoming, now: now, calendar: calendar), .upcoming)
        XCTAssertEqual(TodoSorter.visualState(for: undated, now: now, calendar: calendar), .none)
        XCTAssertEqual(TodoSorter.visualState(for: done, now: now, calendar: calendar), .completedWithDate)
    }

    func testNormalizedCalendarReminderDateZerosSeconds() {
        let raw = makeDate(2026, 12, 1, 15, 24, 47)
        let normalized = TodoSorter.normalizedCalendarReminderDate(raw, calendar: calendar)
        XCTAssertEqual(normalized, makeDate(2026, 12, 1, 15, 24, 0))
    }

    func testFormatHeaderDateAndSyncTime() {
        let sample = makeDate(2026, 12, 1, 9, 5, 7) // 2026-12-01 is Tuesday
        XCTAssertEqual(TodoSorter.formatHeaderDate(sample, calendar: calendar), "12月1日 周二")
        XCTAssertEqual(TodoSorter.formatSyncTime(sample, calendar: calendar), "09:05:07")
    }

    func testParseTimeInputValidAndInvalidCases() {
        // Live mode (allowPartialMinutes: false, allowHourOnly: false)
        XCTAssertEqual(TodoSorter.parseTimeInput("14:30")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("14:30")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("9:05")?.hour, 9)
        XCTAssertEqual(TodoSorter.parseTimeInput("9:05")?.minute, 5)
        XCTAssertEqual(TodoSorter.parseTimeInput("14：30")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("14：30")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("１４：３０")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("１４：３０")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("14.30")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("14.30")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("14 30")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("14 30")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("1430")?.hour, 14)
        XCTAssertEqual(TodoSorter.parseTimeInput("1430")?.minute, 30)
        XCTAssertEqual(TodoSorter.parseTimeInput("00:00")?.hour, 0)
        XCTAssertEqual(TodoSorter.parseTimeInput("00:00")?.minute, 0)
        XCTAssertEqual(TodoSorter.parseTimeInput("23:59")?.hour, 23)
        XCTAssertEqual(TodoSorter.parseTimeInput("23:59")?.minute, 59)

        // Mid-typing prefixes and invalid values in live mode
        for raw in ["1", "14", "14:", "14:3", "930", "24:00", "12:60", "abc", ""] {
            XCTAssertNil(TodoSorter.parseTimeInput(raw), "Expected nil in live mode for '\(raw)'")
        }

        // Commit mode (allowPartialMinutes: true, allowHourOnly: true)
        let partialColon = TodoSorter.parseTimeInput("9:5", allowPartialMinutes: true, allowHourOnly: true)
        XCTAssertEqual(partialColon?.hour, 9)
        XCTAssertEqual(partialColon?.minute, 5)

        let compact3 = TodoSorter.parseTimeInput("930", allowPartialMinutes: true, allowHourOnly: true)
        XCTAssertEqual(compact3?.hour, 9)
        XCTAssertEqual(compact3?.minute, 30)

        let twoDigitHour = TodoSorter.parseTimeInput("15", allowPartialMinutes: true, allowHourOnly: true)
        XCTAssertEqual(twoDigitHour?.hour, 15)
        XCTAssertEqual(twoDigitHour?.minute, 0)

        let oneDigitHour = TodoSorter.parseTimeInput("9", allowPartialMinutes: true, allowHourOnly: true)
        XCTAssertEqual(oneDigitHour?.hour, 9)
        XCTAssertEqual(oneDigitHour?.minute, 0)

        for raw in ["24", "25:00", "12:60", "12:34:56", "abc"] {
            XCTAssertNil(
                TodoSorter.parseTimeInput(raw, allowPartialMinutes: true, allowHourOnly: true),
                "Expected nil in commit mode for '\(raw)'"
            )
        }
    }

    func testApplyingTimePreservesCalendarDayAndZerosSeconds() {
        let laterSameDay = makeDate(2026, 12, 2, 18, 45, 33)
        let earlierSameDay = TodoSorter.applyingTime(hour: 9, minute: 15, to: laterSameDay, calendar: calendar)
        XCTAssertEqual(earlierSameDay, makeDate(2026, 12, 2, 9, 15, 0))

        let earlySample = makeDate(2026, 12, 2, 9, 5, 0)
        XCTAssertEqual(TodoSorter.formatTime(earlySample, calendar: calendar), "09:05")
    }

    func testFormatRelativeReminderAndCompletedAt() {
        let now = makeDate(2026, 12, 2, 14, 0, 0)

        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 2, 13, 59, 30), now: now, calendar: calendar), "刚刚逾期")
        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 2, 13, 45, 0), now: now, calendar: calendar), "已逾期 15 分钟")
        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 2, 11, 0, 0), now: now, calendar: calendar), "已逾期 3 小时")
        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 1, 9, 0, 0), now: now, calendar: calendar), "已逾期 · 昨天 09:00")
        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 2, 14, 25, 0), now: now, calendar: calendar), "25 分钟后 · 14:25")
        XCTAssertEqual(TodoSorter.formatRelativeReminder(makeDate(2026, 12, 2, 18, 0, 0), now: now, calendar: calendar), "今天 18:00")

        XCTAssertEqual(TodoSorter.formatCompletedAt(makeDate(2026, 12, 2, 10, 30, 0), now: now, calendar: calendar), "完成于 10:30")
        XCTAssertEqual(TodoSorter.formatCompletedAt(makeDate(2026, 12, 1, 20, 15, 0), now: now, calendar: calendar), "完成于 昨天 20:15")
        XCTAssertEqual(TodoSorter.formatCompletedAt(makeDate(2026, 11, 28, 8, 0, 0), now: now, calendar: calendar), "完成于 11月28日")
    }
}
