#!/usr/bin/env bash
# Sets BootNext to the Batocera entry recorded by install.sh, then reboots.
# Needs sudo only for "efibootmgr -n <id>"; the reboot goes through logind.
set -euo pipefail

CONF_FILE="${XDG_CONFIG_HOME:-${HOME}/.config}/reboot-to-batocera/config"
STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/reboot-to-batocera"
LOG_FILE="${STATE_DIR}/reboot-to-batocera.log"
NO_REBOOT=0
case "${1:-}" in
  noreboot|--no-reboot) NO_REBOOT=1 ;;
  "") ;;
  *) echo "Usage: $0 [--no-reboot]" >&2; exit 2 ;;
esac

mkdir -p "${STATE_DIR}"
log() { printf '[%s] %s\n' "$(date -Is)" "$*" | tee -a "${LOG_FILE}"; }
fail() {
  log "ERROR: $*"
  # Launched from Steam there is no terminal: try to show the error.
  command -v notify-send >/dev/null && notify-send "Reboot to Batocera" "$*" || true
  exit 1
}

# --- Read config without sourcing it ---------------------------------------
[[ -r "${CONF_FILE}" ]] || fail "No config at ${CONF_FILE}, run install.sh first"
BOOT_ID="" PART_UUID="" MATCHER="" EFIBOOTMGR=""
while IFS='=' read -r key value; do
  case "${key}" in
    BOOT_ID) BOOT_ID="${value}" ;;
    PART_UUID) PART_UUID="${value}" ;;
    MATCHER) MATCHER="${value}" ;;
    EFIBOOTMGR) EFIBOOTMGR="${value}" ;;
  esac
done < "${CONF_FILE}"
[[ "${BOOT_ID}" =~ ^[0-9A-F]{4}$ ]] || fail "Invalid BOOT_ID in config"
[[ -x "${EFIBOOTMGR}" ]] || fail "efibootmgr not found at ${EFIBOOTMGR}"

log "=== Reboot to Batocera (Boot${BOOT_ID}) ==="

# --- 1. Is the key plugged in? ---------------------------------------------
grep -qxF "${PART_UUID}" <<< "$(lsblk -rno PARTUUID | tr '[:upper:]' '[:lower:]')" \
  || fail "Batocera key (PARTUUID ${PART_UUID}) is not plugged in"

# --- 2. Does Boot#### still point to this key? -----------------------------
# Reading EFI variables normally works without root; skip the check if not.
if entries="$("${EFIBOOTMGR}" -v 2>/dev/null)"; then
  line="$(grep -i "^Boot${BOOT_ID}" <<< "${entries}" || true)"
  [[ -n "${line}" ]] || fail "Boot${BOOT_ID} no longer exists (firmware may have removed it): re-run install.sh"
  [[ "${line,,}" == *"${MATCHER}"* ]] || fail "Boot${BOOT_ID} no longer points to the Batocera key: re-run install.sh"
else
  log "WARNING: cannot read EFI entries as user, skipping entry check"
fi

# --- 3. Set BootNext and verify --------------------------------------------
sudo -n "${EFIBOOTMGR}" -n "${BOOT_ID}" >/dev/null 2>&1 \
  || fail "sudo efibootmgr -n ${BOOT_ID} refused (sudoers rule missing or Boot id changed: re-run install.sh)"

if next="$("${EFIBOOTMGR}" 2>/dev/null | awk '/^BootNext:/ {print toupper($2)}')"; then
  [[ -z "${next}" || "${next}" == "${BOOT_ID}" ]] || fail "BootNext is ${next}, expected ${BOOT_ID}"
fi
log "BootNext set to ${BOOT_ID}"

if (( NO_REBOOT )); then
  log "No-reboot mode: BootNext set, not rebooting."
  exit 0
fi

log "Rebooting into Batocera..."
systemctl reboot
