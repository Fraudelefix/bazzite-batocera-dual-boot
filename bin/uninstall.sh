#!/usr/bin/env bash
# Removes what install.sh installed. With --remove-entry, also deletes the
# Batocera UEFI entry recorded in the config.
set -euo pipefail

SCRIPT_DEST="${HOME}/.local/bin/reboot-to-batocera"
CONF_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/reboot-to-batocera"
CONF_FILE="${CONF_DIR}/config"
STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/reboot-to-batocera"
DESKTOP_FILE="${XDG_DATA_HOME:-${HOME}/.local/share}/applications/reboot-to-batocera.desktop"
SUDOERS_FILE="/etc/sudoers.d/99-reboot-batocera"
# Files from the previous version of this project
OLD_INSTALL_DIR="${HOME}/Desktop/RebootToBatocera"

if [[ "${1:-}" == "--remove-entry" && -r "${CONF_FILE}" ]]; then
  BOOT_ID="$(awk -F= '$1=="BOOT_ID"{print $2}' "${CONF_FILE}")"
  EFIBOOTMGR="$(awk -F= '$1=="EFIBOOTMGR"{print $2}' "${CONF_FILE}")"
  if [[ "${BOOT_ID}" =~ ^[0-9A-F]{4}$ && -x "${EFIBOOTMGR}" ]]; then
    echo "Deleting UEFI entry Boot${BOOT_ID}"
    sudo "${EFIBOOTMGR}" -b "${BOOT_ID}" -B >/dev/null
  fi
fi

DESKTOP_SHORTCUT="$(xdg-user-dir DESKTOP 2>/dev/null || echo "${HOME}/Desktop")/reboot-to-batocera.desktop"
ICON_FILE="${XDG_DATA_HOME:-${HOME}/.local/share}/icons/hicolor/512x512/apps/reboot-to-batocera.png"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "${REPO_DIR}/bin/steam-artwork.py" remove || true
rm -f "${SCRIPT_DEST}" "${DESKTOP_FILE}" "${DESKTOP_SHORTCUT}" "${ICON_FILE}"
rm -rf "${CONF_DIR}" "${STATE_DIR}" "${OLD_INSTALL_DIR}"
sudo rm -f "${SUDOERS_FILE}"

cat <<EOF
Removed:
- ${SCRIPT_DEST}
- ${DESKTOP_FILE}
- ${CONF_DIR}
- ${STATE_DIR}
- ${SUDOERS_FILE}
EOF
