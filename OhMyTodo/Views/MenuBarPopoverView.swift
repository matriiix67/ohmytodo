import AppKit
import SwiftUI

/// Lightweight Liquid Glass menu bar popover for quick capture and glancing at active todos.
struct MenuBarPopoverView: View {
    @Bindable var store: TodoStore
    let settings: AppSettings
    let appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var quickTitle: String = ""

    private var canAdd: Bool {
        !quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(accentColor: settings.accentColor, style: settings.glassStyle)

            VStack(spacing: 0) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("快速记一笔待办，回车添加...", text: $quickTitle)
                            .textFieldStyle(.plain)
                            .font(settings.font(size: 14.5, minSize: 13, maxSize: 18))
                            .onSubmit {
                                addQuickTodo()
                            }

                        Button("添加") {
                            addQuickTodo()
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                        .disabled(!canAdd)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .glassEffect(
                        .regular.interactive(),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 10)

                let active = store.activeItems
                if active.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(settings.accentColor.opacity(0.8))
                        Text("当前没有待办事项")
                            .font(settings.font(size: 14, weight: .medium, minSize: 12.5, maxSize: 17))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(active) { item in
                                menuBarRow(item)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                }

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("打开主窗口") {
                            appDelegate.openMainWindowAction = {
                                openWindow(id: "main")
                            }
                            dismiss()
                            appDelegate.summonMainWindow()
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)

                        Spacer()

                        Text("角标 \(store.badgeCount)")
                            .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Spacer()

                        Button {
                            dismiss()
                            openSettings()
                            NSApp.activate(ignoringOtherApps: true)
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help("打开设置")

                        Button("退出") {
                            NSApp.terminate(nil)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .frame(width: 360, height: 440)
        .containerBackground(.ultraThinMaterial, for: .window)
        .onAppear {
            appDelegate.store = store
            appDelegate.openMainWindowAction = {
                openWindow(id: "main")
            }
        }
    }

    private func addQuickTodo() {
        let trimmed = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
            store.addTodo(title: trimmed, reminderDate: nil)
            quickTitle = ""
        }
    }

    private func menuBarRow(_ item: TodoItem) -> some View {
        let state = TodoSorter.visualState(for: item, now: store.now)
        return HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                    store.toggleCompletion(id: item.id)
                }
            } label: {
                Image(systemName: "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(state == .overdue ? .red : .secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(settings.font(size: 14.5, weight: .medium, minSize: 13, maxSize: 18))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88))
                    .lineLimit(1)

                if let date = item.reminderDate {
                    Text(TodoSorter.formatReminderDate(date, now: store.now))
                        .font(settings.font(size: 12, weight: .medium, minSize: 11, maxSize: 14.5))
                        .foregroundStyle(state == .overdue ? .red : (state == .dueToday ? .orange : settings.accentColor))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glassCardSurface(
            isHovering: false,
            isSelected: false,
            isOverdue: state == .overdue,
            isCompleted: false,
            accentColor: settings.accentColor
        )
    }
}
