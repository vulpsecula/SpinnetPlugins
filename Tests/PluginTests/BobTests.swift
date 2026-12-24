import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

private enum BobPluginFixture {
    static let bundleID = "com.hezongyidev.Bob"

    static func load() throws -> PluginPackage {
        try PluginUnderTest(named: "Bob.spinnetplugin").package
    }

    static func grant(
        _ capabilities: [PluginCapability],
        to package: PluginPackage,
        in grants: PluginCapabilityGrantStore
    ) {
        for capability in capabilities {
            grants.setDecision(
                .granted,
                for: package.manifest.id,
                pluginVersion: package.manifest.version,
                capability: capability,
                scope: package.manifest.scope(for: capability)
            )
        }
    }
}

final class BobTests: XCTestCase {
    func testBobIsAStandalonePluginScopedToBobTranslationAndItsSelectionRead() throws {
        let package = try BobPluginFixture.load()
        let selection = CommandID("bob.selection_translate")

        XCTAssertEqual(package.manifest.id.rawValue, "com.spinnet.bob")
        XCTAssertEqual(package.manifest.name, "Bob")
        XCTAssertEqual(package.manifest.capabilities, [.controlExternalApp, .readSelectedText, .readCurrentClipboard])
        XCTAssertEqual(package.manifest.optionalCapabilities, [.readCurrentClipboard])
        XCTAssertTrue(PluginCapability.controlExternalApp.isSupportedByHostServices)
        XCTAssertEqual(package.manifest.capabilityScopes.map(\.capability),
                       [.controlExternalApp, .readSelectedText, .readCurrentClipboard])
        for command in package.manifest.commands {
            let readsSelection = command.id == selection
            XCTAssertEqual(package.manifest.declares(.readSelectedText, for: command.id), readsSelection)
            XCTAssertEqual(package.manifest.declares(.readCurrentClipboard, for: command.id), readsSelection)
        }
        XCTAssertEqual(
            package.manifest.scope(for: .controlExternalApp)?.externalApps,
            [.init(bundleID: BobPluginFixture.bundleID, name: "Bob", scripting: true)]
        )
        XCTAssertTrue(package.manifest.commands.allSatisfy { command in
            package.manifest.scripts(for: command.id).map(\.launchesApp) == [true]
        }, "Every Command opens Bob when it is not running")
        XCTAssertTrue(package.manifest.commands.allSatisfy { !$0.id.rawValue.hasPrefix("translator.") })
    }
}

final class BobScriptTests: XCTestCase {
    /// Answers Bob's documented command as `reply` does, given its request.
    private func broker(_ grants: PluginCapabilityGrantStore, for package: PluginPackage,
                        selection: @escaping (Bool) throws -> String,
                        reply: @escaping (JSONValue) throws -> JSONValue) throws -> CapabilityCheckedHostServiceBroker {
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true })
        try registry.register(package)
        registries.append(registry)
        return CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: selection, clipboardWriter: { _ in }),
            externalApps: .init(appScripts: .init(run: { call, source, _ in
                XCTAssertEqual(call.script.bundleID, "com.hezongyidev.bob")
                XCTAssertEqual(call.handler, "sendRequest")
                XCTAssertTrue(source.contains("on sendRequest(payload)"))
                guard case .string(let payload)? = call.arguments.first, call.arguments.count == 1 else {
                    throw PluginHostServiceError.invalidInput("Bob takes one JSON text")
                }
                return try reply(JSONDecoder().decode(JSONValue.self, from: Data(payload.utf8)))
            })),
            pluginRegistry: registry
        )
    }

    /// The broker refers to its registry weakly, as the Host owns it.
    private var registries: [PluginRegistry] = []

    func testEachCommandAsksForItsOwnOperationAndBobGetsItsDocumentedJSON() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)

        var sent: [JSONValue] = []
        var selectedTextReads = 0
        let broker = try broker(grants, for: package, selection: { _ in selectedTextReads += 1; return "Selected text" },
                                reply: { sent.append($0); return .string("{}") })
        let supervisor = try PluginTestHelper()
        defer { supervisor.shutdown() }

        let text = "Text with \"quotes\", a backslash \\, and a newline.\nNext line."
        let operations: [(String, String, JSONValue)] = [
            ("bob.selection_translate", "translateText", .null),
            ("bob.snip_translate", "snipTranslate", .null),
            ("bob.input_translate", "inputTranslate", .null),
            ("bob.pasteboard_translate", "pasteboardTranslate", .null),
            ("bob.translate_text", "translateText", .string(text)),
            ("bob.silent_selection_translate", "silentSelectionTranslate", .null),
            ("bob.silent_input_box_translate", "silentInputBoxTranslate", .null),
            ("bob.show_translate_window", "showWindow", .null),
            ("bob.snip_ocr", "snipOCR", .null),
            ("bob.silent_snip_ocr", "snipOCR", .null),
            ("bob.file_ocr", "fileOCR", .null),
            ("bob.pasteboard_ocr", "pasteboardOCR", .null),
            ("bob.show_ocr_window", "showWindow", .null)
        ]

        for (commandID, _, input) in operations {
            let command = try XCTUnwrap(package.manifest.commands.first { $0.id.rawValue == commandID })
            let action = try ActionConfiguration(
                id: ActionID(commandID), pluginID: package.manifest.id, command: command, input: input
            )
            XCTAssertEqual(try supervisor.execute(action, in: package, using: broker), .null)
        }

        XCTAssertEqual(Set(operations.map(\.0)), Set(package.manifest.commands.map(\.id.rawValue)))
        XCTAssertEqual(sent.count, operations.count)
        XCTAssertEqual(selectedTextReads, 1, "Only the selection Command reads the selection")
        for (request, operation) in zip(sent, operations) {
            var body: [String: JSONValue] = ["action": .string(operation.1)]
            if operation.1 == "translateText" {
                body["text"] = .string(operation.0 == "bob.selection_translate" ? "Selected text" : text)
            }
            if operation.0 == "bob.silent_snip_ocr" { body["isSilent"] = .bool(true) }
            XCTAssertEqual(request, .object([
                "path": .string(operation.0.hasSuffix("_ocr") || operation.0 == "bob.show_ocr_window" ? "ocr" : "translate"),
                "body": .object(body)
            ]))
        }
    }

    func testBobSelectionIsReadBySpinnetWithBobInputAndBobsOwnReadAsFallbacks() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)

        var selection: () throws -> String = { "" }
        var copyFallbackAllowed: [Bool] = []
        var actions: [String] = []
        let broker = try broker(grants, for: package, selection: { allowingCopyFallback in
            copyFallbackAllowed.append(allowingCopyFallback)
            return try selection()
        }, reply: { request in
            guard case .string(let action)? = request.value(atPointer: "/body/action") else {
                throw PluginHostServiceError.invalidInput("Unexpected Bob request")
            }
            actions.append(action)
            return .string("{}")
        })
        let supervisor = try PluginTestHelper()
        defer { supervisor.shutdown() }
        let command = try XCTUnwrap(package.manifest.commands.first { $0.id.rawValue == "bob.selection_translate" })
        let action = try ActionConfiguration(id: ActionID("bob-selection"), pluginID: package.manifest.id,
                                             command: command, input: .null)

        // Nothing selected: Bob's input window, as Smart Jump opens its view.
        selection = { "  \n" }
        XCTAssertEqual(try supervisor.execute(action, in: package, using: broker), .null)
        // An unreadable selection is left to Bob's own reading.
        selection = { throw PluginHostServiceError.failed("No readable selection") }
        XCTAssertEqual(try supervisor.execute(action, in: package, using: broker), .null)
        XCTAssertEqual(actions, ["inputTranslate", "selectionTranslate"])
        XCTAssertEqual(copyFallbackAllowed, [false, false])

        BobPluginFixture.grant([.readCurrentClipboard], to: package, in: grants)
        selection = { "Copied from Telegram" }
        XCTAssertEqual(try supervisor.execute(action, in: package, using: broker), .null)
        XCTAssertEqual(actions.last, "translateText")
        XCTAssertEqual(copyFallbackAllowed.last, true, "The clipboard grant lets the read fall back to a copy")
    }

    /// Bob takes at most 128 KiB of text; longer text is not sent at all.
    func testTextOverTheBudgetSaysSoWithoutContactingBob() throws {
        let plugin = try PluginUnderTest(named: "Bob.spinnetplugin")
        let helper = try PluginTestHelper()
        defer { helper.shutdown() }
        for (text, toast) in [(String(repeating: "é", count: 64 * 1024), nil),
                              (String(repeating: "é", count: 64 * 1024) + "a", "Bob can translate up to 128 KiB of text at once.")] {
            let run = helper.run(PluginTestInvocation("bob.selection_translate"), of: plugin, answering: RecordedHostServices(
                operations: ["selection.readText": .value(.string(text)), "apps.runScript": .value(.string("{}"))]))
            XCTAssertEqual(try run.answer().toast, toast)
            XCTAssertEqual(run.requests.contains { $0.operation == "apps.runScript" }, toast == nil)
        }
    }

    func testBobsOwnRefusalsTellTheUserWhatToDo() throws {
        let plugin = try PluginUnderTest(named: "Bob.spinnetplugin")
        let helper = try PluginTestHelper()
        defer { helper.shutdown() }
        let outdated = "This Bob version does not support the requested operation; update Bob and try again"
        let cases: [(RecordedHostServices.Answer, String?)] = [
            (.value(.string("{}")), nil), (.value(.null), nil), (.value(.string("not JSON")), nil),
            (.failure(.appScriptFailed(number: -1708, message: "doesn't understand")), outdated),
            (.value(.string(#"{"error":{"code":"invalidParameter","message":"action"}}"#)), outdated),
            (.value(.string(#"{"error":{"code":"other","message":"Busy"}}"#)), "Bob rejected the request: Busy"),
            (.value(.string(#"{"error":{}}"#)), "Bob did not accept the request")
        ]
        for (answer, toast) in cases {
            let run = helper.run(PluginTestInvocation("bob.input_translate"), of: plugin,
                                 answering: RecordedHostServices(operations: ["apps.runScript": answer]))
            XCTAssertEqual(try run.answer().toast, toast)
        }
    }

    func testBobFailuresRemainDistinctThroughThePluginHelper() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)
        var nextError: PluginHostServiceError = .automationPermissionDenied("Bob")
        let broker = try broker(grants, for: package, selection: { _ in "" }, reply: { _ in throw nextError })
        let supervisor = try PluginTestHelper()
        defer { supervisor.shutdown() }
        let command = try XCTUnwrap(package.manifest.commands.first { $0.id.rawValue == "bob.selection_translate" })
        let action = try ActionConfiguration(id: ActionID("bob-errors"), pluginID: package.manifest.id,
                                             command: command, input: .null)
        let failures: [(PluginHostServiceError, ActionFailureCategory, String)] = [
            (.automationPermissionDenied("Bob"), .automationPermissionDenied,
             "Allow Spinnet to control Bob in System Settings > Privacy & Security > Automation, then try again"),
            (.externalAppMissing("Install Bob to use Bob Commands"),
             .externalAppMissing, "Install Bob to use Bob Commands")
        ]

        for (hostError, category, message) in failures {
            nextError = hostError
            XCTAssertThrowsError(try supervisor.execute(action, in: package, using: broker)) { error in
                guard let runtimeError = error as? PluginRuntimeError else {
                    return XCTFail("Unexpected failure: \(error)")
                }
                XCTAssertEqual(runtimeError.failureCategory, category)
                XCTAssertEqual(runtimeError.description, message)
            }
        }
    }

    func testMissingBobDisablesButKeepsTheConfiguredBobAction() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in false })
        try registry.register(package)
        let command = try XCTUnwrap(package.manifest.commands.first { $0.id.rawValue == "bob.selection_translate" })
        let action = try ActionConfiguration(id: ActionID("bob-selection"), pluginID: package.manifest.id,
                                             command: command, input: .null)
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [try MenuItemConfiguration(primaryActionID: action.id)])
        )
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)

        XCTAssertEqual(editor.availability(for: action.id), .unavailable(.externalAppMissing("Bob")))
        XCTAssertEqual(ActionUnavailableReason.externalAppMissing("Bob").description, "Install Bob to use Bob Commands")
        XCTAssertEqual(configuration.actions, [action])
        XCTAssertEqual(action.commandID, CommandID("bob.selection_translate"))
    }
}
