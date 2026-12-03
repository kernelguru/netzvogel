//
//  iOSConnectionView.swift
//  NetBird
//
//  Connection tab: VPN toggle, FQDN/IP display, status indicator.
//

import SwiftUI
import NetworkExtension

#if os(iOS)

struct iOSConnectionView: View {
    @EnvironmentObject var viewModel: ViewModel
    @State private var fqdnCopied = false
    @State private var ipv4Copied = false
    @State private var ipv6Copied = false
    @State private var showAddressDetails = false

    var body: some View {
        ZStack {
            if viewModel.statusDetailsValid {
                Color("BgMenu")
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // Profile selector
                    ProfileBadge(profileName: viewModel.activeProfileName) {
                        viewModel.navigateToProfilesView = true
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .center)

                    Spacer()

                    // Logo + toggle + status text + device info — all in one centered block
                    VStack(spacing: 24) {
                        Image("netbird-logo-menu")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 44)

                        VPNToggleView(
                            vpnState: viewModel.vpnDisplayState,
                            isLocked: viewModel.buttonLock,
                            onConnect: { viewModel.connect() },
                            onDisconnect: { viewModel.close() }
                        )
                        .padding(.vertical, 12)

                        Text(viewModel.extensionStateText)
                            .font(.custom("InterVariable", size: 18))
                            .fontWeight(.bold)
                            .foregroundColor(Color("TextPrimary"))

                        VStack(spacing: 15) {
                            Text(fqdnCopied ? "Copied" : viewModel.fqdn)
                                .font(.custom("JetBrainsMono-Regular", size: 15))
                                .foregroundColor(Color("TextPrimary"))
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .opacity(fqdnCopied ? 0.7 : 1.0)
                                .animation(.easeInOut(duration: 0.2), value: fqdnCopied)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle().inset(by: -12))
                                .onTapGesture { copy(viewModel.fqdn, into: $fqdnCopied) }
                            
                            // Expandable IP details: tap to reveal IPv4 + IPv6 with copy actions.
                            // The dropdown is an overlay (not part of the VStack flow) so it doesn't
                            // change this block's height and shift the centered content above it.
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showAddressDetails.toggle()
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(viewModel.ip)
                                        .font(.custom("JetBrainsMono-Regular", size: 15))
                                        .foregroundColor(Color("TextSecondary"))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.5)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(Color("TextSecondary"))
                                        .rotationEffect(.degrees(showAddressDetails ? 0 : 180))
                                }
                                .contentShape(Rectangle().inset(by: -12))
                            }
                            .padding(.top, 4)
                            .overlay(alignment: .top) {
                                if showAddressDetails {
                                    VStack(spacing: 0) {
                                        addressRow(value: viewModel.ip, copied: $ipv4Copied)
                                        Divider().background(Color("TextSecondary").opacity(0.2))
                                        addressRow(value: viewModel.ipv6, copied: $ipv6Copied)
                                    }
                                    .frame(width: UIScreen.main.bounds.width - 92)
                                    .background(Color("BgMenu"))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color("TextSecondary").opacity(0.2)))
                                    .offset(y: 36)
                                    .padding(.top, 10)
                                    .transition(.opacity)
                                }
                            }
                        }
                    }

                    Spacer()

                    // Pinned above the tab bar: the offline warning (when connected but
                    // without internet) stacked on top of the always-present exit node
                    // selector. Both live in the layout flow rather than an overlay so the
                    // banner can never cover the selector.
                    VStack(spacing: 12) {
                        if viewModel.vpnDisplayState == .connected && !viewModel.isInternetConnected {
                            NetworkWarningBanner()
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        // With client routes disabled by policy the engine
                        // installs none, so the selector would be a control
                        // that cannot do anything - drop it rather than show
                        // it dead.
                        if !viewModel.mdmRestrictions.mdm.disableClientRoutes {
                            ExitNodeSelectorCard(routeViewModel: viewModel.routeViewModel)
                                .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 16)
                    .animation(.easeInOut(duration: 0.3), value: viewModel.isInternetConnected)
                }

                NavigationLink("", destination: ProfilesListView(), isActive: $viewModel.navigateToProfilesView)
                    .hidden()

                NavigationLink("", destination: ServerView(), isActive: $viewModel.navigateToServerView)
                    .hidden()
                    .onChange(of: viewModel.navigateToServerView) { newValue in
                        if !newValue {
                            viewModel.startPollingDetails()
                        }
                    }

            } else {
                // Loading placeholder while extension state is unknown
                ZStack {
                    Color("BgMenu").ignoresSafeArea()
                    Image("netbird-logo-menu")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 200)
                }
            }

            // System auth session — started regardless of statusDetailsValid. It
            // presents its own modal window, so this view only hosts the launcher.
            if viewModel.networkExtensionAdapter.showBrowser,
               let loginURLString = viewModel.networkExtensionAdapter.loginURL,
               let loginURL = URL(string: loginURLString)
            {
                SafariView(
                    isPresented: $viewModel.networkExtensionAdapter.showBrowser,
                    url: loginURL,
                    didFinish: loginBrowserDidFinish
                )
            } else if viewModel.networkExtensionAdapter.showBrowser {
                // A login was started but its authorize URL is missing or unparsable,
                // so no browser can be presented. Nothing would ever report an
                // outcome, leaving the SDK flow pending until it expires — cancel it
                // here instead.
                Color.clear.onAppear {
                    // The URL never goes to the log: it carries the OAuth state, the
                    // redirect target and the login_hint — the user's email address.
                    // Which of the two failure modes it was is the diagnostic part.
                    let reason = viewModel.networkExtensionAdapter.loginURL == nil ? "missing" : "unparsable"
                    AppLogger.shared.log("Login browser: \(reason) authorize URL — cancelling")
                    viewModel.cancelPendingLogin()
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(true)
        .alert("Login failed", isPresented: Binding(
            get: { viewModel.networkExtensionAdapter.loginErrorMessage != nil },
            set: { if !$0 { viewModel.networkExtensionAdapter.loginErrorMessage = nil } }
        )) {
            Button("OK") { viewModel.networkExtensionAdapter.loginErrorMessage = nil }
        } message: {
            Text(viewModel.networkExtensionAdapter.loginErrorMessage ?? "")
        }
        .onAppear {
            // Returning to this tab doesn't go through applyExtensionStatus, so refresh the
            // network map here to keep the exit node selector current. Unconditional: a read
            // with no tunnel session fails instead of answering "zero routes", and a failed
            // read leaves the cached list alone (see RoutesViewModel.getRoutes).
            viewModel.routeViewModel.getRoutes()
        }
    }

    /// Resolves what the login browser's end means for the VPN.
    private func loginBrowserDidFinish(_ outcome: LoginBrowserOutcome) {
        let adapter = viewModel.networkExtensionAdapter

        switch outcome {
        case .failed(let error):
            print("Login browser failed: \(error.localizedDescription)")
            AppLogger.shared.log("Login browser failed: \(error.localizedDescription)")
            viewModel.cancelPendingLogin()

        case .redirectCaptured:
            // The authorization code was handed to the SDK; the rest of the login
            // runs there. The adapter starts the VPN once it reports success.
            print("Login redirect captured - waiting for the SDK to finish")
            adapter.resolveLoginAfterBrowserClose {
                print("Login did not complete after redirect - resetting")
                viewModel.cancelPendingLogin()
            }

        case .closed:
            // The adapter closes the browser and starts the VPN when the SDK reports
            // success, so a success seen here has nothing left to do.
            if adapter.loginSucceeded { return }
            // Ambiguous: the user may have cancelled, or closed the SDK's success
            // page while registration was still running. Never start the VPN here —
            // that would launch the extension, trip its needs-login path and pop a
            // spurious "Login required" alert. Let the adapter decide, and only
            // reset the UI if it concludes the login is not in flight.
            print("Login browser closed without a reported success - resolving")
            adapter.resolveLoginAfterBrowserClose {
                print("Login cancelled or failed - resetting")
                viewModel.cancelPendingLogin()
            }
        }
    }

    @ViewBuilder
    private func addressRow(value: String, copied: Binding<Bool>) -> some View {
        HStack {
            Text(copied.wrappedValue ? "Copied" : (value.isEmpty ? "—" : value))
                .font(.custom("JetBrainsMono-Regular", size: 14))
                .foregroundColor(Color("TextPrimary"))
                .lineLimit(1)
                .truncationMode(.middle)
                .opacity(copied.wrappedValue ? 0.7 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: copied.wrappedValue)

            Spacer()

            Button {
                copy(value, into: copied)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14))
                    .foregroundColor(Color("TextSecondary"))
                    .contentShape(Rectangle().inset(by: -10))
            }
            .disabled(value.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func copy(_ value: String, into flag: Binding<Bool>) {
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.2)) { flag.wrappedValue = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            withAnimation(.easeInOut(duration: 0.2)) { flag.wrappedValue = false }
        }
    }
}


// MARK: - Netzvogel: Startseite im Tailscale-Stil

/// Gelber Netzvogel-Akzent (hell: Bernstein, dunkel: Gelb), siehe AccentColor im Asset-Katalog.
extension Color {
    static let netzvogelOnline = Color(red: 0.20, green: 0.75, blue: 0.40)
    static let netzvogelPending = Color(red: 1.0, green: 0.62, blue: 0.0)
}

/// Startseite: Verbindungskarte, Exit Node, Geräteliste, Ressourcen – eine scrollbare Liste
/// statt der Tab-Leiste des Originals.
struct NetzvogelHomeView: View {
    @EnvironmentObject var viewModel: ViewModel
    @State private var searchText = ""

    var body: some View {
        ZStack {
            if viewModel.statusDetailsValid {
                List {
                    Section {
                        ConnectionCard()
                    }

                    if viewModel.vpnDisplayState == .connected && !viewModel.isInternetConnected {
                        Section {
                            Label("Kein Internet – Peers sind evtl. nicht erreichbar", systemImage: "wifi.exclamationmark")
                                .foregroundColor(.netzvogelPending)
                                .font(.subheadline)
                        }
                    }

                    if !viewModel.mdmRestrictions.mdm.disableClientRoutes {
                        Section {
                            ExitNodeRow(routeViewModel: viewModel.routeViewModel)
                        }
                    }

                    PeerSection(peerViewModel: viewModel.peerViewModel, searchText: searchText)

                    Section {
                        if !viewModel.mdmRestrictions.features.disableNetworks {
                            NavigationLink {
                                NetzvogelResourcesView(routeViewModel: viewModel.routeViewModel)
                            } label: {
                                Label("Netzwerke & Ressourcen", systemImage: "point.3.connected.trianglepath.dotted")
                            }
                        }
                        if !viewModel.mdmRestrictions.features.disableProfiles {
                            NavigationLink {
                                ProfilesListView()
                            } label: {
                                HStack {
                                    Label("Profil", systemImage: "person.crop.circle")
                                    Spacer()
                                    Text(viewModel.activeProfileName)
                                        .foregroundColor(Color("TextSecondary"))
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Geräte suchen")
                .refreshable {
                    viewModel.routeViewModel.getRoutes()
                }
            } else {
                VStack(spacing: 16) {
                    Image("netzvogel-logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    ProgressView()
                }
            }

            NavigationLink("", destination: ProfilesListView(), isActive: $viewModel.navigateToProfilesView)
                .hidden()

            NavigationLink("", destination: ServerView(), isActive: $viewModel.navigateToServerView)
                .hidden()
                .onChange(of: viewModel.navigateToServerView) { newValue in
                    if !newValue {
                        viewModel.startPollingDetails()
                    }
                }

            // Login-Browser – unverändert aus iOSConnectionView übernommen.
            if viewModel.networkExtensionAdapter.showBrowser,
               let loginURLString = viewModel.networkExtensionAdapter.loginURL,
               let loginURL = URL(string: loginURLString)
            {
                SafariView(
                    isPresented: $viewModel.networkExtensionAdapter.showBrowser,
                    url: loginURL,
                    didFinish: loginBrowserDidFinish
                )
            } else if viewModel.networkExtensionAdapter.showBrowser {
                Color.clear.onAppear {
                    let reason = viewModel.networkExtensionAdapter.loginURL == nil ? "missing" : "unparsable"
                    AppLogger.shared.log("Login browser: \(reason) authorize URL — cancelling")
                    viewModel.cancelPendingLogin()
                }
            }
        }
        .navigationTitle("Netzvogel")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    iOSSettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Einstellungen")
            }
        }
        .alert("Login failed", isPresented: Binding(
            get: { viewModel.networkExtensionAdapter.loginErrorMessage != nil },
            set: { if !$0 { viewModel.networkExtensionAdapter.loginErrorMessage = nil } }
        )) {
            Button("OK") { viewModel.networkExtensionAdapter.loginErrorMessage = nil }
        } message: {
            Text(viewModel.networkExtensionAdapter.loginErrorMessage ?? "")
        }
        .onAppear {
            viewModel.routeViewModel.getRoutes()
        }
    }

    private func loginBrowserDidFinish(_ outcome: LoginBrowserOutcome) {
        let adapter = viewModel.networkExtensionAdapter
        switch outcome {
        case .failed(let error):
            AppLogger.shared.log("Login browser failed: \(error.localizedDescription)")
            viewModel.cancelPendingLogin()
        case .redirectCaptured:
            adapter.resolveLoginAfterBrowserClose {
                viewModel.cancelPendingLogin()
            }
        case .closed:
            if adapter.loginSucceeded { return }
            adapter.resolveLoginAfterBrowserClose {
                viewModel.cancelPendingLogin()
            }
        }
    }
}

/// Kopfkarte: Logo, Gerätename, IP (antippen = kopieren), Status und Schalter.
struct ConnectionCard: View {
    @EnvironmentObject var viewModel: ViewModel
    @State private var copiedText: String?

    private var isOn: Binding<Bool> {
        Binding(
            get: { viewModel.vpnDisplayState == .connected || viewModel.vpnDisplayState == .connecting },
            set: { newValue in
                if newValue { viewModel.connect() } else { viewModel.close() }
            }
        )
    }

    private var isTransitioning: Bool {
        viewModel.vpnDisplayState == .connecting || viewModel.vpnDisplayState == .disconnecting
    }

    private var statusColor: Color {
        switch viewModel.vpnDisplayState {
        case .connected: return viewModel.isInternetConnected ? .netzvogelOnline : .netzvogelPending
        case .connecting, .disconnecting: return .netzvogelPending
        case .disconnected: return Color("TextSecondary")
        }
    }

    private var statusText: String {
        switch viewModel.vpnDisplayState {
        case .connected: return viewModel.isInternetConnected ? "Verbunden" : "Verbunden, offline"
        case .connecting: return "Verbinde…"
        case .disconnecting: return "Trenne…"
        case .disconnected: return "Getrennt"
        }
    }

    /// Hinweis zu VPN bei Bedarf, solange getrennt.
    private var onDemandHint: String? {
        guard viewModel.vpnDisplayState == .disconnected, viewModel.connectOnDemand else { return nil }
        if viewModel.onDemandDomainMode && !viewModel.onDemandDomains.isEmpty {
            return "Verbindet automatisch bei deinen Heimnetz-Domains"
        }
        if viewModel.isOnDemandPaused {
            return "VPN bei Bedarf pausiert – aktiv ab dem nächsten Verbinden"
        }
        return nil
    }

    private var deviceName: String {
        let name = viewModel.fqdn.split(separator: ".").first.map(String.init) ?? ""
        return name.isEmpty ? "Dieses Gerät" : name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image("netzvogel-logo")
                    .resizable()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(deviceName)
                        .font(.headline)
                        .foregroundColor(Color("TextPrimary"))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 8, height: 8)
                        Text(statusText)
                            .font(.subheadline)
                            .foregroundColor(statusColor)
                    }
                }

                Spacer()

                if isTransitioning {
                    ProgressView()
                        .padding(.trailing, 4)
                }
                Toggle("", isOn: isOn)
                    .labelsHidden()
                    .tint(.accentColor)
                    .disabled(viewModel.buttonLock || isTransitioning)
            }

            if let hint = onDemandHint {
                Label(hint, systemImage: "bolt.horizontal.circle")
                    .font(.footnote)
                    .foregroundColor(Color("TextSecondary"))
            }

            if viewModel.vpnDisplayState == .connected {
                VStack(alignment: .leading, spacing: 6) {
                    copyRow(label: "IPv4", value: viewModel.ip)
                    if !viewModel.ipv6.isEmpty {
                        copyRow(label: "IPv6", value: viewModel.ipv6)
                    }
                    if !viewModel.fqdn.isEmpty {
                        copyRow(label: "Name", value: viewModel.fqdn)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
        .animation(.easeInOut(duration: 0.2), value: viewModel.vpnDisplayState)
    }

    @ViewBuilder
    private func copyRow(label: String, value: String) -> some View {
        let shown = value.components(separatedBy: "/").first ?? value
        Button {
            UIPasteboard.general.string = shown
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation { copiedText = label }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation { if copiedText == label { copiedText = nil } }
            }
        } label: {
            HStack(spacing: 8) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(Color("TextSecondary"))
                    .frame(width: 38, alignment: .leading)
                Text(copiedText == label ? "Kopiert" : (shown.isEmpty ? "–" : shown))
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundColor(copiedText == label ? .accentColor : Color("TextPrimary"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundColor(Color("TextSecondary"))
            }
        }
        .buttonStyle(.borderless)
        .disabled(shown.isEmpty)
    }
}

/// Zeile mit dem aktiven Exit Node; führt zur Auswahl.
struct ExitNodeRow: View {
    @ObservedObject var routeViewModel: RoutesViewModel

    var body: some View {
        NavigationLink {
            ExitNodePickerView(routeViewModel: routeViewModel)
        } label: {
            HStack {
                Label("Exit Node", systemImage: "arrow.up.forward.circle")
                Spacer()
                Text(routeViewModel.selectedExitNode?.name ?? (routeViewModel.exitNodes.isEmpty ? "Keine verfügbar" : "Keiner"))
                    .foregroundColor(routeViewModel.selectedExitNode == nil ? Color("TextSecondary") : .accentColor)
                    .lineLimit(1)
            }
        }
        .disabled(routeViewModel.exitNodes.isEmpty)
    }
}

struct ExitNodePickerView: View {
    @ObservedObject var routeViewModel: RoutesViewModel

    var body: some View {
        List {
            Section {
                row(title: "Keiner", subtitle: "Internetverkehr direkt", selected: routeViewModel.selectedExitNode == nil) {
                    routeViewModel.setExitNode(nil)
                }
            }
            Section {
                ForEach(routeViewModel.exitNodes) { node in
                    row(title: node.name,
                        subtitle: node.status == "Connected" ? "Verbunden" : "Bereit",
                        selected: node.selected) {
                        routeViewModel.setExitNode(node)
                    }
                }
            } header: {
                Text("Verfügbare Exit Nodes")
            } footer: {
                Text("Mit Exit Node läuft dein gesamter Internetverkehr über dieses Gerät.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Exit Node")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { routeViewModel.getRoutes() }
    }

    private func row(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundColor(Color("TextPrimary"))
                    Text(subtitle).font(.caption).foregroundColor(Color("TextSecondary"))
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                }
            }
        }
    }
}

/// Geräteliste mit Online-Status, Suche und Kopieren per Kontextmenü.
struct PeerSection: View {
    @EnvironmentObject var viewModel: ViewModel
    @ObservedObject var peerViewModel: PeerViewModel
    let searchText: String
    @State private var selectedPeer: PeerInfo?

    private var peers: [PeerInfo] {
        guard viewModel.vpnDisplayState == .connected else { return [] }
        let q = searchText.lowercased()
        return peerViewModel.peerInfo
            .filter { q.isEmpty || $0.fqdn.lowercased().contains(q) || $0.ip.contains(q) }
            .sorted { lhs, rhs in
                let l = lhs.connStatus == "Connected", r = rhs.connStatus == "Connected"
                if l != r { return l }
                return lhs.fqdn.lowercased() < rhs.fqdn.lowercased()
            }
    }

    private var onlineCount: Int {
        peerViewModel.peerInfo.filter { $0.connStatus == "Connected" }.count
    }

    var body: some View {
        Section {
            if peers.isEmpty {
                Text(viewModel.vpnDisplayState == .connected
                     ? (searchText.isEmpty ? "Keine Geräte im Netz" : "Kein Treffer")
                     : "Verbinde dich, um deine Geräte zu sehen")
                    .font(.subheadline)
                    .foregroundColor(Color("TextSecondary"))
            } else {
                ForEach(peers) { peer in
                    PeerRow(peer: peer)
                        .contentShape(Rectangle())
                        .onTapGesture { selectedPeer = peer }
                        .contextMenu {
                            let ip = peer.ip.components(separatedBy: "/").first ?? peer.ip
                            Button { UIPasteboard.general.string = ip } label: {
                                Label("IP kopieren", systemImage: "doc.on.doc")
                            }
                            if !peer.fqdn.isEmpty {
                                Button { UIPasteboard.general.string = peer.fqdn } label: {
                                    Label("Name kopieren", systemImage: "textformat")
                                }
                            }
                        }
                }
            }
        } header: {
            HStack {
                Text("Geräte")
                Spacer()
                if viewModel.vpnDisplayState == .connected {
                    Text("\(onlineCount) von \(peerViewModel.peerInfo.count) aktiv")
                }
            }
        }
        .sheet(item: $selectedPeer) { peer in
            PeerDetailSheet(peer: peer)
        }
    }
}

struct PeerRow: View {
    @ObservedObject var peer: PeerInfo

    private var name: String {
        peer.fqdn.split(separator: ".").first.map(String.init) ?? peer.fqdn
    }

    private var statusColor: Color {
        switch peer.connStatus {
        case "Connected": return .netzvogelOnline
        case "Connecting": return .netzvogelPending
        default: return Color("TextSecondary").opacity(0.5)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 18))
                    .foregroundColor(Color("TextSecondary"))
                    .frame(width: 30, height: 30)
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? peer.ip : name)
                    .foregroundColor(Color("TextPrimary"))
                    .lineLimit(1)
                Text(peer.ip.components(separatedBy: "/").first ?? peer.ip)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(Color("TextSecondary"))
            }

            Spacer()

            if peer.connStatus == "Connected" {
                Text(peer.relayed ? "Relay" : "Direkt")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((peer.relayed ? Color.netzvogelPending : Color.netzvogelOnline).opacity(0.15)))
                    .foregroundColor(peer.relayed ? .netzvogelPending : .netzvogelOnline)
            } else if peer.connStatus == "Idle" {
                Text("Bereit")
                    .font(.caption2)
                    .foregroundColor(Color("TextSecondary"))
            }
        }
        .padding(.vertical, 2)
    }
}


// MARK: - Netzvogel: Ressourcen

/// Netzwerke und Domain-Ressourcen im Stil der Startseite, je mit Schalter.
struct NetzvogelResourcesView: View {
    @EnvironmentObject var viewModel: ViewModel
    @ObservedObject var routeViewModel: RoutesViewModel
    @State private var searchText = ""

    private func matches(_ route: RoutesSelectionInfo) -> Bool {
        let q = searchText.lowercased()
        guard !q.isEmpty else { return true }
        if route.name.lowercased().contains(q) { return true }
        if (route.network ?? "").lowercased().contains(q) { return true }
        return (route.domains ?? []).contains { $0.domain.lowercased().contains(q) }
    }

    private var networkRoutes: [RoutesSelectionInfo] {
        routeViewModel.resourceRouteInfo
            .filter { ($0.domains ?? []).isEmpty && matches($0) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private var domainRoutes: [RoutesSelectionInfo] {
        routeViewModel.resourceRouteInfo
            .filter { !($0.domains ?? []).isEmpty && matches($0) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    var body: some View {
        List {
            if viewModel.mdmRestrictions.mdm.disableClientRoutes {
                Section {
                    Label("Netzwerk-Routen werden von deiner Organisation verwaltet", systemImage: "lock.fill")
                        .foregroundColor(Color("TextSecondary"))
                }
            } else if viewModel.vpnDisplayState != .connected {
                Section {
                    Text("Verbinde dich, um deine Netzwerke zu sehen")
                        .foregroundColor(Color("TextSecondary"))
                }
            } else if routeViewModel.resourceRouteInfo.isEmpty {
                Section {
                    Text("Keine Netzwerke oder Ressourcen freigegeben")
                        .foregroundColor(Color("TextSecondary"))
                }
            } else {
                if !networkRoutes.isEmpty {
                    Section {
                        ForEach(networkRoutes) { route in
                            ResourceRow(route: route, routeViewModel: routeViewModel)
                        }
                    } header: {
                        Text("Netzwerke")
                    }
                }
                if !domainRoutes.isEmpty {
                    Section {
                        ForEach(domainRoutes) { route in
                            ResourceRow(route: route, routeViewModel: routeViewModel)
                        }
                    } header: {
                        Text("Domains")
                    }
                }
                if networkRoutes.isEmpty && domainRoutes.isEmpty {
                    Section {
                        Text("Kein Treffer").foregroundColor(Color("TextSecondary"))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Netzwerke suchen")
        .refreshable { routeViewModel.getRoutes() }
        .navigationTitle("Netzwerke & Ressourcen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { routeViewModel.selectAllRoutes(); refreshSoon() } label: {
                        Label("Alle ein", systemImage: "checkmark.circle")
                    }
                    Button { routeViewModel.deselectAllRoutes(); refreshSoon() } label: {
                        Label("Alle aus", systemImage: "xmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(viewModel.vpnDisplayState != .connected || routeViewModel.resourceRouteInfo.isEmpty)
            }
        }
        .onAppear {
            viewModel.refreshMDMRestrictions()
            routeViewModel.getRoutes()
        }
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { routeViewModel.getRoutes() }
    }
}

struct ResourceRow: View {
    @ObservedObject var route: RoutesSelectionInfo
    @ObservedObject var routeViewModel: RoutesViewModel

    private var detail: String {
        if let domains = route.domains, !domains.isEmpty {
            return domains.map(\.domain).joined(separator: ", ")
        }
        return (route.network ?? "").replacingOccurrences(of: ",", with: ", ")
    }

    private var statusColor: Color {
        guard route.selected else { return Color("TextSecondary").opacity(0.4) }
        return route.status == "Connected" ? .netzvogelOnline : .netzvogelPending
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { route.selected },
            set: { on in
                if on { routeViewModel.selectRoute(route: route) } else { routeViewModel.deselectRoute(route: route) }
            }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(route.name)
                    .foregroundColor(Color("TextPrimary"))
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(Color("TextSecondary"))
                        .lineLimit(2)
                }
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(.accentColor)
        }
        .padding(.vertical, 2)
        .contextMenu {
            if !detail.isEmpty {
                Button { UIPasteboard.general.string = detail } label: {
                    Label("Kopieren", systemImage: "doc.on.doc")
                }
            }
        }
    }
}

#endif
