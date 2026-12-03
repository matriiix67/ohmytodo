import Foundation
import os

/// Persistence abstraction for storing and loading todo items and groups.
protocol TodoPersistenceProtocol: Sendable {
    func load() throws -> [TodoItem]
    func save(_ items: [TodoItem]) throws
    func loadSnapshot() throws -> TodoDataSnapshot
    func saveSnapshot(_ snapshot: TodoDataSnapshot) throws
}

extension TodoPersistenceProtocol {
    func loadSnapshot() throws -> TodoDataSnapshot {
        TodoDataSnapshot(version: 2, items: try load(), groups: [])
    }

    func saveSnapshot(_ snapshot: TodoDataSnapshot) throws {
        try save(snapshot.items)
    }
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

    /// Creates a JSON encoder that preserves millisecond precision in ISO-8601 timestamps matching `TodoSyncMerger.milliseconds`.
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let totalMs = TodoSyncMerger.milliseconds(date)
            let wholeSeconds = totalMs >= 0 ? (totalMs / 1000) : ((totalMs - 999) / 1000)
            let millis = Int(totalMs - wholeSeconds * 1000)
            let wholeDate = Date(timeIntervalSince1970: TimeInterval(wholeSeconds))
            let baseString = Date.ISO8601FormatStyle(includingFractionalSeconds: false).format(wholeDate)
            let formatted: String
            if baseString.hasSuffix("Z") {
                formatted = String(baseString.dropLast()) + String(format: ".%03dZ", millis)
            } else {
                formatted = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(
                    Date(timeIntervalSince1970: Double(totalMs) / 1000.0)
                )
            }
            try container.encode(formatted)
        }
        return encoder
    }

    /// Creates a JSON decoder supporting both fractional-second and legacy whole-second ISO-8601 timestamps.
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: false)) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected ISO-8601 date string, got \(string)"
            )
        }
        return decoder
    }

    /// Decodes either v2 `TodoDataSnapshot` object or legacy v1 `[TodoItem]` array.
    static func decodeSnapshot(from data: Data) throws -> TodoDataSnapshot {
        let decoder = makeDecoder()
        if let snapshot = try? decoder.decode(TodoDataSnapshot.self, from: data) {
            return snapshot
        }
        let legacyItems = try decoder.decode([TodoItem].self, from: data)
        return TodoDataSnapshot(version: 2, items: legacyItems, groups: [])
    }

    func loadSnapshot() throws -> TodoDataSnapshot {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return TodoDataSnapshot(version: 2, items: [], groups: [])
        }
        let data = try Data(contentsOf: fileURL)
        do {
            return try Self.decodeSnapshot(from: data)
        } catch {
            backupCorruptFile()
            throw error
        }
    }

    func saveSnapshot(_ snapshot: TodoDataSnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let encoder = Self.makeEncoder()
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    func load() throws -> [TodoItem] {
        try loadSnapshot().items
    }

    func save(_ items: [TodoItem]) throws {
        try saveSnapshot(TodoDataSnapshot(version: 2, items: items, groups: []))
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
