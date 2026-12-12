import SwiftUI
import Network

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var discovery = ComputerDiscovery()
    @State private var selectedTab = 0
    @State private var manualConnectionPresented = false
    @State private var activeComputer: Computer?

    var body: some View {
        TabView(selection: $selectedTab) {
            computersTab
                .tabItem { Label("Computers", systemImage: "desktopcomputer") }
                .tag(0)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(1)
        }
        .tint(.white)
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
        .sheet(isPresented: $manualConnectionPresented) {
            ManualConnectionView { computer in
                store.save(computer)
                activeComputer = computer
            }
            .environmentObject(store)
        }
        .fullScreenCover(item: $activeComputer) { computer in
            DisplaySessionView(computer: computer, endpoint: discovery.endpoint(for: computer))
                .environmentObject(store)
        }
    }

    private var computersTab: some View {
        NavigationView {
            List {
                Section {
                    if discovery.computers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 28))
                                .foregroundStyle(.secondary)
                            Text("Looking for computers")
                                .font(.headline)
                            Text("Computers running PocketDisplay on the same Wi-Fi network will appear here.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 14)
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(discovery.computers) { computer in
                            Button {
                                store.save(computer)
                                activeComputer = computer
                            } label: {
                                ComputerRow(computer: computer, subtitle: "Available")
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                } header: {
                    Text("Available")
                }

                Section {
                    if store.savedComputers.isEmpty {
                        Text("Computers you connect to will be saved here.")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        ForEach(store.savedComputers) { computer in
                            HStack {
                                let onlineMatch = discovery.computers.first { $0.name == computer.name || $0.host == computer.host }
                                Button {
                                    if let onlineMatch { activeComputer = onlineMatch }
                                } label: {
                                    ComputerRow(computer: computer, subtitle: onlineMatch == nil ? "Saved · Offline" : "Available")
                                }
                                .foregroundStyle(.primary)
                                .disabled(onlineMatch == nil)
                                Spacer()
                                Menu {
                                    Button("Connect", systemImage: "arrow.right.circle") {
                                        if let onlineMatch { activeComputer = onlineMatch }
                                    }
                                    .disabled(onlineMatch == nil)
                                    Button("Remove", systemImage: "trash", role: .destructive) {
                                        store.remove(computer)
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(.secondary)
                                        .padding(8)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Saved computers")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("PocketDisplay")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        manualConnectionPresented = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add computer by IP address")
                }
            }
            .refreshable { discovery.stop(); discovery.start() }
        }
        .navigationViewStyle(.stack)
    }
}

struct ComputerRow: View {
    let computer: Computer
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 22))
                .frame(width: 42, height: 42)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(computer.name).font(.body.weight(.medium))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct ManualConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var address = ""
    @State private var port = "47832"
    @State private var name = ""

    var onConnect: (Computer) -> Void

    private var valid: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty &&
        UInt16(port) != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Computer details") {
                    TextField("Computer name", text: $name)
                        .textInputAutocapitalization(.words)
                    TextField("IP address or hostname", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Port", text: $port)
                        .keyboardType(.numberPad)
                }
                Section {
                    Text("Use the address shown in the PocketDisplay desktop app. The desktop app must be running and listening on this port.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") {
                        let computer = Computer(name: name, host: address, port: UInt16(port) ?? 47832)
                        onConnect(computer)
                        dismiss()
                    }
                    .disabled(!valid)
                }
            }
        }
    }
}
