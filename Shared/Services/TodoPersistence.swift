import Foundation
import os

/// Persistence abstraction for storing and loading todo items.
protocol TodoPersistenceProtocol: Sendable {
    func load() throws -> [TodoItem]
    func save(_ items: [TodoItem]) throws
}

/// JSON file persistence stored atomically under Application Support by default.
final class JSONTodoPersistence: TodoPersistenceProtocol, Sendable {
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "Persistence")

    let fileURL: URL

    init(fileURL: URL = JSONTodoPersistence.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("OhMyTodo", isDirectory: true)
            .appendingPathComponent("todos.json")
    }

    func load() throws -> [TodoItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([TodoItem].self, from: data)
        } catch {
            backupCorruptFile()
            throw error
        }
    }

    func save(_ items: [TodoItem]) throws {
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(items)
        try data.write(to: fileURL, options: .atomic)
    }

    private func backupCorruptFile() {
        let timestamp = Int(Date().timeIntervalSince1970)
        let backupURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent("todos.corrupt.\(timestamp).json")
        do {
            if FileManager.default.fileExists(atPath: backupURL.path) {
                try FileManager.default.removeItem(at: backupURL)
            }
            try FileManager.default.copyItem(at: fileURL, to: backupURL)
            Self.logger.error("Backed up corrupt todos.json to \(backupURL.path, privacy: .public)")
        } catch {
            Self.logger.error("Failed to back up corrupt todos.json: \(error.localizedDescription, privacy: .public)")
        }
    }
}
