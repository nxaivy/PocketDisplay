#!/usr/bin/env python3
"""PocketDisplay one-click Linux installer with responsive progress reporting."""
import os
import queue
import re
import shutil
import subprocess
import sys
import threading
import time
import tkinter as tk
from tkinter import messagebox, ttk
from pathlib import Path

APP_ID = "pocketdisplay"
SOURCE_DIR = Path(__file__).resolve().parent
APP_SOURCE = SOURCE_DIR / "pocketdisplay.py"
ICON_SOURCE = SOURCE_DIR.parent / "images" / "App_Icon.png"
INSTALL_DIR = Path.home() / ".local" / "share" / APP_ID
APPS_DIR = Path.home() / ".local" / "share" / "applications"
ICON_DIR = Path.home() / ".local" / "share" / "icons" / "hicolor" / "256x256" / "apps"

BG = "#10151c"
PANEL = "#19222c"
PANEL_ALT = "#202c38"
TEXT = "#f2f6fa"
MUTED = "#9aaaba"
GREEN = "#43d99a"
BLUE = "#69aafc"
WARNING = "#f2bd62"
RED = "#ff7777"


def detect_package_manager():
    for command, manager in (("apt-get", "apt"), ("dnf", "dnf"),
                             ("pacman", "pacman"), ("zypper", "zypper")):
        if shutil.which(command):
            return manager
    return None


def package_command(manager):
    packages = {
        "apt": ["apt-get", "install", "-y", "python3-tk", "ffmpeg", "xdotool", "avahi-utils", "avahi-daemon", "usbmuxd", "libimobiledevice-utils"],
        "dnf": ["dnf", "install", "-y", "python3-tkinter", "ffmpeg", "xdotool", "avahi-tools", "avahi", "usbmuxd", "libimobiledevice"],
        "pacman": ["pacman", "-S", "--needed", "--noconfirm", "tk", "ffmpeg", "xdotool", "avahi", "usbmuxd", "libimobiledevice"],
        "zypper": ["zypper", "--non-interactive", "install", "python3-tk", "ffmpeg", "xdotool", "avahi-utils", "avahi", "usbmuxd", "libimobiledevice"],
    }
    if manager not in packages:
        return None
    if shutil.which("pkexec"):
        return ["pkexec"] + packages[manager]
    if shutil.which("sudo"):
        return ["sudo"] + packages[manager]
    return None


class Installer:
    STALL_SECONDS = 75

    def __init__(self, root):
        self.root = root
        self.manager = detect_package_manager()
        self.events = queue.Queue()
        self.installing = False
        self.last_output_at = None
        self.started_at = None
        self.stall_warning_shown = False
        self.current_percent = 0
        self.root.title("PocketDisplay")
        self.root.geometry("520x540")
        self.root.minsize(480, 520)
        self.root.configure(bg=BG)
        self.root.protocol("WM_DELETE_WINDOW", self.close)
        self._setup_styles()
        self._build_ui()
        self.root.after(150, self._poll_events)
        self.root.after(1000, self._check_stall)

    def _setup_styles(self):
        style = ttk.Style()
        style.theme_use("clam")
        style.configure("TFrame", background=BG)
        style.configure("Panel.TFrame", background=PANEL)
        style.configure("TLabel", background=BG, foreground=TEXT, font=("TkDefaultFont", 10))
        style.configure("Muted.TLabel", background=BG, foreground=MUTED, font=("TkDefaultFont", 9))
        style.configure("Panel.TLabel", background=PANEL, foreground=TEXT, font=("TkDefaultFont", 10))
        style.configure("PanelMuted.TLabel", background=PANEL, foreground=MUTED, font=("TkDefaultFont", 9))
        style.configure("Title.TLabel", background=BG, foreground=TEXT, font=("TkDefaultFont", 25, "bold"))
        style.configure("StepTitle.TLabel", background=PANEL, foreground=TEXT, font=("TkDefaultFont", 10, "bold"))
        style.configure("TProgressbar", troughcolor=PANEL_ALT, background=GREEN,
                        bordercolor=PANEL_ALT, lightcolor=GREEN, darkcolor=GREEN, thickness=10)
        style.configure("Accent.TButton", font=("TkDefaultFont", 10, "bold"),
                        padding=(14, 11), background=GREEN, foreground="#092017")
        style.map("Accent.TButton", background=[("disabled", "#52665d"), ("active", "#69e5ad")],
                  foreground=[("disabled", "#c3d0ca")])

    def _build_ui(self):
        outer = ttk.Frame(self.root, padding=(28, 24))
        outer.pack(fill="both", expand=True)

        ttk.Label(outer, text="PocketDisplay", style="Title.TLabel").pack(anchor="w")
        ttk.Label(outer, text="Turn your Linux computer into a wireless display.",
                  style="Muted.TLabel").pack(anchor="w", pady=(5, 20))

        system = ttk.Frame(outer, style="Panel.TFrame", padding=(16, 13))
        system.pack(fill="x", pady=(0, 14))
        ttk.Label(system, text="SYSTEM CHECK", style="PanelMuted.TLabel").pack(anchor="w")
        session = "Wayland" if os.environ.get("WAYLAND_DISPLAY") else "X11" if os.environ.get("DISPLAY") else "No desktop session"
        distro = self.manager or "Unsupported package manager"
        ttk.Label(system, text=f"{distro.upper()}  ·  {session}", style="Panel.TLabel",
                  font=("TkDefaultFont", 11, "bold")).pack(anchor="w", pady=(5, 0))

        steps = ttk.Frame(outer, style="Panel.TFrame", padding=(16, 14))
        steps.pack(fill="x", pady=(0, 14))
        ttk.Label(steps, text="INSTALLATION", style="PanelMuted.TLabel").pack(anchor="w", pady=(0, 8))
        self.step_labels = []
        for number, (title, detail) in enumerate((
            ("Check your system", "Verify Linux and desktop compatibility"),
            ("Install requirements", "Screen capture, discovery and iPhone USB networking"),
            ("Add PocketDisplay", "Create the app and applications-menu shortcut"),
        ), start=1):
            line = ttk.Frame(steps, style="Panel.TFrame")
            line.pack(fill="x", pady=6)
            marker = tk.Label(line, text=str(number), bg=PANEL_ALT, fg=MUTED,
                              font=("TkDefaultFont", 9, "bold"), width=3, height=1, pady=5)
            marker.pack(side="left", padx=(0, 11))
            words = ttk.Frame(line, style="Panel.TFrame")
            words.pack(side="left", fill="x", expand=True)
            ttk.Label(words, text=title, style="StepTitle.TLabel").pack(anchor="w")
            ttk.Label(words, text=detail, style="PanelMuted.TLabel").pack(anchor="w", pady=(2, 0))
            self.step_labels.append((marker, title))

        progress_card = ttk.Frame(outer, style="Panel.TFrame", padding=(16, 15))
        progress_card.pack(fill="x", pady=(0, 14))
        header = ttk.Frame(progress_card, style="Panel.TFrame")
        header.pack(fill="x")
        self.status_var = tk.StringVar(value="Ready to install")
        self.percent_var = tk.StringVar(value="0%")
        ttk.Label(header, textvariable=self.status_var, style="Panel.TLabel",
                  font=("TkDefaultFont", 10, "bold")).pack(side="left")
        ttk.Label(header, textvariable=self.percent_var, style="Panel.TLabel",
                  foreground=GREEN, font=("TkDefaultFont", 11, "bold")).pack(side="right")
        self.progress = ttk.Progressbar(progress_card, mode="determinate", maximum=100, value=0)
        self.progress.pack(fill="x", pady=(12, 9))
        self.detail_var = tk.StringVar(value="Ready when you are.")
        self.detail_label = tk.Label(progress_card, textvariable=self.detail_var, bg=PANEL,
                                      fg=MUTED, font=("TkDefaultFont", 9), anchor="w",
                                      justify="left", wraplength=420)
        self.detail_label.pack(fill="x")
        self.time_var = tk.StringVar(value="")
        ttk.Label(progress_card, textvariable=self.time_var, style="PanelMuted.TLabel").pack(anchor="w", pady=(8, 0))

        self.install_button = ttk.Button(outer, text="Install PocketDisplay",
                                         style="Accent.TButton", command=self.install)
        self.install_button.pack(fill="x", pady=(2, 10))
        ttk.Label(outer, text="You'll be asked to approve system package installation.",
                  style="Muted.TLabel").pack(anchor="center")

    def _set_progress(self, value, status=None, detail=None):
        value = max(self.current_percent, min(100, int(value)))
        self.current_percent = value
        self.progress["value"] = value
        self.percent_var.set(f"{value}%")
        if status is not None:
            self.status_var.set(status)
        if detail is not None:
            self.detail_var.set(detail)

    def _mark_step(self, active):
        for index, (marker, _) in enumerate(self.step_labels, start=1):
            if index < active:
                marker.configure(text="✓", bg="#214b3a", fg=GREEN)
            elif index == active:
                marker.configure(bg="#244b70", fg=BLUE)
            else:
                marker.configure(bg=PANEL_ALT, fg=MUTED)

    def install(self):
        if self.installing:
            return
        if not APP_SOURCE.is_file():
            messagebox.showerror("Installer files missing", "pocketdisplay.py must be next to installer.py in the linux folder.")
            return
        if not self.manager:
            messagebox.showerror("Unsupported Linux distribution",
                                  "This installer supports apt, dnf, pacman and zypper.")
            return
        if os.environ.get("WAYLAND_DISPLAY") and not os.environ.get("DISPLAY"):
            messagebox.showerror("Wayland not supported yet",
                                 "This version captures X11 desktops. Wayland screen capture is not available yet.")
            return
        command = package_command(self.manager)
        if not command:
            messagebox.showerror("Permission helper missing", "Install pkexec or sudo, then run the installer again.")
            return

        self.installing = True
        self.started_at = time.monotonic()
        self.last_output_at = self.started_at
        self.stall_warning_shown = False
        self.current_percent = 0
        self._mark_step(2)
        self._set_progress(8, "Preparing installation", "Requesting permission and checking required packages…")
        self.install_button.configure(state="disabled")
        threading.Thread(target=self._install_worker, args=(command,), daemon=True).start()

    def _install_worker(self, command):
        try:
            self.events.put(("progress", 12, "Checking packages", "The package manager is preparing the install…"))
            full_command = command + ["-o", "Dpkg::Status-Fd=1"] if self.manager == "apt" else command
            process = subprocess.Popen(full_command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                       text=True, bufsize=1)
            for raw_line in iter(process.stdout.readline, ""):
                line = raw_line.strip()
                if not line:
                    continue
                match = re.search(r"pmstatus:[^:]+:([0-9]+(?:\.[0-9]+)?):(.*)", line)
                if match:
                    package_percent = float(match.group(1))
                    overall = 18 + package_percent * 0.74
                    self.events.put(("progress", overall, "Installing packages",
                                     match.group(2).strip() or "Configuring system packages…"))
                elif line.startswith(("Get:", "Hit:", "Ign:")):
                    self.events.put(("activity", line))
                elif any(word in line.lower() for word in ("reading package", "building dependency", "unpacking ", "setting up ")):
                    self.events.put(("activity", line))
            return_code = process.wait()
            if return_code != 0:
                raise RuntimeError("Package installation was cancelled or failed. Check the terminal output for details.")
            self.events.put(("progress", 94, "Finishing setup", "Creating the PocketDisplay app and launcher…"))
            self._create_app_files()
            self.events.put(("complete",))
        except Exception as error:
            self.events.put(("error", str(error)))

    def _create_app_files(self):
        INSTALL_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copy2(APP_SOURCE, INSTALL_DIR / "pocketdisplay.py")
        if ICON_SOURCE.is_file():
            ICON_DIR.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ICON_SOURCE, ICON_DIR / "pocketdisplay.png")
            icon = str(ICON_DIR / "pocketdisplay.png")
        else:
            icon = "video-display"
        APPS_DIR.mkdir(parents=True, exist_ok=True)
        desktop = APPS_DIR / "pocketdisplay.desktop"
        desktop.write_text(
            "[Desktop Entry]\n"
            "Type=Application\n"
            "Name=PocketDisplay\n"
            "Comment=Use this computer as a wireless display source\n"
            f"Exec={sys.executable} {INSTALL_DIR / 'pocketdisplay.py'}\n"
            f"Icon={icon}\n"
            "Terminal=false\n"
            "Categories=Network;Utility;\n"
        )

    def _poll_events(self):
        try:
            while True:
                event = self.events.get_nowait()
                kind = event[0]
                if kind == "progress":
                    _, percent, status, detail = event
                    self.last_output_at = time.monotonic()
                    self.stall_warning_shown = False
                    self._set_progress(percent, status, detail)
                elif kind == "activity":
                    self.last_output_at = time.monotonic()
                    self.stall_warning_shown = False
                elif kind == "complete":
                    self.installing = False
                    self._mark_step(4)
                    self._set_progress(100, "Installation complete", "PocketDisplay is ready. Open it from your applications menu.")
                    self.time_var.set(self._elapsed_text())
                    self.install_button.configure(text="Launch PocketDisplay", state="normal", command=self.launch)
                    messagebox.showinfo("PocketDisplay is ready",
                                        "Installation finished. Open PocketDisplay from your applications menu, then launch the iPhone app.")
                elif kind == "error":
                    self.installing = False
                    self.status_var.set("Installation failed")
                    self.detail_var.set(event[1])
                    self.detail_label.configure(fg=RED)
                    self.install_button.configure(state="normal")
                    messagebox.showerror("Installation failed", event[1])
        except queue.Empty:
            pass
        self.root.after(150, self._poll_events)

    def _check_stall(self):
        if self.installing and self.last_output_at is not None:
            quiet_for = time.monotonic() - self.last_output_at
            if quiet_for >= self.STALL_SECONDS and not self.stall_warning_shown:
                self.stall_warning_shown = True
                self.status_var.set("Taking longer than expected")
                self.detail_var.set(
                    f"No package-manager output for {int(quiet_for)} seconds. It may still be working; "
                    "check the terminal before interrupting it."
                )
                self.detail_label.configure(fg=WARNING)
            if self.started_at is not None:
                self.time_var.set(f"Elapsed: {self._elapsed_text()}")
        self.root.after(1000, self._check_stall)

    def _elapsed_text(self):
        if self.started_at is None:
            return "0:00"
        seconds = int(time.monotonic() - self.started_at)
        return f"{seconds // 60}:{seconds % 60:02d}"

    def launch(self):
        subprocess.Popen([sys.executable, str(INSTALL_DIR / "pocketdisplay.py")],
                         start_new_session=True)
        self.root.destroy()

    def close(self):
        if self.installing:
            if not messagebox.askyesno("Installation is running",
                                       "Closing this window won't safely cancel the package manager. Close anyway?"):
                return
        self.root.destroy()


def main():
    root = tk.Tk()
    Installer(root)
    root.mainloop()


if __name__ == "__main__":
    main()
