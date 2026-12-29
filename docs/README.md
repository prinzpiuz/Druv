# Docs

Explanations of how parts of this homelab work and how to look after them. Setup steps for each service stay in the main [README](../README.md).

| Page | About |
|---|---|
| [post-install.md](post-install.md) | `debian_post_install.sh`: what it installs and creates, how to run it on a new or running server, what it leaves to you, and how to keep its folder list current |
| [feishin.md](feishin.md) | The minimal Feishin UI: which `FS_*` settings and custom CSS it uses, how to apply them in a browser, and what to check after an upgrade |
| [music-sync.md](music-sync.md) | How `music-sync` uses Sockseek to download missing songs and FLAC upgrades, how upgrades keep Navidrome history, its files and settings, and troubleshooting |
| [vpn.md](vpn.md) | gluetun with AirVPN: why forwarded ports matter for Soulseek and BitTorrent, setup steps, qBittorrent settings, and sharing the music library through slskd |
| [books.md](books.md) | Ebooks and audiobooks: folder layout, Calibre-Web-Automated, Audiobookshelf and Shelfmark, the Kindle (KOReader) setup, and moving the old book folder |
| [feeds.md](feeds.md) | Miniflux, RSS-Bridge and RSSHub: feed URLs for each kind of source, reading on the Kindle, moving from Feedly, and the shared Postgres |
| [backup.md](backup.md) | Backups with restic: what is saved, the schedule, setup with the local disk and Backblaze B2, alerts, and troubleshooting |
| [restore.md](restore.md) | Rebuild the server on new hardware from the backup, step by step, and how to test that safely |
