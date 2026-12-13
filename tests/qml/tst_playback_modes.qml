import QtQuick
import QtTest
import "../../PlaybackModes.js" as PlaybackModes

// After a shuffle or repeat click the panel shows the new mode at once,
// because Spotify reports it only a moment later.
TestCase {
  name: "PlaybackModes"

  readonly property var status: ({ running: true, title: "Song", shuffle: false, loop: "None" })

  function test_repeat_cycles_none_playlist_track() {
    compare(PlaybackModes.nextLoop("None"), "Playlist")
    compare(PlaybackModes.nextLoop("Playlist"), "Track")
    compare(PlaybackModes.nextLoop("Track"), "None")
  }

  function test_unknown_loop_stays() {
    compare(PlaybackModes.nextLoop("Weird"), "Weird")
  }

  function test_shuffle_flips_at_once() {
    var after = PlaybackModes.afterAction(status, "shuffle")
    compare(after.shuffle, true)
    compare(after.loop, "None")
    compare(after.title, "Song")
    compare(PlaybackModes.afterAction(after, "shuffle").shuffle, false)
  }

  function test_repeat_steps_at_once() {
    compare(PlaybackModes.afterAction(status, "repeat").loop, "Playlist")
    compare(PlaybackModes.afterAction(status, "repeat").shuffle, false)
  }

  function test_original_status_is_not_changed() {
    PlaybackModes.afterAction(status, "shuffle")
    compare(status.shuffle, false)
  }

  function test_other_actions_and_closed_spotify_change_nothing() {
    compare(PlaybackModes.afterAction(status, "next"), status)
    var closed = { running: false }
    compare(PlaybackModes.afterAction(closed, "shuffle"), closed)
  }

  function test_is_mode_action() {
    verify(PlaybackModes.isModeAction("shuffle"))
    verify(PlaybackModes.isModeAction("repeat"))
    verify(!PlaybackModes.isModeAction("next"))
  }
}
