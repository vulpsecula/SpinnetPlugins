import AppKit
import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// A Plugin's Commands are written by hand, so an entry point its App
/// documents is easy to leave out unnoticed. Every Plugin that controls an App
/// or opens its links therefore ships a record in `Tests/Fixtures/AppInterfaces/` of all the App
/// offers, each entry either reached by Commands or omitted for a reason.
final class AppInterfaceCoverageTests: XCTestCase {
    private struct Record: Decodable {
        let bundle_id: String
        let checked_app_version: String
        let source: String
        let entries: [String: Entry]
    }

    private struct Entry: Decodable {
        let commands: [String]?
        let omitted: String?
    }

    private static let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private static let records = tests.appendingPathComponent("Fixtures/AppInterfaces")

    private func appPlugins() throws -> [(name: String, manifest: PluginManifest)] {
        let plugins = Self.tests.deletingLastPathComponent().appendingPathComponent("Plugins")
        return try FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "spinnetplugin" }
            .map { ($0.deletingPathExtension().lastPathComponent, try PluginUnderTest(packageAt: $0).manifest) }
            .filter { !Self.apps(of: $0.manifest).isEmpty }
    }

    private static func apps(of manifest: PluginManifest) -> [PluginCapabilityScope.ExternalAppScope] {
        [PluginCapability.controlExternalApp, .openAppLinks].flatMap { manifest.scope(for: $0)?.externalApps ?? [] }
    }

    private func record(for name: String) throws -> Record {
        let file = Self.records.appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: file) else {
            throw MissingRecord("\(name) controls an App: list everything the App documents in Tests/Fixtures/AppInterfaces/\(name).json")
        }
        return try JSONDecoder().decode(Record.self, from: data)
    }

    private struct MissingRecord: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    func testEveryEntryPointOfAnAppHasACommandOrAReason() throws {
        let plugins = try appPlugins()
        XCTAssertFalse(plugins.isEmpty)
        for (name, manifest) in plugins {
            let record = try record(for: name)
            XCTAssertEqual(Self.apps(of: manifest).map(\.bundleID), [record.bundle_id.lowercased()], name)
            for (entry, coverage) in record.entries {
                let hasCommands = !(coverage.commands ?? []).isEmpty
                let hasReason = !(coverage.omitted ?? "").isEmpty
                XCTAssertTrue(hasCommands != hasReason, "\(name): give “\(entry)” either commands or the reason it is omitted")
            }
            XCTAssertEqual(Set(record.entries.values.flatMap { $0.commands ?? [] }),
                           Set(manifest.commands.map(\.id.rawValue)),
                           "\(name): the record and the manifest must name the same Commands")
        }
    }

    /// Apps gain entry points in their own releases. Run before releasing one
    /// of these Plugins: a newer installed App means its source needs another
    /// look, then a new `checked_app_version`.
    func testOptInRecordsMatchTheInstalledApps() throws {
        guard ProcessInfo.processInfo.environment["CHECK_INSTALLED_APPS"] == "1" else {
            throw XCTSkip("Set CHECK_INSTALLED_APPS=1 to compare the records with the installed Apps")
        }
        for (name, _) in try appPlugins() {
            let record = try record(for: name)
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundle_id),
                  let version = Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String else {
                print("\(name): \(record.bundle_id) is not installed, not checked")
                continue
            }
            XCTAssertEqual(version, record.checked_app_version,
                           "\(name): compare \(record.source) with the record, then update checked_app_version")
        }
    }
}
