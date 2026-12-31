---
status: approved
issue: 49
tiers:
  1: "light — one demo script, checked by running it"
  2: "light — images and videos only, each one looked at"
  3: "light — prose and markup, checked by the site build"
reviewers:
  - agy (diff)  # agent-team default; mostly checks claims against the captures
files:
  - docs/capture.sh
  - docs/img/*
  - docs/index.md
  - docs/usage.md
  - docs/_layouts/home.html
  - docs/_layouts/manual.html
  - README.md
  - AGENTS.md
  - plan/2026-12-31-49-showcase-refresh.md
dependencies: []
---

# Plan: refresh the showcase for 1.1.1

## Why

The recordings show an older version, in a different theme from the screenshots, and
one spends most of its time waiting for a container to stop. What 1.1.1 made better
has no picture. Nothing links to the releases, and a shared link has no preview.

Issue #38 asks for the menu captures to be retaken. It stalled because the menu is
see-through, so the owner's desktop showed behind it, and because one new picture did
not match the theme of the others.

## Proposed outcome

- **O1.** Every picture and recording shows 1.1.1, in one theme.
- **O2.** The site has pictures of what 1.1.1 made better, and a cleanup recording.
- **O3.** Nothing of the owner's is in any frame.
- **O4.** The README and the site link to the releases, and a shared site link has a
  preview image.
- **O5.** `docs/img/` stays under 8 MB.

## Design

Everything is captured in one sitting in a throwaway `nixarchy-desktop` VM: there is
no owner data in it, and the theme, text size and demo objects are the same for every
picture. Tried already: the VM records 1280x800 at 30 frames a second.

- Theme: Osaka Jade, which the screenshots on the site use now. Text size: the default, 12.
- Demo containers stop at once (they handle the stop signal), so no recording waits.

| Recordings | Shows |
|---|---|
| `rec-menu` (first on the site), `demo.gif` from it | move, stop, start, filter, switch tabs |
| `rec-popup` | open from the bar, filter, tabs, shortcut sheet |
| `rec-prune` (new) | prune question, its answer, a named volume left alone |
| `rec-omarchy-menu` | search *podman* in the Omarchy menu and open it |

| New screenshots | Shows |
|---|---|
| `menu-images` | the full-screen menu on another tab |
| `prune-volumes` | only anonymous volumes are named |
| `prune-hidden` | hidden stopped containers are named |
| `busy` | a second action while one is running |
| `paused` | a paused container and its unpause button |
| `themes` | the same popup in a dark and a light theme |
| `social` | 1280x640 preview for shared links |

All existing screenshots are retaken under the same names, so links keep working.

Rejected: capturing on the owner's desktop (privacy, and it restarts their shell);
redesigning the site now (1.2.0 and 1.4.0 change what it has to show).

Risk: software rendering in the VM can crash its compositor or repeat a key. A take
with either is thrown away and redone.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 one version, one theme | every file in `docs/img/` is new; each one looked at | pre-merge |
| O2 new pictures and recording | `docs/index.md` shows them; site build | pre-merge |
| O3 nothing of the owner's | taken in the VM only; a frame sheet of each video looked at | pre-merge |
| O4 releases and preview | links in both files; `og:image` in the built page | pre-merge |
| O5 under 8 MB | `du -sb docs/img` | pre-merge |

## Steps

1. `docs/capture.sh`: demo containers stop at once; add an unused anonymous volume and
   a paused container, both recorded for `--teardown`.
   → verify: in the VM, `--setup` then `--teardown`; the lists before and after match
   Deps: none
   Traps: no symlinks; no `pacman` or `yay`; teardown removes only what it recorded
2. `docs/img/`: take everything in the tables above; WebM and MP4 for each recording.
   → verify: look at every image and a frame sheet of every video; `du -sb`
   Deps: 1
   Traps: only `demo-*` objects in frame; pointer parked, no tooltip
3. `docs/index.md`, `docs/usage.md`, `README.md`: place the new pictures, link the
   releases, and say the captures come from a VM. `docs/_layouts/*.html`: `og:` tags.
   `AGENTS.md`: the capture steps now use a VM.
   → verify: `nix flake check`; the site builds and every image link resolves
   Deps: 2
   Traps: videos keep `controls`; each picture has an `alt` text

## Post-merge

1. Open the live site and check the videos play.
2. The owner uploads `docs/img/social.png` under Settings, Social preview. GitHub has
   no command for that.

## Tests

`nix flake check`, `nix build`, `omarchy plugin validate` on a fresh clone, and the
site build in CI. No plugin code changes, so there is no new version and no deploy.

## Rollback

Revert the PR; the old captures come back with it.

## Deviations

- Step 2: the "still running" picture needs one container that ignores the stop signal. It was made by hand in the VM; `AGENTS.md` says how.
- Step 2: the VM's desktop crashed twice while recording and changing theme (the risk named above). Those takes were redone.
- Step 3: `docs/usage.md` links its one picture by full address, because the page is read both on GitHub and on the site. It shows once this is merged.

## Evidence

- 1: `docs/capture.sh --setup`, then `--teardown`, in the VM → container, image, volume and network lists the same before and after; `podman stop demo-shop-web` takes 0.4 s
- 1: `teardown against a fake podman, with one recorded volume already gone` → it is skipped, not matched by part of its name
- 2: `each image and a frame sheet of each recording looked at` → only `demo-*` objects and their two base images; `du -sb docs/img` is 5.0 MB
- 3: `jekyll build` → builds; no missing image, 4 videos with `controls`; `nix flake check` → all checks passed
- O1: `git diff --stat master -- docs/img` → all 21 older files replaced, one theme except `themes.png`, which shows two on purpose
- O2: docs/index.md
- O3: `captures taken in a throwaway VM` → nothing of the owner's on it; the VM is deleted
- O4: `grep og:image` in the built page → https://olafkfreund.github.io/nixarchy-podman/img/social.png; releases linked in README.md and docs/index.md
- O5: `du -sb docs/img` → 5.0 MB

## Review triage

- agy-diff r1: not obtained (agy_settings_changed: the run was marked failed after its answer was written)

Its answer was read as leads and checked by the manager. Two were right and are fixed in
`docs/capture.sh`: teardown could match another volume by part of a name, and could leave the
anonymous volume behind if setup stopped halfway. One is older and not part of this task:
`AGENTS.md` still says the menu is scaled 1.45x in its layout table and follow-ups.
