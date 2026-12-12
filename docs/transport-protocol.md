# PocketDisplay transport protocol

This document defines the initial client/server contract for the native iOS and Linux applications.

## Discovery

The desktop app advertises a Bonjour service on the local network:

- Service type: `_pocketdisplay._tcp`
- Default TCP port: `47832`
- Instance name: the user-configured computer name

The iOS client browses for this service. Discovery never initiates a connection by itself; the user chooses a computer.

## Control messages

Control messages are UTF-8 JSON objects terminated by a single LF byte. Each message is one line. The initial client message is:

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
- `pointer`: deliver normalized pointer coordinates; includes `x` and `y` from 0.0 to 1.0. Optional `button` identifies a mouse button action.

The desktop must validate every message and must not treat network input as a trusted shell command.

## Display frames

The initial iOS receiver accepts a JSON line with:

```json
{ "type": "frame", "jpeg": "<base64-encoded JPEG data>" }
```

This is an interoperability baseline, not the final high-efficiency video transport. Base64 JPEG frames add substantial bandwidth and CPU overhead. A later protocol revision should replace this with length-prefixed binary frame packets and negotiated hardware video codecs.

## Security requirements

The current iOS implementation is an early client foundation. It does **not yet provide transport encryption, certificate pinning, or password authentication**. Do not expose the desktop listener to the public internet or use it for sensitive sessions. Before a production release, the client and desktop app must add authenticated TLS, explicit pairing, optional computer password verification, and replay-resistant session setup.

## Compatibility

The service type, port, message names, field names, and frame format must match on both platforms. Protocol changes should be documented here and implemented on both clients before release.
