import SwiftUI

struct IOSTodoEditSheet: View {
    let itemID: UUID
    @Bindable var store: TodoStore
    let settings: AppSettings

    @Environment(\.dismiss) private var dismiss
    @State private var draftTitle: String
    @State private var draftReminderDate: Date?
    @State private var draftGroupID: UUID?
    @State private var isShowingDatePicker: Bool = false
    @State private var isShowingGroupManager: Bool = false
    @FocusState private var isTitleFocused: Bool

    init(item: TodoItem, store: TodoStore, settings: AppSettings) {
        self.itemID = item.id
        self.store = store
        self.settings = settings
        _draftTitle = State(initialValue: item.title)
        _draftReminderDate = State(initialValue: item.reminderDate)
        _draftGroupID = State(initialValue: item.groupID)
    }

    private var liveItem: TodoItem? {
        store.items.first(where: { $0.id == itemID })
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
                        groupSection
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
            .sheet(isPresented: $isShowingGroupManager) {
                IOSGroupManagerSheet(store: store, settings: settings)
            }
        }
        .environment(\.locale, settings.language.locale)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: liveItem == nil) { _, disappeared in
            if disappeared {
                dismiss()
            }
        }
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

    private var groupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("所属分组")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("管理分组") {
                    isShowingGroupManager = true
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(settings.accentColor)
            }
            .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let isUngrouped = store.group(for: draftGroupID) == nil
                    Button {
                        HapticFeedback.perform(.alignment)
                        draftGroupID = nil
                    } label: {
                        Text("未分组")
                            .font(settings.font(size: 13.5, weight: isUngrouped ? .semibold : .medium, minSize: 12, maxSize: 16.5))
                            .foregroundStyle(isUngrouped ? settings.accentColor : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isUngrouped ? settings.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(isUngrouped ? settings.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    ForEach(store.groups) { group in
                        let isSelected = draftGroupID == group.id
                        Button {
                            HapticFeedback.perform(.alignment)
                            draftGroupID = group.id
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(group.color.color)
                                    .frame(width: 7.5, height: 7.5)
                                Text(group.name)
                                    .font(settings.font(size: 13.5, weight: isSelected ? .semibold : .medium, minSize: 12, maxSize: 16.5))
                                    .foregroundStyle(isSelected ? group.color.color : .primary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? group.color.color.opacity(0.16) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(isSelected ? group.color.color.opacity(0.50) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .padding(12)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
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
                        Text(TodoSorter.formatReminderDate(date, now: store.now, language: settings.language))
                            .font(settings.font(size: 15, weight: .medium))
                    } else {
                        Text("未设定提醒")
                            .font(settings.font(size: 15, weight: .regular))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(draftReminderDate == nil ? settings.language.text("设定") : settings.language.text("修改")) {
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
                        .accessibilityLabel("清除提醒时间")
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
                            draftReminderDate = preset.id == "1h"
                                ? (TodoSorter.presetDates(now: Date()).first(where: { $0.id == "1h" })?.date ?? preset.date)
                                : preset.date
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(settings.accentColor)
                                Text(LocalizedStringKey(preset.label))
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
        let isCompleted = liveItem?.isCompleted ?? false
        let hasReminder = (draftReminderDate ?? liveItem?.reminderDate) != nil

        return GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        HapticFeedback.perform(.generic)
                        persistDraftChangesIfValid()
                        store.toggleCompletion(id: itemID)
                        dismiss()
                    } label: {
                        Label(
                            isCompleted ? settings.language.text("标记未完成") : settings.language.text("标记已完成"),
                            systemImage: isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle.fill"
                        )
                        .font(settings.font(size: 14, weight: .semibold, minSize: 13, maxSize: 17))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)

                    if !isCompleted && hasReminder {
                        Button {
                            HapticFeedback.perform(.alignment)
                            persistDraftChangesIfValid()
                            store.snooze(id: itemID, minutes: 10)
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
                    store.deleteTodo(id: itemID)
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

    private func persistDraftChangesIfValid() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.updateTodo(
            id: itemID,
            title: trimmed,
            reminderDate: draftReminderDate,
            groupID: draftGroupID
        )
    }

    private func saveChanges() {
        guard canSave else { return }
        persistDraftChangesIfValid()
        HapticFeedback.perform(.alignment)
        dismiss()
    }
}
