import SwiftUI
import UIKit

/// Primary iOS 26 Liquid Glass view with native NavigationStack chrome, floating glass insets, and bottom quick capture.
struct IOSMainView: View {
    @Bindable var store: TodoStore
    @Bindable var settings: AppSettings

    @State private var isCompletedExpanded: Bool = false
    @State private var isConfirmingClearCompleted: Bool = false
    @State private var isShowingSettings: Bool = false
    @State private var editingItem: TodoItem?
    @State private var datePickingItem: TodoItem?
    @FocusState private var isSearchFieldFocused: Bool
    @Namespace private var topGlassNamespace

    private var trimmedSearchQuery: String {
        store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasTopFloatingChrome: Bool {
        store.notificationAuthStatus == .denied || store.isSearchVisible || !store.items.isEmpty
    }

    private var headerSubtitleText: String {
        let dateText = TodoSorter.formatHeaderDate(store.now)
        let todayTotal = store.todayCount + store.completedTodayCount
        if store.overdueCount > 0 {
            return "\(dateText) · \(store.overdueCount) 项逾期"
        } else if todayTotal > 0 {
            return "\(dateText) · 今日 \(store.completedTodayCount)/\(todayTotal)"
        }
        return "\(dateText) · 轻量专注"
    }

    var body: some View {
        NavigationStack {
            mainListArea
                .navigationTitle("OhMyTodo")
                .navigationSubtitle(headerSubtitleText)
                .navigationBarTitleDisplayMode(.large)
                .scrollEdgeEffectStyle(.soft, for: .all)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                store.activeFilter = store.activeFilter == .today ? .all : .today
                            }
                        } label: {
                            todayProgressRing
                        }
                        .accessibilityLabel("今日进度")
                    }

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if settings.iCloudSyncEnabled {
                            Button {
                                HapticFeedback.perform(.alignment)
                                Task {
                                    await store.syncWithCloudNow()
                                }
                            } label: {
                                syncStatusIcon
                            }
                            .accessibilityLabel("同步 iCloud")
                        }

                        let isSearchActive = store.isSearchVisible || !trimmedSearchQuery.isEmpty
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                                if store.isSearchVisible {
                                    store.searchQuery = ""
                                    store.isSearchVisible = false
                                    isSearchFieldFocused = false
                                } else {
                                    store.requestSearchFocus()
                                }
                            }
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isSearchActive ? settings.accentColor : .primary)
                        }
                        .accessibilityLabel("搜索待办")

                        Button {
                            HapticFeedback.perform(.alignment)
                            isShowingSettings = true
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .accessibilityLabel("设置")
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomOverlay
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                }
                .background {
                    AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.85), value: store.isSearchVisible)
        }
        .sheet(isPresented: $isShowingSettings) {
            IOSSettingsView(settings: settings, store: store)
        }
        .sheet(item: $editingItem) { item in
            IOSTodoEditSheet(item: item, store: store, settings: settings)
        }
        .sheet(item: $datePickingItem) { item in
            IOSDatePickerSheet(
                currentDate: item.reminderDate,
                now: store.now,
                settings: settings
            ) { newDate in
                store.updateReminder(id: item.id, date: newDate)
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
        .onChange(of: store.isSearchVisible) { _, visible in
            if visible {
                isSearchFieldFocused = true
            }
        }
        .task {
            await store.refreshNotificationAuthStatus()
            if settings.iCloudSyncEnabled && !store.isICloudSyncEnabled {
                _ = await store.setICloudSyncEnabled(true)
            }
        }
    }

    // MARK: - Top Floating Chrome & Toolbar Helpers

    private var topFloatingChrome: some View {
        GlassEffectContainer(spacing: 0) {
            VStack(spacing: 8) {
                if store.notificationAuthStatus == .denied {
                    notificationDeniedBanner
                }

                if store.isSearchVisible {
                    searchBar
                }

                if !store.items.isEmpty {
                    filterStrip
                }
            }
        }
    }

    private var todayProgressRing: some View {
        let todayTotal = store.todayCount + store.completedTodayCount
        let progress: Double = todayTotal > 0 ? Double(store.completedTodayCount) / Double(todayTotal) : 0

        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.14), lineWidth: 2.5)

            if todayTotal > 0 {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        settings.accentColor,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.42, dampingFraction: 0.82), value: progress)
            }

            Image(systemName: "checkmark")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(settings.accentColor)
        }
        .frame(width: 26, height: 26)
    }

    @ViewBuilder
    private var syncStatusIcon: some View {
        switch store.syncState {
        case .syncing:
            ProgressView()
                .controlSize(.small)
        case .synced:
            Image(systemName: "checkmark.icloud")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        case .unavailable, .error:
            Image(systemName: "exclamationmark.icloud")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.orange)
        case .disabled:
            Image(systemName: "icloud")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Search & Filter Strip

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("搜索待办标题...", text: $store.searchQuery)
                .font(settings.font(size: 15, weight: .regular, minSize: 13, maxSize: 18))
                .submitLabel(.search)
                .focused($isSearchFieldFocused)

            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button("取消") {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    store.searchQuery = ""
                    store.isSearchVisible = false
                    isSearchFieldFocused = false
                }
            }
            .buttonStyle(.plain)
            .font(settings.font(size: 13, weight: .medium, minSize: 12, maxSize: 16))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("searchBar", in: topGlassNamespace)
        .glassEffectTransition(.materialize)
    }

    private var filterStrip: some View {
        HStack(spacing: 8) {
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
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSelected ? settings.accentColor : .secondary)

                        Text(filter.label)
                            .font(settings.font(size: 13, weight: isSelected ? .semibold : .medium, minSize: 12, maxSize: 16))
                            .foregroundStyle(isSelected ? settings.accentColor : .primary)

                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(isSelected ? settings.accentColor : .secondary)
                        }

                        if filter == .today && store.overdueCount > 0 {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    isSelected
                        ? .regular.tint(settings.accentColor.opacity(0.28)).interactive()
                        : .regular.interactive(),
                    in: .capsule
                )
                .glassEffectID("filter-\(filter.rawValue)", in: topGlassNamespace)
            }

            Spacer()
        }
    }

    private var notificationDeniedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)

            Text("通知权限未开启，到点将无法提醒")
                .font(settings.font(size: 13, weight: .medium, minSize: 12, maxSize: 15.5))
                .lineLimit(1)

            Spacer()

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("前往设置")
                    .font(settings.font(size: 12, weight: .semibold, minSize: 11, maxSize: 14.5))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.orange.opacity(0.20))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(
            .regular.tint(.orange.opacity(0.20)).interactive(),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    // MARK: - Main Native List

    private var mainListArea: some View {
        let filteredActive = store.filteredActiveItems()
        let filteredCompleted = store.filteredCompletedItems()
        let isUnfilteredAll = store.activeFilter == .all && trimmedSearchQuery.isEmpty

        return ScrollViewReader { scrollProxy in
            List {
                if hasTopFloatingChrome {
                    topFloatingChrome
                        .id("topChrome")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                }

                if store.items.isEmpty {
                    emptyStateView
                        .padding(.top, 56)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 24, bottom: 20, trailing: 24))
                } else if filteredActive.isEmpty && filteredCompleted.isEmpty {
                    filteredEmptyView
                        .padding(.top, 44)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 24, bottom: 20, trailing: 24))
                } else {
                    if isUnfilteredAll {
                        if filteredActive.isEmpty && store.completedCount > 0 {
                            allDoneBanner
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        } else {
                            tieredSections
                        }
                    } else if !filteredActive.isEmpty {
                        ForEach(filteredActive) { item in
                            todoListRow(item)
                        }
                    } else if filteredCompleted.isEmpty || trimmedSearchQuery.isEmpty {
                        filteredEmptyView
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 24, leading: 24, bottom: 20, trailing: 24))
                    }

                    if !filteredCompleted.isEmpty {
                        completedSectionHeader(count: filteredCompleted.count)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 4, trailing: 20))

                        if isCompletedExpanded {
                            ForEach(filteredCompleted) { item in
                                todoListRow(item)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                store.refreshNow()
                if settings.iCloudSyncEnabled {
                    if !store.isICloudSyncEnabled {
                        _ = await store.setICloudSyncEnabled(true)
                    } else {
                        await store.syncWithCloudNow()
                    }
                }
            }
            .onChange(of: store.isSearchVisible) { _, visible in
                if visible {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        scrollProxy.scrollTo("topChrome", anchor: .top)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tieredSections: some View {
        let tiers: [(id: String, title: String, dotColor: Color, items: [TodoItem])] = [
            ("overdue", "已逾期", .red, store.overdueItems),
            ("today", "今天", .orange, store.todayItems),
            ("upcoming", "即将到来", settings.accentColor, store.upcomingItems),
            ("undated", "待安排", .secondary, store.undatedItems)
        ]
        let nonEmptyTiers = tiers.filter { !$0.items.isEmpty }
        let showHeaders = nonEmptyTiers.count > 1

        ForEach(nonEmptyTiers, id: \.id) { tier in
            if showHeaders {
                HStack(spacing: 6) {
                    Circle()
                        .fill(tier.dotColor.opacity(tier.id == "undated" ? 0.65 : 0.90))
                        .frame(width: 6.5, height: 6.5)

                    Text("\(tier.title) · \(tier.items.count)")
                        .font(settings.font(size: 13, weight: .semibold, minSize: 12, maxSize: 15.5))
                        .foregroundStyle(tier.id == "overdue" ? .red : .secondary)
                        .monospacedDigit()
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
            }

            ForEach(tier.items) { item in
                todoListRow(item)
            }
        }
    }

    private func todoListRow(_ item: TodoItem) -> some View {
        IOSTodoRowView(
            item: item,
            isSelected: store.selectedTodoID == item.id,
            store: store,
            settings: settings,
            onEdit: {
                editingItem = item
            },
            onPickDate: {
                datePickingItem = item
            }
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                HapticFeedback.perform(.generic)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    store.toggleCompletion(id: item.id)
                }
            } label: {
                Image(systemName: item.isCompleted ? "arrow.uturn.backward" : "checkmark")
            }
            .accessibilityLabel(item.isCompleted ? "未完成" : "完成")
            .tint(item.isCompleted ? .orange : settings.accentColor)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                HapticFeedback.perform(.generic)
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    store.deleteTodo(id: item.id)
                }
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("删除")
            .tint(.red)

            if !item.isCompleted && item.reminderDate != nil {
                Button {
                    HapticFeedback.perform(.alignment)
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        store.snooze(id: item.id, minutes: 10)
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .accessibilityLabel("推迟 10 分钟")
                .tint(.orange)
            }
        }
    }

    private func completedSectionHeader(count: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                HapticFeedback.perform(.alignment)
                withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                    isCompletedExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCompletedExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("已完成 · \(count)")
                        .font(settings.font(size: 13.5, weight: .semibold, minSize: 12, maxSize: 16))
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Button("清空") {
                isConfirmingClearCompleted = true
            }
            .buttonStyle(.plain)
            .font(settings.font(size: 13, weight: .medium, minSize: 12, maxSize: 15.5))
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Empty States & Banners

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            GlassEffectContainer(spacing: 14) {
                ZStack {
                    Image(systemName: "checkmark")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(settings.accentColor)
                }
                .frame(width: 82, height: 82)
                .glassEffect(.regular.tint(settings.accentColor.opacity(0.18)), in: .circle)
            }

            VStack(spacing: 6) {
                Text("一切井然有序")
                    .font(settings.font(size: 21, weight: .semibold, minSize: 18, maxSize: 27))

                Text("在下方输入「明天 14:30 开会」，或下拉同步你的 Mac 待办")
                    .font(settings.font(size: 14.5, minSize: 13, maxSize: 18))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var filteredEmptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: !trimmedSearchQuery.isEmpty ? "magnifyingglass" : "tray")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.secondary)

            Text(!trimmedSearchQuery.isEmpty ? "未找到匹配「\(trimmedSearchQuery)」的待办" : "当前筛选下没有待办")
                .font(settings.font(size: 15, weight: .medium, minSize: 13.5, maxSize: 18))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(!trimmedSearchQuery.isEmpty ? "清除搜索" : "查看全部") {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                    if !trimmedSearchQuery.isEmpty {
                        store.searchQuery = ""
                        store.isSearchVisible = false
                    } else {
                        store.activeFilter = .all
                    }
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }

    private var allDoneBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(settings.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("全部搞定")
                    .font(settings.font(size: 15.5, weight: .semibold, minSize: 14, maxSize: 18.5))
                Text("已完成 \(store.completedCount) 项待办，享受片刻轻松")
                    .font(settings.font(size: 13, weight: .regular, minSize: 12, maxSize: 15.5))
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

    // MARK: - Bottom Overlay (Undo Toast + Quick Add)

    private var bottomOverlay: some View {
        VStack(spacing: 10) {
            if let undoMessage = store.undoBannerMessage {
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(settings.accentColor)

                            Text(undoMessage)
                                .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Button {
                                HapticFeedback.perform(.alignment)
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    store.undoLastDeletion()
                                }
                            } label: {
                                Text("撤销")
                                    .font(settings.font(size: 12.5, weight: .semibold, minSize: 11.5, maxSize: 15))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5.5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(settings.accentColor)
                                    )
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    store.dismissUndoBanner()
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11.5, weight: .semibold))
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
                    .glassEffectTransition(.materialize)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            IOSQuickAddBar(store: store, settings: settings)
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: store.undoBannerMessage != nil)
    }
}
