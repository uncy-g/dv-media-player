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

# Refresh the sample on every install for review.
# Never create or overwrite the live digital-frame.conf.
cat > "$SAMPLE_CONFIG" <<'CONFIG'
# DV digital photo frame configuration sample
#
# Copy this file to digital-frame.conf to activate these defaults.
# Command-line options supplied to dv-photos override these values.
#
# Exact connected XRandR output name, e.g. "VGA-1" or "LVDS-1".
# Empty means let feh use the default display.
DEFAULT_SCREEN=""

# Seconds between photos
DEFAULT_INTERVAL=30

# true = random order; false = sequential order
DEFAULT_RANDOMIZE=true
CONFIG
chmod 0644 "$SAMPLE_CONFIG"
log "Refreshed sample configuration: $SAMPLE_CONFIG"
log "Leaving live configuration untouched: $CONFIG_FILE"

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

download_sample \
    "sample-earthrise.jpg" \
    "https://svs.gsfc.nasa.gov/vis/a010000/a010900/a010951/earthrise.2121.jpg"

download_sample \
    "sample-flame-nebula.jpg" \
    "https://svs.gsfc.nasa.gov/vis/a010000/a011500/a011584/s1-1920.jpg"

CREDITS_FILE="${PHOTO_DIR}/SAMPLE-PHOTOS.txt"
if [[ ! -e "$CREDITS_FILE" ]]; then
    cat > "$CREDITS_FILE" <<'CREDITS'
Sample photographs supplied with the DV digital-frame build
===========================================================

1. Earthrise 2.0
   NASA Goddard Scientific Visualization Studio
   https://svs.gsfc.nasa.gov/10951/
   Credit: NASA's Goddard Space Flight Center

2. Flame Nebula
   NASA Goddard Scientific Visualization Studio
   https://svs.gsfc.nasa.gov/11584/
   Credit: NASA/DSS

Retain these credits and check the source page for item-specific notices
before redistributing the images separately.
CREDITS
    chown "$PLAYER_USER:$PLAYER_GROUP" "$CREDITS_FILE"
    chmod 0644 "$CREDITS_FILE"
fi

log "Installing dv-photos runtime launcher"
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

# Precedence: command line > optional live config > built-in defaults.
DEFAULT_SCREEN=""
DEFAULT_INTERVAL=30
DEFAULT_RANDOMIZE=true

if [[ -r "$CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$CONFIG_FILE"
fi

SCREEN="${DEFAULT_SCREEN:-}"
INTERVAL="${DEFAULT_INTERVAL:-30}"
RANDOMIZE="${DEFAULT_RANDOMIZE:-true}"
FEH_ARGS=()

usage() {
    cat <<'USAGE'
Usage: dv-photos [options] [-- feh-options...]

Options:
  --screen NAME       Select an exact connected XRandR output name
  --interval SECONDS  Set slideshow interval
  --randomize         Randomise photo order
  --sequential        Use sequential photo order
  -h, --help          Show this help

Precedence: command-line options override digital-frame.conf,
which overrides the built-in defaults.
USAGE
}

while (($#)); do
    case "$1" in
        --screen)
            (($# >= 2)) || { echo "--screen requires a monitor name" >&2; exit 2; }
            SCREEN="$2"; shift 2 ;;
        --interval)
            (($# >= 2)) || { echo "--interval requires seconds" >&2; exit 2; }
            INTERVAL="$2"; shift 2 ;;
        --randomize)
            RANDOMIZE=true; shift ;;
        --sequential)
            RANDOMIZE=false; shift ;;
        -h|--help)
            usage; exit 0 ;;
        --)
            shift
            FEH_ARGS+=("$@")
            break ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2 ;;
    esac
done

[[ "$INTERVAL" =~ ^[1-9][0-9]*$ ]] || {
    echo "Interval must be a positive integer (got '$INTERVAL')." >&2
    exit 1
}

case "${RANDOMIZE,,}" in
    true|yes|1) RANDOM_ARGS=(--randomize) ;;
    false|no|0) RANDOM_ARGS=() ;;
    *) echo "DEFAULT_RANDOMIZE must be true or false in $CONFIG_FILE" >&2; exit 1 ;;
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

    # Resolve the exact XRandR output name to its connected geometry.
    SCREEN_GEOMETRY="$(xrandr --query | awk -v wanted="$SCREEN" '
        $1 == wanted && $2 == "connected" {
            for (i = 3; i <= NF; i++) {
                if ($i ~ /^[0-9]+x[0-9]+[+-][0-9]+[+-][0-9]+$/) {
                    print $i
                    exit
                }
            }
        }
        $1 == wanted && $2 == "connected" && $3 == "primary" {
            for (i = 4; i <= NF; i++) {
                if ($i ~ /^[0-9]+x[0-9]+[+-][0-9]+[+-][0-9]+$/) {
                    print $i
                    exit
                }
            }
        }
    ')"

    [[ -n "$SCREEN_GEOMETRY" ]] || {
        echo "Connected XRandR output '$SCREEN' was not found or has no geometry." >&2
        echo "Connected outputs:" >&2
        xrandr --query | awk '$2 == "connected" {print $1, $0}' >&2
        exit 1
    }
    SCREEN_ARGS=(--geometry "$SCREEN_GEOMETRY")
fi

exec feh --fullscreen --auto-zoom --hide-pointer \
    --slideshow-delay "$INTERVAL" \
    "${RANDOM_ARGS[@]}" "${SCREEN_ARGS[@]}" \
    --recursive "$PHOTO_DIR" "${FEH_ARGS[@]}"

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
StartupNotify=true
EOF_DESKTOP
chmod 0644 "${APP_DIR}/dv-photos.desktop"

DESKTOP_DIR="${PLAYER_HOME}/Desktop"
if [[ -d "$DESKTOP_DIR" ]]; then
    DESKTOP_SHORTCUT="${DESKTOP_DIR}/Digital Photo Frame.desktop"
    PLAYER_UID="$(id -u "$PLAYER_USER")"

    # Install the final desktop file before calculating its XFCE checksum.
    install -o "$PLAYER_USER" -g "$PLAYER_GROUP" -m 0755 \
        "${APP_DIR}/dv-photos.desktop" "$DESKTOP_SHORTCUT"

    if command -v gio >/dev/null 2>&1 && \
       [[ -S "/run/user/${PLAYER_UID}/bus" ]]; then
        log "Setting XFCE desktop launcher trust metadata"
        runuser -u "$PLAYER_USER" -- env \
            HOME="$PLAYER_HOME" \
            XDG_RUNTIME_DIR="/run/user/${PLAYER_UID}" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${PLAYER_UID}/bus" \
            bash -c '
                set -e
                shortcut="$1"
                gio set -t string "$shortcut" metadata::trusted true
                checksum="$(sha256sum "$shortcut" | awk "{print \$1}")"
                gio set -t string "$shortcut" metadata::xfce-exe-checksum "$checksum"
                touch "$shortcut"
                gio info -a metadata::trusted,metadata::xfce-exe-checksum "$shortcut"
            ' _ "$DESKTOP_SHORTCUT"
    else
        log "WARNING: XFCE session bus unavailable; desktop trust metadata not set."
        log "Run the trust commands for '$DESKTOP_SHORTCUT' from the logged-in desktop session."
    fi
fi

log "Digital photo frame installed."
log "Sample configuration: $SAMPLE_CONFIG"
log "Optional live configuration (not created or overwritten): $CONFIG_FILE"
log "Precedence: command line > live config > built-in defaults"
log "Photo directory: $PHOTO_DIR"
log "Launch with: dv-photos"
log "This build does not enable automatic startup or change display blanking."
