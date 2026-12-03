//
//  TroubleshootView.swift
//  NetBird
//

import SwiftUI

#if os(iOS)

struct TroubleshootView: View {
    @EnvironmentObject var viewModel: ViewModel
    @State private var showShareSheet = false
    @State private var uploadKey = ""
    @State private var showCopiedAlert = false
    @State private var diagnosticLines: [String] = []
    @State private var loadingDiagnostics = false
    @State private var exportItems: [Any] = []
    @State private var showExportSheet = false

    private var remoteJobsLocked: Bool {
        viewModel.mdmRestrictions.mdm.remoteJobsAllowed
            || viewModel.mdmRestrictions.features.disableUpdateSettings
    }

    var body: some View {
        Form {
            Section {
                Button {
                    loadDiagnostics()
                } label: {
                    if loadingDiagnostics {
                        HStack(spacing: 10) { ProgressView(); Text("Diagnose läuft…") }
                    } else {
                        Label(diagnosticLines.isEmpty ? "Diagnose starten" : "Diagnose aktualisieren", systemImage: "stethoscope")
                    }
                }
                .disabled(loadingDiagnostics)

                if !diagnosticLines.isEmpty {
                    Text(diagnosticLines.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(.vertical, 4)
                    Button {
                        UIPasteboard.general.string = diagnosticLines.joined(separator: "\n")
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        Label("Diagnose kopieren", systemImage: "doc.on.doc")
                    }
                }

                Button {
                    exportLogs()
                } label: {
                    Label("Logs exportieren", systemImage: "square.and.arrow.up")
                }
            } header: {
                Text("Netzvogel")
            } footer: {
                Text("„Logs exportieren“ gibt App-Log, Go-Log und die Diagnose als Dateien über das Teilen-Menü weiter – sie bleiben auf deinem Gerät und werden nicht hochgeladen.")
            }

            Section(header: Text("Logging")) {
                Toggle("Trace logs", isOn: $viewModel.traceLogsEnabled)
                    .toggleStyle(SwitchToggleStyle(tint: .accentColor))
            }

            Section {
                Toggle("Anonymize sensitive data", isOn: $viewModel.anonymizeDebugBundle)
                    .toggleStyle(SwitchToggleStyle(tint: .accentColor))

                Toggle("Allow remote debug bundles", isOn: Binding(
                    get: { viewModel.remoteJobsAllowed },
                    set: { newValue in
                        viewModel.setRemoteJobsAllowed(allowed: newValue)
                    }
                ))
                    .toggleStyle(SwitchToggleStyle(tint: .accentColor))
                    .mdmLocked(remoteJobsLocked)

                bundleActionContent
            } header: {
                Text("Debug Bundle")
            } footer: {
                if remoteJobsLocked {
                    MDMManagedFooter()
                } else {
                    Text("Sensitive data includes IP addresses, domain names, and private keys. Allowing remote debug bundles lets your administrator request one from this device through the management server; this takes effect on the next connection.")
                }
            }
        }
        .navigationTitle("Troubleshoot")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            viewModel.refreshMDMRestrictions()
            viewModel.loadRemoteJobsSettings()
        }
        .alert(isPresented: $viewModel.showLogLevelChangedAlert) {
            Alert(
                title: Text("Changing Log Level"),
                message: Text("Changing log level will take effect after next connect."),
                dismissButton: .default(Text("OK"))
            )
        }
        .sheet(isPresented: $showShareSheet) {
            ActivityView(items: [uploadKey])
        }
        .sheet(isPresented: $showExportSheet) {
            ActivityView(items: exportItems)
        }
        .alert("Key copied", isPresented: $showCopiedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The upload key has been copied to clipboard.")
        }
        .onDisappear {
            viewModel.debugBundleUploadState = .idle
        }
    }

    // MARK: - Netzvogel: Diagnose und Log-Export

    private func loadDiagnostics() {
        loadingDiagnostics = true
        Task {
            let lines = await viewModel.networkExtensionAdapter.netzvogelDiagnostics()
            await MainActor.run {
                diagnosticLines = lines
                loadingDiagnostics = false
            }
        }
    }

    private func exportLogs() {
        Task {
            let lines = await viewModel.networkExtensionAdapter.netzvogelDiagnostics()
            let fm = FileManager.default
            let outDir = fm.temporaryDirectory.appendingPathComponent("netzvogel-logs", isDirectory: true)
            try? fm.removeItem(at: outDir)
            try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")

            var items: [Any] = []
            let diagURL = outDir.appendingPathComponent("netzvogel-diagnose-\(stamp).txt")
            if (try? lines.joined(separator: "\n").write(to: diagURL, atomically: true, encoding: .utf8)) != nil {
                items.append(diagURL)
            }

            // App-Log liegt im App-Group-Container, als Fallback in Documents.
            var sources: [(URL, String)] = []
            if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: GlobalConstants.userPreferencesSuiteName) {
                sources.append((group.appendingPathComponent("swift-log.log"), "netzvogel-app"))
                sources.append((group.appendingPathComponent("logfile.log"), "netzvogel-go"))
                sources.append((group.appendingPathComponent("netbird.err"), "netzvogel-go-stderr"))
                sources.append((group.appendingPathComponent("netzvogel-intents.log"), "netzvogel-widget"))
            }
            if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                sources.append((docs.appendingPathComponent("swift-log.log"), "netzvogel-app-documents"))
            }
            for (src, name) in sources where fm.fileExists(atPath: src.path) {
                let dst = outDir.appendingPathComponent("\(name)-\(stamp).log")
                if (try? fm.copyItem(at: src, to: dst)) != nil { items.append(dst) }
            }

            await MainActor.run {
                diagnosticLines = lines
                exportItems = items
                showExportSheet = true
            }
        }
    }

    @ViewBuilder
    private var bundleActionContent: some View {
        switch viewModel.debugBundleUploadState {
        case .idle:
            Button("Upload debug bundle") {
                viewModel.uploadDebugBundle()
            }

        case .uploading:
            HStack(spacing: 10) {
                ProgressView()
                Text("Generating bundle…")
                    .foregroundColor(Color("TextSecondary"))
            }

        case .done(let key):
            VStack(alignment: .leading, spacing: 6) {
                Text("Upload key")
                    .font(.footnote)
                    .foregroundColor(Color("TextSecondary"))
                Text(key)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)

            Button {
                UIPasteboard.general.string = key
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                showCopiedAlert = true
            } label: {
                Label("Copy key", systemImage: "doc.on.doc")
            }

            Button {
                uploadKey = key
                showShareSheet = true
            } label: {
                Label("Share key", systemImage: "square.and.arrow.up")
            }

            Button("Create new bundle") {
                viewModel.debugBundleUploadState = .idle
            }
            .foregroundColor(.accentColor)

        case .error(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .foregroundColor(.red)
                    .font(.footnote)
            }
            Button("Try again") {
                viewModel.debugBundleUploadState = .idle
            }
        }
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#endif
