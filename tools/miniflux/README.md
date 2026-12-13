# Miniflux subscriptions

`feeds.toml` is the list of what Miniflux follows. `sync_feeds.py` adds that
list to Miniflux through its API. For the services and feed URL formats, see
[docs/feeds.md](../../docs/feeds.md).

## What the script does

- Creates each category in `feeds.toml` that Miniflux does not have.
- Adds each feed that Miniflux does not have, in its category, with the
  category's `crawler` setting.
- Moves a feed that is already in Miniflux to its listed category, and sets
  its `crawler` setting, if they differ.
- **Never deletes.** Feeds in Miniflux that are not in the file are listed at
  the end and left alone. Remove them in Miniflux if you want them gone.

Running it twice is safe. The second run reports everything as unchanged.

## Run it

On the homelab server, from the repo folder (needs Python 3.11 or later; no
packages):

```bash
read -rsp "Miniflux API key: " MINIFLUX_API_KEY; echo; export MINIFLUX_API_KEY
python3 tools/miniflux/sync_feeds.py --dry-run   # shows what would change
python3 tools/miniflux/sync_feeds.py             # makes the changes
unset MINIFLUX_API_KEY
```

- Make the key in Miniflux > Settings > API Keys. A key named `sync` keeps it
  apart from the Kindle key.
- `MINIFLUX_URL` defaults to `http://localhost:8092`. Set it to run the script
  from another machine, for example over Tailscale.
- Lines starting with `!` are failures. The script carries on and exits with
  code 1 at the end.

## Add a subscription

1. Add it to the right category in `feeds.toml`. The comment at the top of the
   file lists every source key.
2. Run the script with `--dry-run`, then without it.
3. Commit `feeds.toml`.

### Source keys

| Key | Write | Becomes |
|---|---|---|
| `feeds` | A feed URL | The same URL |
| `pages` | A web page, for example a blog's home page | The first feed Miniflux finds on the page |
| `youtube` | `@handle`, a channel URL, or a channel id (`UC…`) | The channel's videos feed, **without Shorts**. Set `youtube_shorts = true` on the category to get the full channel feed. |
| `twitch_live` | A channel name | `http://rsshub:1200/twitch/live/<name>`: one entry each time the channel goes live |
| `twitch_videos` | A channel name | RSS-Bridge's Twitch feed: one entry per past broadcast |
| `reddit` | `subreddit`, or `subreddit:week` (also `hour`, `month`, `year`, `all`) | That period's top posts. The default is `day`. |
| `substack` | `name`, or a custom domain | `https://<name>.substack.com/feed` |
| `x_lists` | A list URL or id | `http://rsshub:1200/twitter/list/<id>`. Needs `RSSHUB_TWITTER_AUTH_TOKEN` (see docs/feeds.md). |
| `podcasts` | A podcast feed URL | The same URL. Miniflux shows a player for each episode. |

### Category options

| Option | Effect |
|---|---|
| `crawler = true` | Miniflux fetches each article's web page and saves the full text ("Fetch original content"). Use it for feeds that send only a summary, and for anything you read on the Kindle. |
| `hide_globally = true` | The category's entries stay out of the main Unread list. Useful for busy categories such as Reddit. |
| `youtube_shorts = true` | YouTube channels in this category use the full channel feed, Shorts included. |

## Finding a YouTube channel

- Open the channel and copy its address, for example
  `https://www.youtube.com/@veritasium`. Paste either the full address or
  `@veritasium`.
- For a handle, Miniflux reads the channel page to find the channel id. If
  that fails, the script prints `no channel id found`. Then use the channel id:
  on the channel page, open **About** (the "more" link), **Share channel**,
  **Copy channel ID**.

## Limits

- **Podcasts in Miniflux** play in the browser, but Miniflux does not download
  episodes for offline listening. For that, add the podcast in Audiobookshelf
  as well.
- **Reddit** may rate-limit or block feeds when Miniflux polls many subreddits.
  If a Reddit feed shows errors in Miniflux, list fewer subreddits or use
  `:week`.
- **X lists** stop working when the spare account's `auth_token` expires. Get a
  new one, as docs/feeds.md describes.
