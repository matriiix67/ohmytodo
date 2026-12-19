import Foundation

/// Parsed natural-language reminder extracted from quick-add input.
struct SmartDateParseResult: Equatable, Sendable {
    let cleanedTitle: String
    let reminderDate: Date
    let matchedPhrase: String
}

/// Parse reminders independently of the UI language so bilingual input works in either mode.
enum SmartDateParser {
    private enum MatchPosition {
        case prefix
        case suffix
    }

    private struct ClockComponents {
        let period: String?
        let hour: Int
        let minute: Int
    }

    private static let relativeCorePattern = #"(?:(\d+)\s*(?:分钟|分|min|m)后|(半|半个)\s*(?:小时|钟头)后|(\d+(?:\.5)?|一|两|二|三)\s*(?:小时|个小时|h)后)"#
    private static let dayCorePattern = #"(今天晚上|今天|今日|今晚|明天早上|明天晚上|明早|明晚|明天|明日|大后天|后天|(?:下周|下星期)[一二三四五六日天]|(?:本周)?(?:周|星期)[一二三四五六日天])"#
    // After a space, only consume minutes with a 分 unit. Keep titles like “2 号会议室” intact.
    private static let clockCorePattern = #"(?:(上午|早上|中午|下午|晚上|傍晚)\s*)?(?:(\d{1,2}):(\d{2})|(\d{1,2})\s*点半|(\d{1,2})\s*点(?:\s+(?=\d{1,2}\s*分))?(\d{1,2})(?:\s*分)?|(\d{1,2})\s*点)"#

    private static let relativePrefixRegex = try! NSRegularExpression(
        pattern: "^\(relativeCorePattern)(?=$|\\s|[\\p{Han}，,、\\-])",
        options: [.caseInsensitive]
    )
    private static let relativeSuffixRegex = try! NSRegularExpression(
        pattern: "(?:^|\\s|[，,、\\-])(\(relativeCorePattern))$",
        options: [.caseInsensitive]
    )
    private static let dayClockPrefixRegex = try! NSRegularExpression(
        pattern: "^\(dayCorePattern)(?:\\s*\(clockCorePattern))?(?=$|\\s|[\\p{Han}，,、\\-])",
        options: []
    )
    private static let dayClockSuffixRegex = try! NSRegularExpression(
        pattern: "(?:^|\\s|[，,、\\-])(\(dayCorePattern)(?:\\s*\(clockCorePattern))?)$",
        options: []
    )
    private static let standaloneClockPrefixRegex = try! NSRegularExpression(
        pattern: "^\(clockCorePattern)(?=$|\\s|[\\p{Han}，,、\\-])",
        options: []
    )
    private static let standaloneClockSuffixRegex = try! NSRegularExpression(
        pattern: "(?:^|\\s|[，,、\\-])(\(clockCorePattern))$",
        options: []
    )

    private static let englishWeekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let englishPattern: String = {
        let days = englishWeekdays.joined(separator: "|")
        let duration = #"in\s+(?<amount>\d+|an?|one)\s*(?<unit>minutes?|mins?|hours?|hrs?|h|m)"#
        let day = #"(?<day>today|tomorrow|tonight|(?:(?:on|next)\s+)?(?:\#(days)))"#
        // Require either a colon or AM/PM. A trailing number can be part of the task itself.
        let clock = #"(?:at\s+)?(?=\d{1,2}(?::\d\d|\s*[ap]m))(?<hour>\d{1,2})(?::(?<minute>\d\d))?(?:\s*(?<period>[ap]m))?"#
        let dayOnly = #"(?<dayOnly>tomorrow|tonight)(?!\s+(?:at\b|\d{1,2}:))"#
        return #"(?<when>\#(duration)|(?:\#(day)\s+)?\#(clock)|\#(dayOnly))"#
    }()
    private static let englishPrefix = try! NSRegularExpression(
        pattern: #"^\#(englishPattern)(?=$|[\s,，])"#, options: .caseInsensitive
    )
    private static let englishSuffix = try! NSRegularExpression(
        pattern: #"(?:^|[\s,，])\#(englishPattern)$"#, options: .caseInsensitive
    )

    static func parse(
        _ input: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SmartDateParseResult? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized = normalizeWidth(trimmed)

        if normalized.utf8.contains(where: { (65...90).contains($0) || (97...122).contains($0) }),
           let result = matchEnglish(trimmed: trimmed, normalized: normalized, now: now, calendar: calendar) {
            return result
        }

        for position in [MatchPosition.prefix, MatchPosition.suffix] {
            if let result = matchRelative(trimmed: trimmed, normalized: normalized, position: position, now: now, calendar: calendar) {
                return result
            }
            if let result = matchDayAndOptionalClock(trimmed: trimmed, normalized: normalized, position: position, now: now, calendar: calendar) {
                return result
            }
            if let result = matchStandaloneClock(trimmed: trimmed, normalized: normalized, position: position, now: now, calendar: calendar) {
                return result
            }
        }

        return nil
    }

    // MARK: - Matchers

    private static func matchEnglish(
        trimmed: String, normalized: String, now: Date, calendar: Calendar
    ) -> SmartDateParseResult? {
        guard let match = firstMatch(englishPrefix, in: normalized)
                ?? firstMatch(englishSuffix, in: normalized) else { return nil }
        func capture(_ name: String) -> String? {
            substring(in: normalized, range: match.range(withName: name))?.lowercased()
        }
        let range = match.range(withName: "when")
        let date: Date
        if let amount = capture("amount"), let unit = capture("unit") {
            guard let count = ["a", "an", "one"].contains(amount) ? 1 : Int(amount),
                  count > 0, count <= (unit.hasPrefix("h") ? 72 : 1440) else { return nil }
            date = now.addingTimeInterval(Double(count * (unit.hasPrefix("h") ? 3600 : 60)))
        } else {
            let day = capture("day") ?? capture("dayOnly")
            let period = capture("period")
            // A bare 24-hour clock may belong to a longer Chinese date expression.
            if day == nil && period == nil && capture("when")?.hasPrefix("at ") != true { return nil }
            let minute = Int(capture("minute") ?? "0") ?? 0
            var hour = Int(capture("hour") ?? "") ?? (day == "tonight" ? 21 : 9)
            guard hour < 24, minute < 60 else { return nil }
            if let period {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (period == "pm" ? 12 : 0)
            }
            var offset = day == "tomorrow" ? 1 : 0
            let today = TodoSorter.applyingTime(hour: hour, minute: minute, to: now, calendar: calendar)
            if let day, let name = day.split(separator: " ").last,
               let index = englishWeekdays.firstIndex(of: String(name)) {
                let weekday = calendar.component(.weekday, from: now) - 1
                if day.hasPrefix("next ") {
                    offset = 7 - (weekday + 6) % 7 + (index + 6) % 7
                } else {
                    offset = (index - weekday + 7) % 7
                    if offset == 0 && today <= now { offset = 7 }
                }
            } else if day == nil && today <= now {
                offset = 1
            }
            guard let target = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
            date = TodoSorter.applyingTime(hour: hour, minute: minute, to: target, calendar: calendar)
        }
        return buildResult(trimmed: trimmed, nsRange: range, date: date, calendar: calendar)
    }

    private static func matchRelative(
        trimmed: String,
        normalized: String,
        position: MatchPosition,
        now: Date,
        calendar: Calendar
    ) -> SmartDateParseResult? {
        let regex = position == .prefix ? relativePrefixRegex : relativeSuffixRegex
        guard let match = firstMatch(regex, in: normalized) else {
            return nil
        }

        let matchRange: NSRange
        let minutesGroup: NSRange
        let halfHourGroup: NSRange
        let hoursGroup: NSRange

        switch position {
        case .prefix:
            matchRange = match.range(at: 0)
            minutesGroup = match.range(at: 1)
            halfHourGroup = match.range(at: 2)
            hoursGroup = match.range(at: 3)
        case .suffix:
            matchRange = match.range(at: 1)
            minutesGroup = match.range(at: 2)
            halfHourGroup = match.range(at: 3)
            hoursGroup = match.range(at: 4)
        }

        var intervalSeconds: TimeInterval?
        if let minText = substring(in: normalized, range: minutesGroup), let mins = Int(minText), mins > 0, mins <= 1440 {
            intervalSeconds = TimeInterval(mins * 60)
        } else if substring(in: normalized, range: halfHourGroup) != nil {
            intervalSeconds = 30 * 60
        } else if let hourText = substring(in: normalized, range: hoursGroup), let hours = parseHourQuantity(hourText), hours > 0, hours <= 72 {
            intervalSeconds = hours * 3600
        }

        guard let intervalSeconds else { return nil }
        let target = TodoSorter.normalizedCalendarReminderDate(now.addingTimeInterval(intervalSeconds), calendar: calendar)
        return buildResult(trimmed: trimmed, nsRange: matchRange, date: target, calendar: calendar)
    }

    private static func matchDayAndOptionalClock(
        trimmed: String,
        normalized: String,
        position: MatchPosition,
        now: Date,
        calendar: Calendar
    ) -> SmartDateParseResult? {
        let regex = position == .prefix ? dayClockPrefixRegex : dayClockSuffixRegex
        guard let match = firstMatch(regex, in: normalized) else {
            return nil
        }

        let offset = position == .suffix ? 1 : 0
        let matchRange = match.range(at: position == .suffix ? 1 : 0)
        guard let dayKeyword = substring(in: normalized, range: match.range(at: 1 + offset)) else {
            return nil
        }

        let clock = extractClock(
            in: normalized,
            match: match,
            periodGroup: 2 + offset,
            colonHourGroup: 3 + offset,
            colonMinGroup: 4 + offset,
            halfHourGroup: 5 + offset,
            hanHourGroup: 6 + offset,
            hanMinGroup: 7 + offset,
            plainHourGroup: 8 + offset
        )

        // Require explicit clock time for "今天" / "今日" so phrases like "今天总结" are ignored.
        if (dayKeyword == "今天" || dayKeyword == "今日") && clock.matchedAny && !clock.valid {
            return nil
        }
        if (dayKeyword == "今天" || dayKeyword == "今日") && !clock.matchedAny {
            return nil
        }
        if clock.matchedAny && !clock.valid {
            return nil
        }

        guard let dayComponents = resolveDay(dayKeyword, clock: clock.components, now: now, calendar: calendar) else {
            return nil
        }

        return buildResult(trimmed: trimmed, nsRange: matchRange, date: dayComponents, calendar: calendar)
    }

    private static func matchStandaloneClock(
        trimmed: String,
        normalized: String,
        position: MatchPosition,
        now: Date,
        calendar: Calendar
    ) -> SmartDateParseResult? {
        let regex = position == .prefix ? standaloneClockPrefixRegex : standaloneClockSuffixRegex
        guard let match = firstMatch(regex, in: normalized) else {
            return nil
        }

        let offset = position == .suffix ? 1 : 0
        let matchRange = match.range(at: position == .suffix ? 1 : 0)

        let clock = extractClock(
            in: normalized,
            match: match,
            periodGroup: 1 + offset,
            colonHourGroup: 2 + offset,
            colonMinGroup: 3 + offset,
            halfHourGroup: 4 + offset,
            hanHourGroup: 5 + offset,
            hanMinGroup: 6 + offset,
            plainHourGroup: 7 + offset
        )

        guard clock.valid, let comps = clock.components else {
            return nil
        }

        var candidate = TodoSorter.applyingTime(hour: comps.hour, minute: comps.minute, to: now, calendar: calendar)
        if candidate <= now, let nextDay = calendar.date(byAdding: .day, value: 1, to: candidate) {
            candidate = nextDay
        }

        return buildResult(trimmed: trimmed, nsRange: matchRange, date: candidate, calendar: calendar)
    }

    // MARK: - Resolution Helpers

    private static func extractClock(
        in text: String,
        match: NSTextCheckingResult,
        periodGroup: Int,
        colonHourGroup: Int,
        colonMinGroup: Int,
        halfHourGroup: Int,
        hanHourGroup: Int,
        hanMinGroup: Int,
        plainHourGroup: Int
    ) -> (matchedAny: Bool, valid: Bool, components: ClockComponents?) {
        let period = substring(in: text, range: match.range(at: periodGroup))

        var rawHour: Int?
        var rawMinute: Int?
        var matchedAny = false

        if let hStr = substring(in: text, range: match.range(at: colonHourGroup)),
           let mStr = substring(in: text, range: match.range(at: colonMinGroup)) {
            matchedAny = true
            rawHour = Int(hStr)
            rawMinute = Int(mStr)
        } else if let hStr = substring(in: text, range: match.range(at: halfHourGroup)) {
            matchedAny = true
            rawHour = Int(hStr)
            rawMinute = 30
        } else if let hStr = substring(in: text, range: match.range(at: hanHourGroup)),
                  let mStr = substring(in: text, range: match.range(at: hanMinGroup)) {
            matchedAny = true
            rawHour = Int(hStr)
            rawMinute = Int(mStr)
        } else if let hStr = substring(in: text, range: match.range(at: plainHourGroup)) {
            matchedAny = true
            rawHour = Int(hStr)
            rawMinute = 0
        }

        guard matchedAny else {
            return (false, false, nil)
        }

        guard var hour = rawHour, let minute = rawMinute, (0...23).contains(hour), (0...59).contains(minute) else {
            return (true, false, nil)
        }

        if let period {
            switch period {
            case "下午", "晚上", "傍晚":
                if (1...11).contains(hour) {
                    hour += 12
                }
            case "中午":
                if (1...5).contains(hour) {
                    hour += 12
                }
            case "早上", "上午":
                if hour == 12 {
                    hour = 0
                }
            default:
                break
            }
        }

        guard (0...23).contains(hour) else {
            return (true, false, nil)
        }
        return (true, true, ClockComponents(period: period, hour: hour, minute: minute))
    }

    private static func resolveDay(
        _ keyword: String,
        clock: ClockComponents?,
        now: Date,
        calendar: Calendar
    ) -> Date? {
        let todayStart = calendar.startOfDay(for: now)
        var dayOffset: Int?
        var defaultHour = 9

        switch keyword {
        case "今天", "今日":
            dayOffset = 0
        case "今晚", "今天晚上":
            dayOffset = 0
            defaultHour = 21
        case "明天", "明日", "明早", "明天早上":
            dayOffset = 1
            defaultHour = 9
        case "明晚", "明天晚上":
            dayOffset = 1
            defaultHour = 21
        case "后天":
            dayOffset = 2
            defaultHour = 9
        case "大后天":
            dayOffset = 3
            defaultHour = 9
        default:
            if keyword.hasPrefix("下周") || keyword.hasPrefix("下星期") {
                if let lastChar = keyword.last, let targetWeekday = parseWeekday(lastChar) {
                    let currentWeekday = calendar.component(.weekday, from: todayStart)
                    let currentMonIdx = (currentWeekday + 5) % 7
                    let targetMonIdx = (targetWeekday + 5) % 7
                    dayOffset = (7 - currentMonIdx) + targetMonIdx
                }
            } else if let lastChar = keyword.last, let targetWeekday = parseWeekday(lastChar) {
                let currentWeekday = calendar.component(.weekday, from: todayStart)
                dayOffset = (targetWeekday - currentWeekday + 7) % 7
            }
        }

        guard let offset = dayOffset,
              let targetDay = calendar.date(byAdding: .day, value: offset, to: todayStart) else {
            return nil
        }

        let isEveningKeyword = (keyword == "今晚" || keyword == "今天晚上" || keyword == "明晚" || keyword == "明天晚上")
        let isMorningKeyword = (keyword == "明早" || keyword == "明天早上")

        var finalHour = clock?.hour ?? defaultHour
        if let clock, clock.period == nil {
            if isEveningKeyword && (1...11).contains(finalHour) {
                finalHour += 12
            } else if isMorningKeyword && finalHour == 12 {
                finalHour = 0
            }
        }
        let finalMinute = clock?.minute ?? 0
        var candidate = TodoSorter.applyingTime(hour: finalHour, minute: finalMinute, to: targetDay, calendar: calendar)

        // If matching a same-week weekday without "下周" and today's slot has already passed, roll to next week.
        let isRelativeWeekday = (keyword.contains("周") || keyword.contains("星期")) && !keyword.hasPrefix("下")
        if isRelativeWeekday && offset == 0 && candidate <= now,
           let rolled = calendar.date(byAdding: .day, value: 7, to: candidate) {
            candidate = rolled
        }

        return candidate
    }

    private static func buildResult(
        trimmed: String,
        nsRange: NSRange,
        date: Date,
        calendar: Calendar
    ) -> SmartDateParseResult? {
        guard let swiftRange = Range(nsRange, in: trimmed) else { return nil }
        let matchedPhrase = String(trimmed[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)

        var remainder = trimmed
        remainder.removeSubrange(swiftRange)

        let trimChars = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,、-"))
        let cleanedTitle = remainder.trimmingCharacters(in: trimChars)
        guard !cleanedTitle.isEmpty else { return nil }

        let normalizedDate = TodoSorter.normalizedCalendarReminderDate(date, calendar: calendar)
        return SmartDateParseResult(
            cleanedTitle: cleanedTitle,
            reminderDate: normalizedDate,
            matchedPhrase: matchedPhrase
        )
    }

    private static func normalizeWidth(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0xFF10...0xFF19:
                if let ascii = UnicodeScalar(scalar.value - 0xFF10 + 0x30) {
                    result.unicodeScalars.append(ascii)
                }
            case 0xFF1A:
                result.append(":")
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range)
    }

    private static func substring(in text: String, range: NSRange) -> String? {
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    private static func parseHourQuantity(_ text: String) -> Double? {
        switch text {
        case "半": return 0.5
        case "一": return 1.0
        case "两", "二": return 2.0
        case "三": return 3.0
        default: return Double(text)
        }
    }

    private static func parseWeekday(_ ch: Character) -> Int? {
        switch ch {
        case "日", "天": return 1
        case "一": return 2
        case "二": return 3
        case "三": return 4
        case "四": return 5
        case "五": return 6
        case "六": return 7
        default: return nil
        }
    }
}
