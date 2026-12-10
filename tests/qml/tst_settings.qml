import QtQuick
import QtTest
import "../../Settings.js" as Settings

// The settings view edits the panel's shell.json entry and shows how to bind
// a hotkey that opens the panel.
TestCase {
  name: "Settings"

  function test_refresh_interval_is_clamped() {
    compare(Settings.clampRefresh(1, 5), 2)
    compare(Settings.clampRefresh(301, 5), 300)
    compare(Settings.clampRefresh("12", 5), 12)
    compare(Settings.clampRefresh("abc", 5), 5)
    compare(Settings.clampRefresh(undefined, 5), 5)
  }

  function test_new_values_keep_the_other_settings() {
    var settings = { id: "old", spotifyClientId: "cid", notifyOnTrackChange: false }
    var entry = Settings.withValues("io.github.ingermanr.spotify", settings, { notifyOnTrackChange: true })
    compare(entry.id, "io.github.ingermanr.spotify")
    compare(entry.spotifyClientId, "cid")
    compare(entry.notifyOnTrackChange, true)
    // The current settings are not changed in place.
    compare(settings.notifyOnTrackChange, false)
  }

  function test_no_settings_yet() {
    var entry = Settings.withValues("m", null, { showTrackOnBar: true })
    compare(entry.id, "m")
    compare(entry.showTrackOnBar, true)
  }

  function test_artists_are_tidied() {
    compare(Settings.normalizeArtists("  Radiohead,,Portishead ,  "), "Radiohead, Portishead")
    compare(Settings.normalizeArtists(""), "")
    compare(Settings.normalizeArtists(" , "), "")
  }

  function test_artists_stay_on_one_line() {
    compare(Settings.normalizeArtists("Radiohead\nPortishead"), "Radiohead Portishead")
  }

  function test_hotkey_line_opens_the_panel() {
    compare(Settings.hotkeyLine("SUPER + ALT + M", "io.github.ingermanr.spotify"),
      'o.bind("SUPER + ALT + M", "Spotify panel", { ipc = "io.github.ingermanr.spotify.toggle" })')
  }

  function test_shortcuts_name_keys_and_actions() {
    verify(Settings.shortcuts.length > 0)
    for (var i = 0; i < Settings.shortcuts.length; i++) {
      verify(Settings.shortcuts[i].keys !== "")
      verify(Settings.shortcuts[i].action !== "")
    }
  }
}
