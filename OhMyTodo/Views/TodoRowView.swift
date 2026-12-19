import SwiftUI

struct MacTodoRowTypography: Equatable {
    let titleFont: Font
    let pillFont: Font
    let completedFont: Font
    let metaFont: Font
    let groupBadgeFont: Font
    let checkboxIconSize: CGFloat
    let checkboxFrameSize: CGFloat
}

struct TodoRowView: View, Equatable {
    let language: AppLanguage
    let item: TodoItem
    let group: TodoGroup?
    let visualState: ReminderVisualState
    let isSelected: Bool
    let isUrgentSoon: Bool
    let reminderText: String?
    let completedText: String?
    let originalReminderText: String?
    let accentColor: Color
    let typography: MacTodoRowTypography
    let availableGroups: [TodoGroup]
    let editTriggerToken: Int
    let datePickerTriggerToken: Int
    let settings: AppSettings

    let onSelect: () -> Void
    let onToggle: () -> Void
    let onRename: (String) -> Void
    let onUpdateReminder: (Date?) -> Void
    let onSnooze: () -> Void
    let onAssignGroup: (UUID?) -> Void
    let onManageGroups: (() -> Void)?
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var isHoveringDelete: Bool = false
    @State private var isEditingTitle: Bool = false
    @State private var editedTitle: String = ""
    @State private var isShowingDatePicker: Bool = false
    @State private var isShowingGroupPicker: Bool = false
    @State private var checkboxBounce: Bool = false
    @FocusState private var isEditFieldFocused: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.language == rhs.language
            && lhs.item == rhs.item
            && lhs.group == rhs.group
            && lhs.visualState == rhs.visualState
            && lhs.isSelected == rhs.isSelected
            && lhs.isUrgentSoon == rhs.isUrgentSoon
            && lhs.reminderText == rhs.reminderText
            && lhs.completedText == rhs.completedText
            && lhs.originalReminderText == rhs.originalReminderText
            && lhs.accentColor == rhs.accentColor
            && lhs.typography == rhs.typography
            && lhs.availableGroups == rhs.availableGroups
            && lhs.editTriggerToken == rhs.editTriggerToken
            && lhs.datePickerTriggerToken == rhs.datePickerTriggerToken
    }

    private var showFloatingActions: Bool {
        !isEditingTitle && (isHovering || isShowingDatePicker || isShowingGroupPicker)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                HapticFeedback.perform(.generic)
                checkboxBounce = true
                onToggle()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    checkboxBounce = false
                }
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: typography.checkboxIconSize, weight: .medium))
                    .foregroundStyle(checkboxColor)
                    .contentTransition(.symbolEffect(.replace))
                    .scaleEffect(checkboxBounce ? 1.18 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.62), value: checkboxBounce)
                    .frame(width: typography.checkboxFrameSize, height: typography.checkboxFrameSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.isCompleted ? language.text("标记为未完成 (⌘↩)") : language.text("标记为已完成 (⌘↩)"))

            VStack(alignment: .leading, spacing: 5) {
                if isEditingTitle {
                    TextField("待办标题", text: $editedTitle)
                        .textFieldStyle(.plain)
                        .font(typography.titleFont)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(accentColor.opacity(0.85), lineWidth: 1.2)
                        )
                        .focused($isEditFieldFocused)
                        .onSubmit {
                            commitEdit()
                        }
                        .onKeyPress(.escape) {
                            cancelEdit()
                            return .handled
                        }
                        .onChange(of: isEditFieldFocused) { _, focused in
                            if !focused && isEditingTitle {
                                commitEdit()
                            }
                        }
                } else {
                    Text(item.title)
                        .font(typography.titleFont)
                        .strikethrough(item.isCompleted, color: titleInkColor)
                        .foregroundStyle(titleInkColor)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            beginEdit()
                        }
                }

                if item.isCompleted {
                    completedMetadataRow
                } else if reminderText != nil || group != nil {
                    HStack(spacing: 6) {
                        if let reminderText {
                            Button {
                                isShowingDatePicker.toggle()
                            } label: {
                                reminderPill(labelText: reminderText)
                            }
                            .buttonStyle(.plain)
                            .help("点击修改或清除提醒时间 (⌘T)")
                        }

                        if let group {
                            Button {
                                isShowingGroupPicker.toggle()
                            } label: {
                                TodoGroupBadge(group: group, font: typography.groupBadgeFont)
                            }
                            .buttonStyle(.plain)
                            .help(language.text("点击修改所属分组"))
                            .popover(isPresented: $isShowingGroupPicker, arrowEdge: .bottom) {
                                TodoGroupPickerPopover(
                                    groups: availableGroups,
                                    selectedGroupID: item.groupID,
                                    settings: settings,
                                    onSelect: { newGroupID in
                                        onAssignGroup(newGroupID)
                                        isShowingGroupPicker = false
                                    },
                                    onManageGroups: onManageGroups.map { callback in
                                        {
                                            isShowingGroupPicker = false
                                            callback()
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .glassCardSurface(
            isHovering: isHovering,
            isSelected: isSelected,
            isOverdue: visualState == .overdue,
            isDueToday: visualState == .dueToday,
            isCompleted: item.isCompleted,
            accentColor: accentColor
        )
        .overlay(alignment: .trailing) {
            if showFloatingActions {
                floatingActionCapsule
                    .padding(.trailing, 10)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: isHovering)
        .animation(.spring(response: 0.24, dampingFraction: 0.85), value: showFloatingActions)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onDrag({
            TodoDragPayload.todoItemProvider(for: item.id)
        }, preview: {
            dragPreview
        })
        .onHover { hovering in
            isHovering = hovering
            if !hovering {
                isHoveringDelete = false
            }
        }
        .onTapGesture {
            if !isEditingTitle {
                onSelect()
            }
        }
        .onChange(of: editTriggerToken) { _, newToken in
            if newToken > 0 && isSelected && !isEditingTitle {
                beginEdit()
            }
        }
        .onChange(of: datePickerTriggerToken) { _, newToken in
            if newToken > 0 && isSelected && !isEditingTitle {
                isShowingDatePicker = true
            }
        }
        .popover(isPresented: $isShowingDatePicker, arrowEdge: .trailing) {
            DatePickerPopover(
                currentDate: item.reminderDate,
                now: Date(),
                settings: settings,
                onSelect: onUpdateReminder
            )
        }
        .contextMenu {
            Button(item.isCompleted ? language.text("标记为未完成") : language.text("标记为已完成")) {
                HapticFeedback.perform(.generic)
                onToggle()
            }
            Button("编辑标题") {
                beginEdit()
            }
            Button("设定/修改提醒时间") {
                isShowingDatePicker = true
            }
            if !item.isCompleted && item.reminderDate != nil {
                Button("推迟 10 分钟") {
                    HapticFeedback.perform(.alignment)
                    onSnooze()
                }
            }
            if item.reminderDate != nil {
                Button("清除提醒时间") {
                    onUpdateReminder(nil)
                }
            }
            if !availableGroups.isEmpty {
                Menu("移动到分组") {
                    Button {
                        onAssignGroup(nil)
                    } label: {
                        if availableGroups.contains(where: { $0.id == item.groupID }) == false {
                            Label("未分组", systemImage: "checkmark")
                        } else {
                            Text("未分组")
                        }
                    }
                    Divider()
                    ForEach(availableGroups) { candidate in
                        Button {
                            onAssignGroup(candidate.id)
                        } label: {
                            if item.groupID == candidate.id {
                                Label(candidate.name, systemImage: "checkmark")
                            } else {
                                Text(candidate.name)
                            }
                        }
                    }
                }
            }
            Divider()
            Button("删除", role: .destructive) {
                HapticFeedback.perform(.generic)
                onDelete()
            }
        }
    }

    private var dragPreview: some View {
        HStack(spacing: 8) {
            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(checkboxColor)

            Text(item.title)
                .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 260, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accentColor.opacity(0.38), lineWidth: 1)
        )
    }

    private var floatingActionCapsule: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 3) {
                if visualState == .overdue && !item.isCompleted {
                    Button {
                        HapticFeedback.perform(.alignment)
                        onSnooze()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                            Text("+10m")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("推迟 10 分钟提醒")
                }

                Button {
                    beginEdit()
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("编辑标题 (⌘E)")

                Button {
                    isShowingDatePicker.toggle()
                } label: {
                    Image(systemName: item.reminderDate == nil ? "calendar.badge.plus" : "calendar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(item.reminderDate == nil ? Color.secondary : accentColor)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("设定/修改提醒时间 (⌘T)")

                Button {
                    HapticFeedback.perform(.generic)
                    onDelete()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isHoveringDelete ? Color.red : Color.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHoveringDelete = hovering
                }
                .help("删除待办 (⌘⌫)")
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color(white: 0.14).opacity(0.78)
                            : Color.white.opacity(0.84)
                    )
            )
            .glassEffect(.regular.interactive(), in: .capsule)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08),
                radius: 8,
                x: 0,
                y: 2
            )
        }
    }

    @ViewBuilder
    private var completedMetadataRow: some View {
        HStack(spacing: 6) {
            if let completedText {
                Text(completedText)
                    .font(typography.completedFont)
                    .foregroundStyle(.secondary)
            }
            if let originalReminderText {
                Text(originalReminderText)
                    .font(typography.metaFont)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            if let group {
                TodoGroupBadge(group: group, font: typography.groupBadgeFont)
            }
        }
    }

    private var titleInkColor: Color {
        if item.isCompleted {
            return colorScheme == .dark ? Color.white.opacity(0.45) : Color.black.opacity(0.44)
        }
        return colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88)
    }

    private var checkboxColor: Color {
        if item.isCompleted {
            return accentColor
        }
        if visualState == .overdue {
            return .red.opacity(0.88)
        }
        if visualState == .dueToday {
            return .orange.opacity(0.82)
        }
        return colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.36)
    }

    @ViewBuilder
    private func reminderPill(labelText: String) -> some View {
        let foreground: Color = switch visualState {
        case .overdue:
            .red
        case .dueToday:
            .orange
        case .upcoming:
            accentColor
        case .completedWithDate, .none:
            .secondary
        }

        let background: Color = switch visualState {
        case .overdue:
            .red.opacity(0.14)
        case .dueToday:
            .orange.opacity(0.15)
        case .upcoming:
            accentColor.opacity(0.13)
        case .completedWithDate, .none:
            Color(nsColor: .quaternaryLabelColor).opacity(0.25)
        }

        HStack(spacing: 5) {
            if visualState == .overdue || isUrgentSoon {
                Circle()
                    .fill(visualState == .overdue ? Color.red : Color.orange)
                    .frame(width: 5.5, height: 5.5)
            } else {
                Image(systemName: "bell.fill")
                    .font(.system(size: 10, weight: .semibold))
            }

            Text(labelText)
                .font(typography.pillFont)
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(
            Capsule(style: .continuous)
                .fill(background)
        )
    }

    private func beginEdit() {
        editedTitle = item.title
        isEditingTitle = true
        isEditFieldFocused = true
    }

    private func commitEdit() {
        onRename(editedTitle)
        isEditingTitle = false
    }

    private func cancelEdit() {
        isEditingTitle = false
    }
}
