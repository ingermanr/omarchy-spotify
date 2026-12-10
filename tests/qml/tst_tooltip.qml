import QtQuick
import QtTest
import "../../Tooltip.js" as Tooltip

// The bar tooltip puts one fact per line and keeps each line short.
TestCase {
  name: "Tooltip"

  function test_not_loaded() {
    compare(Tooltip.build({ loaded: false }), "Spotify")
  }

  function test_not_running() {
    compare(Tooltip.build({ loaded: true, running: false }),
      "Spotify not running · Click to start it in the background")
  }

  function test_full_track() {
    compare(Tooltip.build({ loaded: true, running: true, state: "Playing",
      title: "Song", artist: "Band", album: "Record" }),
      "Spotify · Playing\nSong\nBand\nRecord")
  }

  function test_missing_fields_are_skipped() {
    compare(Tooltip.build({ loaded: true, running: true, state: "Paused",
      title: "Song", artist: "", album: "" }),
      "Spotify · Paused\nSong")
  }

  function test_long_field_is_clipped() {
    var long = new Array(81).join("a")   // 80 characters
    var lines = Tooltip.build({ loaded: true, running: true, state: "Playing",
      title: long, artist: "Band", album: "Record" }).split("\n")
    compare(lines[1], new Array(60).join("a") + "…")
    compare(lines[1].length, 60)
  }

  function test_line_breaks_in_fields_stay_on_one_line() {
    compare(Tooltip.build({ loaded: true, running: true, state: "Playing",
      title: "Two\nlines", artist: "Band", album: "" }),
      "Spotify · Playing\nTwo lines\nBand")
  }
}
