import SwiftUI
import UniformTypeIdentifiers

struct GroupManagerSheet: View {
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
        ZStack {
            AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)
                .equatable()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        createGroupCard
                        existingGroupsSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .safeAreaInset(edge: .bottom) {
                    MacUndoToastView(store: store, settings: settings)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: store.undoBannerMessage != nil)
                }
            }
        }
        .frame(width: 420, height: 480)
        .environment(\.locale, settings.language.locale)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .onAppear {
            isNewNameFocused = true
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
            Text("删除分组不会删除待办，该分组下的待办将保留在「未分组」中。")
        }
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(settings.accentColor)
                Text("管理分组")
                    .font(settings.font(size: 18, weight: .bold, minSize: 16, maxSize: 22))
            }

            Spacer()

            Button("完成") {
                dismiss()
            }
            .buttonStyle(.glassProminent)
            .controlSize(.small)
        }
    }

    private var createGroupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("新建分组")
                .font(settings.font(size: 13, weight: .semibold, minSize: 12, maxSize: 16))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Circle()
                    .fill(newGroupColor.color)
                    .frame(width: 12, height: 12)

                TextField("分组名称，如「工作」「生活」...", text: $newGroupName)
                    .textFieldStyle(.plain)
                    .font(settings.font(size: 14.5, weight: .regular, minSize: 13, maxSize: 17.5))
                    .focused($isNewNameFocused)
                    .onSubmit {
                        createGroup()
                    }

                Button("添加") {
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
            isSelected: false,
            isOverdue: false,
            isCompleted: false,
            accentColor: settings.accentColor
        )
    }

    private var existingGroupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("已有分组")
                    .font(settings.font(size: 13, weight: .semibold, minSize: 12, maxSize: 16))
                    .foregroundStyle(.secondary)

                Spacer()

                if store.groups.count > 1 {
                    Text("拖动排序")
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
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text("还没有自定义分组，可以在上方创建一个")
                        .font(settings.font(size: 13, weight: .regular, minSize: 12, maxSize: 16))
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

        VStack(alignment: .leading, spacing: 10) {
            if isEditing {
                HStack(spacing: 8) {
                    Circle()
                        .fill(editingColor.color)
                        .frame(width: 11, height: 11)

                    TextField("分组名称", text: $editingName)
                        .textFieldStyle(.plain)
                        .font(settings.font(size: 14.5, weight: .medium, minSize: 13, maxSize: 17))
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
                            .font(settings.font(size: 14.5, weight: .medium, minSize: 13, maxSize: 17))
                            .lineLimit(1)

                        Text("\(itemCount)")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            )

                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                    .onDrag {
                        draggingGroupID = group.id
                        return TodoDragPayload.groupItemProvider(for: group.id)
                    }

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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("删除分组")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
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
        HStack(spacing: 10) {
            ForEach(TodoGroupColor.allCases) { colorOption in
                let isSelected = selection.wrappedValue == colorOption
                Button {
                    HapticFeedback.perform(.alignment)
                    selection.wrappedValue = colorOption
                } label: {
                    ZStack {
                        Circle()
                            .fill(colorOption.color)
                            .frame(width: 22, height: 22)

                        if isSelected {
                            Circle()
                                .strokeBorder(Color.white.opacity(0.92), lineWidth: 2)
                                .frame(width: 22, height: 22)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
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
                .help(LocalizedStringKey(colorOption.label))
            }
            Spacer(minLength: 0)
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
