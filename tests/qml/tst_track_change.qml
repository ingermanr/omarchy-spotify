import QtQuick
import QtTest
import "../../TrackChange.js" as TrackChange

// A notification goes out only when the setting is on and a new track starts
// after the first status, so opening the shell or the panel stays quiet.
TestCase {
  name: "TrackChange"

  readonly property var song: ({ running: true, title: "Song", artist: "Band", album: "Record" })
  readonly property var other: ({ running: true, title: "Other", artist: "Band", album: "Record" })

  function test_key_identifies_the_track() {
    compare(TrackChange.key(song), "Song\nBand\nRecord")
    compare(TrackChange.key({ running: false, title: "Song" }), "")
    compare(TrackChange.key({ running: true, title: "" }), "")
  }

  function test_new_track_notifies() {
    verify(TrackChange.shouldNotify(true, true, TrackChange.key(song), TrackChange.key(other)))
  }

  function test_setting_off_stays_quiet() {
    verify(!TrackChange.shouldNotify(false, true, TrackChange.key(song), TrackChange.key(other)))
  }

  function test_first_status_stays_quiet() {
    verify(!TrackChange.shouldNotify(true, false, "", TrackChange.key(song)))
  }

  function test_same_track_stays_quiet() {
    verify(!TrackChange.shouldNotify(true, true, TrackChange.key(song), TrackChange.key(song)))
  }

  function test_no_track_stays_quiet() {
    verify(!TrackChange.shouldNotify(true, true, TrackChange.key(song), ""))
  }

  function test_track_after_spotify_starts_notifies() {
    verify(TrackChange.shouldNotify(true, true, "", TrackChange.key(song)))
  }

  // A status read that briefly comes back empty must not re-announce the song.
  function test_empty_read_keeps_the_last_track() {
    var last = TrackChange.remember(TrackChange.key(song), "")
    compare(last, TrackChange.key(song))
    verify(!TrackChange.shouldNotify(true, true, last, TrackChange.key(song)))
  }

  function test_new_track_is_remembered() {
    compare(TrackChange.remember(TrackChange.key(song), TrackChange.key(other)), TrackChange.key(other))
  }
}
