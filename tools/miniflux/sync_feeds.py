#!/usr/bin/env python3
"""Add the subscriptions in feeds.toml to Miniflux.

Creates missing categories and feeds, and moves a listed feed to its listed
category and crawler setting if they differ. It never deletes anything: feeds
that are in Miniflux but not in the file are only reported.

Usage:
    MINIFLUX_API_KEY=... ./sync_feeds.py [--dry-run] [--file feeds.toml]

Environment:
    MINIFLUX_API_KEY  API key (Miniflux > Settings > API Keys). Required.
    MINIFLUX_URL      Default: http://localhost:8092

Needs Python 3.11 or later (tomllib). No other packages.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

# Miniflux fetches these over the Docker network.
RSSHUB = "http://rsshub:1200"
RSS_BRIDGE = "http://rss-bridge"

SOURCE_KEYS = (
    "feeds",
    "pages",
    "youtube",
    "twitch_live",
    "twitch_videos",
    "reddit",
    "substack",
    "x_lists",
    "podcasts",
)


class MinifluxError(Exception):
    pass


class Miniflux:
    def __init__(self, base_url: str, api_key: str):
        self.base = base_url.rstrip("/") + "/v1"
        self.key = api_key

    def call(self, method: str, path: str, body: dict | None = None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("X-Auth-Token", self.key)
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read()
        except urllib.error.HTTPError as err:
            try:
                msg = json.loads(err.read()).get("error_message", "")
            except (ValueError, AttributeError):
                msg = ""
            raise MinifluxError(f"HTTP {err.code} {msg}".strip()) from None
        except urllib.error.URLError as err:
            raise MinifluxError(f"cannot reach Miniflux: {err.reason}") from None
        return json.loads(raw) if raw else None

    def discover(self, url: str) -> list[dict]:
        return self.call("POST", "/discover", {"url": url}) or []


def youtube_feed(mf: Miniflux, value: str, shorts: bool) -> str:
    """Return the feed URL for a YouTube channel."""
    value = value.strip()
    match = re.search(r"(UC[\w-]{22})", value)
    if match:
        channel_id = match.group(1)
    else:
        page = value
        if not page.startswith("http"):
            page = "https://www.youtube.com/" + (page if page.startswith("@") else "@" + page)
        found = None
        for sub in mf.discover(page):
            m = re.search(r"channel_id=(UC[\w-]{22})", sub.get("url", ""))
            if m:
                found = m.group(1)
                break
        if not found:
            raise MinifluxError(
                f"no channel id found for {value}. Use the channel URL that "
                "contains /channel/UC..., or the UC... id."
            )
        channel_id = found
    if shorts:
        return f"https://www.youtube.com/feeds/videos.xml?channel_id={channel_id}"
    # UULF + the channel id without "UC" is the channel's videos-only playlist.
    return f"https://www.youtube.com/feeds/videos.xml?playlist_id=UULF{channel_id[2:]}"


def resolve(mf: Miniflux, key: str, value: str, category: dict) -> str:
    """Turn one source entry into a feed URL."""
    value = str(value).strip()
    if key in ("feeds", "podcasts"):
        return value
    if key == "pages":
        subs = mf.discover(value)
        if not subs:
            raise MinifluxError(f"no feed found on {value}")
        return subs[0]["url"]
    if key == "youtube":
        return youtube_feed(mf, value, bool(category.get("youtube_shorts", False)))
    if key == "twitch_live":
        return f"{RSSHUB}/twitch/live/{value.lower()}"
    if key == "twitch_videos":
        query = urllib.parse.urlencode(
            {
                "action": "display",
                "bridge": "TwitchBridge",
                "channel": value.lower(),
                "type": "archive",
                "format": "Atom",
            }
        )
        return f"{RSS_BRIDGE}/?{query}"
    if key == "reddit":
        sub, _, period = value.removeprefix("r/").partition(":")
        return f"https://www.reddit.com/r/{sub}/top/.rss?t={period or 'day'}"
    if key == "substack":
        domain = value if "." in value else f"{value}.substack.com"
        domain = domain.removeprefix("https://").removeprefix("http://").rstrip("/")
        return f"https://{domain}/feed"
    if key == "x_lists":
        match = re.search(r"(\d{5,})", value)
        if not match:
            raise MinifluxError(f"no list id in {value}")
        return f"{RSSHUB}/twitter/list/{match.group(1)}"
    raise MinifluxError(f"unknown source key {key}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", default=str(Path(__file__).with_name("feeds.toml")))
    parser.add_argument("--dry-run", action="store_true", help="show changes, change nothing")
    args = parser.parse_args()

    api_key = os.environ.get("MINIFLUX_API_KEY", "")
    if not api_key:
        print("Set MINIFLUX_API_KEY first.", file=sys.stderr)
        return 2
    mf = Miniflux(os.environ.get("MINIFLUX_URL", "http://localhost:8092"), api_key)

    with open(args.file, "rb") as fh:
        config = tomllib.load(fh)

    try:
        categories = {c["title"]: c for c in mf.call("GET", "/categories")}
        feeds = {f["feed_url"]: f for f in mf.call("GET", "/feeds")}
    except MinifluxError as err:
        print(f"error: {err}", file=sys.stderr)
        return 1

    dry = "(dry run) " if args.dry_run else ""
    counts = {"added": 0, "updated": 0, "unchanged": 0, "failed": 0}
    listed: set[str] = set()

    for cat in config.get("category", []):
        name = cat["name"]
        hide = bool(cat.get("hide_globally", False))
        crawler = bool(cat.get("crawler", False))
        unknown = set(cat) - set(SOURCE_KEYS) - {"name", "crawler", "hide_globally", "youtube_shorts"}
        if unknown:
            print(f"! {name}: unknown keys {sorted(unknown)}, ignored")

        existing = categories.get(name)
        if existing is None:
            print(f"{dry}+ category {name}")
            if not args.dry_run:
                existing = mf.call("POST", "/categories", {"title": name, "hide_globally": hide})
                categories[name] = existing
        elif bool(existing.get("hide_globally")) != hide:
            print(f"{dry}~ category {name}: hide_globally={hide}")
            if not args.dry_run:
                mf.call("PUT", f"/categories/{existing['id']}", {"hide_globally": hide})
        cat_id = existing["id"] if existing else None

        for key in SOURCE_KEYS:
            for value in cat.get(key, []):
                try:
                    url = resolve(mf, key, value, cat)
                except MinifluxError as err:
                    counts["failed"] += 1
                    print(f"! {name}: {value}: {err}")
                    continue
                listed.add(url)
                feed = feeds.get(url)
                if feed is None:
                    print(f"{dry}+ {name}: {url}")
                    if not args.dry_run:
                        try:
                            mf.call(
                                "POST",
                                "/feeds",
                                {"feed_url": url, "category_id": cat_id, "crawler": crawler},
                            )
                        except MinifluxError as err:
                            counts["failed"] += 1
                            print(f"! {name}: {url}: {err}")
                            continue
                    counts["added"] += 1
                    continue
                change = {}
                if feed["category"]["title"] != name:
                    # cat_id is None only in a dry run, for a category not made yet.
                    change["category_id"] = cat_id if cat_id is not None else name
                if bool(feed.get("crawler")) != crawler:
                    change["crawler"] = crawler
                if change:
                    print(f"{dry}~ {name}: {url} {change}")
                    if not args.dry_run:
                        mf.call("PUT", f"/feeds/{feed['id']}", change)
                    counts["updated"] += 1
                else:
                    counts["unchanged"] += 1

    extra = sorted(set(feeds) - listed)
    if extra:
        print(f"\nIn Miniflux but not in {Path(args.file).name} (left alone):")
        for url in extra:
            print(f"  {feeds[url]['category']['title']}: {url}")

    print("\n" + dry + ", ".join(f"{v} {k}" for k, v in counts.items()))
    return 1 if counts["failed"] else 0


if __name__ == "__main__":
    sys.exit(main())
