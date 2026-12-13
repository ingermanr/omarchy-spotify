.pragma library

// The login status in the settings view: an answer from a check that started
// before a login or logout is dropped, and a check asked for while another runs
// waits and runs once after it.

// Whether the check answered "logged in", or null when it started before the
// latest login or logout (generation) and its answer is stale.
function answer(startedGeneration, currentGeneration, raw) {
  if (startedGeneration !== currentGeneration) return null
  var parsed = null
  try { parsed = JSON.parse(String(raw).trim()) } catch (e) { parsed = null }
  return !!(parsed && parsed.logged_in === true)
}

// A check is asked for: it starts now, or waits when one is running.
function request(state) {
  if (state.running) return { start: false, queued: true }
  return { start: true, queued: !!state.queued }
}

// A check ended: the waiting one, if any, runs once.
function finished(state) {
  return { rerun: !!state.queued, queued: false }
}
