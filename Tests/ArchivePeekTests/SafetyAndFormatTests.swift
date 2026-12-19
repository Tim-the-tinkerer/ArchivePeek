@testable import ArchivePeekCore
import XCTest

final class SafetyAndFormatTests: XCTestCase {
    func testListedDotPathsNormalizeWithoutAcceptingDotComponents() {
        XCTAssertEqual(PathSafety.normalizeListedPath("./sub/f.txt"), "sub/f.txt")
        XCTAssertNil(PathSafety.normalizeListedPath("."))
        XCTAssertNil(PathSafety.normalizeListedPath("./"))
        XCTAssertEqual(PathSafety.normalizeListedPath("a\\b.c"), "a\\b.c")
        XCTAssertThrowsError(try PathSafety.validateArchiveEntryPath("./sub/f.txt"))
        XCTAssertThrowsError(try PathSafety.validateArchiveEntryPath("dir/file*.txt"))
        XCTAssertThrowsError(try PathSafety.validateArchiveEntryPath("a\\..\\x"))
    }

    func testContainmentRemovesLinksThatLeaveTheDestination() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-contain-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inside = root.appendingPathComponent("inside.txt")
        try Data("ok".utf8).write(to: inside)
        let safe = root.appendingPathComponent("safe-link")
        try FileManager.default.createSymbolicLink(atPath: safe.path, withDestinationPath: "inside.txt")
        let outside = root.appendingPathComponent("outside-link")
        try FileManager.default.createSymbolicLink(atPath: outside.path, withDestinationPath: "/etc/passwd")

        XCTAssertThrowsError(try PathSafety.enforceExtractContainment(in: root))
        XCTAssertTrue(isLink(safe))
        XCTAssertFalse(isLink(outside))
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside.path))
    }

    func testContainmentLeavesLinksThatWereAlreadyInTheFolder() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-prior-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inside = root.appendingPathComponent("inside.txt")
        try Data("ok".utf8).write(to: inside)
        let kept = root.appendingPathComponent("kept-link")
        try FileManager.default.createSymbolicLink(atPath: kept.path, withDestinationPath: "/etc/passwd")
        let prior = root.appendingPathComponent("prior-link")
        try FileManager.default.createSymbolicLink(atPath: prior.path, withDestinationPath: "/etc/passwd")
        let snapshot = PathSafety.symlinkSnapshot(in: root)

        let added = root.appendingPathComponent("added-link")
        try FileManager.default.createSymbolicLink(atPath: added.path, withDestinationPath: "/etc/passwd")
        try FileManager.default.removeItem(at: prior)
        try FileManager.default.createSymbolicLink(atPath: prior.path, withDestinationPath: "/etc/hosts")

        XCTAssertThrowsError(try PathSafety.enforceExtractContainment(in: root, keeping: snapshot))
        XCTAssertTrue(isLink(kept))
        XCTAssertFalse(isLink(prior))
        XCTAssertFalse(isLink(added))
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside.path))
    }

    func testSelectedSymlinkIsNotFollowed() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-link-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let folder = root.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let payload = Data(repeating: 0x61, count: 4096)
        try payload.write(to: folder.appendingPathComponent("notes.txt"))
        let link = root.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: folder.path)
        let dangling = root.appendingPathComponent("Missing")
        try FileManager.default.createSymbolicLink(atPath: dangling.path, withDestinationPath: "/tmp/ArchivePeek-missing-target")
        let appLink = root.appendingPathComponent("Demo.app")
        try FileManager.default.createSymbolicLink(atPath: appLink.path, withDestinationPath: folder.path)

        XCTAssertNoThrow(try SecurityScopedAccess.validateReadable([link, dangling]))
        XCTAssertFalse(CompressionSupport.sourcesIncludeDirectory([link]))
        XCTAssertFalse(CompressionSupport.isApplicationBundle(appLink))
        XCTAssertEqual(CompressionSupport.totalSourceBytes([link]), 0)
        XCTAssertEqual(
            CompressionSupport.proposedArchiveName(for: [link], format: .zip),
            "Link.zip"
        )

        let staged = try CompressionSupport.stageForSevenZip([link])
        defer { staged.cleanup() }
        let stagedLink = try XCTUnwrap(staged.urls.first { $0.lastPathComponent == "Link" })
        XCTAssertTrue(isLink(stagedLink))
        XCTAssertEqual(
            try FileManager.default.destinationOfSymbolicLink(atPath: stagedLink.path),
            folder.path
        )
        let children = try FileManager.default.contentsOfDirectory(atPath: stagedLink.deletingLastPathComponent().path)
        XCTAssertFalse(children.contains("notes.txt"))
    }

    func testDanglingSymlinkOccupiesANameAndStillCompresses() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-taken-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let folderLink = root.appendingPathComponent("Archive")
        try FileManager.default.createSymbolicLink(
            atPath: folderLink.path,
            withDestinationPath: root.appendingPathComponent("missing").path
        )
        XCTAssertEqual(
            PathSafety.uniqueChildDirectory(named: "Archive", in: root).lastPathComponent,
            "Archive 2"
        )

        let archiveLink = root.appendingPathComponent("Notes.zip")
        try FileManager.default.createSymbolicLink(
            atPath: archiveLink.path,
            withDestinationPath: root.appendingPathComponent("gone.zip").path
        )
        XCTAssertEqual(
            CompressionSupport.uniqueArchiveURL(proposedName: "Notes.zip", in: root, format: .zip).lastPathComponent,
            "Notes 2.zip"
        )

        let context = try CompressionSupport.zipContext(for: [folderLink])
        XCTAssertEqual(context.itemNames, ["Archive"])
    }

    func testFileAndFolderWithTheSameNameKeepSeparateLookupKeys() {
        let folder = ArchiveEntry(
            path: "Readme/",
            isDirectory: true,
            uncompressedSize: 0,
            compressedSize: nil,
            modified: nil,
            compressionMethod: nil
        )
        let file = ArchiveEntry(
            path: "Readme",
            isDirectory: false,
            uncompressedSize: 4,
            compressedSize: 2,
            modified: nil,
            compressionMethod: "Store"
        )
        XCTAssertEqual(folder.lookupKeys, ["Readme/"])
        XCTAssertEqual(file.lookupKeys, ["Readme"])
        XCTAssertTrue(Set(folder.lookupKeys).isDisjoint(with: file.lookupKeys))

        let bareFolder = ArchiveEntry(
            path: "dir",
            isDirectory: true,
            uncompressedSize: 0,
            compressedSize: nil,
            modified: nil,
            compressionMethod: nil
        )
        XCTAssertEqual(bareFolder.lookupKeys, ["dir/"])
    }

    func testRarIsNotACreateFormat() {
        XCTAssertFalse(CompressFormat.rar.isCreatable)
        XCTAssertFalse(CompressFormat.creatableFormats.contains(.rar))
        XCTAssertTrue(CompressFormat.creatableFormats.contains(.zip))
        XCTAssertTrue(CompressFormat.creatableFormats.contains(.sevenZip))
    }

    func testDeflate64SwitchIsOnlyAddedWhenCompressionIsOn() {
        XCTAssertNil(ZipCompressionMethod.deflate.sevenZipArgument(compressionLevel: 9))
        XCTAssertNil(ZipCompressionMethod.deflate64.sevenZipArgument(compressionLevel: 0))
        XCTAssertEqual(ZipCompressionMethod.deflate64.sevenZipArgument(compressionLevel: 1), "-mm=Deflate64")
        XCTAssertEqual(ZipCompressionMethod.deflate64.sevenZipArgument(compressionLevel: 9), "-mm=Deflate64")
    }

    func testExclusionsKeepNestedFilesThatASlashCrossingStarWouldDrop() {
        XCTAssertTrue(ArchiveExclusions.excludes("src/main.swift", patterns: ["src/*.swift"]))
        XCTAssertFalse(ArchiveExclusions.excludes("src/Util/main.swift", patterns: ["src/*.swift"]))
        XCTAssertTrue(ArchiveExclusions.excludes("lib/node_modules/a.js", patterns: ["node_modules"]))
        guard case .rejected = ArchiveExclusions.parse("*") else {
            return XCTFail("a pattern that excludes everything was accepted")
        }
    }

    func testVersionCompareTreatsPrereleaseAsOlder() {
        XCTAssertTrue(UpdateChecker.isRemoteVersion("1.0.10", newerThan: "1.0.9"))
        XCTAssertFalse(UpdateChecker.isRemoteVersion("1.0.35-beta", newerThan: "1.0.35"))
        XCTAssertFalse(UpdateChecker.isRemoteVersion("v1.0.35+9", newerThan: "1.0.35"))
        XCTAssertTrue(UpdateChecker.isRemoteVersion("1.0.36", newerThan: "1.0.35-beta"))
    }

    func testProgressParsersDoNotTreatAFilenamePercentAsCompletion() {
        let sevenZip = SevenZipProgressParser()
        let named = sevenZip.ingest("+ 100%.txt\n")
        XCTAssertNotNil(named)
        XCTAssertLessThan(named?.fraction ?? 1, 0.5)

        let percent = sevenZip.ingest("  40%\n")
        XCTAssertEqual(percent?.fraction ?? 0, 0.4, accuracy: 0.001)

        let zip = ZipProgressParser()
        _ = zip.ingest("adding: a.txt (stored 0%)\n")
        let second = zip.ingest("updating: b.txt (deflated 12%)\n")
        XCTAssertEqual(second?.fraction ?? 0, 0.02, accuracy: 0.0001)
        XCTAssertTrue(second?.message.contains("b.txt") == true)
        XCTAssertFalse(second?.message.contains("deflated") == true)
    }

    func testAPlainArchiveIsNotPartOfANumberedVolumeSet() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-split-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let plain = root.appendingPathComponent("Backup.7z")
        let first = root.appendingPathComponent("Backup.7z.001")
        let second = root.appendingPathComponent("Backup.7z.002")
        try Data("plain".utf8).write(to: plain)
        try Data("one".utf8).write(to: first)
        try Data("two".utf8).write(to: second)

        XCTAssertNil(SplitArchive.set(for: plain))
        let set = try XCTUnwrap(SplitArchive.set(for: first))
        XCTAssertEqual(set.volumes.count, 2)
        XCTAssertFalse(set.volumes.contains { $0.lastPathComponent == "Backup.7z" })

        try Data("p".utf8).write(to: root.appendingPathComponent("Set.PART1.RAR"))
        try Data("q".utf8).write(to: root.appendingPathComponent("Set.PART2.RAR"))
        let parts = try XCTUnwrap(SplitArchive.set(for: root.appendingPathComponent("Set.PART2.RAR")))
        XCTAssertEqual(parts.volumes.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: parts.firstVolume.path))

        try Data("z".utf8).write(to: root.appendingPathComponent("Span.zip"))
        try Data("1".utf8).write(to: root.appendingPathComponent("Span.z01"))
        let zip = try XCTUnwrap(SplitArchive.set(for: root.appendingPathComponent("Span.zip")))
        XCTAssertTrue(zip.volumes.contains { $0.lastPathComponent == "Span.z01" })

        try Data("r".utf8).write(to: root.appendingPathComponent("Old.rar"))
        try Data("0".utf8).write(to: root.appendingPathComponent("Old.r00"))
        let rar = try XCTUnwrap(SplitArchive.set(for: root.appendingPathComponent("Old.rar")))
        XCTAssertTrue(rar.volumes.contains { $0.lastPathComponent == "Old.r00" })
        try Data("n".utf8).write(to: root.appendingPathComponent("Notes.rar"))
        XCTAssertNil(SplitArchive.set(for: root.appendingPathComponent("Notes.rar")))
    }

    func testCaseSensitiveSplitNamesStayWithTheirSet() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-cs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let image = root.appendingPathComponent("case.dmg")
        let mount = root.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        guard runTool("/usr/bin/hdiutil", [
            "create", "-size", "16m", "-fs", "Case-sensitive APFS",
            "-volname", "APSplit", "-ov", image.path,
        ]) == 0 else {
            throw XCTSkip("Case-sensitive APFS image was not created")
        }
        guard runTool("/usr/bin/hdiutil", [
            "attach", "-nobrowse", "-mountpoint", mount.path, image.path,
        ]) == 0 else {
            throw XCTSkip("Case-sensitive image did not mount")
        }
        defer { _ = runTool("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"]) }

        let sensitive = (try? mount.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) == true
        try XCTSkipUnless(sensitive, "Mounted volume is not case-sensitive")

        try Data("a".utf8).write(to: mount.appendingPathComponent("Set.PART1.RAR"))
        try Data("b".utf8).write(to: mount.appendingPathComponent("Set.PART2.RAR"))
        try Data("c".utf8).write(to: mount.appendingPathComponent("set.part1.rar"))
        let set = try XCTUnwrap(SplitArchive.set(for: mount.appendingPathComponent("Set.PART2.RAR")))
        XCTAssertEqual(set.firstVolume.lastPathComponent, "Set.PART1.RAR")
        XCTAssertEqual(
            set.volumes.map(\.lastPathComponent).sorted(),
            ["Set.PART1.RAR", "Set.PART2.RAR"]
        )

        try Data("z".utf8).write(to: mount.appendingPathComponent("Span.ZIP"))
        try Data("1".utf8).write(to: mount.appendingPathComponent("Span.Z01"))
        let zip = try XCTUnwrap(SplitArchive.set(for: mount.appendingPathComponent("Span.Z01")))
        XCTAssertEqual(zip.firstVolume.lastPathComponent, "Span.ZIP")
        XCTAssertTrue(zip.volumes.contains { $0.lastPathComponent == "Span.Z01" })

        try Data("r".utf8).write(to: mount.appendingPathComponent("Old.RAR"))
        try Data("0".utf8).write(to: mount.appendingPathComponent("Old.R00"))
        let rar = try XCTUnwrap(SplitArchive.set(for: mount.appendingPathComponent("Old.R00")))
        XCTAssertEqual(rar.firstVolume.lastPathComponent, "Old.RAR")
        XCTAssertTrue(rar.volumes.contains { $0.lastPathComponent == "Old.R00" })
    }

    func testTarListingKeepsTheYearBsdtarOmits() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-tardate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("plain.txt")
        try Data("plain".utf8).write(to: source)
        let archive = root.appendingPathComponent("sample.tar")
        guard runTool("/usr/bin/tar", ["-cf", archive.path, "-C", root.path, "plain.txt"]) == 0 else {
            throw XCTSkip("bsdtar could not write a listing fixture")
        }

        let entries = try TarBackend.list(at: archive, maxEntries: 10)
        let listed = try XCTUnwrap(entries.first { $0.path == "plain.txt" }?.modified)
        let expected = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate] as? Date
        )
        let calendar = Calendar.current
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: listed),
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: expected)
        )
    }

    func testZipDirectoryCountAndSizePastTheFileGoToSevenZip() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArchivePeek-cd-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let honest = root.appendingPathComponent("honest.zip")
        let records = zipCentralRecord(name: "safe.txt") + zipCentralRecord(name: "other.txt")
        try (records + zipEndRecord(entryCount: 2, centralDirectorySize: UInt32(records.count), offset: 0))
            .write(to: honest)
        let listed = try ZipArchiveLister.entries(at: honest, maxEntries: 20)
        XCTAssertEqual(listed.map(\.path), ["safe.txt", "other.txt"])

        let hidden = root.appendingPathComponent("hidden.zip")
        try (records + zipEndRecord(entryCount: 1, centralDirectorySize: UInt32(records.count), offset: 0))
            .write(to: hidden)
        XCTAssertThrowsError(try ZipArchiveLister.entries(at: hidden, maxEntries: 20)) { error in
            guard case ArchiveError.zipRequiresSevenZip = error else {
                return XCTFail("expected a 7-Zip listing, got \(error)")
            }
        }

        let huge = root.appendingPathComponent("huge.zip")
        let one = zipCentralRecord(name: "safe.txt")
        try (one + zipEndRecord(entryCount: 1, centralDirectorySize: 0xFFFF_FFFE, offset: 0))
            .write(to: huge)
        XCTAssertThrowsError(try ZipArchiveLister.entries(at: huge, maxEntries: 20)) { error in
            guard case ArchiveError.zipRequiresSevenZip = error else {
                return XCTFail("expected a 7-Zip listing, got \(error)")
            }
        }
    }

    private func isLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private func runTool(_ path: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return 1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func appendLE16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8(value >> 8))
    }

    private func appendLE32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private func zipCentralRecord(name: String) -> Data {
        var record = Data()
        appendLE32(0x0201_4B50, to: &record)
        appendLE16(20, to: &record)
        appendLE16(20, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE32(0, to: &record)
        appendLE32(1, to: &record)
        appendLE32(1, to: &record)
        let bytes = Array(name.utf8)
        appendLE16(UInt16(bytes.count), to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE32(0, to: &record)
        appendLE32(0, to: &record)
        record.append(contentsOf: bytes)
        return record
    }

    private func zipEndRecord(entryCount: UInt16, centralDirectorySize: UInt32, offset: UInt32) -> Data {
        var record = Data()
        appendLE32(0x0605_4B50, to: &record)
        appendLE16(0, to: &record)
        appendLE16(0, to: &record)
        appendLE16(entryCount, to: &record)
        appendLE16(entryCount, to: &record)
        appendLE32(centralDirectorySize, to: &record)
        appendLE32(offset, to: &record)
        appendLE16(0, to: &record)
        return record
    }
}
