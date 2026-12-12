#!/usr/bin/env python3
"""PocketDisplay one-click Linux installer."""
import os
import shutil
import subprocess
import sys
import tkinter as tk
from tkinter import messagebox, ttk
from pathlib import Path

APP_ID = "pocketdisplay"
SOURCE_DIR = Path(__file__).resolve().parent
APP_SOURCE = SOURCE_DIR / "pocketdisplay.py"
ICON_SOURCE = SOURCE_DIR.parent / "images" / "App_Icon.png"
INSTALL_DIR = Path.home() / ".local" / "share" / APP_ID
BIN_DIR = Path.home() / ".local" / "bin"
APPS_DIR = Path.home() / ".local" / "share" / "applications"
ICON_DIR = Path.home() / ".local" / "share" / "icons" / "hicolor" / "256x256" / "apps"


def detect_package_manager():
    if shutil.which("apt-get"):
        return "apt"
    if shutil.which("dnf"):
        return "dnf"
    if shutil.which("pacman"):
        return "pacman"
    if shutil.which("zypper"):
        return "zypper"
    return None


def package_command(manager):
    packages = {
        "apt": ["apt-get", "install", "-y", "python3-tk", "ffmpeg", "xdotool", "avahi-utils", "avahi-daemon"],
        "dnf": ["dnf", "install", "-y", "python3-tkinter", "ffmpeg", "xdotool", "avahi-tools", "avahi"],
        "pacman": ["pacman", "-S", "--needed", "--noconfirm", "tk", "ffmpeg", "xdotool", "avahi"],
        "zypper": ["zypper", "--non-interactive", "install", "python3-tk", "ffmpeg", "xdotool", "avahi-utils", "avahi"],
    }
    base = packages[manager]
    if shutil.which("pkexec"):
        return ["pkexec"] + base
    if shutil.which("sudo"):
        return ["sudo"] + base
    return None


class Installer:
    def __init__(self, root):
        self.root = root
        self.root.title("PocketDisplay Installer")
        self.root.geometry("440x390")
        self.root.resizable(False, False)
        self.manager = detect_package_manager()
        self._ui()

    def _ui(self):
        main = ttk.Frame(self.root, padding=26)
        main.pack(fill="both", expand=True)
        ttk.Label(main, text="PocketDisplay", font=("TkDefaultFont", 22, "bold")).pack(anchor="w")
        ttk.Label(main, text="Set up your Linux computer for wireless display sharing.",
                  wraplength=370, foreground="#777").pack(anchor="w", pady=(5, 22))

        steps = ttk.Frame(main)
        steps.pack(fill="x")
        for title, desc in [
            ("1. Check your system", "Detect your Linux distribution and desktop session."),
            ("2. Install requirements", "Install FFmpeg, input tools, and network discovery."),
            ("3. Add PocketDisplay", "Create the app and launcher in your user account."),
        ]:
            item = ttk.Frame(steps)
            item.pack(fill="x", pady=7)
            ttk.Label(item, text=title, font=("TkDefaultFont", 10, "bold")).pack(anchor="w")
            ttk.Label(item, text=desc, foreground="#777").pack(anchor="w")

        self.status = tk.StringVar(value=self._system_summary())
        ttk.Label(main, textvariable=self.status, wraplength=370, foreground="#777").pack(anchor="w", pady=(14, 4))
        self.progress = ttk.Progressbar(main, mode="indeterminate")
        self.progress.pack(fill="x", pady=(8, 12))
        self.install_button = ttk.Button(main, text="Install PocketDisplay", command=self.install)
        self.install_button.pack(fill="x")
        ttk.Label(main, text="You'll be asked for permission before system packages are installed.",
                  wraplength=370, foreground="#777").pack(anchor="center", pady=(12, 0))

    def _system_summary(self):
        session = "Wayland" if os.environ.get("WAYLAND_DISPLAY") else "X11" if os.environ.get("DISPLAY") else "No graphical session detected"
        distro = self.manager or "Unsupported package manager"
        return f"Detected: {distro} · {session}"

    def install(self):
        if not APP_SOURCE.is_file():
            messagebox.showerror("Installer files missing", "pocketdisplay.py must be next to installer.py in the linux folder.")
            return
        if not self.manager:
            messagebox.showerror("Unsupported Linux distribution",
                                 "This installer supports apt, dnf, pacman, and zypper. You can still install the requirements manually.")
            return
        if os.environ.get("WAYLAND_DISPLAY") and not os.environ.get("DISPLAY"):
            messagebox.showerror("Wayland not supported yet",
                                 "This version captures X11 desktops. Wayland screen capture is not available yet.")
            return
        command = package_command(self.manager)
        if not command:
            messagebox.showerror("Permission helper missing", "Install pkexec or sudo, then run the installer again.")
            return

        self.install_button.configure(state="disabled")
        self.progress.start(10)
        self.status.set("Installing system requirements…")
        self.root.update_idletasks()
        try:
            result = subprocess.run(command, check=False)
            if result.returncode != 0:
                raise RuntimeError("Package installation was cancelled or failed.")
            self.status.set("Adding PocketDisplay to your applications…")
            self.root.update_idletasks()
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
            try:
                subprocess.run(["systemctl", "--user", "enable", "--now", "avahi-daemon"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
            except OSError:
                pass
            self.progress.stop()
            self.status.set("Installation complete.")
            messagebox.showinfo("You're all set", "PocketDisplay is installed. Open it from your applications menu on this computer, then open PocketDisplay on your iPhone.")
            self.install_button.configure(text="Launch PocketDisplay", state="normal", command=self.launch)
        except Exception as error:
            self.progress.stop()
            self.status.set("Installation did not finish.")
            self.install_button.configure(state="normal")
            messagebox.showerror("Installation failed", str(error))

    def launch(self):
        subprocess.Popen([sys.executable, str(INSTALL_DIR / "pocketdisplay.py")], start_new_session=True)
        self.root.destroy()


def main():
    root = tk.Tk()
    Installer(root)
    root.mainloop()


if __name__ == "__main__":
    main()
