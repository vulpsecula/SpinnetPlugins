import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// Holds every shipped package to README.md's "Writing Plugin text": all of it
/// localizable and translated, and free of the wording the README rules out.
/// It reads the package files, so a string is checked whether or not a test
/// runs the code that shows it.
final class PluginCopyTests: XCTestCase {
    private static let languages = ["zh-Hans"]
    private static let packages: [URL] = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Plugins")
        return ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "spinnetplugin" }.sorted { $0.path < $1.path }
    }()

    /// Fixed English text the Host hands a script, which the script passes to
    /// `spinnet.localized`. No literal in the package names it.
    private static let hostText: [String: Set<String>] = ["Homebrew.spinnetplugin": [
        "Already managed by Homebrew",
        "Cask uses an installer, so it cannot be adopted",
        "Installed version differs from cask; Homebrew will not adopt it",
        "Unlikely match; name matches, but App filename differs",
        "Ready to adopt; bundle ID and App match (asks for confirmation)",
        "Likely match; App filename and version match (bundle ID not checked)",
        "Homebrew was not found at /opt/homebrew/bin/brew or /usr/local/bin/brew. Visit https://brew.sh to install it.",
        "Homebrew timed out.",
        "Could not load data from Homebrew.",
        "Homebrew returned too much output.",
        "Another Homebrew Task is running or waiting for confirmation.",
        "The selected package is no longer available.",
        "This package's tap is not trusted in Homebrew.",
        "This package is already installed.",
        "This package is already up to date or pinned.",
        "Homebrew would now make different changes. Check them and confirm again.",
        "No unpinned upgrades available.",
        "Homebrew dry run. Versions, dependencies and warnings below come from Homebrew. Download sizes appear only when Homebrew reports them.",
        "Homebrew dry run failed. Check the output below before choosing a Task."
    ]]

    /// Names shown as they are in every language: product names, addresses and
    /// examples of input. Everything else needs a translation, even one that
    /// repeats the English.
    private static func isLanguageNeutral(_ text: String) -> Bool {
        !text.contains { $0.isLetter } || text.hasPrefix("https://") || text.hasPrefix("{\"")
            || ["Google", "DeepL", "OpenAI", "gpt-4.1-mini"].contains(text)
    }

    func testEveryTextOfEveryPackageIsTranslated() throws {
        XCTAssertFalse(Self.packages.isEmpty)
        for package in Self.packages {
            let name = package.lastPathComponent
            let text = try manifestText(of: package).union(scriptText(of: package)).union(Self.hostText[name] ?? [])
            for language in Self.languages {
                let file = package.appendingPathComponent("localizations/\(language).json")
                let table = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String], file.path)
                let missing = text.filter { table[$0] == nil && !Self.isLanguageNeutral($0) }
                XCTAssertEqual(missing.sorted(), [], "\(name): add these to localizations/\(language).json")
                XCTAssertEqual(Set(table.keys).subtracting(text).sorted(), [],
                               "\(name): localizations/\(language).json translates text the package no longer shows")
            }
        }
    }

    /// The user agrees to what they read here, so every Capability says what
    /// this Plugin does with it, and never that it only might.
    func testEveryCapabilitySaysWhatItIsFor() throws {
        var purposes: [String: Set<PluginCapability>] = [:]
        for package in Self.packages {
            let manifest = try PluginUnderTest(packageAt: package).manifest
            for capability in manifest.capabilities {
                let purpose = try XCTUnwrap(manifest.capabilityPurposes[capability],
                                            "\(manifest.name): say in capability_purposes what \(capability.rawValue) is for")
                XCTAssertTrue(purpose.hasSuffix("."), "\(manifest.name): write “\(purpose)” as a sentence")
                XCTAssertNil(purpose.range(of: #"\b(may|might|optional|optionally|allows?|access|permission)\b"#,
                                           options: [.regularExpression, .caseInsensitive]),
                             "\(manifest.name): “\(purpose)” should say what happens, not that it is allowed")
                purposes[purpose, default: []].insert(capability)
            }
        }
        XCTAssertFalse(purposes.isEmpty)
        for (purpose, capabilities) in purposes {
            XCTAssertEqual(capabilities.count, 1, "“\(purpose)” cannot explain \(capabilities.map(\.rawValue).sorted())")
        }
    }

    /// Text given to a component as a bare literal can never be translated.
    func testScriptsShowNoTextOutsideLocalized() throws {
        let bare = try NSRegularExpression(
            pattern: #"\b(?:title|submitTitle|text|subtitle|placeholder|status|emptyText|unavailable|detail|toast)(?::\s*|\()"((?:[^"\\]|\\.)*)""#)
        // Product names a page or section carries as its title.
        let names: Set<String> = ["Homebrew", "DeepL", "Google", "OpenAI"]
        for package in Self.packages {
            for (script, source) in try scripts(of: package) {
                let found = matches(of: bare, in: source).filter { $0.contains(where: \.isLetter) && !names.contains($0.trimmingCharacters(in: .whitespaces)) }
                XCTAssertEqual(found, [], "\(package.lastPathComponent)/\(script): pass these through spinnet.localized")
            }
        }
    }

    /// A sentence kept in a variable or a fallback is easy to miss, so every
    /// literal that reads as words is translated, thrown at a developer, or
    /// listed here because the user never sees it.
    func testEverySentenceInAScriptIsTranslated() throws {
        let words = try NSRegularExpression(pattern: #"(Error\()?"([A-Z][a-z]+ (?:[^"\\\n]|\\.)*[A-Za-z.])\s*""#)
        let unseen = ["You are a translation engine.", "Reply with the translation only,", "Bearer {credential}"]
        for package in Self.packages {
            let text = try manifestText(of: package).union(scriptText(of: package))
            for (script, source) in try scripts(of: package) {
                let code = source.replacingOccurrences(of: #"(?m)^\s*//.*$"#, with: "", options: .regularExpression)
                let found = words.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match -> String? in
                    guard match.range(at: 1).location == NSNotFound, let range = Range(match.range(at: 2), in: code) else { return nil }
                    let literal = code[range].replacingOccurrences(of: #"\""#, with: "\"")
                    return text.contains(literal) || unseen.contains(where: literal.hasPrefix) ? nil : literal
                }
                XCTAssertEqual(found, [], "\(package.lastPathComponent)/\(script): pass these through spinnet.localized")
            }
        }
    }

    /// The translations load in the Host: every package shows its own Chinese
    /// Command titles, and a script's page and message follow.
    func testPackagesAndScriptsShowSimplifiedChinese() throws {
        for package in Self.packages {
            let english = try PluginUnderTest(packageAt: package).manifest
            let chinese = try PluginUnderTest(packageAt: package, language: "zh-Hans").manifest
            for (source, shown) in zip(english.commands, chinese.commands) {
                // Homebrew's own word for a tap stays as it is.
                if source.title != "Tap" { XCTAssertNotEqual(source.title, shown.title, package.lastPathComponent) }
                XCTAssertTrue(source.matchesExecutableDefinition(shown), "Translating \(source.title) changes no Action")
            }
        }
        let helper = try PluginTestHelper(); defer { helper.shutdown() }
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent("copy-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let homebrew = try PluginUnderTest(named: "Homebrew.spinnetplugin", language: "zh-Hans")
        let page = try helper.run(.init("brew.cleanup"), of: homebrew, answering: RecordedHostServices(
            operations: ["activities.list": .value(.array([]))], storage: PluginStorage(directory: storage))).answer().page
        guard case .choiceField(let section)? = page?.component("section") else { return XCTFail("Missing navigation") }
        XCTAssertEqual(section.choices.prefix(4).map(\.title), ["列表", "搜索", "可升级", "接管"])
        let spotify = try PluginUnderTest(named: "Spotify.spinnetplugin", language: "zh-Hans")
        XCTAssertEqual(try helper.run(.init("spotify.toggle"), of: spotify,
            answering: RecordedHostServices(operations: ["apps.runScript": .value(.null)])).answer().toast, "已向 Spotify 发送“播放/暂停”。")
    }

    func testTextUsesNoDotSeparatorsAndNoEllipsisWithoutFurtherInput() throws {
        // "…" belongs to work in progress and to search fields, never to a
        // button that only asks for confirmation. A button that does need more
        // input before it acts is listed here with its reason.
        let progress = try NSRegularExpression(pattern: #"^(?:\w+ing\b.*|Search .*|Filter .*)…$"#)
        let asksForInput: Set<String> = []
        for package in Self.packages {
            var all = try manifestText(of: package).union(scriptText(of: package))
            for language in Self.languages {
                let file = package.appendingPathComponent("localizations/\(language).json")
                let table = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String] ?? [:]
                for (source, translation) in table where translation.contains("…") && !source.contains("…") {
                    XCTFail("\(package.lastPathComponent): “\(translation)” adds an ellipsis its source does not have")
                }
                all.formUnion(table.values.filter { $0.contains("·") || $0.contains("•") })
            }
            XCTAssertEqual(all.filter { $0.contains("·") || $0.contains("•") }.sorted(), [],
                           "\(package.lastPathComponent): write a sentence, comma or parentheses instead of a dot")
            let ellipses = all.filter { $0.hasSuffix("…") && !asksForInput.contains($0) }
            XCTAssertEqual(ellipses.filter { matches(of: progress, in: $0, group: 0).isEmpty }.sorted(), [],
                           "\(package.lastPathComponent): only an action that still needs input ends in an ellipsis")
        }
    }

    // MARK: Reading a package

    private func manifestText(of package: URL) throws -> Set<String> {
        let data = try Data(contentsOf: package.appendingPathComponent("manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var text: Set<String> = []
        func add(_ object: [String: Any], _ keys: [String]) { text.formUnion(keys.compactMap { object[$0] as? String }) }
        func add(field: [String: Any]) {
            add(field, ["title", "placeholder", "group"])
            text.formUnion(field["choice_titles"] as? [String] ?? [])
            for column in field["columns"] as? [[String: Any]] ?? [] { add(column, ["title", "placeholder"]) }
        }
        add(manifest, ["name", "description"])
        text.formUnion((manifest["capability_purposes"] as? [String: String] ?? [:]).values)
        for command in try XCTUnwrap(manifest["commands"] as? [[String: Any]]) {
            add(command, ["title", "description"])
            if let field = command["configuration_field"] as? [String: Any] { add(field: field) }
            for field in command["configuration_fields"] as? [[String: Any]] ?? [] { add(field: field) }
        }
        for field in manifest["settings_fields"] as? [[String: Any]] ?? [] { add(field: field) }
        return text
    }

    /// Every literal a script passes to `spinnet.localized`, or to the `t` it
    /// names it by, including the fallback in `t(message || "…")`.
    private func scriptText(of package: URL) throws -> Set<String> {
        let call = try NSRegularExpression(
            pattern: #"(?:\bt|spinnet\.localized)\((?:[^"()]*(?:\([^()]*\))?[^"()]*\|\|\s*)?"((?:[^"\\]|\\.)*)""#)
        return try scripts(of: package).reduce(into: []) { text, script in
            text.formUnion(matches(of: call, in: script.source).filter { !$0.isEmpty })
        }
    }

    private func scripts(of package: URL) throws -> [(name: String, source: String)] {
        try FileManager.default.contentsOfDirectory(at: package, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "js" }.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    private func matches(of expression: NSRegularExpression, in source: String, group: Int = 1) -> [String] {
        expression.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap {
            Range($0.range(at: group), in: source).map { source[$0].replacingOccurrences(of: #"\""#, with: "\"") }
        }
    }
}
