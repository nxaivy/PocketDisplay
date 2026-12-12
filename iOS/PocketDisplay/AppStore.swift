import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var savedComputers: [Computer] = []
    @Published var preferences = DisplayPreferences()
    @Published var password = ""
    @Published var requirePassword = false

    private let computersKey = "savedComputers"
    private let preferencesKey = "displayPreferences"

    init() {
        if let data = UserDefaults.standard.data(forKey: computersKey),
           let saved = try? JSONDecoder().decode([Computer].self, from: data) {
            savedComputers = saved.map { var item = $0; item.isOnline = false; return item }
        }
        if let data = UserDefaults.standard.data(forKey: preferencesKey),
           let decoded = try? JSONDecoder().decode(DisplayPreferences.self, from: data) {
            preferences = decoded
        }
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
