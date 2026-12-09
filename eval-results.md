# Eval results: Shellet

Written by /eval. One section per run, newest at the bottom. Rules live in evals.yaml; evidence for each run stays in `evals/runs/` on the machine that ran it.

## 2026-12-05 01:08: 1 of 8 passed

Commit `75c8591` (uncommitted changes) on `main`, evals.yaml `786d4c5edb36`, evidence in `evals/runs/2026-12-05-010821/`.

| Check | Result | Why |
| --- | --- | --- |
| Builds in Release with no warnings that matter | FAIL | exit 1; own_warnings measured = 2 (rule < 1); Release build succeeded; 2 warning(s) in our own sources, 2 from packages or tools (ignored) |
| Unit tests pass | FAIL | exit 1; tests_run measured = 0 (rule >= 1); tests_failed: 0 sample(s), rule needs 1; the project has no test target, so no tests ran |
| Launches on the simulator and the splash finishes in under 2 seconds | FAIL | exit 0; alive_after_6s measured = 1 (rule >= 1); crash_reports measured = 0 (rule < 1); splash_ms measured = 2367 ms (rule < 2000 ms); app running 6 s after a fresh launch; splash time measured from the screen recording |
| Connects to a Mac in under 3 seconds (Release build) | FAIL | blocked: no test Mac configured. evals.local.env has no SHELLET_EVAL_VNC_KIND=mac target, and the only fallback (the Linux spike server) is not a Mac and is not running. Nothing was measured. |
| Each of the six looks renders on iPhone and iPad without clipped or overlapping text | PASS | screenshots measured = 12 (rule >= 12); Opened all 12 screenshots. Six looks are visibly distinct on both devices (Night Rack, Paper, Console, Modular, Pop, Hello). No text is cut by an edge, ellipsized or drawn over other text or icons; Console's subtitle and Pop's 'Studio Mac mini' wrap to two lines cleanly. |
| Empty, error and connecting screens show the crab and readable copy | FAIL | Opened all 4 screenshots (default look). Both errors (offline, refused) PASS: worried crab plus plain copy saying what failed and what to check. Connecting FAILS: crab shown, but the trackpad hint text behind the card is cut off on both sides, the bottom key bar's last button runs off the right edge, and the status line is protocol jargon (RFB // HANDSHAKE). Empty: crab in the header, but there is no empty-state message; with a computer nearby the screen only lists it, its name ellipsized. |
| No crash when the Mac is offline, the password is wrong, or the network drops mid-session | FAIL | survived measured = 1 (rule >= 3); crash_reports measured = 0 (rule < 1); blocked in part: the offline scenario ran and the app survived it (still running after the 20 s timeout and error, no crash report; a refused connection also survived). Wrong password and network drop could not run: no VNC test server is reachable (the spike server's Docker image is not on this machine and pulling it needs your OK). |
| No real Mac desktop or personal info in the app's screenshots or assets | FAIL | evidence capture failed (exit 1): 1 file(s) contain a personal term from this machine (see hits.txt in the run folder) |

**Fix that would help most:** Give the evals a test Mac: a separate account on a Mac with Screen Sharing on, saved in evals.local.env as SHELLET_EVAL_VNC_KIND=mac. That unblocks the connect-time check and the wrong-password and network-drop crash scenarios, so the app's main job (connecting quickly and safely) finally gets measured.

<!-- eval-run {"date": "2026-12-05T01:08:21+05:30", "finished": "2026-12-05T01:14:35+05:30", "commit": "75c8591", "dirty": true, "config": "786d4c5edb36", "passed": 1, "total": 8, "results": {"release-build": "FAIL", "unit-tests": "FAIL", "launch-splash": "FAIL", "connect-time": "FAIL", "looks": "PASS", "states": "FAIL", "no-crash": "FAIL", "privacy": "FAIL"}} -->

## 2026-12-05 01:25: partial run (no-crash), 1 of 1 passed

Commit `75c8591` (uncommitted changes) on `main`, evals.yaml `786d4c5edb36`, evidence in `evals/runs/2026-12-05-012526/`.

| Check | Result | Why |
| --- | --- | --- |
| No crash when the Mac is offline, the password is wrong, or the network drops mid-session | PASS | survived measured = 3 (rule >= 3); crash_reports measured = 0 (rule < 1); Release build, iPhone simulator, against the Linux spike VNC server. 1) Offline: connect timed out after about 20 s into a plain error; app running, no crash report. 2) Wrong password: error said the computer didn't accept the account name or password; app running, no crash report. 3) Network drop: live session through a local relay, relay killed 5 s in; app returned home with an error and was still running 30 s later, no crash report. Note: after a drop mid-session the error says it couldn't reach the computer, which reads as if it never connected. |

<!-- eval-run {"date": "2026-12-05T01:25:26+05:30", "finished": "2026-12-05T01:29:09+05:30", "commit": "75c8591", "dirty": true, "config": "786d4c5edb36", "passed": 1, "total": 1, "results": {"no-crash": "PASS"}, "partial": true} -->
