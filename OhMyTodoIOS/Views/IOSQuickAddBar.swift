import SwiftUI

struct IOSQuickAddBar: View {
    @Bindable var store: TodoStore
    let settings: AppSettings

    @State private var draftTitle: String = ""
    @State private var draftReminderDate: Date?
    @State private var draftGroupID: UUID?
    @State private var selectedPresetID: String?
    @State private var cachedSmartResult: SmartDateParseResult?
    @State private var dismissedSmartPhrase: String?
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isTitleFocused: Bool
    @Namespace private var quickAddNamespace

    private var canSubmit: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var activeSmartResult: SmartDateParseResult? {
        guard draftReminderDate == nil, let cachedSmartResult else { return nil }
        if cachedSmartResult.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return cachedSmartResult
    }

    private var shouldShowPresetStrip: Bool {
        isTitleFocused || canSubmit || draftReminderDate != nil || activeSmartResult != nil
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if shouldShowPresetStrip {
                    presetStrip
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(isTitleFocused || canSubmit ? settings.accentColor : Color.secondary)

                        TextField("添加待办，如「明天 14:30 开会」...", text: $draftTitle)
                            .font(settings.font(size: 16, weight: .regular))
                            .submitLabel(.done)
                            .focused($isTitleFocused)
                            .onSubmit {
                                submit()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(
                        .regular.interactive(),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .glassEffectID("quickAddInput", in: quickAddNamespace)

                    Button {
                        submit()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(canSubmit ? Color.white : Color.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        canSubmit
                            ? .regular.tint(settings.accentColor).interactive()
                            : .regular.interactive(),
                        in: .circle
                    )
                    .glassEffectID("quickAddSubmit", in: quickAddNamespace)
                    .disabled(!canSubmit)
                    .accessibilityLabel("添加待办")
                }
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: shouldShowPresetStrip)
        .sheet(isPresented: $isShowingDatePicker) {
            IOSDatePickerSheet(
                currentDate: draftReminderDate,
                now: store.now,
                settings: settings
            ) { selected in
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    draftReminderDate = selected
                    selectedPresetID = nil
                }
            }
        }
        .onAppear {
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
    }

    private var presetStrip: some View {
        let presets: [ReminderPreset] = {
            var seenDates: Set<TimeInterval> = []
            var unique: [ReminderPreset] = []
            for preset in TodoSorter.presetDates(now: store.now) {
                let key = preset.date.timeIntervalSinceReferenceDate
                if seenDates.insert(key).inserted {
                    unique.append(preset)
                }
                if unique.count == 2 {
                    break
                }
            }
            return unique
        }()

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let draftReminderDate {
                    reminderChip(
                        symbol: "bell.fill",
                        text: TodoSorter.formatReminderDate(draftReminderDate, now: store.now, language: settings.language),
                        clearAccessibilityLabel: settings.language.text("清除提醒时间"),
                        onTap: { isShowingDatePicker = true },
                        onClear: {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                self.draftReminderDate = nil
                                self.selectedPresetID = nil
                            }
                        }
                    )
                } else if let smart = activeSmartResult {
                    reminderChip(
                        symbol: "sparkles",
                        text: TodoSorter.formatReminderDate(smart.reminderDate, now: store.now, language: settings.language),
                        clearAccessibilityLabel: settings.language.text("忽略智能时间识别"),
                        onTap: {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                draftTitle = smart.cleanedTitle
                                draftReminderDate = smart.reminderDate
                                cachedSmartResult = nil
                                selectedPresetID = nil
                            }
                        },
                        onClear: {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                                dismissedSmartPhrase = smart.matchedPhrase
                            }
                        }
                    )
                }

                ForEach(presets) { preset in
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
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isSelected ? "bell.fill" : "clock")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isSelected ? settings.accentColor : Color.secondary)
                            Text(LocalizedStringKey(preset.label))
                                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(isSelected ? settings.accentColor : Color.primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isSelected
                            ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                    .glassEffectID("preset-\(preset.id)", in: quickAddNamespace)
                    .glassEffectTransition(.materialize)
                }

                let isCustomSelected = draftReminderDate != nil && selectedPresetID == nil
                Button {
                    isShowingDatePicker = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isCustomSelected ? settings.accentColor : Color.secondary)
                        Text("自定义...")
                            .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                            .foregroundStyle(isCustomSelected ? settings.accentColor : Color.primary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    isCustomSelected
                        ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                        : .regular.interactive(),
                    in: .capsule
                )
                .glassEffectID("preset-custom", in: quickAddNamespace)
                .glassEffectTransition(.materialize)

                if !store.groups.isEmpty {
                    let selectedGroup = store.group(for: draftGroupID)
                    Menu {
                        Button {
                            draftGroupID = nil
                        } label: {
                            if draftGroupID == nil {
                                Label("未分组", systemImage: "checkmark")
                            } else {
                                Text("未分组")
                            }
                        }
                        Divider()
                        ForEach(store.groups) { group in
                            Button {
                                draftGroupID = group.id
                            } label: {
                                if draftGroupID == group.id {
                                    Label(group.name, systemImage: "checkmark")
                                } else {
                                    Text(group.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(selectedGroup?.color.color ?? .secondary.opacity(0.6))
                                .frame(width: 7, height: 7)
                            Text(selectedGroup?.name ?? settings.language.text("未分组"))
                                .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                .foregroundStyle(selectedGroup?.color.color ?? .primary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        selectedGroup != nil
                            ? .regular.tint((selectedGroup?.color.color ?? settings.accentColor).opacity(0.22)).interactive()
                            : .regular.interactive(),
                        in: .capsule
                    )
                    .glassEffectID("preset-group", in: quickAddNamespace)
                    .glassEffectTransition(.materialize)
                }

                if isTitleFocused {
                    Button {
                        isTitleFocused = false
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("preset-keyboard", in: quickAddNamespace)
                    .glassEffectTransition(.materialize)
                    .accessibilityLabel("收起键盘")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func reminderChip(
        symbol: String,
        text: String,
        clearAccessibilityLabel: String,
        onTap: @escaping () -> Void,
        onClear: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Button(action: onTap) {
                HStack(spacing: 3) {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(text)
                        .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .buttonStyle(.plain)

            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(clearAccessibilityLabel)
        }
        .foregroundStyle(settings.accentColor)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .glassEffect(.regular.tint(settings.accentColor.opacity(0.24)).interactive(), in: .capsule)
        .glassEffectID("active-reminder-chip", in: quickAddNamespace)
        .glassEffectTransition(.materialize)
        .fixedSize(horizontal: true, vertical: false)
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
        } else if let smart = activeSmartResult {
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
            }
        }
    }
}
