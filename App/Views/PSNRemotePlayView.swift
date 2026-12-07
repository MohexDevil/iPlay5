import SwiftUI
import ChiakiKit

struct PSNRemotePlayView: View {
    @Environment(\.dismiss) private var dismiss

    let onPlay: (Console) -> Void

    @State private var devices: [PSNDevice] = []
    @State private var accountID = ""
    @State private var showingSignIn = false
    @State private var loading = false
    @State private var error: String?
    @State private var wakeTask: Task<Void, Never>?
    @State private var wakingUID: String?
    @State private var wakeMessages: [String: String] = [:]

    var body: some View {
        NavigationStack {
            List {
                Section("PlayStation Network") {
                    Button {
                        showingSignIn = true
                    } label: {
                        Label(
                            "Sign in to PSN",
                            systemImage: "person.crop.circle"
                        )
                    }
                    .disabled(loading || wakingUID != nil)

                    Button {
                        Task { await refresh() }
                    } label: {
                        Label(
                            "Refresh PSN status",
                            systemImage: "magnifyingglass"
                        )
                    }
                    .disabled(loading || wakingUID != nil)

                    if loading {
                        HStack {
                            ProgressView()
                            Text("Connecting to PSN...")
                        }
                    }
                }

                if !devices.isEmpty {
                    Section("Your PlayStation consoles") {
                        ForEach(devices) { device in
                            VStack(alignment: .leading, spacing: 8) {
                            Button {
                                play(device)
                            } label: {
                                HStack {
                                    Image(systemName: "playstation.logo")
                                        .font(.title2)

                                    VStack(alignment: .leading) {
                                        Text(device.name)
                                        Text(device.remotePlayEnabled
                                            ? "Remote Play enabled"
                                            : "Remote Play disabled")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Image(systemName: "play.circle.fill")
                                }
                            }
                            .disabled(!device.remotePlayEnabled || loading || wakingUID != nil)
                            Text("Power status: unavailable through PSN discovery")
                                .font(.caption).foregroundStyle(.secondary)
                            if let message = wakeMessages[device.uid] {
                                Text(message).font(.caption).foregroundStyle(.secondary)
                            }
                            HStack {
                                Button { requestWake(device) } label: {
                                    Label(wakingUID == device.uid ? "Waking…" : "Wake PS5", systemImage: "power")
                                }
                                .buttonStyle(.bordered)
                                .disabled(!device.remotePlayEnabled || loading || wakingUID != nil)
                                Button { Task { await refresh() } } label: {
                                    Label("Status", systemImage: "arrow.clockwise")
                                }
                                .buttonStyle(.bordered)
                                .disabled(loading || wakingUID != nil)
                                if wakingUID == device.uid { ProgressView() }
                            }
                            }
                        }
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("PSN Remote Play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $showingSignIn) {
                PSNSignInView { id in
                    accountID = id
                    devices = []
                    wakeMessages = [:]
                }
            }
             .onDisappear { wakeTask?.cancel() }
            .task {
                if (try? PSNAuth.storedCredentials()) != nil {
                    await refresh()
                }
            }
        }
    }

    @MainActor
    private func refresh() async {
        guard !loading else { return }

        loading = true
        error = nil
        devices = []

        defer { loading = false }

        do {
            let credentials = try await PSNAuth.validCredentials()

            accountID = credentials.accountID

            devices = try await PSNDiscovery.discover(
                token: credentials.accessToken,
                ps5: true
            )

            if devices.isEmpty {
                error = "No PS5 consoles found on this PSN account."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func requestWake(_ device: PSNDevice) {
        guard wakingUID == nil, !loading else { return }
        wakingUID = device.uid
        wakeMessages[device.uid] = nil
        error = nil
        wakeTask = Task { @MainActor in
            defer { wakingUID = nil; wakeTask = nil }
            do {
                let credentials = try await PSNAuth.validCredentials()
                try Task.checkCancellation()
                guard credentials.accountID == accountID else {
                    throw PSNAuth.Failure.badResponse("PSN account changed. Refresh consoles.")
                }
                try await PSNDiscovery.wake(device: device, token: credentials.accessToken)
                wakeMessages[device.uid] = "PSN start acknowledged; live power state unverified."
            } catch is CancellationError {
                wakeMessages[device.uid] = "Wake canceled."
            } catch {
                wakeMessages[device.uid] = "Wake not confirmed: \(error.localizedDescription)"
            }
        }
    }

    private func play(_ device: PSNDevice) {
        guard !accountID.isEmpty else { return }

        let console = Console(
            name: device.name,
            host: "",
            ps5: device.ps5,
            registKey: Data(),
            rpKey: Data(),
            mac: Data(),
            psnDeviceUID: device.uid,
            psnAccountID: accountID
        )

        onPlay(console)
    }
}
