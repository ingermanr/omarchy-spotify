.pragma library

// Text for the bar tooltip: one fact per line. The bar draws it as plain text
// with no width limit, so each field is flattened to one line and clipped.
var MAX_FIELD = 60

function clip(text) {
  var line = String(text || "").replace(/\s+/g, " ").trim()
  if (line.length <= MAX_FIELD) return line
  return line.slice(0, MAX_FIELD - 1) + "…"
}

// info: { loaded, running, state, title, artist, album }
function build(info) {
  if (!info.loaded) return "Spotify"
  if (!info.running) return "Spotify not running · Click to start it in the background"
  var lines = ["Spotify · " + info.state]
  var fields = [info.title, info.artist, info.album]
  for (var i = 0; i < fields.length; i++) {
    var line = clip(fields[i])
    if (line) lines.push(line)
  }
  return lines.join("\n")
}
