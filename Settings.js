.pragma library

// The panel's settings view: its edits to the widget's shell.json entry, and
// the keyboard shortcuts it lists.

var REFRESH_MIN = 2
var REFRESH_MAX = 300

// Status refresh interval in whole seconds, kept within the manifest's range.
function clampRefresh(value, fallback) {
  var n = parseInt(String(value), 10)
  if (!isFinite(n)) n = fallback
  return Math.max(REFRESH_MIN, Math.min(REFRESH_MAX, n))
}

// A new entry for the widget: every current setting kept, the given values
// applied on top. The current settings object is left untouched.
function withValues(moduleName, settings, values) {
  var entry = { id: moduleName }
  for (var key in settings || {}) if (key !== "id") entry[key] = settings[key]
  for (var name in values) entry[name] = values[name]
  return entry
}

// Main artists as one comma-separated line: blanks and empty names dropped.
function normalizeArtists(text) {
  return String(text || "").replace(/[\r\n]+/g, " ").split(",")
    .map(function(name) { return name.trim().replace(/\s+/g, " ") })
    .filter(function(name) { return name !== "" })
    .join(", ")
}

// The line to add to ~/.config/hypr/bindings.lua for a hotkey that opens and
// closes the panel through the shell's IPC.
function hotkeyLine(keys, ipcTarget) {
  return 'o.bind("' + keys + '", "Spotify panel", { ipc = "' + ipcTarget + '.toggle" })'
}

// What the panel and its bar icon already answer to.
var shortcuts = [
  { keys: "Left click", action: "Open or close the panel (starts Spotify if needed)", where: "bar" },
  { keys: "Right click", action: "Play or pause", where: "bar" },
  { keys: "Mouse wheel", action: "Change Spotify's volume", where: "bar" },
  { keys: "Enter", action: "Search", where: "panel" },
  { keys: "Esc", action: "Clear the search, leave the settings, then close", where: "panel" },
  { keys: "Tab / Shift+Tab", action: "Move to the next or previous bar panel", where: "panel" },
  { keys: "Media keys", action: "Play, pause, next and previous (Omarchy)", where: "system" }
]

// Store the entry through the shell. Returns "" when it was handed over, or a
// message saying why the change was not stored.
function persist(shell, moduleName, entry) {
  if (!shell || typeof shell.updateEntryInline !== "function")
    return "Not saved: this shell cannot store plugin settings. The change lasts until the shell restarts."
  try {
    shell.updateEntryInline(moduleName, entry)
  } catch (e) {
    return "Could not save the setting: " + (e && e.message ? e.message : String(e))
  }
  return ""
}

// The settings view's error line: a failed save and a failed copy are kept
// apart, so clearing one does not hide the other.
function errorText(saveError, copyError) {
  return [saveError, copyError].filter(function(m) { return m !== "" }).join("\n")
}
