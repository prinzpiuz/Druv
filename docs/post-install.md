# Post-install script

`debian_post_install.sh` prepares a Debian server to run this repo's stacks. It installs what the host needs, creates the folders the containers mount, clones the repo and creates the `.env` files.

It is safe to run again on a running server. It only adds what is missing and never changes the owner or mode of a file or folder that already exists.

## What it does

1. **Checks the host.** It must run as root through `sudo`, from the account that will run the stacks (the stack owner). The host must be Debian. It warns if the stack owner's user ID is not 1000, because the containers run as `1000:1000`.
2. **Updates the system** (`apt-get upgrade` and `full-upgrade`). Skip this with `--skip-upgrade`.
3. **Installs base packages**: `ca-certificates`, `curl`, `gnupg`, `git`, `python3` (for `tools/miniflux/sync_feeds.py`) and `jq`.
4. **Installs Docker** from Docker's Debian repository, with the Compose and Buildx plugins, and adds the stack owner to the `docker` group.
5. **Creates folders** under `/configs`, `/data` and `/jellyfin_cache` for every bind mount in the compose files. New folders belong to the stack owner, with mode 775.
6. **Clones the repo** to `~/druv_setup` of the stack owner, if it is not there. This is the path `down_and_up.sh` uses.
7. **Creates `.env` files** from each `.env.sample` that has no `.env` yet, with mode 600. It never overwrites an existing `.env`.
8. **Installs Tailscale** and runs `tailscale up` if the host is not logged in yet. Skip this with `--skip-tailscale`.
9. **Checks things it does not set up** and warns about each missing one (see below).

It works on any current Debian release. The Docker and Tailscale repositories use the release's codename, for example `bookworm` or `trixie`.

## Use it

On a new server, as the stack owner (the account that will run the stacks):

```bash
sudo apt-get install -y git
git clone https://github.com/prinzpiuz/Druv.git ~/druv_setup
cd ~/druv_setup
sudo ./debian_post_install.sh
```

Then:

1. Log out and in again, so the `docker` group membership takes effect.
2. Fill in every `.env` the script created (the root `.env` and each stack's `.env`). The variable names are explained in the comments of each `.env.sample` and in the [README](../README.md).
3. Start everything. `--all` also creates the shared Docker network on the first run:
   ```bash
   cd ~/druv_setup && ./down_and_up.sh --all
   ```

On a server that already runs the stacks, re-run it to add folders for new services:

```bash
cd ~/druv_setup && git pull
sudo ./debian_post_install.sh --skip-upgrade --skip-tailscale
```

### Options

| Option | Effect |
|---|---|
| `--skip-upgrade` | Does not run `apt-get upgrade`. Use it when re-running on a live server. |
| `--skip-tailscale` | Does not install or log in to Tailscale. |
| `--help` | Shows the options. |

## What it does not do

These need a person. The script warns about the first three when they are missing.

| Item | Why it is left to you |
|---|---|
| `/dev/dri/renderD128` | Jellyfin maps the Intel GPU for transcoding. It comes from the kernel's `i915` driver. If it is missing, Jellyfin does not start. |
| `/mnt/system_backup` | The backup repositories, see [backup.md](backup.md). Mount the backup disk there, for example in `/etc/fstab`. |
| `/data/BloTils_Data/BloTils.db`, `/configs/BloTils_Data/config.json` | BloTils mounts these as files. If they are missing, Docker creates folders with those names and BloTils breaks. Restore them from backup first. |
| `/data/postgres`, `/data/dawarich/dawarich_db_data`, `/data/couchdb` | The database containers create these and set their own owner and mode. Postgres refuses to start if its data folder can be read by others, so the script does not touch them. |
| `.env` values | Secrets and settings, such as passwords, API keys and the network subnet. |
| DNS records, the VPS and Caddy | The `public/` stack runs on the Hetzner VPS and deploys from GitHub Actions. |

## Keep the folder list up to date

The folder list is in the `CONFIG_DIRS` and `DATA_DIRS` arrays at the top of the script. When you add a service with a new bind mount, add its folder there too.

To list every folder the stacks mount, from the repo folder (this copies the samples to `.env`, as `scripts/validate-compose.sh` does, so run it in a clone without real `.env` files):

```bash
for d in . arr automation backup infra media tools tools/dawarich tools/blotils; do
  [ -f $d/.env.sample ] && cp $d/.env.sample $d/.env
done
export COMPOSE_ENV_FILES=.env,version.env
{ docker compose config --format json; docker compose -f never-down.yml config --format json; } \
  | jq -r '.services[] | .volumes[]? | select(.type == "bind") | .source' | sort -u
```

Compare the output with the two arrays. Paths under the repo folder, `/var/run/docker.sock`, `/etc/localtime` and `/home/druv` are not created by the script.
