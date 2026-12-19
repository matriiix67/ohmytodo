import SwiftUI
import UniformTypeIdentifiers

struct IOSGroupManagerSheet: View {
    @Bindable var store: TodoStore
    let settings: AppSettings

    @Environment(\.dismiss) private var dismiss
    @State private var newGroupName: String = ""
    @State private var newGroupColor: TodoGroupColor = .blue
    @State private var editingGroupID: UUID?
    @State private var editingName: String = ""
    @State private var editingColor: TodoGroupColor = .blue
    @State private var deletingGroup: TodoGroup?
    @State private var draggingGroupID: UUID?
    @FocusState private var isNewNameFocused: Bool

    private var canCreateGroup: Bool {
        !newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGlassBackdrop(
                    accentTheme: settings.accentTheme,
                    style: settings.glassStyle,
                    showBaseCanvas: false
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        createGroupSection
                        existingGroupsSection
                    }
                    .padding(16)
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
                .safeAreaInset(edge: .bottom) {
                    IOSUndoToastView(store: store, settings: settings)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
            }
            .navigationTitle("管理分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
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
        }
        .environment(\.locale, settings.language.locale)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var createGroupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("新建分组")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(newGroupColor.color)
                        .frame(width: 12, height: 12)

                    TextField("分组名称，如「工作」「生活」...", text: $newGroupName)
                        .font(settings.font(size: 15.5, weight: .regular))
                        .submitLabel(.done)
                        .focused($isNewNameFocused)
                        .onSubmit {
                            createGroup()
                        }

                    Button("创建") {
                        createGroup()
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(!canCreateGroup)
                }

                colorPickerRow(selection: $newGroupColor)
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: isNewNameFocused,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    private var existingGroupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("已有分组")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if store.groups.count > 1 {
                    Text("长按拖动排序")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                }

                Text(settings.language.text("%lld 个", store.groups.count))
                    .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            if store.groups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text("还没有自定义分组，可在上方创建一个")
                        .font(settings.font(size: 13.5, weight: .regular))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .glassCardSurface(
                    isHovering: false,
                    isSelected: false,
                    isOverdue: false,
                    isCompleted: false,
                    accentColor: settings.accentColor
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(store.groups) { group in
                        groupRow(group)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func groupRow(_ group: TodoGroup) -> some View {
        let isEditing = editingGroupID == group.id
        let itemCount = store.activeCount(for: .group(group.id))

        VStack(alignment: .leading, spacing: 12) {
            if isEditing {
                HStack(spacing: 8) {
                    Circle()
                        .fill(editingColor.color)
                        .frame(width: 11, height: 11)

                    TextField("分组名称", text: $editingName)
                        .font(settings.font(size: 15, weight: .medium))
                        .submitLabel(.done)
                        .onSubmit {
                            commitEdit(for: group.id)
                        }

                    Button("保存") {
                        commitEdit(for: group.id)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(editingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("取消") {
                        editingGroupID = nil
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }

                colorPickerRow(selection: $editingColor)
            } else {
                HStack(spacing: 10) {
                    if store.groups.count > 1 {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }

                    Circle()
                        .fill(group.color.color)
                        .frame(width: 11, height: 11)

                    Text(group.name)
                        .font(settings.font(size: 15.5, weight: .medium))
                        .lineLimit(1)

                    Text("\(itemCount)")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )

                    Spacer(minLength: 6)

                    Button("编辑") {
                        editingGroupID = group.id
                        editingName = group.name
                        editingColor = group.color
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                    Button {
                        deletingGroup = group
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .accessibilityLabel("删除分组")
                }
                .onDrag {
                    draggingGroupID = group.id
                    return TodoDragPayload.groupItemProvider(for: group.id)
                }
            }
        }
        .padding(14)
        .glassCardSurface(
            isHovering: false,
            isSelected: isEditing,
            isOverdue: false,
            isCompleted: false,
            accentColor: settings.accentColor
        )
        .onDrop(
            of: [.ohMyTodoGroup],
            delegate: SharedGroupDropDelegate(
                targetGroupID: group.id,
                acceptsGroupReorder: true,
                acceptsTodoDrop: false,
                draggingGroupID: $draggingGroupID,
                store: store
            )
        )
    }

    private func colorPickerRow(selection: Binding<TodoGroupColor>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 11) {
                ForEach(TodoGroupColor.allCases) { colorOption in
                    let isSelected = selection.wrappedValue == colorOption
                    Button {
                        HapticFeedback.perform(.alignment)
                        selection.wrappedValue = colorOption
                    } label: {
                        ZStack {
                            Circle()
                                .fill(colorOption.color)
                                .frame(width: 26, height: 26)

                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 2)
                                    .frame(width: 26, height: 26)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(2)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(colorOption.color.opacity(0.65), lineWidth: 1.5)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(LocalizedStringKey(colorOption.label))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func createGroup() {
        let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticFeedback.perform(.alignment)
        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
            if store.addGroup(name: trimmed, color: newGroupColor) != nil {
                newGroupName = ""
            }
        }
    }

    private func commitEdit(for groupID: UUID) {
        let trimmed = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticFeedback.perform(.alignment)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            store.updateGroup(id: groupID, name: trimmed, color: editingColor)
            editingGroupID = nil
        }
    }
}
