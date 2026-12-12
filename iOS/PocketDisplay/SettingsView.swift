import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationView {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $store.appearanceMode) {
                        Text("System").tag("System")
                        Text("Light").tag("Light")
                        Text("Dark").tag("Dark")
                    }
                    .pickerStyle(.segmented)
                    .tint(.blue)
                }

                Section("Display") {
                    Picker("Resolution", selection: $store.preferences.resolution) {
                        ForEach(DisplayPreferences.resolutions, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Maximum frame rate", selection: $store.preferences.maximumFrameRate) {
                        ForEach([30, 60, 90, 120], id: \.self) { rate in
                            Text("\(rate) FPS").tag(rate)
                        }
                    }
                    Picker("Quality", selection: $store.preferences.quality) {
                        ForEach(DisplayPreferences.qualities, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("Audio") {
                    Toggle("Receive computer audio", isOn: $store.preferences.audioEnabled)
                        .tint(.green)
                    Text("Only one connected iPhone can receive audio from a computer at a time. Choose the receiving device in the desktop app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Input") {
                    Toggle("Keyboard", isOn: $store.preferences.keyboardEnabled)
                        .tint(.green)
                    Toggle("Mouse and trackpad", isOn: $store.preferences.mouseEnabled)
                        .tint(.green)
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }
                    Link("PocketDisplay on GitHub", destination: URL(string: "https://github.com/nxaivy/PocketDisplay")!)
                        .tint(.blue)
                }
            }
            .tint(.blue)
            .navigationTitle("Settings")
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(store.preferredColorScheme)
        .onChange(of: store.appearanceMode) { _ in store.saveAppearance() }
        .onChange(of: store.preferences.resolution) { _ in store.savePreferences() }
        .onChange(of: store.preferences.maximumFrameRate) { _ in store.savePreferences() }
        .onChange(of: store.preferences.quality) { _ in store.savePreferences() }
        .onChange(of: store.preferences.audioEnabled) { _ in store.savePreferences() }
        .onChange(of: store.preferences.keyboardEnabled) { _ in store.savePreferences() }
        .onChange(of: store.preferences.mouseEnabled) { _ in store.savePreferences() }
    }
}
