#!/bin/bash
# Prepare a Debian host to run this repo's stacks. See docs/post-install.md.
#
# Safe to run again on a running server: it only creates what is missing and
# never changes the owner or mode of anything that already exists.
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

error_log() {
    echo -e "${RED}$1${NC}"
}

warning_log() {
    echo -e "${CYAN}$1${NC}"
}

success_log() {
    echo -e "${GREEN}$1${NC}"
}

REPO_URL=https://github.com/prinzpiuz/Druv.git
# Containers run as 1000:1000 (PUID/PGID and user: in the compose files).
CONTAINER_UID=1000
SKIP_UPGRADE=0
SKIP_TAILSCALE=0
WARNINGS=0

# Folders the stacks bind-mount. Keep in step with the compose files; see
# docs/post-install.md for the command that lists every mount.
# Not listed on purpose:
# - /data/postgres, /data/dawarich/dawarich_db_data, /data/couchdb: the
#   database images create these and set their own owner and mode. Postgres
#   refuses to start if its data folder is readable by others.
# - /mnt/system_backup: the Backrest repository disk. Mount it yourself.
CONFIG_DIRS=(
    /configs/audiobookshelf
    /configs/backrest/cache
    /configs/backrest/config
    /configs/backrest/data
    /configs/bazarr
    /configs/beszel_agent_data
    /configs/beszel_server_data/beszel_data
    /configs/beszel_server_data/beszel_socket
    /configs/beszel_socket
    /configs/BloTils_Data
    /configs/calibre-web-automated
    /configs/filebrowser/data
    /configs/flaresolverr
    /configs/gluetun
    /configs/jackett
    /configs/jellyfin
    /configs/linkding
    /configs/music-sync
    /configs/myspeed
    /configs/myspeed_no_vpn
    /configs/navidrome/plugins
    /configs/prowlarr
    /configs/qbit
    /configs/radarr
    /configs/recyclarr
    /configs/seerr
    /configs/shelfmark
    /configs/slskd
    /configs/sonarr
    /configs/soulbeet
    /configs/uptime-kuma/data
)

DATA_DIRS=(
    /data/torrents/books
    /data/torrents/movies
    /data/torrents/music
    /data/torrents/tv
    /data/media/movies
    /data/media/tv
    /data/media/music
    /data/media/personal_movie
    /data/media/personal_tv
    /data/media/books/audiobooks
    /data/media/books/ebooks
    /data/media/books/ingest
    /data/media/books/podcasts
    /data/music-retired
    /data/slskd/downloads
    /data/audiobookshelf/metadata
    /data/BloTils_Data
    /data/dawarich/dawarich_public
    /data/dawarich/dawarich_shared
    /data/dawarich/dawarich_storage
    /data/dawarich/dawarich_watched
    /data/n8n_data
    /jellyfin_cache
)

help() {
    echo "Usage: sudo $0 [--skip-upgrade] [--skip-tailscale]"
    echo ""
    echo "Options:"
    echo "  --skip-upgrade     Do not run apt upgrade (useful when re-running on a live server)."
    echo "  --skip-tailscale   Do not install or log in to Tailscale."
    echo "  --help             Show this help."
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --skip-upgrade) SKIP_UPGRADE=1 ;;
            --skip-tailscale) SKIP_TAILSCALE=1 ;;
            --help | -h)
                help
                exit 0
                ;;
            *)
                error_log "Unknown option: $1"
                help
                exit 1
                ;;
        esac
        shift
    done
}

check_host() {
    if [ "$(id -u)" -ne 0 ]; then
        error_log "This script must be run as root: sudo $0"
        exit 1
    fi

    # $USER is root under sudo, which made root the owner of /data and /configs
    # and put root, not the owner, in the docker group.
    TARGET_USER=${SUDO_USER:-}
    if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
        error_log "Run this with sudo from the account that will run the stacks, not as root directly."
        exit 1
    fi
    TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
    COMPOSE_DIR="$TARGET_HOME/druv_setup"

    if [ "$(id -u "$TARGET_USER")" -ne "$CONTAINER_UID" ]; then
        warning_log "Warning: $TARGET_USER has UID $(id -u "$TARGET_USER"), but the containers run as $CONTAINER_UID."
        warning_log "Folders will belong to $TARGET_USER; containers running as $CONTAINER_UID may not be able to write to them."
        WARNINGS=$((WARNINGS + 1))
    fi

    # shellcheck disable=SC1091
    . /etc/os-release
    if [ "${ID:-}" != "debian" ]; then
        error_log "This script supports Debian only (found: ${ID:-unknown})."
        exit 1
    fi
    CODENAME=$VERSION_CODENAME
    success_log "Host: Debian $VERSION_ID ($CODENAME), stacks owned by $TARGET_USER."
}

upgrade_system() {
    if [ "$SKIP_UPGRADE" -eq 1 ]; then
        warning_log "Skipping system upgrade (--skip-upgrade)."
        return 0
    fi
    success_log "Updating the system..."
    apt-get update
    apt-get upgrade -y
    apt-get full-upgrade -y
    apt-get autoremove -y
    apt-get autoclean
    success_log "System updated."
}

install_packages() {
    # git: clone and pull this repo. python3 (3.11+): tools/miniflux/sync_feeds.py.
    # jq: commands in the docs.
    success_log "Installing base packages..."
    apt-get install -y ca-certificates curl gnupg git python3 jq
    success_log "Base packages installed."
}

install_docker() {
    success_log "Installing Docker..."
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $CODENAME stable" \
        > /etc/apt/sources.list.d/docker.list
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    groupadd -f docker
    if grep -qw docker <<< "$(id -nG "$TARGET_USER")"; then
        success_log "$TARGET_USER is already in the docker group."
    else
        usermod -aG docker "$TARGET_USER"
        warning_log "Added $TARGET_USER to the docker group. Log out and in again for it to take effect."
    fi
    success_log "Docker installed: $(docker --version)."
}

# Create a folder and any missing parents. Only folders this creates get
# TARGET_USER as owner and mode 775; existing folders are left as they are.
ensure_dir() {
    local target=$1 path="" part
    local IFS=/
    for part in $target; do
        [ -z "$part" ] && continue
        path="$path/$part"
        if [ ! -e "$path" ]; then
            mkdir "$path"
            chown "$TARGET_USER:$TARGET_USER" "$path"
            chmod 775 "$path"
            CREATED=$((CREATED + 1))
        fi
    done
}

create_directories() {
    success_log "Creating folders for the stacks..."
    CREATED=0
    local dir
    for dir in "${CONFIG_DIRS[@]}" "${DATA_DIRS[@]}"; do
        ensure_dir "$dir"
    done
    success_log "Folders ready ($CREATED created, existing ones unchanged)."
}

clone_repo() {
    if [ -d "$COMPOSE_DIR/.git" ]; then
        success_log "Repo already at $COMPOSE_DIR."
    else
        success_log "Cloning the repo to $COMPOSE_DIR..."
        sudo -u "$TARGET_USER" git clone "$REPO_URL" "$COMPOSE_DIR"
    fi

    # Copy each .env.sample to .env when .env is missing. Never overwrites.
    local sample env
    while IFS= read -r sample; do
        env="${sample%.sample}"
        if [ ! -f "$env" ]; then
            sudo -u "$TARGET_USER" cp "$sample" "$env"
            chmod 600 "$env"
            warning_log "Created ${env#"$COMPOSE_DIR"/} from its sample: fill in the values."
            WARNINGS=$((WARNINGS + 1))
        fi
    done < <(find "$COMPOSE_DIR" -name .env.sample -not -path '*/.git/*')
}

install_tailscale() {
    if [ "$SKIP_TAILSCALE" -eq 1 ]; then
        warning_log "Skipping Tailscale (--skip-tailscale)."
        return 0
    fi
    success_log "Installing Tailscale..."
    curl -fsSL "https://pkgs.tailscale.com/stable/debian/$CODENAME.noarmor.gpg" \
        -o /usr/share/keyrings/tailscale-archive-keyring.gpg
    curl -fsSL "https://pkgs.tailscale.com/stable/debian/$CODENAME.tailscale-keyring.list" \
        -o /etc/apt/sources.list.d/tailscale.list
    apt-get update
    apt-get install -y tailscale

    if tailscale status > /dev/null 2>&1; then
        success_log "Tailscale is already logged in."
    else
        warning_log "Log in to Tailscale with the link below."
        tailscale up
    fi
    success_log "Tailscale ready."
}

# Things the stacks need that this script does not create.
check_prerequisites() {
    success_log "Checking things this script does not set up..."
    if [ ! -e /dev/dri/renderD128 ]; then
        warning_log "Warning: /dev/dri/renderD128 is missing. Jellyfin maps it for hardware transcoding and will not start without it."
        WARNINGS=$((WARNINGS + 1))
    fi
    if ! mountpoint -q /mnt/system_backup; then
        warning_log "Warning: /mnt/system_backup is not a mount point. Mount the backup disk there before starting Backrest."
        WARNINGS=$((WARNINGS + 1))
    fi
    # Docker creates a missing bind-mount source as a folder, which breaks a
    # file mount.
    local file
    for file in /data/BloTils_Data/BloTils.db /configs/BloTils_Data/config.json; do
        if [ ! -f "$file" ]; then
            warning_log "Warning: $file is missing. BloTils mounts it as a file; restore it from backup before the first start."
            WARNINGS=$((WARNINGS + 1))
        fi
    done
}

next_steps() {
    echo -e "${CYAN}
---------------------------------------------- Next steps ----------------------------------------------
1. Log out and in again, so $TARGET_USER can use Docker without sudo.
2. Fill in the .env files in $COMPOSE_DIR (root .env and each stack's .env).
3. Start everything, creating the shared network on the first run:
     cd $COMPOSE_DIR && ./down_and_up.sh --all
--------------------------------------------------------------------------------------------------------
${NC}"
    if [ "$WARNINGS" -gt 0 ]; then
        warning_log "Finished with $WARNINGS warning(s); see above."
    else
        success_log "Finished without warnings."
    fi
}

main() {
    parse_args "$@"
    check_host
    if [ -x "$(dirname "$0")/logo.sh" ]; then
        "$(dirname "$0")/logo.sh"
    fi
    upgrade_system
    install_packages
    install_docker
    create_directories
    clone_repo
    install_tailscale
    check_prerequisites
    next_steps
}

main "$@"
