#!/usr/bin/env python3
"""Draws Jamra's icon (assets/): a glowing coal on charcoal. pip install cairocffi"""
import cairocffi as cairo, math, os
out = os.path.join(os.path.dirname(__file__), "..", "assets")
def coal(c, cx, cy, s):
    # a soft glow, then the coal: a rounded, tilted stone, hotter toward its heart
    g = cairo.RadialGradient(cx, cy, s*0.2, cx, cy, s*1.05)
    g.add_color_stop_rgba(0, 0xE8/255, 0x6A/255, 0x1F/255, 0.55); g.add_color_stop_rgba(1, 0xE8/255, 0x6A/255, 0x1F/255, 0)
    c.set_source(g); c.arc(cx, cy, s*1.05, 0, 2*math.pi); c.fill()
    for k, col in [(1.0, (0xC4, 0x50, 0x1B)), (0.66, (0xEE, 0x8A, 0x2E)), (0.34, (0xFF, 0xD9, 0x8A))]:
        c.save(); c.translate(cx, cy); c.rotate(math.radians(-18)); c.scale(k, k)
        w, h, r = s*1.05, s*0.86, s*0.30
        c.new_sub_path()
        for (x, y, a) in [(w/2-r, -h/2+r, -90), (w/2-r, h/2-r, 0), (-w/2+r, h/2-r, 90), (-w/2+r, -h/2+r, 180)]:
            c.arc(x, y, r, math.radians(a), math.radians(a+90))
        c.close_path(); c.restore()
        c.set_source_rgb(*(v/255 for v in col)); c.fill()
S = 512; surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); c = cairo.Context(surf)
r = 112; c.new_sub_path()
for (x, y, a) in [(S-r, r, -90), (S-r, S-r, 0), (r, S-r, 90), (r, r, 180)]: c.arc(x, y, r, math.radians(a), math.radians(a+90))
c.close_path(); c.set_source_rgb(0x1E/255, 0x1D/255, 0x1C/255); c.fill_preserve(); c.clip()
coal(c, S/2, S/2, 190); surf.write_to_png(os.path.join(out, "icon.png"))
S = 432; surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); c = cairo.Context(surf)
coal(c, S/2, S/2, 112); surf.write_to_png(os.path.join(out, "icon-fg.png"))
