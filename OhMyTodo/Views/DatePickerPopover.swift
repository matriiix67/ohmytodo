import SwiftUI

/// Reusable Liquid Glass popover for picking a quick preset or custom date/time reminder.
struct DatePickerPopover: View {
    let currentDate: Date?
    let settings: AppSettings
    let onSelect: (Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tempDate: Date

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
                            onSelect(preset.date)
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

            DatePicker(
                "",
                selection: $tempDate,
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.graphical)
            .labelsHidden()

            HStack(spacing: 8) {
                if currentDate != nil {
                    Button("清除提醒", role: .destructive) {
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
                    onSelect(TodoSorter.normalizedCalendarReminderDate(tempDate))
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
    }
}
