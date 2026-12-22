import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// The repository's Smart Jump package.
enum SmartJumpFixture {
    static func load() throws -> PluginPackage {
        try PluginUnderTest(named: "SmartJump.spinnetplugin").package
    }

    /// Grants the package's Capabilities with their current scopes.
    static func grant(_ package: PluginPackage, in grants: PluginCapabilityGrantStore) {
        for capability in package.manifest.capabilities {
            grants.setDecision(.granted, for: package.manifest.id, pluginVersion: package.manifest.version,
                               capability: capability, scope: package.manifest.scope(for: capability))
        }
    }
}

/// What Smart Jump does with some text, read from what its script shows and
/// what it asks the Host to open.
enum SmartJumpTarget: Equatable {
    enum LinkKind: Equatable { case web, doi, video, download }

    /// Nothing to act on yet: the view waits for text.
    case input
    case link(String, LinkKind)
    case localPath(String)
    case search(String, engine: String)
    /// The result as the view shows it.
    case calculation(String)
    /// Text Smart Jump cannot act on, with what the view says of it.
    case refused(String)
}

/// Runs Smart Jump's script in the real helper through the Plugin test kit,
/// with recorded answers in place of the Host.
final class SmartJumpDriver {
    let helper: PluginTestHelper
    let plugin: PluginUnderTest

    init() throws {
        helper = try PluginTestHelper()
        plugin = try PluginUnderTest(named: "SmartJump.spinnetplugin")
    }

    func shutdown() { helper.shutdown() }

    static let command = "smart_jump.open_selection"

    /// The Action's input: Plugin Settings as the Host resolves them, with
    /// `engines` as the `search_engines` rows when given.
    func settings(engines: JSONValue? = nil) -> JSONValue {
        var values = plugin.manifest.resolvedSettings(stored: [:])
        if let engines { values["search_engines"] = engines }
        return .object(values)
    }

    /// Every service the script may ask for, answered as a granted Host
    /// would, with `overrides` in their place.
    static func services(selection: JSONValue = .string(""),
                         _ overrides: [PluginHostService: RecordedHostServices.Answer] = [:]) -> RecordedHostServices {
        var answers: [PluginHostService: RecordedHostServices.Answer] = [
            .readSelectedText: .value(selection), .openURL: .value(.null),
            .openLocalPath: .value(.null), .writeClipboard: .value(.null)
        ]
        answers.merge(overrides) { $1 }
        return RecordedHostServices(answers)
    }

    func run(_ event: PluginViewEvent? = nil, state: JSONValue = .null, settings: JSONValue? = nil,
             answering services: RecordedHostServices = SmartJumpDriver.services()) -> PluginTestRun {
        helper.run(PluginTestInvocation(Self.command, input: settings ?? self.settings(), event: event, state: state),
                   of: plugin, answering: services)
    }

    /// The view an answer shows, read as the Host reads it before drawing it.
    func view(of run: PluginTestRun) throws -> Shown {
        let answer = try run.answer()
        let view = try XCTUnwrap(answer.view, "The script showed no view")
        return Shown(answer: answer,
                     view: try PluginViewDescription(parsing: view, settingsFields: plugin.manifest.settingsFields))
    }

    struct Shown {
        let answer: PluginScriptAnswer
        let view: PluginViewDescription

        var field: PluginViewField? { view.form?.fields.first { $0.key == "query" } }
        /// What the text field holds.
        var query: JSONValue? { field?.value }
        /// The field's status line: what the text would do, and to what.
        var status: String? { field?.status }
    }

    static let waiting = "Type a link, DOI, video ID, path, calculation or search"

    static func typed(_ text: String) -> PluginViewEvent {
        .fieldChanged(field: "query", values: .object(["query": .string(text)]))
    }

    static func submitted(_ text: String) -> PluginViewEvent {
        .submitted(values: .object(["query": .string(text)]))
    }

    /// What typing `text` into the view recognizes, which asks the Host for
    /// nothing, then what submitting it opens.
    func target(of text: String, engines: JSONValue? = nil,
                file: StaticString = #filePath, line: UInt = #line) throws -> SmartJumpTarget {
        let settings = self.settings(engines: engines)
        let preview = run(Self.typed(text), state: .object(["query": .string("")]), settings: settings)
        XCTAssertEqual(preview.requests, [], "Recognizing \(text.debugDescription) has no effect", file: file, line: line)
        let shown = try view(of: preview)
        XCTAssertEqual(shown.query, .string(text), file: file, line: line)
        XCTAssertEqual(shown.answer.state, .object(["query": .string(text)]), file: file, line: line)
        let status = try XCTUnwrap(shown.status, file: file, line: line)
        func detail(_ prefix: String) -> String? {
            status.hasPrefix(prefix) ? String(status.dropFirst(prefix.count)) : nil
        }
        if status == Self.waiting { return .input }
        if let reason = detail("Check this input: ") { return .refused(reason) }
        if let result = detail("Result: ") {
            XCTAssertEqual(shown.view.actions.map(\.title), ["Copy Result"], file: file, line: line)
            return .calculation(result)
        }

        let submitted = run(Self.submitted(text), state: shown.answer.state, settings: settings)
        XCTAssertEqual(try submitted.answer().close, true, "Jumping closes the view", file: file, line: line)
        let request = try XCTUnwrap(submitted.requests.first, file: file, line: line)
        XCTAssertEqual(submitted.requests.count, 1, file: file, line: line)
        guard case .string(let opened) = request.input else {
            XCTFail("\(request.service.rawValue) was asked for \(request.input)", file: file, line: line)
            return .refused("")
        }
        if request.service == .openLocalPath {
            XCTAssertNotNil(detail("Open local file: "), status, file: file, line: line)
            return .localPath(opened)
        }
        XCTAssertEqual(request.service, .openURL, file: file, line: line)
        if let engine = detail("Search with ")?.components(separatedBy: " (").first {
            return .search(opened, engine: engine)
        }
        let kinds: [(String, SmartJumpTarget)] = [
            ("Open web address: ", .link(opened, .web)), ("Open DOI: ", .link(opened, .doi)),
            ("Open Bilibili video: ", .link(opened, .video)),
            ("Open download link in browser: ", .link(opened, .download))
        ]
        if let kind = kinds.first(where: { detail($0.0) != nil }) { return kind.1 }
        XCTFail("Unknown status \(status)", file: file, line: line)
        return .refused(status)
    }

    /// A Google search for `text`, encoded as RFC 3986 unreserved characters.
    static func google(_ text: String) -> SmartJumpTarget {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return .search("https://www.google.com/search?q=" + text.addingPercentEncoding(withAllowedCharacters: unreserved)!,
                       engine: "Google")
    }

    static func engine(_ name: String, _ url: String) -> JSONValue {
        .object(["name": .string(name), "url": .string(url)])
    }
}
