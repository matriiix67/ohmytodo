import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct TodoSheetSelection: Identifiable {
    let id: UUID
}

struct IOSMainView: View {
    @Bindable var store: TodoStore
    @Bindable var settings: AppSettings

    @State private var isCompletedExpanded: Bool = false
    @State private var isConfirmingClearCompleted: Bool = false
    @State private var isShowingSettings: Bool = false
    @State private var isShowingGroupManager: Bool = false
    @State private var deletingGroup: TodoGroup?
    @State private var collapsedGroupSectionIDs: Set<String> = []
    @State private var draggingGroupID: UUID?
    @State private var dropTargetedGroupFilter: TodoGroupFilter?
    @State private var dropTargetedSectionID: String?
    @State private var editingSelection: TodoSheetSelection?
    @State private var datePickingSelection: TodoSheetSelection?
    @State private var highlightedTodoID: UUID?
    @State private var highlightResetTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool
    @Namespace private var topGlassNamespace

    private var trimmedSearchQuery: String {
        store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasTopFloatingChrome: Bool {
        store.notificationAuthStatus == .denied || store.isSearchVisible || !store.items.isEmpty || !store.groups.isEmpty
    }

    private var headerSubtitleText: String {
        let dateText = store.headerDateText
        let todayTotal = store.todayCount + store.completedTodayCount
        if store.overdueCount > 0 {
            return settings.language.text("%@ · %lld 项逾期", dateText, store.overdueCount)
        } else if todayTotal > 0 {
            return settings.language.text("%@ · 今日 %lld/%lld", dateText, store.completedTodayCount, todayTotal)
        }
        return settings.language.text("%@ · 轻量专注", dateText)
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
                        IOSProgressRingButton(
                            store: store,
                            accentColor: settings.accentColor
                        )
                    }

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if settings.iCloudSyncEnabled {
                            IOSSyncStatusButton(store: store)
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
                        .equatable()
                }
        }
        .sheet(isPresented: $isShowingSettings) {
            IOSSettingsView(settings: settings, store: store)
        }
        .sheet(isPresented: $isShowingGroupManager) {
            IOSGroupManagerSheet(store: store, settings: settings)
        }
        .sheet(item: $editingSelection) { selection in
            if let liveItem = store.items.first(where: { $0.id == selection.id }) {
                IOSTodoEditSheet(item: liveItem, store: store, settings: settings)
            }
        }
        .sheet(item: $datePickingSelection) { selection in
            let currentDate = store.items.first(where: { $0.id == selection.id })?.reminderDate
            IOSDatePickerSheet(
                currentDate: currentDate,
                now: store.now,
                settings: settings
            ) { newDate in
                store.updateReminder(id: selection.id, date: newDate)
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
            Text(settings.language.text("将清理 %lld 项已完成的待办记录，清理后 4 秒内仍可点击底部撤销。", store.completedCount))
        }
        .alert(
            settings.language.text("删除分组「%@」？", deletingGroup?.name ?? ""),
            isPresented: Binding(
                get: { deletingGroup != nil },
                set: { isPresented in
                    if !isPresented {
                        deletingGroup = nil
                    }
                }
            )
        ) {
            Button("确认删除", role: .destructive) {
                if let target = deletingGroup {
                    HapticFeedback.perform(.generic)
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        store.deleteGroup(id: target.id)
                    }
                }
                deletingGroup = nil
            }
            Button("取消", role: .cancel) {
                deletingGroup = nil
            }
        } message: {
            Text("删除分组不会删除待办，该分组下的待办将移至「未分组」。")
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
    }

    private var topFloatingChrome: some View {
        GlassEffectContainer(spacing: 0) {
            VStack(spacing: 8) {
                if store.notificationAuthStatus == .denied {
                    notificationDeniedBanner
                }

                if store.isSearchVisible {
                    searchBar
                }

                if !store.items.isEmpty || !store.groups.isEmpty {
                    filterStrip
                }

                if !store.groups.isEmpty {
                    groupFilterStrip
                }
            }
        }
    }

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
                .accessibilityLabel("清空搜索")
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
        ScrollView(.horizontal, showsIndicators: false) {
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

                            Text(LocalizedStringKey(filter.label))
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
                }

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
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isByGroup ? settings.accentColor : .secondary)
                            Text(LocalizedStringKey(store.groupingMode.label))
                                .font(settings.font(size: 12.5, weight: isByGroup ? .semibold : .medium, minSize: 11.5, maxSize: 15.5))
                                .foregroundStyle(isByGroup ? settings.accentColor : .primary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isByGroup
                            ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                }

                Button {
                    HapticFeedback.perform(.alignment)
                    isShowingGroupManager = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel("管理分组")
            }
            .padding(.vertical, 1)
        }
    }

    private var groupFilterStrip: some View {
        HStack(spacing: 8) {
            let isAllSelected = store.activeGroupFilter == .all
            Button {
                HapticFeedback.perform(.alignment)
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    store.activeGroupFilter = .all
                }
            } label: {
                Text("全部分组")
                    .font(settings.font(size: 12.5, weight: isAllSelected ? .semibold : .medium, minSize: 11.5, maxSize: 15.5))
                    .foregroundStyle(isAllSelected ? settings.accentColor : .secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
            }
            .buttonStyle(.plain)
            .glassEffect(
                isAllSelected
                    ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                    : .regular.interactive(),
                in: .capsule
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.groups) { group in
                        let isSelected = store.activeGroupFilter == .group(group.id)
                        let isDropTargeted = dropTargetedGroupFilter == .group(group.id)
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
                                    .font(settings.font(size: 12.5, weight: (isSelected || isDropTargeted) ? .semibold : .medium, minSize: 11.5, maxSize: 15.5))
                                    .foregroundStyle((isSelected || isDropTargeted) ? group.color.color : .primary)
                                    .lineLimit(1)

                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle((isSelected || isDropTargeted) ? group.color.color : .secondary)
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            (isSelected || isDropTargeted)
                                ? .regular.tint(group.color.color.opacity(isDropTargeted ? 0.42 : 0.26)).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(group.color.color.opacity(isDropTargeted ? 0.85 : 0), lineWidth: 1.5)
                        )
                        .scaleEffect(isDropTargeted ? 1.07 : 1.0)
                        .animation(.spring(response: 0.20, dampingFraction: 0.78), value: isDropTargeted)
                        .onDrag {
                            draggingGroupID = group.id
                            return TodoDragPayload.groupItemProvider(for: group.id)
                        }
                        .onDrop(
                            of: [.ohMyTodoGroup, .ohMyTodoItem],
                            delegate: SharedGroupDropDelegate(
                                targetGroupID: group.id,
                                acceptsGroupReorder: true,
                                acceptsTodoDrop: true,
                                draggingGroupID: $draggingGroupID,
                                dropTargetedFilter: $dropTargetedGroupFilter,
                                targetFilter: .group(group.id),
                                store: store
                            )
                        )
                        .contextMenu {
                            Button {
                                isShowingGroupManager = true
                            } label: {
                                Label("管理分组...", systemImage: "folder.badge.gearshape")
                            }
                            Divider()
                            Button(role: .destructive) {
                                deletingGroup = group
                            } label: {
                                Label("删除分组", systemImage: "trash")
                            }
                        }
                    }

                    let ungroupedCount = store.activeCount(for: .ungrouped)
                    if ungroupedCount > 0 || store.activeGroupFilter == .ungrouped {
                        let isSelected = store.activeGroupFilter == .ungrouped
                        let isDropTargeted = dropTargetedGroupFilter == .ungrouped
                        Button {
                            HapticFeedback.perform(.alignment)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                store.activeGroupFilter = isSelected ? .all : .ungrouped
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text("未分组")
                                    .font(settings.font(size: 12.5, weight: (isSelected || isDropTargeted) ? .semibold : .medium, minSize: 11.5, maxSize: 15.5))
                                    .foregroundStyle((isSelected || isDropTargeted) ? settings.accentColor : .secondary)

                                if ungroupedCount > 0 {
                                    Text("\(ungroupedCount)")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle((isSelected || isDropTargeted) ? settings.accentColor : .secondary)
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            (isSelected || isDropTargeted)
                                ? .regular.tint(settings.accentColor.opacity(isDropTargeted ? 0.38 : 0.24)).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(settings.accentColor.opacity(isDropTargeted ? 0.85 : 0), lineWidth: 1.5)
                        )
                        .scaleEffect(isDropTargeted ? 1.07 : 1.0)
                        .animation(.spring(response: 0.20, dampingFraction: 0.78), value: isDropTargeted)
                        .onDrop(
                            of: [.ohMyTodoItem],
                            delegate: SharedGroupDropDelegate(
                                targetGroupID: nil,
                                acceptsGroupReorder: false,
                                acceptsTodoDrop: true,
                                draggingGroupID: $draggingGroupID,
                                dropTargetedFilter: $dropTargetedGroupFilter,
                                targetFilter: .ungrouped,
                                store: store
                            )
                        )
                    }
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 2)
            }
            .scrollEdgeEffectStyle(.soft, for: .leading)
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

    private var rowTypography: IOSTodoRowTypography {
        let iconSize = min(max(24 * settings.fontScale, 20), 30)
        return IOSTodoRowTypography(
            titleFont: settings.font(size: 16, weight: .medium),
            pillFont: settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15),
            completedFont: settings.font(size: 12, weight: .regular, minSize: 11, maxSize: 14.5),
            metaFont: settings.font(size: 11.5, weight: .regular, minSize: 10.5, maxSize: 14),
            groupBadgeFont: settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14.5),
            checkboxIconSize: iconSize,
            checkboxFrameSize: max(44, iconSize + 16)
        )
    }

    private var mainListArea: some View {
        let filteredActive = store.displayedActiveItems
        let filteredCompleted = store.displayedCompletedItems
        let isUnfilteredAll = store.activeFilter == .all
            && store.activeGroupFilter == .all
            && trimmedSearchQuery.isEmpty
        let typography = rowTypography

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
                    if let banner = store.completionBanner {
                        allDoneBanner(banner)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    } else if store.groupingMode == .byGroup && store.activeGroupFilter == .all && !filteredActive.isEmpty {
                        groupedSections(typography: typography)
                    } else if isUnfilteredAll && !filteredActive.isEmpty {
                        tieredSections(typography: typography)
                    } else if !filteredActive.isEmpty {
                        ForEach(filteredActive) { item in
                            todoListRow(item, typography: typography)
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
                                todoListRow(item, typography: typography)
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
                    await store.syncOrReconnectICloud()
                }
            }
            .onAppear {
                if let pendingSelection = store.selectedTodoID {
                    revealAndHighlightTodo(id: pendingSelection, proxy: scrollProxy)
                }
            }
            .onChange(of: store.selectedTodoID) { _, newID in
                if let newID {
                    revealAndHighlightTodo(id: newID, proxy: scrollProxy)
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

    private func revealAndHighlightTodo(id: UUID, proxy: ScrollViewProxy) {
        guard let target = store.items.first(where: { $0.id == id }) else {
            store.selectedTodoID = nil
            return
        }

        let isCurrentlyDisplayed = store.displayedActiveItems.contains(where: { $0.id == id })
            || store.displayedCompletedItems.contains(where: { $0.id == id })
        if !isCurrentlyDisplayed {
            store.searchQuery = ""
            store.isSearchVisible = false
            store.activeFilter = .all
            store.activeGroupFilter = .all
        }

        if target.isCompleted {
            isCompletedExpanded = true
        }

        if store.groupingMode == .byGroup && store.activeGroupFilter == .all {
            let sectionID: String = if let validGroup = store.group(for: target.groupID) {
                "group-\(validGroup.id.uuidString)"
            } else {
                "group-ungrouped"
            }
            collapsedGroupSectionIDs.remove(sectionID)
        }

        store.selectedTodoID = nil
        highlightedTodoID = id
        highlightResetTask?.cancel()
        highlightResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                highlightedTodoID = nil
            }
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func tieredSections(typography: IOSTodoRowTypography) -> some View {
        let tiers = store.displayedTimeTiers
        let showHeaders = tiers.count > 1

        ForEach(tiers) { tier in
            let dotColor: Color = switch tier.id {
            case "overdue": .red
            case "today": .orange
            case "upcoming": settings.accentColor
            default: .secondary
            }

            if showHeaders {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor.opacity(tier.id == "undated" ? 0.65 : 0.90))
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
                todoListRow(item, typography: typography)
            }
        }
    }

    @ViewBuilder
    private func groupedSections(typography: IOSTodoRowTypography) -> some View {
        let sections = store.displayedGroupSections

        ForEach(sections) { section in
            let isCollapsed = collapsedGroupSectionIDs.contains(section.id)
            let isDropTargeted = dropTargetedSectionID == section.id
            let sectionTint = section.color?.color ?? settings.accentColor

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
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)

                    Circle()
                        .fill((section.color?.color ?? .secondary).opacity(section.color == nil ? 0.65 : 0.92))
                        .frame(width: 7, height: 7)

                    Text("\(section.title) · \(section.items.count)")
                        .font(settings.font(size: 13, weight: .semibold, minSize: 12, maxSize: 15.5))
                        .foregroundStyle(section.color?.color ?? .secondary)
                        .monospacedDigit()

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, isDropTargeted ? 10 : 0)
                .padding(.vertical, isDropTargeted ? 6 : 0)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isDropTargeted ? sectionTint.opacity(0.14) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isDropTargeted ? sectionTint.opacity(0.65) : Color.clear, lineWidth: 1.2)
                )
                .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isDropTargeted)
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
            .onDrop(
                of: [.ohMyTodoItem],
                delegate: SharedGroupDropDelegate(
                    targetGroupID: section.groupID,
                    acceptsGroupReorder: false,
                    acceptsTodoDrop: true,
                    draggingGroupID: $draggingGroupID,
                    dropTargetedSectionID: $dropTargetedSectionID,
                    targetSectionID: section.id,
                    store: store
                )
            )

            if !isCollapsed {
                ForEach(section.items) { item in
                    todoListRow(item, typography: typography)
                }
            }
        }
    }

    private func todoListRow(_ item: TodoItem, typography: IOSTodoRowTypography) -> some View {
        let currentNow = store.now
        let visualState = TodoSorter.visualState(for: item, now: currentNow, todayEnd: store.cachedTodayEnd)
        let isUrgentSoon: Bool = {
            guard !item.isCompleted, let reminderDate = item.reminderDate else { return false }
            let diff = reminderDate.timeIntervalSince(currentNow)
            return diff > 0 && diff <= 3600
        }()
        let activeGroup = (store.activeGroupFilter == .all && store.groupingMode != .byGroup)
            ? store.group(for: item.groupID)
            : nil

        let reminderText: String? = (!item.isCompleted && item.reminderDate != nil)
            ? TodoSorter.formatRelativeReminder(item.reminderDate!, now: currentNow, language: settings.language)
            : nil
        let completedText: String? = (item.isCompleted && item.completedAt != nil)
            ? TodoSorter.formatCompletedAt(item.completedAt!, now: currentNow, language: settings.language)
            : nil
        let originalReminderText: String? = (item.isCompleted && item.reminderDate != nil)
            ? settings.language.text("· 原提醒 %@", TodoSorter.formatReminderDate(item.reminderDate!, now: currentNow, language: settings.language))
            : nil

        return IOSTodoRowView(
            language: settings.language,
            item: item,
            group: activeGroup,
            visualState: visualState,
            isHighlighted: highlightedTodoID == item.id,
            isUrgentSoon: isUrgentSoon,
            reminderText: reminderText,
            completedText: completedText,
            originalReminderText: originalReminderText,
            accentColor: settings.accentColor,
            typography: typography,
            availableGroups: store.groups,
            onToggle: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    store.toggleCompletion(id: item.id)
                }
            },
            onEdit: {
                editingSelection = TodoSheetSelection(id: item.id)
            },
            onPickDate: {
                datePickingSelection = TodoSheetSelection(id: item.id)
            },
            onSnooze: {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    store.snooze(id: item.id, minutes: 10)
                }
            },
            onClearReminder: {
                store.updateReminder(id: item.id, date: nil)
            },
            onAssignGroup: { groupID in
                store.assignGroup(todoID: item.id, groupID: groupID)
            },
            onDelete: {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    store.deleteTodo(id: item.id)
                }
            }
        )
        .equatable()
        .onDrag({
            TodoDragPayload.todoItemProvider(for: item.id)
        }, preview: {
            iosTodoDragPreview(for: item)
        })
        .id(item.id)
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
            .accessibilityLabel(item.isCompleted ? settings.language.text("未完成") : settings.language.text("完成"))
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

    private func iosTodoDragPreview(for item: TodoItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(settings.accentColor)

            Text(item.title)
                .font(settings.font(size: 14, weight: .medium, minSize: 12, maxSize: 16.5))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 260, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(settings.accentColor.opacity(0.38), lineWidth: 1)
        )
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
                    Text(settings.language.text("已完成 · %lld", count))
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

            if store.groups.isEmpty {
                Button {
                    HapticFeedback.perform(.alignment)
                    isShowingGroupManager = true
                } label: {
                    Label("创建待办分组", systemImage: "folder.badge.plus")
                        .font(settings.font(size: 13.5, weight: .medium, minSize: 12, maxSize: 16))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var filteredEmptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: !trimmedSearchQuery.isEmpty ? "magnifyingglass" : "tray")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.secondary)

            Text(!trimmedSearchQuery.isEmpty ? settings.language.text("未找到匹配「%@」的待办", trimmedSearchQuery) : settings.language.text("当前筛选下没有待办"))
                .font(settings.font(size: 15, weight: .medium, minSize: 13.5, maxSize: 18))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(!trimmedSearchQuery.isEmpty ? settings.language.text("清除搜索") : settings.language.text("查看全部")) {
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
    }

    private func allDoneBanner(_ banner: TodoCompletionBanner) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(settings.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title)
                    .font(settings.font(size: 15.5, weight: .semibold, minSize: 14, maxSize: 18.5))
                Text(banner.subtitle)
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

    private var bottomOverlay: some View {
        VStack(spacing: 10) {
            IOSUndoToastView(store: store, settings: settings)
            IOSQuickAddBar(store: store, settings: settings)
        }
    }
}

private struct IOSProgressRingButton: View {
    let store: TodoStore
    let accentColor: Color

    var body: some View {
        let todayTotal = store.todayCount + store.completedTodayCount
        let progress: Double = todayTotal > 0 ? Double(store.completedTodayCount) / Double(todayTotal) : 0

        Button {
            guard !store.items.isEmpty else { return }
            HapticFeedback.perform(.alignment)
            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                store.activeFilter = store.activeFilter == .today ? .all : .today
            }
        } label: {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.14), lineWidth: 2.5)

                if todayTotal > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            accentColor,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: progress)
                }

                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(accentColor)
            }
            .frame(width: 26, height: 26)
        }
        .disabled(store.items.isEmpty)
        .accessibilityLabel("今日进度")
    }
}

private struct IOSSyncStatusButton: View {
    let store: TodoStore

    var body: some View {
        Button {
            HapticFeedback.perform(.alignment)
            Task {
                await store.syncOrReconnectICloud()
            }
        } label: {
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
        .accessibilityLabel("同步 iCloud")
    }
}

struct IOSUndoToastView: View {
    let store: TodoStore
    let settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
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
                                    store.undoLastAction()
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
                            .accessibilityLabel("关闭撤销提示")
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
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: store.undoBannerMessage != nil)
    }
}
