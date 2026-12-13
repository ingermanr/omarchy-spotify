.pragma library

// Text for the bar tooltip: one fact per line. The bar draws it as plain text
// with no width limit, so each field is flattened to one line and clipped.
var MAX_FIELD = 60

// The string as code points: a surrogate pair (an emoji, say) stays whole.
// Array.from would do this, but the QML engine splits by UTF-16 units.
function codePoints(text) {
  var out = []
  for (var i = 0; i < text.length; i++) {
    var high = text.charCodeAt(i)
    var low = i + 1 < text.length ? text.charCodeAt(i + 1) : 0
    if (high >= 0xD800 && high <= 0xDBFF && low >= 0xDC00 && low <= 0xDFFF) {
      out.push(text.substr(i, 2))
      i++
    } else {
      out.push(text.charAt(i))
    }
  }
  return out
}

// Counts code points, not UTF-16 units, so an emoji is never cut in half.
function clip(text) {
  var chars = codePoints(String(text || "").replace(/\s+/g, " ").trim())
  if (chars.length <= MAX_FIELD) return chars.join("")
  return chars.slice(0, MAX_FIELD - 1).join("") + "…"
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

// The optional text beside the bar icon: "Artist – Title" on one line. The bar
// elides it to a fixed width, so it is only flattened here, not clipped.
function barLabel(info) {
  var flat = function(text) { return String(text || "").replace(/\s+/g, " ").trim() }
  var title = flat(info.title)
  if (!info.running || !title) return ""
  var artist = flat(info.artist)
  return artist ? artist + " – " + title : title
}
