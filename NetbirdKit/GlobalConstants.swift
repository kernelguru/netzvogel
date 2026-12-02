//
//  GlobalConstants.swift
//  NetBird
//
//  Created by Diego Romar on 03/12/25.
//

import Foundation

struct GlobalConstants {
    /// App Group für App, Tunnel und Widget. Wird zur Laufzeit aus dem tatsächlichen
    /// Signier-Profil ermittelt (siehe `AppGroupResolver`), weil Signier-Dienste wie
    /// Feather App Groups umbenennen können.
    static let userPreferencesSuiteName: String = AppGroupResolver.resolvedGroup

    static let keyForceRelayConnection = "isConnectionForceRelayed"
    static let keyLoginRequired = "netbird.loginRequired"
    static let keyNetworkUnavailable = "netbird.networkUnavailable"
    static let keyConnectOnDemand = "netbird.connectOnDemand"
    static let keyOnDemandWiFiPolicy = "netbird.onDemand.wifiPolicy"
    static let keyOnDemandCellularPolicy = "netbird.onDemand.cellularPolicy"
    static let keyOnDemandWiFiNetworks = "netbird.onDemand.wifiNetworks"
    /// Netzvogel: VPN bei Bedarf nur für bestimmte Domains (statt WLAN/Mobilfunk-Regeln).
    static let keyOnDemandDomainMode = "netzvogel.onDemand.domainMode"
    /// Netzvogel: Domains, deren Aufruf den Tunnel startet (z. B. "home.lan", "jellyfin.klemenz.me").
    static let keyOnDemandDomains = "netzvogel.onDemand.domains"
    static let keyKnownSSIDs = "netbird.knownSSIDs"

    // Widget shared state keys
    static let keyWidgetVPNStatus = "netbird.widget.vpnStatus"
    static let keyWidgetIP = "netbird.widget.ip"
    static let keyWidgetFQDN = "netbird.widget.fqdn"
    // Active profile paths stored by the main app so the widget intent can
    // start the tunnel without the main app running (mirrors WidgetConstants).
    static let keyWidgetActiveConfigPath = "netbird.widget.activeConfigPath"
    static let keyWidgetActiveStatePath  = "netbird.widget.activeStatePath"

    /// startVPNTunnel(options:) key. Set by the main app when it has just verified the
    /// login state itself (its own isLoginRequired() check, or a login it just completed),
    /// letting the extension skip its duplicate check — each such check is a full Login RPC
    /// against the management server. Absent for starts the main app did not initiate
    /// (On Demand, widget intent), where the extension must still verify.
    static let optionLoginVerified = "loginVerified"

    static let configFileName = "netbird.cfg"
    static let stateFileName = "state.json"
    static let serverURLFileName = "netbird_server_url"

    /// Set by the extension when an MDM policy change triggered an engine
    /// restart; the main app clears it and tells the user the configuration
    /// was updated by their IT policy.
    static let keyMDMPolicyApplied = "netbird.mdm.policyApplied"

    /// App Group copy of the managed configuration, written by the app.
    ///
    /// iOS delivers `com.apple.configuration.managed` to the managed app's own
    /// preferences domain only. The network extension runs as a separate bundle
    /// with a separate domain and never receives it, so the app mirrors the
    /// dictionary here and the extension reads it back.
    static let keyMDMManagedConfigMirror = "netbird.mdm.managedConfigMirror"

    /// Darwin notification posted by the app whenever that mirror changes.
    /// UserDefaults.didChangeNotification is process-local and cannot tell a
    /// running extension anything; this crosses the process boundary.
    static let darwinNotificationMDMPolicyChanged = "io.netbird.mdm.policyChanged"

    /// Darwin notification posted by the network extension whenever the core's
    /// network map moves: a sync was applied, a route gained or lost its routing
    /// peer, a peer's connection state flipped. The routes only exist in the
    /// extension process, and the app's read on `.connected` lands before the
    /// first network map has arrived, so without this the app would never learn
    /// that there is something to re-read. Carries no payload; the app answers
    /// it with a GetRoutes round-trip.
    static let darwinNotificationNetworkMapChanged = "io.netbird.networkMapChanged"

    // Local notification identifiers
    static let notificationLoginRequired = "netbird.login.required"
    static let notificationMDMPolicyApplied = "netbird.mdm.policyApplied"
}


// MARK: - Netzvogel: App Group aus dem Signier-Profil ermitteln

/// Ermittelt die App Group, auf die dieser Prozess wirklich zugreifen kann.
///
/// Reihenfolge der Kandidaten (für App und Tunnel identisch, damit beide dieselbe Gruppe wählen):
/// 1. die bevorzugte Gruppe (`preferredGroup`)
/// 2. die Gruppen aus dem Profil der Haupt-App (`embedded.mobileprovision`)
/// 3. die Gruppen aus den Profilen der Extensions bzw. des eigenen Bundles
/// 4. die ursprüngliche NetBird-Gruppe
/// Gewählt wird der erste Kandidat, für den iOS einen Container liefert.
enum AppGroupResolver {
    static let preferredGroup = "group.afd1a4a8071f3880.1"
    static let legacyGroup = "group.io.netbird.app"

    static let resolvedGroup: String = {
        accessibleGroups.first ?? preferredGroup
    }()

    /// Bundle-URL der Haupt-App, auch wenn dieser Code in einer Extension läuft.
    static var mainAppBundleURL: URL {
        let url = Bundle.main.bundleURL
        if url.pathExtension == "appex" {
            return url.deletingLastPathComponent().deletingLastPathComponent()
        }
        return url
    }

    static func entitlements(ofProfileAt url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }

    /// Profile in fester Reihenfolge: Haupt-App, deren Extensions, eigenes Bundle.
    static var profileURLs: [URL] {
        var urls: [URL] = []
        let app = mainAppBundleURL
        urls.append(app.appendingPathComponent("embedded.mobileprovision"))
        let plugins = app.appendingPathComponent("PlugIns")
        if let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            for appex in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where appex.pathExtension == "appex" {
                urls.append(appex.appendingPathComponent("embedded.mobileprovision"))
            }
        }
        let own = Bundle.main.bundleURL.appendingPathComponent("embedded.mobileprovision")
        if !urls.contains(own) { urls.append(own) }
        return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static var candidateGroups: [String] {
        var groups = [preferredGroup]
        for url in profileURLs {
            let ents = entitlements(ofProfileAt: url) ?? [:]
            for g in (ents["com.apple.security.application-groups"] as? [String]) ?? []
            where !g.contains("*") && !groups.contains(g) {
                groups.append(g)
            }
        }
        if !groups.contains(legacyGroup) { groups.append(legacyGroup) }
        return groups
    }

    static var accessibleGroups: [String] {
        candidateGroups.filter {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }

    /// Diagnosezeilen für die Fehlerbehebung.
    static var diagnostics: [String] {
        var lines: [String] = []
        lines.append("Bundle-ID: \(Bundle.main.bundleIdentifier ?? "?")")
        lines.append("Profile gefunden: \(profileURLs.count)")
        let accessible = Set(accessibleGroups)
        for g in candidateGroups {
            lines.append("\(accessible.contains(g) ? "✓" : "✗") \(g)\(g == resolvedGroup ? "  ← verwendet" : "")")
        }
        return lines
    }
}

// MARK: - Netzvogel: Nachrichten App ↔ Tunnel über den App-Group-Ordner

/// Ersatzweg für `sendProviderMessage`/`handleAppMessage`.
///
/// Bei per Feather signierten Builds kommen die iOS-Nachrichten zwischen App und Tunnel
/// leer zurück. Dieser Kanal legt Anfrage und Antwort als Dateien im gemeinsamen
/// App-Group-Ordner ab und weckt den Tunnel per Darwin-Benachrichtigung.
///
/// Dateien in `<AppGroup>/netzvogel-ipc/`:
/// - `<id>.req`  Anfrage (Rohdaten der Nachricht)
/// - `<id>.resp` Antwort: 1 Byte Kennung (0 = keine Daten, 1 = Daten folgen) + Daten
enum FileIPC {
    static let notificationName = "de.klemenz.netzvogel.ipc.request"
    static let pollInterval: TimeInterval = 0.1

    static var directory: URL? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: GlobalConstants.userPreferencesSuiteName) else { return nil }
        let dir = base.appendingPathComponent("netzvogel-ipc", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: App-Seite

    /// Schickt eine Nachricht an den Tunnel und wartet bis `timeout` auf die Antwort.
    /// `completion` bekommt `nil`, wenn keine Antwort kam oder der Tunnel `nil` geliefert hat.
    static func send(_ message: Data, timeout: TimeInterval = 4, completion: @escaping (Data?) -> Void) {
        guard let dir = directory else { completion(nil); return }
        let id = UUID().uuidString
        let req = dir.appendingPathComponent("\(id).req")
        let resp = dir.appendingPathComponent("\(id).resp")
        do {
            try message.write(to: req, options: .atomic)
        } catch {
            AppLogger.shared.log("FileIPC: Anfrage nicht schreibbar: \(error.localizedDescription)")
            completion(nil)
            return
        }
        postWakeUp()

        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            if let data = try? Data(contentsOf: resp) {
                try? FileManager.default.removeItem(at: resp)
                completion(decodeResponse(data))
                return
            }
            if Date() >= deadline {
                // Nicht abgeholte Anfrage entfernen, damit sie nicht später noch ausgeführt wird.
                try? FileManager.default.removeItem(at: req)
                completion(nil)
                return
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + pollInterval, execute: poll)
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + pollInterval, execute: poll)
    }

    static func postWakeUp() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(notificationName as CFString), nil, nil, true)
    }

    // MARK: Tunnel-Seite

    private static let queue = DispatchQueue(label: "de.klemenz.netzvogel.fileipc")
    private static var handler: ((Data, @escaping (Data?) -> Void) -> Void)?
    private static var timer: DispatchSourceTimer?
    private static var observing = false

    /// Startet die Verarbeitung im Tunnel. Mehrfacher Aufruf ersetzt nur den Handler.
    static func startServer(handler newHandler: @escaping (Data, @escaping (Data?) -> Void) -> Void) {
        queue.async {
            handler = newHandler
            if !observing {
                observing = true
                CFNotificationCenterAddObserver(
                    CFNotificationCenterGetDarwinNotifyCenter(), nil,
                    { _, _, _, _, _ in FileIPC.processPending() },
                    notificationName as CFString, nil, .deliverImmediately)
            }
            if timer == nil {
                // Sicherheitsnetz, falls eine Benachrichtigung verloren geht.
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.schedule(deadline: .now() + 1, repeating: 1)
                t.setEventHandler { processPendingOnQueue() }
                t.resume()
                timer = t
            }
            AppLogger.shared.log("FileIPC: Tunnel nimmt Nachrichten über den App-Group-Ordner an")
            processPendingOnQueue()
        }
    }

    static func processPending() {
        queue.async { processPendingOnQueue() }
    }

    private static func processPendingOnQueue() {
        guard let handler = handler, let dir = directory else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let now = Date()
        for url in items {
            let name = url.lastPathComponent
            if name.hasSuffix(".req") {
                // Umbenennen statt lesen+löschen, damit keine Anfrage doppelt läuft.
                let work = url.deletingPathExtension().appendingPathExtension("work")
                guard (try? fm.moveItem(at: url, to: work)) != nil,
                      let data = try? Data(contentsOf: work) else { continue }
                try? fm.removeItem(at: work)
                let resp = url.deletingPathExtension().appendingPathExtension("resp")
                handler(data) { reply in
                    try? encodeResponse(reply).write(to: resp, options: .atomic)
                }
            } else if name.hasSuffix(".resp") || name.hasSuffix(".work") {
                // Verwaiste Dateien nach 30 s aufräumen.
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
                if now.timeIntervalSince(modified) > 30 { try? fm.removeItem(at: url) }
            }
        }
    }

    // MARK: Kodierung

    static func encodeResponse(_ data: Data?) -> Data {
        guard let data = data else { return Data([0]) }
        return Data([1]) + data
    }

    static func decodeResponse(_ data: Data) -> Data? {
        guard let first = data.first, first == 1 else { return nil }
        return data.dropFirst()
    }
}
