import AppIntents
import NetworkExtension
import WidgetKit

@available(iOS 18.0, *)
struct VPNControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Netzvogel umschalten"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        NetzvogelSharedLog.log("\(Self.self).perform gestartet, App Group erreichbar: \(NetzvogelSharedLog.fileURL != nil)")
        let defaults = VPNIntentHelpers.defaults
        let loginRequired = defaults?.bool(forKey: WidgetConstants.keyLoginRequired) ?? false

        guard !loginRequired else {
            await reload()
            return .result()
        }

        guard let first = await loadManager() else {
            NetzvogelSharedLog.log("\(Self.self): kein VPN-Profil gefunden")
            await reload()
            return .result()
        }

        let status = first.connection.status

        switch status {
        case .disconnected, .invalid:
            try await VPNIntentHelpers.startTunnel(manager: first)
        case .connected, .connecting:
            first.connection.stopVPNTunnel()
        default:
            break
        }

        await VPNIntentHelpers.waitForStableState(manager: first)
        await reload()
        return .result()
    }

    private func loadManager() async -> NETunnelProviderManager? {
        await withCheckedContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                guard error == nil else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: managers?.first)
            }
        }
    }

    private func reload() async {
        await ControlCenter.shared.reloadControls(ofKind: WidgetConstants.controlKind)
    }
}
