import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var savedComputers: [Computer] = []
    @Published var preferences = DisplayPreferences()
    @Published var appearanceMode = "System"
    @Published var password = ""
    @Published var requirePassword = false

    var preferredColorScheme: ColorScheme? {
        switch appearanceMode {
        case "Light": return .light
        case "Dark": return .dark
        default: return nil
        }
    }

    private let computersKey = "savedComputers"
    private let preferencesKey = "displayPreferences"
    private let appearanceKey = "appearanceMode"

    init() {
        if let data = UserDefaults.standard.data(forKey: computersKey),
           let saved = try? JSONDecoder().decode([Computer].self, from: data) {
            savedComputers = saved.map { var item = $0; item.isOnline = false; return item }
        }
        if let data = UserDefaults.standard.data(forKey: preferencesKey),
           let decoded = try? JSONDecoder().decode(DisplayPreferences.self, from: data) {
            preferences = decoded
            if !UserDefaults.standard.bool(forKey: "didMigratePocketDisplay60FPS") {
                // Earlier releases capped the preference at 30 FPS. Restore the
                // requested 60 FPS default once, without overriding later choices.
                preferences.maximumFrameRate = 60
                UserDefaults.standard.set(true, forKey: "didMigratePocketDisplay60FPS")
                savePreferences()
            } else {
                preferences.maximumFrameRate = min(max(decoded.maximumFrameRate, 15), 60)
            }
        }
        appearanceMode = UserDefaults.standard.string(forKey: appearanceKey) ?? "System"
    }

    func save(_ computer: Computer) {
        var value = computer
        value.isOnline = false
        savedComputers.removeAll { $0.id == value.id || ($0.host == value.host && $0.port == value.port) }
        savedComputers.insert(value, at: 0)
        persistComputers()
    }

    func remove(_ computer: Computer) {
        savedComputers.removeAll { $0.id == computer.id }
        persistComputers()
    }

    func saveAppearance() {
        UserDefaults.standard.set(appearanceMode, forKey: appearanceKey)
    }

    func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: preferencesKey)
        }
    }

    private func persistComputers() {
        if let data = try? JSONEncoder().encode(savedComputers) {
            UserDefaults.standard.set(data, forKey: computersKey)
        }
    }
}
