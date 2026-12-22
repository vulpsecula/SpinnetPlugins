import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

private enum BobPluginFixture {
    static let bundleID = "com.hezongyidev.Bob"
    static let operationFamilies = ["translate", "ocr"]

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
            [.init(bundleID: BobPluginFixture.bundleID, operationFamilies: BobPluginFixture.operationFamilies)]
        )
        XCTAssertEqual(ReviewedAppInterface.interface(for: BobPluginFixture.bundleID)?.name, "Bob")
        XCTAssertTrue(package.manifest.commands.allSatisfy { !$0.id.rawValue.hasPrefix("translator.") })
    }

    func testHostExplainsAnUnsupportedExternalAppOperationWithoutRemovingItsAction() throws {
        let command = CommandDeclaration(
            id: CommandID("other-app.translate"), title: "Translate with another app",
            execution: .javascript, scriptPath: "translate.js"
        )
        let scope = PluginCapabilityScope(
            capability: .controlExternalApp,
            commandIDs: [command.id],
            externalApps: [.init(bundleID: "com.example.translator", operationFamilies: ["translate"])]
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.external-translation"), name: "External Translation",
            version: "1.0.0", capabilities: [.controlExternalApp], capabilityScopes: [scope],
            commands: [command]
        )
        let grants = PluginCapabilityGrantStore()
        grants.setDecision(.granted, for: manifest.id, pluginVersion: manifest.version,
                           capability: .controlExternalApp, scope: scope)
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/external-translation.spinnetplugin"),
                                            manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("external-translation"), pluginID: manifest.id,
                                             command: command, input: .null)

        XCTAssertEqual(registry.availability(for: action), .unavailable(.externalAppOperationUnsupported))
        XCTAssertEqual(action.input, .null)
        XCTAssertEqual(action.commandID, command.id)
    }
}

final class BobScriptTests: XCTestCase {
    func testEachCommandAsksForItsOwnOperationAndBobGetsItsDocumentedJSON() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)

        var sent: [AppleEventRequest] = []
        var selectedTextReads = 0
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { _ in selectedTextReads += 1; return "Selected text" }, clipboardWriter: { _ in }),
            externalApps: .init(appleEventSender: { sent.append($0) })
        )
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
            XCTAssertEqual(request.bundleID, BobPluginFixture.bundleID)
            XCTAssertEqual(request.handler, "request")
            let argument = try JSONDecoder().decode(JSONValue.self, from: Data(request.argument.utf8))
            var body: [String: JSONValue] = ["action": .string(operation.1)]
            if operation.1 == "translateText" {
                body["text"] = .string(operation.0 == "bob.selection_translate" ? "Selected text" : text)
            }
            if operation.0 == "bob.silent_snip_ocr" { body["isSilent"] = .bool(true) }
            XCTAssertEqual(argument, .object([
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
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { allowingCopyFallback in
                copyFallbackAllowed.append(allowingCopyFallback)
                return try selection()
            }, clipboardWriter: { _ in }),
            externalApps: .init(appleEventSender: { request in
                let argument = try JSONDecoder().decode(JSONValue.self, from: Data(request.argument.utf8))
                guard case .object(let fields) = argument, case .object(let body)? = fields["body"],
                      case .string(let action)? = body["action"] else { return XCTFail("Unexpected Bob request") }
                actions.append(action)
            })
        )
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

    /// Selected text over the budget is refused before Bob is contacted, as
    /// the configured text of Translate Configured Text is.
    func testTextOverTheBudgetFailsTheActionWithoutContactingBob() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)
        var sent: [AppleEventRequest] = []
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { _ in String(repeating: "a", count: ExternalAppBudgets.maximumRequestTextBytes + 1) }, clipboardWriter: { _ in }),
            externalApps: .init(appleEventSender: { sent.append($0) })
        )
        let plugin = try PluginUnderTest(named: "Bob.spinnetplugin")
        let helper = try PluginTestHelper()
        defer { helper.shutdown() }

        let run = helper.run(PluginTestInvocation("bob.selection_translate"), of: plugin, answering: broker)

        XCTAssertThrowsError(try run.result.get()) { error in
            XCTAssertEqual(error as? PluginRuntimeError,
                           .hostServiceFailed("Host Service input is invalid: Bob translateText needs nonempty text up to 128 KiB"))
        }
        XCTAssertTrue(sent.isEmpty)
    }

    func testBobFailuresRemainDistinctThroughThePluginHelper() throws {
        let package = try BobPluginFixture.load()
        let grants = PluginCapabilityGrantStore()
        BobPluginFixture.grant([.controlExternalApp, .readSelectedText], to: package, in: grants)
        var nextError: PluginHostServiceError = .automationPermissionDenied("Bob")
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { _ in "" }, clipboardWriter: { _ in }),
            externalApps: .init(appleEventSender: { _ in throw nextError })
        )
        let supervisor = try PluginTestHelper()
        defer { supervisor.shutdown() }
        let command = try XCTUnwrap(package.manifest.commands.first { $0.id.rawValue == "bob.selection_translate" })
        let action = try ActionConfiguration(id: ActionID("bob-errors"), pluginID: package.manifest.id,
                                             command: command, input: .null)
        let failures: [(PluginHostServiceError, ActionFailureCategory, String)] = [
            (.automationPermissionDenied("Bob"), .automationPermissionDenied,
             "Allow Spinnet to control Bob in System Settings > Privacy & Security > Automation, then try again"),
            (.externalAppMissing("Install Bob to use Bob Commands"),
             .externalAppMissing, "Install Bob to use Bob Commands"),
            (.externalAppOperationUnsupported(
                "This Bob version does not support the requested operation; update Bob and try again"
            ), .externalAppOperationUnsupported,
             "This Bob version does not support the requested operation; update Bob and try again")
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
