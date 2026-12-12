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
        .tint(.green)
        .preferredColorScheme(store.preferredColorScheme)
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
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Available")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)

                        if discovery.computers.isEmpty {
                            DiscoveryAnimation()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 22)
                            VStack(alignment: .leading, spacing: 7) {
                                Text("Looking for computers")
                                    .font(.title3.weight(.semibold))
                                Text("Computers running PocketDisplay on the same Wi-Fi network will appear here.")
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 2)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(discovery.computers) { computer in
                                    Button {
                                        store.save(computer)
                                        activeComputer = computer
                                    } label: {
                                        ComputerRow(computer: computer, subtitle: "Available")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.primary)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Saved computers")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(store.savedComputers) { computer in
                            HStack(spacing: 12) {
                                let onlineMatch = discovery.computers.first { $0.name == computer.name || $0.host == computer.host }
                                Button {
                                    if let onlineMatch { activeComputer = onlineMatch }
                                } label: {
                                    ComputerRow(computer: computer, subtitle: onlineMatch == nil ? "Saved · Offline" : "Available")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.primary)
                                .disabled(onlineMatch == nil)
                                Spacer(minLength: 0)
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
                                        .padding(10)
                                        .contentShape(Rectangle())
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 22)
                .padding(.bottom, 28)
            }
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

private struct DiscoveryAnimation: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.green.opacity(0.12), lineWidth: 1)
                .frame(width: 154, height: 154)
            Circle()
                .stroke(Color.green.opacity(0.18), lineWidth: 1)
                .frame(width: 112, height: 112)
            Circle()
                .trim(from: 0.02, to: 0.27)
                .stroke(
                    AngularGradient(colors: [.green.opacity(0.05), .green, .mint], center: .center),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .frame(width: 154, height: 154)
                .rotationEffect(.degrees(animate ? 360 : 0))
            Circle()
                .fill(Color.green.opacity(animate ? 0.04 : 0.16))
                .frame(width: 112, height: 112)
                .scaleEffect(animate ? 1.18 : 0.82)
            Image(systemName: "desktopcomputer")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.green)
            Circle()
                .fill(Color.mint)
                .frame(width: 8, height: 8)
                .offset(y: -77)
                .rotationEffect(.degrees(animate ? 360 : 0))
            Circle()
                .fill(Color.green.opacity(0.7))
                .frame(width: 6, height: 6)
                .offset(x: 56, y: 0)
                .rotationEffect(.degrees(animate ? -360 : 0))
        }
        .frame(height: 166)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.linear(duration: 5).repeatForever(autoreverses: false)) {
                animate = true
            }
        }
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
            .tint(.green)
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
