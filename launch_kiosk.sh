#!/usr/bin/env bash

# Hide cursor on X11 if running X11
if [[ "${XDG_SESSION_TYPE:-}" == "x11" ]] && command -v unclutter >/dev/null 2>&1; then
    unclutter -idle 0.5 -root &
fi

# Clear any previous Chromium crash flags so restore popups never appear
CHROMIUM_PREFS="/home/pi/.config/chromium/Default/Preferences"
if [[ -f "${CHROMIUM_PREFS}" ]]; then
    sed -i 's/"exited_cleanly":false/"exited_cleanly":true/' "${CHROMIUM_PREFS}" || true
    sed -i 's/"exit_type":"Crashed"/"exit_type":"Normal"/' "${CHROMIUM_PREFS}" || true
fi

# Loop keeps the kiosk running even if Chromium crashes or is closed
while true; do
    /usr/bin/chromium \
        --kiosk \
        --noerrdialogs \
        --disable-infobars \
        --no-first-run \
        --disable-session-crashed-bubble \
        --disable-features=TranslateUI \
        --check-for-update-interval=31536000 \
        --overscroll-history-navigation=0 \
        "file:///home/pi/kiosk/index.html"
    sleep 2
done
