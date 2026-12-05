#!/usr/bin/env python3
"""Render the AI Studio app icon: warm ivory squircle with a gold sparkle mark."""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
OUT = sys.argv[1] if len(sys.argv) > 1 else "AppIcon-1024.png"


def rounded_mask(size, radius):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return mask


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(img)
    for y in range(size):
        t = y / (size - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        d.line([(0, y), (size, y)], fill=color)
    return img


def sparkle(draw, cx, cy, radius, color, thin=0.16):
    """Four-point concave star."""
    pts = []
    for i in range(8):
        angle = math.pi / 2 * (i / 2)
        r = radius if i % 2 == 0 else radius * thin
        pts.append((cx + r * math.cos(angle), cy - r * math.sin(angle)))
    draw.polygon(pts, fill=color)


def main():
    base = vertical_gradient(SIZE, (252, 249, 242), (238, 229, 211))
    mask = rounded_mask(SIZE, int(SIZE * 0.225))
    icon = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    icon.paste(base, (0, 0), mask)

    # subtle inner border
    d = ImageDraw.Draw(icon)
    d.rounded_rectangle((6, 6, SIZE - 7, SIZE - 7), radius=int(SIZE * 0.218),
                        outline=(214, 198, 166, 190), width=3)

    # gold sparkle, with a soft shadow layer
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sparkle(sd, SIZE * 0.50, SIZE * 0.455, SIZE * 0.265, (120, 92, 30, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    icon = Image.alpha_composite(icon, shadow)

    gold = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(gold)
    sparkle(gd, SIZE * 0.50, SIZE * 0.445, SIZE * 0.255, (185, 138, 46, 255))
    sparkle(gd, SIZE * 0.50, SIZE * 0.445, SIZE * 0.150, (238, 214, 158, 255))
    # small companion sparkle
    sparkle(gd, SIZE * 0.706, SIZE * 0.305, SIZE * 0.062, (205, 165, 84, 235), thin=0.22)
    icon = Image.alpha_composite(icon, gold)

    # baseline accent
    d = ImageDraw.Draw(icon)
    d.rounded_rectangle((SIZE * 0.36, SIZE * 0.735, SIZE * 0.64, SIZE * 0.760),
                        radius=SIZE * 0.012, fill=(185, 138, 46, 210))

    icon.save(OUT)
    print(os.path.abspath(OUT))


if __name__ == "__main__":
    main()
