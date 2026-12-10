.pragma library

// Shuffle and repeat as the panel shows them. Spotify reports a changed mode
// only a moment after it is set, so the panel applies the expected mode at
// once and confirms it with a later status read.

// MPRIS LoopStatus order the repeat button cycles through.
function nextLoop(loop) {
  if (loop === "None") return "Playlist"
  if (loop === "Playlist") return "Track"
  if (loop === "Track") return "None"
  return loop
}

function isModeAction(action) {
  return action === "shuffle" || action === "repeat"
}

// The status expected after a successful action; a copy, the original stays.
function afterAction(status, action) {
  if (!status || !status.running || !isModeAction(action)) return status
  var next = {}
  for (var k in status) next[k] = status[k]
  if (action === "shuffle") next.shuffle = status.shuffle !== true
  else next.loop = nextLoop(status.loop || "None")
  return next
}
