import Foundation
import XCTest
@testable import CartridgeBayCore

final class ROMImportClassifierTests: XCTestCase {
    private func makeSystems(baseDir: URL) -> [GameSystem] {
        [
            GameSystem(
                name: "nes",
                fullName: "NES",
                romDirectory: baseDir.appendingPathComponent("nes"),
                extensions: [".nes", ".zip"],
                commands: []
            ),
            GameSystem(
                name: "snes",
                fullName: "SNES",
                romDirectory: baseDir.appendingPathComponent("snes"),
                extensions: [".sfc", ".smc", ".zip"],
                commands: []
            ),
            GameSystem(
                name: "gba",
                fullName: "GBA",
                romDirectory: baseDir.appendingPathComponent("gba"),
                extensions: [".gba", ".zip"],
                commands: []
            ),
            GameSystem(
                name: "gc",
                fullName: "GameCube",
                romDirectory: baseDir.appendingPathComponent("gc"),
                extensions: [".iso", ".rvz"],
                commands: []
            ),
            GameSystem(
                name: "wii",
                fullName: "Wii",
                romDirectory: baseDir.appendingPathComponent("wii"),
                extensions: [".iso", ".rvz"],
                commands: []
            ),
            GameSystem(
                name: "psx",
                fullName: "PlayStation",
                romDirectory: baseDir.appendingPathComponent("psx"),
                extensions: [".cue", ".bin", ".chd", ".m3u"],
                commands: []
            ),
            GameSystem(
                name: "ps2",
                fullName: "PlayStation 2",
                romDirectory: baseDir.appendingPathComponent("ps2"),
                extensions: [".chd", ".iso"],
                commands: []
            ),
            GameSystem(
                name: "megadrive",
                fullName: "Mega Drive",
                romDirectory: baseDir.appendingPathComponent("megadrive"),
                extensions: [".md", ".bin"],
                commands: []
            )
        ]
    }

    private func makeSyntheticZIP(entryName: String, payload: Data = Data("test".utf8)) -> Data {
        let nameData = Data(entryName.utf8)
        var data = Data()
        // Local file header signature PK\x03\x04
        data.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
        data.append(contentsOf: [20, 0]) // version needed
        data.append(contentsOf: [0, 0]) // flags
        data.append(contentsOf: [0, 0]) // compression method (stored)
        data.append(contentsOf: [0, 0, 0, 0]) // mod time/date
        data.append(contentsOf: [0, 0, 0, 0]) // crc32
        var sizeLE = UInt32(payload.count).littleEndian
        withUnsafeBytes(of: &sizeLE) { data.append(contentsOf: $0) } // compressed size
        withUnsafeBytes(of: &sizeLE) { data.append(contentsOf: $0) } // uncompressed size
        var nameLenLE = UInt16(nameData.count).littleEndian
        withUnsafeBytes(of: &nameLenLE) { data.append(contentsOf: $0) }
        data.append(contentsOf: [0, 0]) // extra field length
        data.append(nameData)
        data.append(payload)
        return data
    }

    func testUniqueAndAmbiguousExtensions() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("cartridgebay-imp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)

        let systems = makeSystems(baseDir: temp)
        let sfc = temp.appendingPathComponent("Starlight.sfc")
        let chd = temp.appendingPathComponent("Mystery.chd")
        try Data("rom".utf8).write(to: sfc)
        try Data("disc".utf8).write(to: chd)

        let sfcResult = ROMImportClassifier.classify(fileURL: sfc, systems: systems)
        guard case .confident(let snesName, _) = sfcResult else {
            return XCTFail("Expected confident snes classification, got \(sfcResult)")
        }
        XCTAssertEqual(snesName, "snes")

        let chdResult = ROMImportClassifier.classify(fileURL: chd, systems: systems)
        guard case .ambiguous(let candidates, _, _) = chdResult else {
            return XCTFail("Expected ambiguous chd classification, got \(chdResult)")
        }
        XCTAssertEqual(Set(candidates), Set(["psx", "ps2"]))
    }

    func testDetectsWiiAndGameCubeAndMegaDriveAndZIPMagic() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("cartridgebay-magic-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)

        let systems = makeSystems(baseDir: temp)

        // Wii ISO magic at 0x18
        var wiiBytes = [UInt8](repeating: 0, count: 0x40)
        wiiBytes[0x18] = 0x5D; wiiBytes[0x19] = 0x1C; wiiBytes[0x1A] = 0x9E; wiiBytes[0x1B] = 0xA3
        let wiiISO = temp.appendingPathComponent("Homebrew.iso")
        try Data(wiiBytes).write(to: wiiISO)
        if case .confident(let sys, _) = ROMImportClassifier.classify(fileURL: wiiISO, systems: systems) {
            XCTAssertEqual(sys, "wii")
        } else {
            XCTFail("Expected Wii ISO magic detection")
        }

        // GameCube ISO magic at 0x1C
        var gcBytes = [UInt8](repeating: 0, count: 0x40)
        gcBytes[0x1C] = 0xC2; gcBytes[0x1D] = 0x33; gcBytes[0x1E] = 0x9F; gcBytes[0x1F] = 0x3D
        let gcISO = temp.appendingPathComponent("CubeDemo.iso")
        try Data(gcBytes).write(to: gcISO)
        if case .confident(let sys, _) = ROMImportClassifier.classify(fileURL: gcISO, systems: systems) {
            XCTAssertEqual(sys, "gc")
        } else {
            XCTFail("Expected GameCube ISO magic detection")
        }

        // Mega Drive header at 0x100
        var mdBytes = [UInt8](repeating: 0, count: 0x140)
        let headerString = Array("SEGA MEGA DRIVE ".utf8)
        mdBytes.replaceSubrange(0x100..<(0x100 + headerString.count), with: headerString)
        let mdBin = temp.appendingPathComponent("GenesisDemo.bin")
        try Data(mdBytes).write(to: mdBin)
        if case .confident(let sys, _) = ROMImportClassifier.classify(fileURL: mdBin, systems: systems) {
            XCTAssertEqual(sys, "megadrive")
        } else {
            XCTFail("Expected Mega Drive magic detection")
        }

        // Synthetic ZIP containing an .sfc ROM
        let zipURL = temp.appendingPathComponent("Packed.zip")
        try makeSyntheticZIP(entryName: "Amber Citadel.sfc").write(to: zipURL)
        if case .confident(let sys, _) = ROMImportClassifier.classify(fileURL: zipURL, systems: systems) {
            XCTAssertEqual(sys, "snes")
        } else {
            XCTFail("Expected ZIP inner .sfc detection")
        }
    }

    func testGroupsCueCompanionsAndImportsWithCopyPolicy() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("cartridgebay-cue-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }

        let dropDir = temp.appendingPathComponent("Drop", isDirectory: true)
        let romsRoot = temp.appendingPathComponent("ROMs", isDirectory: true)
        try fm.createDirectory(at: dropDir, withIntermediateDirectories: true)

        let binURL = dropDir.appendingPathComponent("Solstice (Track 01).bin")
        var psxHeader = [UInt8](repeating: 0, count: 0x9360)
        let sig = Array("PLAYSTATION".utf8)
        psxHeader.replaceSubrange(0x9320..<(0x9320 + sig.count), with: sig)
        try Data(psxHeader).write(to: binURL)

        let cueURL = dropDir.appendingPathComponent("Solstice.cue")
        let cueText = """
        FILE "Solstice (Track 01).bin" BINARY
          TRACK 01 MODE2/2352
            INDEX 01 00:00:00
        """
        try Data(cueText.utf8).write(to: cueURL)

        let systems = makeSystems(baseDir: romsRoot)
        let items = ROMImportClassifier.prepareItems(from: [cueURL, binURL], systems: systems, fileManager: fm)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].primaryURL.lastPathComponent, "Solstice.cue")
        XCTAssertEqual(items[0].companionURLs.map(\.lastPathComponent), ["Solstice (Track 01).bin"])
        XCTAssertEqual(items[0].selectedSystemName, "psx")

        let result = ROMImporter.importItems(items, systems: systems, mode: .copy, collisionPolicy: .skip, fileManager: fm)
        XCTAssertEqual(result.importedCount, 1)
        XCTAssertEqual(result.skippedCount, 0)
        XCTAssertTrue(result.failedItems.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: romsRoot.appendingPathComponent("psx/Solstice.cue").path))
        XCTAssertTrue(fm.fileExists(atPath: romsRoot.appendingPathComponent("psx/Solstice (Track 01).bin").path))
        // Copy preserves source files
        XCTAssertTrue(fm.fileExists(atPath: binURL.path))

        // Second import skips existing files
        let second = ROMImporter.importItems(items, systems: systems, mode: .copy, collisionPolicy: .skip, fileManager: fm)
        XCTAssertEqual(second.importedCount, 0)
        XCTAssertEqual(second.skippedCount, 1)
    }

    func testClassifiesAndPlansEmulatorPackages() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("cartridgebay-pkg-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temp) }
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)

        let systems = makeSystems(baseDir: temp)
        let cia = temp.appendingPathComponent("Update.cia")
        let pkg = temp.appendingPathComponent("DLC.pkg")
        let rap = temp.appendingPathComponent("GAME.rap")
        try Data("cia".utf8).write(to: cia)
        try Data("pkg".utf8).write(to: pkg)
        try Data("rap".utf8).write(to: rap)

        guard case .installablePackage(let ciaKind, _) = ROMImportClassifier.classify(fileURL: cia, systems: systems) else {
            return XCTFail("Expected .cia to classify as installablePackage")
        }
        XCTAssertEqual(ciaKind, .cia3DS)

        guard case .installablePackage(let pkgKind, _) = ROMImportClassifier.classify(fileURL: pkg, systems: systems) else {
            return XCTFail("Expected .pkg to classify as installablePackage")
        }
        XCTAssertEqual(pkgKind, .pkgPS3)

        guard case .installablePackage(let rapKind, _) = ROMImportClassifier.classify(fileURL: rap, systems: systems) else {
            return XCTFail("Expected .rap to classify as installablePackage")
        }
        XCTAssertEqual(rapKind, .rapPS3)

        let fakeHome = temp.appendingPathComponent("home", isDirectory: true)
        let existingFiles: Set<String> = [
            "/Applications/Azahar.app",
            "/Applications/Azahar.app/Contents/MacOS/Azahar",
            "/Applications/RPCS3.app",
            "/Applications/RPCS3.app/Contents/MacOS/RPCS3"
        ]
        let existingDirs: Set<String> = [
            "/Applications/Azahar.app",
            "/Applications/RPCS3.app"
        ]
        let builder = LaunchCommandBuilder(
            homeDirectory: fakeHome,
            searchPaths: [],
            fileExists: { existingFiles.contains($0) },
            isDirectory: { existingDirs.contains($0) }
        )
        let service = PackageInstallService(homeDirectory: fakeHome)
        let rules = ESFindRulesParser.builtInFallbackRules()

        let ciaPlan = try service.buildPlan(for: cia, findRules: rules, commandBuilder: builder)
        XCTAssertEqual(
            ciaPlan.action,
            .cliInstall(
                executableURL: URL(fileURLWithPath: "/Applications/Azahar.app/Contents/MacOS/Azahar"),
                arguments: ["-i", cia.standardizedFileURL.path]
            )
        )

        let pkgPlan = try service.buildPlan(for: pkg, findRules: rules, commandBuilder: builder)
        XCTAssertEqual(
            pkgPlan.action,
            .cliInstall(
                executableURL: URL(fileURLWithPath: "/Applications/RPCS3.app/Contents/MacOS/RPCS3"),
                arguments: ["--installpkg", pkg.standardizedFileURL.path]
            )
        )

        try service.install(fileURL: rap, findRules: rules, fileManager: fm, commandBuilder: builder)
        let copiedRap = service.rpcs3ExdataDirectory().appendingPathComponent("GAME.rap")
        XCTAssertTrue(fm.fileExists(atPath: copiedRap.path))
    }
}
