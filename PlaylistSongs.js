.pragma library

// The songs of a playlist in the panel: when a playlist counts as loading, and
// what a finished load keeps.

// A playlist is loading while its fetch runs or waits for another to finish.
function isLoading(loadingId, queuedId, id) {
  return id !== "" && (loadingId === id || queuedId === id)
}

// The songs map after a load of playlist `id` answered `raw`, and the error to
// show ("" for none). A failed load is not kept, so opening the playlist again
// retries it. The current map is left untouched.
function applied(current, id, raw) {
  var parsed = null
  try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
  var tracks = (parsed && parsed.tracks) ? parsed.tracks : []
  var songs = Object.assign({}, current)
  if (parsed && !parsed.error) songs[id] = tracks
  else delete songs[id]
  var error = ""
  if (parsed && parsed.error && tracks.length === 0) error = String(parsed.error)
  else if (!parsed) error = "Could not load the songs of this playlist."
  return { songs: songs, error: error }
}
