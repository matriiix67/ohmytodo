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
    @State private var isShowingGroupManager: Bool = false
    @State private var collapsedGroupSectionIDs: Set<String> = []
    @FocusState private var isSearchFieldFocused: Bool

    private var trimmedSearchQuery: String {
        store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 10)

                if store.notificationAuthStatus == .denied {
                    notificationDeniedBanner
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                }

                if store.isSearchVisible {
                    searchBar
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                QuickAddBar(store: store, settings: settings)
                    .padding(.horizontal, 20)
                    .padding(.bottom, store.items.isEmpty ? 14 : 10)

                if !store.items.isEmpty || !store.groups.isEmpty {
                    filterStrip
                        .padding(.horizontal, 20)
                        .padding(.bottom, store.groups.isEmpty ? 10 : 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if !store.groups.isEmpty {
                    groupFilterStrip
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                mainContentArea
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: store.isSearchVisible)
        }
        .frame(minWidth: 420, minHeight: 520)
        .containerBackground(.ultraThinMaterial, for: .window)
        .background(WindowLevelConfigurator(alwaysOnTop: settings.alwaysOnTop))
        .sheet(isPresented: $isShowingGroupManager) {
            GroupManagerSheet(store: store, settings: settings)
        }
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
            }
        }
        .alert("确认清理已完成待办？", isPresented: $isConfirmingClearCompleted) {
            Button("确认清理", role: .destructive) {
                HapticFeedback.perform(.generic)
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
        .onChange(of: store.focusSearchToken) { _, _ in
            isSearchFieldFocused = true
        }
        .onChange(of: store.isSearchVisible) { _, visible in
            if visible {
                isSearchFieldFocused = true
            }
        }
        .onChange(of: store.toggleCompletedSectionToken) { _, _ in
            guard store.completedCount > 0 else { return }
            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                isCompletedExpanded.toggle()
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                todayProgressRing

                VStack(alignment: .leading, spacing: 2) {
                    Text("OhMyTodo")
                        .font(settings.font(size: 21, weight: .bold, minSize: 18, maxSize: 27))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(TodoSorter.formatHeaderDate(store.now))
                            .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        headerStatusChip
                    }
                }
            }

            Spacer(minLength: 6)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    let isSearchActive = store.isSearchVisible || !trimmedSearchQuery.isEmpty
                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                            if store.isSearchVisible {
                                store.searchQuery = ""
                                store.isSearchVisible = false
                            } else {
                                store.requestSearchFocus()
                            }
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSearchActive ? settings.accentColor : .secondary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isSearchActive
                            ? .regular.tint(settings.accentColor.opacity(0.20)).interactive()
                            : .regular.interactive(),
                        in: .circle
                    )
                    .help("搜索待办 (⌘F)")

                    Button {
                        HapticFeedback.perform(.levelChange)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                            settings.alwaysOnTop.toggle()
                        }
                    } label: {
                        Image(systemName: settings.alwaysOnTop ? "pin.fill" : "pin")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(settings.alwaysOnTop ? settings.accentColor : .secondary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        settings.alwaysOnTop
                            ? .regular.tint(settings.accentColor.opacity(0.20)).interactive()
                            : .regular.interactive(),
                        in: .circle
                    )
                    .help(settings.alwaysOnTop ? "取消窗口置顶 (⌘⇧P)" : "窗口置顶 (⌘⇧P)")

                    Button {
                        HapticFeedback.perform(.alignment)
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            store.toggleBadgeMode()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.badgeMode == .todayAndOverdue ? "sun.max.fill" : "calendar")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(settings.accentColor)
                                .contentTransition(.symbolEffect(.replace))
                            Text(store.badgeMode == .todayAndOverdue ? "今日" : "全部")
                                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .help(store.badgeMode.helpDescription)

                    Button {
                        openSettings()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("打开设置 (⌘,)")
                }
            }
        }
    }

    private var todayProgressRing: some View {
        let todayTotal = store.todayCount + store.completedTodayCount
        let progress: Double = todayTotal > 0 ? Double(store.completedTodayCount) / Double(todayTotal) : 0

        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.11), lineWidth: 2.4)

            if todayTotal > 0 {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        settings.accentColor,
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.42, dampingFraction: 0.82), value: progress)
            }

            Image(systemName: "checkmark")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(settings.accentColor)
        }
        .frame(width: 26, height: 26)
        .help(todayTotal > 0 ? "今日完成进度 \(store.completedTodayCount)/\(todayTotal)" : "轻量专注")
    }

    @ViewBuilder
    private var headerStatusChip: some View {
        let todayTotal = store.todayCount + store.completedTodayCount
        if store.overdueCount > 0 {
            Text("· \(store.overdueCount) 项逾期")
                .font(settings.font(size: 11.5, weight: .semibold, minSize: 10.5, maxSize: 14))
                .foregroundStyle(.red)
                .lineLimit(1)
        } else if todayTotal > 0 {
            Text("· 今日 \(store.completedTodayCount)/\(todayTotal)")
                .font(settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14))
                .foregroundStyle(settings.accentColor)
                .monospacedDigit()
                .lineLimit(1)
        } else {
            Text("· 轻量专注")
                .font(settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    // MARK: - Search & Filter Strip

    private var searchBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("搜索待办标题...", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .font(settings.font(size: 14, weight: .regular, minSize: 12.5, maxSize: 17))
                    .focused($isSearchFieldFocused)
                    .onKeyPress(.escape) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            store.searchQuery = ""
                            store.isSearchVisible = false
                        }
                        return .handled
                    }

                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空搜索")
                }

                Button("关闭") {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        store.searchQuery = ""
                        store.isSearchVisible = false
                    }
                }
                .buttonStyle(.plain)
                .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var filterStrip: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(TodoFilter.allCases) { filter in
                    let isSelected = store.activeFilter == filter
                    let count: Int = switch filter {
                    case .all: store.activeCount
                    case .today: store.todayCount
                    case .scheduled: store.datedActiveCount
                    }

                    Button {
                        HapticFeedback.perform(.alignment)
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            store.activeFilter = filter
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: filter.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isSelected ? settings.accentColor : .secondary)

                            Text(filter.label)
                                .font(settings.font(size: 12.5, weight: isSelected ? .semibold : .medium, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(isSelected ? settings.accentColor : .primary)

                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(isSelected ? settings.accentColor : .secondary)
                            }

                            if filter == .today && store.overdueCount > 0 {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isSelected
                            ? .regular.tint(settings.accentColor.opacity(0.22)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                }

                Spacer(minLength: 6)

                if !store.groups.isEmpty {
                    let isByGroup = store.groupingMode == .byGroup
                    Button {
                        HapticFeedback.perform(.alignment)
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            store.groupingMode = isByGroup ? .byTime : .byGroup
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: store.groupingMode.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isByGroup ? settings.accentColor : .secondary)
                            Text(store.groupingMode.label)
                                .font(settings.font(size: 12, weight: isByGroup ? .semibold : .medium, minSize: 11, maxSize: 14.5))
                                .foregroundStyle(isByGroup ? settings.accentColor : .primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isByGroup
                            ? .regular.tint(settings.accentColor.opacity(0.20)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                    .help("切换按时间或按分组展示")
                }

                Button {
                    HapticFeedback.perform(.alignment)
                    isShowingGroupManager = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("分组")
                            .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .help("新建或管理待办分组")
            }
        }
    }

    private var groupFilterStrip: some View {
        GlassEffectContainer(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let isAllSelected = store.activeGroupFilter == .all
                    Button {
                        HapticFeedback.perform(.alignment)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                            store.activeGroupFilter = .all
                        }
                    } label: {
                        Text("全部分组")
                            .font(settings.font(size: 12, weight: isAllSelected ? .semibold : .medium, minSize: 11, maxSize: 14.5))
                            .foregroundStyle(isAllSelected ? settings.accentColor : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isAllSelected
                            ? .regular.tint(settings.accentColor.opacity(0.20)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )

                    ForEach(store.groups) { group in
                        let isSelected = store.activeGroupFilter == .group(group.id)
                        let count = store.activeCount(for: .group(group.id))
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                store.activeGroupFilter = isSelected ? .all : .group(group.id)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(group.color.color)
                                    .frame(width: 7, height: 7)

                                Text(group.name)
                                    .font(settings.font(size: 12, weight: isSelected ? .semibold : .medium, minSize: 11, maxSize: 14.5))
                                    .foregroundStyle(isSelected ? group.color.color : .primary)
                                    .lineLimit(1)

                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(isSelected ? group.color.color : .secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected
                                ? .regular.tint(group.color.color.opacity(0.24)).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
                        .contextMenu {
                            Button("管理分组...") {
                                isShowingGroupManager = true
                            }
                            Divider()
                            Button("删除分组", role: .destructive) {
                                store.deleteGroup(id: group.id)
                            }
                        }
                    }

                    let ungroupedCount = store.activeCount(for: .ungrouped)
                    if ungroupedCount > 0 || store.activeGroupFilter == .ungrouped {
                        let isSelected = store.activeGroupFilter == .ungrouped
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                store.activeGroupFilter = isSelected ? .all : .ungrouped
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text("未分组")
                                    .font(settings.font(size: 12, weight: isSelected ? .semibold : .medium, minSize: 11, maxSize: 14.5))
                                    .foregroundStyle(isSelected ? settings.accentColor : .secondary)

                                if ungroupedCount > 0 {
                                    Text("\(ungroupedCount)")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(isSelected ? settings.accentColor : .secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isSelected
                                ? .regular.tint(settings.accentColor.opacity(0.20)).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
                    }
                }
                .padding(.vertical, 1)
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
        ScrollViewReader { scrollProxy in
            ScrollView {
                if store.items.isEmpty {
                    emptyStateView
                        .padding(.horizontal, 24)
                        .padding(.top, 52)
                        .padding(.bottom, 28)
                } else {
                    let filteredActive = store.filteredActiveItems()
                    let filteredCompleted = store.filteredCompletedItems()
                    let isUnfilteredAll = store.activeFilter == .all && trimmedSearchQuery.isEmpty

                    if filteredActive.isEmpty && filteredCompleted.isEmpty {
                        filteredEmptyView
                            .padding(.horizontal, 24)
                            .padding(.top, 42)
                            .padding(.bottom, 28)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            if store.groupingMode == .byGroup && store.activeGroupFilter == .all && !filteredActive.isEmpty {
                                groupedSections(for: filteredActive)
                            } else if isUnfilteredAll {
                                if filteredActive.isEmpty && store.completedCount > 0 {
                                    allDoneBanner
                                } else {
                                    tieredSections(for: filteredActive)
                                }
                            } else if !filteredActive.isEmpty {
                                LazyVStack(spacing: 10) {
                                    ForEach(filteredActive) { item in
                                        rowView(for: item)
                                    }
                                }
                            } else if filteredCompleted.isEmpty == false && !trimmedSearchQuery.isEmpty {
                                // Only completed items matched search; show completed section below cleanly.
                            } else {
                                filteredEmptyView
                            }

                            if !filteredCompleted.isEmpty {
                                completedSection(filteredCompleted)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                        .animation(
                            .spring(response: 0.30, dampingFraction: 0.84),
                            value: filteredActive.map(\.id) + filteredCompleted.map(\.id)
                        )
                    }
                }
            }
            .onChange(of: store.selectedTodoID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    scrollProxy.scrollTo(newID, anchor: .center)
                }
            }
            .onMoveCommand { direction in
                switch direction {
                case .up:
                    store.selectAdjacentTodo(delta: -1, includeCompleted: isCompletedExpanded)
                case .down:
                    store.selectAdjacentTodo(delta: 1, includeCompleted: isCompletedExpanded)
                default:
                    break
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
    }

    @ViewBuilder
    private func tieredSections(for sourceItems: [TodoItem]) -> some View {
        let tiers = store.timeTierSections(from: sourceItems)
        let showHeaders = tiers.count > 1

        VStack(alignment: .leading, spacing: 14) {
            ForEach(tiers) { tier in
                let dotColor: Color = switch tier.id {
                case "overdue": .red
                case "today": .orange
                case "upcoming": settings.accentColor
                default: .secondary
                }

                VStack(alignment: .leading, spacing: 8) {
                    if showHeaders {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(dotColor.opacity(tier.id == "undated" ? 0.65 : 0.90))
                                .frame(width: 6, height: 6)

                            Text("\(tier.title) · \(tier.items.count)")
                                .font(settings.font(size: 12.5, weight: .semibold, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(tier.id == "overdue" ? .red : .secondary)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
                    }

                    LazyVStack(spacing: 10) {
                        ForEach(tier.items) { item in
                            rowView(for: item)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func groupedSections(for sourceItems: [TodoItem]) -> some View {
        let sections = store.groupedActiveSections(from: sourceItems)

        VStack(alignment: .leading, spacing: 14) {
            ForEach(sections) { section in
                let isCollapsed = collapsedGroupSectionIDs.contains(section.id)

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        HapticFeedback.perform(.alignment)
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            if isCollapsed {
                                collapsedGroupSectionIDs.remove(section.id)
                            } else {
                                collapsedGroupSectionIDs.insert(section.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.secondary)

                            Circle()
                                .fill((section.color?.color ?? .secondary).opacity(section.color == nil ? 0.65 : 0.92))
                                .frame(width: 7, height: 7)

                            Text("\(section.title) · \(section.items.count)")
                                .font(settings.font(size: 12.5, weight: .semibold, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(section.color?.color ?? .secondary)
                                .monospacedDigit()

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if !isCollapsed {
                        LazyVStack(spacing: 10) {
                            ForEach(section.items) { item in
                                rowView(for: item)
                            }
                        }
                    }
                }
            }
        }
    }

    private func rowView(for item: TodoItem) -> some View {
        TodoRowView(
            item: item,
            isSelected: store.selectedTodoID == item.id,
            store: store,
            settings: settings
        )
        .id(item.id)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.97)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
        ))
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

                Text("试试输入「明天 14:30 开会」，或直接点选时间胶囊")
                    .font(settings.font(size: 14, minSize: 12.5, maxSize: 18))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    shortcutHintPill(symbol: "return", text: "回车创建")
                    shortcutHintPill(symbol: "option", text: "⌥Space 全局呼出")

                    if store.groups.isEmpty {
                        Button {
                            HapticFeedback.perform(.alignment)
                            isShowingGroupManager = true
                        } label: {
                            shortcutHintPill(symbol: "folder.badge.plus", text: "创建分组")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private var filteredEmptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: !trimmedSearchQuery.isEmpty ? "magnifyingglass" : "tray")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.secondary)

            Text(!trimmedSearchQuery.isEmpty ? "未找到匹配「\(trimmedSearchQuery)」的待办" : "当前筛选下没有待办")
                .font(settings.font(size: 14.5, weight: .medium, minSize: 13, maxSize: 18))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(!trimmedSearchQuery.isEmpty ? "清除搜索" : "查看全部") {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                    if !trimmedSearchQuery.isEmpty {
                        store.searchQuery = ""
                        store.isSearchVisible = false
                    } else {
                        store.activeFilter = .all
                        store.activeGroupFilter = .all
                    }
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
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
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(settings.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("全部搞定")
                    .font(settings.font(size: 15, weight: .semibold, minSize: 13.5, maxSize: 18))
                Text("已完成 \(store.completedCount) 项待办，享受片刻轻松")
                    .font(settings.font(size: 12.5, weight: .regular, minSize: 11.5, maxSize: 15))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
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
                        TodoRowView(
                            item: item,
                            isSelected: store.selectedTodoID == item.id,
                            store: store,
                            settings: settings
                        )
                        .id(item.id)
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
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(settings.accentColor)

                            Text(undoMessage)
                                .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Button("撤销") {
                                HapticFeedback.perform(.alignment)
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

                        UndoCountdownBar(accentColor: settings.accentColor)
                            .id(store.undoBannerToken)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 3)
                    }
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
                                await store.syncOrReconnectICloud()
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
        case .syncing: return "正在同步到 iCloud..."
        case .synced(let date):
            return "iCloud 已同步（\(TodoSorter.formatSyncTime(date))），点击立即同步"
        case .unavailable(let message), .error(let message):
            return "\(message)（点击重试）"
        }
    }
}
