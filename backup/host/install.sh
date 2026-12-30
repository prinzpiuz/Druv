#!/bin/bash
# Installs the homelab backup on the host. Safe to run again: it updates the
# programs, scripts and profiles, and never overwrites a file in secrets/.
#
# sudo backup/host/install.sh              install or update everything
# sudo backup/host/install.sh --tools-only only restic, resticprofile and sqlite3
#                                          (enough to start a restore)
#
# Timers are not started here. See docs/backup.md.
set -euo pipefail

RED='\033[0;31m'
CYAN='\033[0;36m'
GREEN='\033[0;32m'
NC='\033[0m'

error_log() { echo -e "${RED}$1${NC}" >&2; }
warning_log() { echo -e "${CYAN}$1${NC}"; }
success_log() { echo -e "${GREEN}$1${NC}"; }

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG_DIR=/etc/resticprofile
SECRETS=$CONFIG_DIR/secrets
SECRET_FILES=(druv.pass e470.pass b2-druv.pass b2-druv.repo b2-e470.pass b2-e470.repo)

if [ "$(id -u)" -ne 0 ]; then
    error_log "Run this with sudo."
    exit 1
fi
if [ "$(dpkg --print-architecture)" != "amd64" ]; then
    error_log "The pinned checksums are for amd64 only."
    exit 1
fi

# shellcheck source=../../version.env disable=SC1091
. "$HERE/../../version.env"

install_tools() {
    local tmp
    apt-get install -y sqlite3 curl bzip2 > /dev/null
    tmp=$(mktemp -d)
    # shellcheck disable=SC2064
    trap "rm -rf '$tmp'" EXIT

    curl -fsSL -o "$tmp/restic.bz2" \
        "https://github.com/restic/restic/releases/download/v$RESTIC_VERSION/restic_${RESTIC_VERSION}_linux_amd64.bz2"
    curl -fsSL -o "$tmp/resticprofile.tar.gz" \
        "https://github.com/creativeprojects/resticprofile/releases/download/v$RESTICPROFILE_VERSION/resticprofile_${RESTICPROFILE_VERSION}_linux_amd64.tar.gz"
    sha256sum --check --quiet <<SUMS
$RESTIC_SHA256  $tmp/restic.bz2
$RESTICPROFILE_SHA256  $tmp/resticprofile.tar.gz
SUMS
    bunzip2 "$tmp/restic.bz2"
    tar -xzf "$tmp/resticprofile.tar.gz" -C "$tmp" resticprofile
    install -o root -g root -m 755 "$tmp/restic" "$tmp/resticprofile" /usr/local/bin/
    success_log "Installed restic $RESTIC_VERSION and resticprofile $RESTICPROFILE_VERSION."
}

install_config() {
    # Copied, not linked: root must not run files the druv user can change.
    install -d -o root -g root -m 700 "$CONFIG_DIR" "$SECRETS"
    install -o root -g root -m 600 "$HERE/profiles.yaml" "$HERE/excludes.txt" "$CONFIG_DIR/"
    install -o root -g root -m 755 "$HERE/backup-dump" "$HERE/backup-notify" "$HERE/backup-restore-data" "$HERE/backup-smart" "$HERE/backup-report" /usr/local/sbin/
    install -o root -g root -m 644 "$HERE/backup-report.service" "$HERE/backup-report.timer" /etc/systemd/system/
    systemctl daemon-reload

    local name
    for name in b2-druv b2-e470; do
        [ -f "$SECRETS/$name.env" ] || install -m 600 "$HERE/b2.env.sample" "$SECRETS/$name.env"
    done
    [ -f "$SECRETS/notify.env" ] || install -m 600 "$HERE/notify.env.sample" "$SECRETS/notify.env"
    for name in "${SECRET_FILES[@]}"; do
        [ -f "$SECRETS/$name" ] || install -m 600 /dev/null "$SECRETS/$name"
        [ -s "$SECRETS/$name" ] || warning_log "Fill in $SECRETS/$name"
    done
    success_log "Installed profiles in $CONFIG_DIR and scripts in /usr/local/sbin."
}

install_tools
if [ "${1:-}" != "--tools-only" ]; then
    install_config
    success_log "Next: docs/backup.md."
fi
