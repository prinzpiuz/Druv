```
          ____
         |  _ \ _ __ _   ___  __
         | | | | '__| | | \ \ / /
         | |_| | |  | |_| |\ V /
         |____/|_|   \__,_| \_/

          Setup Scripts for a HomeLab
```
---
### How to Run These Services

* Create Environment Files:
   In every service’s folder, copy the example environment file to a new .env file

* Update the .env files and other configs for each service based on your requirements.

* Run the main script to bring all your services down and up smoothly:

    `./down_and_up.sh`

### Image Versions

Every image is pinned to an exact tag. The tags live in [version.env](version.env) for the homelab stacks and in [public/version.env](public/version.env) for the public stack. Compose files reference them, for example:

```yaml
image: ghcr.io/hotio/radarr:${RADARR_VERSION:?set in version.env}
```

Unlike `.env`, these files are committed, because they hold versions and not secrets.

Compose does not read `version.env` by itself. It auto-loads only `.env` from the project directory, so the version file has to be passed in:

```bash
export COMPOSE_ENV_FILES=.env,version.env   # then any docker compose command works
docker compose config                       # check the rendered tags
```

`down_and_up.sh` exports this for you, and the deploy workflow does the same on the VPS before `docker compose pull`. Set it in your shell for manual compose commands. Two notes:

* A `--env-file` flag overrides `COMPOSE_ENV_FILES`, so do not mix them.
* `COMPOSE_ENV_FILES` has to come from the shell. Writing it inside `.env` does nothing.

If a version variable is missing, compose stops with an error such as `required variable RADARR_VERSION is missing a value` instead of starting an unpinned container.

To upgrade a service:

1. Change its value in `version.env`.
2. Run `docker compose up -d <service>`, or `./down_and_up.sh` for everything.

The new tag is not in the local image store, so compose pulls it. No `pull_policy: always` is needed, and the compose files do not set it: with fixed tags that setting only adds a registry round trip per image on every restart.

### Using the Same Server Setup

To set up a Debian server to match this repo, run the post-install script with `sudo` from the account that will run the stacks:

    sudo ./debian_post_install.sh

It installs Docker and Tailscale, creates the folders the stacks mount, clones the repo and creates the `.env` files. It is safe to run again. See [docs/post-install.md](docs/post-install.md).

---

### Public Services

From my homelab, I have made a few services available to the public under [prinzpiuz.in](https://prinzpiuz.in). Feel free to use them if you find them useful.

 - https://blotils.prinzpiuz.in - Blog Utilites
 - https://pdftools.prinzpiuz.in - PDF Tools, that run in your browser


### Stack

#### 📦 Arr Stack

* [Arr Compose File](arr/docker-compose.yml)
* [env File](arr/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Gluetun](https://github.com/qdm12/gluetun) | VPN service for containers (AirVPN, with forwarded ports: [docs/vpn.md](docs/vpn.md)) | /configs|
| [qBittorrent](https://www.qbittorrent.org/) | Torrent client | /configs |
| [Radarr](https://radarr.video/) | Movies automation | /configs |
| [Sonarr](https://sonarr.tv/) | TV automation | /configs |
| [Prowlarr](https://wiki.servarr.com/prowlarr) | Indexer manager | /configs |
| [Bazarr](https://www.bazarr.media/) | Subtitle automation | /configs |
| [Jackett](https://github.com/Jackett/Jackett) | Indexer proxy | /configs |
| [Recyclarr](https://recyclarr.dev/) | Config sync for *Arr apps | /configs |
| [Unpackerr](https://github.com/Unpackerr/unpackerr) | Unpack Downloaded Files |/configs |
| [Flaresolverr](https://github.com/FlareSolverr/FlareSolverr) | Captcha solver | /configs |
| [SwurApp](https://github.com/OwlCaribou/swurApp) | Companion utility | /configs |
| [Navidrome](https://www.navidrome.org/) | Music streaming server | /configs |
| [slskd](https://github.com/slskd/slskd) | Soulseek client, runs through Gluetun. Shares the music library read-only, except `Discovery/` | /configs |
| [Soulbeet](https://github.com/terry90/soulbeet) | Music downloader and tagger (slskd + beets) | /configs |
| [Shelfmark](https://github.com/calibrain/shelfmark) | Book and audiobook search and downloads (Prowlarr, qBittorrent, slskd), runs through Gluetun. [docs/books.md](docs/books.md) | /configs |
| [Feishin](https://github.com/jeffvli/feishin) | Web music player for Navidrome, at mplay.prinzpiuz.in | none |
| navidrome-plugins | One-shot: installs the plugins in [plugins.txt](arr/navidrome/plugins.txt) | /configs |
| [music-sync](arr/music-sync/) | Every 6 h: adds new YouTube Music likes to a `Liked` playlist, downloads missing playlist songs and FLAC upgrades through Soulseek, reports to Telegram | /configs |

**Navidrome plugins** are listed in [`arr/navidrome/plugins.txt`](arr/navidrome/plugins.txt), pinned to a release and a sha256. The `navidrome-plugins` container installs that list before Navidrome starts and removes plugins taken off the list. To add one, run `./scripts/navidrome-plugins.sh add <repo-url> <tag>` on the server, commit the changed `plugins.txt`, then enable the plugin in Navidrome's admin UI. `./scripts/navidrome-plugins.sh check` lists plugins with a newer release.

**music-sync** ([`arr/music-sync/`](arr/music-sync/)) keeps the library in step with the playlist CSVs in `/configs/music-sync/playlists/`. These live on the server, not in this repo. Every 6 hours it:
1. asks Navidrome which playlist songs are missing, and which songs exist only as lossy files;
2. downloads missing songs through Soulseek, as FLAC or else 320 kbps;
3. downloads FLAC versions of up to 50 lossy songs. A FLAC whose length matches gets the old file's tags and replaces it at the same path, so Navidrome keeps its plays and ratings. The old file moves to `/data/music-retired`;
4. scans, rebuilds the playlists and reports to the ops Telegram chat.

It starts in dry-run mode (`MUSIC_SYNC_DRY_RUN=true` in `arr/.env`). Logs: `docker logs music-sync`. Run it once now: `docker exec music-sync python3 /app/music_sync.py --once`.
Songs you like in YouTube Music are added to the `Liked` playlist after a one-time sign-in setup. To remove a song, add it to the Navidrome playlist `Delete`. To replace a wrong download, add it to `Wrong`: music-sync searches again without the user who sent it. Removed files go to `/data/music-retired`.
How it works, its files and settings, and troubleshooting: [docs/music-sync.md](docs/music-sync.md).

---

#### 🤖 Automation Stack

* [Automation Compose File](automation/docker-compose.yml)
* [env File](automation/.env.sample)
* [My Workflows](automation/workflows)

| Name | Description | Workflows |
|------|-------------|--------|
| [n8n](https://github.com/n8n-io/n8n) | Work Flow Automations |  [workflows](automation/workflows) |


---

#### 🔒 Backup Stack

* [Backup Compose File](backup/docker-compose.yml)
* [env File](backup/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Backrest](https://github.com/garethgeorge/backrest) | Browse the restic repositories, monthly full check of the laptop's |  /configs |

The backups themselves run on the host with resticprofile, not in Docker: see [docs/backup.md](docs/backup.md) and [docs/restore.md](docs/restore.md).

---

#### 🖥️ Infrastructure Stack

* [Infra Compose File](infra/docker-compose.yml)
* [env File](infra/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Docker Proxy](https://github.com/Tecnativa/docker-socket-proxy) | Secure Docker socket proxy |  /configs |
| [Dozzle](https://github.com/amir20/dozzle) | Live container logs in the browser, read-only through Docker Proxy | none |
| [Homepage](https://github.com/gethomepage/homepage) | Dashboard for homelab |  [configs](infra/configs/homepage)|
| [MySpeed](https://github.com/gnmyt/myspeed) | Self-hosted speed test |  /configs |
| [PostgreSQL](https://www.postgresql.org/) | Shared database server, one database per app (Miniflux so far) | /data/postgres |


---

#### 🎬 Media Stack

* [Media Compose File](media/docker-compose.yml)
* [env File](media/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Audiobookshelf](https://www.audiobookshelf.org/) | Audiobooks streaming server | /configs |
| [Calibre-Web-Automated](https://github.com/crocodilestick/Calibre-Web-Automated) | Ebook library: auto import, metadata, OPDS and KOReader sync for the Kindle. Tailscale only. [docs/books.md](docs/books.md) | /configs |
| [Jellyfin](https://jellyfin.org/) | Media server | /configs |
| Jelly Music App | Music player for Jellyfin | none |
| [Seerr](https://github.com/seerr-team/seerr) | Request manager for Jellyfin | /configs |

---

#### 🌐 Public

You can fork this repository and customize the Caddy configuration by editing the [Caddy Template File](public/Caddyfile.template).
After updating, you can reuse the deployment scripts located in the action files to deploy your changes.

The public services are reverse proxied using [Tailscale](https://tailscale.com/), which allows secure access to only the services you want exposed to the public internet.
Use the provided Public Compose File to deploy public services.
Configure environment variables by copying and editing the env File as needed.


* [Public Compose File](public/docker-compose.yml)
* [env File](public/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Caddy](https://caddyserver.com/) | Reverse proxy & web server |  /configs |
| [Beszel Agent](https://beszel.dev/) | System Monitoring agent for the VPS | /configs |

---

#### 🛠️ Tools Stack

* [Tools Compose File](tools/docker-compose.yml)
* [env File](tools/.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [BentoPDF](https://github.com/alam00000/bentopdf) | PDF Tools |  /configs |
| [dawarich](https://dawarich.app/) | Timeline Tracker |  /configs |
| [BloTils](https://github.com/prinzpiuz/BloTils) | Blog Utilities |  /configs |
| [Miniflux](https://miniflux.app/) | Feed reader, at feed.prinzpiuz.in. Kindle reading via KOReader: [docs/feeds.md](docs/feeds.md) | Postgres |
| [miniflux-ai](https://github.com/Qetesh/miniflux-ai) | AI summaries (Gemini) on blog, Hacker News and Lobste.rs entries in Miniflux: [docs/feeds.md](docs/feeds.md#ai-summaries-miniflux-ai) | [config](tools/miniflux-ai/config.yml.template) |
| [ReactFlux](https://github.com/electh/ReactFlux) | Web reader for Miniflux with card layouts, at reader.prinzpiuz.in: [docs/feeds.md](docs/feeds.md#reactflux) | none |
| [RSS-Bridge](https://github.com/RSS-Bridge/rss-bridge) | Makes feeds for sites without RSS, and Twitch. Tailscale only | none |
| [RSSHub](https://github.com/DIYgod/RSSHub) | Makes feeds for X (Twitter) lists and other sites. Tailscale only | none |
| [linkding](https://github.com/sissbruecker/linkding) | Bookmark manager, at bookmarks.prinzpiuz.in. Moving from Raindrop: [tools/linkding](tools/linkding/README.md) |  /configs |



---

#### Never Down Stack

* [Never Down Compose File](never-down.yml)
* [env File](.env.sample)

| Name | Description | Config |
|------|-------------|--------|
| [Uptime-Kuma](https://uptimekuma.org/) | Uptime Monitor | /configs |
| [Beszel](https://beszel.dev/) | System Monitoring | /configs |
| [Quantum File Browser](https://filebrowserquantum.com/) | File Browser | /configs |
| [Couch DB](https://couchdb.apache.org/) for [LiveSync](https://github.com/vrtmrz/obsidian-livesync) | Obsidian Plugin | /configs |

### Debug

Get container IP address:
```
docker inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' <container_name>
```

---

#### Useful Links
- [More Applications To SelfHost](https://selfh.st/)
- [Media Server Setup](https://wiki.servarr.com/)
- [TRaSH-Guides](https://trash-guides.info/)
- [Another Setup Guide](https://wiki.hydrology.cc/en/InstallInstructions)
- [Inter-Container Networking with Gluetun](https://github.com/qdm12/gluetun-wiki/blob/main/setup/inter-containers-networking.md)
