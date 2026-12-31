---
status: approved
issue: 47
spec: spec/2026-12-31-47-review-findings.md
reviewers:
  - codex (plan)
  - agy (diff)
tiers:
  1: "standard - parsing and grouping logic with Node tests"
  2: "standard - prune argv is fully testable, and checked in a VM"
  3: "standard - QML wiring, compiled by qml-load.sh and checked live"
  4: "light - one check in flake.nix"
  5: "light - documentation, version and one capture"
files:
  - Model.js
  - PodmanState.qml
  - PodmanView.qml
  - Panel.qml
  - ResourceList.qml
  - manifest.json
  - flake.nix
  - tests/model/*.test.js
  - docs/usage.md
  - docs/index.md
  - README.md
  - AGENTS.md
  - docs/img/confirm-prune.png
  - intent/2026-12-31-47-review-findings.md
  - spec/2026-12-31-47-review-findings.md
  - plan/2026-12-31-47-review-findings.md
dependencies:
  - flake.nix   # qt6.qtdeclarative for the check only; the package is unchanged
---

# Plan: the plugin acts on exactly what it says

Release 1.1.1. The command removes exactly what the question counted, never with
`-f`; anonymous volumes only, as Podman reports them. All steps by the manager, in
order.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the right image is removed | Node test; VM: `:latest` stays | pre-merge |
| O2 only that project stops | Node test, long names and `constructor` | pre-merge |
| O3 prune removes nothing uncounted | Node test on argv; VM: late arrivals survive | pre-merge |
| O4 no named volumes or pod members | Node test; VM | pre-merge |
| O5 prune works with stopped hidden, counts unchanged | Node test; desktop | pre-merge |
| O6 tab counts show, and a check guards them | flake check, red with the old binding | pre-merge |
| O7 nothing dropped in silence | desktop, or reading if it cannot be timed | pre-merge |
| O8 keyboard answers the question | desktop | pre-merge |
| O9 stats keep updating | desktop, bar IPC `tab images` while closed | pre-merge |
| O10 paused offers unpause only | Node test; VM | pre-merge |
| O11 dot recovers | reading; the state is hard to stage | pre-merge |

## Steps

1. `Model.js` parsing, grouping, paused; tests first.
   - `keySet`, `labelMap`, `hostPorts`, `sectionsFor`, `holdOrder`, `reconcilePlan`,
     `indexStats`, `indexUsage`: `Object.create(null)` where keys come from outside.
   - `normalizeContainer`: full `project`, `paused`, `inPod` from `.Pod`; the title is
     shortened in `sectionsFor`. Check `volumeRow` and `networkRow` stay shortened.
   - `sectionsFor`/`sectionAction`: paused out of `stoppedIds`; toggle empty when
     nothing can start.
   - `blankRow`, `containerRow`, `ROW_FIELDS` and `ROW_BOOLEANS` gain `paused`; `actionsFor` offers logs and unpause.
   - `normalizeImage(s)`: untagged on empty or `<none>` tag; one row per untagged id,
     none when the id also has a tag.
   → verify: tests fail before, pass after (`node tests/run.js`)
   Deps: none
   Traps: every row field must be typed (ListModel roles); #6 keys tagged rows by reference
2. `Model.js` prune, `PodmanState.qml` data; tests first.
   - `pruneTargets`, `pruneSpec(tab, list, opts)`, `pruneLabel(tab)`, `canPrune(tab,
     list)` as in the spec table; `pruneMessage` folds into `pruneSpec`; update the
     existing prune tests that pin `prune -f`.
   - `removeCommand` for images adds `--no-prune` (tests: `image-rows`, `resources`).
   - `ps` format gains `.Pod`, `volume ls` gains `.Anonymous`; `ps --all` always;
     `allContainers` beside `containers`, split by `Model.shownContainers`; both
     cleared when the listing fails.
   → verify: Node tests, including a 64-hex named volume, a pod member, only stopped
     containers with the setting off
   Deps: 1
   Traps: `head -c` count must equal the pipefail count in `PodmanState.qml`
3. QML wiring.
   - `PodmanView.qml`: `root.podman.tabCounts`; prune through `pruneSpec` with
     `allContainers`, and the button and its label from the same targets; one busy
     check; focus on question and help; unpause in
     `dispatch` and `activateRow`; one tab registration per shown view,
     changed on a tab switch and let go once, on dismiss or destruction.
   - `PodmanState.qml`: tab counts per shown view replace `hintTab`; `toggleContainer`
     unpauses. `Panel.qml`: lowercase the IPC tab. `ResourceList.qml`: `stateDot`;
     while busy only the buttons that need the action process are off.
   → verify: `tests/qml-load.sh`, `nix build`; on the desktop: button and `p` with
     only hidden stopped containers, a second action while one is held, two views
     open and each closed in turn, repeated open and close
   Deps: 2
4. `flake.nix`: `qmllint` check → verify: passes; with the old binding it fails
   Deps: 3
5. Version 1.1.1; `docs/usage.md`, `README.md`, `docs/index.md`, `AGENTS.md` where they
   describe prune; retake `confirm-prune.png` if its question changed
   → verify: full checks below
   Deps: 4
   Traps: captures show only `demo-*` objects; `docs/img/` stays under 8 MB

## Post-merge

1. Tag v1.1.1 and update the pin in the owner's NixOS configuration, when the owner says so.

## Tests

`node tests/run.js`; `tests/qml-load.sh`; `nix flake check`; `nix flake check
--all-systems --no-build`; `nix build` and `omarchy plugin validate`. Anything that
deletes runs in a disposable VM only. On the desktop, questions are opened and cancelled.

## Rollback

Revert the PR, or keep the 1.1.0 pin.

## Deviations

- Step 1: `project` stays the shortened display text, because the sanitising tests rely
  on it; a new `group` field holds the full name for grouping.
- Step 2: `podman volume rm data` was seen to delete `data-prod`, so removing one volume
  checks `podman volume exists` first. A prune passes full names Podman just listed.
- Step 2: `pruneMessage` stays a function of its own, called by `pruneSpec`, because the
  tests read it directly.
- Step 5: two more captures were wrong and are retaken, outside `files:`:
  `docs/img/popup-volumes.png` (button label) and `docs/img/shortcuts.png` (the `p` line).
  They were taken in the VM, in the same theme, so the owner's shell was left alone.
  `confirm-prune.png` is still right. `rec-popup` shows the old `p` line for its last
  second; it already showed older wording on other lines and is left.
- The desktop checks ran in a disposable nixarchy-desktop VM, not on the owner's desktop.

## Evidence

- 1 red: `node tests/run.js` → 175 passed, 7 failed (tests/model/targets.test.js)
- 1: `node tests/run.js` → 182 passed, 0 failed
- 2 red: `node tests/run.js` → 175 passed, 10 failed
- 2: `node tests/run.js` → 184 passed, 0 failed
- 2: `the plugin's own list templates and argv against Podman 6.2.1 in a VM` → 12 checks, all pass
- 3: `tests/qml-load.sh` → PASS: plugin QML compiles
- 3: `popup and menu driven by key and mouse in a VM` → O5 to O10 below
- 4 red: `nix build .#checks.x86_64-linux.default with the 1.1.0 binding` → Member "tabCounts" not found on type "PodmanView"
- 4: `nix flake check` → pass
- 5: `nix flake check --all-systems --no-build` → pass
- 5: `omarchy plugin validate` on the built package → exit 0
- O1: `VM: rmi --no-prune of the untagged busybox row` → it went, busybox:latest stayed
- O2: tests/model/targets.test.js
- O3: `VM: a container stopped, a volume and a network created after the question` → all three stayed
- O4: `VM: 64-hex named volume, data-prod, stopped pod member` → all stayed
- O5: `VM: showStopped off, p` → count 1 of 1 running, question names demo-slow and says it is hidden
- O6: `VM: popup and menu` → counts on all four tabs; check red with the old binding
- O7: `VM: second enter during a 10 s stop` → "Another action is still running", logs and shell stay on
- O8: `VM: text in the filter, trash clicked, right, enter` → the question was answered, container removed
- O9: `VM: menu open, popup closed, IPC tab IMAGES` → 4 stats polls in 7 s before and after; 0 with all closed
- O10: `VM: enter on a paused container` → unpause, exit 0, running; its row has no remove button
- O11: ResourceList.qml

## Review triage

- codex-plan r1: 5 findings
- codex-plan r1 F1 [blocker] a recreated volume or moved tag can be taken; partial volume names => rejected: the owner accepted the same-name limit with the roadmap; partial names are tested in step 2
- codex-plan r1 F2 the hidden-stopped button would stay off => fixed (plan/2026-12-31-47-review-findings.md)
- codex-plan r1 F3 row buttons and IPC while busy => fixed (plan/2026-12-31-47-review-findings.md)
- codex-plan r1 F4 one tab registration per view => fixed (plan/2026-12-31-47-review-findings.md)
- codex-plan r1 F5 row shape and argv tests => fixed (plan/2026-12-31-47-review-findings.md)
- agy-diff r1: not obtained (denied_actions: the prompt named a path outside the repository)
- agy-diff r2: 4 findings
- agy-diff r2 F1 reset() showed the old tab before the default one, starting its polls => fixed (PodmanView.qml)
- agy-diff r2 F2 hostPorts, indexStats and indexUsage still used {} => fixed (Model.js)
- agy-diff r2 F3 the shortcut sheet still said "everything unused" => fixed (Model.js)
- agy-diff r2 F4 evidence for steps 2-5 and one capture missing => fixed (plan/2026-12-31-47-review-findings.md)
