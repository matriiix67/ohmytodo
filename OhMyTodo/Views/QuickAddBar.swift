import SwiftUI

struct QuickAddBar: View {
    @Bindable var store: TodoStore
    let settings: AppSettings
    var onManageGroups: (() -> Void)? = nil
    var onMoveFocusToList: ((Int) -> Void)? = nil

    @State private var draftTitle: String = ""
    @State private var draftReminderDate: Date?
    @State private var draftGroupID: UUID?
    @State private var selectedPresetID: String?
    @State private var cachedSmartResult: SmartDateParseResult?
    @State private var dismissedSmartPhrase: String?
    @State private var isShowingDatePicker: Bool = false
    @State private var isShowingGroupPicker: Bool = false
    @FocusState private var isTitleFocused: Bool

    private var canSubmit: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickPresets: [ReminderPreset] {
        Array(TodoSorter.presetDates(now: store.now).prefix(2))
    }

    private var shouldShowQuickOptions: Bool {
        canSubmit || draftReminderDate != nil || isShowingDatePicker || isShowingGroupPicker
    }

    private var smartParseResult: SmartDateParseResult? {
        guard draftReminderDate == nil, let cachedSmartResult else { return nil }
        if cachedSmartResult.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return cachedSmartResult
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isTitleFocused || canSubmit ? settings.accentColor : Color.secondary)
                        .animation(.easeOut(duration: 0.16), value: isTitleFocused || canSubmit)

                    TextField("添加待办，试试「明天 14:30 开会」...", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(settings.font(size: 16, weight: .regular))
                        .focused($isTitleFocused)
                        .onSubmit {
                            submit()
                        }
                        .onKeyPress(.escape) {
                            let hasDraftState = canSubmit
                                || draftReminderDate != nil
                                || isShowingDatePicker
                                || isShowingGroupPicker
                            draftTitle = ""
                            draftReminderDate = nil
                            selectedPresetID = nil
                            cachedSmartResult = nil
                            dismissedSmartPhrase = nil
                            isShowingDatePicker = false
                            isShowingGroupPicker = false
                            if !hasDraftState {
                                isTitleFocused = false
                                onMoveFocusToList?(1)
                            }
                            return .handled
                        }
                        .onKeyPress(.downArrow) {
                            guard draftTitle.isEmpty,
                                  !isShowingDatePicker,
                                  !isShowingGroupPicker,
                                  let onMoveFocusToList
                            else {
                                return .ignored
                            }
                            isTitleFocused = false
                            onMoveFocusToList(1)
                            return .handled
                        }
                        .onKeyPress(.upArrow) {
                            guard draftTitle.isEmpty,
                                  !isShowingDatePicker,
                                  !isShowingGroupPicker,
                                  let onMoveFocusToList
                            else {
                                return .ignored
                            }
                            isTitleFocused = false
                            onMoveFocusToList(-1)
                            return .handled
                        }

                    HStack(spacing: 6) {
                        if let draftReminderDate {
                            HStack(spacing: 5) {
                                Button {
                                    isShowingDatePicker.toggle()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "bell.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text(TodoSorter.formatReminderDate(draftReminderDate, now: store.now, language: settings.language))
                                            .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 14.5))
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        self.draftReminderDate = nil
                                        self.selectedPresetID = nil
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("清除预设提醒")
                            }
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .glassEffect(.regular.tint(settings.accentColor.opacity(0.18)).interactive(), in: .capsule)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                        } else if let smart = smartParseResult {
                            HStack(spacing: 5) {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(TodoSorter.formatReminderDate(smart.reminderDate, now: store.now, language: settings.language))
                                        .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 14.5))
                                        .lineLimit(1)
                                }

                                Button {
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                                        dismissedSmartPhrase = smart.matchedPhrase
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("仅保留纯文本，不自动设提醒")
                            }
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .glassEffect(.regular.tint(settings.accentColor.opacity(0.16)).interactive(), in: .capsule)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                        } else {
                            Button {
                                isShowingDatePicker.toggle()
                            } label: {
                                Image(systemName: "calendar.badge.plus")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(isShowingDatePicker ? settings.accentColor : .secondary)
                                    .frame(width: 26, height: 26)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("设定提醒时间")
                        }

                        if canSubmit {
                            Button {
                                submit()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 12, weight: .bold))
                                    Text("添加")
                                        .font(settings.font(size: 13.5, weight: .semibold, minSize: 12, maxSize: 16.5))
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.glassProminent)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .popover(isPresented: $isShowingDatePicker, arrowEdge: .bottom) {
                        DatePickerPopover(
                            currentDate: draftReminderDate,
                            now: store.now,
                            settings: settings
                        ) { selected in
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                draftReminderDate = selected
                                selectedPresetID = nil
                            }
                            isTitleFocused = true
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.vertical, 10)
                .glassEffect(
                    .regular.interactive(),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            settings.accentColor.opacity(isTitleFocused ? 0.48 : 0.0),
                            lineWidth: 1.1
                        )
                        .animation(.easeOut(duration: 0.18), value: isTitleFocused)
                )
            }

            if shouldShowQuickOptions {
                GlassEffectContainer(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickPresets) { preset in
                                let isSelected = selectedPresetID == preset.id
                                Button {
                                    HapticFeedback.perform(.alignment)
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        if isSelected {
                                            draftReminderDate = nil
                                            selectedPresetID = nil
                                        } else {
                                            let livePresetDate = TodoSorter.presetDates(now: Date())
                                                .first(where: { $0.id == preset.id })?.date ?? preset.date
                                            draftReminderDate = livePresetDate
                                            selectedPresetID = preset.id
                                        }
                                        isTitleFocused = true
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isSelected ? "bell.fill" : "clock")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(isSelected ? settings.accentColor : Color.secondary)
                                        Text(LocalizedStringKey(preset.label))
                                            .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                                            .foregroundStyle(isSelected ? settings.accentColor : Color.primary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(
                                    isSelected
                                        ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                                        : .regular.interactive(),
                                    in: .capsule
                                )
                            }

                            let isCustomSelected = draftReminderDate != nil && selectedPresetID == nil
                            Button {
                                isShowingDatePicker.toggle()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "calendar.badge.plus")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isCustomSelected ? settings.accentColor : Color.secondary)
                                    Text("自定义...")
                                        .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                                        .foregroundStyle(isCustomSelected ? settings.accentColor : Color.primary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(
                                isCustomSelected
                                    ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )

                            if !store.groups.isEmpty {
                                let selectedGroup = store.group(for: draftGroupID)
                                Button {
                                    isShowingGroupPicker.toggle()
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(selectedGroup?.color.color ?? .secondary.opacity(0.6))
                                            .frame(width: 7, height: 7)
                                        Text(selectedGroup?.name ?? settings.language.text("未分组"))
                                            .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                                            .foregroundStyle(selectedGroup?.color.color ?? .secondary)
                                            .lineLimit(1)
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(
                                    selectedGroup != nil
                                        ? .regular.tint((selectedGroup?.color.color ?? settings.accentColor).opacity(0.20)).interactive()
                                        : .regular.interactive(),
                                    in: .capsule
                                )
                                .popover(isPresented: $isShowingGroupPicker, arrowEdge: .bottom) {
                                    TodoGroupPickerPopover(
                                        groups: store.groups,
                                        selectedGroupID: draftGroupID,
                                        settings: settings,
                                        onSelect: { groupID in
                                            draftGroupID = groupID
                                            isShowingGroupPicker = false
                                            isTitleFocused = true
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
                        .padding(.vertical, 1)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.85), value: shouldShowQuickOptions)
        .animation(.spring(response: 0.22, dampingFraction: 0.84), value: canSubmit)
        .onAppear {
            isTitleFocused = true
            draftGroupID = store.defaultNewTodoGroupID
        }
        .onChange(of: store.activeGroupFilter) { _, _ in
            draftGroupID = store.defaultNewTodoGroupID
        }
        .onChange(of: store.groups) { _, _ in
            if let draftGroupID, store.group(for: draftGroupID) == nil {
                self.draftGroupID = store.defaultNewTodoGroupID
            }
        }
        .onChange(of: store.focusQuickAddToken) { _, _ in
            isTitleFocused = true
        }
        .onChange(of: draftTitle) { _, newValue in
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
            let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            cachedSmartResult = SmartDateParser.parse(draftTitle, now: newNow)
        }
    }

    private func submit() {
        guard canSubmit else { return }

        let finalTitle: String
        let finalReminderDate: Date?

        if let manualDate = draftReminderDate {
            finalTitle = draftTitle
            if selectedPresetID == "1h" {
                finalReminderDate = TodoSorter.presetDates(now: Date())
                    .first(where: { $0.id == "1h" })?.date ?? manualDate
            } else {
                finalReminderDate = manualDate
            }
        } else if let smart = smartParseResult {
            let freshSmart = SmartDateParser.parse(draftTitle, now: Date()) ?? smart
            finalTitle = freshSmart.cleanedTitle
            finalReminderDate = freshSmart.reminderDate
        } else {
            finalTitle = draftTitle
            finalReminderDate = nil
        }

        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            if store.addTodo(title: finalTitle, reminderDate: finalReminderDate, groupID: draftGroupID) != nil {
                HapticFeedback.perform(.alignment)
                draftTitle = ""
                draftReminderDate = nil
                draftGroupID = store.defaultNewTodoGroupID
                selectedPresetID = nil
                cachedSmartResult = nil
                dismissedSmartPhrase = nil
                isShowingDatePicker = false
                isShowingGroupPicker = false
            }
        }
        isTitleFocused = true
    }
}

struct TodoGroupPickerPopover: View {
    let groups: [TodoGroup]
    let selectedGroupID: UUID?
    let settings: AppSettings
    let onSelect: (UUID?) -> Void
    let onManageGroups: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            groupOptionButton(
                title: settings.language.text("未分组"),
                color: nil,
                isSelected: selectedGroupID == nil
            ) {
                onSelect(nil)
            }

            Divider()
                .padding(.vertical, 2)

            ForEach(groups) { group in
                groupOptionButton(
                    title: group.name,
                    color: group.color.color,
                    isSelected: selectedGroupID == group.id
                ) {
                    onSelect(group.id)
                }
            }

            if let onManageGroups {
                Divider()
                    .padding(.vertical, 2)

                Button {
                    onManageGroups()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.gearshape")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("管理分组...")
                            .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .frame(minWidth: 170)
        .environment(\.locale, settings.language.locale)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
    }

    private func groupOptionButton(
        title: String,
        color: Color?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let color {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                } else {
                    Image(systemName: "tray")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 8)
                }

                Text(title)
                    .font(settings.font(size: 13, weight: isSelected ? .semibold : .regular, minSize: 12, maxSize: 15.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 10)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(color ?? settings.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? (color ?? settings.accentColor).opacity(0.14) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
