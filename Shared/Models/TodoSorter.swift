import Foundation

/// Quick reminder preset returned for UI pickers.
struct ReminderPreset: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let date: Date
}

/// Pure, deterministic sorting, badge counting, and date formatting helpers.
enum TodoSorter {
    /// End of the calendar day (`23:59:59`) containing `now`.
    static func endOfDay(for now: Date, calendar: Calendar = .current) -> Date {
        let startOfToday = calendar.startOfDay(for: now)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return now
        }
        return nextDay.addingTimeInterval(-1)
    }

    /// Classifies an item's reminder status relative to `now` using a precomputed `todayEnd` (`O(1)`, no Calendar lookup).
    static func visualState(
        for item: TodoItem,
        now: Date,
        todayEnd: Date
    ) -> ReminderVisualState {
        guard let reminderDate = item.reminderDate else {
            return .none
        }
        if item.isCompleted {
            return .completedWithDate
        }
        if reminderDate <= now {
            return .overdue
        }
        if reminderDate <= todayEnd {
            return .dueToday
        }
        return .upcoming
    }

    /// Classifies an item's reminder status relative to `now`.
    static func visualState(
        for item: TodoItem,
        now: Date,
        calendar: Calendar = .current
    ) -> ReminderVisualState {
        visualState(for: item, now: now, todayEnd: endOfDay(for: now, calendar: calendar))
    }

    /// Sorts todos into four tiers:
    /// 1. Uncompleted + reminder <= endOfToday (overdue & today), ascending by reminderDate
    /// 2. Uncompleted + reminder > endOfToday (future), ascending by reminderDate
    /// 3. Uncompleted + no reminder, descending by createdAt
    /// 4. Completed, descending by completedAt ?? createdAt
    static func sort(
        _ items: [TodoItem],
        now: Date,
        calendar: Calendar = .current
    ) -> [TodoItem] {
        let todayEnd = endOfDay(for: now, calendar: calendar)

        func tier(for item: TodoItem) -> Int {
            if item.isCompleted {
                return 3
            }
            guard let reminderDate = item.reminderDate else {
                return 2
            }
            return reminderDate <= todayEnd ? 0 : 1
        }

        return items.sorted { lhs, rhs in
            let lhsTier = tier(for: lhs)
            let rhsTier = tier(for: rhs)
            if lhsTier != rhsTier {
                return lhsTier < rhsTier
            }

            switch lhsTier {
            case 0, 1:
                let lDate = lhs.reminderDate ?? .distantFuture
                let rDate = rhs.reminderDate ?? .distantFuture
                if lDate != rDate {
                    return lDate < rDate
                }
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt > rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString

            case 2:
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt > rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString

            default:
                let lDone = lhs.completedAt ?? lhs.createdAt
                let rDone = rhs.completedAt ?? rhs.createdAt
                if lDone != rDone {
                    return lDone > rDone
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    /// Computes Dock and Menu Bar badge count; undated and completed items never count.
    static func badgeCount(
        for items: [TodoItem],
        mode: BadgeCountMode,
        now: Date,
        calendar: Calendar = .current
    ) -> Int {
        let todayEnd = endOfDay(for: now, calendar: calendar)
        return items.reduce(into: 0) { count, item in
            guard !item.isCompleted, let reminderDate = item.reminderDate else {
                return
            }
            switch mode {
            case .todayAndOverdue:
                if reminderDate <= todayEnd {
                    count += 1
                }
            case .allDated:
                count += 1
            }
        }
    }

    /// Computes a snoozed reminder timestamp guaranteed to be in the future relative to `now`.
    static func snoozedDate(from reminderDate: Date?, minutes: Int, now: Date) -> Date {
        let base = max(now, reminderDate ?? now)
        return base.addingTimeInterval(TimeInterval(minutes * 60))
    }

    /// Generates 4 smart future-guaranteed quick reminder presets relative to `now`.
    static func presetDates(now: Date, calendar: Calendar = .current) -> [ReminderPreset] {
        let oneHourRaw = now.addingTimeInterval(3600)
        let oneHourComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: oneHourRaw)
        let oneHour = calendar.date(from: oneHourComps) ?? oneHourRaw

        let todayStart = calendar.startOfDay(for: now)
        let today18 = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: todayStart) ?? oneHour
        let today21 = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: todayStart) ?? oneHour
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86400)
        let tomorrow09 = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrowStart) ?? oneHour
        let tomorrow18 = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrowStart)
            ?? tomorrow09.addingTimeInterval(9 * 3600)

        let secondPreset: ReminderPreset
        let thirdPreset: ReminderPreset
        if today18 > now {
            secondPreset = ReminderPreset(id: "evening", label: "今天 18:00", date: today18)
            thirdPreset = ReminderPreset(id: "tomorrow", label: "明天 09:00", date: tomorrow09)
        } else if today21 > now {
            secondPreset = ReminderPreset(id: "evening", label: "今晚 21:00", date: today21)
            thirdPreset = ReminderPreset(id: "tomorrow", label: "明天 09:00", date: tomorrow09)
        } else {
            secondPreset = ReminderPreset(id: "tomorrow", label: "明天 09:00", date: tomorrow09)
            thirdPreset = ReminderPreset(id: "tomorrowEvening", label: "明天 18:00", date: tomorrow18)
        }

        // Weekend calculation: upcoming Saturday 10:00, or Sunday 10:00 if Saturday 10:00 already passed,
        // or next Saturday 10:00 if Sunday 10:00 already passed.
        let weekday = calendar.component(.weekday, from: now) // 1 = Sun, 7 = Sat
        let weekendDate: Date
        if weekday == 7 {
            let sat10 = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: todayStart) ?? oneHour
            if sat10 > now {
                weekendDate = sat10
            } else {
                let sun = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
                weekendDate = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: sun) ?? oneHour
            }
        } else if weekday == 1 {
            let sun10 = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: todayStart) ?? oneHour
            if sun10 > now {
                weekendDate = sun10
            } else {
                let nextSat = calendar.date(byAdding: .day, value: 6, to: todayStart) ?? todayStart
                weekendDate = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: nextSat) ?? oneHour
            }
        } else {
            let daysUntilSat = 7 - weekday
            let sat = calendar.date(byAdding: .day, value: daysUntilSat, to: todayStart) ?? todayStart
            weekendDate = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: sat) ?? oneHour
        }

        return [
            ReminderPreset(id: "1h", label: "1 小时后", date: oneHour),
            secondPreset,
            thirdPreset,
            ReminderPreset(id: "weekend", label: "本周末 10:00", date: weekendDate),
        ]
    }

    /// Strips seconds and nanoseconds so calendar-picked reminders fire cleanly at `:00`.
    static func normalizedCalendarReminderDate(_ date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: components) ?? date
    }

    /// Keep the editable 24-hour time field independent of the display language.
    private static func englishTime(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let clock = String(format: "%d:%02d", hour % 12 == 0 ? 12 : hour % 12, minute)
        return clock + (hour < 12 ? " AM" : " PM")
    }

    private static func englishDate(_ date: Date, calendar: Calendar, includeYear: Bool = false) -> String {
        var style = Date.FormatStyle(locale: AppLanguage.english.locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        if includeYear { style = style.year() }
        return date.formatted(style)
    }

    static func formatReminderDate(
        _ date: Date,
        now: Date,
        calendar: Calendar = .current,
        language: AppLanguage = .simplifiedChinese
    ) -> String {
        let english = language.resolved() == .english
        let timeStr = english ? englishTime(date, calendar: calendar) : formatTime(date, calendar: calendar)

        if calendar.isDate(date, inSameDayAs: now) {
            return english ? "Today \(timeStr)" : "今天 \(timeStr)"
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return english ? "Tomorrow \(timeStr)" : "明天 \(timeStr)"
        }

        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return english ? "Yesterday \(timeStr)" : "昨天 \(timeStr)"
        }

        let dateYear = calendar.component(.year, from: date)
        let nowYear = calendar.component(.year, from: now)
        if english {
            return englishDate(date, calendar: calendar, includeYear: dateYear != nowYear) + ", " + timeStr
        }
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)

        if dateYear == nowYear {
            return "\(month)月\(day)日 \(timeStr)"
        }
        return "\(dateYear)/\(month)/\(day) \(timeStr)"
    }

    /// Formats sync time (`HH:mm:ss`) without allocating a DateFormatter.
    static func formatSyncTime(_ date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        return String(format: "%02d:%02d:%02d", hour, minute, second)
    }

    /// Formats header date (`M月d日 周X`) without allocating a DateFormatter.
    static func formatHeaderDate(_ date: Date, calendar: Calendar = .current, language: AppLanguage = .simplifiedChinese) -> String {
        if language.resolved() == .english {
            return date.formatted(Date.FormatStyle(locale: language.locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).month(.abbreviated).day())
        }
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let weekday = calendar.component(.weekday, from: date) // 1 = Sun ... 7 = Sat
        let weekdayLabels = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekdayLabel = (1...7).contains(weekday) ? weekdayLabels[weekday - 1] : ""
        return "\(month)月\(day)日 \(weekdayLabel)"
    }

    /// Applies `hour` and `minute` to `date` without shifting the calendar day.
    static func applyingTime(
        hour: Int,
        minute: Int,
        to date: Date,
        calendar: Calendar = .current
    ) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = hour
        components.minute = minute
        components.second = 0
        components.nanosecond = 0
        return calendar.date(from: components) ?? date
    }

    /// Parses 24-hour user time input (e.g. "14:30", "14：30", "14.30", "14 30", "1430", or commit-mode "9"/"930").
    static func parseTimeInput(
        _ raw: String,
        allowPartialMinutes: Bool = false,
        allowHourOnly: Bool = false
    ) -> (hour: Int, minute: Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var normalized = ""
        normalized.reserveCapacity(trimmed.count)
        var inWhitespaceRun = false

        for scalar in trimmed.unicodeScalars {
            if CharacterSet.whitespaces.contains(scalar) {
                if !inWhitespaceRun {
                    normalized.append(":")
                    inWhitespaceRun = true
                }
                continue
            }
            inWhitespaceRun = false

            switch scalar.value {
            case 0xFF10...0xFF19:
                if let asciiDigit = UnicodeScalar(scalar.value - 0xFF10 + 0x30) {
                    normalized.unicodeScalars.append(asciiDigit)
                }
            case 0xFF1A, 0x002E, 0x3002: // '：', '.', '。'
                normalized.append(":")
            default:
                normalized.unicodeScalars.append(scalar)
            }
        }

        let isASCIIDigits: (Substring) -> Bool = { substring in
            !substring.isEmpty && substring.allSatisfy { $0 >= "0" && $0 <= "9" }
        }

        let hour: Int
        let minute: Int

        if normalized.contains(":") {
            let parts = normalized.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  isASCIIDigits(parts[0]),
                  isASCIIDigits(parts[1]),
                  (1...2).contains(parts[0].count) else {
                return nil
            }
            let minuteCount = parts[1].count
            let validMinuteLength = allowPartialMinutes ? (1...2).contains(minuteCount) : (minuteCount == 2)
            guard validMinuteLength,
                  let parsedHour = Int(parts[0]),
                  let parsedMinute = Int(parts[1]) else {
                return nil
            }
            hour = parsedHour
            minute = parsedMinute
        } else {
            let slice = normalized[...]
            guard isASCIIDigits(slice) else { return nil }
            switch normalized.count {
            case 4:
                let splitIndex = normalized.index(normalized.startIndex, offsetBy: 2)
                guard let h = Int(normalized[..<splitIndex]),
                      let m = Int(normalized[splitIndex...]) else {
                    return nil
                }
                hour = h
                minute = m
            case 3:
                guard allowPartialMinutes else { return nil }
                let splitIndex = normalized.index(normalized.startIndex, offsetBy: 1)
                guard let h = Int(normalized[..<splitIndex]),
                      let m = Int(normalized[splitIndex...]) else {
                    return nil
                }
                hour = h
                minute = m
            case 1, 2:
                guard allowHourOnly, let h = Int(normalized) else { return nil }
                hour = h
                minute = 0
            default:
                return nil
            }
        }

        guard (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        return (hour, minute)
    }

    /// Formats reminder date with live relative urgency for overdue & imminent reminders.
    static func formatRelativeReminder(
        _ date: Date,
        now: Date,
        calendar: Calendar = .current,
        language: AppLanguage = .simplifiedChinese
    ) -> String {
        let english = language.resolved() == .english
        let diff = date.timeIntervalSince(now)
        if diff <= 0 {
            let overdueSeconds = -diff
            if overdueSeconds < 60 {
                return english ? "Just overdue" : "刚刚逾期"
            }
            let overdueMinutes = Int(overdueSeconds / 60)
            if overdueMinutes < 60 {
                return english ? "\(overdueMinutes) min overdue" : "已逾期 \(overdueMinutes) 分钟"
            }
            let overdueHours = Int(overdueSeconds / 3600)
            if overdueHours < 24 {
                return english ? "\(overdueHours) hr overdue" : "已逾期 \(overdueHours) 小时"
            }
            return language.text("已逾期") + " · " + formatReminderDate(date, now: now, calendar: calendar, language: language)
        }

        if diff <= 3600 {
            let minutes = max(1, Int(ceil(diff / 60)))
            if english { return "In \(minutes) min · \(englishTime(date, calendar: calendar))" }
            return "\(minutes) 分钟后 · \(formatTime(date, calendar: calendar))"
        }

        return formatReminderDate(date, now: now, calendar: calendar, language: language)
    }

    /// Formats completion timestamp concisely for completed items.
    static func formatCompletedAt(
        _ date: Date,
        now: Date,
        calendar: Calendar = .current,
        language: AppLanguage = .simplifiedChinese
    ) -> String {
        let english = language.resolved() == .english
        if calendar.isDate(date, inSameDayAs: now) {
            if english { return "Done at \(englishTime(date, calendar: calendar))" }
            return "完成于 \(formatTime(date, calendar: calendar))"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            if english { return "Done yesterday at \(englishTime(date, calendar: calendar))" }
            return "完成于 昨天 \(formatTime(date, calendar: calendar))"
        }
        if english { return "Done on \(englishDate(date, calendar: calendar))" }
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return "完成于 \(month)月\(day)日"
    }

    /// Formats time (`HH:mm`) without allocating a DateFormatter.
    static func formatTime(_ date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", hour, minute)
    }
}
