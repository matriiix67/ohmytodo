import AppKit
import SwiftUI

/// Lightweight Liquid Glass menu bar popover for smart capture and rapid triage.
struct MenuBarPopoverView: View {
    @Bindable var store: TodoStore
    let settings: AppSettings
    let appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var quickTitle: String = ""
    @State private var dismissedSmartPhrase: String?

    private var canAdd: Bool {
        !quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var smartParseResult: SmartDateParseResult? {
        guard let result = SmartDateParser.parse(quickTitle, now: store.now) else { return nil }
        if result.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return result
    }

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)

            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("记一笔待办，如「14:30 开会」...", text: $quickTitle)
                                .textFieldStyle(.plain)
                                .font(settings.font(size: 14, minSize: 12.5, maxSize: 17))
                                .onSubmit {
                                    addQuickTodo()
                                }
                                .onKeyPress(.escape) {
                                    quickTitle = ""
                                    dismissedSmartPhrase = nil
                                    return .handled
                                }

                            Button("添加") {
                                addQuickTodo()
                            }
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)
                            .disabled(!canAdd)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .glassEffect(
                            .regular.interactive(),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }

                    if let smart = smartParseResult {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("识别提醒：\(TodoSorter.formatReminderDate(smart.reminderDate, now: store.now))")
                                .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Button {
                                dismissedSmartPhrase = smart.matchedPhrase
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .foregroundStyle(settings.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.tint(settings.accentColor.opacity(0.14)), in: .capsule)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .animation(.spring(response: 0.24, dampingFraction: 0.85), value: smartParseResult != nil)

                compactSummaryStrip
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)

                let active = store.activeItems
                if active.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(settings.accentColor.opacity(0.8))
                        Text("当前没有待办事项")
                            .font(settings.font(size: 14, weight: .medium, minSize: 12.5, maxSize: 17))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(active) { item in
                                MenuBarTodoRow(
                                    item: item,
                                    store: store,
                                    settings: settings,
                                    onSelectToMainWindow: {
                                        openInMainWindow(selecting: item.id)
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                }

                VStack(spacing: 8) {
                    if let undoMessage = store.undoBannerMessage {
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.uturn.backward.circle.fill")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(settings.accentColor)

                                Text(undoMessage)
                                    .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Button("撤销") {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                        store.undoLastDeletion()
                                    }
                                }
                                .buttonStyle(.glassProminent)
                                .controlSize(.mini)

                                Button {
                                    store.dismissUndoBanner()
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button("打开主窗口") {
                                openInMainWindow(selecting: nil)
                            }
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)

                            Spacer()

                            Text("角标 \(store.badgeCount)")
                                .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()

                            Spacer()

                            Button {
                                dismiss()
                                openSettings()
                                NSApp.activate(ignoringOtherApps: true)
                            } label: {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .help("打开设置")

                            Button("退出") {
                                NSApp.terminate(nil)
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: store.undoBannerMessage != nil)
            }
        }
        .frame(width: 360, height: 460)
        .containerBackground(.ultraThinMaterial, for: .window)
        .onAppear {
            appDelegate.store = store
            appDelegate.openMainWindowAction = {
                openWindow(id: "main")
            }
        }
        .onChange(of: quickTitle) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                dismissedSmartPhrase = nil
            } else if let dismissedSmartPhrase,
                      SmartDateParser.parse(newValue, now: store.now)?.matchedPhrase != dismissedSmartPhrase {
                self.dismissedSmartPhrase = nil
            }
        }
    }

    private var compactSummaryStrip: some View {
        HStack(spacing: 8) {
            Text("今日待办 · \(store.todayCount)")
                .font(settings.font(size: 12, weight: .semibold, minSize: 11, maxSize: 14.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if store.overdueCount > 0 {
                Text("\(store.overdueCount) 项逾期")
                    .font(settings.font(size: 11, weight: .semibold, minSize: 10, maxSize: 13.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.red.opacity(0.14)))
            }

            Spacer()

            Text("共 \(store.activeCount) 项未完成")
                .font(settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14))
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
    }

    private func openInMainWindow(selecting todoID: UUID?) {
        if let todoID {
            store.selectedTodoID = todoID
        }
        appDelegate.openMainWindowAction = {
            openWindow(id: "main")
        }
        dismiss()
        appDelegate.summonMainWindow()
    }

    private func addQuickTodo() {
        let trimmed = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let title: String
        let reminderDate: Date?
        if let smart = smartParseResult {
            let freshSmart = SmartDateParser.parse(quickTitle, now: Date()) ?? smart
            title = freshSmart.cleanedTitle
            reminderDate = freshSmart.reminderDate
        } else {
            title = trimmed
            reminderDate = nil
        }

        withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
            if store.addTodo(title: title, reminderDate: reminderDate) != nil {
                HapticFeedback.perform(.alignment)
                quickTitle = ""
                dismissedSmartPhrase = nil
            }
        }
    }
}

private struct MenuBarTodoRow: View {
    let item: TodoItem
    @Bindable var store: TodoStore
    let settings: AppSettings
    let onSelectToMainWindow: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var isHoveringDelete: Bool = false

    private var visualState: ReminderVisualState {
        TodoSorter.visualState(for: item, now: store.now)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                HapticFeedback.perform(.generic)
                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                    store.toggleCompletion(id: item.id)
                }
            } label: {
                Image(systemName: "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(
                        visualState == .overdue ? .red : (visualState == .dueToday ? .orange : .secondary)
                    )
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(settings.font(size: 14, weight: .medium, minSize: 12.5, maxSize: 17))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88))
                    .lineLimit(1)

                let group = store.group(for: item.groupID)
                if item.reminderDate != nil || group != nil {
                    HStack(spacing: 6) {
                        if let date = item.reminderDate {
                            Text(TodoSorter.formatRelativeReminder(date, now: store.now))
                                .font(settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14))
                                .foregroundStyle(
                                    visualState == .overdue
                                        ? .red
                                        : (visualState == .dueToday ? .orange : settings.accentColor)
                                )
                        }

                        if let group {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(group.color.color)
                                    .frame(width: 6, height: 6)
                                Text(group.name)
                                    .font(settings.font(size: 11, weight: .medium, minSize: 10, maxSize: 13.5))
                                    .foregroundStyle(group.color.color)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .glassCardSurface(
            isHovering: isHovering,
            isSelected: false,
            isOverdue: visualState == .overdue,
            isDueToday: visualState == .dueToday,
            isCompleted: false,
            accentColor: settings.accentColor
        )
        .overlay(alignment: .trailing) {
            if isHovering {
                HStack(spacing: 3) {
                    if visualState == .overdue {
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                store.snooze(id: item.id, minutes: 10)
                            }
                        } label: {
                            Text("+10m")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        .help("推迟 10 分钟提醒")
                    }

                    Button {
                        HapticFeedback.perform(.generic)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            store.deleteTodo(id: item.id)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isHoveringDelete ? .red : .secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isHoveringDelete = hovering
                    }
                    .help("删除待办")
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? Color(white: 0.14).opacity(0.80)
                                : Color.white.opacity(0.86)
                        )
                )
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.trailing, 8)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering in
            isHovering = hovering
            if !hovering {
                isHoveringDelete = false
            }
        }
        .onTapGesture {
            onSelectToMainWindow()
        }
        .animation(.easeOut(duration: 0.14), value: isHovering)
    }
}
