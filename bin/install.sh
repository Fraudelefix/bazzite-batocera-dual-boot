#!/usr/bin/env bash
# One-time setup (interactive sudo): finds the Batocera USB partition, makes
# sure a matching UEFI entry exists, stores its Boot#### id, and installs a
# sudoers rule that allows ONLY "efibootmgr -n <that id>".
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
USB_LABEL="${1:-BATOCERA}"
USERNAME="${SUDOERS_USER:-$(id -un)}"

BIN_DIR="${HOME}/.local/bin"
SCRIPT_DEST="${BIN_DIR}/reboot-to-batocera"
CONF_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/reboot-to-batocera"
CONF_FILE="${CONF_DIR}/config"
DESKTOP_FILE="${XDG_DATA_HOME:-${HOME}/.local/share}/applications/reboot-to-batocera.desktop"
SUDOERS_FILE="/etc/sudoers.d/99-reboot-batocera"
ENTRY_LABEL="Batocera (USB)"
DESKTOP_SHORTCUT="$(xdg-user-dir DESKTOP 2>/dev/null || echo "${HOME}/Desktop")/reboot-to-batocera.desktop"

# Batocera logo, from Batocera's own artwork (CC BY 4.0, see assets/CREDITS.md).
ICON_NAME="reboot-to-batocera"
ICON_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/icons/hicolor/512x512/apps"

die() { echo "ERROR: $*" >&2; exit 1; }

EFIBOOTMGR="$(command -v efibootmgr || true)"
[[ -n "${EFIBOOTMGR}" ]] || die "efibootmgr not found"
# Canonical path, so the sudoers rule and the runtime script use the same one.
EFIBOOTMGR="$(readlink -f "${EFIBOOTMGR}")"

[[ -d /sys/firmware/efi ]] || die "System is not booted in UEFI mode"

# --- 1. Find the Batocera partition (exactly one, vfat, by label) ----------
mapfile -t candidates < <(
  lsblk -prn -o PATH,TYPE | while read -r path type; do
    [[ "${type}" == "part" ]] || continue
    [[ "$(lsblk -no LABEL "${path}")" == "${USB_LABEL}" ]] || continue
    [[ "$(lsblk -no FSTYPE "${path}")" == "vfat" ]] || continue
    echo "${path}"
  done
)
(( ${#candidates[@]} > 0 )) || die "No vfat partition labeled '${USB_LABEL}' (is the key plugged in?)"
(( ${#candidates[@]} == 1 )) || die "Several partitions labeled '${USB_LABEL}': ${candidates[*]}"

PART="${candidates[0]}"
DISK="$(lsblk -npo PKNAME "${PART}" | head -n1)"
PART_NUM="$(cat "/sys/class/block/$(basename "${PART}")/partition")"
PART_UUID="$(lsblk -no PARTUUID "${PART}" | tr '[:upper:]' '[:lower:]')"
[[ -n "${DISK}" && -n "${PART_NUM}" && -n "${PART_UUID}" ]] || die "Could not read disk / partition number / PARTUUID for ${PART}"

# efibootmgr -v shows GPT disks as HD(n,GPT,<partuuid>,...)
# and MBR disks as HD(n,MBR,0x<disk signature>,...), without leading zeros.
if [[ "${PART_UUID}" =~ ^([0-9a-f]{8})-[0-9a-f]{2}$ ]]; then
  sig="${BASH_REMATCH[1]}"
  sig="${sig#"${sig%%[!0]*}"}"
  MATCHER="hd(${PART_NUM},mbr,0x${sig:-0},"
else
  MATCHER="hd(${PART_NUM},gpt,${PART_UUID},"
fi

echo "Batocera partition: ${PART} (disk ${DISK}, part ${PART_NUM}, PARTUUID ${PART_UUID})"

# --- 2. Find or create the UEFI entry, matched strictly on this partition --
list_entries() { "${EFIBOOTMGR}" -v 2>/dev/null || sudo "${EFIBOOTMGR}" -v; }

find_entry() {
  list_entries | awk -v m="${MATCHER}" '
    tolower($0) ~ /^boot[0-9a-f][0-9a-f][0-9a-f][0-9a-f]/ && index(tolower($0), m) {
      print toupper(substr($1, 5, 4))
    }'
}

# Some firmwares rewrite an entry whose disk was absent at boot into an
# unusable VenHw(...) placeholder (no disk path left). List such dead entries
# that carry a Batocera label: ours ("Batocera (USB)") or the first version's
# ("Batocera"). Entries with a real disk path, such as another Batocera
# install, are never listed.
find_dead_entries() {
  list_entries | awk -v ours="${ENTRY_LABEL}" '
    /^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/ && /VenHw\(/ && !/HD\(/ {
      id = toupper(substr($0, 5, 4))
      rest = substr($0, 9); sub(/^\*?[ \t]+/, "", rest)
      cut = index(rest, "\t"); if (!cut) cut = index(rest, "VenHw(")
      label = substr(rest, 1, cut - 1); sub(/[ \t]+$/, "", label)
      if (label == ours || label == "Batocera") print id "\t" label
    }'
}

while IFS=$'\t' read -r dead_id dead_label; do
  [[ "${dead_id}" =~ ^[0-9A-F]{4}$ ]] || continue
  echo "Removing dead UEFI entry Boot${dead_id} (${dead_label}): the firmware dropped its disk path"
  sudo "${EFIBOOTMGR}" -b "${dead_id}" -B >/dev/null
done < <(find_dead_entries)

mapfile -t ids < <(find_entry)

if (( ${#ids[@]} == 0 )); then
  # Pick the loader that actually exists on the key instead of guessing.
  # The desktop often automounts the key (read-write); a second, read-only
  # mount of the same vfat partition is refused, so reuse the existing one.
  mnt="$(findmnt -nro TARGET --source "${PART}" | head -n1 || true)"
  own_mount=0
  if [[ -z "${mnt}" ]]; then
    mnt="$(mktemp -d)"
    own_mount=1
    trap 'sudo umount "${mnt}" 2>/dev/null || true; rmdir "${mnt}" 2>/dev/null || true' EXIT
    sudo mount -o ro "${PART}" "${mnt}"
  fi
  loader=""
  if [[ -f "${mnt}/EFI/batocera/shimx64.efi" ]]; then
    loader='\EFI\batocera\shimx64.efi'
  elif [[ -f "${mnt}/EFI/BOOT/BOOTX64.EFI" ]]; then
    loader='\EFI\BOOT\BOOTX64.EFI'
  fi
  if (( own_mount )); then
    sudo umount "${mnt}"; rmdir "${mnt}"; trap - EXIT
  fi
  [[ -n "${loader}" ]] || die "No EFI loader found on ${PART}"

  echo "Creating UEFI entry '${ENTRY_LABEL}' -> ${loader}"
  # -C (create-only): do NOT put the entry at the top of BootOrder.
  sudo "${EFIBOOTMGR}" -C -d "${DISK}" -p "${PART_NUM}" -L "${ENTRY_LABEL}" -l "${loader}" >/dev/null
  mapfile -t ids < <(find_entry)
fi

(( ${#ids[@]} > 0 )) || die "Could not find the UEFI entry after creating it"
(( ${#ids[@]} == 1 )) || echo "WARNING: several entries match this partition (${ids[*]}), using ${ids[0]}"
BOOT_ID="${ids[0]}"
[[ "${BOOT_ID}" =~ ^[0-9A-F]{4}$ ]] || die "Unexpected boot id '${BOOT_ID}'"
echo "Using Boot${BOOT_ID}"

# --- 3. Config, script, launcher ------------------------------------------
mkdir -p "${CONF_DIR}" "${BIN_DIR}" "$(dirname "${DESKTOP_FILE}")"
cat > "${CONF_FILE}" <<EOF
BOOT_ID=${BOOT_ID}
PART_UUID=${PART_UUID}
MATCHER=${MATCHER}
EFIBOOTMGR=${EFIBOOTMGR}
EOF

install -m 755 "${REPO_DIR}/bin/reboot-to-batocera.sh" "${SCRIPT_DEST}"

# Icon
mkdir -p "${ICON_DIR}"
install -m 644 "${REPO_DIR}/assets/icon.png" "${ICON_DIR}/${ICON_NAME}.png"
icon_line="Icon=${ICON_NAME}"
command -v gtk-update-icon-cache >/dev/null \
  && gtk-update-icon-cache -qtf "${XDG_DATA_HOME:-${HOME}/.local/share}/icons/hicolor" 2>/dev/null || true

cat > "${DESKTOP_FILE}" <<EOF
[Desktop Entry]
Type=Application
Name=Reboot to Batocera
Exec=${SCRIPT_DEST}
${icon_line}
Terminal=false
Categories=Game;
EOF

# Copy on the desktop, next to "Return to Gaming Mode". KDE may ask once
# whether to trust it.
if [[ -d "$(dirname "${DESKTOP_SHORTCUT}")" ]]; then
  install -m 755 "${DESKTOP_FILE}" "${DESKTOP_SHORTCUT}"
fi

# --- 4. Sudoers: only "efibootmgr -n <BOOT_ID>", validated before install --
tmp_sudoers="$(mktemp)"
echo "${USERNAME} ALL=(root) NOPASSWD: ${EFIBOOTMGR} -n ${BOOT_ID}" > "${tmp_sudoers}"
sudo visudo -cqf "${tmp_sudoers}" || { rm -f "${tmp_sudoers}"; die "Generated sudoers rule is invalid"; }
sudo install -m 0440 -o root -g root "${tmp_sudoers}" "${SUDOERS_FILE}"
rm -f "${tmp_sudoers}"

# --- 5. Steam shortcut + artwork (optional, needs Steam running) ----------
steam_note="Steam shortcut: run '${REPO_DIR}/bin/steam-artwork.py install --add' once Steam is running."
if pgrep -x steam >/dev/null; then
  if python3 "${REPO_DIR}/bin/steam-artwork.py" install --add; then
    steam_note="Steam shortcut and artwork: done (restart Steam to see the artwork)."
  fi
fi

cat <<EOF

Installed:
- Script:   ${SCRIPT_DEST}
- Config:   ${CONF_FILE}
- Launcher: ${DESKTOP_FILE} (+ copy on the desktop)
- Sudoers:  ${SUDOERS_FILE}  (only: efibootmgr -n ${BOOT_ID})

Test without rebooting:
  ${SCRIPT_DEST} --no-reboot

${steam_note}

Re-run this installer if the key changes or the firmware drops the entry.
EOF
