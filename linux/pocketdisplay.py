#!/usr/bin/env python3
"""PocketDisplay Linux companion — X11 MVP."""
from __future__ import annotations

import asyncio
import json
import os
import queue
import shutil
import socket
import subprocess
import sys
import threading
import tkinter as tk
from tkinter import messagebox, ttk
from dataclasses import dataclass
from typing import Optional

PORT = 47832
USB_PORT = 47833
SERVICE = "_pocketdisplay._tcp"
APP_NAME = "PocketDisplay"


def package_manager():
    if shutil.which("apt-get"):
        return ["pkexec", "apt-get", "install", "-y", "ffmpeg", "xdotool", "avahi-utils", "avahi-daemon", "usbmuxd", "libusbmuxd-tools"]
    if shutil.which("dnf"):
        return ["pkexec", "dnf", "install", "-y", "ffmpeg", "xdotool", "avahi-tools", "avahi", "usbmuxd", "libusbmuxd"]
    if shutil.which("pacman"):
        return ["pkexec", "pacman", "-S", "--needed", "--noconfirm", "ffmpeg", "xdotool", "avahi", "usbmuxd", "libusbmuxd"]
    if shutil.which("zypper"):
        return ["pkexec", "zypper", "--non-interactive", "install", "ffmpeg", "xdotool", "avahi", "usbmuxd", "libusbmuxd-tools"]
    return None


def missing_dependencies():
    return [name for name, command in (
        ("FFmpeg", "ffmpeg"),
        ("xdotool", "xdotool"),
        ("Avahi publisher", "avahi-publish-service"),
        ("iPhone USB bridge", "iproxy"),
    ) if not shutil.which(command)]


def get_lan_ip():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("192.0.2.1", 9))
        return sock.getsockname()[0]
    except OSError:
        return "Unavailable"
    finally:
        sock.close()


@dataclass
class PendingClient:
    address: str
    event: threading.Event
    approved: bool = False


class PocketDisplayServer:
    def __init__(self, computer_name: str, events: queue.Queue):
        self.computer_name = computer_name
        self.events = events
        self.loop = None
        self.server = None
        self.publisher = None
        self.thread = None
        self.stopping = threading.Event()
        self.pending = {}
        self.clients = set()
        self.usb_proxy = None
        self.usb_thread = None

    def start(self):
        self.thread = threading.Thread(target=self._thread_main, daemon=True)
        self.thread.start()

    def _thread_main(self):
        asyncio.run(self._serve())

    def start_usb(self):
        if not shutil.which("iproxy"):
            self.events.put(("error", "USB support needs iproxy. Reopen the installer to add usbmuxd/libusbmuxd tools."))
            return
        if self.usb_thread and self.usb_thread.is_alive():
            return
        self.usb_thread = threading.Thread(target=self._usb_thread_main, daemon=True)
        self.usb_thread.start()

    def _usb_thread_main(self):
        try:
            self.usb_proxy = subprocess.Popen(
                ["iproxy", str(USB_PORT), str(USB_PORT)],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True
            )
            asyncio.run(self._usb_connect())
        except OSError as error:
            self.events.put(("error", f"Could not start USB bridge: {error}"))
        finally:
            if self.usb_proxy:
                if self.usb_proxy.poll() is None:
                    self.usb_proxy.terminate()
                try:
                    self.usb_proxy.communicate(timeout=1)
                except subprocess.TimeoutExpired:
                    self.usb_proxy.kill()
                    self.usb_proxy.communicate()
                self.usb_proxy = None

    async def _usb_connect(self):
        self.events.put(("status", "Waiting for iPhone USB connection…"))
        deadline = asyncio.get_running_loop().time() + 30
        while asyncio.get_running_loop().time() < deadline:
            if self.stopping.is_set():
                return
            if self.usb_proxy and self.usb_proxy.poll() is not None:
                details = (self.usb_proxy.stdout.read() if self.usb_proxy.stdout else "").strip()
                suffix = f" Details: {details}" if details else ""
                self.events.put(("error", f"iproxy stopped (exit {self.usb_proxy.returncode}). Check that the iPhone is connected, unlocked, and trusted by this computer.{suffix}"))
                return
            try:
                reader, writer = await asyncio.open_connection("127.0.0.1", USB_PORT)
                try:
                    connected = await self._send_session(reader, writer, "iPhone over USB")
                finally:
                    writer.close()
                    await writer.wait_closed()
                if connected:
                    self.events.put(("disconnected", "iPhone over USB"))
                    return
            except (ConnectionError, OSError, asyncio.TimeoutError):
                pass
            await asyncio.sleep(0.5)
        self.events.put(("error", "No iPhone app listener found. Open PocketDisplay's USB screen, then try again."))

    async def _serve(self):
        self.loop = asyncio.get_running_loop()
        self.server = await asyncio.start_server(self._client, "0.0.0.0", PORT)
        publisher = shutil.which("avahi-publish-service")
        if publisher:
            self.publisher = subprocess.Popen(
                [publisher, self.computer_name, SERVICE, str(PORT)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
        self.events.put(("status", f"Listening on port {PORT}"))
        async with self.server:
            await self.server.serve_forever()

    async def _client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
        peer = writer.get_extra_info("peername")
        address = str(peer[0]) if peer else "Unknown device"
        pending = PendingClient(address, threading.Event())
        key = id(writer)
        self.pending[key] = pending
        self.events.put(("request", (key, address)))
        try:
            approved = await asyncio.to_thread(pending.event.wait, 90)
            if not approved or not pending.approved:
                return
            self.clients.add(key)
            self.events.put(("connected", address))
            await self._send_session(reader, writer, address)
        except (ConnectionError, asyncio.CancelledError):
            pass
        finally:
            self.pending.pop(key, None)
            self.clients.discard(key)
            writer.close()
            try:
                await writer.wait_closed()
            except OSError:
                pass
            self.events.put(("disconnected", address))

    async def _run_xdotool(self, *arguments, timeout=3):
        process = await asyncio.create_subprocess_exec(
            "xdotool", *arguments,
            stdout=asyncio.subprocess.DEVNULL,
            stderr=asyncio.subprocess.DEVNULL
        )
        try:
            await asyncio.wait_for(process.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            process.kill()
            await process.wait()

    async def _send_session(self, reader, writer, address):
        try:
            hello = await asyncio.wait_for(reader.readline(), timeout=4)
            prefs = json.loads(hello.decode("utf-8"))
        except (ValueError, UnicodeDecodeError, asyncio.TimeoutError):
            return False
        if prefs.get("type") != "hello":
            return False
        if address == "iPhone over USB":
            self.events.put(("connected", address))

        display = os.environ.get("DISPLAY")
        if not display:
            await self._send_json(writer, {"type": "error", "message": "No X11 display found."})
            return False

        size = self._screen_size()
        fps = max(1, min(int(prefs.get("maximumFrameRate", 30)), 30))
        resolution = prefs.get("resolution", "Auto")
        target = self._target_size(resolution, size)
        quality = {"Low": 12, "Balanced": 8, "High": 5}.get(prefs.get("quality", "Balanced"), 8)
        command = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-f", "x11grab", "-framerate", str(fps), "-video_size", f"{size[0]}x{size[1]}",
            "-i", display, "-vf", f"fps={fps},scale={target[0]}:{target[1]}:force_original_aspect_ratio=decrease",
            "-q:v", str(quality), "-f", "image2pipe", "-vcodec", "mjpeg", "pipe:1"
        ]
        process = await asyncio.create_subprocess_exec(
            *command, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL
        )
        frame_task = asyncio.create_task(self._stream_frames(process, writer))
        try:
            while not reader.at_eof():
                line = await reader.readline()
                if not line:
                    break
                if len(line) > 65536:
                    continue
                try:
                    message = json.loads(line.decode("utf-8"))
                except (ValueError, UnicodeDecodeError):
                    continue
                kind = message.get("type")
                if kind == "text" and prefs.get("keyboardEnabled", True):
                    text = str(message.get("text", ""))[:2000]
                    await self._run_xdotool("type", "--clearmodifiers", "--", text, timeout=5)
                elif kind == "pointer" and prefs.get("mouseEnabled", True):
                    try:
                        x = max(0.0, min(1.0, float(message.get("x", 0))))
                        y = max(0.0, min(1.0, float(message.get("y", 0))))
                    except (TypeError, ValueError):
                        continue
                    px, py = int(x * (size[0] - 1)), int(y * (size[1] - 1))
                    await self._run_xdotool("mousemove", str(px), str(py))
                    button = message.get("button")
                    if button in ("left", "right", "middle"):
                        number = {"left": "1", "middle": "2", "right": "3"}[button]
                        await self._run_xdotool("click", number)
        finally:
            frame_task.cancel()
            process.terminate()
            try:
                await asyncio.wait_for(process.wait(), timeout=2)
            except asyncio.TimeoutError:
                process.kill()
        return True

    async def _stream_frames(self, process, writer):
        buffer = bytearray()
        while True:
            chunk = await process.stdout.read(65536)
            if not chunk:
                return
            buffer.extend(chunk)
            while True:
                start = buffer.find(b"\xff\xd8")
                end = buffer.find(b"\xff\xd9", start + 2) if start >= 0 else -1
                if start < 0:
                    if len(buffer) > 2:
                        del buffer[:-1]
                    break
                if end < 0:
                    if start:
                        del buffer[:start]
                    break
                jpeg = bytes(buffer[start:end + 2])
                del buffer[:end + 2]
                # Drop stale frames rather than queueing latency when the phone is slower.
                if writer.transport.get_write_buffer_size() > 512 * 1024:
                    continue
                try:
                    writer.write(len(jpeg).to_bytes(4, "big") + jpeg)
                    await writer.drain()
                except (ConnectionError, asyncio.CancelledError):
                    return

    async def _send_json(self, writer, value):
        writer.write(json.dumps(value).encode() + b"\n")
        await writer.drain()

    def _screen_size(self):
        try:
            output = subprocess.check_output(["xdpyinfo"], text=True, timeout=3)
            for line in output.splitlines():
                if "dimensions:" in line:
                    dims = line.split("dimensions:", 1)[1].strip().split()[0]
                    width, height = dims.split("x", 1)
                    return int(width), int(height)
        except (OSError, subprocess.SubprocessError, ValueError):
            pass
        return 1280, 720

    def _target_size(self, resolution, source):
        mapping = {
            "1280 × 720": (1280, 720), "1600 × 900": (1600, 900),
            "1920 × 1080": (1920, 1080), "2560 × 1440": (2560, 1440)
        }
        if resolution == "Auto" or resolution not in mapping:
            width, height = source
            scale = min(1.0, 1280 / max(width, 1), 720 / max(height, 1))
            return max(2, int(width * scale) // 2 * 2), max(2, int(height * scale) // 2 * 2)
        return mapping[resolution]

    def approve(self, key, allowed):
        item = self.pending.get(key)
        if item:
            item.approved = allowed
            item.event.set()

    def stop(self):
        self.stopping.set()
        if self.loop and self.server:
            self.loop.call_soon_threadsafe(self.server.close)
        if self.publisher:
            self.publisher.terminate()
        if self.usb_proxy:
            self.usb_proxy.terminate()


class PocketDisplayWindow:
    def __init__(self, root):
        self.root = root
        self.root.title("PocketDisplay")
        self.root.geometry("430x330")
        self.root.minsize(390, 300)
        icon_path = os.path.expanduser("~/.local/share/icons/hicolor/256x256/apps/pocketdisplay.png")
        self.icon_image = None
        if os.path.isfile(icon_path):
            try:
                self.icon_image = tk.PhotoImage(file=icon_path)
                self.root.iconphoto(True, self.icon_image)
            except tk.TclError:
                self.icon_image = None
        self.events = queue.Queue()
        self.server: Optional[PocketDisplayServer] = None
        self.pending_dialogs = {}
        self.name = socket.gethostname()
        self._build()
        self.root.after(100, self._poll_events)
        self.root.protocol("WM_DELETE_WINDOW", self.close)

    def _build(self):
        outer = ttk.Frame(self.root, padding=22)
        outer.pack(fill="both", expand=True)
        ttk.Label(outer, text="PocketDisplay", font=("TkDefaultFont", 20, "bold")).pack(anchor="w")
        ttk.Label(outer, text="Turn this computer into a wireless display source.",
                  foreground="#777").pack(anchor="w", pady=(3, 18))
        ttk.Label(outer, text="Computer name").pack(anchor="w")
        self.name_var = tk.StringVar(value=self.name)
        ttk.Entry(outer, textvariable=self.name_var).pack(fill="x", pady=(5, 14))
        self.status_var = tk.StringVar(value="Not sharing")
        ttk.Label(outer, textvariable=self.status_var).pack(anchor="w", pady=(4, 4))
        self.address_var = tk.StringVar(value=f"Local address: {get_lan_ip()}")
        ttk.Label(outer, textvariable=self.address_var, foreground="#777").pack(anchor="w")
        self.start_button = ttk.Button(outer, text="Start sharing", command=self.start)
        self.start_button.pack(fill="x", pady=(20, 8))
        self.usb_button = ttk.Button(outer, text="Connect iPhone by USB", command=self.connect_usb)
        self.usb_button.pack(fill="x", pady=(0, 8))
        ttk.Label(outer, text="Keep this window open while using PocketDisplay.",
                  foreground="#777", wraplength=360).pack(anchor="w")

    def start(self):
        missing = missing_dependencies()
        if missing:
            answer = messagebox.askyesno(
                "Dependencies required",
                "PocketDisplay needs these packages:\n\n" + "\n".join("• " + item for item in missing) +
                "\n\nWould you like to install them now? Your system will ask for administrator permission."
            )
            if not answer:
                return
            command = package_manager()
            if not command or not shutil.which("pkexec"):
                messagebox.showerror("Can't install automatically",
                                     "Install FFmpeg, xdotool, Avahi tools, and the Avahi daemon with your distribution's package manager, then reopen PocketDisplay.")
                return
            try:
                result = subprocess.run(command, check=False)
                if result.returncode != 0:
                    messagebox.showerror("Installation failed", "The package manager could not install the required dependencies.")
                    return
            except OSError as error:
                messagebox.showerror("Installation failed", str(error))
                return
            remaining = missing_dependencies()
            if remaining:
                messagebox.showerror("Still missing", "Please install: " + ", ".join(remaining))
                return

        if os.environ.get("WAYLAND_DISPLAY") and not os.environ.get("DISPLAY"):
            messagebox.showerror("Wayland session",
                                 "This first desktop build captures X11 sessions. Wayland screen capture needs the desktop portal and will be added separately.")
            return
        self.server = PocketDisplayServer(self.name_var.get().strip() or self.name, self.events)
        self.server.start()
        self.start_button.configure(state="disabled")
        self.status_var.set("Starting…")

    def connect_usb(self):
        if not self.server:
            self.server = PocketDisplayServer(self.name_var.get().strip() or self.name, self.events)
        self.server.start_usb()
        self.status_var.set("Starting USB bridge…")

    def _poll_events(self):
        try:
            while True:
                kind, payload = self.events.get_nowait()
                if kind == "status":
                    self.status_var.set(payload)
                elif kind == "request":
                    key, address = payload
                    self._ask_connection(key, address)
                elif kind == "connected":
                    self.status_var.set(f"Connected: {payload}")
                elif kind == "disconnected":
                    if self.server:
                        self.status_var.set(f"Listening on port {PORT}")
                elif kind == "error":
                    messagebox.showerror("PocketDisplay", payload)
        except queue.Empty:
            pass
        self.root.after(100, self._poll_events)

    def _ask_connection(self, key, address):
        allowed = messagebox.askyesno("Connection request",
                                      f"Allow the iPhone at {address} to view and control this computer?")
        if self.server:
            self.server.approve(key, allowed)

    def close(self):
        if self.server:
            self.server.stop()
        self.root.destroy()


def main():
    if sys.platform != "linux":
        raise SystemExit("PocketDisplay desktop currently supports Linux.")
    root = tk.Tk()
    PocketDisplayWindow(root)
    root.mainloop()


if __name__ == "__main__":
    main()
