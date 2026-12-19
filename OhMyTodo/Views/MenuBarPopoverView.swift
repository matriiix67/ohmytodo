import AppKit
import SwiftUI

private struct MenuBarRowTypography: Equatable {
    let titleFont: Font
    let reminderFont: Font
    let groupFont: Font
}

struct MenuBarPopoverView: View {
    @Bindable var store: TodoStore
    let settings: AppSettings
    let appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @State private var quickTitle: String = ""
    @State private var cachedSmartResult: SmartDateParseResult?
    @State private var dismissedSmartPhrase: String?

    private var canAdd: Bool {
        !quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var smartParseResult: SmartDateParseResult? {
        guard let cachedSmartResult else { return nil }
        if cachedSmartResult.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return cachedSmartResult
    }

    private var rowTypography: MenuBarRowTypography {
        MenuBarRowTypography(
            titleFont: settings.font(size: 14, weight: .medium, minSize: 12.5, maxSize: 17),
            reminderFont: settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14),
            groupFont: settings.font(size: 11, weight: .medium, minSize: 10, maxSize: 13.5)
        )
    }

    var body: some View {
        let tiers = store.allActiveTimeTiers
        let typography = rowTypography

        ZStack {
            AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)
                .equatable()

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
                                    cachedSmartResult = nil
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
                            Text(settings.language.text("识别提醒：%@", TodoSorter.formatReminderDate(smart.reminderDate, now: store.now, language: settings.language)))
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

                if tiers.isEmpty {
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
                    let showTierHeaders = tiers.count > 1
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(tiers) { tier in
                                VStack(alignment: .leading, spacing: 6) {
                                    if showTierHeaders {
                                        tierHeader(for: tier)
                                    }

                                    ForEach(tier.items) { item in
                                        menuBarRow(for: item, typography: typography)
                                    }
                                }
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
                                        store.undoLastAction()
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

                            Text(settings.language.text("角标 %lld", store.badgeCount))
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
                cachedSmartResult = nil
                dismissedSmartPhrase = nil
            } else {
                let parsed = SmartDateParser.parse(newValue, now: store.now)
                cachedSmartResult = parsed
                if let dismissedSmartPhrase, parsed?.matchedPhrase != dismissedSmartPhrase {
                    self.dismissedSmartPhrase = nil
                }
            }
        }
        .onChange(of: store.now) { _, newNow in
            let trimmed = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            cachedSmartResult = SmartDateParser.parse(quickTitle, now: newNow)
        }
    }

    private func tierHeader(for tier: TodoTimeTierSection) -> some View {
        let dotColor: Color = switch tier.id {
        case "overdue": .red
        case "today": .orange
        case "upcoming": settings.accentColor
        default: .secondary
        }
        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor.opacity(tier.id == "undated" ? 0.65 : 0.90))
                .frame(width: 5.5, height: 5.5)

            Text("\(tier.title) · \(tier.items.count)")
                .font(settings.font(size: 11.5, weight: .semibold, minSize: 10.5, maxSize: 13.5))
                .foregroundStyle(tier.id == "overdue" ? .red : .secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func menuBarRow(for item: TodoItem, typography: MenuBarRowTypography) -> some View {
        let currentNow = store.now
        let visualState = TodoSorter.visualState(for: item, now: currentNow, todayEnd: store.cachedTodayEnd)
        let reminderText = item.reminderDate.map {
            TodoSorter.formatRelativeReminder($0, now: currentNow, language: settings.language)
        }
        let group = store.group(for: item.groupID)

        return MenuBarTodoRow(
            language: settings.language,
            item: item,
            group: group,
            visualState: visualState,
            reminderText: reminderText,
            accentColor: settings.accentColor,
            typography: typography,
            onToggle: {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                    store.toggleCompletion(id: item.id)
                }
            },
            onSnooze: {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    store.snooze(id: item.id, minutes: 10)
                }
            },
            onDelete: {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    store.deleteTodo(id: item.id)
                }
            },
            onSelectToMainWindow: {
                openInMainWindow(selecting: item.id)
            }
        )
        .equatable()
    }

    private var compactSummaryStrip: some View {
        HStack(spacing: 8) {
            Text(settings.language.text("今日待办 · %lld", store.todayCount))
                .font(settings.font(size: 12, weight: .semibold, minSize: 11, maxSize: 14.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if store.overdueCount > 0 {
                Text(settings.language.text("%lld 项逾期", store.overdueCount))
                    .font(settings.font(size: 11, weight: .semibold, minSize: 10, maxSize: 13.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule(style: .continuous).fill(Color.red.opacity(0.14)))
            }

            Spacer()

            Text(settings.language.text("共 %lld 项未完成", store.activeCount))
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
            if store.addTodo(title: title, reminderDate: reminderDate, groupID: store.defaultNewTodoGroupID) != nil {
                HapticFeedback.perform(.alignment)
                quickTitle = ""
                cachedSmartResult = nil
                dismissedSmartPhrase = nil
            }
        }
    }
}

private struct MenuBarTodoRow: View, Equatable {
    let language: AppLanguage
    let item: TodoItem
    let group: TodoGroup?
    let visualState: ReminderVisualState
    let reminderText: String?
    let accentColor: Color
    let typography: MenuBarRowTypography
    let onToggle: () -> Void
    let onSnooze: () -> Void
    let onDelete: () -> Void
    let onSelectToMainWindow: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var isHoveringDelete: Bool = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.language == rhs.language
            && lhs.item == rhs.item
            && lhs.group == rhs.group
            && lhs.visualState == rhs.visualState
            && lhs.reminderText == rhs.reminderText
            && lhs.accentColor == rhs.accentColor
            && lhs.typography == rhs.typography
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                HapticFeedback.perform(.generic)
                onToggle()
            } label: {
                Image(systemName: "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(
                        visualState == .overdue ? .red : (visualState == .dueToday ? .orange : .secondary)
                    )
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.text("标记为已完成 (⌘↩)"))

            Button(action: onSelectToMainWindow) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(typography.titleFont)
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88))
                        .lineLimit(1)

                    if reminderText != nil || group != nil {
                        HStack(spacing: 6) {
                            if let reminderText {
                                Text(reminderText)
                                    .font(typography.reminderFont)
                                    .foregroundStyle(
                                        visualState == .overdue
                                            ? .red
                                            : (visualState == .dueToday ? .orange : accentColor)
                                    )
                            }

                            if let group {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(group.color.color)
                                        .frame(width: 6, height: 6)
                                    Text(group.name)
                                        .font(typography.groupFont)
                                        .foregroundStyle(group.color.color)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .padding(.trailing, isHovering ? 64 : 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 5)
        .glassCardSurface(
            isHovering: isHovering,
            isSelected: false,
            isOverdue: visualState == .overdue,
            isDueToday: visualState == .dueToday,
            isCompleted: false,
            accentColor: accentColor
        )
        .overlay(alignment: .trailing) {
            if isHovering {
                HStack(spacing: 3) {
                    if visualState == .overdue {
                        Button {
                            HapticFeedback.perform(.alignment)
                            onSnooze()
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
                        onDelete()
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
        .animation(.easeOut(duration: 0.14), value: isHovering)
    }
}
