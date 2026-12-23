# Measures WCAG contrast for Farscreen's colour tokens (values copied from App/Sources/Design/DesignSystem.swift).
# Text needs 4.5:1, controls and focus rings 3:1, on every surface they can sit on. Prints a Markdown table.
import sys

T = {  # role: (night, dawn)
    "sky": (0x0A1020, 0xE6ECF4), "surface": (0x111A2E, 0xF6F8FB), "raised": (0x19243C, 0xFFFFFF),
    "ground": (0x070B15, 0xD8E0EB), "unlit": (0x0E1628, 0xD5DDE8),
    "ink": (0xE9EEF7, 0x142036), "inkSecondary": (0xAAB5C9, 0x43516A), "inkTertiary": (0x8794AC, 0x535F77),
    "controlLine": (0x66779A, 0x717E93), "lamp": (0xF2B85B, 0xE5A03A), "lampEdge": (0xF2B85B, 0x9A5D0C), "onLamp": (0x1A1206, 0x1A1206),
    "lampText": (0xF5C57A, 0x8A5208), "horizon": (0x7CC4D4, 0x2B6A80), "connected": (0x74D39C, 0x186E41),
    "danger": (0xFF8E7E, 0xB0281E),
}

def lum(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch((c >> 16) & 255) + 0.7152 * ch((c >> 8) & 255) + 0.0722 * ch(c & 255)

def ratio(a, b):
    la, lb = sorted([lum(a), lum(b)], reverse=True)
    return (la + 0.05) / (lb + 0.05)

surfaces = ["sky", "surface", "raised", "ground", "unlit"]
checks = [(r, 4.5) for r in ["ink", "inkSecondary", "inkTertiary", "lampText", "connected", "danger"]] + \
         [(r, 3.0) for r in ["controlLine", "horizon", "lampEdge"]]
fail = False
print("| Colour (needs) | Mode | " + " | ".join(surfaces) + " |")
print("|---|---|" + "---|" * len(surfaces))
for role, need in checks:
    for mode, i in (("night", 0), ("dawn", 1)):
        cells = []
        for s in surfaces:
            r = ratio(T[role][i], T[s][i])
            ok = r >= need
            fail |= not ok
            cells.append(f"{r:.1f}" + ("" if ok else " ✗"))
        print(f"| {role} ({need}:1) | {mode} | " + " | ".join(cells) + " |")
for mode, i in (("night", 0), ("dawn", 1)):
    r = ratio(T["onLamp"][i], T["lamp"][i])
    fail |= r < 4.5
    print(f"| onLamp on lamp (4.5:1) | {mode} | {r:.1f} | | | | |")
sys.exit(1 if fail else 0)
