import Foundation
import Network

struct Computer: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var host: String
    var port: UInt16
    var isOnline: Bool
    var lastSeen: Date

    init(id: String = UUID().uuidString, name: String, host: String, port: UInt16 = 47832, isOnline: Bool = false, lastSeen: Date = .now) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.isOnline = isOnline
        self.lastSeen = lastSeen
    }
}

struct DisplayPreferences: Codable {
    var resolution = "Auto"
    var maximumFrameRate = 24
    var quality = "Balanced"
    var audioEnabled = true
    var keyboardEnabled = true
    var mouseEnabled = true

    static let resolutions = ["Auto", "1280 × 720", "1600 × 900", "1920 × 1080", "2560 × 1440"]
    static let qualities = ["Low", "Balanced", "High"]
}

struct WireMessage: Codable {
    var type: String
    var name: String?
    var resolution: String?
    var maximumFrameRate: Int?
    var quality: String?
    var audioEnabled: Bool?
    var keyboardEnabled: Bool?
    var mouseEnabled: Bool?
    var text: String?
    var x: Double?
    var y: Double?
    var button: String?
}
