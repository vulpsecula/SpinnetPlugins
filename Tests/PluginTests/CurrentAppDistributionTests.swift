import XCTest
import SpinnetCore
import SpinnetPluginTestKit

final class CurrentAppDistributionTests: XCTestCase {
    func testCloseWaitsForTheUsersAgreement() throws {
        let plugin = try PluginUnderTest(named: "CurrentApp.spinnetplugin")
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(plugin.package)
        let action = try plugin.action(for: PluginTestInvocation("current.close"))
        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
        grants.agree(to: plugin.manifest)
        XCTAssertEqual(registry.availability(for: action), .available)
        grants.removeConsent(for: plugin.manifest.id)
        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
    }
}
