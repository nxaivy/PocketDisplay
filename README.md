<img align="left" width="140" src="images/README_header.png" alt="PocketDisplay" />

# PocketDisplay

Use your iPhone as a wireless display and input device for your computer.

PocketDisplay is designed around a native Linux desktop application and a native iOS companion app. The computer shares its display over the local Wi-Fi network, while the iPhone can act as an external screen, keyboard, and mouse.

<br clear="left" />

## Features

### Wireless display

- Automatically discovers compatible computers on the local Wi-Fi network.
- Prompts before connecting; discovery never means automatic connection.
- Supports portrait and landscape orientations.
- Configurable display resolution and refresh-rate limit, up to 120 FPS.
- Adaptive streaming adjusts bitrate to network conditions.
- Low, Balanced, and High quality presets.
- Prioritizes low latency and uses hardware encoding when available, with a software fallback where supported.

### Device management

- Supports multiple iPhones connected to one computer at the same time.
- Each iPhone has independent display and input settings.
- Previously paired computers remain in a Saved Computers list, including while offline.
- Offline computers are shown as unavailable and cannot be connected to.
- Computer names can be customized.
- Manual IP-address connection is available as a fallback to automatic discovery.
- The desktop app can optionally require a password before a device connects.
- Users can disconnect from either the computer or the iPhone.

### Input and audio

- Use the iPhone as a keyboard, mouse, or both at once.
- Audio from the computer can be streamed to one selected iPhone at a time.
- The user can choose which connected iPhone receives audio.

### Notifications

- The Linux desktop app shows a notification when an iPhone connects.
- When the iOS app moves into the background during an active connection, it displays a Live Activity with the connected computer and connection status.
- The Live Activity provides a disconnect action and ends when the connection is terminated.

## Platform support

### Desktop

- Ubuntu
- Fedora
- Debian
- Other Linux distributions with the required dependencies

If required dependencies are missing, the app asks before downloading or installing them. Nothing is installed without the user's permission.

PocketDisplay does not need to launch automatically at system startup; startup launch is not enabled by default.

### iPhone

The companion app is built with SwiftUI and is distributed as an IPA.

### Future platforms

macOS and Windows support are planned.

## Connection and privacy

- Devices are discovered on the local Wi-Fi network.
- Connections are encrypted.
- A computer may optionally require a connection password.
- Discovery and connection approval are separate: users must approve a connection request.
- PocketDisplay is designed for local device-to-device use.

## Bluetooth

Bluetooth display sharing is not part of the current feature scope.

## License

PocketDisplay is licensed under the [MIT License](LICENSE).

The MIT License permits personal and commercial use, modification, and redistribution, provided that the required copyright and license notice is retained.
