---
status: approved
issue: 51
intent: intent/2027-01-01-51-honest-state.md
---

# Spec: the plugin says when it does not know

## Design

**One read component (O1, O3, O4).** `Poll.qml` replaces the seven copied read
processes in `PodmanState.qml`. It has a command, a `failed` flag, a `loaded` flag,
the reason of the last failure, and two ways to start:

- `tick()`, for timers, opening and `u`: does nothing if a read is running.
- `ask()`, after an action: if a read is running, its answer is thrown away when it
  arrives and a new read starts. That one started after the action, so O4 holds.

**Time limit (O1).** Each read runs as `timeout -k 2 <seconds> sh -c …`. Tested:
`timeout` ends Podman and the whole pipeline, and passes exit 141 through. Stopping
only the shell, which is what Quickshell's `Process` does, left the command running.
Exit 124 or 137 means "no answer in time". The next timer tick tries again, which is
the recovery.

| Read | Limit |
| --- | --- |
| containers, images, volumes, networks, stats | 15 s |
| `system df` and `system df -v` | 60 s |

The two `system df` reads measure every volume on disk, so a large store is slow for
good reasons. At 15 seconds its sizes would never appear. **This departs from O1's
"15 seconds" and is part of what this spec asks you to approve.**

A process stuck inside the kernel, for example on a dead network mount, cannot be
ended by anyone. A timer in `Poll` therefore marks the read failed 5 seconds after
its limit even if the process is still there.

**Out-of-date lists (O3).** A failed read changes only its own flag. The rows stay,
containers included, so the emptying on a failed container read goes. While the list
of the tab on screen is failed:

- a line above the list says `Out of date: Podman did not answer in 15 s`, or
  Podman's own error, and the rows are dimmed;
- start, stop, restart, unpause, remove, prune, Stop all and the group buttons are
  off. By key they answer `This list is out of date. Press u to try again.`;
- logs, shell, copy, filter and the tabs still work;
- a question already open is refused on accept, like a busy one (#47).

A list that never loaded has no rows to keep, and its empty text says why instead of
"No images". The header and the bar's tooltip say `Podman unreachable`, or `Podman
not answering` after a timeout, in front of the last counts. The bar icon keeps its
last counts, dimmed, and `hideWhenEmpty` does not hide it because of a failure. The
`stopAll` IPC verb does nothing on an out-of-date list and leaves the reason for the
next view. Stats are cleared on failure: an old CPU figure means nothing.

**Actions (O2).** Each action gets a `Process` object of its own, created for it. A
timer stops waiting after 5 minutes: the plugin is free again and says `No answer from
Podman after 5 minutes. The result is unknown; the action may still finish.` The
process is left alone (owner's decision). When it does end, the lists are read again,
a failure is shown like any other, and the object goes.

**Where a result appears (O6).** Each view has an identity and passes it with the
action. The result carries it. An open view takes only its own result. A view that
opens also takes one whose view is no longer open. A result with no view behind it
(the `stopAll` IPC verb) goes to any open view, or the next one.

**Error text (O5).** `errorText` takes the first line that starts with `Error`. If
there is none, the first line that is not a warning (`WARN[…]`, `level=warning`,
`Warning:`). If there is none either, the first line. A failure with no text at all
says `Podman failed (exit N)`; today it shows nothing.

**Sizes (O7).** Traced on 6.2.1: plain `podman system df`, which fills the footer and
runs every 10 seconds on every tab, also walks each volume. So both `system df` reads
leave the timers:

- footer figures: when a view opens, after an action, and on `u`;
- volume sizes: when the Volumes tab opens, after an action, and on `u` there.

Sizes stay on screen while they are measured again. Cost: something changed outside
the plugin while a view stays open shows in the list within 10 seconds, but in the
sizes only at the next of these moments.

**Commands (O8).** `Model.js` builds every Podman command as plain argument lists:
`READS[name]` holds one or two of them, and the actions, logs and shell get builders.
One function turns a read into the local shell line: `pipefail`, each list quoted, the
`|| exit 1` after the first of two, the `#UNUSED` mark and the `head -c` bound. In
1.2.0 each list can go through SSH while that local part stays as it is.

- Every argument must be printable ASCII without `'` or `\`, which is exactly what
  nixarchy.microvm's `remoteLine` accepts. The quoting function returns null for
  anything else. Today's listing formats already pass, so they do not change.
- `awk` goes: `parseVolumeSizeTable` finds the volumes table itself.
- Removing a volume becomes two lists, `volume exists` and then `volume rm`, joined
  locally with the same message as now (#47).

**Checks.** The pipefail count in `flake.nix` read `PodmanState.qml`, where the
commands will no longer be. It is replaced by Node tests on the generated lines, which
can check each rule instead of counting words. A new grep fails if `podman` is run
from a QML file again. `Poll.qml` goes into the package's `files` list and into
`tests/qml-load.sh`.

## Alternatives rejected

- **A QML timer that stops the process.** Leaves Podman running, as tested.
- **Clearing a list on failure.** One bad read empties the panel (#21).
- **Keeping the buttons live on old rows.** Podman would refuse most mistakes, but a
  prune or Stop all is counted from the list, and that count would be wrong.
- **Stopping an action after 5 minutes.** The owner decided against it.
- **Queueing actions.** Runs something later than the moment it was confirmed.
- **New listing formats without quotes.** Not needed: the encoder accepts `"`.

## Risks

- After the 5 minutes a second action can run beside the first. Podman locks its own
  storage, so the second one may wait or be refused.
- On a machine where reads regularly take over 15 seconds, the plugin now says out of
  date where it used to be merely late. The actions are off there too.
- `timeout` comes from coreutils, which already provides `head`. No new dependency.
- The bar icon changes meaning on failure: last known counts, dimmed, instead of none.
- This touches every read and action at once. The tests below run against a fake
  `podman` before anything reaches a desktop.

## Verification

- **O1:** the real `PodmanState` under headless `qs` with a fake `podman` that hangs:
  failed after the limit, no process left, and fresh rows once the fake answers. Limits
  are shortened for the test.
- **O2:** the same with a hanging action: free again after the limit, the process still
  alive, its late failure shown.
- **O3:** the same with a failing fake: rows kept, flag set, other lists unaffected.
  Node tests for the texts and for which verbs are off. Seen in a VM on both surfaces.
- **O4:** a fake that answers late with the state from before the action: that answer is
  never shown.
- **O5:** Node tests with recorded Podman output.
- **O6:** the headless test with two identities; in the VM, an action from the menu with
  the menu closed before it fails.
- **O7:** the fake counts its calls: no `system df` from a timer in 30 seconds.
- **O8:** every command passes a copy of `remoteLine` in the Node tests; the generated
  lines equal today's commands in effect; the grep finds no `podman` run from QML.
- **Real Podman:** start, stop, remove and prune from both surfaces in a disposable VM.
