#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run this script with sudo: sudo bash $0"
    exit 1
fi

# Detect the target non-root user (defaults to SUDO_USER or 'pi')
TARGET_USER="${SUDO_USER:-pi}"
TARGET_HOME=$(getent passwd "${TARGET_USER}" | cut -d: -f6)
KIOSK_DIR="${TARGET_HOME}/kiosk"

if [[ -z "${TARGET_HOME}" || ! -d "${TARGET_HOME}" ]]; then
    echo "Error: Could not find home directory for user '${TARGET_USER}'."
    exit 1
fi

echo "Configuring kiosk mode for user: ${TARGET_USER} (${TARGET_HOME})"

# 1. Install Chromium and cursor-hiding dependencies
echo "Installing Chromium and kiosk utilities..."
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y chromium unclutter wtype

# Detect Chromium binary name (chromium vs chromium-browser)
CHROMIUM_BIN=$(command -v chromium || command -v chromium-browser || true)
if [[ -z "${CHROMIUM_BIN}" ]]; then
    echo "Error: Chromium binary not found after installation."
    exit 1
fi

# 3. Create a resilient Chromium launcher script (auto-restarts if Chromium exits)
cat << EOF > "${KIOSK_DIR}/launch_kiosk.sh"
#!/usr/bin/env bash

# Hide cursor on X11 if running X11
if [[ "\${XDG_SESSION_TYPE:-}" == "x11" ]] && command -v unclutter >/dev/null 2>&1; then
    unclutter -idle 0.5 -root &
fi

# Clear any previous Chromium crash flags so restore popups never appear
CHROMIUM_PREFS="${TARGET_HOME}/.config/chromium/Default/Preferences"
if [[ -f "\${CHROMIUM_PREFS}" ]]; then
    sed -i 's/"exited_cleanly":false/"exited_cleanly":true/' "\${CHROMIUM_PREFS}" || true
    sed -i 's/"exit_type":"Crashed"/"exit_type":"Normal"/' "\${CHROMIUM_PREFS}" || true
fi

# Loop keeps the kiosk running even if Chromium crashes or is closed
while true; do
    ${CHROMIUM_BIN} \\
        --kiosk \\
        --noerrdialogs \\
        --disable-infobars \\
        --no-first-run \\
        --disable-session-crashed-bubble \\
        --disable-features=TranslateUI \\
        --check-for-update-interval=31536000 \\
        --overscroll-history-navigation=0 \\
        "file://${KIOSK_DIR}/index.html"
    sleep 2
done
EOF

chmod +x "${KIOSK_DIR}/launch_kiosk.sh"
chown -R "${TARGET_USER}:${TARGET_USER}" "${KIOSK_DIR}"

# 4. Enable Desktop Auto-Login via raspi-config non-interactive mode
echo "Enabling Desktop Auto-Login..."
raspi-config nonint do_boot_behaviour B4

# 5. Disable Screen Blanking (CLI + Wayland/labwc + X11)
echo "Disabling Screen Blanking..."
raspi-config nonint do_blanking 1 || true

# Ensure consoleblank=0 is set in /boot/firmware/cmdline.txt (or /boot/cmdline.txt)
CMDLINE_FILE="/boot/firmware/cmdline.txt"
[[ ! -f "${CMDLINE_FILE}" ]] && CMDLINE_FILE="/boot/cmdline.txt"
if [[ -f "${CMDLINE_FILE}" ]] && ! grep -q "consoleblank=0" "${CMDLINE_FILE}"; then
    sed -i 's/$/ consoleblank=0/' "${CMDLINE_FILE}"
fi

# 6. Configure Autostart for Wayland (labwc) AND X11 (.desktop)
# Wayland / labwc autostart (default on Raspberry Pi OS Bookworm / Trixie)
LABWC_DIR="${TARGET_HOME}/.config/labwc"
mkdir -p "${LABWC_DIR}"

# Remove any swayidle screen-blanking entries if present in labwc autostart
if [[ -f "${LABWC_DIR}/autostart" ]]; then
    sed -i '/swayidle/d' "${LABWC_DIR}/autostart"
    sed -i '/launch_kiosk.sh/d' "${LABWC_DIR}/autostart"
fi
echo "${KIOSK_DIR}/launch_kiosk.sh &" >> "${LABWC_DIR}/autostart"

# Hide cursor in labwc if rc.xml doesn't already configure it
if [[ ! -f "${LABWC_DIR}/rc.xml" ]]; then
    cat << 'EOF' > "${LABWC_DIR}/rc.xml"
<?xml version="1.0"?>
<labwc_config>
  <core>
    <hideCursor>yes</hideCursor>
  </core>
</labwc_config>
EOF
fi

# X11 / LXDE fallback autostart (.desktop) — only triggers if NOT running Wayland
AUTOSTART_DIR="${TARGET_HOME}/.config/autostart"
mkdir -p "${AUTOSTART_DIR}"
cat << EOF > "${AUTOSTART_DIR}/kiosk.desktop"
[Desktop Entry]
Type=Application
Name=Clinic Kiosk
Exec=sh -c '[ "\$XDG_SESSION_TYPE" != "wayland" ] && ${KIOSK_DIR}/launch_kiosk.sh'
EOF

chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config"

echo "----------------------------------------------------"
echo "Kiosk setup complete for ${TARGET_USER}."
echo "1. Copy your slide HTML files and PNG QR codes into: ${KIOSK_DIR}/"
echo "2. Reboot the Pi to start the kiosk: sudo reboot"
