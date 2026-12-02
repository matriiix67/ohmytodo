import SwiftUI

/// Native iOS sheet for editing a todo's title, reminder schedule, completion status, or deletion.
struct IOSTodoEditSheet: View {
    let item: TodoItem
    @Bindable var store: TodoStore
    let settings: AppSettings

    @Environment(\.dismiss) private var dismiss
    @State private var draftTitle: String
    @State private var draftReminderDate: Date?
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isTitleFocused: Bool

    init(item: TodoItem, store: TodoStore, settings: AppSettings) {
        self.item = item
        self.store = store
        self.settings = settings
        _draftTitle = State(initialValue: item.title)
        _draftReminderDate = State(initialValue: item.reminderDate)
    }

    private var canSave: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickPresets: [ReminderPreset] {
        TodoSorter.presetDates(now: store.now)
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
                        titleSection
                        reminderSection
                        quickActionsSection
                    }
                    .padding(16)
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
            }
            .navigationTitle("编辑待办")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveChanges()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $isShowingDatePicker) {
                IOSDatePickerSheet(
                    currentDate: draftReminderDate,
                    now: store.now,
                    settings: settings
                ) { newDate in
                    draftReminderDate = newDate
                }
            }
        }
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("待办内容")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            TextField("待办标题", text: $draftTitle, axis: .vertical)
                .lineLimit(1...4)
                .font(settings.font(size: 16.5, weight: .medium))
                .focused($isTitleFocused)
                .padding(14)
                .glassCardSurface(
                    isHovering: false,
                    isSelected: isTitleFocused,
                    isOverdue: false,
                    isCompleted: false,
                    accentColor: settings.accentColor
                )
        }
    }

    private var reminderSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("提醒时间")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: draftReminderDate == nil ? "bell.slash" : "bell.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(draftReminderDate == nil ? .secondary : settings.accentColor)

                    if let date = draftReminderDate {
                        Text(TodoSorter.formatReminderDate(date, now: store.now))
                            .font(settings.font(size: 15, weight: .medium))
                    } else {
                        Text("未设定提醒")
                            .font(settings.font(size: 15, weight: .regular))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(draftReminderDate == nil ? "设定" : "修改") {
                        isShowingDatePicker = true
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                    if draftReminderDate != nil {
                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                draftReminderDate = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(quickPresets) { preset in
                        Button {
                            HapticFeedback.perform(.alignment)
                            draftReminderDate = preset.date
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(settings.accentColor)
                                Text(preset.label)
                                    .font(settings.font(size: 13, weight: .medium, minSize: 12, maxSize: 16))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    private var quickActionsSection: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        HapticFeedback.perform(.generic)
                        store.toggleCompletion(id: item.id)
                        dismiss()
                    } label: {
                        Label(
                            item.isCompleted ? "标记未完成" : "标记已完成",
                            systemImage: item.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle.fill"
                        )
                        .font(settings.font(size: 14, weight: .semibold, minSize: 13, maxSize: 17))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)

                    if !item.isCompleted && item.reminderDate != nil {
                        Button {
                            HapticFeedback.perform(.alignment)
                            store.snooze(id: item.id, minutes: 10)
                            dismiss()
                        } label: {
                            Label("推迟 10 分钟", systemImage: "clock.arrow.circlepath")
                                .font(settings.font(size: 14, weight: .semibold, minSize: 13, maxSize: 17))
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                    }
                }

                Button(role: .destructive) {
                    HapticFeedback.perform(.generic)
                    store.deleteTodo(id: item.id)
                    dismiss()
                } label: {
                    Label("删除待办", systemImage: "trash")
                        .font(settings.font(size: 14.5, weight: .semibold, minSize: 13, maxSize: 17))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func saveChanges() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed != item.title {
            store.renameTodo(id: item.id, newTitle: trimmed)
        }
        if draftReminderDate != item.reminderDate {
            store.updateReminder(id: item.id, date: draftReminderDate)
        }
        HapticFeedback.perform(.alignment)
        dismiss()
    }
}
