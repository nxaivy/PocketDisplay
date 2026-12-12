# PocketDisplay transport protocol

This document defines the current client/server contract for the iOS and Linux applications.

## Discovery

The Linux desktop advertises a Bonjour-compatible service through Avahi:

- Service type: `_pocketdisplay._tcp`
- Default TCP port: `47832`
- Instance name: the user-configured computer name

The iOS client browses for this service. Discovery never initiates a connection by itself; the user chooses a computer. The desktop then asks the user to approve the incoming connection.

## Control messages

Control messages are UTF-8 JSON objects terminated by a single LF byte. Each message is one line. The first client message is:

```json
{
  "type": "hello",
  "resolution": "Auto",
  "maximumFrameRate": 60,
  "quality": "Balanced",
  "audioEnabled": true,
  "keyboardEnabled": true,
  "mouseEnabled": true
}
```

Supported client-to-desktop messages:

- `hello`: negotiate display and input preferences.
- `text`: deliver text from the iPhone keyboard; includes `text`.
- `pointer`: deliver normalized pointer coordinates; includes `x` and `y` from 0.0 to 1.0. Optional `button` may be `left`, `middle`, or `right`.

The desktop validates message types and bounds text and pointer values. Network input is never executed as a shell command; text is passed as a distinct argument to the desktop input utility.

## Display frames

Display frames are sent as binary packets, not JSON/Base64. Each packet contains:

1. A 4-byte unsigned big-endian JPEG payload length.
2. Exactly that many JPEG bytes.

The receiver must accept partial TCP reads and may receive multiple packets in one read. When behind, the receiver should discard older complete frames and present the newest complete frame. The sender bounds its socket queue and drops frames rather than allowing seconds of stale display data to accumulate.

Resolution `Auto` means the full X11 desktop at native dimensions. The sender supports requested frame rates up to 60 FPS; actual throughput depends on capture, JPEG encoding, network or USB bandwidth, and the receiving device.

## Security status

The current MVP does **not** provide transport encryption, certificate pinning, or password authentication. The desktop asks for local approval, but that is not a substitute for authenticated transport. Use only on a trusted private LAN. Do not expose TCP port `47832` to the public internet or use this build for sensitive sessions.

Before production release, add authenticated TLS, explicit device pairing, optional password verification, and replay-resistant session setup.

## Platform status

- iOS: SwiftUI client, Bonjour discovery, JSON control messages, JPEG frame receiver.
- Linux: Python desktop companion for X11 screen capture, Avahi advertisement, and xdotool-based text/pointer input.
- Wayland capture, audio, and efficient hardware video transport are not implemented yet.
