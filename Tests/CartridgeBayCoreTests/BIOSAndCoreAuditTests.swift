import Foundation
import XCTest
@testable import CartridgeBayCore

final class BIOSAndCoreAuditTests: XCTestCase {
    func testBIOSCatalogHasNineUniqueEntries() {
        let all = BIOSCatalog.all
        XCTAssertEqual(all.count, 9)
        XCTAssertEqual(Set(all.map(\.id)).count, 9)
        for item in all {
            XCTAssertFalse(item.relativeDirectoryFromHome.isEmpty)
            XCTAssertFalse(item.acceptedFilenames.isEmpty)
        }
        XCTAssertNotNil(all.first { $0.id == "rpcs3-ps3" }?.officialDownloadPageURL)
    }

    func testInspectBIOSDetectsExactCaseInsensitiveAndWildcardExtensions() throws {
        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-bios-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: fakeHome) }

        let service = BIOSAndCoreAuditService(homeDirectory: fakeHome, fileManager: fm)
        let duckReq = try XCTUnwrap(BIOSCatalog.all.first { $0.id == "duckstation-ps1" })
        let pcsx2Req = try XCTUnwrap(BIOSCatalog.all.first { $0.id == "pcsx2-ps2" })

        // Initially missing
        let missing = service.inspectBIOS(requirements: [duckReq, pcsx2Req])
        XCTAssertFalse(missing[0].isPresent)
        XCTAssertFalse(missing[1].isPresent)

        // Seed uppercase PS1 BIOS and non-standard regional PS2 .bin
        let duckDir = service.targetDirectoryURL(for: duckReq)
        try fm.createDirectory(at: duckDir, withIntermediateDirectories: true)
        try Data("ps1".utf8).write(to: duckDir.appendingPathComponent("SCPH5501.BIN"))

        let pcsx2Dir = service.targetDirectoryURL(for: pcsx2Req)
        try fm.createDirectory(at: pcsx2Dir, withIntermediateDirectories: true)
        try Data("ps2".utf8).write(to: pcsx2Dir.appendingPathComponent("japan-v220.bin"))

        let detected = service.inspectBIOS(requirements: [duckReq, pcsx2Req])
        XCTAssertEqual(detected[0].matchedFileURL?.lastPathComponent, "SCPH5501.BIN")
        XCTAssertEqual(detected[1].matchedFileURL?.lastPathComponent, "japan-v220.bin")
    }

    func testTargetedAndSmartAutoImportRouteFilesCorrectly() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-bios-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let dropDir = root.appendingPathComponent("Drop", isDirectory: true)
        try fm.createDirectory(at: dropDir, withIntermediateDirectories: true)

        let ps1File = dropDir.appendingPathComponent("scph5501.bin")
        let unknownFile = dropDir.appendingPathComponent("random.bin")
        try Data("ps1-bios".utf8).write(to: ps1File)
        try Data("other".utf8).write(to: unknownFile)

        let service = BIOSAndCoreAuditService(homeDirectory: fakeHome, fileManager: fm)
        let outcome = service.autoImportBIOSFiles([ps1File, unknownFile])

        XCTAssertEqual(outcome.importedCount, 1)
        XCTAssertEqual(Set(outcome.matchedTargets), Set(["duckstation-ps1", "retroarch-ps1"]))
        XCTAssertEqual(outcome.unmatchedFiles, ["random.bin"])
        XCTAssertTrue(outcome.failures.isEmpty)

        // Targeted import copies even unrecognized filename into PCSX2 bios folder
        let pcsx2Req = try XCTUnwrap(BIOSCatalog.all.first { $0.id == "pcsx2-ps2" })
        let copied = try service.importBIOSFiles([unknownFile], into: pcsx2Req)
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: service.targetDirectoryURL(for: pcsx2Req).appendingPathComponent("random.bin").path))
    }

    func testInspectRetroArchCoresDiscoversSaturnAndPCEAndTracksInstallState() throws {
        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-cores-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: fakeHome) }

        let coresDir = fakeHome.appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)
        try fm.createDirectory(at: coresDir, withIntermediateDirectories: true)
        try Data("dylib".utf8).write(to: coresDir.appendingPathComponent("mednafen_saturn_libretro.dylib"))

        let findRules = FindRuleSet(
            emulators: [:],
            cores: [
                "RETROARCH": [
                    FindRuleGroup(type: .corepath, entries: [coresDir.path])
                ]
            ]
        )
        let systems = ESSystemsParser.builtInFallbackSystems(romsDirectory: fakeHome.appendingPathComponent("ROMs"))
        let service = BIOSAndCoreAuditService(homeDirectory: fakeHome, fileManager: fm)

        let results = service.inspectRetroArchCores(systems: systems, findRules: findRules)
        let saturnCore = try XCTUnwrap(results.first { $0.coreFilename == "mednafen_saturn_libretro.dylib" })
        let pceCore = try XCTUnwrap(results.first { $0.coreFilename == "mednafen_pce_libretro.dylib" })

        XCTAssertTrue(saturnCore.isInstalled)
        XCTAssertTrue(saturnCore.systemNames.contains("Sega Saturn"))
        XCTAssertFalse(pceCore.isInstalled)
        XCTAssertTrue(pceCore.systemNames.contains("NEC PC Engine / TurboGrafx-16"))
    }
}
