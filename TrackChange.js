.pragma library

// When a new track deserves a notification. The key ties a track to its
// title, artist and album; an empty key means nothing is playing.
function key(status) {
  if (!status || !status.running || !status.title) return ""
  return [status.title, status.artist || "", status.album || ""].join("\n")
}

// enabled: the setting; loaded: a status arrived before this one, so the
// first status after the shell or panel loads stays quiet.
function shouldNotify(enabled, loaded, previousKey, currentKey) {
  return enabled === true && loaded === true && currentKey !== "" && currentKey !== previousKey
}

// The track to compare the next status with. An empty read (a failed poll, or
// Spotify briefly reporting no track) keeps the last one, so the same song is
// not announced again once the read recovers.
function remember(previousKey, currentKey) {
  return currentKey !== "" ? currentKey : previousKey
}
