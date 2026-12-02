import Foundation

enum WidgetConstants {
    /// Muss dieselbe Gruppe ergeben wie `AppGroupResolver` in NetbirdKit.
    static let appGroupSuite: String = WidgetAppGroup.resolve()
    static let deepLinkConnect = URL(string: "netzvogel://connect")
    static let deepLinkDisconnect = URL(string: "netzvogel://disconnect")
    static let deepLinkLogin = URL(string: "netzvogel://login")

    // UserDefaults keys (must match GlobalConstants in NetbirdKit)
    static let keyVPNStatus = "netbird.widget.vpnStatus"
    static let keyIP = "netbird.widget.ip"
    static let keyFQDN = "netbird.widget.fqdn"
    static let keyLoginRequired = "netbird.loginRequired"
    // Active profile paths written by the main app so the widget intent can pass
    // them to startVPNTunnel(options:) without the main app being in-process.
    static let keyActiveConfigPath = "netbird.widget.activeConfigPath"
    static let keyActiveStatePath  = "netbird.widget.activeStatePath"

    static let pollInterval: TimeInterval = 0.3
    static let pollTimeout: TimeInterval = 5.0
    static let timelineRefreshMinutes = 5
    // Short refresh used when NE was mid-transition at load time so the widget
    // recovers to the correct stable state as soon as NE settles.
    static let transitionPollInterval: TimeInterval = 5.0

}

/// Kompakte Kopie von `AppGroupResolver` (NetbirdKit) für das Widget.
enum WidgetAppGroup {
    static func resolve() -> String {
        let preferred = "group.afd1a4a8071f3880.1"
        var groups = [preferred]
        let own = Bundle.main.bundleURL
        let app = own.pathExtension == "appex" ? own.deletingLastPathComponent().deletingLastPathComponent() : own
        var urls = [app.appendingPathComponent("embedded.mobileprovision")]
        if let items = try? FileManager.default.contentsOfDirectory(at: app.appendingPathComponent("PlugIns"), includingPropertiesForKeys: nil) {
            for appex in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where appex.pathExtension == "appex" {
                urls.append(appex.appendingPathComponent("embedded.mobileprovision"))
            }
        }
        urls.append(own.appendingPathComponent("embedded.mobileprovision"))
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let start = data.range(of: Data("<?xml".utf8)),
                  let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
                  let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
                  let ents = plist["Entitlements"] as? [String: Any] else { continue }
            for g in (ents["com.apple.security.application-groups"] as? [String]) ?? [] where !g.contains("*") && !groups.contains(g) {
                groups.append(g)
            }
        }
        groups.append("group.io.netbird.app")
        return groups.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil } ?? preferred
    }
}
