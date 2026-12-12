import Foundation
import Network
import Combine


/// Decodes length-prefixed JPEG frames without Base64/JSON overhead.
private final class JPEGFrameDecoder {
    private var buffer = Data()
    private let maximumFrameSize = 32 * 1024 * 1024

    func append(_ data: Data) -> Data? {
        buffer.append(data)
        var latestFrame: Data?
        while buffer.count >= 4 {
            let start = buffer.startIndex
            let length = (Int(buffer[start]) << 24)
                | (Int(buffer[buffer.index(start, offsetBy: 1)]) << 16)
                | (Int(buffer[buffer.index(start, offsetBy: 2)]) << 8)
                | Int(buffer[buffer.index(start, offsetBy: 3)])
            guard length > 0, length <= maximumFrameSize else {
                buffer.removeAll(keepingCapacity: true)
                return latestFrame
            }
            guard buffer.count >= length + 4 else { break }
            let frameStart = buffer.index(start, offsetBy: 4)
            let frameEnd = buffer.index(frameStart, offsetBy: length)
            latestFrame = buffer.subdata(in: frameStart..<frameEnd)
            buffer.removeSubrange(start..<frameEnd)
        }
        return latestFrame
    }

    func reset() { buffer.removeAll(keepingCapacity: true) }
}

final class ComputerDiscovery: ObservableObject {
    @Published private(set) var computers: [Computer] = []
    private var browser: NWBrowser?
    private let queue = DispatchQueue(label: "PocketDisplay.discovery")
    private var endpoints: [String: NWEndpoint] = [:]

    func start() {
        guard browser == nil else { return }
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_pocketdisplay._tcp", domain: nil), using: parameters)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let found: [(Computer, NWEndpoint)] = results.compactMap { result in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                let computer = Computer(id: name, name: name, host: result.endpoint.debugDescription, isOnline: true)
                return (computer, result.endpoint)
            }
            DispatchQueue.main.async {
                self.endpoints = Dictionary(uniqueKeysWithValues: found.map { ($0.0.id, $0.1) })
                self.computers = found.map(\.0).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed = state { browser.cancel() }
        }
        browser.start(queue: queue)
    }

    func endpoint(for computer: Computer) -> NWEndpoint? {
        endpoints[computer.id]
    }

    func stop() {
        browser?.cancel()
        browser = nil
        endpoints.removeAll()
        computers = []
    }
}

final class ComputerConnection: ObservableObject {
    enum Status: Equatable {
        case disconnected
        case connecting
        case connected
        case failed(String)
    }

    @Published private(set) var status: Status = .disconnected
    @Published var latestFrame: Data?
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "PocketDisplay.connection")
    private let frameDecoder = JPEGFrameDecoder()

    func connect(to endpoint: NWEndpoint, preferences: DisplayPreferences) {
        disconnect()
        status = .connecting
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcpOptions)
        let connection = NWConnection(to: endpoint, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self?.status = .connected
                    self?.send(WireMessage(type: "hello", resolution: preferences.resolution, maximumFrameRate: preferences.maximumFrameRate, quality: preferences.quality, audioEnabled: preferences.audioEnabled, keyboardEnabled: preferences.keyboardEnabled, mouseEnabled: preferences.mouseEnabled))
                    self?.receive()
                case .failed(let error):
                    self?.status = .failed(error.localizedDescription)
                case .cancelled:
                    self?.status = .disconnected
                default: break
                }
            }
        }
        connection.start(queue: queue)
    }

    func connect(host: String, port: UInt16, preferences: DisplayPreferences) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
        connect(to: endpoint, preferences: preferences)
    }

    func send(_ message: WireMessage) {
        guard let connection, let data = try? JSONEncoder().encode(message) else { return }
        var packet = data
        packet.append(0x0A)
        connection.send(content: packet, completion: .contentProcessed { _ in })
    }

    func sendText(_ text: String) {
        send(WireMessage(type: "text", text: text))
    }

    func sendPointer(x: Double, y: Double, button: String? = nil) {
        send(WireMessage(type: "pointer", x: x, y: y, button: button))
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.consumeFrames(data) }
            if error != nil || complete {
                DispatchQueue.main.async { self.status = .disconnected }
                return
            }
            self.receive()
        }
    }

    private func consumeFrames(_ data: Data) {
        guard let frame = frameDecoder.append(data) else { return }
        DispatchQueue.main.async { self.latestFrame = frame }
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        frameDecoder.reset()
        latestFrame = nil
        status = .disconnected
    }
}


/// Accepts a Linux-initiated usbmuxd/iproxy connection. No hotspot or IP networking is used.
final class USBDisplayListener: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var isConnected = false
    @Published private(set) var errorMessage: String?
    @Published var latestFrame: Data?
    private let queue = DispatchQueue(label: "PocketDisplay.usb-listener")
    private var listener: NWListener?
    private var connection: NWConnection?
    private let frameDecoder = JPEGFrameDecoder()
    private var preferences = DisplayPreferences()

    func start(preferences: DisplayPreferences) {
        self.preferences = preferences
        guard listener == nil else { return }
        do {
            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.noDelay = true
            let parameters = NWParameters(tls: nil, tcp: tcpOptions)
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: 47833)!)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    self?.isListening = (state == .ready)
                    if case .failed(let error) = state {
                        self?.errorMessage = error.localizedDescription
                    } else if case .waiting(let error) = state {
                        self?.errorMessage = "USB listener is waiting: \(error.localizedDescription)"
                    }
                }
            }
            listener.start(queue: queue)
        } catch {
            DispatchQueue.main.async {
                self.isListening = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        self.connection?.cancel()
        self.connection = connection
        frameDecoder.reset()
        connection.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                self?.isConnected = (state == .ready)
            }
            if state == .ready {
                self?.sendHello()
                self?.receive()
            }
            if case .failed(let error) = state {
                DispatchQueue.main.async {
                    self?.isConnected = false
                    self?.errorMessage = error.localizedDescription
                }
                self?.connection = nil
            }
        }
        connection.start(queue: queue)
    }

    private func sendHello() {
        let message = WireMessage(type: "hello", resolution: preferences.resolution,
            maximumFrameRate: preferences.maximumFrameRate, quality: preferences.quality,
            audioEnabled: preferences.audioEnabled, keyboardEnabled: preferences.keyboardEnabled,
            mouseEnabled: preferences.mouseEnabled)
        guard let data = try? JSONEncoder().encode(message) else { return }
        var packet = data
        packet.append(0x0A)
        connection?.send(content: packet, completion: .contentProcessed { _ in })
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.consumeFrames(data) }
            if error != nil || complete {
                DispatchQueue.main.async { self.isConnected = false }
                return
            }
            self.receive()
        }
    }

    private func consumeFrames(_ data: Data) {
        guard let frame = frameDecoder.append(data) else { return }
        DispatchQueue.main.async { self.latestFrame = frame }
    }

    func send(_ message: WireMessage) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        var packet = data
        packet.append(0x0A)
        connection?.send(content: packet, completion: .contentProcessed { _ in })
    }

    func sendText(_ text: String) { send(WireMessage(type: "text", text: text)) }
    func sendPointer(x: Double, y: Double, button: String? = nil) {
        send(WireMessage(type: "pointer", x: x, y: y, button: button))
    }

    func clearError() { errorMessage = nil }

    func stop() {
        connection?.cancel()
        listener?.cancel()
        connection = nil
        listener = nil
        frameDecoder.reset()
        latestFrame = nil
        isListening = false
        isConnected = false
        errorMessage = nil
    }
}
