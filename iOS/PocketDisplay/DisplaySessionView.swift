import SwiftUI
import Network
import UIKit

struct DisplaySessionView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = ComputerConnection()
    @State private var showingKeyboard = false
    @State private var errorMessage: String?

    let computer: Computer
    let endpoint: NWEndpoint?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(computer.name).font(.headline)
                        Text(statusText).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Disconnect") {
                        session.disconnect()
                        dismiss()
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding()

                if let data = session.latestFrame, let image = UIImage(data: data) {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard store.preferences.mouseEnabled else { return }
                                        let width = max(proxy.size.width, 1)
                                        let height = max(proxy.size.height, 1)
                                        session.sendPointer(
                                            x: min(max(value.location.x / width, 0), 1),
                                            y: min(max(value.location.y / height, 0), 1)
                                        )
                                    }
                                    .onEnded { value in
                                        guard store.preferences.mouseEnabled else { return }
                                        let width = max(proxy.size.width, 1)
                                        let height = max(proxy.size.height, 1)
                                        session.sendPointer(
                                            x: min(max(value.location.x / width, 0), 1),
                                            y: min(max(value.location.y / height, 0), 1),
                                            button: "left"
                                        )
                                    }
                            )
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "display")
                            .font(.system(size: 44))
                            .foregroundStyle(.white.opacity(0.45))
                        Text(session.status == .connecting ? "Connecting…" : "Waiting for display")
                            .font(.headline)
                        Text("The computer's display will appear here when the stream starts.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack(spacing: 18) {
                    if store.preferences.keyboardEnabled {
                        Button {
                            showingKeyboard = true
                        } label: {
                            Label("Keyboard", systemImage: "keyboard")
                        }
                    }
                    Spacer()
                    Text("PocketDisplay")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding()
            }
            .foregroundStyle(.white)
        }
        .onAppear {
            if let endpoint {
                session.connect(to: endpoint, preferences: store.preferences)
            } else {
                session.connect(host: computer.host, port: computer.port, preferences: store.preferences)
            }
        }
        .onDisappear { session.disconnect() }
        .sheet(isPresented: $showingKeyboard) {
            KeyboardInputView { text in session.sendText(text) }
                .presentationDetents([.medium, .large])
        }
        .alert("Connection issue", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onChange(of: session.status) { status in
            if case .failed(let message) = status { errorMessage = message }
        }
    }

    private var statusText: String {
        switch session.status {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting"
        case .connected: return "Connected"
        case .failed: return "Connection failed"
        }
    }
}

struct KeyboardInputView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    let onSend: (String) -> Void

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                TextField("Type to send to computer", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .padding(.horizontal)
                Button("Send") {
                    onSend(text)
                    text = ""
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.isEmpty)
                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Keyboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
