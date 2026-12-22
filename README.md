# Kaptur

A Windows 11-style screenshot bar for Linux. Press **Super+Shift+S**, pick what to capture, and it goes to your clipboard, a file, or both.

| | KDE Plasma (Wayland) | XFCE (X11) |
|---|---|---|
| Area, window and full screen | ✔ | ✔ |
| Freeform | ✔ | – |
| Color picker (HEX, RGB, HSL) | ✔ | – |
| Screen freezes while you select | ✔ | – |

Built for Fedora (KDE) and Kali Linux (XFCE). The interface is in Spanish.

## Install

```bash
git clone https://github.com/iAmRarted/Kaptur.git
cd Kaptur
./install-Kaptur.sh
```

Downloaded only the script? Run `bash install-Kaptur.sh` (no `chmod +x` needed).

Run it as your normal user: it detects your desktop and only asks for `sudo` if packages are missing. Add `--dry-run` to see what it would do first, or `--help` for all options.

On KDE, the installer moves Super+Shift+S from Spectacle to Kaptur, and Kaptur stays running in the background so it opens almost instantly.

## Uninstall

```bash
./install-Kaptur.sh --uninstall
```

This also restores your previous shortcut. Add `--purge` to delete your settings too.

## Development

Edit `Kaptur`, not `install-Kaptur.sh`, which is generated from it:

```bash
python3 build-installer.py
python3 -m unittest discover -s tests
```
