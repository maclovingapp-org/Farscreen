# Third-party software in Farscreen

| Component | Version | Licence | How it's used |
|---|---|---|---|
| FreeRDP | 3.33.1 | Apache License 2.0 | RDP client library, statically linked (`Packages/FarscreenKit/Vendor/FreeRDP.xcframework`, built by `script/build-freerdp.sh`). |
| WinPR (part of FreeRDP) | 3.33.1 | Apache License 2.0 | FreeRDP's portability layer, statically linked. |
| OpenSSL | 3.5.9 | Apache License 2.0 | TLS and NLA for RDP, statically linked. |
| Sparkle | 2.10.0 (via MaclovingKit) | MIT | Software updates. |
| MaclovingKit | 1.0.0 | MIT, https://github.com/maclovingapp-org/macloving-kit | About window, onboarding template, updates. |
| Lexend | variable font (Google Fonts) | SIL Open Font License 1.1 (`App/Resources/Fonts/OFL.txt`) | Interface typeface. |

Not used, by decision: RoyalVNCKit (MIT) was evaluated and not adopted (see docs/DECISIONS.md); LibVNCClient (GPL) is
not used. Farscreen's VNC client is its own code.

Test-only tools (never shipped or linked): FreeRDP's sample server (`Tools/rdp-test-server`, Apache 2.0, patched to
offer NLA in tests), QEMU (GPL, installed with Homebrew and run as a separate process for interoperability tests).

The licence texts (Apache 2.0 for FreeRDP and OpenSSL, MIT for Sparkle, OFL for Lexend) ship inside the app as
`Acknowledgements.txt`, opened from Help › Acknowledgements.
