import Foundation
import os

enum ICloudSyncState: Equatable, Sendable {
    case disabled
    case syncing
    case synced(Date)
    case unavailable(String)
    case error(String)

    func failureMessage(in language: AppLanguage) -> String {
        switch self {
        case .unavailable(let key): return language.text(key)
        case .error(let reason): return language.text("同步失败：%@", language.text(reason))
        default: return ""
        }
    }
}

enum CloudRemoteReadOutcome: Sendable {
    case missing
    case downloadingPlaceholder
    case available(TodoDataSnapshot)
}

protocol CloudSyncServiceProtocol: AnyObject, Sendable {
    var isAvailable: Bool { get }
    var syncDirectoryURL: URL? { get }
    var syncFileURL: URL? { get }
    var hasUnresolvedRemoteConflicts: Bool { get }
    func resolveAvailability() async -> Bool
    func waitForInitialDiscovery(timeoutSeconds: TimeInterval) async
    func readRemoteRecords() async throws -> [TodoItem]?
    func writeRemoteRecords(_ records: [TodoItem]) async throws
    func readRemoteSnapshot() async throws -> TodoDataSnapshot?
    func readRemoteSnapshotOutcome() async throws -> CloudRemoteReadOutcome
    func writeRemoteSnapshot(_ snapshot: TodoDataSnapshot) async throws
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void)
    @MainActor func stopMonitoring()
}

extension CloudSyncServiceProtocol {
    var hasUnresolvedRemoteConflicts: Bool { false }

    func resolveAvailability() async -> Bool {
        isAvailable
    }

    func waitForInitialDiscovery(timeoutSeconds: TimeInterval) async {}

    func readRemoteSnapshot() async throws -> TodoDataSnapshot? {
        guard let records = try await readRemoteRecords() else {
            return nil
        }
        return TodoDataSnapshot(version: 2, items: records, groups: [])
    }

    func readRemoteSnapshotOutcome() async throws -> CloudRemoteReadOutcome {
        if let snapshot = try await readRemoteSnapshot() {
            return .available(snapshot)
        }
        return .missing
    }

    func writeRemoteSnapshot(_ snapshot: TodoDataSnapshot) async throws {
        try await writeRemoteRecords(snapshot.items)
    }
}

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
    private var unresolvedConflictsDetected: Bool = false
    private var activeMetadataMonitor: CloudMetadataMonitor?
    @MainActor private var metadataMonitor: CloudMetadataMonitor?

    init(containerIdentifier: String? = ICloudDriveSyncService.defaultContainerIdentifier) {
        self.mode = .ubiquityContainer(identifier: containerIdentifier)
    }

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

    var hasUnresolvedRemoteConflicts: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return unresolvedConflictsDetected
    }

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

    func waitForInitialDiscovery(timeoutSeconds: TimeInterval) async {
        guard case .ubiquityContainer = mode else { return }
        let monitor = await MainActor.run { self.metadataMonitor }
        await monitor?.waitForInitialGathering(timeoutSeconds: timeoutSeconds)
    }

    static func placeholderURL(for fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent()
            .appendingPathComponent(".\(fileURL.lastPathComponent).icloud")
    }

    deinit {
        if let activeMonitor = takeActiveMetadataMonitor() {
            activeMonitor.teardownNonisolated()
        }
        if let activePresenter = takePresenter() {
            activePresenter.cancelPendingDebounce()
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

    func readRemoteRecords() async throws -> [TodoItem]? {
        try await readRemoteSnapshot()?.items
    }

    func writeRemoteRecords(_ records: [TodoItem]) async throws {
        try await writeRemoteSnapshot(TodoDataSnapshot(version: 2, items: records, groups: []))
    }

    func readRemoteSnapshot() async throws -> TodoDataSnapshot? {
        switch try await readRemoteSnapshotOutcome() {
        case .available(let snapshot):
            return snapshot
        case .missing, .downloadingPlaceholder:
            return nil
        }
    }

    func readRemoteSnapshotOutcome() async throws -> CloudRemoteReadOutcome {
        return try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                do {
                    guard let directoryURL = self.ensureResolvedSyncDirectorySync() else {
                        continuation.resume(returning: .missing)
                        return
                    }
                    let fileURL = directoryURL.appendingPathComponent(Self.fileName)
                    let placeholder = Self.placeholderURL(for: fileURL)

                    let hasLocalFile = FileManager.default.fileExists(atPath: fileURL.path)
                    let hasPlaceholder = FileManager.default.fileExists(atPath: placeholder.path)

                    guard hasLocalFile || hasPlaceholder else {
                        continuation.resume(returning: .missing)
                        return
                    }

                    if hasPlaceholder {
                        try? FileManager.default.startDownloadingUbiquitousItem(at: placeholder)
                        try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
                    }

                    if !hasLocalFile {
                        self.setUnresolvedConflictsDetected(false)
                        continuation.resume(returning: .downloadingPlaceholder)
                        return
                    }

                    if case .ubiquityContainer = self.mode,
                       let values = try? fileURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
                       values.ubiquitousItemDownloadingStatus == .notDownloaded {
                        try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
                        self.setUnresolvedConflictsDetected(false)
                        continuation.resume(returning: .downloadingPlaceholder)
                        return
                    }

                    var coordinatorError: NSError?
                    var readError: Error?
                    var loadedData: Data?
                    var conflictDataList: [Data] = []
                    var hadUnresolvedConflicts = false

                    let coordinator = NSFileCoordinator(filePresenter: self.getPresenter())
                    coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordinatorError) { coordinatedURL in
                        do {
                            loadedData = try Data(contentsOf: coordinatedURL)
                        } catch {
                            readError = error
                        }

                        if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: coordinatedURL),
                           !conflicts.isEmpty {
                            hadUnresolvedConflicts = true
                            for version in conflicts {
                                do {
                                    let versionData = try Data(contentsOf: version.url)
                                    conflictDataList.append(versionData)
                                } catch {
                                    Self.logger.warning(
                                        "Failed reading conflict version \(version.url.path, privacy: .public): \(error.localizedDescription, privacy: .public)"
                                    )
                                }
                            }
                        }
                    }

                    if let coordinatorError {
                        throw coordinatorError
                    }
                    if let readError {
                        throw readError
                    }
                    guard let data = loadedData else {
                        self.setUnresolvedConflictsDetected(false)
                        continuation.resume(returning: .missing)
                        return
                    }

                    var snapshot = try JSONTodoPersistence.decodeSnapshot(from: data)
                    if !conflictDataList.isEmpty {
                        let mergeNow = Date()
                        for conflictData in conflictDataList {
                            do {
                                let conflictSnapshot = try JSONTodoPersistence.decodeSnapshot(from: conflictData)
                                snapshot = TodoSyncMerger.mergeSnapshot(
                                    local: snapshot,
                                    remote: conflictSnapshot,
                                    now: mergeNow
                                )
                            } catch {
                                Self.logger.warning("Failed decoding iCloud conflict snapshot: \(error.localizedDescription, privacy: .public)")
                            }
                        }
                    }
                    self.setUnresolvedConflictsDetected(hadUnresolvedConflicts)
                    continuation.resume(returning: .available(snapshot))
                } catch {
                    Self.logger.error("Failed reading remote iCloud todos: \(error.localizedDescription, privacy: .public)")
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func writeRemoteSnapshot(_ snapshot: TodoDataSnapshot) async throws {
        let encoder = JSONTodoPersistence.makeEncoder(prettyPrinted: false)
        let data = try encoder.encode(snapshot)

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
                            if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: coordinatedURL),
                               !conflicts.isEmpty {
                                for version in conflicts {
                                    version.isResolved = true
                                }
                                try? NSFileVersion.removeOtherVersionsOfItem(at: coordinatedURL)
                            }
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
                    self.setUnresolvedConflictsDetected(false)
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
            setActiveMetadataMonitor(monitor)
            monitor.start()
            metadataMonitor = monitor
        }
    }

    @MainActor
    func stopMonitoring() {
        setActiveMetadataMonitor(nil)
        metadataMonitor?.stop()
        metadataMonitor = nil

        if let activePresenter = takePresenter() {
            activePresenter.cancelPendingDebounce()
            NSFileCoordinator.removeFilePresenter(activePresenter)
        }
    }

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

    private func setUnresolvedConflictsDetected(_ value: Bool) {
        stateLock.lock()
        unresolvedConflictsDetected = value
        stateLock.unlock()
    }

    private func setActiveMetadataMonitor(_ monitor: CloudMetadataMonitor?) {
        stateLock.lock()
        activeMetadataMonitor = monitor
        stateLock.unlock()
    }

    private func takeActiveMetadataMonitor() -> CloudMetadataMonitor? {
        stateLock.lock()
        defer { stateLock.unlock() }
        let current = activeMetadataMonitor
        activeMetadataMonitor = nil
        return current
    }
}

private final class UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

private final class MetadataMonitorResources: @unchecked Sendable {
    private let lock = NSLock()
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    func set(query: NSMetadataQuery, observers: [NSObjectProtocol]) {
        lock.lock()
        self.query = query
        self.observers = observers
        lock.unlock()
    }

    func currentQuery() -> NSMetadataQuery? {
        lock.lock()
        defer { lock.unlock() }
        return query
    }

    func hasQuery() -> Bool {
        currentQuery() != nil
    }

    func addWaiter(_ id: UUID, continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        waiters[id] = continuation
        lock.unlock()
    }

    func removeWaiter(_ id: UUID) -> CheckedContinuation<Void, Never>? {
        lock.lock()
        defer { lock.unlock() }
        return waiters.removeValue(forKey: id)
    }

    func resumeAllWaiters() {
        lock.lock()
        let pending = Array(waiters.values)
        waiters.removeAll()
        lock.unlock()
        for continuation in pending {
            continuation.resume()
        }
    }

    func teardown(synchronousIfMainThread: Bool) {
        lock.lock()
        let activeQuery = query
        let activeObservers = observers
        let pendingWaiters = Array(waiters.values)
        query = nil
        observers.removeAll()
        waiters.removeAll()
        lock.unlock()

        for continuation in pendingWaiters {
            continuation.resume()
        }
        for observer in activeObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        guard let activeQuery else { return }
        if synchronousIfMainThread && Thread.isMainThread {
            activeQuery.stop()
        } else {
            let box = UncheckedSendableBox(activeQuery)
            DispatchQueue.main.async {
                box.value.stop()
            }
        }
    }
}

@MainActor
private final class CloudMetadataMonitor {
    private let fileName: String
    private let onChange: @MainActor () -> Void
    private let resources = MetadataMonitorResources()
    private var debounceTask: Task<Void, Never>?
    private var hasFinishedInitialGathering: Bool = false
    private var lastDeliveredSignature: String?

    init(fileName: String, onChange: @escaping @MainActor () -> Void) {
        self.fileName = fileName
        self.onChange = onChange
    }

    deinit {
        resources.teardown(synchronousIfMainThread: true)
    }

    nonisolated func teardownNonisolated() {
        resources.teardown(synchronousIfMainThread: false)
    }

    func start() {
        stop()
        hasFinishedInitialGathering = false
        lastDeliveredSignature = nil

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
                self?.handleQueryUpdate(isInitialGather: true)
            }
        }
        let updateObserver = center.addObserver(
            forName: .NSMetadataQueryDidUpdate,
            object: metadataQuery,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleQueryUpdate(isInitialGather: false)
            }
        }

        resources.set(query: metadataQuery, observers: [gatherObserver, updateObserver])
        metadataQuery.start()
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        hasFinishedInitialGathering = false
        lastDeliveredSignature = nil
        resources.teardown(synchronousIfMainThread: true)
    }

    func waitForInitialGathering(timeoutSeconds: TimeInterval) async {
        guard !hasFinishedInitialGathering, resources.hasQuery() else { return }

        let waiterID = UUID()
        let timeoutTask = Task { @MainActor [weak self] in
            let ms = max(50, Int((timeoutSeconds * 1000.0).rounded()))
            try? await Task.sleep(for: .milliseconds(ms))
            guard !Task.isCancelled, let self else { return }
            if let continuation = self.resources.removeWaiter(waiterID) {
                continuation.resume()
            }
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if self.hasFinishedInitialGathering || !self.resources.hasQuery() {
                continuation.resume()
            } else {
                self.resources.addWaiter(waiterID, continuation: continuation)
            }
        }
        timeoutTask.cancel()
    }

    private func handleQueryUpdate(isInitialGather: Bool) {
        guard let query = resources.currentQuery() else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }

        var allUploadTicksOnly = true
        var signatureParts: [String] = []

        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            let isUploading = (item.value(forAttribute: NSMetadataUbiquitousItemIsUploadingKey) as? Bool) ?? false
            let hasConflicts = (item.value(forAttribute: NSMetadataUbiquitousItemHasUnresolvedConflictsKey) as? Bool) ?? false

            if status != NSMetadataUbiquitousItemDownloadingStatusCurrent {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }

            if !(isUploading && !hasConflicts && status == NSMetadataUbiquitousItemDownloadingStatusCurrent) {
                allUploadTicksOnly = false
            }

            let modifiedMs: Int64 = (item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date)
                .map { Int64(($0.timeIntervalSince1970 * 1000.0).rounded()) } ?? 0
            let fileSize = (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value ?? 0
            signatureParts.append("\(url.path)|\(status ?? "")|\(modifiedMs)|\(fileSize)|\(hasConflicts)")
        }

        if isInitialGather {
            hasFinishedInitialGathering = true
            resources.resumeAllWaiters()
            if query.results.isEmpty {
                return
            }
        } else if query.results.isEmpty || allUploadTicksOnly {
            return
        }

        let signature = signatureParts.sorted().joined(separator: ";")
        guard signature != lastDeliveredSignature else { return }
        lastDeliveredSignature = signature

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.onChange()
        }
    }
}

private final class CloudFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    var presentedItemURL: URL? {
        urlLock.lock()
        defer { urlLock.unlock() }
        return _presentedItemURL
    }
    let presentedItemOperationQueue: OperationQueue

    private let urlLock = NSLock()
    private var _presentedItemURL: URL
    private let onChange: @MainActor () -> Void
    private let debounceLock = NSLock()
    private var debounceTask: Task<Void, Never>?

    init(
        presentedItemURL: URL,
        onChange: @escaping @MainActor () -> Void
    ) {
        self._presentedItemURL = presentedItemURL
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
        urlLock.lock()
        _presentedItemURL = newURL
        urlLock.unlock()
        scheduleDebouncedChange()
    }

    func presentedItemDidGain(_ version: NSFileVersion) {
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
