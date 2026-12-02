import Foundation
import os

/// Current iCloud sync status shown in UI.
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
    func resolveAvailability() async -> Bool
    func readRemoteRecords() async throws -> [TodoItem]?
    func writeRemoteRecords(_ records: [TodoItem]) async throws
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void)
    @MainActor func stopMonitoring()
}

extension CloudSyncServiceProtocol {
    func resolveAvailability() async -> Bool {
        isAvailable
    }
}

/// Coordinates reads, writes, and live change notifications against a shared iCloud Ubiquity Container
/// (`<iCloud.com.ohmytodo.app>/Documents/todos.json`) on both macOS and iOS, or an injected root URL for tests.
final class ICloudDriveSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    static let defaultContainerIdentifier = "iCloud.com.ohmytodo.app"
    static let fileName = "todos.json"

    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "ICloudSync")

    private enum StorageMode {
        case ubiquityContainer(identifier: String?)
        case customRoot(URL)
    }

    private let mode: StorageMode
    private let ioQueue = DispatchQueue(label: "com.ohmytodo.icloud.io")
    private let stateLock = NSLock()
    private var cachedSyncDirectoryURL: URL?
    private var presenter: CloudFilePresenter?
    @MainActor private var metadataMonitor: CloudMetadataMonitor?

    /// Production initializer backed by Apple's shared iCloud Ubiquity Container (works on both macOS and iOS).
    init(containerIdentifier: String? = ICloudDriveSyncService.defaultContainerIdentifier) {
        self.mode = .ubiquityContainer(identifier: containerIdentifier)
    }

    /// Deterministic directory-backed initializer primarily for unit testing.
    init(cloudRootURL: URL) {
        self.mode = .customRoot(cloudRootURL)
        self.cachedSyncDirectoryURL = cloudRootURL.appendingPathComponent("OhMyTodo", isDirectory: true)
    }

    var syncDirectoryURL: URL? {
        switch mode {
        case .customRoot(let rootURL):
            return rootURL.appendingPathComponent("OhMyTodo", isDirectory: true)
        case .ubiquityContainer:
            return getCachedSyncDirectoryURL()
        }
    }

    var syncFileURL: URL? {
        syncDirectoryURL?.appendingPathComponent(Self.fileName)
    }

    var isAvailable: Bool {
        switch mode {
        case .customRoot(let rootURL):
            return FileManager.default.fileExists(atPath: rootURL.path)
        case .ubiquityContainer:
            guard FileManager.default.ubiquityIdentityToken != nil else {
                return false
            }
            return getCachedSyncDirectoryURL() != nil
        }
    }

    /// Resolves iCloud container availability off the main thread without blocking UI.
    func resolveAvailability() async -> Bool {
        switch mode {
        case .customRoot(let rootURL):
            return FileManager.default.fileExists(atPath: rootURL.path)
        case .ubiquityContainer(let identifier):
            return await withCheckedContinuation { continuation in
                ioQueue.async {
                    let directory = self.resolveUbiquityDocumentsDirectorySync(identifier: identifier)
                    continuation.resume(returning: directory != nil)
                }
            }
        }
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
        return try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                do {
                    guard let directoryURL = self.ensureResolvedSyncDirectorySync() else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let fileURL = directoryURL.appendingPathComponent(Self.fileName)
                    let placeholder = Self.placeholderURL(for: fileURL)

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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            ioQueue.async {
                do {
                    guard let directoryURL = self.ensureResolvedSyncDirectorySync() else {
                        throw NSError(
                            domain: "com.ohmytodo.icloud",
                            code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "未检测到可用的 iCloud 容器"]
                        )
                    }
                    let fileURL = directoryURL.appendingPathComponent(Self.fileName)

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

        if let fileURL = syncFileURL {
            let filePresenter = CloudFilePresenter(
                presentedItemURL: fileURL,
                onChange: onRemoteChange
            )
            setPresenter(filePresenter)
            NSFileCoordinator.addFilePresenter(filePresenter)
        }

        if case .ubiquityContainer = mode {
            let monitor = CloudMetadataMonitor(fileName: Self.fileName, onChange: onRemoteChange)
            monitor.start()
            metadataMonitor = monitor
        }
    }

    @MainActor
    func stopMonitoring() {
        metadataMonitor?.stop()
        metadataMonitor = nil

        if let activePresenter = takePresenter() {
            activePresenter.cancelPendingDebounce()
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

    // MARK: - Private Resolution Helpers

    private func ensureResolvedSyncDirectorySync() -> URL? {
        switch mode {
        case .customRoot(let rootURL):
            return rootURL.appendingPathComponent("OhMyTodo", isDirectory: true)
        case .ubiquityContainer(let identifier):
            if let cached = getCachedSyncDirectoryURL() {
                return cached
            }
            return resolveUbiquityDocumentsDirectorySync(identifier: identifier)
        }
    }

    private func resolveUbiquityDocumentsDirectorySync(identifier: String?) -> URL? {
        guard FileManager.default.ubiquityIdentityToken != nil else {
            setCachedSyncDirectoryURL(nil)
            return nil
        }

        let containerURL = FileManager.default.url(forUbiquityContainerIdentifier: identifier)
            ?? (identifier != nil ? FileManager.default.url(forUbiquityContainerIdentifier: nil) : nil)

        guard let containerURL else {
            Self.logger.warning("Ubiquity container unavailable for identifier: \(identifier ?? "default", privacy: .public)")
            setCachedSyncDirectoryURL(nil)
            return nil
        }

        let documentsURL = containerURL.appendingPathComponent("Documents", isDirectory: true)
        setCachedSyncDirectoryURL(documentsURL)
        return documentsURL
    }

    private func getCachedSyncDirectoryURL() -> URL? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cachedSyncDirectoryURL
    }

    private func setCachedSyncDirectoryURL(_ url: URL?) {
        stateLock.lock()
        cachedSyncDirectoryURL = url
        stateLock.unlock()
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

/// Watches the ubiquitous Documents scope via NSMetadataQuery so remote changes on iOS/macOS
/// trigger automatic downloads and conflict-free merges in near real time.
@MainActor
private final class CloudMetadataMonitor {
    private let fileName: String
    private let onChange: @MainActor () -> Void
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var debounceTask: Task<Void, Never>?

    init(fileName: String, onChange: @escaping @MainActor () -> Void) {
        self.fileName = fileName
        self.onChange = onChange
    }

    func start() {
        stop()

        let metadataQuery = NSMetadataQuery()
        metadataQuery.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        metadataQuery.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, fileName)
        metadataQuery.notificationBatchingInterval = 0.5

        let center = NotificationCenter.default
        let gatherObserver = center.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: metadataQuery,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleQueryUpdate()
            }
        }
        let updateObserver = center.addObserver(
            forName: .NSMetadataQueryDidUpdate,
            object: metadataQuery,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleQueryUpdate()
            }
        }

        observers = [gatherObserver, updateObserver]
        query = metadataQuery
        metadataQuery.start()
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil

        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()

        query?.stop()
        query = nil
    }

    private func handleQueryUpdate() {
        guard let query else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }

        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            if status != NSMetadataUbiquitousItemDownloadingStatusCurrent {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }
        }

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.onChange()
        }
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
