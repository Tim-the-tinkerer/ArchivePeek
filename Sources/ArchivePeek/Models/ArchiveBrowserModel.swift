import AppKit
import Foundation
import QuickLookUI
import UniformTypeIdentifiers
@MainActor
package final class ArchiveBrowserModel: ObservableObject {
    @Published var archiveURL: URL?
    @Published var listing: ArchiveListing?
    @Published var currentPath: String = ""
    @Published var selection: Set<String> = []
    @Published private(set) var visibleEntries: [ArchiveEntry] = []
    @Published package var isLoading = false
    @Published var statusMessage = "Open an archive to browse its contents."
    @Published var errorMessage: String?
    @Published var password: String = ""
    @Published var passwordErrorMessage: String?
    @Published var needsPassword = false
    @Published var showCompressSheet = false
    @Published package var showHelpSheet = false
    @Published var compressSources: [URL] = []
    @Published var compressFormat: CompressFormat = .defaultFormat
    @Published var compressionLevel = 5
    @Published var compressPassword = ""
    @Published var compressSolidArchive = false
    @Published var compressDmgAppInstaller = false
    /// When format is ZIP, write a comic-book ZIP (`.cbz`) instead of `.zip`.
    @Published var compressSaveAsComicBookZip = false
    /// ZIP member method. Ignored for every other format, and ignored at Store.
    @Published var compressZipMethod: ZipCompressionMethod = .deflate
    @Published var compressSplitVolume: SplitVolumePreset = .off
    @Published var verifyAfterCompress = true
    @Published package var isCompressing = false
    @Published var compressProgress: Double = 0
    @Published var compressProgressMessage = "Preparing…"
    @Published var compressProgressIndeterminate = false
    @Published package var isDropTargeted = false
    @Published private(set) var isPreviewing = false
    @Published var progressOperationTitle = "Creating Archive"
    @Published var showRemoveConfirmation = false
    @Published var showAddReplaceConfirmation = false
    @Published private(set) var removeConfirmationMessage = ""
    @Published private(set) var addReplaceConfirmationMessage = ""

    private var compressionHandle: ProcessRunner.Handle?
    /// Cancels in-flight extract / open / verify subprocesses when closing or switching archives.
    private var operationHandle: ProcessRunner.Handle?
    /// Cancels the active archive list process when reloading or closing.
    private var loadHandle: ProcessRunner.Handle?
    private var folderIndex: ArchiveFolderIndex?
    private var entriesByLookupKey: [String: ArchiveEntry] = [:]
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?
    private var operationGeneration = 0
    private var archiveAccessTokens: [SecurityScopedAccess.Token] = []
    private var previewGeneration = 0
    private var dragOutPrepared: [String: URL] = [:]
    private var dragOutTasks: [String: Task<Void, Never>] = [:]
    private var dragOutHandles: [String: ProcessRunner.Handle] = [:]
    private var compressAccessTokens: [SecurityScopedAccess.Token] = []
    private var compressGeneration = 0
    /// True while Create Archive holds `compressAccessTokens` and must release them if the job is cancelled by closing.
    private var compressOwnsAccess = false
    private var pendingFinderExtract = false
    private var pendingFinderExtractURL: URL?
    private var pendingFinderExtractRest: [URL] = []
    private var pendingAddURLs: [URL] = []
    private var pendingAddTokens: [SecurityScopedAccess.Token] = []
    /// Files dropped together with an archive, added once that archive has loaded.
    private var pendingMixedDropURLs: [URL] = []
    private var pendingMixedDropTokens: [SecurityScopedAccess.Token] = []
    private var pendingRemoveEntries: [ArchiveEntry] = []
    private var pendingMultiOpenNote: String?

    package init() {
        AppSettings.applyCompressionDefaults(to: self)
    }

    var breadcrumbSegments: [(label: String, path: String)] {
        var segments: [(String, String)] = [("Archive", "")]
        guard !currentPath.isEmpty else { return segments }

        var accumulated = ""
        for component in currentPath.split(separator: "/") {
            accumulated = accumulated.isEmpty ? String(component) : accumulated + "/" + component
            segments.append((String(component), accumulated))
        }
        return segments
    }

    var isBrowsingArchive: Bool {
        listing != nil
    }

    package var hasOpenArchive: Bool {
        archiveURL != nil
    }

    var canMutateOpenArchive: Bool {
        listing != nil
            && archiveURL.map { ArchiveFormatCatalog.supportsMutation($0) } == true
            && ToolLocator.isSevenZipAvailable
    }

    var mutationUnavailableReason: String? {
        guard listing != nil, let archiveURL else { return nil }
        if !ToolLocator.isSevenZipAvailable {
            return "Adding and removing files requires 7-Zip."
        }
        if !ArchiveFormatCatalog.supportsMutation(archiveURL) {
            return ArchiveFormatCatalog.mutationUnsupportedMessage(for: archiveURL)
        }
        return nil
    }

    private var isBusy: Bool {
        isLoading || isCompressing || isPreviewing
            || showRemoveConfirmation || showAddReplaceConfirmation
    }

    package func closeArchive() {
        loadTask?.cancel()
        loadHandle?.cancel()
        compressionHandle?.cancel()
        operationHandle?.cancel()
        loadGeneration += 1
        operationGeneration += 1
        compressGeneration += 1
        previewGeneration += 1
        isPreviewing = false
        if isCompressing {
            isCompressing = false
            compressionHandle = nil
            if compressOwnsAccess {
                compressOwnsAccess = false
                releaseCompressAccess()
            }
        }
        clearDragOutCache()
        QLPreviewPanel.shared()?.orderOut(nil)
        QuickLookCoordinator.shared.previewURL = nil
        releaseSecurityScopedAccess()

        archiveURL = nil
        listing = nil
        currentPath = ""
        selection.removeAll()
        password = ""
        passwordErrorMessage = nil
        needsPassword = false
        errorMessage = nil
        isLoading = false
        showRemoveConfirmation = false
        showAddReplaceConfirmation = false
        pendingFinderExtract = false
        pendingFinderExtractURL = nil
        pendingFinderExtractRest = []
        pendingRemoveEntries = []
        pendingMultiOpenNote = nil
        clearPendingAdd()
        clearPendingMixedDrop()

        rebuildFolderIndex()
        statusMessage = "Open an archive to browse its contents."
    }

    package func openArchive(_ url: URL, accessTokens: [SecurityScopedAccess.Token] = []) {
        loadTask?.cancel()
        loadHandle?.cancel()
        // Cancel extract/open/verify against the previous archive; loadArchive bumps loadGeneration.
        operationHandle?.cancel()
        compressionHandle?.cancel()
        // Finder open and a drop do not go through the menus, which are disabled while busy.
        // Retire the create, add, or remove the same way closing does, so its finish
        // does not leave this archive busy or replace its status line.
        compressGeneration += 1
        if isCompressing {
            isCompressing = false
            compressionHandle = nil
            if compressOwnsAccess {
                compressOwnsAccess = false
                releaseCompressAccess()
            }
        }
        operationGeneration += 1
        previewGeneration += 1
        isPreviewing = false
        QLPreviewPanel.shared()?.orderOut(nil)
        QuickLookCoordinator.shared.previewURL = nil
        clearDragOutCache()
        releaseSecurityScopedAccess()

        let standardized = url.standardizedFileURL
        let canonical = ArchiveFormatCatalog.canonicalArchiveURL(for: standardized)
        if pendingFinderExtractURL?.path != canonical.path {
            pendingFinderExtract = false
            pendingFinderExtractURL = nil
            pendingFinderExtractRest = []
        }
        if !SplitArchive.sameVolumePath(canonical.path, standardized.path, volumeOf: standardized),
           !FileManager.default.fileExists(atPath: canonical.path) {
            archiveURL = nil
            listing = nil
            rebuildFolderIndex()
            errorMessage = ArchiveError.splitFirstVolumeMissing(canonical.lastPathComponent).localizedDescription
            statusMessage = "Open the first volume of this split archive."
            return
        }

        clearPendingMixedDrop()
        archiveURL = canonical
        currentPath = ""
        selection.removeAll()
        password = ""
        passwordErrorMessage = nil
        errorMessage = nil
        needsPassword = false
        listing = nil
        rebuildFolderIndex()
        let volumes = SplitArchive.set(for: canonical)?.volumes ?? [canonical]
        acquireSecurityScopedAccess(for: volumes, capturedTokens: accessTokens)
        loadArchive()
    }

    /// Start a cancellable archive operation (extract / open / verify / preview).
    private func beginOperationHandle() -> ProcessRunner.Handle {
        // Bump first so the operation we just cancelled cannot clear this one's busy flag.
        operationGeneration += 1
        operationHandle?.cancel()
        let handle = ProcessRunner.Handle()
        operationHandle = handle
        return handle
    }

    /// Start add/remove. Cancels any in-flight compress or mutation process first.
    private func beginMutationHandle() -> ProcessRunner.Handle {
        compressionHandle?.cancel()
        operationHandle?.cancel()
        operationGeneration += 1
        let handle = ProcessRunner.Handle()
        compressionHandle = handle
        return handle
    }

    func unlockArchiveWithPassword() {
        passwordErrorMessage = nil
        loadArchive()
    }

    func loadArchive() {
        guard let archiveURL else { return }

        // Always bump generation so a cancelled prior load (e.g. password retry) cannot
        // clear isLoading while a newer load with the same generation is still running.
        loadTask?.cancel()
        loadHandle?.cancel()
        loadGeneration += 1
        let generation = loadGeneration
        let requestURL = archiveURL
        let requestPassword = password.isEmpty ? nil : password
        let handle = ProcessRunner.Handle()
        loadHandle = handle

        isLoading = true
        errorMessage = nil
        statusMessage = "Reading \(requestURL.lastPathComponent)..."

        loadTask = Task {
            defer {
                if generation == loadGeneration {
                    isLoading = false
                }
            }
            do {
                let result = try await ArchiveEngine.list(
                    url: requestURL,
                    password: requestPassword,
                    handle: handle
                )
                guard !Task.isCancelled,
                      generation == loadGeneration,
                      archiveURL == requestURL else { return }

                listing = result
                rebuildFolderIndex()
                needsPassword = false
                passwordErrorMessage = nil
                statusMessage = result.summary
                if let note = pendingMultiOpenNote {
                    pendingMultiOpenNote = nil
                    statusMessage = "\(result.summary) \(note)"
                }
                let mixedDropURLs = pendingMixedDropURLs
                let mixedDropTokens = pendingMixedDropTokens
                clearPendingMixedDrop()
                if !mixedDropURLs.isEmpty {
                    let openedName = requestURL.lastPathComponent
                    Task { @MainActor in
                        guard self.archiveURL == requestURL else { return }
                        if self.canMutateOpenArchive {
                            self.requestAddToOpenArchive(mixedDropURLs, tokens: mixedDropTokens)
                        } else {
                            let reason = self.mutationUnavailableReason
                                ?? "This archive cannot be modified."
                            self.errorMessage = "Opened \(openedName). \(mixedDropURLs.count) other item(s) were not added. \(reason)"
                        }
                    }
                }
                let continueFinderExtract = pendingFinderExtract && pendingFinderExtractURL?.path == requestURL.path
                let finderExtractRest = continueFinderExtract ? pendingFinderExtractRest : []
                if continueFinderExtract {
                    pendingFinderExtract = false
                    pendingFinderExtractURL = nil
                    pendingFinderExtractRest = []
                    let parent = requestURL.deletingLastPathComponent()
                    let tokens = SecurityScopedAccess.captureTokens(for: [parent])
                    await self.extractAllToNamedFolder(in: parent, destinationTokens: tokens)
                    if !finderExtractRest.isEmpty {
                        await self.extractFinderArchives(finderExtractRest, extraTokens: [])
                    }
                }
            } catch ArchiveError.cancelled {
                guard generation == loadGeneration else { return }
                // Superseded by a newer load or close — leave UI to the new operation.
            } catch ArchiveError.passwordRequired {
                guard !Task.isCancelled,
                      generation == loadGeneration,
                      archiveURL == requestURL else { return }

                needsPassword = true
                listing = nil
                rebuildFolderIndex()
                passwordErrorMessage = password.isEmpty
                    ? nil
                    : "Incorrect password. Try again."
                statusMessage = "Password required."
            } catch {
                guard !Task.isCancelled,
                      generation == loadGeneration,
                      archiveURL == requestURL else { return }

                let message = error.localizedDescription
                closeArchive()
                errorMessage = message
                statusMessage = "Failed to open archive."
            }
        }
    }

    func navigateTo(path: String) {
        currentPath = path
        selection.removeAll()
        refreshVisibleEntries()
    }

    func openSelectedEntry() {
        guard !isBusy else { return }
        guard let entry = selectedVisibleEntries().first else {
            errorMessage = "Select a file or folder to open."
            return
        }
        openEntry(entry)
    }

    func entry(atVisibleRow row: Int) -> ArchiveEntry? {
        guard row >= 0, row < visibleEntries.count else { return nil }
        return visibleEntries[row]
    }

    func openEntry(_ entry: ArchiveEntry) {
        guard !isBusy else { return }
        if entry.isDirectory {
            navigateTo(path: entry.normalizedPath)
            return
        }
        Task { await openFile(entry) }
    }

    func extractSelected(preservePaths: Bool = false) {
        guard listing != nil, !isBusy else { return }
        let selectedEntries = selectedVisibleEntries().map { canonicalEntry(for: $0) }
        guard !selectedEntries.isEmpty else {
            errorMessage = "Select one or more items to extract."
            return
        }
        if refuseTruncatedFolderExtract(selectedEntries) { return }
        let hasFolders = selectedEntries.contains(where: \.isDirectory)
        chooseDestination { destination, tokens in
            Task {
                await self.extract(
                    entries: selectedEntries,
                    to: destination,
                    preservePaths: preservePaths || hasFolders,
                    destinationTokens: tokens
                )
            }
        }
    }

    func extractEntry(_ entry: ArchiveEntry, preservePaths: Bool = false) {
        guard listing != nil, !isBusy else { return }
        let canonical = canonicalEntry(for: entry)
        if refuseTruncatedFolderExtract([canonical]) { return }
        chooseDestination { destination, tokens in
            Task {
                await self.extract(
                    entries: [canonical],
                    to: destination,
                    preservePaths: preservePaths,
                    destinationTokens: tokens
                )
            }
        }
    }

    func extractAll() {
        guard archiveURL != nil, !isBusy else { return }
        chooseDestination { destination, tokens in
            Task { await self.extractAll(to: destination, destinationTokens: tokens) }
        }
    }

    func extractAllToFolder() {
        guard archiveURL != nil, !isBusy else { return }
        chooseDestination { destination, tokens in
            Task { await self.extractAllToNamedFolder(in: destination, destinationTokens: tokens) }
        }
    }

    package func handleFinderExtract(_ urls: [URL], tokens: [SecurityScopedAccess.Token] = []) {
        FinderServices.log("handleFinderExtract \(urls.map(\.path).joined(separator: ", "))")
        let archives = SplitArchive.uniqueCanonicalArchives(
            from: urls.map(\.standardizedFileURL).filter { ArchiveFormatCatalog.isArchive($0) }
        )
        guard !archives.isEmpty else {
            errorMessage = urls.isEmpty
                ? "Finder did not send any files. Try the command again, or drag the archive onto ArchivePeek."
                : "“\(urls[0].lastPathComponent)” is not a recognized archive. Use Extract Here on a ZIP, 7z, RAR, TAR, or similar file."
            return
        }
        appendCompressTokens(tokens)
        Task { await extractFinderArchives(archives, extraTokens: tokens) }
    }

    package func handleFinderCreate(_ urls: [URL], tokens: [SecurityScopedAccess.Token] = []) {
        FinderServices.log("handleFinderCreate \(urls.map(\.path).joined(separator: ", "))")
        let items = urls.map(\.standardizedFileURL).filter { url in
            // A symlink is a real item even when the target is missing. Check that
            // before fileExists, which follows the link and can hang on a dead mount.
            if CompressionSupport.isSymbolicLink(url) { return true }
            return FileManager.default.fileExists(atPath: url.path)
        }
        guard !items.isEmpty else {
            errorMessage = urls.isEmpty
                ? "Finder did not send any files. Try the command again, or drag items onto ArchivePeek."
                : "Could not read the selected items."
            return
        }
        AppSettings.applyCompressionDefaults(to: self)
        if !compressFormat.isCreatable {
            compressFormat = .zip
        }
        compressSplitVolume = .off
        showCompressSheet = false
        compressSources = items
        appendCompressTokens(tokens)
        if tokens.isEmpty {
            appendCompressTokens(SecurityScopedAccess.captureTokens(for: items))
        }

        let parent: URL
        if items.count == 1 {
            parent = items[0].deletingLastPathComponent()
        } else {
            parent = items[0].deletingLastPathComponent()
        }
        let proposed = CompressionSupport.proposedArchiveName(
            for: items,
            format: compressFormat,
            comicBookZip: saveAsComicBookZip
        )
        let destination = CompressionSupport.uniqueArchiveURL(
            proposedName: proposed,
            in: parent,
            format: compressFormat,
            comicBookZip: saveAsComicBookZip
        )
        retainCompressAccess(for: destination.deletingLastPathComponent())
        Task { await compress(to: destination) }
    }

    private func extractFinderArchives(
        _ archives: [URL],
        extraTokens: [SecurityScopedAccess.Token]
    ) async {
        var revealed: [URL] = []
        for archive in archives {
            let source = ArchiveFormatCatalog.canonicalArchiveURL(for: archive)
            let parent = source.deletingLastPathComponent()
            var tokens = extraTokens
            tokens.append(contentsOf: SecurityScopedAccess.captureTokens(for: [source, parent]))
            _ = SecurityScopedAccess.activate(tokens)
            defer { SecurityScopedAccess.releaseAll(&tokens) }

            let folder = PathSafety.uniqueChildDirectory(
                named: ArchiveFormatCatalog.displayBasename(for: source),
                in: parent
            )
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                errorMessage = "Could not create folder “\(folder.lastPathComponent)”: \(error.localizedDescription)"
                statusMessage = "Extraction failed."
                return
            }

            let handle = beginOperationHandle()
            let generation = operationGeneration
            isLoading = true
            defer {
                if generation == operationGeneration {
                    isLoading = false
                }
            }
            statusMessage = "Extracting \(source.lastPathComponent)…"
            do {
                try await ArchiveEngine.extractAll(
                    from: source,
                    to: folder,
                    password: nil,
                    handle: handle
                )
                guard generation == operationGeneration else { return }
                revealed.append(folder)
            } catch ArchiveError.passwordRequired {
                removeDirectoryIfEmpty(folder)
                guard generation == operationGeneration else { return }
                pendingFinderExtract = true
                pendingFinderExtractURL = source
                if let index = archives.firstIndex(where: {
                    ArchiveFormatCatalog.canonicalArchiveURL(for: $0).path == source.path
                }) {
                    pendingFinderExtractRest = Array(archives.suffix(from: archives.index(after: index)))
                } else {
                    pendingFinderExtractRest = []
                }
                openArchive(source, accessTokens: SecurityScopedAccess.captureTokens(for: [source]))
                statusMessage = "Enter the password, then extraction continues."
                return
            } catch ArchiveError.cancelled {
                removeDirectoryIfEmpty(folder)
                guard generation == operationGeneration else { return }
                statusMessage = "Extraction cancelled."
                return
            } catch {
                removeDirectoryIfEmpty(folder)
                guard generation == operationGeneration else { return }
                errorMessage = error.localizedDescription
                statusMessage = "Extraction failed."
                return
            }
        }
        if !revealed.isEmpty {
            statusMessage = revealed.count == 1
                ? "Extracted to \(revealed[0].path)."
                : "Extracted \(revealed.count) archives."
            NSWorkspace.shared.activateFileViewerSelecting(revealed)
        }
    }

    /// Finder Extract Here creates the folder before listing. A password prompt, cancel,
    /// or failure should not leave that empty folder behind, or the next extract is named
    /// “Name 2”. A partial extract is not empty and stays.
    private func removeDirectoryIfEmpty(_ url: URL) {
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: url.path),
              children.isEmpty else { return }
        try? FileManager.default.removeItem(at: url)
    }

    package func handleDroppedURLs(_ urls: [URL]) {
        let standardized = urls.map { $0.standardizedFileURL }
        let tokens = SecurityScopedAccess.captureTokens(for: standardized)
        let archives = SplitArchive.uniqueCanonicalArchives(
            from: standardized.filter { ArchiveFormatCatalog.isArchive($0) }
        )
        let compressibles = standardized.filter { url in
            !ArchiveFormatCatalog.isArchive(url)
        }

        if let archive = archives.first {
            let related = Set(
                standardized
                    .filter { ArchiveFormatCatalog.isArchive($0) }
                    .map { ArchiveFormatCatalog.canonicalArchiveURL(for: $0).path.lowercased() }
            )
            let archiveTokens = tokens.filter { token in
                related.contains(ArchiveFormatCatalog.canonicalArchiveURL(for: token.url).path.lowercased())
                    || token.url.path.compare(archive.path, options: [.caseInsensitive, .literal]) == .orderedSame
            }
            openArchive(archive, accessTokens: archiveTokens)
            if archives.count > 1 {
                statusMessage = "Opened \(archive.lastPathComponent). \(archives.count - 1) additional archive(s) were not opened."
            }
            if !compressibles.isEmpty {
                let compressTokens = tokens.filter { token in
                    compressibles.contains(token.url)
                }
                pendingMixedDropURLs = compressibles
                pendingMixedDropTokens = compressTokens
            }
            return
        }

        guard !compressibles.isEmpty else {
            if archives.isEmpty {
                errorMessage = "Drop archives to open them, or files and folders to compress."
            }
            return
        }

        let compressTokens = tokens.filter { token in
            compressibles.contains(token.url)
        }

        if listing != nil, archives.isEmpty, !showCompressSheet {
            if canMutateOpenArchive {
                requestAddToOpenArchive(compressibles, tokens: compressTokens)
            } else {
                errorMessage = mutationUnavailableReason
                    ?? "This archive cannot be modified. Use Compress to create a new archive."
            }
            return
        }

        integrateCompressSources(compressibles, tokens: compressTokens)
        if archives.isEmpty {
            presentCompressSheet()
        } else {
            statusMessage = "Opened \(archives[0].lastPathComponent). Added \(compressibles.count) item(s) to compress."
        }
    }

    func prepareDragOut(for entry: ArchiveEntry) {
        guard let archiveURL else { return }
        let canonical = canonicalEntry(for: entry)
        let key = canonical.path
        guard dragOutPrepared[key] == nil, dragOutTasks[key] == nil else { return }

        let sourceArchive = archiveURL
        let requestPassword = password.isEmpty ? nil : password
        let accessTokens = archiveAccessTokens
        let catalogEntries = listing?.entries ?? []
        let handle = ProcessRunner.Handle()
        dragOutHandles[key]?.cancel()
        dragOutHandles[key] = handle

        dragOutTasks[key] = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                _ = SecurityScopedAccess.activate(accessTokens)
                defer { SecurityScopedAccess.deactivate(accessTokens) }

                let extracted = try await ArchiveEngine.extractToTemp(
                    entry: canonical,
                    from: sourceArchive,
                    password: requestPassword,
                    catalogEntries: catalogEntries,
                    handle: handle
                )
                await MainActor.run {
                    guard self.archiveURL == sourceArchive, self.dragOutHandles[key] === handle else { return }
                    self.dragOutPrepared[key] = extracted
                    self.dragOutTasks[key] = nil
                    self.clearDragHandle(handle, for: key)
                }
            } catch {
                await MainActor.run {
                    guard self.archiveURL == sourceArchive, self.dragOutHandles[key] === handle else { return }
                    self.dragOutTasks[key] = nil
                    self.clearDragHandle(handle, for: key)
                }
            }
        }
    }

    func preparedDragURL(for entry: ArchiveEntry) -> URL? {
        dragOutPrepared[canonicalEntry(for: entry).path]
    }

    func writeDraggedEntryToPromise(_ entry: ArchiveEntry, url: URL, completion: @escaping (Error?) -> Void) {
        guard let archiveURL else {
            completion(ArchiveError.invalidSelection)
            return
        }
        let canonical = canonicalEntry(for: entry)
        let sourceArchive = archiveURL
        let requestPassword = password.isEmpty ? nil : password
        let accessTokens = archiveAccessTokens
        let key = canonical.path
        let handle = ProcessRunner.Handle()
        dragOutHandles[key]?.cancel()
        dragOutHandles[key] = handle

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(ArchiveError.cancelled) }
                return
            }
            do {
                let extracted: URL
                let catalogEntries = await MainActor.run { self.listing?.entries ?? [] }
                if let cached = await MainActor.run(body: { self.preparedDragURL(for: canonical) }) {
                    extracted = cached
                } else {
                    _ = SecurityScopedAccess.activate(accessTokens)
                    defer { SecurityScopedAccess.deactivate(accessTokens) }
                    extracted = try await ArchiveEngine.extractToTemp(
                        entry: canonical,
                        from: sourceArchive,
                        password: requestPassword,
                        catalogEntries: catalogEntries,
                        handle: handle
                    )
                }

                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                try FileManager.default.copyItem(at: extracted, to: url)
                await MainActor.run { self.clearDragHandle(handle, for: key) }
                DispatchQueue.main.async {
                    completion(nil)
                }
            } catch {
                await MainActor.run { self.clearDragHandle(handle, for: key) }
                DispatchQueue.main.async {
                    completion(error)
                }
            }
        }
    }

    package func presentCompressSheet(with sources: [URL] = []) {
        AppSettings.applyCompressionDefaults(to: self)
        if !sources.isEmpty {
            mergeCompressSources(sources)
        }
        showCompressSheet = true
    }

    func closeCompressSheet() {
        showCompressSheet = false
        compressPassword = ""
        compressSources.removeAll()
        compressDmgAppInstaller = AppSettings.defaultDmgAppInstaller
        compressSaveAsComicBookZip = AppSettings.defaultComicBookZip && AppSettings.defaultCompressFormat.isZip
        releaseCompressAccess()
    }

    /// True when ZIP output should use the comic-book (`.cbz`) extension.
    var saveAsComicBookZip: Bool {
        compressFormat.isZip && compressSaveAsComicBookZip
    }

    var canCreateDmgAppInstaller: Bool {
        compressFormat.isDmg &&
            !compressSources.isEmpty &&
            !CompressionSupport.applicationBundles(in: compressSources).isEmpty
    }

    func addCompressSources() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = "Select the folder or files to compress. Pick everything in this one step to avoid extra permission prompts."
        panel.prompt = "Add"
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls.map { $0.standardizedFileURL }
            let tokens = SecurityScopedAccess.captureTokens(for: urls)
            Task { @MainActor in
                self.integrateCompressSources(urls, tokens: tokens)
            }
        }
    }

    func removeCompressSource(_ url: URL) {
        let standardized = url.standardizedFileURL
        compressSources.removeAll { $0 == standardized }
        SecurityScopedAccess.removeToken(for: standardized, from: &compressAccessTokens)
    }

    func cancelCompression() {
        compressionHandle?.cancel()
        statusMessage = "Stopping…"
    }

    func presentAddFilesPanel() {
        guard listing != nil, !isBusy else { return }
        guard canMutateOpenArchive else {
            errorMessage = mutationUnavailableReason
                ?? "This archive cannot be modified."
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.prompt = "Add"
        panel.message = currentPath.isEmpty
            ? "Choose files or folders to add to the archive."
            : "Choose files or folders to add to “\(currentPath)”."
        panel.begin { [weak self] response in
            guard let self, response == .OK else { return }
            let urls = panel.urls.map { $0.standardizedFileURL }
            guard !urls.isEmpty else { return }
            let tokens = SecurityScopedAccess.captureTokens(for: urls)
            self.requestAddToOpenArchive(urls, tokens: tokens)
        }
    }

    func requestRemoveSelected() {
        requestRemove(selectedVisibleEntries())
    }

    func requestRemoveEntry(_ entry: ArchiveEntry) {
        requestRemove([canonicalEntry(for: entry)])
    }

    func confirmRemoveSelected() {
        showRemoveConfirmation = false
        let entries = pendingRemoveEntries
        pendingRemoveEntries = []
        guard !entries.isEmpty else { return }
        guard !isLoading, !isCompressing, !isPreviewing else { return }
        Task { await removeFromOpenArchive(entries) }
    }

    func confirmAddReplacingExisting() {
        showAddReplaceConfirmation = false
        let urls = pendingAddURLs
        let tokens = pendingAddTokens
        clearPendingAdd()
        guard !urls.isEmpty else { return }
        guard !isLoading, !isCompressing, !isPreviewing else { return }
        Task { await addToOpenArchive(urls, tokens: tokens) }
    }

    func cancelPendingAdd() {
        showAddReplaceConfirmation = false
        clearPendingAdd()
    }

    func chooseCompressDestination() {
        guard !compressSources.isEmpty else {
            errorMessage = ArchiveError.invalidSelection.localizedDescription
            return
        }

        if compressFormat.requiresSingleFile && compressSources.count != 1 {
            errorMessage = "\(compressFormat.label) archives can only contain a single file."
            return
        }
        if !compressFormat.isCreatable {
            compressFormat = .zip
        }
        if compressSplitVolume.isEnabled, !compressFormat.supportsSplitVolumes {
            compressSplitVolume = .off
        }
        if compressSaveAsComicBookZip {
            compressSplitVolume = .off
        }

        // App installer layout is DMG-only. Ignore a stale true flag on ZIP/7z/etc.
        // (Previously: defaultDmgAppInstaller + non-DMG format always failed Create Archive.)
        if compressFormat.isDmg && compressDmgAppInstaller && !canCreateDmgAppInstaller {
            errorMessage = "App installer layout requires at least one top-level .app bundle. Use DMG with a selected .app, or turn off App installer layout."
            return
        }
        if !compressFormat.isDmg {
            compressDmgAppInstaller = false
        }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        let comicBookZip = saveAsComicBookZip
        panel.nameFieldStringValue = CompressionSupport.proposedArchiveName(
            for: compressSources,
            format: compressFormat,
            comicBookZip: comicBookZip
        )
        panel.allowedContentTypes = allowedSaveTypes(for: compressFormat, comicBookZip: comicBookZip)
        panel.prompt = "Create"
        if compressSplitVolume.isEnabled {
            panel.message = "Split archives are saved as numbered volumes (Name.7z.001, Name.zip.001, …) in the same folder. Save outside the folder being compressed."
        } else {
            panel.message = "Save the archive outside the folder being compressed (for example, on Desktop)."
        }
        let format = compressFormat

        panel.begin { response in
            guard response == .OK, let picked = panel.url else { return }
            let destination = CompressionSupport.normalizedArchiveURL(
                picked.standardizedFileURL,
                format: format,
                comicBookZip: comicBookZip
            )
            let destinationTokens = SecurityScopedAccess.captureTokens(for: [destination])
            Task { @MainActor in
                if self.compressSplitVolume.isEnabled {
                    let collisions = CompressionSupport.existingSplitDestinations(for: destination)
                    if !collisions.isEmpty {
                        let names = collisions.prefix(6).map(\.lastPathComponent).joined(separator: ", ")
                        let extra = collisions.count > 6 ? " and \(collisions.count - 6) more" : ""
                        let alert = NSAlert()
                        alert.messageText = "Replace existing volumes?"
                        alert.informativeText = "These files already exist and will be replaced: \(names)\(extra)"
                        alert.addButton(withTitle: "Replace")
                        alert.addButton(withTitle: "Cancel")
                        alert.alertStyle = .warning
                        if alert.runModal() != .alertFirstButtonReturn {
                            return
                        }
                    }
                }
                self.appendCompressTokens(destinationTokens)
                self.showCompressSheet = false
                await self.compress(to: destination)
            }
        }
    }

    private func allowedSaveTypes(for format: CompressFormat, comicBookZip: Bool = false) -> [UTType] {
        // Prefer the dedicated CBZ UTI (conforms to public.zip-archive) so Finder uses a ZIP-style
        // icon instead of mapping through com.archivepeek.archive / another comic app’s icon.
        if format.isZip && comicBookZip {
            if let cbz = UTType(ArchiveFormatCatalog.cbzTypeIdentifier) {
                return [cbz]
            }
            return [.zip]
        }
        let ext = format.outputExtension(comicBookZip: comicBookZip)
        if let type = UTType(filenameExtension: ext) {
            return [type]
        }
        return [.data]
    }

    func verifyOpenArchive() {
        guard let archiveURL, !isBusy else { return }
        Task {
            await verifyArchive(
                at: archiveURL,
                password: password.isEmpty ? nil : password,
                label: archiveURL.lastPathComponent
            )
        }
    }

    func quickLookSelected() {
        guard listing != nil, !isBusy else { return }
        guard let entry = selectedFileEntries().first else {
            errorMessage = "Select a file to preview."
            return
        }
        Task { await preview(entry) }
    }

    func previewEntry(_ entry: ArchiveEntry) {
        guard listing != nil, !entry.isDirectory, !isBusy else { return }
        Task { await preview(entry) }
    }

    private func extract(
        entries: [ArchiveEntry],
        to destination: URL,
        preservePaths: Bool,
        destinationTokens: [SecurityScopedAccess.Token]
    ) async {
        guard let archiveURL else { return }
        if refuseTruncatedFolderExtract(entries) { return }
        let sourceArchive = archiveURL
        let requestPassword = password.isEmpty ? nil : password

        // Prefer bookmarks captured in the panel callback (before the async hop).
        var heldTokens = destinationTokens
        if heldTokens.isEmpty {
            heldTokens = SecurityScopedAccess.captureTokens(for: [
                destination,
                destination.deletingLastPathComponent(),
            ])
        }
        _ = SecurityScopedAccess.activate(heldTokens)
        defer { SecurityScopedAccess.releaseAll(&heldTokens) }

        let handle = beginOperationHandle()
        let generation = operationGeneration
        isLoading = true
        defer {
            if generation == operationGeneration {
                isLoading = false
            }
        }
        let expanded = expandEntriesIncludingFolderChildren(entries)
        statusMessage = "Extracting \(expanded.count) item(s)..."
        do {
            try await ArchiveEngine.extract(
                entries: expanded,
                from: sourceArchive,
                to: destination,
                preservePaths: preservePaths,
                password: requestPassword,
                handle: handle
            )
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }

            statusMessage = "Extracted \(entries.count) item(s) to \(destination.path)."
            let revealed = entries.compactMap { entry -> URL? in
                if preservePaths {
                    return try? PathSafety.resolvedURL(forEntryPath: entry.path, in: destination)
                }
                return destination.appendingPathComponent(entry.displayName)
            }
            if !revealed.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(revealed)
            }
        } catch ArchiveError.cancelled {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            statusMessage = "Extraction cancelled."
        } catch {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Extraction failed."
        }
    }

    @discardableResult
    private func extractAll(
        to destination: URL,
        destinationTokens: [SecurityScopedAccess.Token]
    ) async -> Bool {
        guard let archiveURL else { return false }
        let sourceArchive = archiveURL

        var heldTokens = destinationTokens
        if heldTokens.isEmpty {
            heldTokens = SecurityScopedAccess.captureTokens(for: [
                destination,
                destination.deletingLastPathComponent(),
            ])
        }
        _ = SecurityScopedAccess.activate(heldTokens)
        defer { SecurityScopedAccess.releaseAll(&heldTokens) }

        let handle = beginOperationHandle()
        let generation = operationGeneration
        isLoading = true
        defer {
            if generation == operationGeneration {
                isLoading = false
            }
        }
        statusMessage = "Extracting all contents..."
        do {
            try await ArchiveEngine.extractAll(
                from: sourceArchive,
                to: destination,
                password: password.isEmpty ? nil : password,
                handle: handle
            )
            guard generation == operationGeneration, archiveURL == sourceArchive else { return false }
            statusMessage = "Extracted archive to \(destination.path)."
            NSWorkspace.shared.activateFileViewerSelecting([destination])
            return true
        } catch ArchiveError.cancelled {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return false }
            statusMessage = "Extraction cancelled."
            return false
        } catch {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return false }
            errorMessage = error.localizedDescription
            statusMessage = "Extraction failed."
            return false
        }
    }

    private func extractAllToNamedFolder(
        in destination: URL,
        destinationTokens: [SecurityScopedAccess.Token]
    ) async {
        let generation = operationGeneration
        guard let archiveURL else { return }
        let sourceArchive = archiveURL

        var heldTokens = destinationTokens
        if heldTokens.isEmpty {
            heldTokens = SecurityScopedAccess.captureTokens(for: [
                destination,
                destination.deletingLastPathComponent(),
            ])
        }
        _ = SecurityScopedAccess.activate(heldTokens)
        defer { SecurityScopedAccess.releaseAll(&heldTokens) }

        let folder = PathSafety.uniqueChildDirectory(
            named: ArchiveFormatCatalog.displayBasename(for: sourceArchive),
            in: destination
        )

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            errorMessage = "Could not create folder “\(folder.lastPathComponent)”: \(error.localizedDescription)"
            statusMessage = "Extraction failed."
            return
        }

        let succeeded = await extractAll(to: folder, destinationTokens: destinationTokens)
        // Cancel, a password prompt, or a failed extract must not leave the empty
        // folder behind, or the next extract is named “Name 2”. A partial extract stays.
        if !succeeded {
            removeDirectoryIfEmpty(folder)
            return
        }
        guard archiveURL == sourceArchive else { return }
        statusMessage = "Extracted archive to \(folder.path)."
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    private func openFile(_ entry: ArchiveEntry) async {
        guard let archiveURL else { return }
        let sourceArchive = archiveURL
        let canonical = canonicalEntry(for: entry)
        let handle = beginOperationHandle()
        let generation = operationGeneration
        isLoading = true
        defer {
            if generation == operationGeneration {
                isLoading = false
            }
        }
        statusMessage = "Opening \(canonical.displayName)..."
        do {
            let extracted = try await ArchiveEngine.extractToTemp(
                entry: canonical,
                from: sourceArchive,
                password: password.isEmpty ? nil : password,
                catalogEntries: listing?.entries ?? [],
                handle: handle
            )
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            NSWorkspace.shared.open(extracted)
            statusMessage = "Opened \(canonical.displayName)."
        } catch ArchiveError.cancelled {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            statusMessage = "Open cancelled."
        } catch {
            guard generation == operationGeneration, archiveURL == sourceArchive else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Could not open file."
        }
    }

    private func verifyArchive(at url: URL, password: String?, label: String) async {
        let requestURL = archiveURL
        let accessTokens = archiveAccessTokens
        let handle = beginOperationHandle()
        let generation = operationGeneration
        isLoading = true
        defer {
            if generation == operationGeneration {
                isLoading = false
            }
        }
        errorMessage = nil
        statusMessage = "Verifying \(label)…"
        do {
            let message = try await ArchiveEngine.verifyIntegrity(
                url: url,
                password: password,
                accessTokens: accessTokens,
                handle: handle
            )
            guard generation == operationGeneration, archiveURL == requestURL else { return }
            statusMessage = message.localizedCaseInsensitiveContains("passed")
                ? "Integrity check passed for \(label)."
                : message
        } catch ArchiveError.cancelled {
            guard generation == operationGeneration, archiveURL == requestURL else { return }
            statusMessage = "Verification cancelled."
        } catch ArchiveError.passwordRequired {
            guard generation == operationGeneration, archiveURL == requestURL else { return }
            needsPassword = true
            passwordErrorMessage = password?.isEmpty == false
                ? "Incorrect password. Try again."
                : nil
            statusMessage = "Password required to verify \(label)."
        } catch {
            guard generation == operationGeneration, archiveURL == requestURL else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Integrity check failed for \(label)."
        }
    }

    private func preview(_ entry: ArchiveEntry) async {
        previewGeneration += 1
        let generation = previewGeneration
        guard let archiveURL else { return }
        let sourceArchive = archiveURL
        let canonical = canonicalEntry(for: entry)
        let requestPassword = password.isEmpty ? nil : password
        let accessTokens = archiveAccessTokens
        let catalogEntries = listing?.entries ?? []
        let handle = beginOperationHandle()
        let operationToken = operationGeneration

        isPreviewing = true
        statusMessage = "Preparing preview for \(canonical.displayName)…"
        errorMessage = nil
        defer {
            if generation == previewGeneration {
                isPreviewing = false
            }
            if operationToken == operationGeneration {
                isLoading = false
            }
        }

        do {
            let extracted = try await Task.detached(priority: .userInitiated) {
                _ = SecurityScopedAccess.activate(accessTokens)
                defer { SecurityScopedAccess.deactivate(accessTokens) }
                return try await ArchiveEngine.extractToTemp(
                    entry: canonical,
                    from: sourceArchive,
                    password: requestPassword,
                    catalogEntries: catalogEntries,
                    handle: handle
                )
            }.value

            guard generation == previewGeneration, archiveURL == sourceArchive else { return }

            TempFileRegistry.setPreviewFile(extracted)
            if let panel = QLPreviewPanel.shared() {
                panel.dataSource = QuickLookCoordinator.shared
                panel.delegate = QuickLookCoordinator.shared
                QuickLookCoordinator.shared.previewURL = extracted
                panel.reloadData()
                panel.makeKeyAndOrderFront(nil)
            } else {
                NSWorkspace.shared.open(extracted)
            }
            statusMessage = "Previewing \(canonical.displayName)."
        } catch ArchiveError.cancelled {
            guard generation == previewGeneration else { return }
            statusMessage = "Preview cancelled."
        } catch {
            guard generation == previewGeneration, archiveURL == sourceArchive else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Preview failed."
        }
    }

    private func rebuildFolderIndex() {
        guard let listing else {
            folderIndex = nil
            entriesByLookupKey = [:]
            visibleEntries = []
            return
        }
        folderIndex = ArchiveFolderIndex(entries: listing.entries)
        rebuildEntryLookup(from: listing.entries)
        refreshVisibleEntries()
    }

    private func refreshVisibleEntries() {
        visibleEntries = folderIndex?.children(at: currentPath) ?? []
    }

    private func rebuildEntryLookup(from entries: [ArchiveEntry]) {
        var lookup: [String: ArchiveEntry] = [:]
        for entry in entries {
            for key in pathLookupKeys(for: entry) {
                lookup[key] = entry
            }
        }
        entriesByLookupKey = lookup
    }

    private func pathLookupKeys(for entry: ArchiveEntry) -> [String] {
        entry.lookupKeys
    }

    private func canonicalEntry(for entry: ArchiveEntry) -> ArchiveEntry {
        for key in pathLookupKeys(for: entry) {
            if let match = entriesByLookupKey[key] {
                return match
            }
        }
        return entry
    }

    private func selectedVisibleEntries() -> [ArchiveEntry] {
        visibleEntries.filter { entry in
            pathLookupKeys(for: entry).contains { selection.contains($0) }
        }
    }

    /// Folder extract expands children from the in-memory list. A truncated list
    /// would silently omit the rest, so refuse folders and still allow files.
    private func refuseTruncatedFolderExtract(_ entries: [ArchiveEntry]) -> Bool {
        guard listing?.truncated == true, entries.contains(where: \.isDirectory) else { return false }
        errorMessage = "This archive listing is truncated, so folders cannot be extracted safely. Extract individual files instead."
        return true
    }

    private func expandEntriesIncludingFolderChildren(_ entries: [ArchiveEntry]) -> [ArchiveEntry] {
        guard let listing else { return entries }
        var seen = Set<String>()
        var result: [ArchiveEntry] = []
        func include(_ entry: ArchiveEntry) {
            // Keep `Readme` and `readme` as two members. A folder and a file that share
            // a name stay distinct because the folder key ends with `/`.
            let key = entry.isDirectory ? entry.normalizedPath + "/" : entry.normalizedPath
            if seen.insert(key).inserted {
                result.append(entry)
            }
        }
        for entry in entries {
            let canonical = canonicalEntry(for: entry)
            include(canonical)
            guard canonical.isDirectory else { continue }
            let prefix = canonical.normalizedPath + "/"
            for child in listing.entries where child.normalizedPath.hasPrefix(prefix) {
                include(child)
            }
        }
        return result
    }

    private func selectedFileEntries() -> [ArchiveEntry] {
        selectedVisibleEntries()
            .filter { !$0.isDirectory }
            .map { canonicalEntry(for: $0) }
    }

    func mergeCompressSourcesFromDrop(_ urls: [URL]) {
        mergeCompressSources(urls)
    }

    private func mergeCompressSources(_ urls: [URL]) {
        let standardized = urls.map { $0.standardizedFileURL }
        let tokens = SecurityScopedAccess.captureTokens(for: standardized)
        integrateCompressSources(standardized, tokens: tokens)
    }

    private func integrateCompressSources(_ urls: [URL], tokens: [SecurityScopedAccess.Token]) {
        appendCompressTokens(tokens)
        let standardized = urls.map { $0.standardizedFileURL }
        for url in standardized where !compressSources.contains(url) {
            compressSources.append(url)
        }
        compressSources.sort { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func appendCompressTokens(_ tokens: [SecurityScopedAccess.Token]) {
        for token in tokens {
            guard !compressAccessTokens.contains(where: { $0.url == token.url }) else { continue }
            compressAccessTokens.append(token)
        }
    }

    private func retainCompressAccess(for urls: [URL]) {
        SecurityScopedAccess.retainAccess(to: urls, storage: &compressAccessTokens)
    }

    private func retainCompressAccess(for url: URL) {
        retainCompressAccess(for: [url])
    }

    private func releaseCompressAccess() {
        SecurityScopedAccess.releaseAll(&compressAccessTokens)
    }

    private func compress(to destination: URL) async {
        let sourceURLs = compressSources.map { $0.standardizedFileURL }
        guard !sourceURLs.isEmpty else { return }

        let accessTokens = compressAccessTokens
        compressGeneration += 1
        let generation = compressGeneration
        compressionHandle?.cancel()

        let comicBookZip = saveAsComicBookZip
        let archiveDestination = CompressionSupport.normalizedArchiveURL(
            destination,
            format: compressFormat,
            comicBookZip: comicBookZip
        )

        isCompressing = true
        compressOwnsAccess = true
        progressOperationTitle = "Creating Archive"
        compressProgress = 0
        compressProgressMessage = "Compressing…"
        compressProgressIndeterminate = true
        statusMessage = "Creating \(archiveDestination.lastPathComponent)…"
        errorMessage = nil

        let handle = ProcessRunner.Handle()
        compressionHandle = handle

        defer {
            if generation == compressGeneration {
                isCompressing = false
                compressionHandle = nil
                if compressOwnsAccess {
                    compressOwnsAccess = false
                    releaseCompressAccess()
                }
            }
        }

        do {
            compressProgressMessage = "Preparing…"
            statusMessage = "Preparing to compress…"
            CompressDiagnostics.reset()
            CompressDiagnostics.log("UI compress requested → \(archiveDestination.path)")

            try await ArchiveEngine.compress(
                sources: sourceURLs,
                to: archiveDestination,
                format: compressFormat,
                compressionLevel: compressionLevel,
                zipMethod: compressFormat.isZip ? compressZipMethod : .deflate,
                password: compressPassword.isEmpty ? nil : compressPassword,
                solidArchive: compressSolidArchive,
                volumeArgument: compressFormat.supportsSplitVolumes && !saveAsComicBookZip
                    ? compressSplitVolume.volumeArgument
                    : nil,
                // Never pass installer layout unless format is DMG (flag can linger from Settings).
                dmgAppInstallerLayout: compressFormat.isDmg && compressDmgAppInstaller,
                // When enabled, verify the staged sibling **before** replacing any existing file.
                verifyBeforeCommit: verifyAfterCompress,
                accessTokens: accessTokens,
                handle: handle
            ) { [weak self] update in
                Task { @MainActor in
                    guard let self, generation == self.compressGeneration else { return }
                    self.applyCompressionProgress(update)
                    self.statusMessage = update.message
                }
            }

            // Close archive / cancel generation must not clobber the new UI state.
            guard generation == compressGeneration else { return }

            compressProgress = 1
            compressProgressIndeterminate = false

            compressSources.removeAll()
            compressPassword = ""
            compressDmgAppInstaller = false
            compressSaveAsComicBookZip = AppSettings.defaultComicBookZip
            let splitting = compressFormat.supportsSplitVolumes
                && !comicBookZip
                && compressSplitVolume.isEnabled
            let createdVolumes = splitting
                ? CompressionSupport.existingSplitDestinations(for: archiveDestination)
                : []
            let createdName: String
            if createdVolumes.count > 1 {
                createdName = "\(createdVolumes[0].lastPathComponent) (\(createdVolumes.count) volumes)"
            } else if let only = createdVolumes.first {
                createdName = only.lastPathComponent
            } else {
                createdName = archiveDestination.lastPathComponent
            }
            if verifyAfterCompress {
                statusMessage = "Created and verified \(createdName)."
            } else {
                statusMessage = "Created \(createdName)."
            }
            if !createdVolumes.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(createdVolumes)
            } else if let created = CompressionSupport.existingArchiveOutput(
                intended: archiveDestination,
                format: compressFormat,
                comicBookZip: comicBookZip
            ) {
                NSWorkspace.shared.activateFileViewerSelecting([created])
            }
        } catch ArchiveError.cancelled {
            // Always remove partial output even if closeArchive bumped compressGeneration
            // (otherwise cancel-on-close leaves a half-written archive on disk).
            cleanupFailedCompression(
                archiveDestination: archiveDestination,
                sourceURLs: sourceURLs
            )
            guard generation == compressGeneration else { return }
            statusMessage = "Compression cancelled."
        } catch {
            cleanupFailedCompression(
                archiveDestination: archiveDestination,
                sourceURLs: sourceURLs
            )
            guard generation == compressGeneration else { return }
            CompressDiagnostics.log("compress failed: \(error.localizedDescription)")
            errorMessage = "\(error.localizedDescription)\n\nDiagnostics: \(CompressDiagnostics.logFilePath)"
            statusMessage = "Compression failed."
        }
    }

    private func cleanupFailedCompression(archiveDestination: URL, sourceURLs: [URL]) {
        // Do **not** delete `archiveDestination`. Every backend writes to a unique temp file and
        // only replaces the final path after success. Deleting the final path on error/cancel
        // destroyed existing archives the user had chosen to replace (e.g. Backup.zip).
        //
        // Temp work files are removed by each backend’s `defer { cleanupCompressionDestination }`.
        // We cannot know the random temp UUID from here, and must not invent a new one.
        _ = archiveDestination
        _ = sourceURLs
    }

    private func acquireSecurityScopedAccess(
        for urls: [URL],
        capturedTokens: [SecurityScopedAccess.Token] = []
    ) {
        releaseSecurityScopedAccess()
        archiveAccessTokens = capturedTokens
        SecurityScopedAccess.retainAccess(to: urls, storage: &archiveAccessTokens)
        SecurityScopedAccess.activate(archiveAccessTokens)
    }

    private func releaseSecurityScopedAccess() {
        SecurityScopedAccess.releaseAll(&archiveAccessTokens)
    }

    /// Drop a drag-out handle only when it is still the one this task started.
    /// A later drag replaces the handle; clearing it here would leave that extract running after the window closes.
    private func clearDragHandle(_ handle: ProcessRunner.Handle, for key: String) {
        if dragOutHandles[key] === handle {
            dragOutHandles[key] = nil
        }
    }

    private func applyCompressionProgress(_ update: CompressionProgressUpdate) {
        let next = min(max(update.fraction, 0), 1)
        // Stdout and stderr chunks hop to the main actor independently and can arrive out of order.
        guard next >= compressProgress else { return }
        compressProgress = next
        compressProgressMessage = update.message
        compressProgressIndeterminate = update.indeterminate
    }

    package func noteAdditionalArchivesNotOpened(_ note: String) {
        if listing != nil, !isLoading {
            let name = archiveURL?.lastPathComponent ?? "archive"
            statusMessage = "Opened \(name). \(note)"
            pendingMultiOpenNote = nil
        } else {
            pendingMultiOpenNote = note
        }
    }

    private func clearDragOutCache() {
        for handle in dragOutHandles.values {
            handle.cancel()
        }
        dragOutHandles.removeAll()
        for task in dragOutTasks.values {
            task.cancel()
        }
        dragOutTasks.removeAll()
        dragOutPrepared.removeAll()
    }

    package func cleanupOnTermination() {
        loadTask?.cancel()
        loadHandle?.cancel()
        compressionHandle?.cancel()
        operationHandle?.cancel()
        clearDragOutCache()
        releaseSecurityScopedAccess()
        releaseCompressAccess()
        TempFileRegistry.cleanupAll()
    }

    private func requestAddToOpenArchive(
        _ urls: [URL],
        tokens: [SecurityScopedAccess.Token]
    ) {
        guard listing != nil, !isBusy else { return }
        guard canMutateOpenArchive else {
            errorMessage = mutationUnavailableReason
                ?? "This archive cannot be modified."
            return
        }
        let collisions = collidingArchiveNames(for: urls)
        if collisions.isEmpty {
            Task { await addToOpenArchive(urls, tokens: tokens) }
            return
        }
        pendingAddURLs = urls
        pendingAddTokens = tokens
        let listed = collisions.prefix(5).map { "“\($0)”" }.joined(separator: ", ")
        let extra = collisions.count > 5 ? " and \(collisions.count - 5) more" : ""
        addReplaceConfirmationMessage = "\(listed)\(extra) already exist in this folder. Replace them?"
        showAddReplaceConfirmation = true
    }

    private func addToOpenArchive(
        _ urls: [URL],
        tokens: [SecurityScopedAccess.Token]
    ) async {
        guard let archiveURL else { return }
        let sourceArchive = archiveURL
        let folder = currentPath
        let requestPassword = password.isEmpty ? nil : password
        var heldTokens = tokens
        heldTokens.append(contentsOf: archiveAccessTokens)

        compressGeneration += 1
        let generation = compressGeneration
        let handle = beginMutationHandle()

        isCompressing = true
        progressOperationTitle = "Adding Files"
        compressProgress = 0
        compressProgressMessage = "Preparing…"
        compressProgressIndeterminate = true
        errorMessage = nil
        statusMessage = "Adding \(urls.count) item(s) to \(sourceArchive.lastPathComponent)…"

        defer {
            if generation == compressGeneration {
                isCompressing = false
                compressionHandle = nil
            }
        }

        do {
            try await ArchiveEngine.addToArchive(
                sources: urls,
                archive: sourceArchive,
                archiveFolder: folder,
                compressionLevel: compressionLevel,
                zipMethod: ArchiveFormatCatalog.mutationFormat(for: sourceArchive) == .zip
                    ? compressZipMethod
                    : .deflate,
                password: requestPassword,
                accessTokens: heldTokens,
                handle: handle,
                onProgress: { [weak self] update in
                    Task { @MainActor in
                        guard let self, generation == self.compressGeneration else { return }
                        self.applyCompressionProgress(update)
                    }
                }
            )
            guard generation == compressGeneration, archiveURL == sourceArchive else { return }
            statusMessage = "Added \(urls.count) item(s) to \(sourceArchive.lastPathComponent)."
            reloadOpenArchivePreservingPath()
        } catch ArchiveError.cancelled {
            guard generation == compressGeneration else { return }
            statusMessage = "Add cancelled."
        } catch {
            guard generation == compressGeneration, archiveURL == sourceArchive else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Could not add files to the archive."
        }
    }

    private func requestRemove(_ entries: [ArchiveEntry]) {
        guard listing != nil, !isBusy else { return }
        guard canMutateOpenArchive else {
            errorMessage = mutationUnavailableReason
                ?? "This archive cannot be modified."
            return
        }
        let selected = entries.map { canonicalEntry(for: $0) }
        guard !selected.isEmpty else {
            errorMessage = "Select one or more items to remove."
            return
        }
        let names = selected.prefix(5).map(\.displayName)
        let extra = selected.count > 5 ? " and \(selected.count - 5) more" : ""
        let archiveName = archiveURL?.lastPathComponent ?? "the archive"
        pendingRemoveEntries = selected
        removeConfirmationMessage = "Remove \(names.map { "“\($0)”" }.joined(separator: ", "))\(extra) from \(archiveName)? The archive is replaced only after the change succeeds."
        showRemoveConfirmation = true
    }

    private func removeFromOpenArchive(_ entries: [ArchiveEntry]) async {
        guard let archiveURL, let listing else { return }
        let sourceArchive = archiveURL
        let requestPassword = password.isEmpty ? nil : password
        let selected = entries.map { canonicalEntry(for: $0) }

        compressGeneration += 1
        let generation = compressGeneration
        let handle = beginMutationHandle()

        isCompressing = true
        progressOperationTitle = "Removing Items"
        compressProgress = 0
        compressProgressMessage = "Preparing…"
        compressProgressIndeterminate = true
        errorMessage = nil
        statusMessage = "Removing \(selected.count) item(s) from \(sourceArchive.lastPathComponent)…"

        defer {
            if generation == compressGeneration {
                isCompressing = false
                compressionHandle = nil
            }
        }

        do {
            try await ArchiveEngine.removeFromArchive(
                entries: selected,
                archive: sourceArchive,
                catalogEntries: listing.entries,
                truncatedListing: listing.truncated,
                password: requestPassword,
                accessTokens: archiveAccessTokens,
                handle: handle,
                onProgress: { [weak self] update in
                    Task { @MainActor in
                        guard let self, generation == self.compressGeneration else { return }
                        self.applyCompressionProgress(update)
                    }
                }
            )
            guard generation == compressGeneration, archiveURL == sourceArchive else { return }
            statusMessage = "Removed \(selected.count) item(s) from \(sourceArchive.lastPathComponent)."
            selection.removeAll()
            reloadOpenArchivePreservingPath()
        } catch ArchiveError.cancelled {
            guard generation == compressGeneration else { return }
            statusMessage = "Remove cancelled."
        } catch {
            guard generation == compressGeneration, archiveURL == sourceArchive else { return }
            errorMessage = error.localizedDescription
            statusMessage = "Could not remove items from the archive."
        }
    }

    private func reloadOpenArchivePreservingPath() {
        let path = currentPath
        loadArchive()
        currentPath = path
    }

    private func collidingArchiveNames(for urls: [URL]) -> [String] {
        guard let listing else { return [] }
        var existing = Set<String>()
        for entry in listing.entries {
            existing.insert(entry.normalizedPath.lowercased(with: Locale(identifier: "en_US_POSIX")))
        }
        for entry in visibleEntries {
            existing.insert(entry.normalizedPath.lowercased(with: Locale(identifier: "en_US_POSIX")))
        }

        var collisions: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            if CompressionSupport.shouldOmitFromArchive(name) { continue }
            let dest = currentPath.isEmpty ? name : currentPath + "/" + name
            let key = dest.lowercased(with: Locale(identifier: "en_US_POSIX"))
            let childPrefix = key + "/"
            if existing.contains(key) || existing.contains(where: { $0.hasPrefix(childPrefix) }) {
                collisions.append(name)
            }
        }
        return collisions
    }

    private func clearPendingAdd() {
        pendingAddURLs = []
        pendingAddTokens = []
        addReplaceConfirmationMessage = ""
    }

    private func clearPendingMixedDrop() {
        pendingMixedDropURLs = []
        pendingMixedDropTokens = []
    }

    private func chooseDestination(
        _ completion: @escaping (URL, [SecurityScopedAccess.Token]) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Extract Here"
        panel.message = "Choose where to extract archive contents."
        if let archiveURL {
            panel.directoryURL = archiveURL.deletingLastPathComponent()
        }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            // Capture scope/bookmark before the panel callback returns and before any async hop.
            let destination = url.standardizedFileURL
            let tokens = SecurityScopedAccess.captureTokens(for: [destination])
            completion(destination, tokens)
        }
    }
}

package final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    package static let shared = QuickLookCoordinator()
    var previewURL: URL?

    package func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    package func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURL as QLPreviewItem?
    }

    package func previewPanelWillClose(_ panel: QLPreviewPanel!) {
        previewURL = nil
    }
}