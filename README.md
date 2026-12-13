<h1 align="center">Spotify for Omarchy</h1>

<p align="center">
  Control the official Spotify client from the <a href="https://omarchy.org/">Omarchy</a> bar,
  and search tracks, artists and playlists without leaving your desktop.
</p>

<p align="center">
  <img alt="Omarchy Quattro" src="https://img.shields.io/badge/Omarchy-Quattro%204.x-1f2328">
  <img alt="Plugin kind" src="https://img.shields.io/badge/kind-bar%20widget-1DB954">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <img src="preview.png" alt="Spotify panel open from the Omarchy bar, showing the current track with its progress, playback, shuffle and repeat controls, track search and main artists" width="353">
  <br>
  <sub>The panel right after install: playback already works; search, artists and playlists wait for the Spotify setup.</sub>
</p>

## Install

```bash
omarchy plugin add https://github.com/ingermanr/omarchy-spotify --enable
```

Playback control works right away. Search, artists and playlists are optional
and need a one-time [Spotify setup](#set-up-search-artists-and-playlists).

## What you get

| | Ready after install | After the Spotify setup |
| --- | :---: | :---: |
| Bar icon: dimmed when Spotify is closed, normal when paused, bright while playing | ✓ | ✓ |
| Left click opens the panel (and starts Spotify in the background if it is not running); right click plays/pauses; mouse wheel changes the volume | ✓ | ✓ |
| Current track with title, artist, album and album art; previous, play/pause, next | ✓ | ✓ |
| Shuffle on/off and repeat (off, playlist, track) buttons that show Spotify's current setting | ✓ | ✓ |
| Progress bar with elapsed and total time | ✓ | ✓ |
| Optional notification when the song changes (off by default) | ✓ | ✓ |
| Optional "Artist – Title" beside the bar icon (off by default) | ✓ | ✓ |
| Settings inside the panel: optional features, main artists, login, keyboard shortcuts and a hotkey line to copy | ✓ | ✓ |
| Search for songs, artists and playlists, shown in groups (Enter searches; Esc, ✕ or an empty query clears) | | ✓ |
| *Main artists*, each with its best-known songs | | ✓ |
| Your own playlists, played with one click | | ✓ |
| The songs of each playlist: play one and the playlist goes on from there | | ✓ |

Playback talks to the Spotify client on your desktop (MPRIS over D-Bus), so it
needs no account setup. The other features use the Spotify Web API, which
needs a Spotify developer app and your login.

## Requirements

- Omarchy Quattro (4.x) with the `omarchy plugin` commands
- The official Spotify client, installed as `spotify`
- `curl`, `jq`, `python3` and `gdbus` (part of `glib2`)
- For search, artists and playlists only: a **Spotify Premium** account.
  Spotify requires it for the owner of a developer app.

## Set up search, artists and playlists

Do this once. Skip it if you only want playback control.

1. **Create a Spotify app** at <https://developer.spotify.com/dashboard>.
   - Under **Redirect URIs**, add exactly `http://127.0.0.1:8888/callback`.
   - Under **Which API/SDKs are you planning to use?**, choose *Web API*.
2. **Give the widget your app's Client ID** (it is shown on the app's page and
   is not a secret):

   ```bash
   omarchy bar set io.github.ingermanr.spotify spotifyClientId <client-id>
   ```

3. **Log in**: open the panel from the bar and click **Log in to Spotify**
   under *Playlists*. Accept in the browser that opens.

That is it: search, *Main artists* (your top artists, or the ones you choose
in [`favoriteArtists`](#settings)) and your playlists now load. You stay
logged in, even after a reboot, because the panel renews the access token on
its own. While logged in, *Play* also starts playback directly instead of
opening the item in the Spotify client.

> [!NOTE]
> A new Spotify app runs in development mode: only its owner and up to five
> accounts added under **User Management** in the app settings can log in.

### Something not working?

Run `doctor`: it checks playback and the Spotify setup, and prints the fix for
each problem it finds.

```bash
~/.config/omarchy/plugins/io.github.ingermanr.spotify/bin/spotify-plugin doctor
```

### Log out

```bash
~/.config/omarchy/plugins/io.github.ingermanr.spotify/bin/spotify-plugin logout
```

You can also revoke the login from your Spotify account's *Manage apps* page.

### Other ways to connect (advanced)

You do not need these if you logged in.

| Option | What it gives you | Limits |
| --- | --- | --- |
| `spotifyClientSecret` (with the Client ID) | Search and the artists in `favoriteArtists` | No playlists or top artists: those need a login. The secret is stored in plain text in `~/.config/omarchy/shell.json`, so use a dedicated app. |
| `spotifyAccessToken` | Everything the login gives | Spotify user tokens expire after an hour and are not renewed. It wins over the login while set. |

## Settings

Open the panel and press the cog to change the optional features, the
refresh interval and your main artists, log in or out, and see the keyboard
shortcuts. The panel also shows a line to add to `~/.config/hypr/bindings.lua`
for a hotkey that opens it (`SUPER + ALT + M` by default, change it if you
like). The Spotify credentials are not shown there: set them in Omarchy's
plugin settings, or from a terminal.

From a terminal: `omarchy bar set io.github.ingermanr.spotify <key> <value>`.

| Key | Default | Description |
| --- | --- | --- |
| `refreshIntervalSec` | `5` | Status polling interval in seconds (2–300). |
| `notifyOnTrackChange` | `false` | Show a desktop notification with the title, artist and album when a new song starts. It can arrive up to one polling interval late. |
| `showTrackOnBar` | `false` | Show "Artist – Title" beside the bar icon on horizontal bars, trimmed to a fixed width. |
| `favoriteArtists` | empty | Comma-separated artists for the *Main artists* list. Empty uses your personal top artists when you are logged in. |
| `spotifyClientId` | empty | Spotify app Client ID, needed to log in. |
| `spotifyClientSecret` | empty | Optional. Spotify app Client Secret, for search without logging in. Stored in plain text. |
| `spotifyAccessToken` | empty | Optional. A bearer token used instead of the login; it is not renewed. |

## Security

- Credentials reach the helper through its environment, never its command
  line: `curl` reads them from a config on stdin and the bundled Python reads
  them from its environment. Other local users cannot see them in
  `/proc/<pid>/cmdline`.
- API response bodies and search queries stay out of process arguments too.
- `curl` ignores `~/.curlrc`, only speaks HTTPS, and never forwards the bearer
  token to another origin on redirect.
- Every Spotify answer is capped at 2 MiB and 10 seconds, so a huge or stalled
  response cannot exhaust memory or hang the panel.
- Album art only loads from Spotify's image CDN (`i.scdn.co`), never from a
  local file or another host the player names, and is dropped if it takes
  more than 10 seconds.
- The login is saved in `~/.local/state/omarchy-spotify/login.json`, readable
  only by you (mode 600). It holds a refresh token that keeps you logged in;
  `spotify-plugin logout` deletes it, and you can revoke it at any time from
  your Spotify account's *Manage apps* page.
- Cached artist and track data is kept per account in your runtime directory
  and clears when you log out of your desktop session.

## Command-line helper

Everything runs through `bin/spotify-plugin`, a bash helper shipped inside the
plugin. The QML resolves it relative to `Panel.qml`, so the plugin is
self-contained. You can also call it from a shell:

```bash
~/.config/omarchy/plugins/io.github.ingermanr.spotify/bin/spotify-plugin status
```

| Command | Description |
| --- | --- |
| `status` | JSON with running, playing, title, artist, album, album art URL (Spotify CDN only), position and length in milliseconds, shuffle (true/false) and loop (`None`, `Playlist` or `Track`) |
| `play-pause` · `play` · `pause` · `next` · `previous` | Playback control |
| `volume <delta>` | Change the volume by `delta` points (-100 to 100), kept within 0–100% |
| `shuffle` | Turn shuffle on or off |
| `repeat` | Cycle repeat: off → playlist → track → off |
| `launch` | Start Spotify in the background (a hidden Hyprland workspace) if it is not running |
| `show` | Bring the Spotify window to the current workspace and focus it, or start Spotify if it is not running |
| `notify-track` | Show a desktop notification for the current track |
| `search <query>` | Search tracks, artists and playlists, up to 5 of each (`search -` reads the query from stdin) |
| `playlists` | Your own playlists (needs the login or an access token) |
| `artists` | Main artists (favourites or top artists) |
| `top-tracks <artist_id>` | An artist's best-known songs, found through track search |
| `playlist-tracks <playlist_id>` | The first 20 songs of a playlist (Spotify may refuse playlists that are not yours) |
| `play-uri <uri> [<track_uri>]` | Play a context or track; with a track, start the playlist or album at that song |
| `play-tracks <uri>...` | Queue several tracks |
| `play-artist-top <id>` | Play an artist's best-known songs |
| `open-uri <uri>` | Open a URI in the client |
| `login` | Log in to Spotify in the browser and keep the login (needs `SPOTIFY_CLIENT_ID`) |
| `login-status` | Whether a login is saved, as `{"logged_in": true}` (never shows a token) |
| `logout` | Forget the saved login |
| `doctor` | Check playback and the Spotify setup and explain how to fix what is missing; exits 1 when something is broken |

## Development

Validate the installed plugin:

```bash
omarchy plugin validate ~/.config/omarchy/plugins/io.github.ingermanr.spotify
```

Run the tests:

```bash
for t in tests/*.sh; do [[ "$t" == */lib.sh ]] || "$t"; done
```

The tests run the helper against `curl` and `python3` shims and a fake HTTPS
handler, so they make no network requests. `tests/qml-logic.sh` checks the
panel's JavaScript logic with Qt's `qmltestrunner`, and skips when it is not
installed.

| Test | Fails when |
| --- | --- |
| `tests/secrets-not-in-argv.sh` | A credential, API response body or search query reaches a process argument |
| `tests/credentials-stay-on-origin.sh` | `curl` loads `~/.curlrc`, uses anything but HTTPS, or a redirect sends the token to another origin |
| `tests/cache-per-account.sh` | Switching or clearing credentials still shows the previous account's top artists or tracks |
| `tests/status-album-art.sh` | `status` drops the album art URL, or passes one that is not from Spotify's image CDN |
| `tests/doctor.sh` | `doctor` misses a missing client, option or broken login, prints a credential, or fails on something optional |
| `tests/status-progress.sh` | `status` drops the playback position or track length, or passes a malformed or negative one |
| `tests/bounded-responses.sh` | A Spotify answer is read past 2 MiB or 10 seconds, or a `curl` call has no size and time cap |
| `tests/volume-step.sh` | `volume` leaves 0–100%, or accepts a delta that is not a small integer |
| `tests/shuffle-repeat.sh` | `shuffle` does not flip the setting, `repeat` skips a step or sets an unknown value, or `status` drops either one |
| `tests/artist-songs.sh` | `top-tracks` calls the endpoint Spotify removed, or shows a namesake's songs |
| `tests/clear-messages.sh` | A message names environment variables instead of plugin settings, or an API failure shows as a raw HTTP or parse error |
| `tests/persistent-login.sh` | The login is not saved privately, a token leaks to argv or output, an expiring token is not refreshed (or is refreshed twice at once), or `logout` keeps the login |
| `tests/playlists-user.sh` | `playlists` calls the closed featured endpoint, or shows an empty list instead of explaining a missing or rejected token |
| `tests/playlist-songs.sh` | `playlist-tracks` calls the removed `/tracks` endpoint, lists a removed song, local file or episode, or gives no reason when Spotify refuses a playlist; or `play-uri` does not start the playlist at the chosen song |
| `tests/login-status.sh` | `login-status` reads a missing or broken login as saved, or shows a token |
| `tests/launch-hidden.sh` | `launch` shows Spotify instead of starting it on a hidden workspace, starts it twice, or `show` does not bring its window forward |
| `tests/open-uri.sh` | `open-uri` fails with a shell error, or does not open the URI in the client or start Spotify with it; or `play-uri` without a usable login opens the whole playlist instead of the chosen song |
| `tests/qml-logic.sh` | The bar tooltip drops the title, artist or album, lets a long or multi-line field stretch it, or cuts an emoji in half; the bar label is not "Artist – Title" on one line; a track change notifies while the setting is off, on the first status, or for the same track; a shuffle or repeat click does not show the next mode at once; a settings change drops another setting, lets the refresh interval leave 2–300 s, or leaves blanks in the main artists; a setting the shell could not store, or a failed copy, goes unreported or one hides the other; a playlist waiting for another load is not shown as loading, or a failed load is kept; or a login-status answer from before a login or logout is used, or a check asked for during another one is lost or run twice |
| `tests/search-groups.sh` | `search` makes more than one call, returns more than 5 per group, or passes a null entry or a URI that is not a plain Spotify ID of its type |
| `tests/notify-track.sh` | `notify-track` leaves the body's markup unescaped, lets a title act as a `notify-send` option, or notifies with no track |

## Changelog

### 1.3.0

- Progress bar with elapsed and total time in the panel.
- `doctor` command that explains what is missing and how to fix it.
- Spotify starts in the background when the plugin activates; *Open Spotify*
  brings its window forward.
- Shuffle and repeat buttons that show Spotify's current setting.
- The panel keeps a fixed height and scrolls; *Main artists* shows up to 10
  and *Playlists* up to 5.
- Search finds songs, artists and playlists, shown in groups; ✕, an empty
  query or Esc clears it.
- Play a playlist from its row, or open its songs and play one: the playlist
  goes on from that song.
- The bar tooltip shows title, artist and album on separate lines.
- Optional: the song beside the bar icon, and a desktop notification when the
  song changes.
- Settings inside the panel: optional features, refresh interval, main
  artists, the Spotify login, keyboard shortcuts and a hotkey line to copy.
  It says when a setting could not be stored.
- Fixed: opening a Spotify link failed with a shell error.

### 1.2.0

- *Log in to Spotify* button: log in once and stay logged in, with the access
  token renewed automatically. Replaces pasting a one-hour access token.
- Without a Client ID, *Playlists* names the setting to fill in.
- The README separates what works after install from the optional Spotify
  setup, and explains how to set options with `omarchy bar set`.
- Spotify answers are capped at 2 MiB and 10 seconds, and album art only loads
  from Spotify's image CDN, with a 10-second deadline.

### 1.1.0

- Album art in the panel.
- Mouse wheel over the bar icon changes Spotify's volume.
- Esc clears the search before closing the panel.
- *Playlists* lists your own playlists (needs an access token); Spotify closed
  featured playlists to new developer apps.
- Artist songs come from track search, since Spotify removed the top tracks
  endpoint.
- Messages name the plugin setting to fill in, and explain expired tokens,
  denied requests, rate limits and network errors.

### 1.0.0

- First release.

## Uninstall

```bash
omarchy plugin remove io.github.ingermanr.spotify
```

This deletes the plugin folder. If you logged in, log out first (see
[Log out](#log-out)) or delete `~/.local/state/omarchy-spotify/`, which holds
the login. Cached data clears when you log out of your desktop session.

## License

[MIT](LICENSE)
