---
status: approved
issue: 47
intent: intent/2026-12-31-47-review-findings.md
---

# Spec: the plugin acts on exactly what it says

## Design

**One list for the question and the command (O3, O4, O5).** `pruneSpec(tab, list,
opts)` returns `{args, message, label}` or null, in the shape `stopAllSpec` already
uses. Its targets come from `pruneTargets`, and the command removes those targets:

| Tab | Targets | Command |
| --- | --- | --- |
| Containers | not running or paused, not in a pod | `podman rm --ignore <ids>` |
| Images | no container uses it | `podman rmi --no-prune <refs or ids>` |
| Volumes | unused, and Podman says `.Anonymous` | `podman volume rm <names>` |
| Networks | unused, not built in | `podman network rm <ids>` |

Never `-f`: something that came back into use is refused. `--no-prune` because a
plain `rmi` also deletes untagged parents nobody named; single-image removal gets it
too. A target `removeCommand` would refuse is not a target. No targets, no question:
the `system df` shortcut in `canPrune` goes.

The volume decision uses only Podman's own `.Anonymous`. The existing guess (a label
or a 64-hex name) stays for display and never decides a deletion. If the field is
missing, nothing is a target. The button reads "Prune anonymous" on Volumes.

This replaces #10 and #14, which held that `volume prune` takes every unused volume.
That was true of Podman 5.8 and is not true of 6.

**Hidden stopped containers (O5).** `ps --all` always runs. `PodmanState` keeps the
full list as `allContainers`; `containers` is what the setting shows, so counts, bar
icon, `hideWhenEmpty` and empty text are unchanged. Only the prune reads the full
list, and its question says that the containers are hidden.

**Untagged images (O1).** An empty or `<none>` tag means untagged: the row is keyed
and removed by id, and still shows the repository. One row per untagged id. An
untagged row whose id also has a tagged row is dropped: removing it by id would take
the tagged image.

**Compose projects (O2).** `project` keeps the full label for grouping; the title is
shortened where it is drawn. Maps keyed by outside data have no prototype.

**Paused (O10).** Rows carry `paused`. A paused container offers logs and Unpause;
Enter unpauses. It is not removable and is left out of a group start; a group with
nothing to start has no toggle.

**Busy (O7).** `ask()`, the accept, and the direct verbs go through one check in
`PodmanView`, which puts "Another action is still running" on the error line. The
line clears when the action ends. Logs, shell and copy do not need the action process
and stop being blocked, for keys and row buttons alike. The `stopAll` IPC verb has no
surface to talk to: when refused it leaves the same message for the next view.

**Keyboard (O8).** Opening a question or the help focuses the key catcher.

**Polling by shown tab (O9).** `PodmanState` counts the tabs that shown views are on,
in place of one shared hint that the last writer wins. A closed popup counts for
nothing. IPC tab names are lowercased.

**Dot (O11).** The animation resets `stateDot`, not the row.

**Check (O6).** `nix flake check` runs `qmllint` and fails on `Member "x" not found on
type`. Tried on 1.1.0: it reports exactly the broken `root.tabCounts`.

## Alternatives rejected

- **Keep `podman prune` with a dry run.** Only `volume prune` has one, and it leaves
  the gap between question and command.
- **`volume prune --all`.** Would delete named volumes; the owner decided against it.
- **Guessing anonymity from the name.** A named volume can have a 64-hex name.
- **Clearing the filter's focus only.** The help button has the same flaw.

## Risks

- A volume or tag deleted and recreated under the same name while the question is
  open would be taken. Podman offers no id for either. The owner accepted this limit
  with the roadmap (2026-12-31); O3 is read with it.
- `podman volume rm` also accepts a unique partial name. Anonymous names are full
  length, so a prune is not affected; removing one named volume that has just
  disappeared might be. Tested in the VM; guarded if it is real.
- Podman stops at nothing on partial failure and exits non-zero: the first error is
  shown and the refresh shows what is left.
- `qmllint` adds Qt's declarative package to the check's closure.

## Verification

- O1, O2, O4, O10: Node tests; O1 and O4 also in a disposable VM.
- O3, O5: Node tests on the argv; in the VM, objects that become eligible after the
  question survive.
- O6: `nix flake check` passes, and fails with the old binding put back.
- O7, O8, O9, O11: on the desktop, opening and cancelling only.
