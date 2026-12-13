import QtQuick
import QtTest
import "../../PlaylistSongs.js" as PlaylistSongs

// The songs of a playlist in the panel: when a playlist counts as loading, and
// what a finished load keeps.
TestCase {
  name: "PlaylistSongs"

  function test_loading_covers_the_running_and_the_queued_load() {
    verify(PlaylistSongs.isLoading("a", "", "a"))
    verify(PlaylistSongs.isLoading("a", "b", "b"))
    verify(!PlaylistSongs.isLoading("a", "b", "c"))
    verify(!PlaylistSongs.isLoading("", "", "a"))
  }

  function test_loaded_songs_are_kept() {
    var current = { other: [{ uri: "o" }] }
    var result = PlaylistSongs.applied(current, "p", '{"tracks": [{"uri": "t"}]}')
    compare(result.songs.p.length, 1)
    compare(result.songs.p[0].uri, "t")
    compare(result.songs.other.length, 1)
    compare(result.error, "")
    // The current map is not changed in place.
    verify(current.p === undefined)
  }

  function test_an_empty_playlist_is_kept_without_error() {
    var result = PlaylistSongs.applied({}, "p", '{"tracks": []}')
    compare(result.songs.p.length, 0)
    compare(result.error, "")
  }

  function test_a_refused_playlist_is_dropped_so_it_is_asked_again() {
    var result = PlaylistSongs.applied({ p: [] }, "p",
      '{"tracks": [], "error": "Spotify does not share the songs of this playlist."}')
    verify(result.songs.p === undefined)
    compare(result.error, "Spotify does not share the songs of this playlist.")
  }

  function test_an_unreadable_answer_is_dropped_and_explained() {
    var result = PlaylistSongs.applied({}, "p", "not json")
    verify(result.songs.p === undefined)
    compare(result.error, "Could not load the songs of this playlist.")
  }
}
