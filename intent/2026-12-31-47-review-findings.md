---
status: approved
issue: 47
author: olafkfreund
---

# Intent: the plugin acts on exactly what it says

## Problem

A review of 1.1.0 by Codex, agy and Claude confirmed thirteen bugs that the 175
Model tests do not catch. The serious ones share a cause: what the screen says and
what the command does are worked out separately, so they can differ.

- **Wrong image removed.** An image with a repository but no tag is removed as
  `podman rmi <repo>`, which Podman reads as `<repo>:latest`. Eight images on the
  owner's machine are in this state.
- **Wrong containers stopped.** Compose project names are shortened before
  grouping, so two projects with the same first 31 characters become one group with
  one stop button.
- **Prune takes what it did not name.** The question lists names; the command then
  prunes the whole store as it is at that later moment.
- **Prune names what it will not take.** Podman 6 changed `volume prune` to
  anonymous volumes only, and `container prune` skips pod members. The question
  still names them. #10 and #14 were decided on Podman 5.8 behaviour.

The rest make the plugin look broken: tab counts vanished in 1.1.0, a project
called `constructor` breaks the list, "Remove stopped" is dead when stopped
containers are hidden, a confirmed action is dropped in silence while another runs,
keys go to the filter behind a question opened by mouse, stats can freeze, paused
containers offer actions that fail, and a restarting dot can stay faded.

## Proposed outcome

- **O1.** Removing an untagged image removes that image, and its repository's `:latest` stays.
- **O2.** Stopping a Compose project stops only that project's containers, however long or odd its name.
- **O3.** A prune removes nothing its question did not count, on every tab.
- **O4.** A prune question counts nothing Podman would keep: no named volumes, no pod members.
- **O5.** "Remove stopped" works when stopped containers are hidden, and the counts, bar icon and empty text do not change.
- **O6.** Tab counts show on both surfaces, and a check fails if such a binding breaks again.
- **O7.** An action that cannot run because another is running says so; none is dropped in silence.
- **O8.** When a question or the help is open, the keyboard answers it, however it was opened.
- **O9.** CPU and memory keep updating in an open view whatever the bar IPC does.
- **O10.** A paused container offers unpause, and never Start or Remove.
- **O11.** The state dot returns to full strength when a restart ends.

## Affected users and systems

Everyone on 1.1.0, on both surfaces. O1 to O4 matter most: they concern deleting
and stopping the wrong thing. Podman 5 and 6 are both in scope.

## Constraints

- Never force: no `-f` on `rm`, `rmi`, `volume rm` or `network rm`.
- Prune takes anonymous volumes only, as Podman itself reports them (owner's
  decision, 2026-12-31). Named volumes are removed one at a time.
- Anything that deletes is tested only in a disposable VM, never on real data.
- Logic in `Model.js` with a Node test; no new runtime dependency.

## Out of scope

Timeouts, stale lists after a failed read and lost refreshes (1.1.2), remote hosts,
and new features.

## Open questions

None.
