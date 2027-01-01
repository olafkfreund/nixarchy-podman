---
status: draft
issue: 51
spec: spec/2027-01-01-51-honest-state.md
reviewers:
  - codex (plan)   # agent-team default for a plan with heavy steps
  - codex (diff)   # did not implement it: every step is done by the Claude manager
tiers:
  1: "standard - command builders and parsing in Model.js, pinned by Node tests"
  2: "heavy - concurrency: every read, its time limit and its rereads"
  3: "heavy - concurrency: action processes that outlive their wait"
  4: "standard - texts with Node tests, QML wiring seen in a VM"
  5: "light - documentation and version"
  6: "heavy - real start, stop, remove and prune, in a disposable VM; no files"
files:
  - Model.js
  - Poll.qml
  - PodmanState.qml
  - PodmanView.qml
  - Panel.qml
  - ResourceList.qml
  - manifest.json
  - flake.nix
  - tests/model/*.test.js
  - tests/qml-load.sh
  - tests/state.sh
  - tests/state/*
  - docs/usage.md
  - docs/index.md
  - README.md
  - AGENTS.md
  - intent/2027-01-01-51-honest-state.md
  - spec/2027-01-01-51-honest-state.md
  - plan/2027-01-01-51-honest-state.md
dependencies: []
---

# Plan: the plugin says when it does not know

Release 1.1.2. A read that hangs is given up and tried again, a list that could not be
read says so and refuses changes, an action stops blocking after 5 minutes, and every
Podman command is built and tested in `Model.js`. All steps by the manager, in order:
each builds on the one before.

## Decisions carried over

- Reads run as `timeout -k 2 <s> sh -c <line>`: 15 s for containers, images, volumes,
  networks and stats, **60 s for the two `system df` reads**. Exit 124 or 137 is "no
  answer in time". A QML timer marks the read failed 5 s after its limit even if the
  process is stuck.
- `tick()` (timers, opening, `u`) does nothing while that read runs. `ask()` (after an
  action) throws away an answer already on its way and reads again.
- A failed read keeps its rows, marked out of date and dimmed. Start, stop, restart,
  unpause, remove, prune, Stop all and the group buttons are off; logs, shell, copy,
  filter and tabs work. Only that list is affected. Stats are cleared.
- An action passing 5 minutes is left running. The plugin stops waiting and says the
  result is unknown. When it ends, lists are read again and a failure is shown.
- A result goes to the view that asked. If that view has closed, the next view to open
  shows it. A result with no view (`stopAll` IPC) goes to any view.
- Both `system df` reads leave the timers. Footer figures: view opening, after an
  action, `u`. Volume sizes: Volumes tab opening, after an action, `u` there. Old
  figures stay while new ones are measured.
- Bar icon: last counts, dimmed; `hideWhenEmpty` does not hide it on failure.
- After an action, a list takes no changes until it has been read again. This is how
  O4 holds for old rows still on screen, not only for late answers (Codex F2).
- A question belongs to the tab it was asked on. Changing tab closes it (Codex F1).
- Nothing is ever removed with `-f`, and a prune takes only what its question counted
  (#47). This plan does not change which targets are chosen.

Tested before writing this (Quickshell 0.3.2, loaded from outside the config folder as
the shell does): `Process` objects created from a `Component` inside the singleton run
side by side and can destroy themselves in `onExited`; `exited` comes before `running`
turns false; a command that cannot start turns `running` false and **never** emits
`exited`; `Poll.qml` needs no `qmldir` line.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 a hung read is given up and recovers | `tests/state.sh` stuck, and hang: failed after the limit, no process left, fresh rows once it answers | pre-merge |
| O2 a stuck action stops blocking | `tests/state.sh` slow-action: free after the limit, process alive, late failure shown | pre-merge |
| O3 rows stay, marked, changes off | `tests/state.sh` fail and tab-question; Node tests on texts and verbs; VM, both surfaces | pre-merge |
| O4 no answer from before an action | `tests/state.sh` late-answer and closed-view | pre-merge |
| O5 the error, not the warning | Node tests on recorded output | pre-merge |
| O6 the result reaches the asker | `tests/state.sh` identity; VM: menu closed before its action fails | pre-merge |
| O7 sizes never on a timer | `tests/state.sh` sizes: the fake counts its calls for 30 s | pre-merge |
| O8 commands in one tested place, fit for SSH | Node tests with a copy of `remoteLine`; flake grep finds none in QML | pre-merge |

## Steps

1. `Model.js`: commands, error text, size table; tests first.
   - `READS[name]` = `{steps: [argv] or [argv, argv], bound, limit}` for `containers`,
     `images`, `volumes`, `networks`, `stats`, `usage`, `volumeSizes`, with the format
     strings moved unchanged from `PodmanState.qml:263-386`.
   - `shellWords(argv)`: each argument in single quotes, null if any is not printable
     ASCII or holds `'` or `\`. `readCommand(name, seconds)`: the `timeout` argv around
     `set -o pipefail; … | head -c <bound>`; two steps become
     `{ A || exit 1; echo '#UNUSED'; B; }`.
   - An action is a list of argv lists. `actionSteps(verb, ids)` for start, stop,
     restart and unpause only, every id checked; `removeCommand`, `pruneSpec().args`
     and `stopAllSpec().args` return the same shape. `actionCommand(steps)` gives the
     process argv: one list as it is, two joined in `sh -c`. A volume is
     `volume exists` then `volume rm`, with today's "no volume named" message.
   - `logsCommand(id)`, `shellCommand(id)`: argv, null for a bad id.
   - `errorText(raw, code)`: first line starting `Error`, else first line that is not a
     warning (`WARN[`, `level=warning`, `Warning:`), else first line; empty with a
     non-zero code is `Podman failed (exit N)`.
   - `parseVolumeSizeTable` starts after the `VOLUME NAME` header when there is one and
     stops at the first blank line after a row, so `awk` and `2>/dev/null` go. `awk`
     dropped the image and container tables before the 1 MB bound, so this read's bound
     becomes 8 MB, or a large store would lose its volumes (Codex F5). Test: over 1 MB
     of image rows before a known volume, through the real generated line.
   - Callers in `PodmanState.qml` and `PodmanView.qml` change in the same commit.
   → verify: new tests fail before and pass after (`node tests/run.js`); the generated
   read lines, run against real Podman here (read-only), parse to the same records as
   the 1.1.1 lines
   Deps: none
   Traps: no backslash in a shell line that goes through `shellWords`; `exit 141` is
   success for reads only, never for actions (#21); the flake's pipefail count reads
   `PodmanState.qml`, so its replacement (step 2's flake change) lands here if the
   check would otherwise fail
   Skills: none
2. `Poll.qml`, `PodmanState.qml`, `PodmanView.qml`: the reads and their guards; `tests/state.sh` first.
   - `tests/state/podman` is a fake driven by files in a temp folder: answer, hang,
     fail, answer late, count calls. `tests/state/Driver.qml` loads the real
     `PodmanState.qml` by `file://` from outside the config folder. `tests/state.sh`
     runs the scenarios at the same time, each in its own `qs`, and prints PASS or FAIL
     for each; no `qs` means SKIP. The fake is first on `PATH` and the run stops if
     `podman` resolves to anything else.
   - `Poll.qml` (a `Scope`): `name`, `limit`, `loaded`, `failed`, `timedOut`, `reason`,
     `running`, `dirty`, signal `answered(text)`, `tick()`, `ask()`, `markDirty()`. A
     discarded answer changes neither rows nor flags. A process that never started counts
     as failed. `dirty` means an action ended since the last good read; only an answer to
     a read started afterwards clears it.
   - `Model.js`, with Node tests: `STALE_TEXT` = `This list is out of date. Press u to
     try again.`, the text for a list being read again, and `changes(verb)`, false for
     logs, shell and copy only.
   - `PodmanState.qml`: seven `Poll`s replace the seven processes. `readLimit`,
     `sizeLimit` and `actionLimit` are properties, so a test can shorten them.
     `problems[tab]` is the text for a failed list, else empty. `daemonReachable`,
     `permissionDenied`, `everLoaded` and `loading` stay as derived values until step 4.
     A failed containers read no longer empties the list.
   - Timers: `refreshUsage` and `refreshVolumeSizes` leave the 10 s timer.
     `tabChanged` measures usage only when a view opens (`from` empty), and volume
     sizes only when `to` is `volumes`.
   - After an action, all four lists become `dirty`, and an answer on its way is thrown
     away. With a view open: `ask()` on the four lists and usage, and on volume sizes
     when that tab shows. With only the bar: `ask()` on containers at once, as today. The
     rest are read when a view opens, which `dirty` keeps locked until then.
   - The guards come with the kept rows, in this commit (Codex F3):
     `refusal(tab)` is the busy, out-of-date or `The list is being read again. Try again
     in a moment.` text, or empty. `PodmanView.refusedBusy` becomes `refused(tab)`;
     every changing caller goes through it, and so does `stopEverything`, which leaves
     the text for the next view. `ask` keeps the question's tab, `confirmAccepted` checks
     that tab, and `setTab` closes an open question, the bar's `tab` IPC included.
   - `flake.nix`: `Poll.qml` in `files`; the pipefail count replaced by a grep that
     fails on `podman` at the start of a string in any QML file; the `code === 0` grep
     covers `Poll.qml`. `tests/qml-load.sh`: `Poll.qml`, 8 LOAD lines.
   → verify: `tests/state.sh` hang, fail, late-answer, stuck, closed-view, tab-question
   and sizes fail on the code before this step and pass after. stuck: a fake `timeout`
   that outlives the extra 5 seconds and then answers with success; the list is failed
   meanwhile, that answer never shows, the next read recovers. closed-view: the last view
   closes before the action ends; `stopAll` over the old rows runs nothing, and a view
   opened again is locked until the fresh answer. tab-question: a removal asked on a
   failed Volumes tab, then the tab is changed; the fake sees no removal; `tests/qml-load.sh`; `nix flake check`
   Deps: 1
   Traps: `failed` must clear on the next good answer; restarting inside `onExited`
   emits no `running: false`; the expiry timer stops when the process ends; a late good
   answer after expiry is dropped and read again; new file must be `git add`ed before
   `nix flake check` sees it
   Skills: none
3. `PodmanState.qml`, `PodmanView.qml`: actions and who hears about them.
   - `runSteps(steps, view)` creates one `Process` per action; `current` is the one
     being waited for and `busy` is `current !== null`. One timer, `actionLimit`
     (5 minutes, restarted for each action), drops `current` **and `pendingId`**, which
     locks its row separately (Codex F4), and posts `No answer from Podman after 5 minutes.
     The result is unknown; the action may still finish.`
   - On exit: read again, post a failure to its view, destroy the object, and clear
     `current` and `pendingId` only if they are still this action's. A command that
     never started posts `Podman could not be started.` and frees the plugin at once.
   - `results` is a list of `{view, text}`. Each `PodmanView` takes an id from
     `newViewId()` and reports `shown` and its destruction. `takeResults(view,
     opening)` returns its own and those with no view; when opening, also those whose
     view is not open. Several texts are joined by line breaks.
   - A view clears its own error line when it starts an action, not when another view
     does. The busy message goes when the action ends.
   → verify: `tests/state.sh` slow-action (after the limit a second action on the same
   row starts, the first one's late exit leaves its pending mark and its own full limit
   alone), missing-podman and identity fail before and
   pass after; `tests/qml-load.sh`
   Deps: 2
   Traps: an old action ending must not free a newer one; the menu's view is rebuilt on
   every open, so it gets a new id and its old one counts as closed; results go into a
   new array or no binding notices
   Skills: none
4. `Model.js`, `PodmanView.qml`, `Panel.qml`, `ResourceList.qml`: what you see.
   - `summaryText(containers, problem)` puts `Podman unreachable` or `Podman not
     answering` in front of the last counts. `emptyText` takes the tab's own `loaded`
     and problem. `usageText` adds `sizes out of date` when a size read failed.
     Then the derived values kept in step 2 go.
   - `PodmanView`: `stale` for the tab on screen; a line above the list, `Out of date:
     <reason>`, shown only when that list has loaded before; rows at half opacity;
     Stop all and prune buttons disabled whenever `refusal(tab)` is not empty. A list
     being read again is locked but not dimmed, so an ordinary action does not flicker.
   - `ResourceList` gets `locked` (`refusal(tab)` not empty) where it used `busy` for
     buttons.
   - `Panel`: dimmed on a problem, `hideWhenEmpty` keeps it visible on one.
   → verify: Node tests for the texts; `tests/qml-load.sh`; `nix flake check`
   Deps: 2, 3
   Traps: the new line must be counted in `chromeHeight` (#10); colours are tokens;
   `opacity` is fine, `scale:` is not; row fields keep their types (ListModel roles)
   Skills: none
5. `docs/usage.md`, `README.md`, `docs/index.md` where wrong, `AGENTS.md`,
   `manifest.json`: out-of-date lists, the 5-minute message, when sizes are measured,
   what the bar icon means on failure, the troubleshooting entries; `Poll.qml`,
   `tests/state.sh` and the new home of the pipefail rule in `AGENTS.md`; version
   1.1.2. Captures: none goes wrong, since nothing changes while Podman answers;
   checked against `docs/img/` when this step is done.
   → verify: `nix build`, `omarchy plugin validate` on the build and on a fresh clone,
   `nix flake check --all-systems --no-build`
   Deps: 4
   Traps: `docs/img` under 8 MB; no symlinks
   Skills: none
6. Disposable `nixarchy-desktop` VM with `demo-*` objects, build copied in; no files.
   - From both surfaces: start, stop, remove, prune and Stop all with real Podman.
     Before and after lists of every object, so nothing uncounted goes.
   - A wrapper in front of the VM's `podman` that hangs or fails on demand: the
     out-of-date line, dimmed rows, refused keys, disabled buttons, logs still opening,
     a question refused on accept, and recovery, in the popup and the menu.
   - An action from the menu, closed before it fails: the message waits for the next
     view.
   → verify: the object lists and a screenshot of each state, looked at
   Deps: 5
   Traps: never on real data; containers started from a session that ends lose their
   monitor; raise idle lock; home is lost on restart
   Skills: nixarchy-vm:microvm-sandbox

## Post-merge

Only on the owner's word: tag and release v1.1.2, repin in the NixOS configuration,
deploy to p620 and razer, and to p510 with its own approval.

## Tests

- `node tests/run.js`, `tests/state.sh`, `tests/qml-load.sh`: all pass.
- `nix flake check`, `nix flake check --all-systems --no-build`, `nix build`,
  `omarchy plugin validate` on the build and on a fresh clone: all pass.
- `tests/state.sh` needs `qs`, so like `tests/qml-load.sh` it runs here, not in CI.

## Rollback

One PR: revert it. Nothing is stored on disk, so 1.1.1 runs again at once; on the hosts,
restore the previous pin and rebuild.

## Deviations

None yet.

## Evidence

Filled in step by step.

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] a question can be accepted after the tab changed, checking the wrong list => fixed (plan/2027-01-01-51-honest-state.md)
- codex-plan r1 F2 after an action with no view open, old rows stay usable => fixed (plan/2027-01-01-51-honest-state.md)
- codex-plan r1 F3 step 2 kept rows before step 4 guarded them => fixed (plan/2027-01-01-51-honest-state.md)
- codex-plan r1 F4 the timed-out action's row stayed locked => fixed (plan/2027-01-01-51-honest-state.md)
- codex-plan r1 F5 without awk the 1 MB bound could cut off the volumes table => fixed (plan/2027-01-01-51-honest-state.md)

Model not reported by the tool. Verdict on the draft before these fixes: NOT READY. The
corrected draft has not been reviewed again.
