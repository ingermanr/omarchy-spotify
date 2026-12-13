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

  function test_saved_through_the_shell() {
    var saved = []
    var shell = { updateEntryInline: function(name, entry) { saved.push([name, entry]) } }
    var entry = { id: "m", showTrackOnBar: true }
    compare(Settings.persist(shell, "m", entry), "")
    compare(saved.length, 1)
    compare(saved[0][0], "m")
    compare(saved[0][1].showTrackOnBar, true)
  }

  function test_a_shell_that_cannot_save_is_reported() {
    var notSaved = "Not saved: this shell cannot store plugin settings. The change lasts until the shell restarts."
    compare(Settings.persist(null, "m", { id: "m" }), notSaved)
    compare(Settings.persist({}, "m", { id: "m" }), notSaved)
  }

  function test_a_failed_save_is_reported() {
    var shell = { updateEntryInline: function() { throw new Error("disk full") } }
    compare(Settings.persist(shell, "m", { id: "m" }), "Could not save the setting: disk full")
  }

  function test_save_and_copy_errors_are_shown_together() {
    compare(Settings.errorText("Not saved.", "Copy failed."), "Not saved.\nCopy failed.")
    compare(Settings.errorText("Not saved.", ""), "Not saved.")
    compare(Settings.errorText("", "Copy failed."), "Copy failed.")
    compare(Settings.errorText("", ""), "")
  }
}
