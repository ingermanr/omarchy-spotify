import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Tooltip.js" as Tooltip
import "TrackChange.js" as TrackChange
import "PlaybackModes.js" as PlaybackModes
import "PlaylistSongs.js" as PlaylistSongs
import "LoginStatus.js" as LoginStatus
import "Settings.js" as Settings

// Spotify bar widget + popup panel. Playback control goes through the official
// Spotify client via Mpris/D-Bus (no account needed). Track search and
// playlists use the Spotify Web API (Client ID/Secret or an access token; your
// playlists need a user token: an access token, or the saved login).
// All work goes through the `bin/spotify-plugin` helper shipped with this
// plugin; this file only polls status and triggers actions.
Panel {
  id: root
  moduleName: "io.github.ingermanr.spotify"
  ipcTarget: "io.github.ingermanr.spotify"

  // Resolved relative to this file, so the plugin works wherever it is installed.
  readonly property string cli: String(Qt.resolvedUrl("bin/spotify-plugin")).replace(/^file:\/\//, "")

  // ---------- Status ----------
  property var status: ({ running: false })
  property bool statusLoaded: false
  property bool refreshQueued: false

  readonly property bool running: status.running === true
  readonly property bool playing: running && status.playing === true
  readonly property bool shuffle: running && status.shuffle === true
  // MPRIS LoopStatus: "None", "Playlist" or "Track".
  readonly property string loop: running && (status.loop === "Playlist" || status.loop === "Track")
    ? status.loop : "None"
  readonly property string title: running ? (status.title || "") : ""
  readonly property string artist: running ? (status.artist || "") : ""
  readonly property string album: running ? (status.album || "") : ""
  // Album art from MPRIS, only from Spotify's image CDN (the helper filters it
  // too), so the shared shell never downloads from a host the player names.
  readonly property string art: running && /^https:\/\/i\.scdn\.co\//.test(status.art || "")
      && status.art !== stalledArt ? status.art : ""
  // Art whose download passed its deadline; dropping it aborts the transfer.
  property string stalledArt: ""

  // Progress: status gives the position when it was read; between polls the
  // panel advances it locally while playing, so the bar moves every second.
  readonly property int lengthMs: running ? Math.max(0, status.length_ms || 0) : 0
  property double statusStampMs: 0
  property double nowMs: 0
  readonly property int elapsedMs: {
    if (!running || lengthMs <= 0) return 0
    var pos = Math.max(0, status.position_ms || 0)
    if (playing) pos += Math.max(0, nowMs - statusStampMs)
    return Math.min(lengthMs, pos)
  }

  function formatTime(ms) {
    var total = Math.floor(ms / 1000)
    var h = Math.floor(total / 3600), m = Math.floor(total % 3600 / 60), sec = total % 60
    var ss = (sec < 10 ? "0" : "") + sec
    if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + ss
    return m + ":" + ss
  }

  // ---------- Settings ----------
  readonly property int refreshIntervalSec: Settings.clampRefresh(setting("refreshIntervalSec", 5), 5)

  readonly property string clientId: setting("spotifyClientId", "")
  readonly property string clientSecret: setting("spotifyClientSecret", "")
  readonly property string accessToken: setting("spotifyAccessToken", "")
  readonly property string favoriteArtists: setting("favoriteArtists", "")
  readonly property bool notifyOnTrackChange: setting("notifyOnTrackChange", false) === true
  property string lastTrackKey: ""

  // Process.environment is a QVariantHash (map), not a list of "KEY=VALUE".
  readonly property var envVars: ({
    "SPOTIFY_CLIENT_ID": root.clientId,
    "SPOTIFY_CLIENT_SECRET": root.clientSecret,
    "SPOTIFY_ACCESS_TOKEN": root.accessToken,
    "SPOTIFY_ARTISTS": root.favoriteArtists
  })

  // Changing any credential (or the favourites list) invalidates every Web API
  // result on screen and any lookup still running, so one account's data is
  // never shown under another's. Each lookup records the generation it started
  // in and its result is dropped if the generation moved on meanwhile.
  readonly property string credentialKey: [root.clientId, root.clientSecret,
    root.accessToken, root.favoriteArtists].join("\u0000")
  property int credentialGeneration: 0
  onCredentialKeyChanged: resetApiState()

  // ---------- UI state ----------
  property string busyAction: ""
  property string errorText: ""
  readonly property bool busy: busyAction !== ""

  // Search answers in three groups; each list holds at most 5 entries.
  property var searchResults: []
  property var searchArtists: []
  property var searchPlaylists: []
  readonly property bool hasSearchResults:
    searchResults.length + searchArtists.length + searchPlaylists.length > 0
  property var playlists: []
  property string playlistsError: ""
  // The helper says when logging in would fix the playlists.
  property bool playlistsCanLogin: false
  property bool loggingIn: false
  property var artists: []
  // The panel keeps a fixed height and lists only the leading entries.
  readonly property int maxArtists: 10
  readonly property int maxPlaylists: 5
  readonly property real panelHeight: Style.space(600)
  property var topTracks: ({})
  property string expandedArtist: ""
  property string topTracksLoading: ""
  property string queuedArtistId: ""
  // Songs of playlists, by playlist id, shown under the open one.
  property var playlistTracks: ({})
  property string expandedPlaylist: ""
  property string playlistTracksLoading: ""
  property string queuedPlaylistId: ""
  property string searchQuery: ""

  // Settings view: replaces the panel's content until Back or Esc.
  property bool settingsOpen: false
  property bool loggedIn: false
  // A login or logout moves this on, so a status check started before it
  // cannot report the old state; a check asked for while one runs is queued.
  property int loginStatusGeneration: 0
  property bool loginStatusQueued: false
  property bool hotkeyCopied: false
  // Problems met in the settings view, shown there (the main error line is
  // hidden). A failed save and a failed copy are kept apart.
  property string saveError: ""
  property string copyError: ""
  readonly property string settingsError: Settings.errorText(saveError, copyError)
  readonly property string hotkeyKeys: "SUPER + ALT + M"
  readonly property string hotkeyLine: Settings.hotkeyLine(hotkeyKeys, ipcTarget)

  // ---------- Colours / fonts ----------
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // ---------- Labels ----------
  readonly property string stateLabel: {
    if (!statusLoaded) return "Checking…"
    if (!running) return "Not running"
    if (playing) return "Playing"
    return "Paused"
  }

  readonly property string tooltip: Tooltip.build({
    loaded: statusLoaded, running: running, state: stateLabel,
    title: title, artist: artist, album: album
  })

  // ---------- Actions ----------
  function refresh() {
    if (statusProc.running) {
      refreshQueued = true
      return
    }
    statusProc.running = true
  }

  function applyStatus(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
    status = parsed && typeof parsed === "object" ? parsed : { running: false }
    var trackKey = TrackChange.key(status)
    if (TrackChange.shouldNotify(notifyOnTrackChange, statusLoaded, lastTrackKey, trackKey)
        && !notifyProc.running)
      notifyProc.running = true
    lastTrackKey = TrackChange.remember(lastTrackKey, trackKey)
    statusStampMs = Date.now()
    nowMs = statusStampMs
    statusLoaded = true
  }

  function run(action, args) {
    if (busy) return
    errorText = ""
    busyAction = action
    actionProc.command = [root.cli].concat(args)
    actionProc.running = true
  }

  function togglePlayback() {
    if (!running || busy) return
    run("play-pause", ["play-pause"])
  }

  function nextTrack() {
    if (!running || busy) return
    run("next", ["next"])
  }

  function prevTrack() {
    if (!running || busy) return
    run("previous", ["previous"])
  }

  function toggleShuffle() {
    if (!running || busy) return
    run("shuffle", ["shuffle"])
  }

  function cycleRepeat() {
    if (!running || busy) return
    run("repeat", ["repeat"])
  }

  // Mouse wheel over the bar icon nudges Spotify's volume, 5% per notch.
  // Notches that arrive while the helper is still running are summed and sent
  // together when it exits, so fast scrolling is not lost.
  property real wheelAccumulator: 0
  property int pendingVolumeSteps: 0

  function nudgeVolume(steps) {
    if (!running || steps === 0) return
    pendingVolumeSteps += steps
    flushVolume()
  }

  function flushVolume() {
    if (volumeProc.running || pendingVolumeSteps === 0) return
    var delta = Math.max(-100, Math.min(100, pendingVolumeSteps * 5))
    pendingVolumeSteps = 0
    volumeProc.command = [root.cli, "volume", String(delta)]
    volumeProc.running = true
  }

  // Start Spotify on a hidden workspace; showSpotify brings its window forward.
  function launchSpotify() {
    if (busy) return
    run("launch", ["launch"])
  }

  function showSpotify() {
    if (busy) return
    run("show", ["show"])
  }

  // The query goes to the helper on stdin (`search -`), never in its argv.
  function doSearch() {
    var query = searchQuery.trim()
    if (!query || busy || searchProc.running) return
    errorText = ""
    busyAction = "search"
    searchProc.query = query
    searchProc.generation = credentialGeneration
    searchProc.searchGeneration = searchGeneration
    searchProc.command = [root.cli, "search", "-"]
    searchProc.environment = root.envVars
    searchProc.running = true
  }

  // The helper prints {"error": ...} on stdout when it fails, so prefer that
  // over stderr, which only carries unexpected failures.
  function applySearchResults(exitCode, raw, stderrText) {
    var parsed = null
    try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
    searchResults = (parsed && parsed.tracks) ? parsed.tracks : []
    searchArtists = (parsed && parsed.artists) ? parsed.artists : []
    searchPlaylists = (parsed && parsed.playlists) ? parsed.playlists : []
    if (parsed && parsed.error) errorText = parsed.error
    else if (exitCode !== 0) {
      var lines = String(stderrText || "").trim().split("\n")
      var last = lines[lines.length - 1].trim()
      errorText = last !== "" ? last : "Search failed (exit " + exitCode + ")"
    }
  }

  // Clearing also drops the answer of a search still running.
  property int searchGeneration: 0
  function clearSearchResults() {
    searchGeneration++
    searchResults = []
    searchArtists = []
    searchPlaylists = []
  }

  // Back to the default view: empty query, no results, scrolled to the top.
  function resetSearch() {
    if (searchField.text !== "") searchField.clear()
    clearSearchResults()
    panelFlick.contentY = 0
  }

  function resetApiState() {
    credentialGeneration++
    errorText = ""
    clearSearchResults()
    playlists = []
    playlistsError = ""
    playlistsCanLogin = false
    artists = []
    topTracks = ({})
    expandedArtist = ""
    topTracksLoading = ""
    queuedArtistId = ""
    playlistTracks = ({})
    expandedPlaylist = ""
    playlistTracksLoading = ""
    queuedPlaylistId = ""
    if (opened) { refreshPlaylists(); refreshArtists() }
  }

  function applyPlaylists(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
    if (parsed && parsed.playlists) playlists = parsed.playlists
    else playlists = []
    playlistsError = (parsed && parsed.error && playlists.length === 0) ? String(parsed.error) : ""
    playlistsCanLogin = !!(parsed && parsed.login === true && playlists.length === 0)
    busyAction = ""
  }

  function applyArtists(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
    if (parsed && parsed.artists) artists = parsed.artists
    else artists = []
    if (parsed && parsed.error && artists.length === 0) errorText = parsed.error
    busyAction = ""
  }

  // Play a context/track: the helper tries the Web API first and falls back to
  // opening it in the client, so this works with or without a user token.
  function playUri(uri) {
    if (!uri || busy) return
    run("play-uri", ["play-uri", uri])
    root.close()
  }

  // Play an artist's most popular tracks (helper resolves them and falls back
  // to the artist context when it cannot).
  function playArtist(artist) {
    if (!artist || !artist.id || busy) return
    run("play-artist-top", ["play-artist-top", artist.id])
    root.close()
  }

  function playTracks(uris) {
    if (!uris || uris.length === 0 || busy) return
    run("play-tracks", ["play-tracks"].concat(uris))
    root.close()
  }

  function toggleArtist(artist) {
    if (!artist || !artist.id) return
    if (expandedArtist === artist.id) { expandedArtist = ""; return }
    expandedArtist = artist.id
    if (!topTracks[artist.id]) fetchTopTracks(artist.id)
  }

  function fetchTopTracks(id) {
    if (topTracksProc.running) { queuedArtistId = id; return }
    topTracksLoading = id
    topTracksProc.pendingId = id
    topTracksProc.generation = credentialGeneration
    topTracksProc.command = [root.cli, "top-tracks", id]
    topTracksProc.environment = root.envVars
    topTracksProc.running = true
  }

  function onTopTracksDone() {
    if (queuedArtistId !== "") {
      var q = queuedArtistId
      queuedArtistId = ""
      fetchTopTracks(q)
    }
  }

  function applyTopTracks(id, raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
    var tracks = (parsed && parsed.tracks) ? parsed.tracks : []
    var m = Object.assign({}, topTracks)
    m[id] = tracks
    topTracks = m
    if (parsed && parsed.error && tracks.length === 0) errorText = parsed.error
    if (topTracksLoading === id) topTracksLoading = ""
  }

  // Play a song of a playlist: the playlist starts at that song and goes on.
  function playInPlaylist(playlistUri, trackUri) {
    if (!playlistUri || !trackUri || busy) return
    run("play-uri", ["play-uri", playlistUri, trackUri])
    root.close()
  }

  function togglePlaylist(playlist) {
    if (!playlist || !playlist.id) return
    if (expandedPlaylist === playlist.id) { expandedPlaylist = ""; return }
    expandedPlaylist = playlist.id
    // A load already running or waiting for this playlist is not asked twice.
    if (!playlistTracks[playlist.id] && !isPlaylistLoading(playlist.id)) fetchPlaylistTracks(playlist.id)
  }

  // Loading covers a fetch that waits for another one to finish.
  function isPlaylistLoading(id) {
    return PlaylistSongs.isLoading(playlistTracksLoading, queuedPlaylistId, id)
  }

  function fetchPlaylistTracks(id) {
    if (playlistTracksProc.running) { queuedPlaylistId = id; return }
    playlistTracksLoading = id
    playlistTracksProc.pendingId = id
    playlistTracksProc.generation = credentialGeneration
    playlistTracksProc.command = [root.cli, "playlist-tracks", id]
    playlistTracksProc.environment = root.envVars
    playlistTracksProc.running = true
  }

  function onPlaylistTracksDone() {
    if (queuedPlaylistId !== "") {
      var q = queuedPlaylistId
      queuedPlaylistId = ""
      fetchPlaylistTracks(q)
    }
  }

  function applyPlaylistTracks(id, raw) {
    var result = PlaylistSongs.applied(playlistTracks, id, raw)
    playlistTracks = result.songs
    if (result.error !== "") errorText = result.error
    if (playlistTracksLoading === id) playlistTracksLoading = ""
  }

  function finishAction(exitCode) {
    if (exitCode !== 0) {
      var lines = String(actionErr.text || "").trim().split("\n")
      var last = lines.length > 0 ? lines[lines.length - 1].trim() : ""
      errorText = (last !== "" ? last : busyAction + " failed (exit " + exitCode + ")")
    }
    var action = busyAction
    busyAction = ""
    // Spotify reports a new shuffle or repeat mode only a moment later: show
    // it now and confirm with a status read once Spotify has caught up.
    if (exitCode === 0 && PlaybackModes.isModeAction(action)) {
      status = PlaybackModes.afterAction(status, action)
      modeConfirmTimer.restart()
      return
    }
    refresh()
  }

  Timer {
    id: modeConfirmTimer
    interval: 600
    onTriggered: root.refresh()
  }

  onOpenedChanged: {
    if (opened) { refresh(); refreshPlaylists(); refreshArtists() }
    else settingsOpen = false
  }
  Component.onCompleted: refresh()

  // ---------- Processes ----------
  Process {
    id: statusProc
    command: [root.cli, "status"]
    environment: root.envVars
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
    onExited: {
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // The helper reads the track itself, so no track text goes through argv here.
  Process {
    id: notifyProc
    command: [root.cli, "notify-track"]
  }

  Process {
    id: volumeProc
    onExited: Qt.callLater(root.flushVolume)
  }

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionErr; waitForEnd: true }
    // Defer one tick so the stderr collector has flushed its final text.
    onExited: function(exitCode, exitStatus) {
      Qt.callLater(function() { root.finishAction(exitCode) })
    }
  }

  Process {
    id: searchProc
    property string query: ""
    property int generation: 0
    property int searchGeneration: 0
    environment: root.envVars
    stdinEnabled: true
    stdout: StdioCollector { id: searchOut; waitForEnd: true }
    stderr: StdioCollector { id: searchErr; waitForEnd: true }
    onStarted: {
      write(query + "\n")
      query = ""
    }
    onExited: function(exitCode, exitStatus) {
      var generation = searchProc.generation
      var searchGeneration = searchProc.searchGeneration
      Qt.callLater(function() {
        if (generation === root.credentialGeneration && searchGeneration === root.searchGeneration)
          root.applySearchResults(exitCode, searchOut.text, searchErr.text)
        root.busyAction = ""
      })
    }
  }

  Process {
    id: playlistsProc
    property int generation: 0
    environment: root.envVars
    stdout: StdioCollector { id: playlistsOut; waitForEnd: true }
    stderr: StdioCollector { id: playlistsErr; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      var generation = playlistsProc.generation
      Qt.callLater(function() {
        if (generation !== root.credentialGeneration) {
          if (root.opened) root.refreshPlaylists()
          return
        }
        if (exitCode === 0) root.applyPlaylists(playlistsOut.text)
        root.busyAction = ""
      })
    }
  }

  // The browser login can take minutes; it keeps running if the panel closes.
  Process {
    id: loginProc
    environment: root.envVars
    stdout: StdioCollector { id: loginOut; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      Qt.callLater(function() {
        root.loggingIn = false
        var parsed = null
        try { parsed = JSON.parse(String(loginOut.text).trim()) } catch (e) { parsed = null }
        if (parsed && parsed.ok) {
          root.resetApiState()
          root.loginStatusGeneration++
          root.refreshLoginStatus()
        } else {
          root.playlistsError = (parsed && parsed.error) ? String(parsed.error) : "Spotify login failed."
        }
      })
    }
  }

  function openSettings() {
    artistsField.text = root.favoriteArtists
    saveError = ""
    copyError = ""
    settingsOpen = true
    panelFlick.contentY = 0
    refreshLoginStatus()
  }

  function closeSettings() {
    settingsOpen = false
    saveError = ""
    copyError = ""
    panelFlick.contentY = 0
  }

  // Write the given values into this widget's shell.json entry. Applied
  // locally first so the panel follows the click at once; the shell.json write
  // comes back through the bar as the same value (as the built-in clock does).
  function saveSettings(values) {
    var entry = Settings.withValues(root.moduleName, root.settings, values)
    root.settings = entry
    root.saveError = Settings.persist(root.bar ? root.bar.shell : null, root.moduleName, entry)
  }

  function saveArtists(text) {
    var artists = Settings.normalizeArtists(text)
    artistsField.text = artists
    if (artists !== root.favoriteArtists) saveSettings({ favoriteArtists: artists })
  }

  function refreshLoginStatus() {
    var r = LoginStatus.request({ running: loginStatusProc.running, queued: loginStatusQueued })
    loginStatusQueued = r.queued
    if (!r.start) return
    loginStatusProc.generation = loginStatusGeneration
    loginStatusProc.command = [root.cli, "login-status"]
    loginStatusProc.running = true
  }

  function logOut() {
    if (logoutProc.running) return
    loginStatusGeneration++
    logoutProc.command = [root.cli, "logout"]
    logoutProc.running = true
  }

  function copyHotkey() {
    if (copyProc.running) return
    copyError = ""
    copyProc.command = ["wl-copy", "--", root.hotkeyLine]
    copyProc.running = true
  }

  Process {
    id: loginStatusProc
    property int generation: 0
    stdout: StdioCollector { id: loginStatusOut; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      var generation = loginStatusProc.generation
      Qt.callLater(function() {
        var loggedIn = LoginStatus.answer(generation, root.loginStatusGeneration, loginStatusOut.text)
        if (loggedIn !== null) root.loggedIn = loggedIn
        var next = LoginStatus.finished({ running: false, queued: root.loginStatusQueued })
        root.loginStatusQueued = next.queued
        if (next.rerun) root.refreshLoginStatus()
      })
    }
  }

  Process {
    id: logoutProc
    onExited: function(exitCode, exitStatus) {
      Qt.callLater(function() {
        root.loginStatusGeneration++
        root.loggedIn = false
        root.resetApiState()
        root.refreshLoginStatus()
      })
    }
  }

  Process {
    id: copyProc
    onExited: function(exitCode, exitStatus) {
      if (exitCode === 0) { root.hotkeyCopied = true; hotkeyCopiedTimer.restart() }
      else root.copyError = "Could not copy the line: wl-copy failed."
    }
  }

  Timer {
    id: hotkeyCopiedTimer
    interval: 2000
    onTriggered: root.hotkeyCopied = false
  }

  function logIn() {
    if (loginProc.running) return
    loggingIn = true
    loginProc.command = [root.cli, "login"]
    loginProc.environment = root.envVars
    loginProc.running = true
  }

  function refreshPlaylists() {
    if (playlistsProc.running) return
    playlistsProc.generation = credentialGeneration
    playlistsProc.command = [root.cli, "playlists"]
    playlistsProc.environment = root.envVars
    playlistsProc.running = true
  }

  Process {
    id: artistsProc
    property int generation: 0
    environment: root.envVars
    stdout: StdioCollector { id: artistsOut; waitForEnd: true }
    stderr: StdioCollector { id: artistsErr; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      var generation = artistsProc.generation
      Qt.callLater(function() {
        if (generation !== root.credentialGeneration) {
          if (root.opened) root.refreshArtists()
          return
        }
        if (exitCode === 0) root.applyArtists(artistsOut.text)
        root.busyAction = ""
      })
    }
  }

  function refreshArtists() {
    if (artistsProc.running) return
    artistsProc.generation = credentialGeneration
    artistsProc.command = [root.cli, "artists"]
    artistsProc.environment = root.envVars
    artistsProc.running = true
  }

  Process {
    id: topTracksProc
    property string pendingId: ""
    property int generation: 0
    environment: root.envVars
    stdout: StdioCollector { id: topTracksOut; waitForEnd: true }
    stderr: StdioCollector { id: topTracksErr; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      var id = topTracksProc.pendingId
      var generation = topTracksProc.generation
      Qt.callLater(function() {
        if (generation === root.credentialGeneration) root.applyTopTracks(id, topTracksOut.text)
        root.onTopTracksDone()
      })
    }
  }

  Process {
    id: playlistTracksProc
    property string pendingId: ""
    property int generation: 0
    environment: root.envVars
    stdout: StdioCollector { id: playlistTracksOut; waitForEnd: true }
    stderr: StdioCollector { id: playlistTracksErr; waitForEnd: true }
    onExited: function(exitCode, exitStatus) {
      var id = playlistTracksProc.pendingId
      var generation = playlistTracksProc.generation
      Qt.callLater(function() {
        if (generation === root.credentialGeneration) root.applyPlaylistTracks(id, playlistTracksOut.text)
        else if (root.playlistTracksLoading === id) root.playlistTracksLoading = ""
        root.onPlaylistTracksDone()
      })
    }
  }

  // Advance the progress bar between polls while it is on screen. Each tick
  // is scheduled for just after the next whole second of the track, so the
  // shown time changes when the real one does instead of up to a second late
  // (a running Timer restarts when its interval changes).
  Timer {
    interval: 1000 - root.elapsedMs % 1000 + 20
    running: root.opened && root.playing && root.lengthMs > 0
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  // Poll faster while the panel is open; never overlaps (refresh() queues).
  Timer {
    interval: root.opened ? 3000 : root.refreshIntervalSec * 1000
    running: true
    repeat: true
    onTriggered: if (!root.busy) root.refresh()
  }

  // ---------- Bar button ----------
  // Panel does not inherit BarWidget's layout helpers, so mirror them here.
  // The widget is icon-only, so on a left/right bar it only needs to fill the
  // bar's width; the icon slot keeps its height.
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property int barSize: bar ? bar.barSize : Style.bar.sizeHorizontal
  // Optional "Artist – Title" beside the icon, on horizontal bars only, the way
  // the active-window widget shows its title.
  readonly property bool showTrackOnBar: setting("showTrackOnBar", false) === true
  readonly property string barText: Tooltip.barLabel({ running: running, title: title, artist: artist })
  readonly property bool barLabelShown: showTrackOnBar && !vertical && barText !== ""
  readonly property real barLabelGap: Style.space(8)
  implicitWidth: root.vertical ? Math.max(root.barSize, button.implicitWidth)
    : button.implicitWidth + (root.barLabelShown ? barLabel.width + root.barLabelGap : 0)
  implicitHeight: button.implicitHeight

  // Left click opens the panel (starting Spotify hidden when it is closed);
  // right click plays or pauses. The icon and the bar label share it.
  function barPressed(b) {
    if (b === Qt.RightButton) togglePlayback()
    else {
      if (statusLoaded && !running) launchSpotify()
      toggle()
    }
  }

  BarIconButton {
    id: button
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: root.barLabelShown ? implicitWidth : parent.width
    bar: root.bar
    text: String.fromCodePoint(0xF04C7)   // md-spotify
    opacity: !root.running ? 0.25 : (root.playing ? 1 : 0.6)
    tooltipText: root.tooltip
    onPressed: function(b) { root.barPressed(b) }
    onWheelMoved: function(delta) {
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      root.nudgeVolume(wheel.steps)
    }
  }

  Text {
    id: barLabel
    visible: root.barLabelShown
    anchors.left: button.right
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(Style.space(220), implicitWidth)
    textFormat: Text.PlainText
    text: root.barText
    elide: Text.ElideRight
    color: root.bar ? root.bar.barForeground : Commons.Color.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    opacity: root.playing ? 0.85 : 0.6

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { root.barPressed(mouse.button) }
    }
  }

  // ---------- Popup panel ----------
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(root.panelHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // Esc leaves the settings first, then closes the panel.
      onCloseRequested: root.settingsOpen ? root.closeSettings() : root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      // Fixed height; the content scrolls when it is taller than the panel.
      Flickable {
        id: panelFlick
        readonly property real reach: panel.padding - Style.space(4)
        anchors.fill: parent
        anchors.rightMargin: -reach
        contentWidth: width
        contentHeight: root.settingsOpen ? settingsColumn.implicitHeight : column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          // The scroll bar sits in the padding, so the content keeps its width.
          width: panelFlick.width - panelFlick.reach
          spacing: Style.space(14)
          visible: !root.settingsOpen

          // ---------- Hero ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroArt.height, heroLabels.implicitHeight)

            // Album art when available; the Spotify glyph otherwise or while loading.
            Item {
              id: heroArt
              width: heroIcon.implicitHeight
              height: heroIcon.implicitHeight
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter

              Text {
                id: heroIcon
                anchors.centerIn: parent
                visible: heroCover.status !== Image.Ready
                text: String.fromCodePoint(0xF04C7)   // md-spotify
                color: root.playing ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }

              Image {
                id: heroCover
                anchors.fill: parent
                source: root.art
                visible: status === Image.Ready
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: width * 2
                sourceSize.height: height * 2
                opacity: root.playing ? 1 : 0.6
              }

              Timer {
                interval: 10000
                running: heroCover.status === Image.Loading
                onTriggered: root.stalledArt = root.art
              }
            }

            ActionButton {
              id: settingsButton
              anchors.right: parent.right
              anchors.top: parent.top
              text: String.fromCodePoint(0xF0493)   // md-cog
              fontSize: Style.font.bodySmall
              padding: Style.space(2)
              onClicked: root.openSettings()
            }

            Column {
              id: heroLabels
              anchors.left: heroArt.right
              anchors.leftMargin: Style.space(14)
              anchors.right: settingsButton.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: root.title !== "" ? root.title : "Spotify"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
                width: parent.width
              }

              Text {
                textFormat: Text.PlainText
                text: root.artist !== "" ? root.artist
                  : (root.album !== "" ? root.album : root.stateLabel.toUpperCase())
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
                width: parent.width
              }
            }
          }

          // ---------- Progress ----------
          Column {
            visible: root.lengthMs > 0
            width: parent.width
            spacing: Style.space(4)

            Rectangle {
              width: parent.width
              height: Style.space(3)
              radius: height / 2
              color: Qt.alpha(root.foreground, 0.2)

              Rectangle {
                width: parent.width * Math.min(1, root.elapsedMs / root.lengthMs)
                height: parent.height
                radius: parent.radius
                color: root.foreground
              }
            }

            Item {
              width: parent.width
              implicitHeight: progressElapsed.implicitHeight

              Text {
                id: progressElapsed
                anchors.left: parent.left
                textFormat: Text.PlainText
                text: root.formatTime(root.elapsedMs)
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: root.formatTime(root.lengthMs)
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          // ---------- Not running ----------
          Column {
            visible: root.statusLoaded && !root.running
            width: parent.width
            spacing: Style.space(10)

            Text {
              width: parent.width
              text: "Spotify is not running."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            ActionButton {
              width: parent.width
              text: "Launch Spotify"
              iconText: String.fromCodePoint(0xF02CB)  // nf-md-headphones
              enabled: !root.busy
              onClicked: root.showSpotify()
            }

            PanelSeparator { foreground: root.foreground }
          }

          // ---------- Busy / error line ----------
          Text {
            visible: root.busy || root.errorText !== ""
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            text: root.busy ? "Working…" : root.errorText
            color: root.busy ? root.dim : root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          // ---------- Controls (running only) ----------
          Column {
            visible: root.running
            width: parent.width
            spacing: Style.space(14)

            PanelSeparator { foreground: root.foreground }

            Row {
              id: controlsRow
              width: parent.width
              spacing: Style.space(10)

              readonly property real cellWidth: (width - spacing * 2) / 3

              ActionButton {
                width: controlsRow.cellWidth
                iconText: String.fromCodePoint(0xF04AE)  // nf-md-skip-previous
                text: "Previous"
                enabled: !root.busy
                onClicked: root.prevTrack()
              }

              ActionButton {
                width: controlsRow.cellWidth
                iconText: root.playing ? String.fromCodePoint(0xF03E4) : String.fromCodePoint(0xF040A)
                text: root.playing ? "Pause" : "Play"
                active: root.playing
                enabled: !root.busy
                onClicked: root.togglePlayback()
              }

              ActionButton {
                width: controlsRow.cellWidth
                iconText: String.fromCodePoint(0xF04AD)  // nf-md-skip-next
                text: "Next"
                enabled: !root.busy
                onClicked: root.nextTrack()
              }
            }

            Row {
              id: modesRow
              width: parent.width
              spacing: Style.space(10)

              readonly property real cellWidth: (width - spacing) / 2

              ActionButton {
                width: modesRow.cellWidth
                iconText: root.shuffle ? String.fromCodePoint(0xF049D)   // nf-md-shuffle
                                       : String.fromCodePoint(0xF049E)   // nf-md-shuffle-disabled
                text: root.shuffle ? "Shuffle on" : "Shuffle off"
                active: root.shuffle
                enabled: !root.busy
                onClicked: root.toggleShuffle()
              }

              ActionButton {
                width: modesRow.cellWidth
                iconText: root.loop === "Track" ? String.fromCodePoint(0xF0458)      // nf-md-repeat-once
                        : root.loop === "Playlist" ? String.fromCodePoint(0xF0456)   // nf-md-repeat
                        : String.fromCodePoint(0xF0457)                              // nf-md-repeat-off
                text: root.loop === "Track" ? "Repeat track"
                    : root.loop === "Playlist" ? "Repeat all" : "Repeat off"
                active: root.loop !== "None"
                enabled: !root.busy
                onClicked: root.cycleRepeat()
              }
            }

            ActionButton {
              width: parent.width
              text: "Open Spotify"
              iconText: String.fromCodePoint(0xF02CB)  // nf-md-headphones
              enabled: !root.busy
              onClicked: root.showSpotify()
            }

            PanelSeparator { foreground: root.foreground }
          }

          // ---------- Search ----------
          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: "SEARCH"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Row {
              id: searchRow
              width: parent.width
              spacing: Style.space(6)

              TextField {
                id: searchField
                width: parent.width - searchButton.implicitWidth - Style.space(6)
                  - (clearSearchButton.visible ? clearSearchButton.implicitWidth + Style.space(6) : 0)
                placeholderText: "Search songs, artists and playlists…"
                foreground: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                onAccepted: root.doSearch()
                // An emptied query brings the panel back to its default view.
                onTextChanged: {
                  root.searchQuery = text
                  if (text === "" && root.hasSearchResults) root.resetSearch()
                }
                // First Escape clears the query and results; once empty, it
                // falls through to the panel and closes it as usual.
                Keys.onEscapePressed: function(event) {
                  if (text === "" && !root.hasSearchResults) {
                    event.accepted = false
                    return
                  }
                  root.resetSearch()
                  event.accepted = true
                }
              }

              Button {
                id: clearSearchButton
                visible: searchField.text !== "" || root.hasSearchResults
                text: "✕"
                fontSize: Style.font.bodySmall
                fontFamily: root.fontFamily
                foreground: root.foreground
                bordered: true
                onClicked: root.resetSearch()
              }

              Button {
                id: searchButton
                text: "Search"
                enabled: !root.busy && searchField.text.trim() !== ""
                fontSize: Style.font.bodySmall
                fontFamily: root.fontFamily
                foreground: root.foreground
                bordered: true
                onClicked: root.doSearch()
              }
            }

            Column {
              id: searchResultsCol
              width: parent.width
              spacing: Style.space(4)
              visible: root.hasSearchResults

              SearchGroupLabel { text: "SONGS"; visible: root.searchResults.length > 0 }

              Repeater {
                model: root.searchResults
                delegate: Row {
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                    width: parent.width - srArtist.width - srPlay.implicitWidth - parent.spacing * 2
                  }

                  Text {
                    id: srArtist
                    textFormat: Text.PlainText
                    text: modelData.artist
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                    width: parent.width * 0.28
                  }

                  ActionButton {
                    id: srPlay
                    text: "Play"
                    fontSize: Style.font.caption
                    padding: Style.space(2)
                    onClicked: root.playUri(modelData.uri)
                  }
                }
              }

              SearchGroupLabel { text: "ARTISTS"; visible: root.searchArtists.length > 0 }

              Repeater {
                model: root.searchArtists
                delegate: Row {
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                    width: parent.width - saPlay.implicitWidth - parent.spacing
                  }

                  ActionButton {
                    id: saPlay
                    text: "Play"
                    fontSize: Style.font.caption
                    padding: Style.space(2)
                    onClicked: root.playUri(modelData.uri)
                  }
                }
              }

              SearchGroupLabel { text: "PLAYLISTS"; visible: root.searchPlaylists.length > 0 }

              Repeater {
                model: root.searchPlaylists
                delegate: Row {
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                    width: parent.width - spOwner.width - spPlay.implicitWidth - parent.spacing * 2
                  }

                  Text {
                    id: spOwner
                    textFormat: Text.PlainText
                    text: modelData.owner
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                    width: parent.width * 0.28
                  }

                  ActionButton {
                    id: spPlay
                    text: "Play"
                    fontSize: Style.font.caption
                    padding: Style.space(2)
                    onClicked: root.playUri(modelData.uri)
                  }
                }
              }
            }
          }

          // ---------- Main artists ----------
          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: "MAIN ARTISTS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              id: artistsCol
              width: parent.width
              spacing: Style.space(4)
              visible: root.artists.length > 0

              Repeater {
                model: root.artists.slice(0, root.maxArtists)
                delegate: Column {
                  id: artistDelegate
                  required property var modelData
                  readonly property string artistId: modelData.id
                  readonly property var expandedTracks: root.topTracks[artistDelegate.artistId] || []
                  readonly property bool expanded: root.expandedArtist === artistDelegate.artistId

                  width: parent.width
                  spacing: Style.space(4)

                  Row {
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                      width: parent.width - arGenre.width - arSongs.implicitWidth - arPlay.implicitWidth - parent.spacing * 3

                      MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleArtist(modelData)
                      }
                    }

                    Text {
                      id: arGenre
                      textFormat: Text.PlainText
                      text: modelData.genre || ""
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      width: parent.width * 0.18
                    }

                    ActionButton {
                      id: arSongs
                      text: artistDelegate.expanded ? "Hide" : "Songs"
                      fontSize: Style.font.caption
                      padding: Style.space(2)
                      onClicked: root.toggleArtist(modelData)
                    }

                    ActionButton {
                      id: arPlay
                      text: "Play"
                      fontSize: Style.font.caption
                      padding: Style.space(2)
                      enabled: !root.busy
                      onClicked: root.playArtist(modelData)
                    }
                  }

                  // Expanded: the artist's most popular tracks
                  Column {
                    visible: artistDelegate.expanded
                    width: parent.width
                    spacing: Style.space(2)

                    Text {
                      visible: root.topTracksLoading === artistDelegate.artistId
                      text: "Loading songs…"
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                      width: parent.width
                    }

                    Text {
                      visible: root.topTracksLoading !== artistDelegate.artistId
                        && artistDelegate.expandedTracks.length === 0
                      text: "No songs found for this artist."
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                      width: parent.width
                    }

                    Repeater {
                      model: artistDelegate.expandedTracks
                      delegate: Row {
                        required property var modelData
                        width: parent.width
                        spacing: Style.space(6)

                        Text {
                          textFormat: Text.PlainText
                          text: "▸ " + modelData.name
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideRight
                          width: parent.width - ttPlay.implicitWidth - parent.spacing
                        }

                        ActionButton {
                          id: ttPlay
                          text: "Play"
                          fontSize: Style.font.caption
                          padding: Style.space(2)
                          enabled: !root.busy
                          onClicked: root.playUri(modelData.uri)
                        }
                      }
                    }
                  }
                }
              }
            }

            Text {
              visible: root.artists.length === 0
              text: root.favoriteArtists !== ""
                ? "None of your Main artists were found on Spotify."
                : "Tip: set Main artists in the plugin settings (e.g. Radiohead, Portishead), or log in to Spotify (under Playlists) to load your top artists."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }
          }

          // ---------- Playlists ----------
          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: "PLAYLISTS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              id: playlistsCol
              width: parent.width
              spacing: Style.space(4)
              visible: root.playlists.length > 0

              Repeater {
                model: root.playlists.slice(0, root.maxPlaylists)
                delegate: Column {
                  id: playlistDelegate
                  required property var modelData
                  readonly property string playlistId: modelData.id
                  readonly property var expandedTracks: root.playlistTracks[playlistDelegate.playlistId] || []
                  readonly property bool expanded: root.expandedPlaylist === playlistDelegate.playlistId
                  readonly property bool loading: root.isPlaylistLoading(playlistDelegate.playlistId)

                  width: parent.width
                  spacing: Style.space(4)

                  Row {
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                      width: parent.width - plOwner.width - plSongs.implicitWidth - plPlay.implicitWidth - parent.spacing * 3

                      MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePlaylist(modelData)
                      }
                    }

                    Text {
                      id: plOwner
                      textFormat: Text.PlainText
                      text: modelData.owner
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      width: parent.width * 0.22
                    }

                    ActionButton {
                      id: plSongs
                      text: playlistDelegate.expanded ? "Hide" : "Songs"
                      fontSize: Style.font.caption
                      padding: Style.space(2)
                      onClicked: root.togglePlaylist(modelData)
                    }

                    ActionButton {
                      id: plPlay
                      text: "Play"
                      fontSize: Style.font.caption
                      padding: Style.space(2)
                      onClicked: root.playUri(modelData.uri)
                    }
                  }

                  // Expanded: the playlist's first songs
                  Column {
                    visible: playlistDelegate.expanded
                    width: parent.width
                    spacing: Style.space(2)

                    Text {
                      visible: playlistDelegate.loading
                      text: "Loading songs…"
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                      width: parent.width
                    }

                    Text {
                      visible: !playlistDelegate.loading && playlistDelegate.expandedTracks.length === 0
                      text: root.playlistTracks[playlistDelegate.playlistId]
                        ? "This playlist has no songs." : "Could not load the songs of this playlist."
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                      width: parent.width
                    }

                    Repeater {
                      model: playlistDelegate.expandedTracks
                      delegate: Row {
                        required property var modelData
                        width: parent.width
                        spacing: Style.space(6)

                        Text {
                          textFormat: Text.PlainText
                          text: "▸ " + modelData.name + (modelData.artist ? " · " + modelData.artist : "")
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideRight
                          width: parent.width - ptPlay.implicitWidth - parent.spacing
                        }

                        ActionButton {
                          id: ptPlay
                          text: "Play"
                          fontSize: Style.font.caption
                          padding: Style.space(2)
                          enabled: !root.busy
                          onClicked: root.playInPlaylist(playlistDelegate.modelData.uri, modelData.uri)
                        }
                      }
                    }
                  }
                }
              }
            }

            Text {
              visible: root.playlists.length === 0 && root.statusLoaded
              textFormat: Text.PlainText
              text: root.loggingIn ? "Finish logging in to Spotify in your browser…"
                  : root.playlistsError !== "" ? root.playlistsError : "You have no playlists yet."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }

            ActionButton {
              visible: root.playlistsCanLogin && !root.loggingIn && root.playlists.length === 0
              text: "Log in to Spotify"
              fontSize: Style.font.caption
              onClicked: root.logIn()
            }
          }
        }

        // ---------- Settings ----------
        Column {
          id: settingsColumn
          width: column.width
          spacing: Style.space(14)
          visible: root.settingsOpen

          Row {
            spacing: Style.space(8)

            ActionButton {
              text: "‹ Back"
              fontSize: Style.font.caption
              padding: Style.space(2)
              onClicked: root.closeSettings()
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "Settings"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }
          }

          Text {
            visible: root.settingsError !== ""
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.settingsError
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          // Optional features
          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: "FEATURES"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Toggle {
              width: parent.width
              label: "Notify when the song changes"
              description: "A desktop notification with the new song."
              checked: root.notifyOnTrackChange
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              titleSize: Style.font.bodySmall
              onClicked: root.saveSettings({ notifyOnTrackChange: !root.notifyOnTrackChange })
            }

            Toggle {
              width: parent.width
              label: "Show the song on the bar"
              description: "\"Artist – Title\" beside the Spotify icon."
              checked: root.showTrackOnBar
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              titleSize: Style.font.bodySmall
              onClicked: root.saveSettings({ showTrackOnBar: !root.showTrackOnBar })
            }

            NumberField {
              label: "Status refresh (seconds)"
              from: Settings.REFRESH_MIN
              to: Settings.REFRESH_MAX
              value: root.refreshIntervalSec
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onModified: function(v) {
                var n = Settings.clampRefresh(v, root.refreshIntervalSec)
                if (n !== root.refreshIntervalSec) root.saveSettings({ refreshIntervalSec: n })
              }
            }
          }

          // Main artists
          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "MAIN ARTISTS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              textFormat: Text.PlainText
              text: "Separate them with commas. Leave it empty to see your top artists (needs the login)."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              TextField {
                id: artistsField
                width: parent.width - artistsSave.implicitWidth - parent.spacing
                placeholderText: "Radiohead, Portishead"
                foreground: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                onAccepted: root.saveArtists(text)
              }

              ActionButton {
                id: artistsSave
                text: "Save"
                fontSize: Style.font.caption
                enabled: Settings.normalizeArtists(artistsField.text) !== root.favoriteArtists
                onClicked: root.saveArtists(artistsField.text)
              }
            }
          }

          // Spotify account
          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "SPOTIFY ACCOUNT"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              textFormat: Text.PlainText
              text: root.clientId === "" ? "Set Spotify Client ID in Omarchy's plugin settings to log in."
                : root.loggingIn ? "Finish logging in to Spotify in your browser…"
                : root.loggedIn ? "Logged in. Your playlists and top artists come from your account."
                : "Not logged in."
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              visible: root.accessToken !== ""
              textFormat: Text.PlainText
              text: "An access token is set in the plugin settings; it is used instead of the login."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }

            ActionButton {
              visible: root.clientId !== "" && !root.loggedIn && !root.loggingIn
              text: "Log in to Spotify"
              fontSize: Style.font.caption
              onClicked: root.logIn()
            }

            ActionButton {
              visible: root.loggedIn
              text: "Log out"
              fontSize: Style.font.caption
              onClicked: root.logOut()
            }

            Text {
              textFormat: Text.PlainText
              text: "Client ID, Client Secret and Access Token stay in Omarchy's plugin settings, so they are never shown here."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
            }
          }

          // Keyboard shortcuts
          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "KEYBOARD SHORTCUTS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: Settings.shortcuts
              delegate: Row {
                required property var modelData
                width: parent.width
                spacing: Style.space(8)

                Text {
                  id: shortcutKeys
                  textFormat: Text.PlainText
                  text: modelData.keys
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  width: parent.width * 0.3
                  wrapMode: Text.WordWrap
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.action
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  width: parent.width - shortcutKeys.width - parent.spacing
                  wrapMode: Text.WordWrap
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: "To open the panel with a hotkey, add this line to ~/.config/hypr/bindings.lua (change the keys if you like):"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              width: parent.width
              topPadding: Style.space(4)
            }

            TextEdit {
              textFormat: TextEdit.PlainText
              text: root.hotkeyLine
              readOnly: true
              selectByMouse: true
              color: root.foreground
              selectionColor: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: TextEdit.WrapAnywhere
              width: parent.width
            }

            ActionButton {
              text: root.hotkeyCopied ? "Copied" : "Copy line"
              fontSize: Style.font.caption
              onClicked: root.copyHotkey()
            }
          }
        }
      }
    }
  }

  // ---------- Reusable components ----------
  // Small dim caption above each group of search results.
  component SearchGroupLabel: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.bold: true
    topPadding: Style.space(4)
  }

  component ActionButton: Button {
    iconSize: Style.font.title
    fontSize: Style.font.bodySmall
    foreground: root.foreground
    fontFamily: root.fontFamily
    verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
    bordered: true
    opacity: enabled ? 1 : 0.4
  }
}
