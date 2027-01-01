---
status: draft
issue: 51
author: olafkfreund
---

# Intent: the plugin says when it does not know

## Problem

When Podman is slow, stuck or failing, the plugin keeps showing what it last knew,
or nothing, without saying so. Read in the code of 1.1.1:

- **One stuck read stops a list for good.** Every refresh returns early while its
  process is running, and no process has a time limit. The list stays as it was
  until the shell restarts.
- **One stuck action blocks every later one.** The plugin stays busy for good.
- **Old rows look current.** A failed read of images, volumes, networks or usage is
  ignored. Their rows stay, with live buttons. A failed container read does the
  opposite: it empties the list, so one bad read makes everything vanish.
- **The refresh after an action can be lost.** If a read is already running, the new
  one is dropped, and the running one may have started before the action did.
- **The wrong line of an error is shown.** The panel takes the first line Podman
  prints. When that is a warning, the actual error is never seen.
- **An error can appear in the wrong place.** The bar popup and the menu share one
  message, and the first to take it clears it.
- **Volume sizes cost more than promised.** They are measured every 10 seconds while
  the Volumes tab is open. The code's own comment says never on a timer, because it
  walks every volume on disk.

Remote hosts (1.2.0) would make all of this common, because a network stalls far
more often than a local Podman. That is why this comes first.

## Proposed outcome

- **O1.** A read that hangs is given up after 15 seconds, and that list updates again by itself once Podman answers.
- **O2.** An action with no answer after 5 minutes stops blocking the plugin, which says that the result is unknown.
- **O3.** After a failed or timed-out read the last rows stay visible, marked out of date, and offer no action that changes anything until a read succeeds.
- **O4.** After an action ends, the lists always show a read that started after it.
- **O5.** When Podman prints warnings and an error, the panel shows the error.
- **O6.** The result of an action appears on the surface that asked for it; if that one has closed, on the next one opened.
- **O7.** Volume sizes are measured when the Volumes tab opens and after a change, never on a timer.
- **O8.** Every Podman command the plugin runs is built in one tested place, in a form that can be sent over SSH later. Nothing a user sees changes because of it.

## Affected users and systems

Everyone on 1.1.1, on both surfaces and the bar icon. Podman 5 and 6 are both in
scope. Deploying to p510, p620 and razer is a separate step with its own OK.

## Constraints

- Everything from #47 stays true: never force, and a prune removes only what its
  question counted.
- One bad read must not make the panel flash empty (#21).
- The `pipefail` and exit 141 rules in AGENTS.md keep holding (#21), and so does the
  check in `flake.nix` that guards them, adapted if the commands move.
- Tested with a fake `podman` that hangs, fails or answers late. Anything that
  deletes is tested only in a disposable VM.
- No new runtime dependency.

## Out of scope

Connecting to other hosts (1.2.0), changing them (1.3.0), and new features.

## Open questions

1. When an action passes 5 minutes, should the plugin stop it, or leave it running
   and only stop waiting? **Recommended: leave it running.** A large image removal
   can be slow for good reasons, and stopping it halfway is worse than waiting. The
   price is that a second action can then start beside it.
