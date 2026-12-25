import XCTest
import SpinnetCore
import SpinnetPluginTestKit

final class SystemMonitorDistributionTests: XCTestCase {
    func testMetricsRequireTheReadSystemStatusGrant() throws {
        let plugin = try PluginUnderTest(named: "SystemMonitor.spinnetplugin")
        XCTAssertEqual(plugin.manifest.id.rawValue, "com.spinnet.system-monitor")
        XCTAssertEqual(plugin.manifest.hostCompatibility.rawValue, "^1.0.0")

        XCTAssertEqual(plugin.manifest.capabilities, [.readSystemStatus])
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(plugin.package)
        let action = try plugin.action(for: PluginTestInvocation("monitor.show"))
        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
        grants.agree(to: plugin.manifest)
        XCTAssertEqual(registry.availability(for: action), .available)
        grants.removeConsent(for: plugin.manifest.id)
        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
    }
}
