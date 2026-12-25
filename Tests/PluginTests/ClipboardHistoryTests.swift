import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// Clipboard History's browser is the one Host Surface: the Host owns the
/// window and the Plugin only asks for it, which needs no access.
final class ClipboardHistoryTests: XCTestCase {
    private var helper: PluginTestHelper!

    override func setUpWithError() throws {
        helper = try PluginTestHelper()
    }

    override func tearDown() {
        helper?.shutdown()
        helper = nil
    }

    func testBrowsingPresentsTheHostSurfaceWithoutAnyAccess() throws {
        let plugin = try PluginUnderTest(named: "ClipboardHistory.spinnetplugin")
        XCTAssertEqual(plugin.manifest.capabilities, [])
        var presented: [(plugin: PluginID, action: ActionID)] = []
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: PluginCapabilityGrantStore(),
            systemPermissionCheck: { _ in false },
            clipboard: .init(selectedTextProvider: { "" }, clipboardWriter: { _ in }, clipboardHistoryProvider: { _, _ in
                XCTFail("Presenting reads nothing on the Plugin's behalf")
                throw PluginHostServiceError.unavailable("not read")
            }, clipboardHistoryPresenter: { package, action in presented.append((package.manifest.id, action.id)) })
        )

        let browsed = helper.run(PluginTestInvocation("history.browse"), of: plugin, answering: broker)

        XCTAssertEqual(try browsed.result.get(), .null, "the Plugin learns nothing from the window")
        XCTAssertEqual(browsed.requests, [PluginTestRequest(service: .presentClipboardHistory, input: .null, operation: "clipboardHistory.show")])
        XCTAssertEqual(presented.map(\.plugin), [plugin.manifest.id])
        XCTAssertEqual(presented.map(\.action), [ActionID("history.browse")])
    }
}
