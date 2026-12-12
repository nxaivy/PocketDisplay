import SwiftUI
import UIKit
import Network

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var discovery = ComputerDiscovery()
    @State private var selectedTab = 0
    @State private var manualConnectionPresented = false
    @State private var activeComputer: Computer?
    @State private var usbScreenPresented = false

    var body: some View {
        TabView(selection: $selectedTab) {
            computersTab
                .tabItem { Label("Computers", systemImage: "desktopcomputer") }
                .tag(0)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(1)
        }
        .tint(.blue)
        .preferredColorScheme(store.preferredColorScheme)
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
        .sheet(isPresented: $usbScreenPresented) {
            USBDisplayView(preferences: store.preferences)
        }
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
                        Button {
                            usbScreenPresented = true
                        } label: {
                            Label("Connect by USB", systemImage: "cable.connector")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)

                        Text("Available")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)

                        if discovery.computers.isEmpty {
                            DiscoveryAnimation()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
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

/// Radar-style discovery animation. Everything is derived from the clock,
/// so it never gets stuck after switching tabs or returning to the app.
private struct DiscoveryAnimation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 1.2 : timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                Canvas { context, size in
                    drawRadar(in: context, size: size, time: time)
                }
                core(time: time)
            }
        }
        .frame(height: 280)
        .accessibilityHidden(true)
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                               width: radius * 2, height: radius * 2))
    }

    private func point(_ center: CGPoint, _ radius: CGFloat, _ angle: Double) -> CGPoint {
        CGPoint(x: center.x + radius * CGFloat(cos(angle)),
                y: center.y + radius * CGFloat(sin(angle)))
    }

    private func drawRadar(in context: GraphicsContext, size: CGSize, time: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2 - 6
        let sweep = (time / 3.6).truncatingRemainder(dividingBy: 1)
        let sweepAngle = sweep * 2 * .pi

        // Ambient glow
        context.fill(circle(center, radius), with: .radialGradient(
            Gradient(colors: [.blue.opacity(0.22), .blue.opacity(0.04), .clear]),
            center: center, startRadius: 0, endRadius: radius))

        // Static range rings
        for fraction in [0.42, 0.61, 0.8, 1.0] {
            context.stroke(circle(center, radius * CGFloat(fraction)),
                           with: .color(.blue.opacity(0.14)), lineWidth: 1)
        }

        // Expanding sonar pulses
        for index in 0..<3 {
            let progress = (time / 2.7 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
            let pulse = 44 + (radius - 44) * CGFloat(progress)
            context.stroke(circle(center, pulse),
                           with: .color(.cyan.opacity((1 - progress) * 0.55)),
                           lineWidth: CGFloat(3 - 2 * progress))
        }

        // Sweep beam with a fading tail
        context.fill(circle(center, radius), with: .conicGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.66),
                .init(color: .blue.opacity(0.14), location: 0.86),
                .init(color: .cyan.opacity(0.45), location: 1)
            ]),
            center: center, angle: .radians(sweepAngle)))

        var edge = Path()
        edge.move(to: center)
        edge.addLine(to: point(center, radius, sweepAngle))
        context.stroke(edge, with: .color(.cyan.opacity(0.9)), lineWidth: 1.5)

        // Data particles streaming toward the phone
        for index in 0..<22 {
            let seed = Double(index)
            let speed = 0.22 + Double(index % 5) * 0.035
            let progress = (time * speed + seed * 0.618).truncatingRemainder(dividingBy: 1)
            let distance = radius - (radius - 46) * CGFloat(progress)
            let angle = seed * 2.399 + progress * 0.9
            context.fill(circle(point(center, distance, angle), 1.2 + CGFloat(progress)),
                         with: .color(.cyan.opacity(sin(progress * .pi) * 0.8)))
        }

        // Blips that light up as the beam passes over them
        let blips: [(turn: Double, distance: CGFloat)] = [
            (0.08, 0.78), (0.31, 0.6), (0.54, 0.9), (0.71, 0.55), (0.9, 0.82)
        ]
        for blip in blips {
            let age = (sweep - blip.turn + 1).truncatingRemainder(dividingBy: 1)
            let glow = pow(1 - age, 4)
            let position = point(center, radius * blip.distance, blip.turn * 2 * .pi)
            context.fill(circle(position, 5 + 9 * CGFloat(glow)), with: .color(.green.opacity(glow * 0.25)))
            context.fill(circle(position, 3.5), with: .color(.green.opacity(0.1 + glow * 0.9)))
        }
    }

    private func core(time: Double) -> some View {
        let breathe = sin(time * 1.8)
        return ZStack {
            Circle()
                .fill(Color(uiColor: .secondarySystemBackground))
                .shadow(color: .blue.opacity(0.45 + 0.2 * breathe), radius: 18)
            Circle()
                .stroke(
                    AngularGradient(colors: [.blue, .cyan, .green, .blue], center: .center),
                    lineWidth: 2.5
                )
                .rotationEffect(.degrees((time * 60).truncatingRemainder(dividingBy: 360)))
            Image(systemName: "desktopcomputer")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
        }
        .frame(width: 84, height: 84)
        .scaleEffect(1 + 0.035 * CGFloat(breathe))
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
            .tint(.blue)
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


private struct USBDisplayView: View {
    let preferences: DisplayPreferences
    @StateObject private var usb = USBDisplayListener()
    @State private var showingKeyboard = false

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                if let data = usb.latestFrame, let image = UIImage(data: data) {
                    GeometryReader { proxy in
                        Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard preferences.mouseEnabled else { return }
                                    usb.sendPointer(x: min(max(value.location.x / max(proxy.size.width, 1), 0), 1),
                                                    y: min(max(value.location.y / max(proxy.size.height, 1), 0), 1))
                                }
                                .onEnded { value in
                                    guard preferences.mouseEnabled else { return }
                                    usb.sendPointer(x: min(max(value.location.x / max(proxy.size.width, 1), 0), 1),
                                                    y: min(max(value.location.y / max(proxy.size.height, 1), 0), 1), button: "left")
                                })
                    }
                } else {
                    Spacer()
                    Image(systemName: "cable.connector").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(usb.isConnected ? "Connected over USB" : "Waiting for Linux")
                        .font(.title3.weight(.semibold))
                    Text("Keep this screen open, connect the iPhone to Linux with a data-capable USB cable, then choose “Connect iPhone by USB” in the Linux app. No hotspot or mobile data is needed.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 24)
                    Spacer()
                }
                HStack {
                    Text(usb.isConnected ? "USB connected" : usb.isListening ? "USB ready · port 47833" : "Starting USB…")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if preferences.keyboardEnabled {
                        Button { showingKeyboard = true } label: { Label("Keyboard", systemImage: "keyboard") }
                    }
                }.padding(.horizontal)
            }
            .navigationTitle("USB connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { usb.stop() } } }
        }
        .onAppear { usb.start(preferences: preferences) }
        .onDisappear { usb.stop() }
        .sheet(isPresented: $showingKeyboard) {
            KeyboardInputView { usb.sendText($0) }.presentationDetents([.medium, .large])
        }
        .alert("USB listener failed", isPresented: Binding(
            get: { usb.errorMessage != nil },
            set: { if !$0 { usb.clearError() } }
        )) {
            Button("OK") { usb.clearError() }
        } message: {
            Text(usb.errorMessage ?? "Unknown error")
        }
    }
}
