# Writes Farscreen's icon artwork as SVG (night, dawn, tinted). Run script/render-icon.sh to make the PNGs.
import os
here = os.path.dirname(os.path.abspath(__file__))

def svg(sky_top, sky_bottom, ground_top, ground_bottom, horizon, lamp_top, lamp_bottom, mullion, stars, glow, reflection):
    star_marks = "".join(
        f'<circle cx="{x}" cy="{y}" r="{r}" fill="{stars}" opacity="{o}"/>'
        for x, y, r, o in [(142, 168, 7, .9), (236, 92, 4, .6), (402, 196, 5, .55), (612, 118, 6, .8), (776, 214, 4, .5),
                           (884, 136, 7, .85), (94, 384, 4, .45), (930, 424, 5, .5), (520, 66, 4, .5), (322, 268, 3, .4)]
    ) if stars else ""
    glow_rects = "".join(
        f'<rect x="{318 - i * 18}" y="{318 - i * 18}" width="{388 + i * 36}" height="{280 + i * 36}" rx="{40 + i * 18}" fill="{glow}" opacity="{0.07 - i * 0.012:.3f}"/>'
        for i in range(1, 6)
    ) if glow else ""
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{sky_top}"/><stop offset="1" stop-color="{sky_bottom}"/>
    </linearGradient>
    <linearGradient id="ground" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{ground_top}"/><stop offset="1" stop-color="{ground_bottom}"/>
    </linearGradient>
    <linearGradient id="lamp" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{lamp_top}"/><stop offset="1" stop-color="{lamp_bottom}"/>
    </linearGradient>
    <linearGradient id="reflect" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{lamp_bottom}" stop-opacity="{reflection}"/><stop offset="1" stop-color="{lamp_bottom}" stop-opacity="0"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#sky)"/>
  {star_marks}
  <rect y="700" width="1024" height="324" fill="url(#ground)"/>
  {glow_rects}
  <rect x="318" y="318" width="388" height="280" rx="40" fill="url(#lamp)"/>
  <rect x="340" y="340" width="344" height="236" rx="22" fill="{lamp_top}" opacity="0.35"/>
  <path d="M556 430 L556 532 L580 509 L597 547 L615 539 L598 501 L631 499 Z" fill="{mullion}" stroke="{mullion}" stroke-width="8" stroke-linejoin="round"/>
  <rect x="318" y="712" width="388" height="170" rx="30" fill="url(#reflect)"/>
  <rect y="697" width="1024" height="7" fill="{horizon}"/>
</svg>
'''

variants = {
    "night": svg("#070C19", "#15223F", "#060A14", "#0B1222", "#7CC4D4", "#FFD98A", "#F0A642", "#0B1426", "#E9EEF7", "#F2B85B", 0.26),
    "dawn": svg("#C9D6E8", "#F2E3CF", "#DCE3EC", "#C3CEDC", "#2F6F86", "#FFD27A", "#EE9B32", "#1E2B44", None, "#FFFFFF", 0.30),
    "tinted": svg("#2A2A2A", "#3A3A3A", "#1A1A1A", "#222222", "#BDBDBD", "#F2F2F2", "#CFCFCF", "#2A2A2A", "#E6E6E6", "#FFFFFF", 0.18),
}
for name, text in variants.items():
    open(os.path.join(here, f"farscreen-{name}.svg"), "w").write(text)
print("wrote", ", ".join(variants))
