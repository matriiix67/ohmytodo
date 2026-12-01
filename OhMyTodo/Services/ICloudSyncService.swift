import Foundation
import os

/// Current iCloud Drive sync status shown in UI.
enum ICloudSyncState: Equatable, Sendable {
    case disabled
    case syncing
    case synced(Date)
    case unavailable(String)
    case error(String)
}

/// Interface for syncing todo records with a cloud-backed file store.
protocol CloudSyncServiceProtocol: AnyObject, Sendable {
    var isAvailable: Bool { get }
    var syncDirectoryURL: URL? { get }
    var syncFileURL: URL? { get }
    func readRemoteRecords() async throws -> [TodoItem]?
    func writeRemoteRecords(_ records: [TodoItem]) async throws
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void)
    @MainActor func stopMonitoring()
}

/// Coordinates reads, writes, and live change notifications against iCloud Drive/OhMyTodo/todos.json.
final class ICloudDriveSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "ICloudSync")

    let cloudRootURL: URL
    var syncDirectoryURL: URL? {
        cloudRootURL.appendingPathComponent("OhMyTodo", isDirectory: true)
    }
    var syncFileURL: URL? {
        syncDirectoryURL?.appendingPathComponent("todos.json")
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: cloudRootURL.path)
    }

    private let ioQueue = DispatchQueue(label: "com.ohmytodo.icloud.io")
    private let stateLock = NSLock()
    private var presenter: CloudFilePresenter?

    init(cloudRootURL: URL = ICloudDriveSyncService.defaultCloudRootURL()) {
        self.cloudRootURL = cloudRootURL
    }

    static func defaultCloudRootURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static func placeholderURL(for fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent()
            .appendingPathComponent(".\(fileURL.lastPathComponent).icloud")
    }

    deinit {
        if let activePresenter = takePresenter() {
            activePresenter.cancelPendingDebounce()
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

    func readRemoteRecords() async throws -> [TodoItem]? {
        guard let fileURL = syncFileURL else { return nil }
        let placeholder = Self.placeholderURL(for: fileURL)

        return try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                do {
                    let hasLocalFile = FileManager.default.fileExists(atPath: fileURL.path)
                    let hasPlaceholder = FileManager.default.fileExists(atPath: placeholder.path)

                    guard hasLocalFile || hasPlaceholder else {
                        continuation.resume(returning: nil)
                        return
                    }

                    if hasPlaceholder {
                        try? FileManager.default.startDownloadingUbiquitousItem(at: placeholder)
                        try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
                    }

                    var coordinatorError: NSError?
                    var readError: Error?
                    var loadedData: Data?

                    let coordinator = NSFileCoordinator(filePresenter: self.getPresenter())
                    coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordinatorError) { coordinatedURL in
                        do {
                            loadedData = try Data(contentsOf: coordinatedURL)
                        } catch {
                            readError = error
                        }
                    }

                    if let coordinatorError {
                        throw coordinatorError
                    }
                    if let readError {
                        throw readError
                    }
                    guard let data = loadedData else {
                        continuation.resume(returning: nil)
                        return
                    }

                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .iso8601
                    let items = try decoder.decode([TodoItem].self, from: data)
                    continuation.resume(returning: items)
                } catch {
                    Self.logger.error("Failed reading remote iCloud todos: \(error.localizedDescription, privacy: .public)")
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func writeRemoteRecords(_ records: [TodoItem]) async throws {
        guard let directoryURL = syncDirectoryURL, let fileURL = syncFileURL else { return }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            ioQueue.async {
                do {
                    if !FileManager.default.fileExists(atPath: directoryURL.path) {
                        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
                    }

                    var coordinatorError: NSError?
                    var writeError: Error?

                    let coordinator = NSFileCoordinator(filePresenter: self.getPresenter())
                    coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
                        do {
                            try data.write(to: coordinatedURL, options: .atomic)
                        } catch {
                            writeError = error
                        }
                    }

                    if let coordinatorError {
                        throw coordinatorError
                    }
                    if let writeError {
                        throw writeError
                    }
                    continuation.resume()
                } catch {
                    Self.logger.error("Failed writing remote iCloud todos: \(error.localizedDescription, privacy: .public)")
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    @MainActor
    func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {
        stopMonitoring()
        guard let fileURL = syncFileURL else { return }

        let filePresenter = CloudFilePresenter(
            presentedItemURL: fileURL,
            onChange: onRemoteChange
        )
        setPresenter(filePresenter)
        NSFileCoordinator.addFilePresenter(filePresenter)
    }

    @MainActor
    func stopMonitoring() {
        if let activePresenter = takePresenter() {
            activePresenter.cancelPendingDebounce()
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

    private func getPresenter() -> CloudFilePresenter? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return presenter
    }

    private func setPresenter(_ newPresenter: CloudFilePresenter?) {
        stateLock.lock()
        presenter = newPresenter
        stateLock.unlock()
    }

    private func takePresenter() -> CloudFilePresenter? {
        stateLock.lock()
        defer { stateLock.unlock() }
        let current = presenter
        presenter = nil
        return current
    }
}

private final class CloudFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue

    private let onChange: @MainActor () -> Void
    private let debounceLock = NSLock()
    private var debounceTask: Task<Void, Never>?

    init(
        presentedItemURL: URL,
        onChange: @escaping @MainActor () -> Void
    ) {
        self.presentedItemURL = presentedItemURL
        let queue = OperationQueue()
        queue.name = "com.ohmytodo.icloud.presenter"
        queue.maxConcurrentOperationCount = 1
        self.presentedItemOperationQueue = queue
        self.onChange = onChange
        super.init()
    }

    func presentedItemDidChange() {
        scheduleDebouncedChange()
    }

    func presentedItemDidMove(to newURL: URL) {
        scheduleDebouncedChange()
    }

    func cancelPendingDebounce() {
        debounceLock.lock()
        debounceTask?.cancel()
        debounceTask = nil
        debounceLock.unlock()
    }

    private func scheduleDebouncedChange() {
        debounceLock.lock()
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            await self.onChange()
        }
        debounceLock.unlock()
    }
}
