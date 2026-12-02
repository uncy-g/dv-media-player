#!/usr/bin/env bash
#
# 06-digital-frame.sh
# Install a simple full-screen photo slideshow for a DV media player.
#
# Core DV media-player build component.
# Run from the dv-media-player repository:
#   sudo bash build/06-digital-frame.sh
#
set -Eeuo pipefail

readonly PHOTO_DIR="/opt/dv/share/photos"
readonly BIN_DIR="/opt/dv/bin"
readonly APP_DIR="/opt/dv/share/applications"
readonly LAUNCHER="/usr/local/bin/dv-photos"

log() { printf '[digital-frame] %s\n' "$*"; }
die() { printf '[digital-frame] ERROR: %s\n' "$*" >&2; exit 1; }

[[ "${EUID}" -eq 0 ]] || die "Run this script with sudo."

PLAYER_USER="${SUDO_USER:-}"
[[ -n "$PLAYER_USER" && "$PLAYER_USER" != "root" ]] || \
    PLAYER_USER="$(logname 2>/dev/null || true)"
[[ -n "$PLAYER_USER" && "$PLAYER_USER" != "root" ]] || \
    die "Could not determine the desktop user. Run with sudo from the player account."

id "$PLAYER_USER" >/dev/null 2>&1 || die "User does not exist: $PLAYER_USER"
PLAYER_GROUP="$(id -gn "$PLAYER_USER")"
PLAYER_HOME="$(getent passwd "$PLAYER_USER" | cut -d: -f6)"
[[ -n "$PLAYER_HOME" && -d "$PLAYER_HOME" ]] || die "Could not determine home directory for $PLAYER_USER."

log "Installing feh and download utilities"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y feh curl ca-certificates

log "Creating photo and application directories"
install -d -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0755 "$PHOTO_DIR"
install -d -m 0755 "$BIN_DIR" "$APP_DIR"

download_sample() {
    local filename="$1"
    local url="$2"
    local destination="${PHOTO_DIR}/${filename}"
    local temporary

    if [[ -s "$destination" ]]; then
        log "Keeping existing sample/photo: $filename"
        return
    fi

    temporary="$(mktemp "${PHOTO_DIR}/.${filename}.XXXXXX")"
    if curl --fail --location --silent --show-error \
        --retry 3 --output "$temporary" "$url"; then
        install -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0644 \
            "$temporary" "$destination"
        rm -f "$temporary"
        log "Downloaded $filename"
    else
        rm -f "$temporary"
        die "Could not download sample image: $filename"
    fi
}

# NASA Goddard Scientific Visualization Studio sample images.
download_sample \
    "sample-earthrise.jpg" \
    "https://svs.gsfc.nasa.gov/vis/a010000/a010900/a010951/earthrise.2121.jpg"

download_sample \
    "sample-flame-nebula.jpg" \
    "https://svs.gsfc.nasa.gov/vis/a010000/a011500/a011584/s1-1920.jpg"

# Retain image credits.
CREDITS_FILE="${PHOTO_DIR}/SAMPLE-PHOTOS.txt"
if [[ ! -e "$CREDITS_FILE" ]]; then
    cat > "$CREDITS_FILE" <<'EOF'
Sample photographs supplied with the DV digital-frame build
===========================================================

1. Earthrise 2.0
   NASA Goddard Scientific Visualization Studio
   https://svs.gsfc.nasa.gov/10951/

2. Flame Nebula
   NASA Goddard Scientific Visualization Studio
   https://svs.gsfc.nasa.gov/11584/
   Credit: NASA/DSS

Retain these credits and check the source pages for item-specific
notices before redistributing images separately.
EOF
    chown "$PLAYER_USER:$PLAYER_GROUP" "$CREDITS_FILE"
    chmod 0644 "$CREDITS_FILE"
fi

log "Installing dv-photos runtime launcher"
cat > "${BIN_DIR}/dv-photos" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

PHOTO_DIR="/opt/dv/share/photos"
SLIDESHOW_DELAY="${DV_PHOTO_INTERVAL:-30}"

command -v feh >/dev/null 2>&1 || {
    echo "feh is not installed. Run the digital-frame build script." >&2
    exit 1
}

[[ -d "$PHOTO_DIR" ]] || {
    echo "Photo directory does not exist: $PHOTO_DIR" >&2
    exit 1
}

PHOTO_FOUND="$(find "$PHOTO_DIR" -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
       -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.webp' \) \
    -print -quit)"

if [[ -z "$PHOTO_FOUND" ]]; then
    echo "No photos found in $PHOTO_DIR" >&2
    exit 1
fi

exec feh --fullscreen --auto-zoom --randomize \
    --slideshow-delay "$SLIDESHOW_DELAY" \
    --hide-pointer --recursive "$PHOTO_DIR" "$@"
EOF
chmod 0755 "${BIN_DIR}/dv-photos"
ln -sfn "${BIN_DIR}/dv-photos" "$LAUNCHER"

log "Creating desktop application entry"
cat > "${APP_DIR}/dv-photos.desktop" <<EOF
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
EOF
chmod 0644 "${APP_DIR}/dv-photos.desktop"

DESKTOP_DIR="${PLAYER_HOME}/Desktop"
if [[ -d "$DESKTOP_DIR" ]]; then
    install -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0755 \
        "${APP_DIR}/dv-photos.desktop" \
        "${DESKTOP_DIR}/Digital Photo Frame.desktop"

    if command -v gio >/dev/null 2>&1; then
        sudo -u "$PLAYER_USER" gio set \
            "${DESKTOP_DIR}/Digital Photo Frame.desktop" \
            metadata::trusted true >/dev/null 2>&1 || true
    fi
fi

log "Digital photo frame installed."
log "Photo directory: $PHOTO_DIR"
log "Launch with: dv-photos"
log "Slideshow interval: 30 seconds (override with DV_PHOTO_INTERVAL)"
log "Automatic startup and display blanking are unchanged."