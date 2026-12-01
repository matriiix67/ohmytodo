import XCTest
@testable import OhMyTodo

final class TodoPersistenceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OhMyTodoPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testLoadNonexistentFileReturnsEmpty() throws {
        let fileURL = tempDir.appendingPathComponent("missing.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)
        let loaded = try persistence.load()
        XCTAssertTrue(loaded.isEmpty)
    }

    func testSaveAndReloadRoundTripPreservesFields() throws {
        let fileURL = tempDir.appendingPathComponent("nested/todos.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)

        let item1 = TodoItem(
            id: UUID(),
            title: "交房租",
            isCompleted: false,
            reminderDate: Date(timeIntervalSince1970: 1_796_123_400),
            createdAt: Date(timeIntervalSince1970: 1_796_100_000),
            completedAt: nil
        )
        let item2 = TodoItem(
            id: UUID(),
            title: "买牛奶",
            isCompleted: true,
            reminderDate: nil,
            createdAt: Date(timeIntervalSince1970: 1_796_100_100),
            completedAt: Date(timeIntervalSince1970: 1_796_101_000)
        )

        try persistence.save([item1, item2])
        let loaded = try persistence.load()
        XCTAssertEqual(loaded, [item1, item2])

        // Atomic overwrite check
        try persistence.save([item2])
        let overwritten = try persistence.load()
        XCTAssertEqual(overwritten, [item2])
    }

    func testCorruptJSONCreatesBackupBeforeThrowing() throws {
        let fileURL = tempDir.appendingPathComponent("todos.json")
        let corruptData = Data("{ not valid json".utf8)
        try corruptData.write(to: fileURL)

        let persistence = JSONTodoPersistence(fileURL: fileURL)
        XCTAssertThrowsError(try persistence.load())

        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        let backups = files.filter { $0.hasPrefix("todos.corrupt.") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1)

        let backupContent = try Data(contentsOf: tempDir.appendingPathComponent(backups[0]))
        XCTAssertEqual(backupContent, corruptData)
    }
}
