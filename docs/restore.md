# Restore the server

Use this when the server is lost and you build a new one. For one file or one app, see "Everyday commands" in [backup.md](backup.md).

You need:

- Bitwarden: the password of the repository, and for B2 also the key ID, key, region and repository address.
- The backup disk, **or** an internet connection to restore from B2.

> **Keep the old server off.** The new one takes over its Tailscale identity, VPN key and Soulseek accounts. Two servers with the same identity break both.

## 1. Base system

1. Install Debian 12. Name the first user `druv`, with user ID 1000 (the default). Use the host name of the old server.
2. In the router, give the new server the old address, `192.168.2.154`.
3. Get the tools:
   ```bash
   sudo apt-get install -y git
   git clone https://github.com/prinzpiuz/Druv.git /tmp/Druv
   sudo /tmp/Druv/backup/host/install.sh --tools-only
   ```

## 2. Open the backup

Stay in this root shell until step 4.

```bash
sudo -i
```

**From the local disk** (faster):

```bash
mkdir -p /mnt/system_backup
mount /dev/disk/by-label/backups /mnt/system_backup
export RESTIC_REPOSITORY=/mnt/system_backup/druv
```

**From B2** (if the disk is lost too):

```bash
export RESTIC_REPOSITORY=s3:https://s3.<region>.backblazeb2.com/prinzpiuz-backup-druv
export AWS_DEFAULT_REGION=<region>
read -rsp 'Key ID: ' AWS_ACCESS_KEY_ID; read -rsp 'Key: ' AWS_SECRET_ACCESS_KEY
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Then, for both:

```bash
read -rsp 'Repository password: ' RESTIC_PASSWORD; export RESTIC_PASSWORD
restic snapshots
```

Use a snapshot ID instead of `latest` below if the newest one is bad.

## 3. Restore the identity, then prepare the host

The order matters. The home folder brings back the `.env` files. The Tailscale state must be in place before Tailscale is installed, so that the server keeps its old address.

```bash
restic restore latest --target / --include /home/druv --include /var/lib/tailscale
restic restore latest --target /root/old --include /etc --include /var/spool/cron --include /usr/local
cd /home/druv/druv_setup
SUDO_USER=druv ./debian_post_install.sh
tailscale ip -4        # must show 100.83.118.50
```

The script warns that `BloTils.db` and `config.json` are missing. That is expected: step 4 restores them.

## 4. Restore the data

```bash
restic restore latest --target / --include /configs --include /data --include /var/backups/druv
/home/druv/druv_setup/backup/host/backup-restore-data
exit
```

`backup-restore-data` puts back the SQLite and PostgreSQL dumps. It refuses to run if containers are running or PostgreSQL already has data.

## 5. Start

1. If the hardware changed, check these paths. A container does not start if one is missing.
   - `/dev/sda`, `/dev/sdb`, `/dev/dri/card0`: Beszel agent, `infra/docker-compose.yml`
   - `/dev/dri/renderD128`: Jellyfin, `media/docker-compose.yml`
2. Log out and in again, then start everything:
   ```bash
   cd ~/druv_setup && ./down_and_up.sh --all
   ```
3. Restore the cron jobs: `sudo cat /root/old/var/spool/cron/crontabs/druv | crontab -`
4. Copy your own scripts from `/root/old/usr/local`, and what you need from `/root/old/etc`, for example the backup disk's line in `fstab`, `ssh/` and `smartd.conf`. Do not copy the whole folder over the new one.
5. Turn the backups on again. The repositories already exist, so do not run `init`.
   ```bash
   sudo mkdir -p /etc/resticprofile
   sudo cp -a /root/old/etc/resticprofile/. /etc/resticprofile/
   sudo backup/host/install.sh
   ```
   Then start the timers as in [backup.md](backup.md).

## 6. Check

- [ ] `docker ps -a` shows no stopped or unhealthy container.
- [ ] A public address opens, for example `music.prinzpiuz.in`.
- [ ] Obsidian syncs. Miniflux shows your feeds. Dawarich shows your history.
- [ ] n8n opens its saved credentials without an error.
- [ ] Navidrome plays a song. Calibre-Web shows the books.
- [ ] The laptop backup runs.
- [ ] `sudo resticprofile -n druv backup` works.

## 7. Movies, TV and audiobooks

These are only on the backup disk, in their own repository. The server works without them, so restore them last. It takes hours.

```bash
sudo restic -r /mnt/system_backup/druv-media --password-file /etc/resticprofile/secrets/druv.pass \
  restore latest --target /
```

If the disk is lost too, they are gone. Sonarr and Radarr show them as missing and can search for them again.

## Test this without an emergency

Test in a virtual machine, once after setup and then about twice a year. The test must not act as the real server:

- In step 3, leave out `--include /var/lib/tailscale` and add `--skip-tailscale` to `debian_post_install.sh`.
- Do **not** run `down_and_up.sh`. It would start the VPN, Soulseek, and n8n, whose workflows send messages and delete emails.
- After `backup-restore-data`, start only apps without side effects:
  ```bash
  export COMPOSE_ENV_FILES=.env,version.env
  docker compose up -d miniflux navidrome linkding calibre-web-automated dawarich_app
  ```
- Skip steps 5.3 to 5.5, or the test machine would write to the real backups.
