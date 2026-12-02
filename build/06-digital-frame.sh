cat > "${BIN_DIR}/dv-photos" <<'LAUNCHER_SCRIPT'
#!/usr/bin/env bash
set -Eeuo pipefail

PHOTO_DIR="/opt/dv/share/photos"
CONFIG_FILE="/opt/dv/etc/dv-media-player/digital-frame/digital-frame.conf"

command -v feh >/dev/null 2>&1 || {
    echo "feh is not installed. Run the digital-frame build script." >&2
    exit 1
}
[[ -d "$PHOTO_DIR" ]] || {
    echo "Photo directory does not exist: $PHOTO_DIR" >&2
    exit 1
}

# Defaults apply when no active config has been created.
SCREEN=""
INTERVAL=30
RANDOMIZE=true

# Optional local config. The build creates only the sample file.
if [[ -r "$CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$CONFIG_FILE"
fi

SCREEN="${SCREEN:-}"
INTERVAL="${INTERVAL:-30}"
RANDOMIZE="${RANDOMIZE:-true}"

[[ "$INTERVAL" =~ ^[1-9][0-9]*$ ]] || {
    echo "INTERVAL must be a positive integer in $CONFIG_FILE" >&2
    exit 1
}

case "${RANDOMIZE,,}" in
    true|yes|1) RANDOM_ARGS=(--randomize) ;;
    false|no|0) RANDOM_ARGS=() ;;
    *) echo "RANDOMIZE must be true or false in $CONFIG_FILE" >&2; exit 1 ;;
esac

PHOTO_FOUND="$(find "$PHOTO_DIR" -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
       -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.webp' \) \
    -print -quit)"
[[ -n "$PHOTO_FOUND" ]] || {
    echo "No photos found in $PHOTO_DIR" >&2
    exit 1
}

SCREEN_ARGS=()
if [[ -n "$SCREEN" ]]; then
    command -v xrandr >/dev/null 2>&1 || {
        echo "xrandr is required to select screen '$SCREEN'." >&2
        exit 1
    }

    # feh requires a numeric Xinerama index; resolve the configured
    # xrandr monitor name at runtime.
    MONITOR_INDEX="$(xrandr --listmonitors | awk -v wanted="$SCREEN" '
        NR > 1 {
            index_field = $1
            sub(/:$/, "", index_field)
            name = $2
            sub(/^[+*!]+/, "", name)
            if (name == wanted) {
                print index_field
                exit
            }
        }
    ')"

    [[ -n "$MONITOR_INDEX" ]] || {
        echo "Screen '$SCREEN' was not found in xrandr --listmonitors." >&2
        echo "Available monitors:" >&2
        xrandr --listmonitors >&2
        exit 1
    }
    SCREEN_ARGS=(--xinerama-index "$MONITOR_INDEX")
fi

exec feh --fullscreen --auto-zoom --hide-pointer \
    --slideshow-delay "$INTERVAL" \
    "${RANDOM_ARGS[@]}" "${SCREEN_ARGS[@]}" \
    --recursive "$PHOTO_DIR" "$@"
LAUNCHER_SCRIPT
chmod 0755 "${BIN_DIR}/dv-photos"
ln -sfn "${BIN_DIR}/dv-photos" "$LAUNCHER"

log "Creating desktop application entry"
cat > "${APP_DIR}/dv-photos.desktop" <<EOF_DESKTOP
[Desktop Entry]
Version=1.0
Type=Application
Name=Digital Photo Frame
Comment=Display a full-screen photo slideshow
Exec=${LAUNCHER}
Icon=feh
Terminal=false
Categories=Graphics;Utility;
StartupNotify=false
EOF_DESKTOP
chmod 0644 "${APP_DIR}/dv-photos.desktop"

DESKTOP_DIR="${PLAYER_HOME}/Desktop"
if [[ -d "$DESKTOP_DIR" ]]; then
    install -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0755 \
        "${APP_DIR}/dv-photos.desktop" \
        "${DESKTOP_DIR}/Digital Photo Frame.desktop"

    if command -v gio >/dev/null 2>&1; then
        runuser -u "$PLAYER_USER" -- gio set \
            "${DESKTOP_DIR}/Digital Photo Frame.desktop" \
            metadata::trusted true >/dev/null 2>&1 || true
    fi
fi

log "Digital photo frame installed."
log "Sample configuration: $SAMPLE_CONFIG"
log "Active configuration is optional: $CONFIG_FILE"
log "Defaults: SCREEN unset, INTERVAL=30, RANDOMIZE=true"
log "Photo directory: $PHOTO_DIR"
log "Launch with: dv-photos"
log "This build does not enable automatic startup or change display blanking."
