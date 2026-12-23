<p align="center">
  <a href="https://macloving.app/apps/farscreen"><img src="docs/icon.png" width="128" height="128" alt="Farscreen app icon"></a>
</p>

<h1 align="center">Farscreen for Mac</h1>

<p align="center"><strong>See and use your other Macs, Windows PCs and Linux computers from this Mac.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/farscreen"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/farscreen">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

A remote desktop app for the Mac: Screen Sharing for Macs, Remote Desktop for Windows PCs and VNC for Linux, in a window or full screen.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Farscreen keeps the computers you reach in one library, each shown with its last screenshot. Double-click one to open it in a window or full screen. Macs use Screen Sharing, Windows PCs use Remote Desktop with Network Level Authentication, and Linux computers use any VNC server.

Typing follows your Mac's keyboard layout, Command can act as Control or the Windows key, and the Session menu sends combinations like Control-Alt-Delete. After sleep or a network drop, Farscreen reconnects on its own, and it warns you whenever a server's certificate changes.

Use it to:

- Use a Windows PC or Linux machine from your Mac without switching keyboards
- Keep every computer you reach in one searchable library
- Pick up where you left off after your Mac sleeps or the Wi-Fi drops
- See a warning when a Windows PC's certificate changes

## Features

- **Three kinds of computer:** Macs through Screen Sharing with your account on that Mac, Windows PCs through Remote Desktop with Network Level Authentication, and Linux computers through a VNC server.
- **A library of computers:** Each computer appears with its last screenshot, in groups you make, with search. Macs and VNC servers on your network can be listed under On this network.
- **Scaling that fits:** Fit to Window, Actual Size with one remote pixel per screen pixel, or Resize Remote to Window. Zoom with a pinch, go full screen, or choose one of the other computer's displays.
- **Keyboard that makes sense:** Characters mode types what your Mac's layout produces, whatever layout the other computer uses. Physical Keys mode sends key positions for games. Command can act as Control or the Windows key.
- **Shortcuts in full screen:** With the option on, ⌘Tab and other shortcuts go to the other computer while you're in full screen. ⌃⌘F always leaves full screen.
- **Clipboard and sound:** Copy text on one computer and paste it on the other, or type the clipboard into a sign-in field. A Windows PC's sound can play on your Mac.
- **Calm reconnects:** After sleep or a network drop, the session dims and reconnects on its own, with a button to try now or stop.
- **Certificates you can check:** The first time you connect to a Windows PC, Farscreen shows its fingerprint. If it changes later, you see a warning and it is never accepted for you. Mac and Linux screen sharing has no such check and isn't encrypted, so use it on a network you trust.

## Install

1. [Download Farscreen](https://macloving.app/download/farscreen) from macloving.app.
2. Open the disk image and drag Farscreen to Applications.
3. Open it. Farscreen checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Windows PCs need Remote Desktop turned on, which needs Windows Pro, Enterprise or Server.
- Linux computers need a VNC server that allows VNC password sign-in.

### Permissions

| Permission | Why |
| --- | --- |
| Local Network | macOS asks the first time you connect to a computer on your network, or when you choose Look on This Network. Optional: you can always type a computer's address. |

## Privacy

- **Network:** Farscreen connects only to the computers you choose, and to macloving.app for updates and when you report a problem.
- **Your data:** Your library, accepted certificate fingerprints and one small screenshot per computer stay on your Mac. Passwords are kept only in your Keychain. Logs never contain addresses, user names, keystrokes or clipboard text.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### What do I need to turn on on the other computer?

On a Mac, Screen Sharing in System Settings, General, Sharing. On Windows, Remote Desktop in Settings, System. On Linux, a VNC server such as TigerVNC or x11vnc.

### Where are my passwords kept?

Only in your Mac's Keychain. Farscreen's library file holds computer names, addresses and options, never passwords.

### Does Farscreen need Accessibility or Screen Recording access?

No. Keys reach the other computer through the session window itself, so Farscreen asks only about the local network.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Farscreen.git
cd Farscreen
open Farscreen.xcodeproj
```

Pick the **Farscreen** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Farscreen/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [BrowserPick](https://github.com/maclovingapp-org/BrowserPick): The right browser for every link.
- [Clonewell](https://github.com/maclovingapp-org/Clonewell): Keeps a complete, verified copy of your Mac on another disk, up to date on a schedule and simple to restore.
- [Crossmount](https://github.com/maclovingapp-org/Crossmount): Read and write Windows and Linux disks on your Mac, right in Finder.
- [Edgehop](https://github.com/maclovingapp-org/Edgehop): Use one keyboard and mouse for your Mac and the PC beside it, moving the pointer across the shared screen edge.

See [all apps](https://macloving.app/apps).

## License

Farscreen is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Farscreen names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
