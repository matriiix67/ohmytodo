import SwiftUI

/// Native iOS sheet for picking a quick preset or exact calendar date & time reminder.
struct IOSDatePickerSheet: View {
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
        NavigationStack {
            ZStack {
                AmbientGlassBackdrop(
                    accentTheme: settings.accentTheme,
                    style: settings.glassStyle,
                    showBaseCanvas: false
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        presetGrid

                        VStack(spacing: 12) {
                            DatePicker(
                                "日期",
                                selection: $tempDate,
                                displayedComponents: [.date]
                            )
                            .datePickerStyle(.graphical)
                            .labelsHidden()

                            Divider()

                            HStack {
                                Label("提醒时间", systemImage: "clock.fill")
                                    .font(settings.font(size: 15, weight: .medium, minSize: 13.5, maxSize: 18))
                                    .foregroundStyle(.primary)

                                Spacer()

                                DatePicker(
                                    "",
                                    selection: $tempDate,
                                    displayedComponents: [.hourAndMinute]
                                )
                                .labelsHidden()
                            }
                            .padding(.horizontal, 4)
                        }
                        .padding(14)
                        .glassCardSurface(
                            isHovering: false,
                            isSelected: false,
                            isOverdue: false,
                            isCompleted: false,
                            accentColor: settings.accentColor
                        )

                        if currentDate != nil {
                            Button(role: .destructive) {
                                HapticFeedback.perform(.generic)
                                onSelect(nil)
                                dismiss()
                            } label: {
                                Label("清除提醒时间", systemImage: "bell.slash")
                                    .font(settings.font(size: 15, weight: .medium, minSize: 13.5, maxSize: 18))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .padding(16)
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
            }
            .navigationTitle("设定提醒时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        HapticFeedback.perform(.alignment)
                        onSelect(TodoSorter.normalizedCalendarReminderDate(tempDate))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var presetGrid: some View {
        GlassEffectContainer(spacing: 10) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(presets) { preset in
                    Button {
                        HapticFeedback.perform(.alignment)
                        let targetDate = preset.id == "1h"
                            ? (TodoSorter.presetDates(now: Date()).first(where: { $0.id == "1h" })?.date ?? preset.date)
                            : preset.date
                        onSelect(targetDate)
                        dismiss()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(settings.accentColor)
                            Text(preset.label)
                                .font(settings.font(size: 14, weight: .medium, minSize: 12.5, maxSize: 17))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        .regular.interactive(),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                }
            }
        }
    }
}
