import SwiftUI

/// Touch-first frosted Liquid Glass todo row for iOS with haptic checkbox, reminder pill, and overdue snooze.
struct IOSTodoRowView: View {
    let item: TodoItem
    let isSelected: Bool
    @Bindable var store: TodoStore
    let settings: AppSettings
    let onEdit: () -> Void
    let onPickDate: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var checkboxBounce: Bool = false

    private var visualState: ReminderVisualState {
        TodoSorter.visualState(for: item, now: store.now)
    }

    private var checkboxIconSize: CGFloat {
        min(max(24 * settings.fontScale, 20), 30)
    }

    private var isUrgentSoon: Bool {
        guard !item.isCompleted, let reminderDate = item.reminderDate else { return false }
        let diff = reminderDate.timeIntervalSince(store.now)
        return diff > 0 && diff <= 3600
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                HapticFeedback.perform(.generic)
                checkboxBounce = true
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    store.toggleCompletion(id: item.id)
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    checkboxBounce = false
                }
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: checkboxIconSize, weight: .medium))
                    .foregroundStyle(checkboxColor)
                    .contentTransition(.symbolEffect(.replace))
                    .scaleEffect(checkboxBounce ? 1.18 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.62), value: checkboxBounce)
                    .frame(width: max(32, checkboxIconSize + 8), height: max(32, checkboxIconSize + 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(settings.font(size: 16, weight: .medium))
                    .strikethrough(item.isCompleted, color: titleInkColor)
                    .foregroundStyle(titleInkColor)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if item.isCompleted {
                    completedMetadataRow
                } else if let reminderDate = item.reminderDate {
                    Button {
                        onPickDate()
                    } label: {
                        reminderPill(for: reminderDate)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                store.selectedTodoID = item.id
                onEdit()
            }

            if visualState == .overdue && !item.isCompleted {
                Button {
                    HapticFeedback.perform(.alignment)
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                        store.snooze(id: item.id, minutes: 10)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        Text("+10m")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.orange.opacity(colorScheme == .dark ? 0.18 : 0.12))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .glassCardSurface(
            isHovering: false,
            isSelected: isSelected,
            isOverdue: visualState == .overdue,
            isDueToday: visualState == .dueToday,
            isCompleted: item.isCompleted,
            accentColor: settings.accentColor
        )
        .contextMenu {
            Button(item.isCompleted ? "标记为未完成" : "标记为已完成") {
                HapticFeedback.perform(.generic)
                store.toggleCompletion(id: item.id)
            }
            Button("编辑待办") {
                onEdit()
            }
            Button("设定/修改提醒时间") {
                onPickDate()
            }
            if !item.isCompleted && item.reminderDate != nil {
                Button("推迟 10 分钟") {
                    HapticFeedback.perform(.alignment)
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
                HapticFeedback.perform(.generic)
                store.deleteTodo(id: item.id)
            }
        }
    }

    @ViewBuilder
    private var completedMetadataRow: some View {
        HStack(spacing: 6) {
            if let completedAt = item.completedAt {
                Text(TodoSorter.formatCompletedAt(completedAt, now: store.now))
                    .font(settings.font(size: 12, weight: .regular, minSize: 11, maxSize: 14.5))
                    .foregroundStyle(.secondary)
            }
            if let reminderDate = item.reminderDate {
                Text("· 原提醒 \(TodoSorter.formatReminderDate(reminderDate, now: store.now))")
                    .font(settings.font(size: 11.5, weight: .regular, minSize: 10.5, maxSize: 14))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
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
        if visualState == .dueToday {
            return .orange.opacity(0.82)
        }
        return colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.36)
    }

    @ViewBuilder
    private func reminderPill(for date: Date) -> some View {
        let labelText = TodoSorter.formatRelativeReminder(date, now: store.now)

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
            Color.secondary.opacity(0.16)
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
                .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15))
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
}
