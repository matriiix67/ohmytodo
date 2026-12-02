import AppKit
import SwiftUI

/// Primary single-column macOS 26 Liquid Glass window view for OhMyTodo.
struct MainWindowView: View {
    @Bindable var store: TodoStore
    @Bindable var settings: AppSettings
    let appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var isCompletedExpanded: Bool = false
    @State private var isConfirmingClearCompleted: Bool = false
    @State private var isHoveringClearFooterButton: Bool = false

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(accentColor: settings.accentColor, style: settings.glassStyle)

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 12)

                if store.notificationAuthStatus == .denied {
                    notificationDeniedBanner
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                }

                QuickAddBar(store: store, settings: settings)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                mainContentArea
            }
        }
        .frame(minWidth: 420, minHeight: 520)
        .containerBackground(.ultraThinMaterial, for: .window)
        .background(WindowLevelConfigurator(alwaysOnTop: settings.alwaysOnTop))
        .onAppear {
            appDelegate.store = store
            appDelegate.openMainWindowAction = {
                openWindow(id: "main")
            }
            GlobalHotKeyManager.shared.registerOptionSpace {
                appDelegate.summonMainWindow()
            }
            Task {
                await store.refreshNotificationAuthStatus()
                if settings.iCloudSyncEnabled && !store.isICloudSyncEnabled {
                    _ = await store.setICloudSyncEnabled(true)
                }
            }
        }
        .alert("确认清理已完成待办？", isPresented: $isConfirmingClearCompleted) {
            Button("确认清理", role: .destructive) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    store.clearCompleted()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清理 \(store.completedCount) 项已完成的待办记录，清理后 4 秒内仍可点击底部撤销。")
        }
        .onChange(of: store.completedCount) { _, newCount in
            if newCount == 0 {
                isCompletedExpanded = false
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(settings.accentColor)
                        .symbolRenderingMode(.hierarchical)

                    Text("OhMyTodo")
                        .font(settings.font(size: 24, weight: .bold, minSize: 20, maxSize: 30))
                }

                Text(TodoSorter.formatHeaderDate(store.now))
                    .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            store.toggleBadgeMode()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: store.badgeMode == .todayAndOverdue ? "sun.max.fill" : "calendar")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(settings.accentColor)
                                .contentTransition(.symbolEffect(.replace))
                            Text("角标 · \(store.badgeMode.displayLabel)")
                                .font(settings.font(size: 13, weight: .medium, minSize: 11.5, maxSize: 15))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .help(store.badgeMode.helpDescription)

                    Button {
                        openSettings()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("打开设置 (⌘,)")
                }
            }
        }
    }

    private var notificationDeniedBanner: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "bell.slash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)

                Text("系统通知权限未开启，到点将无法弹出提醒")
                    .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Button("开启系统通知") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassEffect(
                .regular.tint(.orange.opacity(0.18)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
    }

    // MARK: - Content & Floating Footer

    private var mainContentArea: some View {
        ScrollView {
            if store.items.isEmpty {
                emptyStateView
                    .padding(.horizontal, 24)
                    .padding(.top, 52)
                    .padding(.bottom, 28)
            } else {
                let sorted = store.sortedItems
                let active = sorted.filter { !$0.isCompleted }
                let completed = sorted.filter(\.isCompleted)

                VStack(alignment: .leading, spacing: 14) {
                    if !active.isEmpty {
                        LazyVStack(spacing: 10) {
                            ForEach(active) { item in
                                TodoRowView(item: item, store: store, settings: settings)
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                        removal: .opacity.combined(with: .scale(scale: 0.96))
                                    ))
                            }
                        }
                    } else if store.completedCount > 0 {
                        allDoneBanner
                    }

                    if !completed.isEmpty {
                        completedSection(completed)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .animation(.spring(response: 0.30, dampingFraction: 0.84), value: sorted.map(\.id))
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .safeAreaInset(edge: .bottom) {
            floatingBottomOverlay
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
                .padding(.top, 6)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            GlassEffectContainer(spacing: 14) {
                ZStack {
                    Image(systemName: "checkmark")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(settings.accentColor)
                }
                .frame(width: 78, height: 78)
                .glassEffect(.regular.tint(settings.accentColor.opacity(0.18)), in: .circle)
            }

            VStack(spacing: 6) {
                Text("一切井然有序")
                    .font(settings.font(size: 20, weight: .semibold, minSize: 17, maxSize: 26))

                Text("在上方输入待办按回车，或直接点选时间胶囊设提醒")
                    .font(settings.font(size: 14, minSize: 12.5, maxSize: 18))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    shortcutHintPill(symbol: "return", text: "回车创建")
                    shortcutHintPill(symbol: "option", text: "⌥Space 全局呼出")
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func shortcutHintPill(symbol: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }

    private var allDoneBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(settings.accentColor)
            Text("今日待办已全部清空")
                .font(settings.font(size: 14.5, weight: .medium, minSize: 13, maxSize: 18))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassCardSurface(
            isHovering: false,
            isSelected: false,
            isOverdue: false,
            isCompleted: false,
            accentColor: settings.accentColor
        )
    }

    private func completedSection(_ completed: [TodoItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                        isCompletedExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isCompletedExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                        Text("已完成 · \(completed.count)")
                            .font(settings.font(size: 13, weight: .semibold, minSize: 12, maxSize: 16))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("清空") {
                    isConfirmingClearCompleted = true
                }
                .buttonStyle(.plain)
                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)

            if isCompletedExpanded {
                LazyVStack(spacing: 8) {
                    ForEach(completed) { item in
                        TodoRowView(item: item, store: store, settings: settings)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
            }
        }
    }

    private var floatingBottomOverlay: some View {
        VStack(spacing: 10) {
            if let undoMessage = store.undoBannerMessage {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(settings.accentColor)

                        Text(undoMessage)
                            .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        Button("撤销") {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                store.undoLastDeletion()
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)

                        Button {
                            withAnimation(.easeOut(duration: 0.18)) {
                                store.dismissUndoBanner()
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Text("\(store.activeCount) 项待办 · \(store.datedActiveCount) 项已设提醒")
                        .font(settings.font(size: 13, weight: .medium, minSize: 11.5, maxSize: 15.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    if settings.iCloudSyncEnabled {
                        Button {
                            Task {
                                await store.syncWithCloudNow()
                            }
                        } label: {
                            footerSyncIcon
                        }
                        .buttonStyle(.plain)
                        .help(footerSyncTooltip)
                    }

                    Spacer()

                    if store.completedCount > 0 {
                        Button {
                            isConfirmingClearCompleted = true
                        } label: {
                            Text("清理已完成 (\(store.completedCount))")
                                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(isHoveringClearFooterButton ? .primary : .secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isHoveringClearFooterButton ? Color.primary.opacity(0.06) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isHoveringClearFooterButton = hovering
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: store.undoBannerMessage != nil)
    }

    @ViewBuilder
    private var footerSyncIcon: some View {
        switch store.syncState {
        case .syncing:
            Image(systemName: "arrow.triangle.2.circlepath.icloud")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(settings.accentColor)
        case .synced:
            Image(systemName: "checkmark.icloud")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        case .unavailable, .error:
            Image(systemName: "exclamationmark.icloud")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.orange)
        case .disabled:
            Image(systemName: "icloud")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var footerSyncTooltip: String {
        switch store.syncState {
        case .disabled: return "iCloud 同步未激活（点击重试）"
        case .syncing: return "正在同步到 iCloud Drive..."
        case .synced(let date):
            return "iCloud 已同步（\(TodoSorter.formatSyncTime(date))），点击立即同步"
        case .unavailable(let message), .error(let message):
            return "\(message)（点击重试）"
        }
    }
}
