#!/usr/bin/env python3
"""Add the "Reboot to Batocera" shortcut to Steam and give it Batocera artwork.

Steam's shortcuts.vdf is only READ here, never written: the shortcut is added
through Steam itself (steam://addnonsteamgame), then its app id is read back
and the images are copied into Steam's grid folder under that id.

Usage:
  steam-artwork.py install [--add] [--force]   copy artwork (--add: create the shortcut if missing)
  steam-artwork.py remove                       delete the artwork this script copied

Standard library only (Bazzite and SteamOS ship python3, not Pillow).
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
from pathlib import Path

SCRIPT = Path.home() / ".local/bin/reboot-to-batocera"
ASSETS = Path(__file__).resolve().parent.parent / "assets" / "steam"
# grid file suffix -> asset name
SLOTS = {
    "": "capsule.png",  # landscape capsule 920x430
    "p": "capsule_portrait.png",  # portrait capsule 600x900
    "_hero": "hero.png",  # library page banner
    "_logo": "logo.png",  # transparent: the hero already has the wordmark
}
STEAM_ROOTS = [
    Path.home() / ".local/share/Steam",
    Path.home() / ".steam/steam",
    Path.home() / ".var/app/com.valvesoftware.Steam/.local/share/Steam",
]


def die(msg: str) -> None:
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(1)


# --- Steam discovery ---------------------------------------------------------

def steam_root() -> Path:
    for root in STEAM_ROOTS:
        if (root / "userdata").is_dir():
            return root.resolve()
    die("Steam folder not found (has Steam been started and signed in once?)")


def user_config(root: Path) -> Path:
    """config/ folder of the most recently signed-in account."""
    try:
        text = (root / "config/loginusers.vdf").read_text(errors="replace")
        for steamid, body in re.findall(r'"(7656\d+)"\s*\{(.*?)\}', text, re.S):
            if re.search(r'"MostRecent"\s+"1"', body):
                cfg = root / "userdata" / str(int(steamid) & 0xFFFFFFFF) / "config"
                if cfg.is_dir():
                    return cfg
    except OSError:
        pass
    users = [p / "config" for p in (root / "userdata").iterdir()
             if p.name.isdigit() and p.name != "0" and (p / "config").is_dir()]
    if not users:
        die("No Steam account found in userdata/")
    return max(users, key=lambda p: p.stat().st_mtime)


# --- Binary VDF (read only) ---------------------------------------------------

def parse_vdf(data: bytes) -> dict:
    """Steam's binary VDF: type byte, NUL-ended key, value; 0x08 ends a map.
    0 = map, 1 = string, 2 = int32, 3 = float32, 7 = uint64."""
    pos = 0

    def cstr() -> str:
        nonlocal pos
        end = data.index(b"\x00", pos)
        s = data[pos:end].decode("utf-8", "replace")
        pos = end + 1
        return s

    def read_map() -> dict:
        nonlocal pos
        out = {}
        while True:
            kind = data[pos]
            pos += 1
            if kind == 0x08:
                return out
            key = cstr()
            if kind == 0x00:
                out[key] = read_map()
            elif kind == 0x01:
                out[key] = cstr()
            elif kind in (0x02, 0x03):
                out[key] = int.from_bytes(data[pos:pos + 4], "little", signed=True)
                pos += 4
            elif kind == 0x07:
                out[key] = int.from_bytes(data[pos:pos + 8], "little")
                pos += 8
            else:
                raise ValueError(f"unknown VDF type {kind:#x} at {pos}")

    return read_map()


def find_app_id(cfg: Path) -> int | None:
    path = cfg / "shortcuts.vdf"
    if not path.is_file():
        return None
    try:
        root = parse_vdf(path.read_bytes())
    except (ValueError, IndexError) as err:
        die(f"Could not read {path}: {err}")
    target = str(SCRIPT)
    for entry in root.get("shortcuts", {}).values():
        if not isinstance(entry, dict):
            continue
        # Key case varies between Steam versions ("Exe" / "exe", "appid").
        fields = {k.lower(): v for k, v in entry.items()}
        if str(fields.get("exe", "")).strip().strip('"') == target and "appid" in fields:
            return fields["appid"] & 0xFFFFFFFF
    return None


# --- Adding the shortcut through Steam -----------------------------------------

def steam_running() -> bool:
    return subprocess.run(["pgrep", "-x", "steam"], stdout=subprocess.DEVNULL).returncode == 0


def add_shortcut(cfg: Path) -> int | None:
    if not steam_running():
        print("Steam is not running: start it, then run this again with --add.")
        return None
    # Same mechanism as Bazzite's "ujust setup-boot-windows-steam".
    Path("/tmp/addnonsteamgamefile").touch()
    url = "steam://addnonsteamgame/" + urllib.parse.quote(str(SCRIPT), safe="")
    subprocess.run(["steam", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
    for _ in range(30):  # Steam writes shortcuts.vdf shortly after
        time.sleep(1)
        app_id = find_app_id(cfg)
        if app_id is not None:
            return app_id
    print("Steam did not record the shortcut. Add it by hand (desktop mode: "
          "'Add a non-Steam game'), then run this again.")
    return None


# --- Artwork -----------------------------------------------------------------

def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def grid_ids(app_id: int) -> list[int]:
    # Steam reads the 32-bit app id; older clients used the 64-bit game id.
    return [app_id, (app_id << 32) | 0x02000000]


def install_art(cfg: Path, app_id: int, force: bool) -> None:
    grid = cfg / "grid"
    grid.mkdir(exist_ok=True)
    for gid in grid_ids(app_id):
        for suffix, asset in SLOTS.items():
            src = ASSETS / asset
            dest = grid / f"{gid}{suffix}.png"
            if dest.exists() and digest(dest) != digest(src) and not force:
                print(f"  kept your own {dest.name} (use --force to replace it)")
                continue
            # Same-folder temp file + rename: Steam never sees a half-written image.
            fd, tmp = tempfile.mkstemp(dir=grid, suffix=".tmp")
            os.close(fd)
            shutil.copyfile(src, tmp)
            os.replace(tmp, dest)
    print(f"Artwork installed for app id {app_id} in {grid}")
    if steam_running():
        print("Restart Steam to see it.")


def remove_art(cfg: Path, app_id: int) -> None:
    grid = cfg / "grid"
    for gid in grid_ids(app_id):
        for suffix, asset in SLOTS.items():
            dest = grid / f"{gid}{suffix}.png"
            # Only delete files that are still exactly ours.
            if dest.is_file() and digest(dest) == digest(ASSETS / asset):
                dest.unlink()
    print("Artwork removed. Remove the shortcut itself in Steam (Manage > Remove non-Steam game).")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("action", choices=["install", "remove"])
    ap.add_argument("--add", action="store_true", help="add the Steam shortcut if it is missing")
    ap.add_argument("--force", action="store_true", help="replace artwork you set yourself")
    args = ap.parse_args()

    for asset in SLOTS.values():
        if not (ASSETS / asset).is_file():
            die(f"Missing {ASSETS / asset}")

    cfg = user_config(steam_root())
    app_id = find_app_id(cfg)

    if args.action == "remove":
        if app_id is not None:
            remove_art(cfg, app_id)
        return

    if app_id is None and args.add:
        app_id = add_shortcut(cfg)
    if app_id is None:
        print(f"No Steam shortcut for {SCRIPT} yet.")
        sys.exit(1)
    install_art(cfg, app_id, args.force)


if __name__ == "__main__":
    main()
