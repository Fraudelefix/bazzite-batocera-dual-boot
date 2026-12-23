#!/usr/bin/env python3
"""Regenerate assets/ from Batocera's own artwork (Hew-ux/batocera-assets, CC BY 4.0).

Needs Pillow. Run from the repository root:

    python3 tools/make_artwork.py /path/to/batocera-assets

The generated files are committed; this script only documents how they were made
(see assets/CREDITS.md). Steam images are saved as RGB, without alpha: Steam
renders the edges of capsules with an alpha channel badly.
"""
import sys
from pathlib import Path

from PIL import Image

SRC_BANNER = "splash-screens/alternatives/banner-simple.png"  # 3840x2160
SRC_ICON = "logos/joystick-triangle.png"  # transparent
LOGO_CENTER_Y = 990  # vertical centre of logo + wordmark in banner-simple


def extend(img: Image.Image, width: int, height: int) -> Image.Image:
    """Grow img to width x height around its centre by stretching its edges
    (the banner's background is a smooth gradient, so the seam is invisible)."""
    w, h = img.size
    out = Image.new("RGB", (width, height))
    x0, y0 = (width - w) // 2, (height - h) // 2
    out.paste(img, (x0, y0))
    if x0 > 0:
        out.paste(img.crop((0, 0, 4, h)).resize((x0, h)), (0, y0))
        out.paste(img.crop((w - 4, 0, w, h)).resize((width - w - x0, h)), (x0 + w, y0))
    if y0 > 0:
        row = out.crop((0, y0, width, y0 + 4)).resize((width, y0))
        out.paste(row, (0, 0))
        row = out.crop((0, y0 + h - 4, width, y0 + h)).resize((width, height - h - y0))
        out.paste(row, (0, y0 + h))
    return out


def band(img: Image.Image, height: int) -> Image.Image:
    """Horizontal band of img, centred on the logo."""
    top = max(0, min(img.height - height, LOGO_CENTER_Y - height // 2))
    return img.crop((0, top, img.width, top + height))


def fit(img: Image.Image, ratio: float, content_h: int) -> Image.Image:
    """A ratio (w/h) picture whose height is content_h plus margins, padding the
    sides or top/bottom with the gradient as needed."""
    b = band(img, min(content_h, img.height))
    w, h = b.size
    if w / h < ratio:
        return extend(b, round(h * ratio), h)
    return extend(b, w, round(w / ratio))


def main() -> None:
    src = Path(sys.argv[1])
    out = Path("assets")
    (out / "steam").mkdir(parents=True, exist_ok=True)
    banner = Image.open(src / SRC_BANNER).convert("RGB")

    # Hero (library page banner), 3.1:1. Logo + wordmark are ~1420 px tall.
    fit(banner, 3840 / 1240, 1760).resize((3840, 1240), Image.LANCZOS).save(out / "steam/hero.png")
    # Landscape capsule 920x430.
    fit(banner, 920 / 430, 1795).resize((920, 430), Image.LANCZOS).save(out / "steam/capsule.png")
    # Portrait capsule 600x900 (Game Mode library).
    # Middle 1900 px of the banner (logo + wordmark with margins), grown upwards
    # and downwards with the gradient.
    wide = banner.crop(((banner.width - 1900) // 2, 0, (banner.width + 1900) // 2, banner.height))
    extend(wide, 1900, 2850).resize((600, 900), Image.LANCZOS).save(out / "steam/capsule_portrait.png")
    # Logo slot: one transparent pixel, so Steam does not draw the title over the hero.
    Image.new("RGBA", (1, 1), (0, 0, 0, 0)).save(out / "steam/logo.png")

    # Desktop icon: transparent joystick, padded to a 512x512 square.
    icon = Image.open(src / SRC_ICON).convert("RGBA")
    side = max(icon.size)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.paste(icon, ((side - icon.width) // 2, (side - icon.height) // 2))
    square.resize((512, 512), Image.LANCZOS).save(out / "icon.png")


if __name__ == "__main__":
    main()
