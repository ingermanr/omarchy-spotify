import QtQuick
import QtTest
import "../../LoginStatus.js" as LoginStatus

// The login status in the settings view: an answer from a check that started
// before a login or logout is dropped, and a check asked for while another runs
// waits and runs once after it.
TestCase {
  name: "LoginStatus"

  function test_a_current_answer_is_used() {
    compare(LoginStatus.answer(3, 3, '{"logged_in": true}'), true)
    compare(LoginStatus.answer(3, 3, '{"logged_in": false}'), false)
  }

  function test_an_unreadable_answer_means_logged_out() {
    compare(LoginStatus.answer(1, 1, "not json"), false)
    compare(LoginStatus.answer(1, 1, '{"logged_in": "yes"}'), false)
  }

  function test_an_answer_from_before_a_login_or_logout_is_dropped() {
    compare(LoginStatus.answer(2, 3, '{"logged_in": true}'), null)
  }

  function test_a_check_starts_when_none_runs() {
    var r = LoginStatus.request({ running: false, queued: false })
    verify(r.start)
    verify(!r.queued)
  }

  function test_a_check_asked_while_one_runs_waits() {
    var r = LoginStatus.request({ running: true, queued: false })
    verify(!r.start)
    verify(r.queued)
  }

  function test_a_waiting_check_runs_once_after_the_running_one() {
    var first = LoginStatus.finished({ running: false, queued: true })
    verify(first.rerun)
    verify(!first.queued)
    var second = LoginStatus.finished({ running: false, queued: first.queued })
    verify(!second.rerun)
  }
}
