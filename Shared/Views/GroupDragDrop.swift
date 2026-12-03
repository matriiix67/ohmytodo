import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Custom drag-and-drop UTType for moving todo cards across groups.
    static let ohMyTodoItem = UTType(exportedAs: "com.ohmytodo.todo-item", conformingTo: .data)
    /// Custom drag-and-drop UTType for reordering custom todo groups.
    static let ohMyTodoGroup = UTType(exportedAs: "com.ohmytodo.todo-group", conformingTo: .data)
}

extension TodoDragPayload {
    /// Builds an in-process `NSItemProvider` carrying a todo item payload.
    static func todoItemProvider(for id: UUID) -> NSItemProvider {
        makeProvider(payload: todo(id), typeIdentifier: UTType.ohMyTodoItem.identifier)
    }

    /// Builds an in-process `NSItemProvider` carrying a custom group payload.
    static func groupItemProvider(for id: UUID) -> NSItemProvider {
        makeProvider(payload: group(id), typeIdentifier: UTType.ohMyTodoGroup.identifier)
    }

    private static func makeProvider(payload: String, typeIdentifier: String) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(payload.utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: typeIdentifier,
            visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }
}

/// Shared cross-platform `DropDelegate` handling both custom group reordering and dragging todos into groups.
@MainActor
struct SharedGroupDropDelegate: DropDelegate {
    let targetGroupID: UUID?
    let acceptsGroupReorder: Bool
    let acceptsTodoDrop: Bool
    @Binding var draggingGroupID: UUID?
    var dropTargetedFilter: Binding<TodoGroupFilter?> = .constant(nil)
    var targetFilter: TodoGroupFilter? = nil
    var dropTargetedSectionID: Binding<String?> = .constant(nil)
    var targetSectionID: String? = nil
    let store: TodoStore

    func validateDrop(info: DropInfo) -> Bool {
        (acceptsGroupReorder && info.hasItemsConforming(to: [.ohMyTodoGroup]))
            || (acceptsTodoDrop && info.hasItemsConforming(to: [.ohMyTodoItem]))
    }

    func dropEntered(info: DropInfo) {
        if acceptsGroupReorder && info.hasItemsConforming(to: [.ohMyTodoGroup]) {
            if let draggedID = draggingGroupID,
               let targetGroupID,
               draggedID != targetGroupID {
                HapticFeedback.perform(.alignment)
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    store.moveGroup(id: draggedID, to: targetGroupID)
                }
            }
            return
        }

        if acceptsTodoDrop && info.hasItemsConforming(to: [.ohMyTodoItem]) {
            if let targetFilter {
                dropTargetedFilter.wrappedValue = targetFilter
            }
            if let targetSectionID {
                dropTargetedSectionID.wrappedValue = targetSectionID
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        clearHighlight()
    }

    func performDrop(info: DropInfo) -> Bool {
        clearHighlight()

        if acceptsGroupReorder && info.hasItemsConforming(to: [.ohMyTodoGroup]) {
            if let draggedID = draggingGroupID,
               let targetGroupID,
               draggedID != targetGroupID {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    store.moveGroup(id: draggedID, to: targetGroupID)
                }
            }
            draggingGroupID = nil
            return true
        }

        if acceptsTodoDrop && info.hasItemsConforming(to: [.ohMyTodoItem]),
           let provider = info.itemProviders(for: [.ohMyTodoItem]).first {
            let targetGroupID = self.targetGroupID
            let store = self.store
            provider.loadDataRepresentation(forTypeIdentifier: UTType.ohMyTodoItem.identifier) { data, _ in
                guard let data,
                      let raw = String(data: data, encoding: .utf8),
                      let todoID = TodoDragPayload.parseTodoID(from: raw)
                else {
                    return
                }
                Task { @MainActor in
                    guard store.items.contains(where: { $0.id == todoID }) else { return }
                    HapticFeedback.perform(.alignment)
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        store.assignGroup(todoID: todoID, groupID: targetGroupID)
                    }
                }
            }
            return true
        }

        return false
    }

    private func clearHighlight() {
        if let targetFilter, dropTargetedFilter.wrappedValue == targetFilter {
            dropTargetedFilter.wrappedValue = nil
        }
        if let targetSectionID, dropTargetedSectionID.wrappedValue == targetSectionID {
            dropTargetedSectionID.wrappedValue = nil
        }
    }
}
