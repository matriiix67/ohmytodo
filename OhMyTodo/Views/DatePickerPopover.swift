import SwiftUI

/// Reusable Liquid Glass popover for picking a quick preset or custom date/time reminder.
struct DatePickerPopover: View {
    let currentDate: Date?
    let settings: AppSettings
    let onSelect: (Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tempDate: Date
    @State private var timeText: String
    @State private var isTimeInputInvalid: Bool = false
    @State private var hasConfirmed: Bool = false
    @FocusState private var isTimeFieldFocused: Bool

    private let presets: [ReminderPreset]

    init(
        currentDate: Date?,
        now: Date = Date(),
        settings: AppSettings,
        onSelect: @escaping (Date?) -> Void
    ) {
        self.currentDate = currentDate
        self.settings = settings
        self.onSelect = onSelect
        let defaultDate = TodoSorter.normalizedCalendarReminderDate(currentDate ?? now.addingTimeInterval(3600))
        _tempDate = State(initialValue: defaultDate)
        _timeText = State(initialValue: TodoSorter.formatTime(defaultDate))
        self.presets = TodoSorter.presetDates(now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.accentColor)
                Text("设定提醒时间")
                    .font(settings.font(size: 16, weight: .semibold, minSize: 14, maxSize: 20))
            }

            GlassEffectContainer(spacing: 8) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(presets) { preset in
                        Button {
                            guard !hasConfirmed else { return }
                            hasConfirmed = true
                            let targetDate = preset.id == "1h"
                                ? (TodoSorter.presetDates(now: Date()).first(where: { $0.id == "1h" })?.date ?? preset.date)
                                : preset.date
                            onSelect(targetDate)
                            dismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(settings.accentColor)
                                Text(preset.label)
                                    .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            .regular.interactive(),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                }
            }

            Divider()

            VStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 16) {
                    DatePicker(
                        "",
                        selection: $tempDate,
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()

                    VStack(spacing: 0) {
                        timeInputField

                        Spacer(minLength: 4)

                        DatePicker(
                            "",
                            selection: $tempDate,
                            displayedComponents: [.hourAndMinute]
                        )
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    }
                    .frame(width: 119, height: 148)
                }
                .frame(maxWidth: .infinity, alignment: .center)

                if isTimeInputInvalid {
                    Text("格式如 14:30")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            HStack(spacing: 8) {
                if currentDate != nil {
                    Button("清除提醒", role: .destructive) {
                        guard !hasConfirmed else { return }
                        hasConfirmed = true
                        onSelect(nil)
                        dismiss()
                    }
                    .buttonStyle(.borderless)
                    .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                    .foregroundStyle(.red)
                }

                Spacer()

                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)

                Button("确定") {
                    confirmSelection()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 328)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .onChange(of: timeText) { _, newValue in
            isTimeInputInvalid = false
            guard let parsed = TodoSorter.parseTimeInput(
                newValue,
                allowPartialMinutes: false,
                allowHourOnly: false
            ) else {
                return
            }
            let currentHour = Calendar.current.component(.hour, from: tempDate)
            let currentMinute = Calendar.current.component(.minute, from: tempDate)
            if currentHour != parsed.hour || currentMinute != parsed.minute {
                tempDate = TodoSorter.applyingTime(hour: parsed.hour, minute: parsed.minute, to: tempDate)
            }
        }
        .onChange(of: tempDate) { oldDate, newDate in
            let calendar = Calendar.current
            let oldHour = calendar.component(.hour, from: oldDate)
            let oldMinute = calendar.component(.minute, from: oldDate)
            let newHour = calendar.component(.hour, from: newDate)
            let newMinute = calendar.component(.minute, from: newDate)
            guard oldHour != newHour || oldMinute != newMinute else {
                return
            }
            if let parsed = TodoSorter.parseTimeInput(
                timeText,
                allowPartialMinutes: true,
                allowHourOnly: true
            ), parsed.hour == newHour && parsed.minute == newMinute {
                return
            }
            timeText = TodoSorter.formatTime(newDate, calendar: calendar)
            isTimeInputInvalid = false
        }
        .onChange(of: isTimeFieldFocused) { _, newFocused in
            guard !newFocused else { return }
            commitTimeTextOnBlur()
        }
    }

    @ViewBuilder
    private var timeInputField: some View {
        HStack(spacing: 5) {
            Image(systemName: "clock")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isTimeInputInvalid ? .red : settings.accentColor)

            TextField("HH:mm", text: $timeText)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .multilineTextAlignment(.center)
                .focused($isTimeFieldFocused)
                .onSubmit {
                    confirmSelection()
                }
        }
        .padding(.horizontal, 8)
        .frame(width: 119, height: 24)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isTimeInputInvalid
                        ? Color.red.opacity(0.85)
                        : (isTimeFieldFocused ? settings.accentColor.opacity(0.85) : Color.primary.opacity(0.14)),
                    lineWidth: isTimeFieldFocused || isTimeInputInvalid ? 1.25 : 0.75
                )
        )
        .help("输入 24 小时制时间，例如 14:30 或 1430")
    }

    private func commitTimeTextOnBlur() {
        let trimmed = timeText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            timeText = TodoSorter.formatTime(tempDate)
            isTimeInputInvalid = false
            return
        }
        if let parsed = TodoSorter.parseTimeInput(trimmed, allowPartialMinutes: true, allowHourOnly: true) {
            tempDate = TodoSorter.applyingTime(hour: parsed.hour, minute: parsed.minute, to: tempDate)
            timeText = String(format: "%02d:%02d", parsed.hour, parsed.minute)
            isTimeInputInvalid = false
        } else {
            isTimeInputInvalid = true
        }
    }

    private func confirmSelection() {
        guard !hasConfirmed else { return }

        let trimmed = timeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDate: Date
        if trimmed.isEmpty {
            finalDate = tempDate
        } else if let parsed = TodoSorter.parseTimeInput(trimmed, allowPartialMinutes: true, allowHourOnly: true) {
            finalDate = TodoSorter.applyingTime(hour: parsed.hour, minute: parsed.minute, to: tempDate)
        } else {
            isTimeInputInvalid = true
            isTimeFieldFocused = true
            return
        }

        hasConfirmed = true
        onSelect(TodoSorter.normalizedCalendarReminderDate(finalDate))
        dismiss()
    }
}
