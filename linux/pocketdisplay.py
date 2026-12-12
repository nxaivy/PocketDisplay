#!/usr/bin/env python3
"""PocketDisplay Linux companion — X11 MVP."""
from __future__ import annotations

import asyncio
import base64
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
SERVICE = "_pocketdisplay._tcp"
APP_NAME = "PocketDisplay"


def package_manager():
    if shutil.which("apt-get"):
        return ["pkexec", "apt-get", "install", "-y", "ffmpeg", "xdotool", "avahi-utils", "avahi-daemon"]
    if shutil.which("dnf"):
        return ["pkexec", "dnf", "install", "-y", "ffmpeg", "xdotool", "avahi-tools", "avahi"]
    if shutil.which("pacman"):
        return ["pkexec", "pacman", "-S", "--needed", "--noconfirm", "ffmpeg", "xdotool", "avahi"]
    if shutil.which("zypper"):
        return ["pkexec", "zypper", "--non-interactive", "install", "ffmpeg", "xdotool", "avahi"]
    return None


def missing_dependencies():
    return [name for name, command in (
        ("FFmpeg", "ffmpeg"),
        ("xdotool", "xdotool"),
        ("Avahi publisher", "avahi-publish-service"),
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


def get_usb_tether_info():
    """Return the IPv4 address of an iPhone USB-tethered ipheth interface."""
    if not shutil.which("ip"):
        return None
    try:
        for interface in os.listdir("/sys/class/net"):
            driver_path = f"/sys/class/net/{interface}/device/driver"
            if os.path.basename(os.path.realpath(driver_path)) != "ipheth":
                continue
            output = subprocess.check_output(
                ["ip", "-o", "-4", "addr", "show", "dev", interface],
                text=True, timeout=2
            )
            for field in output.split():
                if "/" in field and field.count(".") == 3:
                    return interface, field.split("/", 1)[0]
    except (OSError, subprocess.SubprocessError):
        pass
    return None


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

    def start(self):
        self.thread = threading.Thread(target=self._thread_main, daemon=True)
        self.thread.start()

    def _thread_main(self):
        asyncio.run(self._serve())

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

    async def _send_session(self, reader, writer, address):
        hello = await asyncio.wait_for(reader.readline(), timeout=15)
        try:
            prefs = json.loads(hello.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return
        if prefs.get("type") != "hello":
            return

        display = os.environ.get("DISPLAY")
        if not display:
            await self._send_json(writer, {"type": "error", "message": "No X11 display found."})
            return

        size = self._screen_size()
        fps = max(1, min(int(prefs.get("maximumFrameRate", 30)), 60))
        resolution = prefs.get("resolution", "Auto")
        target = self._target_size(resolution, size)
        command = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-f", "x11grab", "-framerate", str(fps), "-video_size", f"{size[0]}x{size[1]}",
            "-i", display, "-vf", f"scale={target[0]}:{target[1]}:force_original_aspect_ratio=decrease",
            "-q:v", "7", "-f", "image2pipe", "-vcodec", "mjpeg", "pipe:1"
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
                    subprocess.run(["xdotool", "type", "--clearmodifiers", "--", text],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                elif kind == "pointer" and prefs.get("mouseEnabled", True):
                    try:
                        x = max(0.0, min(1.0, float(message.get("x", 0))))
                        y = max(0.0, min(1.0, float(message.get("y", 0))))
                    except (TypeError, ValueError):
                        continue
                    px, py = int(x * (size[0] - 1)), int(y * (size[1] - 1))
                    subprocess.run(["xdotool", "mousemove", str(px), str(py)],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
                    button = message.get("button")
                    if button in ("left", "right", "middle"):
                        number = {"left": "1", "middle": "2", "right": "3"}[button]
                        subprocess.run(["xdotool", "click", number],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
        finally:
            frame_task.cancel()
            process.terminate()
            try:
                await asyncio.wait_for(process.wait(), timeout=2)
            except asyncio.TimeoutError:
                process.kill()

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
                encoded = base64.b64encode(jpeg).decode("ascii")
                packet = json.dumps({"type": "frame", "jpeg": encoded}, separators=(",", ":")).encode() + b"\n"
                try:
                    writer.write(packet)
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
            return source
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


class PocketDisplayWindow:
    def __init__(self, root):
        self.root = root
        self.root.title("PocketDisplay")
        self.root.geometry("430x330")
        self.root.minsize(390, 300)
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
        self.usb_var = tk.StringVar(value="USB connection: checking…")
        ttk.Label(outer, textvariable=self.usb_var, foreground="#269b70").pack(anchor="w", pady=(4, 0))
        self._refresh_usb_status()
        self.start_button = ttk.Button(outer, text="Start sharing", command=self.start)
        self.start_button.pack(fill="x", pady=(20, 8))
        ttk.Label(outer, text="Keep this window open while using PocketDisplay.",
                  foreground="#777", wraplength=360).pack(anchor="w")

    def _refresh_usb_status(self):
        tether = get_usb_tether_info()
        if tether:
            interface, address = tether
            self.usb_var.set(f"USB tether detected · {interface} · {address}")
        else:
            self.usb_var.set("USB: connect iPhone + enable Personal Hotspot")
        self.root.after(2000, self._refresh_usb_status)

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
