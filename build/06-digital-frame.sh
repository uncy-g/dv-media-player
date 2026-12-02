#!/usr/bin/env bash
#
# 06-digital-frame.sh
# Install a full-screen photo slideshow for a DV media player.
#
# Core DV media-player build component.
# Run from the dv-media-player repository:
#   sudo bash build/06-digital-frame.sh
#
set -Eeuo pipefail

readonly PHOTO_DIR="/opt/dv/share/photos"
readonly BIN_DIR="/opt/dv/bin"
readonly CONFIG_DIR="/opt/dv/etc/dv-media-player/digital-frame"
readonly CONFIG_FILE="${CONFIG_DIR}/digital-frame.conf"
readonly SAMPLE_CONFIG="${CONFIG_DIR}/digital-frame-sample.conf"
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
[[ -n "$PLAYER_HOME" && -d "$PLAYER_HOME" ]] || \
    die "Could not determine home directory for $PLAYER_USER."

log "Installing feh, xrandr and download utilities"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y feh x11-xserver-utils curl ca-certificates

log "Creating photo, configuration and application directories"
install -d -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0755 "$PHOTO_DIR"
install -d -m 0755 "$BIN_DIR" "$CONFIG_DIR" "$APP_DIR"

# Create a sample only. The runtime uses defaults unless the operator
# explicitly copies this file to digital-frame.conf and edits it.
if [[ ! -e "$SAMPLE_CONFIG" ]]; then
    cat > "$SAMPLE_CONFIG" <<'CONFIG'
# DV digital photo frame configuration sample
#
# To use:
#   cp digital-frame-sample.conf digital-frame.conf
#
# Set SCREEN to the exact monitor name from: xrandr --listmonitors
# Leave empty to use feh's default display.
SCREEN=""

# Seconds between photos
INTERVAL=30

# Randomise slideshow order: true or false
RANDOMIZE=true
CONFIG
    chmod 0644 "$SAMPLE_CONFIG"
    log "Created sample configuration: $SAMPLE_CONFIG"
else
    log "Keeping existing sample configuration: $SAMPLE_CONFIG"
fi

# NASA Goddard Scientific Visualization Studio sample images.
# Existing files are retained, so user photos are never overwritten.
download_sample() {
    local filename="$1"
    local url="$2"
    local destination="${PHOTO_DIR}/${filename}"
    local temporary

    if [[ -s "$destination" ]]; then
        log "Keeping existing photo: $filename"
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
