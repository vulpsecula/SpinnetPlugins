import AppKit
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

final class OfficialPackagesTests: XCTestCase {
    func testEveryShippedPackageLoadsWithItsExistingIdentityAndStableContract() throws {
        let packages = try packages()
        XCTAssertEqual(Set(packages.map { $0.manifest.id.rawValue }), [
            "com.spinnet.bob", "com.spinnet.clipboard-history", "com.spinnet.builtin.copy-selected-text",
            "com.spinnet.builtin.cut", "com.spinnet.builtin.open-application", "com.spinnet.builtin.open-file",
            "com.spinnet.builtin.open-folder", "com.spinnet.builtin.open-url", "com.spinnet.builtin.paste",
            "com.spinnet.builtin.keyboard-shortcut", "com.spinnet.builtin.service", "com.spinnet.builtin.run-shortcut",
            "com.spinnet.builtin.screenshot", "com.spinnet.shottr", "com.spinnet.smart-jump",
            "com.spinnet.translator", "com.spinnet.window-position", "com.spinnet.coffee",
            "com.spinnet.probe.current-app", "com.spinnet.external.spotify", "com.spinnet.system-monitor",
            "com.spinnet.homebrew", "com.spinnet.finder", "com.spinnet.google-chrome", "com.spinnet.safari",
            "com.spinnet.music", "com.spinnet.go-to-directory"
        ])
        XCTAssertEqual(packages.count, 27)
        for plugin in packages {
            XCTAssertEqual(plugin.manifest.hostCompatibility.rawValue, "^1.0.0", plugin.manifest.id.rawValue)
            XCTAssertTrue(plugin.manifest.hostCompatibility.contains(.current))
            XCTAssertEqual(plugin.manifest.updateSource?.github, "vulpsecula/SpinnetPlugins", plugin.manifest.id.rawValue)
        }
    }

    func testEverySymbolIsInTheOldestSupportedMacOSAndFreeToUse() throws {
        let glyphs = "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/"
        guard let availability = NSDictionary(contentsOfFile: glyphs + "name_availability.plist"),
              let years = availability["symbols"] as? [String: String],
              let releases = availability["year_to_release"] as? [String: [String: String]],
              let restricted = NSDictionary(contentsOfFile: glyphs + "symbol_restrictions.strings") as? [String: String]
        else { throw XCTSkip("This macOS does not list its symbols' availability") }
        var checked = 0
        for plugin in try packages() {
            let manifest = plugin.manifest
            let icons = [(manifest.id.rawValue, manifest.icon)] + manifest.commands.map { ($0.id.rawValue, $0.icon) }
            for (owner, icon) in icons {
                guard case .symbol(let name)? = icon else { continue }
                checked += 1
                let release = try XCTUnwrap(years[name].flatMap { releases[$0]?["macOS"] }, "\(owner): \(name) is no SF Symbol")
                XCTAssertNotEqual(release.compare("13.0", options: .numeric), .orderedDescending,
                                  "\(owner): \(name) needs macOS \(release), but Package.swift supports macOS 13")
                XCTAssertNil(restricted[name], "\(owner): \(name) is Apple's own")
            }
        }
        XCTAssertGreaterThan(checked, 100)
    }

    func testAppIconsAreAlikeAndCarryNoAliasArrow() throws {
        let icons = try packageURLs().map { $0.appendingPathComponent("icons/app.png") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        XCTAssertEqual(icons.count, 7)
        for url in icons {
            let name = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            let picture = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)), name)
            XCTAssertEqual([picture.pixelsWide, picture.pixelsHigh], [256, 256], name)
            func isOpaque(_ x: Int, _ y: Int) -> Bool { (picture.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
            let uneven = (0..<256).reduce(0) { count, y in
                count + (0..<128).filter { isOpaque($0, y) != isOpaque(255 - $0, y) }.count
            }
            XCTAssertLessThan(uneven, 100, "\(name): an arrow in one corner makes the outline uneven")
        }
    }

    private func packageURLs() throws -> [URL] {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Plugins")
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "spinnetplugin" }
    }

    private func packages() throws -> [PluginUnderTest] { try packageURLs().map { try PluginUnderTest(packageAt: $0) } }

    func testCatalogueCommandsPreserveTheirNativeConfigurationEditors() throws {
        let expected: [(String, CommandConfigurationFieldKind)] = [
            ("OpenURL", .url), ("OpenApplication", .application), ("OpenFile", .file),
            ("OpenFolder", .folder), ("RunKeyboardShortcut", .keyboardShortcut),
            ("RunShortcut", .shortcut), ("RunMacOSService", .text)
        ]
        for (name, kind) in expected {
            let plugin = try PluginUnderTest(named: name + ".spinnetplugin")
            let command = try XCTUnwrap(plugin.manifest.commands.first)
            XCTAssertNotNil(command.hostServiceID, name)
            XCTAssertEqual(command.configurationField?.kind, kind, name)
            XCTAssertFalse(try XCTUnwrap(command.configurationField?.title).isEmpty, name)
        }
    }
}
