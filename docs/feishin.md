# Feishin: minimal UI

Feishin is the web music player at `mplay.prinzpiuz.in`. Its settings in
`arr/feishin.env` make the interface minimal. The `feishin` service in
`arr/docker-compose.yml` reads that file with `env_file`. The file holds no
secrets, so it is committed (`.gitignore` makes an exception for it). This page explains what
they change, how to apply them, and what to check after an upgrade.

## How the settings work

The Feishin image reads `FS_*` environment variables into `settings.js`.

- They are **defaults**. Feishin uses them only when a browser has no saved
  Feishin settings.
- A browser that opened Feishin before keeps its own saved settings. To get the
  new defaults there, clear the site data for `mplay.prinzpiuz.in` once.
  - Chrome: site settings → Delete data.
  - Firefox: padlock icon → Clear cookies and site data.
  - You must log in again afterwards.
- After the first load, every change you make in Feishin's Settings page wins.
  A later change to `arr/feishin.env` does not reach that browser until you
  clear its site data again.

The full list of variables is in Feishin's `docs/ENV_SETTINGS.md`, at the tag
that matches `FEISHIN_VERSION`.

## What the settings change

| Variable | Effect |
|---|---|
| `FS_GENERAL_HOME_FEATURE=false` | No large featured carousel on the home page |
| `FS_GENERAL_SHOW_RATINGS=false` | No star ratings anywhere |
| `FS_GENERAL_EXTERNAL_LINKS=false` | No external links on album and artist pages |
| `FS_GENERAL_LAST_FM`, `_MUSIC_BRAINZ`, `_LISTEN_BRAINZ`, `_QOBUZ` `=false` | No Last.fm, MusicBrainz, ListenBrainz or Qobuz links |
| `FS_GENERAL_ARTIST_BACKGROUND=false` | No large blurred image behind artist pages |
| `FS_GENERAL_SHOW_LYRICS_IN_SIDEBAR=false` | No lyrics panel in the right sidebar |
| `FS_GENERAL_SHOW_VISUALIZER_IN_SIDEBAR=false` | No visualizer panel in the right sidebar |
| `FS_GENERAL_SIDEBAR_PLAYLIST_MODE=compact` | Short playlist rows in the left sidebar. The list stays, because the Delete and Wrong playlists are used from it (see [music-sync.md](music-sync.md)). |
| `FS_CSS_ENABLED=true` and `FS_CSS_CONTENT` | Custom CSS, below |

### Custom CSS

`FS_CSS_CONTENT` hides parts that have no setting:

| Rule | Hides |
|---|---|
| `#left-sidebar a[href='#/library/artists']` | The "Artists" (all artists) link. The album-artists link, also labelled "Artists", stays. |
| `#left-sidebar a[href='#/library/genres']`, `…/folders`, `#/radio` | The Genres, Folders and Radio links |
| `.fs-playerbar-module-right-grid-item > div > div:first-child` | The Auto DJ row above the player buttons. It uses `visibility: hidden`, so the buttons stay centred. |
| `.fs-playerbar-module-right-grid-item > div > div:nth-child(2) > :first-child` | The sleep timer button |

Rules for editing the value:

- Keep the double quotes around it. Without them, Compose treats ` #` as the
  start of a comment and cuts the value at the first `#left-sidebar`.
- Keep it on one line. Inside the value, do not use double quotes,
  backslashes or `$`. Feishin puts the value inside a JavaScript string, and
  Compose reads `$` as a variable.
- To check the value Compose will pass, run
  `docker compose config feishin` and read `FS_CSS_CONTENT`.
- Feishin removes `url(...)` and `content:` from custom CSS.

### Why the selectors are stable, and when they break

- Feishin builds its CSS class names as `fs-<file>-module-<class>`, with no
  hash. They change only when Feishin renames a file or a class.
- The sidebar rules match link targets, which follow Feishin's routes.
- The two player-bar rules depend on the **order** of the buttons. Icons have
  no names in the page, so there is no other way to target them.
  - On the web build the order is: sleep timer, player settings, lyrics,
    favorite, queue, volume. The DLNA cast button exists only in the desktop
    app.
  - If a Feishin release adds or moves a button, the rule can hide the wrong
    one.

After each Feishin upgrade, open the player and check that the sleep timer is
the only missing button. If it is not, change the rule or delete it.

## Settings that only the UI can change

Some settings have no `FS_*` variable. Set them once in Settings → General.
To copy them to another browser, use Settings → Advanced → export, then import.

- **Sidebar configuration**: the order of the sidebar links, and which ones
  show. CSS already hides four of them.
- **Home page configuration**: which home sections show, and their order.
- **Show favorites**: the heart buttons.
- **Show skip buttons** and **player bar button size**.

## Undo

- To undo one change, delete its line from `arr/feishin.env` and recreate
  the container. Then clear the browser's site data.
- To turn off only the CSS in one browser, use Settings → Advanced → Custom CSS.
