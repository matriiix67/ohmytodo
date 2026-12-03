import SwiftUI

/// Floating macOS 26 Liquid Glass quick-add bar with natural-language time detection and one-tap presets.
struct QuickAddBar: View {
    @Bindable var store: TodoStore
    let settings: AppSettings

    @State private var draftTitle: String = ""
    @State private var draftReminderDate: Date?
    @State private var draftGroupID: UUID?
    @State private var selectedPresetID: String?
    @State private var dismissedSmartPhrase: String?
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isTitleFocused: Bool

    private var canSubmit: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickPresets: [ReminderPreset] {
        Array(TodoSorter.presetDates(now: store.now).prefix(3))
    }

    private var smartParseResult: SmartDateParseResult? {
        guard draftReminderDate == nil else { return nil }
        guard let result = SmartDateParser.parse(draftTitle, now: store.now) else { return nil }
        if result.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return result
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
                            draftTitle = ""
                            draftReminderDate = nil
                            selectedPresetID = nil
                            dismissedSmartPhrase = nil
                            return .handled
                        }

                    if let draftReminderDate {
                        HStack(spacing: 5) {
                            Button {
                                isShowingDatePicker.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "bell.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(TodoSorter.formatReminderDate(draftReminderDate, now: store.now))
                                        .font(settings.font(size: 13, weight: .medium, minSize: 11.5, maxSize: 15))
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
                                Text(TodoSorter.formatReminderDate(smart.reminderDate, now: store.now))
                                    .font(settings.font(size: 13, weight: .medium, minSize: 11.5, maxSize: 15))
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
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12.5, weight: .bold))
                            Text("添加")
                                .font(settings.font(size: 14, weight: .semibold, minSize: 12.5, maxSize: 17))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1.0 : 0.48)
                    .scaleEffect(canSubmit ? 1.0 : 0.96)
                    .animation(.spring(response: 0.24, dampingFraction: 0.8), value: canSubmit)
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

            // One-click quick-time preset pills + custom picker pill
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
                                    Text(preset.label)
                                        .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                        .foregroundStyle(isSelected ? settings.accentColor : Color.primary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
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
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(isCustomSelected ? settings.accentColor : Color.secondary)
                                Text("自定义...")
                                    .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                    .foregroundStyle(isCustomSelected ? settings.accentColor : Color.primary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            isCustomSelected
                                ? .regular.tint(settings.accentColor.opacity(0.24)).interactive()
                                : .regular.interactive(),
                            in: .capsule
                        )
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

                        if !store.groups.isEmpty {
                            let selectedGroup = store.group(for: draftGroupID)
                            Menu {
                                Button {
                                    draftGroupID = nil
                                } label: {
                                    Label("未分组", systemImage: draftGroupID == nil ? "checkmark" : "tray")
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
                                    Text(selectedGroup?.name ?? "未分组")
                                        .font(settings.font(size: 12.5, weight: .medium, minSize: 11.5, maxSize: 15))
                                        .foregroundStyle(selectedGroup?.color.color ?? .secondary)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                            }
                            .menuStyle(.borderlessButton)
                            .buttonStyle(.plain)
                            .glassEffect(
                                selectedGroup != nil
                                    ? .regular.tint((selectedGroup?.color.color ?? settings.accentColor).opacity(0.20)).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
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
                dismissedSmartPhrase = nil
            } else if let dismissedSmartPhrase,
                      SmartDateParser.parse(newValue, now: store.now)?.matchedPhrase != dismissedSmartPhrase {
                self.dismissedSmartPhrase = nil
            }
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
                dismissedSmartPhrase = nil
            }
        }
        isTitleFocused = true
    }
}
