import SwiftUI

/// Thumb-friendly iOS 26 Liquid Glass quick-add bar with natural-language time detection and one-tap presets.
struct IOSQuickAddBar: View {
    @Bindable var store: TodoStore
    let settings: AppSettings

    @State private var draftTitle: String = ""
    @State private var draftReminderDate: Date?
    @State private var selectedPresetID: String?
    @State private var dismissedSmartPhrase: String?
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isTitleFocused: Bool
    @Namespace private var quickAddNamespace

    private var canSubmit: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickPresets: [ReminderPreset] {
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
    }

    private var smartParseResult: SmartDateParseResult? {
        guard draftReminderDate == nil else { return nil }
        guard let result = SmartDateParser.parse(draftTitle, now: store.now) else { return nil }
        if result.matchedPhrase == dismissedSmartPhrase {
            return nil
        }
        return result
    }

    private var shouldShowPresetStrip: Bool {
        isTitleFocused || canSubmit || draftReminderDate != nil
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

                        if let draftReminderDate {
                            reminderChip(
                                symbol: "bell.fill",
                                text: TodoSorter.formatReminderDate(draftReminderDate, now: store.now),
                                onTap: { isShowingDatePicker = true },
                                onClear: {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                        self.draftReminderDate = nil
                                        self.selectedPresetID = nil
                                    }
                                }
                            )
                        } else if let smart = smartParseResult {
                            reminderChip(
                                symbol: "sparkles",
                                text: TodoSorter.formatReminderDate(smart.reminderDate, now: store.now),
                                onTap: {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                        draftReminderDate = smart.reminderDate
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

    private var presetStrip: some View {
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
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isSelected ? "bell.fill" : "clock")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isSelected ? settings.accentColor : Color.secondary)
                            Text(preset.label)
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
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func reminderChip(
        symbol: String,
        text: String,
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
                }
            }
            .buttonStyle(.plain)

            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(settings.accentColor)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(settings.accentColor.opacity(0.16))
        )
        .transition(.scale(scale: 0.9).combined(with: .opacity))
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
            if store.addTodo(title: finalTitle, reminderDate: finalReminderDate) != nil {
                HapticFeedback.perform(.alignment)
                draftTitle = ""
                draftReminderDate = nil
                selectedPresetID = nil
                dismissedSmartPhrase = nil
            }
        }
    }
}
