import SwiftUI

/// Frosted Liquid Glass todo card row with tactile checkbox, dynamic typography, and floating hover actions.
struct TodoRowView: View {
    let item: TodoItem
    @Bindable var store: TodoStore
    let settings: AppSettings

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var isHoveringDelete: Bool = false
    @State private var isEditingTitle: Bool = false
    @State private var editedTitle: String = ""
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isEditFieldFocused: Bool

    private var visualState: ReminderVisualState {
        TodoSorter.visualState(for: item, now: store.now)
    }

    private var isSelected: Bool {
        store.selectedTodoID == item.id
    }

    private var checkboxIconSize: CGFloat {
        min(max(22 * settings.fontScale, 18), 28)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    store.toggleCompletion(id: item.id)
                }
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: checkboxIconSize, weight: .medium))
                    .foregroundStyle(checkboxColor)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: max(26, checkboxIconSize + 4), height: max(26, checkboxIconSize + 4))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.isCompleted ? "标记为未完成" : "标记为已完成")

            VStack(alignment: .leading, spacing: 5) {
                if isEditingTitle {
                    TextField("待办标题", text: $editedTitle)
                        .textFieldStyle(.plain)
                        .font(settings.font(size: 16, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(settings.accentColor.opacity(0.85), lineWidth: 1.2)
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
                        .font(settings.font(size: 16, weight: .medium))
                        .strikethrough(item.isCompleted, color: titleInkColor)
                        .foregroundStyle(titleInkColor)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            beginEdit()
                        }
                }

                if let reminderDate = item.reminderDate {
                    Button {
                        isShowingDatePicker.toggle()
                    } label: {
                        reminderPill(for: reminderDate)
                    }
                    .buttonStyle(.plain)
                    .help("点击修改或清除提醒时间")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isHovering || isShowingDatePicker {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 4) {
                        if visualState == .overdue && !item.isCompleted {
                            Button {
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                    store.snooze(id: item.id, minutes: 10)
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text("+10m")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.plain)
                            .help("推迟 10 分钟提醒")
                        }

                        Button {
                            isShowingDatePicker.toggle()
                        } label: {
                            Image(systemName: item.reminderDate == nil ? "calendar.badge.plus" : "calendar")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(item.reminderDate == nil ? Color.secondary : settings.accentColor)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("设定/修改提醒时间")

                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                store.deleteTodo(id: item.id)
                            }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(isHoveringDelete ? Color.red : Color.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isHoveringDelete = hovering
                        }
                        .help("删除待办 (⌘⌫)")
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCardSurface(
            isHovering: isHovering,
            isSelected: isSelected,
            isOverdue: visualState == .overdue,
            isCompleted: item.isCompleted,
            accentColor: settings.accentColor
        )
        .animation(.easeOut(duration: 0.16), value: isHovering)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering in
            isHovering = hovering
            if !hovering {
                isHoveringDelete = false
            }
        }
        .onTapGesture {
            if !isEditingTitle {
                store.selectedTodoID = item.id
            }
        }
        .popover(isPresented: $isShowingDatePicker, arrowEdge: .trailing) {
            DatePickerPopover(
                currentDate: item.reminderDate,
                now: store.now,
                settings: settings
            ) { newDate in
                store.updateReminder(id: item.id, date: newDate)
            }
        }
        .contextMenu {
            Button(item.isCompleted ? "标记为未完成" : "标记为已完成") {
                store.toggleCompletion(id: item.id)
            }
            Button("编辑标题") {
                beginEdit()
            }
            Button("设定/修改提醒时间") {
                isShowingDatePicker = true
            }
            if !item.isCompleted && item.reminderDate != nil {
                Button("推迟 10 分钟") {
                    store.snooze(id: item.id, minutes: 10)
                }
            }
            if item.reminderDate != nil {
                Button("清除提醒时间") {
                    store.updateReminder(id: item.id, date: nil)
                }
            }
            Divider()
            Button("删除", role: .destructive) {
                store.deleteTodo(id: item.id)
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
            return settings.accentColor
        }
        if visualState == .overdue {
            return .red.opacity(0.88)
        }
        return colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.36)
    }

    @ViewBuilder
    private func reminderPill(for date: Date) -> some View {
        let formatted = TodoSorter.formatReminderDate(date, now: store.now)
        let labelText: String = switch visualState {
        case .overdue:
            "已逾期 · \(formatted)"
        default:
            formatted
        }

        let foreground: Color = switch visualState {
        case .overdue:
            .red
        case .dueToday:
            .orange
        case .upcoming:
            settings.accentColor
        case .completedWithDate, .none:
            .secondary
        }

        let background: Color = switch visualState {
        case .overdue:
            .red.opacity(0.14)
        case .dueToday:
            .orange.opacity(0.15)
        case .upcoming:
            settings.accentColor.opacity(0.13)
        case .completedWithDate, .none:
            Color(nsColor: .quaternaryLabelColor).opacity(0.25)
        }

        HStack(spacing: 5) {
            Image(systemName: visualState == .overdue ? "exclamationmark.circle.fill" : "bell.fill")
                .font(.system(size: 10.5, weight: .semibold))
            Text(labelText)
                .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15))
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
        store.renameTodo(id: item.id, newTitle: editedTitle)
        isEditingTitle = false
    }

    private func cancelEdit() {
        isEditingTitle = false
    }
}
