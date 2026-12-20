# Feeds: Miniflux, RSS-Bridge and RSSHub

| Service | Stack | Port | Reached at | Does |
|---|---|---|---|---|
| [Miniflux](https://miniflux.app/) | tools | 8092 | https://feed.prinzpiuz.in (public) | Feed reader. Polls every feed, keeps read state, gives the Kindle and phone apps an API. |
| [RSS-Bridge](https://github.com/RSS-Bridge/rss-bridge) | tools | 8093 | Tailscale | Makes feeds for sites without RSS (CSS-selector and XPath bridges) and for Twitch videos. |
| [RSSHub](https://github.com/DIYgod/RSSHub) | tools | 1200 | Tailscale | Makes feeds for X (Twitter) lists, Twitch live status and many other sites. |
| PostgreSQL (`shared-postgres`) | infra | none | Docker network only | Miniflux's database (shared server, see below). |

Miniflux reads RSS-Bridge and RSSHub over the Docker network, at `http://rss-bridge` and `http://rsshub:1200`. Neither needs to be public. Use their web pages over Tailscale only to build feed URLs.

## Feed URL for each source

The subscriptions are listed in [tools/miniflux/feeds.toml](../tools/miniflux/feeds.toml). `tools/miniflux/sync_feeds.py` adds them to Miniflux; see [tools/miniflux/README.md](../tools/miniflux/README.md). The script builds the URLs below from short names, so this table is for reference and for feeds added by hand.

| Source | URL to add in Miniflux |
|---|---|
| Blog | The blog's own address. Miniflux finds its feed. |
| Substack | `https://<name>.substack.com/feed` |
| YouTube channel | `https://www.youtube.com/feeds/videos.xml?channel_id=<UC…>`, or the channel page: Miniflux finds the feed. Without Shorts: `…?playlist_id=UULF<id without UC>` (the script's default). |
| Hacker News, top posts | `https://hnrss.org/frontpage?points=200`. Change the points to get more or fewer posts. |
| Lobste.rs | `https://lobste.rs/rss` (hottest), or `https://lobste.rs/t/<tag>.rss` for one tag |
| Reddit | `https://www.reddit.com/r/<sub>/top/.rss?t=day` |
| XKCD | `https://xkcd.com/atom.xml` |
| Twitch, now live | `http://rsshub:1200/twitch/live/<channel>` |
| Twitch, past videos | `http://rss-bridge/?action=display&bridge=TwitchBridge&channel=<channel>&type=archive&format=Atom` |
| X (Twitter) list | `http://rsshub:1200/twitter/list/<list id>`. The id is the number in the list's URL. Needs `RSSHUB_TWITTER_AUTH_TOKEN`. |
| Site without RSS | Open RSS-Bridge (port 8093), pick **CSS Selector** (or **XPath**), fill in the page and selectors, and press **Atom**. Copy the URL and change its host to `http://rss-bridge`. |
| Podcasts | The podcast's feed URL. Miniflux shows a player for each episode, but does not download episodes. For offline listening, add the podcast in **Audiobookshelf** as well. |

For a blog that sends only a summary, open the feed's settings in Miniflux and turn on **Fetch original content**. Miniflux then downloads each full article.

## Moving from Feedly

1. Export your subscriptions from Feedly as OPML (a standard subscription-list file).
2. Miniflux > Settings > Import: choose the file. Feedly's collections become Miniflux categories.

## ReactFlux

[ReactFlux](https://github.com/electh/ReactFlux) is a second web reader for the same Miniflux, at `https://reader.prinzpiuz.in`. Its card layout shows a cover image and the first lines of each entry, so you can scan YouTube videos, XKCD comics, tweets and articles without opening each one. Miniflux at `feed.prinzpiuz.in` stays for settings, feeds and the Kindle plugin.

How it works:

- The container serves only static files. ReactFlux runs in your browser and calls Miniflux's API at `https://feed.prinzpiuz.in` directly. Miniflux's API allows calls from other sites (it sends `Access-Control-Allow-Origin: *`).
- Your login is stored in the browser (local storage for `reader.prinzpiuz.in`), not on the server. Each browser logs in once.
- Read status, stars and feeds are Miniflux's own, so they match everywhere: Miniflux, ReactFlux and the Kindle.

Set up:

1. In Miniflux, make an API key: Settings > API Keys, named `reactflux`.
2. Open `https://reader.prinzpiuz.in`. Server: `https://feed.prinzpiuz.in`. Log in with the API key.
   Use the `https://` address. A Tailscale `http://` address fails: the browser blocks HTTP calls from an HTTPS page.
3. In ReactFlux's settings, choose the **card** layout, turn on covers, and set the number of summary lines.

YouTube entries show the thumbnail in the list. The player appears when you open the entry.

To update, set `REACTFLUX_VERSION` in `version.env` to a newer tag from [its tags](https://github.com/electh/ReactFlux/tags), without the `v`.

## GitHub trending

RSSHub's `/github/trending/<since>/<language>` route lists GitHub's trending repositories: `since` is `daily`, `weekly` or `monthly`; `language` is a language from github.com/trending URLs, or `any`. `tools/miniflux/feeds.toml` has `http://rsshub:1200/github/trending/daily/any` in the **GitHub** category.

- The route uses GitHub's GraphQL API, so RSSHub needs a token: `RSSHUB_GITHUB_ACCESS_TOKEN` in `tools/.env`. Make a fine-grained token (github.com > Settings > Developer settings > Fine-grained tokens) with access to public repositories only and no extra permissions.
- Each entry has the description and star count and links to the repository. The category has `crawler = true`, so Miniflux fetches the repository page (the README), and miniflux-ai summarizes it.
- For one language, add another URL, for example `http://rsshub:1200/github/trending/weekly/python`.

## AI summaries (miniflux-ai)

[miniflux-ai](https://github.com/Qetesh/miniflux-ai) adds a three-sentence summary to the top of each blog, Substack, Hacker News and Lobste.rs entry. It uses Google's Gemini API (free tier). The summary is written into the entry in Miniflux, so Miniflux, ReactFlux (card preview) and the Kindle plugin all show it.

How it works:

- Every 15 minutes it reads the newest 1000 unread entries from Miniflux. It skips entries that already start with a summary. (Miniflux's API returns the oldest first by default; the container's start command asks for the newest first, so new entries are not stuck behind a backlog.)
- It sends the article text (at most 20,000 characters) to Gemini, then puts the reply in front of the entry's content.
- Which feeds: all except those in `deny_list` in `tools/miniflux-ai/config.yml.template` (YouTube, Twitch, Reddit, X, XKCD). The list matches each feed's **site URL**. When you add a source that is not an article, such as a podcast, add its site URL there.
- Hacker News and Lobste.rs feeds carry only a link, so the **Tech news** category has `crawler = true` in `tools/miniflux/feeds.toml`. Miniflux fetches the article page, and miniflux-ai summarizes that.

Config:

- `tools/miniflux-ai/config.yml.template` is committed. At start, the container fills the `${...}` values from `tools/.env` and writes `config.yml` inside the container, so no key is in git.
- `tools/.env`: `MINIFLUX_AI_API_KEY` (Miniflux > Settings > API Keys, name it `miniflux-ai`), `GEMINI_API_KEY` (aistudio.google.com > Get API key), `MINIFLUX_AI_MODEL`, `MINIFLUX_AI_RPM`.
- Model: use the exact name from AI Studio. `gemini-flash-lite-latest` follows Google's newest Flash-Lite model, so a model retirement does not break it.
- `MINIFLUX_AI_RPM`: requests per minute. Keep it at or below the model's free-tier limit (AI Studio > rate limits).

Why an entry has no summary:

- **It was read before miniflux-ai reached it.** Only unread entries are summarized. A new entry waits up to 15 minutes, longer while the rate limit or the daily quota holds the queue.
- **It is outside the newest 1000 unread entries.** Mark old entries read to keep the backlog small.
- **Its feed is in `deny_list`.**
- **The Gemini call failed** (quota used up, timeout). The log shows `Error processing entry`. It is tried again at the next run if the entry is still unread.
- **The entry has no article text** (only a link), because "Fetch original content" is off for the feed or the site blocked Miniflux. The summary then reads "No summary: no article text."

Things to know:

- **Free-tier quota**: limits are per Google project and per model. The daily quota resets at midnight Pacific time. If it runs out, entries stay without a summary and are tried again at the next run.
- **First run**: it works through every unread entry that matches. With a large unread backlog, mark old entries read first, or let it catch up over a few days.
- **Privacy**: on the free tier, Google may use what you send to improve its products, and human reviewers may read it. Send only public articles.
- **"Fetch original content" on an entry** replaces its content and removes the summary. The next run adds a new one.
- Logs: `docker logs miniflux-ai`, or Dozzle.

## Reading on the Kindle

1. In Miniflux, make a category **Kindle** and put long reads in it: blogs and Substack. Keep video, Twitch, Reddit and HN out of it; they read badly on e-ink.
2. Miniflux > Settings > API Keys: create a key named `kindle`.
3. Turn on **Fetch original content** for every feed in the Kindle category (`crawler = true` in `feeds.toml` does this). The plugin downloads what Miniflux stored, so a summary-only feed otherwise arrives cut short.
4. On the Kindle, install the [miniflux.koplugin](https://github.com/AlgusDark/miniflux.koplugin) KOReader plugin from its releases (copy the `miniflux.koplugin` folder into KOReader's `plugins` folder).
5. In KOReader: Tools (wrench) > Miniflux (it may be under More tools) > Settings > Server Settings. Server address `https://feed.prinzpiuz.in` (no `/v1`), and the API key. Then Settings > Test connection.
6. On Wi-Fi, open Miniflux > Read entries > the Kindle category. Tap and hold an entry to select several, then **Download Selected**. The plugin does not download anything by itself.
7. Read offline. Read status is queued and goes back to Miniflux at the next connection.
8. Now and then, delete old downloads: **Local**, select, **Delete Selected**. The plugin has no automatic cleanup.

For an article already downloaded cut short: open it in Miniflux, click **Fetch original content**, delete the Kindle copy, and download it again.

The public URL works without Tailscale on the Kindle.

## X (Twitter) lists

RSSHub's X routes need the `auth_token` cookie of a logged-in X account. Use a spare account, not your own: X can lock an account that is used this way.

1. Log in to x.com with the spare account in a private browser window.
2. Developer tools > Application (Chrome) or Storage (Firefox) > Cookies > `https://x.com` > copy `auth_token`.
3. Put it in `tools/.env` as `RSSHUB_TWITTER_AUTH_TOKEN`, then `docker compose up -d rsshub`.
4. Close the private window without logging out. Logging out ends the session and the token.
5. The spare account must be able to see the list: follow it, or make sure the list is public.

If list feeds start to fail with errors about authentication, the token expired. Repeat the steps.

## The shared PostgreSQL

The `shared-postgres` service (infra stack) is meant to hold the databases of all homelab apps, one database and role per app. Miniflux is the first. Its data is in `/data/postgres`.

- **First start:** `infra/shared-postgres-init/10-miniflux.sh` creates the `miniflux` role and database. The image runs init scripts only when `/data/postgres` is empty.
- **Adding an app later:** the init scripts do not run again. Create the role and database by hand:
  ```bash
  docker exec -it shared-postgres psql -U postgres
  CREATE ROLE <app> LOGIN PASSWORD '<password>';
  CREATE DATABASE <app> OWNER <app>;
  ```
- **Backups:** `/data` is not backed up by Backrest, and copying the files of a running database is not safe anyway. Dump it to `/configs`, which Backrest does back up:
  ```bash
  docker exec shared-postgres pg_dumpall -U postgres | gzip > /configs/postgres-backup/all.sql.gz
  ```
  Run this daily, for example from cron, before Backrest's backup.

## Troubleshooting

| Problem | Cause | Fix |
|---|---|---|
| Miniflux: "private network" error on an `rss-bridge` or `rsshub` feed | `FETCHER_ALLOW_PRIVATE_NETWORKS` is off. | It is on in the compose file. Recreate Miniflux. |
| Miniflux does not start: password authentication failed | `MINIFLUX_DB_PASSWORD` differs between `infra/.env` and `tools/.env`, or Postgres was first started without it. | Make them equal. If Postgres started before, set the password by hand: `ALTER ROLE miniflux PASSWORD '…';` |
| X list feed is empty or fails | The `auth_token` expired, or the spare account cannot see the list. | Get a new token. Check the list in the spare account. |
| Reddit feed fails with 429 | Reddit rate limits. | Lower how often Miniflux polls it (feed settings), or use RSS-Bridge's Reddit bridge. |
