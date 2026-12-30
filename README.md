# Bazzite Reboot to Batocera

**Switch from Bazzite to Batocera with one click in Steam Game Mode: no keyboard, no BIOS boot menu, no F12.**

`bazzite-reboot-to-batocera` adds a **"Reboot to Batocera"** shortcut to your Steam library and your desktop. Launch it with your controller and your Bazzite gaming PC (or SteamOS machine) restarts straight into [Batocera](https://batocera.org), the retro gaming and emulation distribution, installed on a USB drive. Reboot from Batocera and you are back in Bazzite.

Made for living-room and couch gaming PCs (HTPC, mini PC, console-style builds) where you only have a gamepad and want a simple **Bazzite + Batocera dual boot** without picking the system in the firmware menu at every start.

It works like Bazzite's own "Boot to Windows" shortcut (`ujust setup-boot-windows-steam`): it sets the UEFI `BootNext` variable to the Batocera boot entry with `efibootmgr`, then reboots. `BootNext` applies to **one boot only** and your normal boot order is never changed.

## Features

- **One-click reboot to Batocera** from Steam Game Mode, Big Picture or the KDE desktop, with a controller.
- **Steam shortcut with Batocera artwork** (library banner, capsules) and a desktop icon.
- **Never touches your boot order**: Bazzite stays the default system; Batocera only starts when you ask for it.
- **Secure**: the only password-less command is `efibootmgr -n <Batocera entry>`. No broad sudo rule, no root daemon.
- **Robust**: finds the Batocera partition by label and matches the UEFI entry to that exact partition (GPT PARTUUID or MBR disk signature). It checks that the drive is plugged in before rebooting, and cleans up dead Batocera entries left behind by the firmware.
- **Safe to test**: `--no-reboot` mode and a log file.

## Compatibility

| | Status |
|---|---|
| Bazzite (deck / Steam Game Mode image) on a UEFI PC | Tested |
| Other Bazzite images (desktop KDE / GNOME) | Should work: same tools, not tested |
| SteamOS 3 (Steam Deck or PC) | Should work: not tested |
| Batocera on a USB drive | Tested |
| Batocera on a second internal drive | Should work if its boot partition is the `vfat` one labeled `BATOCERA`: not tested |
| Legacy BIOS / CSM boot | Not supported (needs UEFI) |

Feedback on untested setups is welcome in the [issues](https://github.com/Fraudelefix/bazzite-reboot-to-batocera/issues).

## Installation

You need: a UEFI machine running Bazzite or SteamOS, a Batocera USB drive (its boot partition is labeled `BATOCERA` by default), and a terminal on the machine. If the machine only has a controller, do everything from another computer over SSH (step 1).

### 1. (Controller-only setups) Connect over SSH

On the Bazzite machine, enable the SSH server once (desktop mode, Konsole):

```bash
sudo systemctl enable --now sshd
```

On SteamOS, set a password first with `passwd`.

Then, from your other computer (Windows: PowerShell or PuTTY; macOS/Linux: a terminal):

```bash
ssh <user>@<machine-ip>
```

On Bazzite the default user is usually `bazzite`. The machine's IP is in Steam: Settings > Internet.

### 2. Get the files on the machine

```bash
cd ~
git clone https://github.com/Fraudelefix/bazzite-reboot-to-batocera.git
cd bazzite-reboot-to-batocera
```

Already cloned? Update it instead: `cd ~/bazzite-reboot-to-batocera && git pull`.

### 3. Plug in the Batocera key and check its label

```bash
lsblk -o NAME,LABEL,FSTYPE,SIZE
```

You should see exactly one `vfat` partition labeled `BATOCERA`. If your label is different, pass it to the installer in step 5.

### 4. (Upgrading from the first version) Remove the old install

The first version installed into `~/Desktop/RebootToBatocera` with a much broader sudoers rule. Remove it first:

```bash
./bin/uninstall.sh
```

Then also delete the old "Reboot to Batocera" shortcut in Steam (library > the game > ⚙ > Manage > Remove non-Steam game).

### 5. Install

Ideally with Steam running on the machine (Game Mode or desktop), so the Steam shortcut is added at the same time:

```bash
./bin/install.sh            # or: ./bin/install.sh MY_LABEL
```

It asks for your sudo password once and prints what it did. It:

1. removes dead Batocera entries left by the firmware (see Troubleshooting), then finds the Batocera partition and its UEFI entry, or creates one without touching `BootOrder`;
2. saves the entry id to `~/.config/reboot-to-batocera/config`;
3. installs the script to `~/.local/bin/reboot-to-batocera`, the launcher to `~/.local/share/applications/`, a copy on the desktop, and the icon;
4. creates `/etc/sudoers.d/99-reboot-batocera`, allowing only `efibootmgr -n <id>`;
5. if Steam is running, adds the Steam shortcut and copies its artwork.

### 6. Check, without rebooting

```bash
sudo cat /etc/sudoers.d/99-reboot-batocera
~/.local/bin/reboot-to-batocera --no-reboot
efibootmgr | grep -E '^BootNext|^BootOrder|^Boot[0-9A-F]{4}'
```

- The sudoers file must contain a single line ending in `efibootmgr -n XXXX`.
- `BootNext` must be the number of the line pointing to `\EFI\batocera\...` on your key.
- `BootOrder` should start with your Bazzite/SteamOS entry (often `Fedora` on Bazzite). If it starts with the Batocera entry, the machine boots Batocera by default whenever the key is plugged in; put your system first again, for example `sudo efibootmgr -o 0001,0003,0002,0000` (keep your own numbers, just move your system's entry to the front).

⚠️ After this test `BootNext` is set: the next reboot, whatever triggers it, goes to Batocera. To cancel: `sudo efibootmgr -N`.

### 7. Steam shortcut

If step 5 printed `Steam shortcut and artwork: done`, just restart Steam (Steam button > Power > **Restart Steam**, not "Restart") to see the artwork.

Otherwise, with Steam running:

```bash
bin/steam-artwork.py install --add
```

then restart Steam. If adding still fails, add `~/.local/share/applications/reboot-to-batocera.desktop` by hand in desktop mode ("Add a non-Steam game"), then run `bin/steam-artwork.py install`.

The shortcut shows up as `reboot-to-batocera`; you can rename it in Steam, the artwork stays.

### 8. Try it

In Game Mode, launch the shortcut. The machine reboots into Batocera; rebooting from Batocera brings you back to Bazzite/SteamOS.

## Everyday use

- From Steam: launch the shortcut.
- From the desktop: double-click "Reboot to Batocera".
- From a terminal: `~/.local/bin/reboot-to-batocera` (`--no-reboot` to only set `BootNext`).

Over SSH, the final `systemctl reboot` asks for a password, because logind only allows a password-less reboot from the session in front of the screen. Use the Steam shortcut, or `sudo reboot` after a `--no-reboot` run.

## Troubleshooting

Log file: `~/.local/state/reboot-to-batocera/reboot-to-batocera.log`

| Symptom | Likely cause / fix |
|---|---|
| It reboots into Bazzite/SteamOS again | The firmware ignored `BootNext` or did not initialise USB in time. Disable "Fast Boot" in the BIOS and try again. |
| "Batocera key ... is not plugged in" | Plug the key in. |
| "Boot#### no longer exists" or "no longer points to the Batocera key" | The firmware removed or rewrote the entry, or you changed key. Many firmwares turn an entry whose disk was absent at boot into an unusable `VenHw(...)` placeholder (`efibootmgr` then shows no `HD(...)` path for it). Plug the key in and run `./bin/install.sh` again: it deletes such dead entries labeled `Batocera` or `Batocera (USB)` and creates a fresh one. Keeping the key plugged in avoids this. |
| "sudo efibootmgr -n ... refused" | The sudoers rule is missing or the entry number changed. Run `./bin/install.sh` again. |
| No artwork in Steam | Restart Steam. Then run `bin/steam-artwork.py install` and check its output. |
| Xbox Wireless Adapter dead in Bazzite after rebooting from Batocera (works after replugging it) | Not caused by this project: the `xone` driver does not always recover the adapter after a warm reboot from another OS. Fixed upstream in `dlundqvist/xone` (Dec. 2026), not yet in Bazzite. Workaround: shut down from Batocera and power on again instead of rebooting. |

## FAQ

### How do I boot into Batocera from Bazzite without the BIOS menu?
Install this project, then launch the "Reboot to Batocera" shortcut from Steam. It sets the UEFI `BootNext` variable to Batocera, so the firmware starts Batocera once, without showing the boot menu.

### How do I get back to Bazzite?
Reboot or shut down from Batocera. `BootNext` only applies to one boot, so the machine starts Bazzite again (or whatever is first in your boot order).

### Does it change my boot order or my bootloader?
No. It never modifies `BootOrder`, GRUB or your Bazzite install. When it has to create the Batocera UEFI entry, it uses `efibootmgr -C`, which leaves the boot order alone.

### Is it safe? Why does it need sudo?
Writing `BootNext` requires root. The installer adds a sudoers rule that allows exactly one command, `efibootmgr -n <Batocera entry number>`, and nothing else. The reboot goes through `systemctl reboot` without sudo.

### Does it work on the Steam Deck?
Probably, but it has not been tested. The Steam Deck boots in UEFI mode and runs Bazzite and SteamOS, which have the same tools. Report your results in the issues.

### Can I do the same to boot Windows from Bazzite?
Yes, Bazzite already ships that: run `ujust setup-boot-windows-steam`. This project does the same for Batocera.

### Is this a full dual-boot installer?
No. It assumes Batocera is already installed on a drive. It adds a one-click way to switch to it from Bazzite.

## Updating

```bash
cd ~/bazzite-reboot-to-batocera
git pull
./bin/install.sh
```

## Uninstall

```bash
./bin/uninstall.sh                 # keeps the UEFI entry
./bin/uninstall.sh --remove-entry  # also deletes it
```

This removes the script, launchers, icon, config, log, sudoers rule and the Steam artwork it copied. Remove the Steam shortcut itself in Steam.

## How it works

- `install.sh` (run once, interactive sudo) does everything that needs broad rights: finding the partition, creating the UEFI entry, writing the sudoers rule.
- `reboot-to-batocera.sh` (run each time) only runs `sudo efibootmgr -n <id>`, checks `BootNext`, then `systemctl reboot`.
- `steam-artwork.py` adds the shortcut through Steam (`steam://addnonsteamgame`), **reads** `shortcuts.vdf` to find its app id (it never writes that file), and copies the images into Steam's `userdata/<id>/config/grid/`. Artwork you set yourself is kept unless you pass `--force`.

## Repository layout

```text
assets/              icon and Steam artwork (CC BY 4.0, see assets/CREDITS.md)
bin/
  install.sh
  reboot-to-batocera.sh
  steam-artwork.py
  uninstall.sh
tools/
  make_artwork.py    regenerates assets/ (needs Pillow)
```

## Artwork

The icon and Steam images in `assets/` are derived from Batocera's artwork, under CC BY 4.0. See [`assets/CREDITS.md`](assets/CREDITS.md). This project is not affiliated with or endorsed by Batocera.

## Notes

- Tested on Bazzite (deck image, Steam Game Mode) with Batocera on an external USB drive.
- The sudoers rule uses the current Linux username, not a fixed `bazzite` user.
- Shell and Python scripts use LF line endings (`.gitattributes`), so they stay Linux-safe when edited from Windows.
