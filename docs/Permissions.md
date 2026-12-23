# Farscreen permissions

Farscreen is sandboxed. It asks for nothing beyond the network, and macOS asks the person only once, for the local
network, when it first matters.

| Capability | Mechanism | Entitlement / key | When it's used |
|---|---|---|---|
| Connect to computers the person chooses (VNC, RDP) | App Sandbox network client | `com.apple.security.network.client` | Only when a session window opens |
| Reach computers on the local network | Local Network privacy (TCC) | `NSLocalNetworkUsageDescription` | macOS asks at the first connection to a local address, or when the person chooses Look on This Network |
| List Macs and VNC servers nearby | Bonjour browsing | `NSBonjourServices` = `_rfb._tcp` | After the first connection, or when the person turns it on (Settings › General, onboarding, the empty library) |
| Save passwords | Keychain (data protection), Farscreen's own group | `keychain-access-groups`: `YOURTEAMID.com.macloving.farscreen` | When the person saves a password |
| Updates | Sparkle installer launcher | `com.apple.security.temporary-exception.mach-lookup.global-name` (`…-spks`, `…-spki`), `SUEnableInstallerLauncherService` | Check for Updates |
| Remote audio (RDP) | Playback only (AudioQueue) | none | When a Windows session plays sound and the option is on |
| Clipboard text | NSPasteboard | none | When a session window becomes active, and when the remote clipboard changes (option per computer) |
| Full-screen shortcut capture (⌘Tab, ⌘H, Force Quit) | `NSApplication.presentationOptions` in full screen | none | Only in full screen with the option on |

Not used, on purpose: Accessibility, Input Monitoring, Screen Recording, Microphone, Camera, Full Disk Access, files
outside the container, a privileged helper, launch at login, notifications. Keys reach the remote computer through
the session window's own key events; system-wide shortcuts that macOS keeps (Spotlight's ⌘Space, Mission Control)
can be sent from the Keys menu instead.

Data Farscreen keeps (inside its container, `~/Library/Containers/com.macloving.farscreen/Data/Library/Application Support/Farscreen`):
`Library.json` (computers, groups and options; no passwords), `Server Identities.json` (accepted certificate
fingerprints), `Screenshots/` (one small JPEG per computer; can be turned off and cleared). Logs never contain host
names, user names, keystrokes or clipboard text.
