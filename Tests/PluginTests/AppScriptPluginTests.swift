import AppKit
import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// What the Finder, Google Chrome, Safari and Music Commands ask of their
/// packaged scripts, and what they say about the answers. The App itself is
/// recorded: these tests start none and need no permission.
final class AppScriptPluginTests: XCTestCase {
    private func run(_ command: String, input: JSONValue = .null, of name: String, language: String? = nil, inFilePanel: Bool = false,
                     answering answer: @escaping (_ handler: String, _ arguments: [JSONValue]) throws -> JSONValue) throws
        -> (toast: String?, requests: [PluginTestRequest]) {
        let plugin = try PluginUnderTest(named: name + ".spinnetplugin", language: language ?? "en")
        let helper = try PluginTestHelper()
        defer { helper.shutdown() }
        let services = RecordedHostServices(operations: [
            "apps.runScript": .answer { request in
                let (handler, arguments) = try Self.call(request)
                return try answer(handler, arguments)
            },
            "window.goToFolder": .value(.object(["shown": .bool(inFilePanel)])),
            "clipboard.write": .value(.null), "open.url": .value(.null), "open.path": .value(.null)
        ])
        let outcome = helper.run(PluginTestInvocation(command, input: input), of: plugin, answering: services)
        let toast: String? = try outcome.answer().toast
        for request in outcome.requests where request.operation == "apps.runScript" {
            try assertPackaged(request.input, by: plugin.package, for: command)
        }
        return (toast, outcome.requests)
    }

    private static func call(_ request: JSONValue) throws -> (handler: String, arguments: [JSONValue]) {
        guard case .string(let handler)? = request.value(atPointer: "/handler") else {
            throw PluginHostServiceError.invalidInput("No handler")
        }
        guard case .array(let arguments)? = request.value(atPointer: "/arguments") else { return (handler, []) }
        return (handler, arguments)
    }

    /// A call names a declared script, and a handler of it taking as many
    /// arguments. AppleScript would only say so in the user's hands.
    private func assertPackaged(_ request: JSONValue, by package: PluginPackage, for command: String) throws {
        let (handler, arguments) = try Self.call(request)
        let data = try Data(contentsOf: package.rootURL.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(JSONValue.self, from: data)
        guard case .array(let scripts)? = manifest.value(atPointer: "/app_scripts") else { return XCTFail("No scripts") }
        let script = try XCTUnwrap(scripts.first { $0.value(atPointer: "/id") == request.value(atPointer: "/script") }, command)
        if case .array(let commands)? = script.value(atPointer: "/command_ids") {
            XCTAssertTrue(commands.contains(.string(command)), "\(command) may not run \(script)")
        }
        guard case .string(let file)? = script.value(atPointer: "/file") else { return XCTFail("No file") }
        let source = try String(contentsOf: package.rootURL.appendingPathComponent(file), encoding: .utf8)
        let declaration = try XCTUnwrap(source.range(of: #"(?m)^on \#(handler)\(([^)]*)\)$"#, options: .regularExpression)
            .map { source[$0] }, "\(file) has no handler \(handler)")
        let parameters = declaration.split(separator: "(")[1].dropLast().split(separator: ",")
        XCTAssertEqual(parameters.count, arguments.count, "\(handler) in \(file)")
    }

    private func written(_ requests: [PluginTestRequest]) -> JSONValue? {
        requests.first { $0.operation == "clipboard.write" }?.input
    }

    // MARK: Finder

    /// Finder answers with `URL` text: it refuses a sandboxed script's alias.
    func testFinderCopiesPathsAndNamesOfTheSelection() throws {
        let selection = JSONValue.array([.string("file:///Users/me/Projects/"), .string("file:///Users/me/a:b%20100%25%20%E4%B8%AD.txt")])
        let paths = try run("finder.copy-path", of: "Finder") { _, _ in selection }
        XCTAssertEqual(written(paths.requests), .string("/Users/me/Projects\n/Users/me/a:b 100% 中.txt"))
        XCTAssertEqual(paths.toast, "2 paths copied.")
        let names = try run("finder.copy-name", of: "Finder") { _, _ in selection }
        XCTAssertEqual(written(names.requests), .string("Projects\na/b 100% 中.txt"), "Finder shows a stored colon as a slash")
        XCTAssertEqual(names.toast, "2 names copied.")
        let root = try run("finder.copy-path", of: "Finder") { _, _ in .array([.string("file:///")]) }
        XCTAssertEqual(written(root.requests), .string("/"))
        XCTAssertEqual(root.toast, "Path copied.")
    }

    func testCopyPathFallsBackToTheCurrentFolder() throws {
        func copy(_ selection: [String], folder: JSONValue) throws -> (JSONValue?, String?) {
            let result = try run("finder.copy-path", of: "Finder") { handler, _ in
                handler == "selectedLinks" ? .array(selection.map(JSONValue.string)) : folder
            }
            return (written(result.requests), result.toast)
        }
        let folder = JSONValue.string("file:///Users/me/My%20Work/")
        XCTAssertTrue(try copy(["file:///a.txt", "file:///b/"], folder: folder) == (.string("/a.txt\n/b"), "2 paths copied."))
        XCTAssertTrue(try copy([], folder: folder) == (.string("/Users/me/My Work"), "Path copied."))
        XCTAssertTrue(try copy([], folder: .null) == (nil, "This Finder window shows no folder."))
    }

    func testFinderWithNothingSelectedLeavesTheClipboardAlone() throws {
        let name = try run("finder.copy-name", of: "Finder") { _, _ in .array([]) }
        XCTAssertEqual(name.toast, "Nothing is selected in Finder.")
        XCTAssertNil(written(name.requests))
        let open = try run("finder.open-with", input: .string("/Applications/iTerm.app"), of: "Finder") { _, _ in .array([]) }
        XCTAssertEqual(open.toast, "Nothing is selected in Finder.")
    }

    func testFinderOpensWithTheChosenAppAndTerminalByDefault() throws {
        func opened(_ requests: [PluginTestRequest]) -> [JSONValue] { requests.filter { $0.operation == "open.path" }.map(\.input) }
        func target(_ path: String, _ app: String) -> JSONValue { .object(["path": .string(path), "application": .string(app)]) }
        for (input, app) in [(JSONValue.null, "com.apple.Terminal"), (.string("/Applications/iTerm.app"), "/Applications/iTerm.app")] {
            let result = try run("finder.open-in-terminal", input: input, of: "Finder") { _, _ in .string("file:///Users/me/My%20Work/") }
            XCTAssertEqual(opened(result.requests), [target("/Users/me/My Work", app)])
            XCTAssertNil(result.toast)
        }
        let computer = try run("finder.open-in-terminal", of: "Finder") { _, _ in .null }
        XCTAssertEqual(computer.toast, "This Finder window shows no folder.")
        XCTAssertEqual(opened(computer.requests), [])

        let editor = JSONValue.string("com.microsoft.VSCode")
        let two = try run("finder.open-with", input: editor, of: "Finder") { _, _ in .array([.string("file:///a.txt"), .string("file:///b/")]) }
        XCTAssertEqual(opened(two.requests), [target("/a.txt", "com.microsoft.VSCode"), target("/b", "com.microsoft.VSCode")])
        let many = try run("finder.open-with", input: editor, of: "Finder") { _, _ in .array((0...20).map { .string("file:///\($0)") }) }
        XCTAssertEqual(many.toast, "Select at most 20 items to open.")
        XCTAssertEqual(opened(many.requests), [])
        let unset = try run("finder.open-with", of: "Finder") { _, _ in XCTFail("No App was chosen"); return .null }
        XCTAssertEqual(unset.toast, "Choose an App for Open With first.")
    }

    // MARK: Go to Directory

    /// Going somewhere is all it does, and only the user knows where: the
    /// Library asks for the directory before the Menu Item is added.
    func testGoToDirectoryIsOneCommandThatNeedsItsDirectoryFirst() throws {
        let manifest = try PluginUnderTest(named: "GoToDirectory.spinnetplugin").manifest
        XCTAssertEqual(manifest.commands.map(\.id.rawValue), ["go-to-directory.go"])
        XCTAssertEqual(manifest.preset.readiness, .setupRequired)
        XCTAssertTrue(manifest.preset.defaultInputs.isEmpty)
    }

    /// Finder is given names, never a path: `~` and disks have their own
    /// start, and a stored colon is a slash in Finder.
    func testGoToDirectoryNamesTheFolderToFinder() throws {
        for (path, disk, names) in [("~/Downloads", "~", ["Downloads"]), ("~", "~", []), ("/", "", []),
                                    (" /Users/me/My Work/a:b/ ", "", ["Users", "me", "My Work", "a/b"]),
                                    ("/Volumes/Backup/2026", "Backup", ["2026"]), ("/Volumes", "", ["Volumes"])] {
            var asked: [JSONValue] = []
            let result = try run("go-to-directory.go", input: .string(path), of: "GoToDirectory") { handler, arguments in
                XCTAssertEqual(handler, "showFolder"); asked = arguments; return .bool(true)
            }
            XCTAssertEqual(asked, [.string(disk), .array(names.map(JSONValue.string))], path)
            XCTAssertNil(result.toast)
            XCTAssertFalse(result.requests.contains { $0.operation == "open.path" }, path)
        }
    }

    /// An Open or Save panel in front, in any App, goes there instead, and
    /// Finder is left as it is.
    func testGoToDirectoryUsesTheOpenOrSavePanelInFront() throws {
        for (path, sent) in [("~/Downloads", "~/Downloads"), (" /Volumes/Backup ", "/Volumes/Backup"), ("~", "~/")] {
            let result = try run("go-to-directory.go", input: .string(path), of: "GoToDirectory", inFilePanel: true) { _, _ in
                XCTFail("The panel is where the user is"); return .null
            }
            XCTAssertEqual(result.requests.map(\.operation), ["window.goToFolder"])
            XCTAssertEqual(result.requests.first?.input, .string(sent))
            XCTAssertNil(result.toast)
        }
    }

    /// Finder finds no link, hidden folder or missing one by name. Spinnet
    /// opens those, which also reports a missing one.
    func testGoToDirectoryLetsSpinnetOpenWhatFinderDoesNotName() throws {
        for path in ["~/.config", "/tmp", "/Users/me/../you"] {
            let result = try run("go-to-directory.go", input: .string(path), of: "GoToDirectory") { _, _ in .bool(false) }
            XCTAssertEqual(result.requests.last?.operation, "open.path")
            XCTAssertEqual(result.requests.last?.input, .string(path))
        }
        for (input, toast) in [(JSONValue.null, "Choose a directory for Go to Directory first."),
                               (.string("Downloads"), "The directory must be a full path or start with ~/.")] {
            let result = try run("go-to-directory.go", input: input, of: "GoToDirectory") { _, _ in XCTFail("Nowhere to go"); return .null }
            XCTAssertEqual(result.toast, toast)
        }
    }

    // MARK: Browsers

    private let browsers = [("GoogleChrome", "chrome", "Google Chrome"), ("Safari", "safari", "Safari")]
    private func page(_ title: String, _ link: String) -> JSONValue { .object(["title": .string(title), "link": .string(link)]) }

    func testBrowsersCopyThePageAsALinkAndAsMarkdown() throws {
        for (package, prefix, _) in browsers {
            let answer = page("A [draft]\n of \\ it", "https://example.com/a_(b)?q=1")
            let link = try run("\(prefix).copy-link", of: package) { _, _ in answer }
            XCTAssertEqual(written(link.requests), .string("https://example.com/a_(b)?q=1"))
            let markdown = try run("\(prefix).copy-markdown-link", of: package) { _, _ in answer }
            XCTAssertEqual(written(markdown.requests), .string(#"[A \[draft\] of \\ it](https://example.com/a_%28b%29?q=1)"#))
            let untitled = try run("\(prefix).copy-markdown-link", of: package) { _, _ in self.page(" ", "https://example.com") }
            XCTAssertEqual(written(untitled.requests), .string("[https://example.com](https://example.com)"))
        }
    }

    func testBrowsersOpenOnlyWebPagesInTheChosenBrowser() throws {
        for (package, prefix, _) in browsers {
            let command = "\(prefix).open-in-browser", other = JSONValue.string("/Applications/Firefox.app")
            let opened = try run(command, input: other, of: package) { _, _ in self.page("T", "https://example.com") }
            XCTAssertEqual(opened.requests.last?.input, .object(["url": .string("https://example.com"), "application": other]))
            for address in ["file:///etc/hosts", "chrome://settings", "javascript:alert(1)"] {
                let refused = try run(command, input: other, of: package) { _, _ in self.page("T", address) }
                XCTAssertEqual(refused.toast, "Only web pages can open in another browser.")
                XCTAssertFalse(refused.requests.contains { $0.operation == "open.url" })
            }
            let unset = try run(command, of: package) { _, _ in XCTFail("No browser was chosen"); return .null }
            XCTAssertEqual(unset.toast, "Choose a browser for Open in Another Browser first.")
        }
    }

    func testBrowsersWithoutAPageSaySoAndTouchNothing() throws {
        for (package, prefix, name) in browsers {
            for answer in [JSONValue.null, .object(["title": .string("Start"), "link": .null])] {
                let result = try run("\(prefix).copy-link", of: package) { _, _ in answer }
                XCTAssertEqual(result.toast, "No page is open in \(name).")
                XCTAssertNil(written(result.requests))
            }
            let duplicate = try run("\(prefix).duplicate-tab", of: package) { _, _ in .bool(false) }
            XCTAssertEqual(duplicate.toast, "No page is open in \(name).")
        }
    }

    // MARK: Music

    func testMusicStepsAndClampsItsVolumeAndReportsWhatMusicAnswers() throws {
        for (command, input, current, sent) in [("music.volume-up", JSONValue.null, 98.0, 100.0), ("music.volume-down", .null, 3, 0),
                                                ("music.volume", .string(" 37 "), 10, 37)] {
            let result = try run(command, input: input, of: "Music") { handler, arguments in
                handler == "readVolume" ? .number(current) : arguments[0]
            }
            XCTAssertEqual(result.requests.last?.input.value(atPointer: "/arguments/0"), .number(sent))
            XCTAssertEqual(result.toast, "Music volume: \(Int(sent))%.")
        }
        for invalid in ["-1", "101", "2.5", ""] {
            let refused = try run("music.volume", input: .string(invalid), of: "Music") { _, _ in XCTFail(invalid); return .null }
            XCTAssertEqual(refused.toast, "Set Volume needs a whole number from 0 to 100.")
        }
    }

    func testMusicSaysWhatChangedAndWhenNothingPlays() throws {
        for (command, answer, toast) in [
            ("music.next", JSONValue.string("Song"), "Song"), ("music.next", .null, "No current track. Choose a track in Music."),
            ("music.repeat", .string("all"), "Music repeats all songs."), ("music.repeat", .string("one"), "Music repeats this song."),
            ("music.repeat", .string("off"), "Music repeat is off."),
            ("music.shuffle", .bool(false), "Music shuffle is off."), ("music.favorite", .bool(true), "Added to Favorites."),
            ("music.favorite", .bool(false), "Removed from Favorites."), ("music.favorite", .null, "No current track. Choose a track in Music."),
            ("music.add-to-library", .null, "No current track. Choose a track in Music."),
            ("music.add-to-library", .string("added"), "Added to Library."),
            ("music.add-to-library", .string("already"), "Already in your Library."),
            ("music.add-to-library", .string("refused"), "Music could not add this track.")
        ] {
            XCTAssertEqual(try run(command, of: "Music") { _, _ in answer }.toast, toast, command)
        }
    }

    /// Music's own mute forgets the volume and always reads as off.
    func testMusicMuteReturnsToTheVolumeBeforeIt() throws {
        let plugin = try PluginUnderTest(named: "Music.spinnetplugin")
        let helper = try PluginTestHelper()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { helper.shutdown(); try? FileManager.default.removeItem(at: folder) }
        let storage = PluginStorage(directory: folder)
        var volume = 0.0
        func press() throws -> String? {
            try helper.run(PluginTestInvocation("music.mute"), of: plugin, answering: RecordedHostServices(operations: [
                "apps.runScript": .answer { request in
                    let (handler, arguments) = try Self.call(request)
                    if handler == "changeVolume", case .number(let value)? = arguments.first { volume = value }
                    return .number(volume)
                }], storage: storage)).answer().toast
        }
        XCTAssertEqual(try press(), "Music unmuted.")
        XCTAssertEqual(volume, 50, "Nothing is remembered yet")
        volume = 37
        XCTAssertEqual(try press(), "Music muted.")
        XCTAssertEqual(volume, 0)
        XCTAssertEqual(try press(), "Music unmuted.")
        XCTAssertEqual(volume, 37)
    }

    // MARK: Every Plugin with scripts

    /// A shortcut pressed for one App must never reach another.
    func testShortcutsOfAnAppPluginAreBoundToItsApp() throws {
        for (name, bundleID) in [("Finder", "com.apple.finder"), ("GoogleChrome", "com.google.Chrome"), ("Safari", "com.apple.Safari")] {
            let directory = try PluginUnderTest(named: name + ".spinnetplugin").package.rootURL
            let manifest = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: directory.appendingPathComponent("manifest.json")))
            guard case .array(let commands)? = manifest.value(atPointer: "/commands") else { return XCTFail("No Commands") }
            let shortcuts = commands.filter { $0.value(atPointer: "/host_command") == .string("keyboard.press") }
            XCTAssertFalse(shortcuts.isEmpty, name)
            for shortcut in shortcuts { XCTAssertEqual(shortcut.value(atPointer: "/input/bundle_id"), .string(bundleID)) }
        }
    }

    /// AppleScript refuses a name an App or the language already uses only
    /// when it compiles, which needs the App's own scripting dictionary.
    func testPackagedScriptsCompileForInstalledApps() throws {
        let plugins = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Plugins")
        var checked = 0
        for package in try FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            let folder = package.appendingPathComponent("scripts")
            for script in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where script.pathExtension == "applescript" {
                let source = try String(contentsOf: script, encoding: .utf8)
                let target = try XCTUnwrap(source.range(of: #"(?<=application id ")[^"]+"#, options: .regularExpression)
                    .map { String(source[$0]) }, script.path)
                guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) != nil else { continue }
                var error: NSDictionary?
                XCTAssertTrue(try XCTUnwrap(NSAppleScript(source: source)).compileAndReturnError(&error), "\(script.path): \(error ?? [:])")
                checked += 1
            }
        }
        if checked == 0 { throw XCTSkip("None of the scripted Apps is installed") }
    }

    /// These wordings compile here and fail for some users, so only the App
    /// or an older macOS would have shown them.
    func testScriptsAvoidWordingsThatFailOnlyInTheApp() throws {
        func source(_ package: String, _ script: String) throws -> String {
            let plugin = try PluginUnderTest(named: "\(package).spinnetplugin")
            return try String(contentsOf: plugin.package.rootURL.appendingPathComponent("scripts/\(script).applescript"), encoding: .utf8)
                .split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("--") }.joined(separator: "\n")
        }
        XCTAssertFalse(try source("GoogleChrome", "chrome").contains("after active tab"),
                       "Chrome refuses its active tab as a place (-10008); name the tab by number")
        for package in ["Finder", "GoToDirectory"] {
            let finder = try source(package, "finder")
            for refused in ["alias", "POSIX", "make new folder", "open "] {
                XCTAssertFalse(finder.contains(refused), "Finder refuses files to a sandboxed script: \(refused)")
            }
        }
        let music = try source("Music", "music")
        XCTAssertFalse(music.contains("mute"), "Music's mute cannot be undone or read")
        XCTAssertFalse(music.contains("favorited") || music.contains("loved"),
                       "macOS 13 and 14 name this property differently; use its code")
    }
}
