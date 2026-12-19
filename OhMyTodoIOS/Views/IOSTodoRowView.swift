import SwiftUI

/// Pre-resolved typography and sizing metrics passed once from `IOSMainView` to avoid per-row font resolution.
struct IOSTodoRowTypography: Equatable {
    let titleFont: Font
    let pillFont: Font
    let completedFont: Font
    let metaFont: Font
    let groupBadgeFont: Font
    let checkboxIconSize: CGFloat
    let checkboxFrameSize: CGFloat
}

/// Pure, `Equatable` touch-first iOS todo row that skips SwiftUI re-evaluation during 120Hz scrolling.
struct IOSTodoRowView: View, Equatable {
    let language: AppLanguage
    let item: TodoItem
    let group: TodoGroup?
    let visualState: ReminderVisualState
    let isHighlighted: Bool
    let isUrgentSoon: Bool
    let reminderText: String?
    let completedText: String?
    let originalReminderText: String?
    let accentColor: Color
    let typography: IOSTodoRowTypography
    let availableGroups: [TodoGroup]

    let onToggle: () -> Void
    let onEdit: () -> Void
    let onPickDate: () -> Void
    let onSnooze: () -> Void
    let onClearReminder: () -> Void
    let onAssignGroup: (UUID?) -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var checkboxBounce: Bool = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.language == rhs.language
            && lhs.item == rhs.item
            && lhs.group == rhs.group
            && lhs.visualState == rhs.visualState
            && lhs.isHighlighted == rhs.isHighlighted
            && lhs.isUrgentSoon == rhs.isUrgentSoon
            && lhs.reminderText == rhs.reminderText
            && lhs.completedText == rhs.completedText
            && lhs.originalReminderText == rhs.originalReminderText
            && lhs.accentColor == rhs.accentColor
            && lhs.typography == rhs.typography
            && lhs.availableGroups == rhs.availableGroups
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
            .accessibilityLabel(item.isCompleted ? language.text("标记「%@」为未完成", item.title) : language.text("标记「%@」为已完成", item.title))

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(typography.titleFont)
                    .strikethrough(item.isCompleted, color: titleInkColor)
                    .foregroundStyle(titleInkColor)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onEdit)

                if item.isCompleted {
                    completedMetadataRow
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onEdit)
                } else if reminderText != nil || group != nil {
                    HStack(spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { activeMetadata }
                                .fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading, spacing: 4) { activeMetadata }
                        }
                        .layoutPriority(1)

                        Color.clear
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .contentShape(Rectangle())
                            .onTapGesture(perform: onEdit)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if visualState == .overdue && !item.isCompleted {
                Button {
                    HapticFeedback.perform(.alignment)
                    onSnooze()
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
                .accessibilityLabel("推迟 10 分钟")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .glassCardSurface(
            isHovering: false,
            isSelected: isHighlighted,
            isOverdue: visualState == .overdue,
            isDueToday: visualState == .dueToday,
            isCompleted: item.isCompleted,
            accentColor: accentColor
        )
        .contextMenu {
            Button(item.isCompleted ? language.text("标记为未完成") : language.text("标记为已完成")) {
                HapticFeedback.perform(.generic)
                onToggle()
            }
            Button("编辑待办", action: onEdit)
            Button("设定/修改提醒时间", action: onPickDate)
            if !item.isCompleted && item.reminderDate != nil {
                Button("推迟 10 分钟") {
                    HapticFeedback.perform(.alignment)
                    onSnooze()
                }
            }
            if item.reminderDate != nil {
                Button("清除提醒时间", action: onClearReminder)
            }
            if !availableGroups.isEmpty {
                Menu("移动到分组") {
                    Button {
                        onAssignGroup(nil)
                    } label: {
                        if group == nil {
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

    @ViewBuilder
    private var activeMetadata: some View {
        if let reminderText {
            Button(action: onPickDate) {
                reminderPill(labelText: reminderText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("修改提醒时间，%@", reminderText))
        }
        if let group {
            TodoGroupBadge(group: group, font: typography.groupBadgeFont)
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
                .font(typography.pillFont)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
