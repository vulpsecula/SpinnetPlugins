import XCTest
import SpinnetCore
import SpinnetPluginTestKit

final class SpotifyDistributionTests: XCTestCase {
    func testBundledSpotifyKeepsAcceptedIdentityOnStableContract() throws {
        let plugin = try PluginUnderTest(named: "Spotify.spinnetplugin")
        XCTAssertEqual(plugin.manifest.id.rawValue, "com.spinnet.external.spotify")
        XCTAssertEqual(plugin.manifest.version, "1.6.0")
        XCTAssertEqual(plugin.manifest.hostCompatibility.rawValue, "^1.0.0")

        XCTAssertEqual(plugin.manifest.commands.count, 14)
    }

    func testPlaybackNeedsTheScopedControlGrant() throws {
        let plugin = try PluginUnderTest(named: "Spotify.spinnetplugin")
        let action = try plugin.action(for: PluginTestInvocation("spotify.toggle"))
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true },
            externalAppConnectionStatus: { _ in .ready })
        try registry.register(plugin.package)
        var dispatches = 0
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { "" }, clipboardWriter: { _ in }),
            externalApps: .init(appScripts: .init(run: { _, _, _ in dispatches += 1; return .null })),
            pluginRegistry: registry
        )
        let supervisor = try PluginTestHelper()
        defer { supervisor.shutdown() }
        XCTAssertThrowsError(try supervisor.execute(action, in: plugin.package, using: broker))
        XCTAssertEqual(dispatches, 0)
        grants.agree(to: plugin.manifest)
        XCTAssertEqual(try supervisor.execute(action, in: plugin.package, using: broker),
                       .object(["toast": .string("Play / Pause sent to Spotify.")]))
        XCTAssertEqual(dispatches, 1)
        grants.removeConsent(for: plugin.manifest.id)
        XCTAssertThrowsError(try supervisor.execute(action, in: plugin.package, using: broker))
        XCTAssertEqual(dispatches, 1)
    }
}
