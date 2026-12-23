import Foundation
import XCTest
@testable import CartridgeBayCore

final class PortableWorkspaceTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CartridgeBayPortableTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testPortableLayoutCreatesExpectedSubdirectories() throws {
        let root = tempRoot.appendingPathComponent("CartridgeBayPortable", isDirectory: true)
        let layout = PortableWorkspaceLayout(rootDirectory: root)
        try layout.ensureDirectoriesExist()

        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: layout.romsDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: layout.biosDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: layout.emulatorsDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: layout.savesDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: layout.esdeDataDirectory.path))
        XCTAssertTrue(fm.fileExists(atPath: layout.mediaDirectory.path))
    }

    func testESDEAppResolutionPrefersBundledOverPortableAndSystem() throws {
        let bundledDir = tempRoot.appendingPathComponent("BundledApps", isDirectory: true)
        let portableEmuDir = tempRoot.appendingPathComponent("emulators", isDirectory: true)
        let bundledESDE = bundledDir.appendingPathComponent("ES-DE.app", isDirectory: true)
        let portableESDE = portableEmuDir.appendingPathComponent("ES-DE.app", isDirectory: true)

        try FileManager.default.createDirectory(at: portableESDE, withIntermediateDirectories: true)

        // When only portable ES-DE exists, picks portable ES-DE
        let resolvedPortable = ESDEPaths.resolveESDEAppURL(
            bundledAppsDirectory: bundledDir,
            emulatorsDirectory: portableEmuDir
        )
        XCTAssertEqual(resolvedPortable.path, portableESDE.standardizedFileURL.path)
        XCTAssertFalse(BundledAppsLocator.isBundledApp(resolvedPortable, in: bundledDir))

        // When bundled ES-DE also exists, bundled wins
        try FileManager.default.createDirectory(at: bundledESDE, withIntermediateDirectories: true)
        let resolvedBundled = ESDEPaths.resolveESDEAppURL(
            bundledAppsDirectory: bundledDir,
            emulatorsDirectory: portableEmuDir
        )
        XCTAssertEqual(resolvedBundled.path, bundledESDE.standardizedFileURL.path)
        XCTAssertTrue(BundledAppsLocator.isBundledApp(resolvedBundled, in: bundledDir))
    }

    func testPortablePathsRespectOverrides() {
        let root = tempRoot.appendingPathComponent("Portable", isDirectory: true)
        let customBIOS = tempRoot.appendingPathComponent("MyBIOS", isDirectory: true)
        let customEmu = tempRoot.appendingPathComponent("MyEmus", isDirectory: true)

        let paths = ESDEPaths.portablePaths(
            rootDirectory: root,
            overrides: ESDEPaths.DirectoryOverrides(
                bios: customBIOS,
                emulators: customEmu
            ),
            bundledAppsDirectory: nil
        )

        XCTAssertEqual(paths.romsDirectory.path, root.appendingPathComponent("roms").standardizedFileURL.path)
        XCTAssertEqual(paths.biosDirectory?.path, customBIOS.standardizedFileURL.path)
        XCTAssertEqual(paths.emulatorsDirectory?.path, customEmu.standardizedFileURL.path)
        XCTAssertEqual(paths.esdeDataDirectory.path, root.appendingPathComponent("es-de").standardizedFileURL.path)
    }

    func testEmulatorInstallerUsesCustomTargetDirectory() {
        let customDir = tempRoot.appendingPathComponent("emulators", isDirectory: true)
        let installer = EmulatorInstaller(targetDirectory: customDir)
        XCTAssertEqual(installer.preferredApplicationsDirectory().path, customDir.standardizedFileURL.path)
    }

    func testBIOSAuditServiceUsesCustomBIOSRoot() throws {
        let customBIOS = tempRoot.appendingPathComponent("bios", isDirectory: true)
        try FileManager.default.createDirectory(at: customBIOS, withIntermediateDirectories: true)

        let firstReq = try XCTUnwrap(BIOSCatalog.all.first)
        let acceptedName = try XCTUnwrap(firstReq.acceptedFilenames.first)
        let biosFile = customBIOS.appendingPathComponent(acceptedName)
        try Data([0x01, 0x02]).write(to: biosFile)

        let service = BIOSAndCoreAuditService(
            homeDirectory: tempRoot.appendingPathComponent("empty-home", isDirectory: true),
            biosRootDirectory: customBIOS
        )
        let results = service.inspectBIOS(requirements: [firstReq])
        XCTAssertEqual(results.first?.isPresent, true)
        XCTAssertEqual(
            results.first?.matchedFileURL?.resolvingSymlinksInPath().path,
            biosFile.resolvingSymlinksInPath().path
        )
        XCTAssertEqual(
            results.first?.targetDirectoryURL.resolvingSymlinksInPath().path,
            customBIOS.resolvingSymlinksInPath().path
        )
    }

    func testLaunchCommandBuilderResolvesBundledAndPortableEmulator() throws {
        let bundledDir = tempRoot.appendingPathComponent("BundledApps", isDirectory: true)
        let fakeApp = bundledDir.appendingPathComponent("RetroArch.app", isDirectory: true)
        let fakeExec = fakeApp.appendingPathComponent("Contents/MacOS/RetroArch", isDirectory: false)
        try FileManager.default.createDirectory(at: fakeExec.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: fakeExec)

        let builder = LaunchCommandBuilder(
            homeDirectory: tempRoot,
            additionalAppDirectories: [bundledDir]
        )
        let rules = ESFindRulesParser.builtInFallbackRules()
        let cmd = EmulatorCommand(label: "RetroArch", template: "%EMULATOR_RETROARCH% %ROM%")
        XCTAssertTrue(builder.isEmulatorAvailable(for: cmd, findRules: rules))
    }
}
