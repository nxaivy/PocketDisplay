# PocketDisplay

Use your iPhone as a wireless display and input device for a Linux computer.

The project contains a SwiftUI iPhone app and a Python desktop companion. The desktop streams its screen over the local network; the iPhone displays it and can send keyboard text and pointer input.

## Website

Product website: https://nxaivy.github.io/PocketDisplay/

The site is published from `docs/` with the GitHub Pages workflow in `.github/workflows/pages.yml`.

## Current implementation

- Local-network discovery using Bonjour / Avahi (`_pocketdisplay._tcp`, TCP port `47832`).
- Explicit approval prompt on the Linux computer before a phone session starts.
- Live JPEG screen streaming from an X11 desktop to the iPhone, with a centered 16:9 capture.
- Optional experimental 1280 × 720 secondary X11 monitor, extending the desktop framebuffer to the right of the existing screen.
- iPhone keyboard text and pointer movement/click input.
- Manual IP connection from the iPhone.
- Direct USB display transport through Apple usbmuxd (no hotspot, Wi-Fi, or mobile data): the iPhone app listens on TCP port `47833`; Linux uses `iproxy` to forward the cable connection.
- Multiple phone connections are accepted (each currently starts its own capture process).

## Linux desktop — easy installation

On the Linux computer, open a terminal and run this single command:

```sh
curl -fsSL https://raw.githubusercontent.com/nxaivy/PocketDisplay/main/linux/install.sh | bash
```

It opens a graphical installer, detects apt/dnf/pacman/zypper, asks before installing required system packages, installs PocketDisplay into your user account, and adds it to the applications menu. You only need to do this once. No repository clone or manual dependency hunt is needed.

The installer currently targets X11 sessions. Wayland capture is not implemented.

## Linux desktop

The first desktop implementation targets **X11 sessions** on Ubuntu, Debian, Fedora, and compatible distributions. Wayland portal capture is not implemented yet. Choose **Mirror** to stream the centered 16:9 crop of the current desktop, or **Secondary display** to create a virtual 1280 × 720 X11 monitor to the right of the existing desktop.

### Requirements

- Python 3 with Tkinter
- FFmpeg
- xdotool
- Avahi tools and a running Avahi daemon

On Debian / Ubuntu:

```sh
sudo apt install python3-tk ffmpeg xdotool avahi-utils avahi-daemon usbmuxd libusbmuxd-tools
sudo systemctl enable --now avahi-daemon
```

On Fedora:

```sh
sudo dnf install python3-tkinter ffmpeg xdotool avahi-tools avahi
sudo systemctl enable --now avahi-daemon
```

Run the desktop app:

```sh
python3 linux/pocketdisplay.py
```

The app checks for runtime dependencies and asks before attempting installation. Nothing is installed without approval. Keep the app open while connected. If discovery does not work, confirm both devices are on the same Wi-Fi network and use the computer's LAN IP in the iPhone app.

## Direct USB connection (no internet required)

1. Install/update the Linux companion so `usbmuxd` and `iproxy` are installed.
2. Connect the iPhone to Linux with a data-capable USB cable and unlock it.
3. Open PocketDisplay on the iPhone and choose **Connect by USB**. Leave that screen open.
4. In the Linux companion, choose **Connect iPhone by USB**.
5. Accept the iPhone trust prompt if iOS displays one.

Linux starts `iproxy` to forward the USB-muxed device port to the iPhone app listener. This is direct USB transport and does not use Personal Hotspot or cellular data. The iPhone app must remain in the foreground during the session.

## iPhone

Open `iOS/PocketDisplay.xcodeproj` in Xcode, build for iOS, and sign the app with your Apple development team. The bundle identifier is `com.nxaivy.pockedisplay`.

The iOS app includes automatic discovery, saved computers, manual IP entry, display preferences, light/dark appearance, a live display view, and a keyboard text-entry sheet.

## Current limitations

This is an early functional MVP, not a production remote-display system:

- Linux screen capture currently supports X11 only; Wayland capture is not implemented.
- Video frames use binary length-prefixed JPEG packets, with stale frames dropped under backpressure to reduce latency. Adaptive bitrate and hardware video encoding are not implemented.
- Secondary display mode depends on X11 RandR monitor support and may not be recognized by every window manager. It is experimental; stop PocketDisplay to restore the original framebuffer size.
- Audio streaming, desktop notifications, Live Activities, and password pairing are not implemented.
- Transport encryption and certificate authentication are not implemented. Use only on a trusted private LAN; never expose port `47832` to the public internet or send sensitive input through it.
- The desktop app does not launch automatically at startup.

## Protocol

See [docs/transport-protocol.md](docs/transport-protocol.md). Both apps must keep the service name, port, JSON message names, and frame format in sync.

## License

MIT. See [LICENSE](LICENSE).
