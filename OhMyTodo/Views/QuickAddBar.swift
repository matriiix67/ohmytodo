import SwiftUI

/// Floating macOS 26 Liquid Glass quick-add bar with one-tap reminder presets.
struct QuickAddBar: View {
    @Bindable var store: TodoStore
    let settings: AppSettings

    @State private var draftTitle: String = ""
    @State private var draftReminderDate: Date?
    @State private var selectedPresetID: String?
    @State private var isShowingDatePicker: Bool = false
    @FocusState private var isTitleFocused: Bool

    private var canSubmit: Bool {
        !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickPresets: [ReminderPreset] {
        Array(TodoSorter.presetDates(now: store.now).prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isTitleFocused || canSubmit ? settings.accentColor : Color.secondary)
                        .animation(.easeOut(duration: 0.16), value: isTitleFocused || canSubmit)

                    TextField("添加待办，按回车快速创建...", text: $draftTitle)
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
            }

            // One-click quick-time preset pills + custom picker pill
            GlassEffectContainer(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickPresets) { preset in
                            let isSelected = selectedPresetID == preset.id
                            Button {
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
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .onAppear {
            isTitleFocused = true
        }
        .onChange(of: store.focusQuickAddToken) { _, _ in
            isTitleFocused = true
        }
    }

    private func submit() {
        guard canSubmit else { return }
        var effectiveReminderDate = draftReminderDate
        if selectedPresetID == "1h" {
            effectiveReminderDate = TodoSorter.presetDates(now: Date())
                .first(where: { $0.id == "1h" })?.date ?? draftReminderDate
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            store.addTodo(title: draftTitle, reminderDate: effectiveReminderDate)
            draftTitle = ""
            draftReminderDate = nil
            selectedPresetID = nil
        }
        isTitleFocused = true
    }
}
