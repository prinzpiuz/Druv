# Books: ebooks and audiobooks

Three services, reached over Tailscale only (no public URLs):

| Service | Stack | Port | Does |
|---|---|---|---|
| [Calibre-Web-Automated](https://github.com/crocodilestick/Calibre-Web-Automated) (CWA) | media | 8083 | Ebook library. Imports files from `ingest/`, converts them to EPUB, fetches metadata, serves an OPDS catalog and KOReader progress sync. |
| [Audiobookshelf](https://www.audiobookshelf.org/) | media | 8585 | Audiobook library and player, with phone apps and listening progress. |
| [Shelfmark](https://github.com/calibrain/shelfmark) | arr, through Gluetun | 8084 | Searches for books and audiobooks and downloads them, by hand or from a Hardcover reading list. |

Open them at `http://<server Tailscale IP>:<port>`.

```mermaid
flowchart LR
    H[Hardcover 'Want to Read'] --> S[Shelfmark]
    U[Search page] --> S
    S --> P[Prowlarr + qBittorrent / slskd / web sources]
    P -- ebook --> I[books/ingest]
    P -- audiobook --> A[books/audiobooks]
    I --> C[Calibre-Web-Automated] --> E[books/ebooks]
    A --> B[Audiobookshelf]
    E --> K[Kindle: KOReader OPDS + progress sync]
    B --> M[Phone app / Kindle plugin]
```

## Folders

All under `/data/media/books/`:

| Folder | Used by | What is in it |
|---|---|---|
| `ebooks/` | CWA (`/calibre-library`) | The Calibre library: `metadata.db` and one folder per author. Do not edit by hand; use CWA. |
| `ingest/` | CWA (`/cwa-book-ingest`), Shelfmark | Drop zone. CWA imports each file and then **deletes** it from here. |
| `audiobooks/` | Audiobookshelf (`/audiobooks`), Shelfmark | One folder per book, usually `Author/Title/`. |
| `podcasts/` | Audiobookshelf (`/podcasts`) | Podcasts, if you use them. |

Audiobookshelf's covers, cache and own backups are in `/data/audiobookshelf/metadata`, outside the library.

**Backups:** Backrest backs up `/configs` only, which holds each app's settings and user data (Audiobookshelf's database and listening progress, CWA's users and reading progress). The books themselves and the Calibre library database `ebooks/metadata.db` are under `/data` and are **not** backed up. Add `/data/media/books/ebooks` to Backrest if you want the library metadata kept.

## Moving the old book folder (once)

Before this change, Audiobookshelf used all of `/data/media/books` as both its audiobook and podcast folder, with its metadata folder inside it. Do this once, before `docker compose up` with the new compose files.

1. In Audiobookshelf, go to Settings > Libraries and note each library's folder paths. Usually it is `/audiobooks` (and `/podcasts` for a podcast library).
2. Stop it: `docker stop audiobookshelf`.
3. Move the metadata folder out of the library:
   ```bash
   sudo mkdir -p /data/audiobookshelf
   sudo mv /data/media/books/audiobookshelf /data/audiobookshelf/metadata
   ```
4. Make the new folders, then list what would move into `audiobooks/`:
   ```bash
   cd /data/media/books
   mkdir -p audiobooks podcasts ebooks ingest
   for d in *; do case "$d" in audiobooks|podcasts|ebooks|ingest) ;; *) echo "$d" ;; esac; done
   ```
   Check the list. Podcast folders go to `podcasts/` instead. A folder with only ebooks (EPUB, PDF, no audio) goes to `ingest/`: CWA imports it.
5. Move the audiobook folders:
   ```bash
   for d in *; do case "$d" in audiobooks|podcasts|ebooks|ingest) ;; *) mv -- "$d" audiobooks/ ;; esac; done
   sudo chown -R 1000:1000 /data/media/books /data/audiobookshelf
   ```
6. Start the stacks. In Audiobookshelf, open each library and press **Scan**. The paths inside the container (`/audiobooks/Author/Title`) did not change, so progress and bookmarks stay.

If step 1 showed a library folder other than `/audiobooks` or `/podcasts`, for example `/audiobooks/Audiobooks`, update the folder path in the library settings after the move.

## First setup

### Calibre-Web-Automated

1. Open port 8083. Log in as `admin` / `admin123`, then change the password at once (Admin > Edit Users).
2. Admin > CWA Settings: turn on **Auto-convert to EPUB** and **Automatic Metadata Fetch on Ingest**. EPUB is what KOReader handles best.
3. Optional: set `HARDCOVER_TOKEN` in `media/.env` (from hardcover.app/account/api) to add Hardcover as a metadata source, then recreate the container.
4. Make a non-admin user for the Kindle and one for the Homepage widget (`HOMEPAGE_VAR_CALIBREWEB_*` in `infra/.env`).

### Audiobookshelf

1. Libraries: an **Audiobooks** library on `/audiobooks`, and a **Podcasts** library on `/podcasts` if you use podcasts.
2. Settings > Users > your user: copy the API token. Put it in `arr/.env` as `SHELFMARK_AUDIOBOOKSHELF_TOKEN`, so Shelfmark can skip audiobooks you already have.

### Shelfmark

Open port 8084 and set up an admin account. Then, in Settings:

| Setting | Value |
|---|---|
| Prowlarr | `http://localhost:9696`, Prowlarr's API key. Shelfmark runs in Gluetun's network, so the other download apps are on `localhost`. |
| qBittorrent | `http://localhost:8080`, your qBittorrent login. Paths match because both mount `/data` the same way. |
| Soulseek (slskd) | `http://localhost:5030`, an slskd API key with role `readwrite` (`SLSKD_API_KEY` from `arr/.env` works). slskd saves to `/app/downloads`, which is `/data/slskd/downloads` here: set **Downloads Path** to `/data/slskd/downloads`. |
| Library check, Calibre | On. `metadata.db` path: `/data/media/books/ebooks/metadata.db`. |
| Library check, Audiobookshelf | Already on from the compose file (`AUDIOBOOKSHELF_URL`, token). |
| Hardcover | An API key from hardcover.app/account/api. Needed for metadata search and Hardcover Sync. |
| Hardcover Sync | Optional, the "wishlist" flow: books on your Hardcover **Want to Read** shelf become requests. Turn on **Automatic downloads** to fetch them without picking a release. |

Folders are fixed by the compose file: ebooks go to `ingest/` (copied), audiobooks to `audiobooks/` (hardlinked from torrents, so they keep seeding).

Shelfmark is capped at 2 GB of memory. Its built-in Chromium starts only for direct web downloads that hit a Cloudflare check. If those keep failing with `403 detected; switching to bypasser`, the cap or the host's free memory is the likely cause.

Which sources you turn on is your choice. Some of them share copyrighted books.

## The Kindle (KOReader)

The Kindle needs Tailscale running to reach the server (see the Kindle setup notes).

1. **Catalog:** KOReader > Search (magnifier) > OPDS catalog > add `http://<server Tailscale IP>:8083/opds` with the Kindle's CWA user. Browse and download books from there.
2. **Progress sync:** open `http://<server Tailscale IP>:8083/kosync` in a browser and follow its steps to install CWA's KOReader plugin. KOReader then sends your reading position to CWA, and CWA shows it as read status.
3. **Audiobookshelf (optional):** the [audiobookshelf.koplugin](https://github.com/r-nash/audiobookshelf.koplugin) KOReader plugin browses Audiobookshelf from the Kindle and syncs ebook progress with it.

## Troubleshooting

| Problem | Cause | Fix |
|---|---|---|
| A book stays in `ingest/` | CWA could not import it (unsupported or broken file). | Check `docker logs calibre-web-automated`. Press **Refresh Library** in CWA to retry. |
| Shelfmark: "Audiobookshelf unreachable" | Wrong IP or token. | `AUDIOBOOKSHELF_IPV4_ADDR` must be the same in `arr/.env` and `media/.env` (172.18.0.41). Check the token. |
| Shelfmark can't find a finished torrent | Paths differ between qBittorrent and Shelfmark. | Both must see the file under the same `/data/...` path. Check qBittorrent's save path. |
| Audiobookshelf lost a book after the move | The library folder path changed. | Settings > Libraries: check the folder path, then Scan. |
