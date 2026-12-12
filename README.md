# PocketDisplay

Use your iPhone as a wireless display and input device for a Linux computer.

The project contains a SwiftUI iPhone app and a Python desktop companion. The desktop streams its screen over the local network; the iPhone displays it and can send keyboard text and pointer input.

## Current implementation

- Local-network discovery using Bonjour / Avahi (`_pocketdisplay._tcp`, TCP port `47832`).
- Explicit approval prompt on the Linux computer before a phone session starts.
- Live JPEG screen streaming from an X11 desktop to the iPhone.
- iPhone keyboard text and pointer movement/click input.
- Manual IP connection from the iPhone.
- USB tethered networking through the Linux `ipheth` interface, alongside Wi-Fi.
- Multiple phone connections are accepted (each currently starts its own capture process).

## Linux desktop — easy installation

On the Linux computer, open a terminal and run this single command:

```sh
curl -fsSL https://raw.githubusercontent.com/nxaivy/PocketDisplay/main/linux/install.sh | bash
```

It opens a graphical installer, detects apt/dnf/pacman/zypper, asks before installing required system packages, installs PocketDisplay into your user account, and adds it to the applications menu. You only need to do this once. No repository clone or manual dependency hunt is needed.

The installer currently targets X11 sessions. Wayland capture is not implemented.

## Linux desktop

The first desktop implementation targets **X11 sessions** on Ubuntu, Debian, Fedora, and compatible distributions. Wayland portal capture is not implemented yet.

### Requirements

- Python 3 with Tkinter
- FFmpeg
- xdotool
- Avahi tools and a running Avahi daemon
- For USB: the Linux `ipheth` kernel driver, `usbmuxd`, and libimobiledevice utilities

On Debian / Ubuntu:

```sh
sudo apt install python3-tk ffmpeg xdotool avahi-utils avahi-daemon usbmuxd libimobiledevice-utils
sudo systemctl enable --now avahi-daemon
```

On Fedora:

```sh
sudo dnf install python3-tkinter ffmpeg xdotool avahi-tools avahi usbmuxd libimobiledevice
sudo systemctl enable --now avahi-daemon
```

### USB connection

PocketDisplay can use the iPhone's USB-tethered network connection, so the screen stream travels over the cable instead of Wi-Fi. This is USB networking (not a raw USB display protocol).

1. Connect the iPhone to the Linux computer with a data-capable cable and unlock it.
2. On the iPhone, enable **Settings → Personal Hotspot → Allow Others to Join**.
3. Accept **Trust This Computer** if iOS asks.
4. Keep PocketDisplay running. It listens on all network interfaces and continues to advertise its Bonjour service; the iPhone app's normal computer discovery can use the USB network when available.
5. The Linux window shows the USB interface and its address when the `ipheth` link is detected. If automatic discovery does not show the computer, use that address in the iPhone app's manual connection screen.

The Linux kernel's `ipheth` driver provides the USB network interface; `usbmuxd` and libimobiledevice provide iPhone pairing support. USB tethering must be enabled on the phone. Wi-Fi remains available as a fallback. [Linux iPhone tethering notes](https://wiki.archlinux.org/title/IPhone_tethering).

Run the desktop app:

```sh
python3 linux/pocketdisplay.py
```

The app checks for runtime dependencies and asks before attempting installation. Nothing is installed without approval. Keep the app open while connected. If discovery does not work, use the displayed LAN IP or USB tether IP in the iPhone app's manual connection screen.

## iPhone

Open `iOS/PocketDisplay.xcodeproj` in Xcode, build for iOS, and sign the app with your Apple development team. The bundle identifier is `com.nxaivy.pockedisplay`.

The iOS app includes automatic discovery, saved computers, manual IP entry, display preferences, light/dark appearance, a live display view, and a keyboard text-entry sheet.

## Current limitations

This is an early functional MVP, not a production remote-display system:

- Linux screen capture currently supports X11 only; Wayland capture is not implemented.
- Video uses base64-encoded JPEG frames over newline-delimited JSON. This is bandwidth- and CPU-heavy.
- Resolution and quality settings are only partially applied; adaptive bitrate and hardware video encoding are not implemented.
- Audio streaming, desktop notifications, Live Activities, and password pairing are not implemented.
- Transport encryption and certificate authentication are not implemented. Use only on a trusted private LAN; never expose port `47832` to the public internet or send sensitive input through it.
- The desktop app does not launch automatically at startup.

## Protocol

See [docs/transport-protocol.md](docs/transport-protocol.md). Both apps must keep the service name, port, JSON message names, and frame format in sync.

## License

MIT. See [LICENSE](LICENSE).
