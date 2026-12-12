#!/usr/bin/env bash
set -euo pipefail

REPO="https://raw.githubusercontent.com/nxaivy/PocketDisplay/main"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/pocketdisplay-installer"
mkdir -p "$CACHE_DIR"

if ! python3 -c 'import tkinter' >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    MANAGER=(apt-get install -y python3-tk)
  elif command -v dnf >/dev/null 2>&1; then
    MANAGER=(dnf install -y python3-tkinter)
  elif command -v pacman >/dev/null 2>&1; then
    MANAGER=(pacman -S --needed --noconfirm tk)
  elif command -v zypper >/dev/null 2>&1; then
    MANAGER=(zypper --non-interactive install python3-tk)
  else
    echo "Could not identify your package manager. Install Python 3 Tkinter and rerun."
    exit 1
  fi

  if command -v pkexec >/dev/null 2>&1; then
    pkexec "${MANAGER[@]}"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "${MANAGER[@]}"
  else
    echo "Install pkexec or sudo to install Python Tkinter."
    exit 1
  fi
fi

command -v curl >/dev/null 2>&1 || { echo "curl is required to download the installer."; exit 1; }
curl -fsSL "$REPO/linux/installer.py" -o "$CACHE_DIR/installer.py"
curl -fsSL "$REPO/linux/pocketdisplay.py" -o "$CACHE_DIR/pocketdisplay.py"
mkdir -p "$CACHE_DIR/images"
curl -fsSL "$REPO/images/App_Icon.png" -o "$CACHE_DIR/images/App_Icon.png"
python3 "$CACHE_DIR/installer.py"
