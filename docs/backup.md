# Backups

Goal: if the server is lost, a new one can be rebuilt from the backup and work as before. [restore.md](restore.md) has the restore steps.

restic makes the backups. resticprofile holds the settings and the timers. Both run on the host as root, not in Docker. Everything is in [`backup/host/`](../backup/host/).

```
databases ── backup-dump ──┐
files ─────────────────────┴─> /mnt/system_backup/druv ── restic copy ──> B2 bucket 1
movies, TV, audiobooks ────> /mnt/system_backup/druv-media   (local disk only, not B2)
laptop ────────────────────> /mnt/system_backup/E470 ── restic copy ──> B2 bucket 2
```

## What is saved

`/configs`, `/data`, `/home/druv` (the repo with every `.env`), `/etc`, `/root`, `/usr/local`, `/var/lib/tailscale` and the crontabs. A new folder under `/configs` or `/data` is included automatically.

Movies, TV, audiobooks and everything else in `/data/media` go to a separate repository, `druv-media`, on the external disk only. They are **not** copied to B2, so they are lost if the server and that disk are both lost.

Not saved: torrents, downloads, `/data/music-retired`, caches and logs. The list is [`excludes.txt`](../backup/host/excludes.txt).

Databases need care, because a copy of a live database file can be broken:

| Type | How it is saved |
|---|---|
| PostgreSQL (`shared-postgres`, `dawarich_db`) | One SQL dump per database, plus roles and passwords |
| SQLite | `backup-dump` finds every SQLite file and copies it with SQLite's own backup command |
| CouchDB | Plain file copy. CouchDB only appends to its files, so this is safe |

A new PostgreSQL **container** must be added to `PG_CONTAINERS` in `backup-dump` and to `PG_DATA` in `backup-restore-data`. A new database inside an existing container is found automatically.

## Schedule

| When | Job |
|---|---|
| Daily 01:00 | Dump databases, back up, apply retention |
| Daily 06:30, 06:45 | Copy `druv` and `E470` to B2 |
| Daily 07:30 | Back up movies, TV and audiobooks (`druv-media`) |
| Daily 09:00 | Telegram report on all backups |
| Sun 05:40, 06:10 | Prune and check the local `druv` repository |
| Sun 09:30-10:00 | Retention and prune on B2 |
| 3rd and 4th, 10:00 | Check 5% of the data on B2 |
| Sun 11:00 | Prune `druv-media` |
| 15th, 10:00 | Read and check all of the laptop's `E470` data |
| 16th, 08:00 | Read and check all local `druv` data |
| 17th, 11:00 | Check 10% of the `druv-media` data |

The dump must not run at 02:00 (daily) or 00:00 (Sunday). At those times cron runs `down_and_up.sh`, which stops the databases.

Retention: everything from the last 2 days, then 7 daily, 4 weekly, 12 monthly, 2 yearly. `druv-media` keeps 7 daily and 4 weekly backups, so a deleted film can be restored for about a month. The laptop alone prunes the local `E470` repository.

## Set up

Do the steps in order. Part 1 works without B2.

### Part 1: local backup

1. Install:
   ```bash
   cd ~/druv_setup && git pull
   sudo backup/host/install.sh
   ```
2. Create a password in Bitwarden, then store it on the server. Without this password the backup cannot be opened.
   ```bash
   sudo nano /etc/resticprofile/secrets/druv.pass
   ```
3. Fill in the Telegram bot and chat, then test:
   ```bash
   sudo nano /etc/resticprofile/secrets/notify.env
   sudo backup-notify test
   ```
4. Create the repository and run the first backup by hand. It takes a while because of the music.
   ```bash
   sudo resticprofile -n druv init
   sudo resticprofile -n druv backup
   sudo resticprofile -n druv snapshots
   ```
5. Start the timers:
   ```bash
   for p in druv druv-full-check; do sudo resticprofile -n $p schedule; done
   systemctl list-timers 'resticprofile-*'
   ```
6. Back up movies, TV and audiobooks. This repository uses the same password. The first run copies about 280 GB, so allow several hours. Run it in `tmux` or `screen`, so that it continues if your SSH session ends. If it stops, run it again: it reuses what is already saved.
   ```bash
   sudo resticprofile -n druv-media init
   sudo resticprofile -n druv-media backup
   sudo resticprofile -n druv-media schedule
   ```

### Part 2: B2

1. Install the [B2 command line tool](https://www.backblaze.com/docs/cloud-storage-command-line-tools) on your laptop, not on the server. Log in with the master key: `b2 account authorize`.
2. Create two private buckets. Hidden files are deleted after 30 days. Bucket names are unique across all of B2, so change `prinzpiuz-` if a name is taken.
   ```bash
   for b in druv e470; do
     b2 bucket create --lifecycle-rule \
       '{"daysFromHidingToDeleting": 30, "daysFromUploadingToHiding": null, "fileNamePrefix": ""}' \
       prinzpiuz-backup-$b allPrivate
     b2 key create --bucket prinzpiuz-backup-$b backup-$b listAllBucketNames,listBuckets,listFiles,readFiles,writeFiles
   done
   b2 account clear
   ```
   The keys must **not** have `deleteFiles`. The web page adds it to every read-write key, so create the keys with this command. Without it, `restic prune` only hides files. If an attacker takes over the server and deletes the backups, you have 30 days to get them back.
3. On the server, fill in these files in `/etc/resticprofile/secrets/`. Save every value in Bitwarden too.

   | File | Content |
   |---|---|
   | `b2-druv.env`, `b2-e470.env` | Key ID, key and region of that bucket |
   | `b2-druv.repo` | `s3:https://s3.<region>.backblazeb2.com/prinzpiuz-backup-druv` |
   | `b2-e470.repo` | `s3:https://s3.<region>.backblazeb2.com/prinzpiuz-backup-e470` |
   | `b2-druv.pass`, `b2-e470.pass` | A new password for each B2 repository |
   | `e470.pass` | The existing password of the laptop's repository |

4. Create the B2 repositories. `--copy-chunker-params` makes deduplication work with `restic copy`.
   ```bash
   sudo -i
   cd /etc/resticprofile/secrets
   for r in druv e470; do
     [ $r = e470 ] && from=/mnt/system_backup/E470 || from=/mnt/system_backup/druv
     ( set -a; . ./b2-$r.env; set +a
       restic init --repository-file b2-$r.repo --password-file b2-$r.pass \
         --from-repo $from --from-password-file $r.pass --copy-chunker-params --no-lock )
   done
   exit
   ```
5. Run the first copies by hand, then start the timers:
   ```bash
   sudo resticprofile -n druv-b2-copy copy
   sudo resticprofile -n e470-b2-copy copy
   for p in druv-b2-copy druv-b2 e470-b2-copy e470-b2-system e470-b2-notes e470-b2-check e470-full-check; do
     sudo resticprofile -n $p schedule
   done
   ```
6. Check that the laptop's tags are `system` and `notes`: `sudo resticprofile -n e470-b2-copy snapshots`. If they differ, change `tag:` in `profiles.yaml`. With a wrong tag nothing is deleted, so B2 only grows.

### Part 3: watch the watcher

**Daily report.** At 09:00 druv sends one Telegram message with the age of the newest backup in every repository, the laptop's included. Nothing runs on the laptop: druv only reads the repository. Try it, then turn it on:

```bash
sudo backup-report --print
sudo systemctl enable --now backup-report.timer
```

A backup counts as late after 26 hours for the homelab and 36 hours for the laptop, which may be off at night. The B2 copies get more time. Change this in `BACKUPS` in `backup/host/backup-report`. If no message arrives, druv itself has a problem.

The report shows that a backup was saved. It does not show whether the laptop's own prune and check jobs worked; the laptop reports those itself.

**Checks.** Every check sends a Telegram message, whether it found errors or not. The checks of the laptop's repository also run on druv.

**Is the server up?** The server cannot report that it is down. Create three checks in an external monitor, for example [healthchecks.io](https://healthchecks.io), each with a period of 1 day and a grace time of 6 hours. Put the ping URLs in `notify.env`.

For disk health, add this line to `/etc/smartd.conf`, above any `DEVICESCAN` line. Then run `sudo systemctl restart smartmontools`.

```
/dev/disk/by-id/ata-WDC_WD20JDRW-11C7VS0_WD-WX52A937RR8U -d sat -a -s (S/../.././12|L/../15/./13) -m root -M exec /usr/local/sbin/backup-smart
```

Add `-M test` to the end of the line to get a test message at the next restart. Remove it afterwards.

### Part 4: clean up

Only after a restore test has worked, delete `/mnt/system_backup/Media_Server`.

## Secrets outside this backup

- The VPS `.env` (`~/Druv/.env`). Store it in Bitwarden. Caddy requests its certificates again by itself.
- The GitHub Actions secrets of this repo. GitHub does not show them again.
- The restic passwords and B2 keys. They are inside the backup, so Bitwarden must hold a copy you can open without the server.

## Everyday commands

```bash
sudo resticprofile -n druv snapshots                 # list backups
sudo resticprofile -n druv backup                    # back up now
sudo resticprofile -n druv find sonarr.db            # find a file
sudo resticprofile -n druv restore latest --target /tmp/r --include /configs/sonarr
journalctl -u 'resticprofile-*' --since today        # logs
```

To change settings, edit the files in `backup/host/`, then run `sudo backup/host/install.sh`. If you changed a schedule, run `schedule` for that profile again.

## Troubleshooting

| Message | Cause and fix |
|---|---|
| `these database dumps failed` | The rest of the backup is fine, and the previous dump is kept. Usually a container was down: `docker ps -a`, then run the backup again. |
| `exit status 3`, `could not be read` | A snapshot was saved, but some file was not. The message names it. A file that an app deleted during the backup is harmless. |
| `repository does not exist` | The backup disk is not mounted: `mountpoint /mnt/system_backup`. |
| `unable to create lock` | Another job is running. If none is, a job was killed: `sudo resticprofile -n druv unlock`. |
