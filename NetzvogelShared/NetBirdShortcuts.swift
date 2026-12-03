import AppIntents

@available(iOS 16.0, *)
struct NetBirdShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConnectVPNIntent(),
            phrases: [
                "\(.applicationName) verbinden",
                "\(.applicationName) einschalten",
                "Connect \(.applicationName) VPN",
                "Turn on \(.applicationName) VPN",
                "Enable \(.applicationName) VPN"
            ],
            shortTitle: "Verbinden",
            systemImageName: "lock.shield"
        )

        AppShortcut(
            intent: DisconnectVPNIntent(),
            phrases: [
                "\(.applicationName) trennen",
                "\(.applicationName) ausschalten",
                "Disconnect \(.applicationName) VPN",
                "Turn off \(.applicationName) VPN",
                "Disable \(.applicationName) VPN"
            ],
            shortTitle: "Trennen",
            systemImageName: "lock.slash"
        )

        AppShortcut(
            intent: VPNStatusIntent(),
            phrases: [
                "\(.applicationName) Status",
                "\(.applicationName) VPN status",
                "Is \(.applicationName) VPN connected",
                "Check \(.applicationName) VPN"
            ],
            shortTitle: "Status",
            systemImageName: "network"
        )
    }
}
