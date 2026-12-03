import AppIntents
import NetworkExtension
import WidgetKit

@available(iOS 18.0, *)
struct SetVPNStateIntent: SetValueIntent {
    static var title: LocalizedStringResource = "Netzvogel ein- oder ausschalten"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Verbinden")
    var value: Bool

    func perform() async throws -> some IntentResult {
        NetzvogelSharedLog.log("\(Self.self).perform gestartet, App Group erreichbar: \(NetzvogelSharedLog.fileURL != nil)")
        let defaults = VPNIntentHelpers.defaults
        let loginRequired = defaults?.bool(forKey: WidgetConstants.keyLoginRequired) ?? false

        guard !loginRequired else {
            await reload()
            return .result()
        }

        guard let manager = await loadManager() else {
            NetzvogelSharedLog.log("\(Self.self): kein VPN-Profil gefunden")
            await reload()
            return .result()
        }

        if value {
            try await VPNIntentHelpers.startTunnel(manager: manager)
        } else {
            manager.connection.stopVPNTunnel()
        }

        await VPNIntentHelpers.waitForStableState(manager: manager)
        await reload()
        return .result()
    }

    private func loadManager() async -> NETunnelProviderManager? {
        await withCheckedContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                continuation.resume(returning: managers?.first)
            }
        }
    }

    private func reload() async {
        await ControlCenter.shared.reloadControls(ofKind: WidgetConstants.controlKind)
    }
}
