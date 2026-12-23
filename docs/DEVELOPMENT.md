# Working on Farscreen

## What it does

- **A library of computers**: each one shown as a window with its last screenshot, in groups, with search. Passwords
  live in the Keychain. Macs and VNC servers on the local network are listed under "On this network".
- **VNC**: Apple's Screen Sharing sign-in (user name and password), VNC passwords, and the common encodings (Tight
  with JPEG, ZRLE, Hextile, CopyRect, RRE, Raw), remote cursor, desktop resizing, several displays, UTF-8 clipboard.
- **RDP**: TLS with NLA, the graphics pipeline, Resize Remote to Window (with Retina scaling), clipboard text, and the
  PC's sound played on the Mac.
- **Scaling**: Fit to Window, Actual Size (one remote pixel per screen pixel, panning at the edges) and Resize Remote
  to Window; pinch to zoom the picture; full screen; choose a remote display.
- **Keyboard**: Command acts as Control (or the Windows key) on Windows and Linux; typing follows your Mac's layout
  whatever layout the other computer uses; dead keys and Option characters work; Physical Keys mode for games; a
  Keys menu with Control-Alt-Delete and friends; in full screen, ⌘Tab and other shortcuts go to the other computer.
- **Calm reconnects** after sleep or a network drop, and a warning whenever a server's certificate changes.

## Architecture

```
App/Sources                     SwiftUI + AppKit
  Design/                       tokens (DesignSystem), controls, glyphs: Farscreen's own look
  Views/                        library, computer card, session window and overlays, settings, onboarding
  Render/                       RemoteScreenView (NSView, CAMetalLayer, display link, input) + MetalRenderer
  Model/                        AppModel (library, Keychain, identities, screenshots), Discovery (Bonjour),
                                Connectivity (network + sleep), SessionController (connect, reconnect, questions)
  Fixtures/, Debug/             Debug-only sample data, design snapshots, smoke test
Packages/FarscreenKit           Swift package, no interface code
  FarscreenCore                 Computer, Library (versioned atomic JSON), Keychain credentials, KnownIdentityStore,
                                key mapping (KeyboardTranslator, key tables, layouts, combinations), Framebuffer,
                                Viewport math, RemoteSession protocol, reconnect policy
  FarscreenVNC                  Farscreen's RFB client: socket, Apple/VNC sign-in, decoders, clipboard, input
  CFreeRDPBridge + FarscreenRDP FreeRDP 3 (static, arm64) behind a small C interface, wrapped as a RemoteSession
  Vendor/FreeRDP.xcframework    built by script/build-freerdp.sh (FreeRDP 3.33.1, OpenSSL 3.5.9)
```

Each session has its own protocol thread that decodes into a shared `Framebuffer`; the session view's display link
copies only the changed regions into a Metal texture and draws it (pixel-exact at whole-number scales, a small box
filter when shrinking), waking only when something changed. Input goes straight from the view to the session's write
queue, never waiting for drawing or the network.

## Build, test, run

```bash
./script/build_and_run.sh            # Debug build, launch
./script/build_and_run.sh --fixtures # with a sample library (never your data)
./script/test.sh                     # package tests, 1440p throughput, app build
./script/smoke.sh                    # the real app against QEMU (VNC) and FreeRDP's server (RDP)
```

`script/build-freerdp.sh` rebuilds FreeRDP and OpenSSL (10 minutes) and the test-only RDP server. XcodeGen:
`project.yml` is the source of truth.

## Permissions and data

See `docs/Permissions.md`. In short: sandboxed, network only; macOS asks once about the local network. Data lives in
Farscreen's container: `Library.json`, `Server Identities.json`, `Screenshots/`. Passwords are only in the Keychain.
Nothing is sent anywhere except to the computers you connect to and Macloving (updates, Report a Problem).

## Troubleshooting

- **"The computer didn't accept the connection"**: turn on Screen Sharing (Mac), Remote Desktop (Windows Pro) or the
  VNC server (Linux), and check the port (VNC 5900, RDP 3389; `host:1` means VNC port 5901).
- **"asks for a kind of security Farscreen doesn't support (VeNCrypt)"**: set the VNC server to allow VNC password
  authentication (TigerVNC: `-SecurityTypes VncAuth`).
- **Windows refuses the account**: the account must be allowed to sign in remotely, and NLA needs the full user
  name (`DOMAIN\user` or an email for Microsoft accounts).
- **A certificate warning you didn't expect**: don't connect; check the fingerprint on the PC. Settings › Privacy &
  Security lists accepted identities and can forget one.
- **Characters come out wrong**: try Physical Keys mode (with the same layout on both computers), or Characters mode
  if you use different layouts.
- **Nothing under "On this network"**: allow Local Network for Farscreen in System Settings › Privacy & Security.
