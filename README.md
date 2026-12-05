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
  <img src="preview.png" alt="Spotify panel open from the Omarchy bar, showing the current track, playback controls, track search, main artists and playlists" width="349">
  <br>
  <sub>The panel before API credentials are set: playback already works, search and lists ask for credentials.</sub>
</p>

## Install

```bash
omarchy plugin add https://github.com/ingermanr/omarchy-spotify --enable
```

That is all you need for playback control. Add [API credentials](#spotify-api-credentials)
later if you want search, artists and playlists.

## Features

| Feature | Needs credentials |
| --- | --- |
| Bar icon that reflects state: dimmed when Spotify is closed, normal when paused, bright while playing | No |
| Left click launches Spotify or opens the panel; right click toggles play/pause; mouse wheel changes Spotify's volume | No |
| Current track (title, artist, album, album art) with previous, play/pause and next | No |
| Track search from the panel (Enter searches, Esc clears the search) | Yes |
| *Main artists* list with each artist's best-known songs | Yes |
| Your own playlists, with a *Log in to Spotify* button that keeps you logged in | Client ID and login |

Playback goes through MPRIS over D-Bus, so it works without a Spotify account
or developer app. Search, artists and playlists use the Spotify Web API.

## Requirements

- Omarchy Quattro (4.x) with the `omarchy plugin` commands
- The official Spotify client, installed as `spotify`
- `curl`, `jq`, `python3` and `gdbus` (part of `glib2`)

## Spotify API credentials

1. Create an app at <https://developer.spotify.com/dashboard>.
2. Copy its **Client ID** and **Client Secret**.
3. Set them as widget options:

   ```bash
   omarchy bar set io.github.ingermanr.spotify spotifyClientId <client-id>
   omarchy bar set io.github.ingermanr.spotify spotifyClientSecret <client-secret>
   ```

> [!WARNING]
> These values are stored in plain text in `~/.config/omarchy/shell.json`.
> Use a dedicated Spotify app for this widget and do not reuse a secret you
> keep anywhere sensitive.

### Log in for your playlists

The *Playlists* section lists your own playlists, so it needs you logged in:
Spotify no longer offers featured playlists to new developer apps.

1. In your Spotify app settings, add `http://127.0.0.1:8888/callback` as a
   **Redirect URI**. While the app is in development mode, also add your
   account under **User Management**.
2. Set *Spotify Client ID* (`spotifyClientId`, see above).
3. Open the panel and click **Log in to Spotify** under *Playlists*, then
   accept in the browser.

The login lasts until you revoke it: the panel renews its access token when it
expires. Being logged in also loads your top artists and lets *Play* start
playback directly instead of opening the item in the Spotify client. To log
out, run `spotify-plugin logout` (see [Command-line helper](#command-line-helper)).

Instead of logging in, you can paste a bearer token into *Spotify Access
Token*; it wins over the login, but stops working when it expires (after an
hour for Spotify user tokens).

## Settings

Change them with `omarchy bar set io.github.ingermanr.spotify <key> <value>`.

| Key | Default | Description |
| --- | --- | --- |
| `refreshIntervalSec` | `5` | Status polling interval in seconds (2–300). |
| `favoriteArtists` | empty | Comma-separated artists for the *Main artists* list. Empty uses your personal top artists when you are logged in. |
| `spotifyClientId` | empty | Spotify app Client ID. |
| `spotifyClientSecret` | empty | Spotify app Client Secret, stored in plain text. |
| `spotifyAccessToken` | empty | Optional bearer token used instead of the login and the client credentials flow. |

## Security

- Credentials reach the helper through its environment, never its command
  line: `curl` reads them from a config on stdin and the bundled Python reads
  them from its environment. Other local users cannot see them in
  `/proc/<pid>/cmdline`.
- API response bodies and search queries stay out of process arguments too.
- `curl` ignores `~/.curlrc`, only speaks HTTPS, and never forwards the bearer
  token to another origin on redirect.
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
| `status` | JSON with running, playing, title, artist, album and album art URL (https only) |
| `play-pause` · `play` · `pause` · `next` · `previous` | Playback control |
| `volume <delta>` | Change the volume by `delta` points (-100 to 100), kept within 0–100% |
| `launch` | Start Spotify if it is not running |
| `search <query>` | Search tracks (`search -` reads the query from stdin) |
| `playlists` | Your own playlists (needs the login or an access token) |
| `artists` | Main artists (favourites or top artists) |
| `top-tracks <artist_id>` | An artist's best-known songs, found through track search |
| `play-uri <uri>` | Play a context or track |
| `play-tracks <uri>...` | Queue several tracks |
| `play-artist-top <id>` | Play an artist's best-known songs |
| `open-uri <uri>` | Open a URI in the client |
| `login` | Log in to Spotify in the browser and keep the login (needs `SPOTIFY_CLIENT_ID`) |
| `logout` | Forget the saved login |

## Development

Validate the installed plugin:

```bash
omarchy plugin validate ~/.config/omarchy/plugins/io.github.ingermanr.spotify
```

Run the tests:

```bash
for t in tests/*-*.sh; do "$t"; done
```

The tests run the helper against `curl` and `python3` shims and a fake HTTPS
handler, so they make no network requests.

| Test | Fails when |
| --- | --- |
| `tests/secrets-not-in-argv.sh` | A credential, API response body or search query reaches a process argument |
| `tests/credentials-stay-on-origin.sh` | `curl` loads `~/.curlrc`, uses anything but HTTPS, or a redirect sends the token to another origin |
| `tests/cache-per-account.sh` | Switching or clearing credentials still shows the previous account's top artists or tracks |
| `tests/status-album-art.sh` | `status` drops the album art URL, or passes one that is not https |
| `tests/volume-step.sh` | `volume` leaves 0–100%, or accepts a delta that is not a small integer |
| `tests/artist-songs.sh` | `top-tracks` calls the endpoint Spotify removed, or shows a namesake's songs |
| `tests/clear-messages.sh` | A message names environment variables instead of plugin settings, or an API failure shows as a raw HTTP or parse error |
| `tests/persistent-login.sh` | The login is not saved privately, a token leaks to argv or output, an expiring token is not refreshed (or is refreshed twice at once), or `logout` keeps the login |
| `tests/playlists-user.sh` | `playlists` calls the closed featured endpoint, or shows an empty list instead of explaining a missing or rejected token |

## Changelog

### Unreleased

- *Log in to Spotify* button: log in once and stay logged in, with the access
  token renewed automatically. Replaces pasting a one-hour access token.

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

This deletes the plugin folder. Cached data clears on logout.

## License

[MIT](LICENSE)
