---
name: create-tolkara-pr
description: Propose a feature from this fork (philippegirard/tolkara-phil, branch phil) to the core Tolkara repository (tolkara/tolkara) as a clean, professional pull request. Use when the user asks to send, upstream, propose or "create a Tolkara PR" for a feature already on phil, or types /create-tolkara-pr.
---

# Create a Tolkara PR

Turns a feature that is proven on the owner's device and merged into `phil`
into a pull request on `tolkara/tolkara`. Read `AGENTS.md` ("This fork") and
`CONTRIBUTING.md` first: their rules win over anything here.

Arguments: the feature (a fork PR number, branch or commit) and any
screenshots the user attached. Ask only if the feature is ambiguous.

## 1. Find exactly what belongs upstream

- `git fetch origin && git fetch upstream`. Find the feature's own commits
  on `phil` (its fork PR's commits: `gh pr view <n> --repo philippegirard/tolkara-phil --json commits`).
- **Strip everything fork-only.** Never take, upstream:
  - `PHIL_FEATURES.md` and its index commits;
  - the fork's section of `AGENTS.md` ("This fork…"), and its device-branch and PR rules;
  - the device-build rule changes (`TOLKARA_DEVICE_BRANCH`, "any committed
    branch" in `tools/build_emulated_guest.sh`, `local.env.example`);
  - `.claude/` (this skill), the `pr-assets` branch, `local.env`, `build/`, `logs/`;
  - anything from another fork feature that is not upstream yet. If the
    feature truly needs one, say so in the PR ("depends on #N") instead of
    bundling it.
- Never include personal data in a commit: team ID, bundle ID, device UDID,
  email, names. Never commit third-party assets (game screenshots included).

## 2. Make the clean branch

- **Branch name: `core/phil-<feature>`**, lowercase words joined by hyphens
  (`core/phil-run-lock`). Not `phil/<feature>`: the fork has a branch named
  `phil`, so git cannot also hold `phil/…`. The PR shows it as
  `philippegirard:core/phil-<feature>`. (The first two Tolkara PRs, #13 and
  #14, kept `core/paste-button` and `core/wow-update`: renaming a PR's
  branch would close it.)
- `git switch -c core/phil-<feature> upstream/main`, then `git cherry-pick` the
  feature's commits (not the merge commits, not the index commits).
- Check: `git diff --stat upstream/main..HEAD` lists only the feature's
  files, and `git diff upstream/main..HEAD | grep -i -E "phil|PHIL_FEATURES|DEVICE_BRANCH|tolkara-phil"` finds nothing.
- **Keep the change scoped to what was tested.** Testing so far is WoW
  Forever on one iPhone. If the change can alter another game's behaviour
  without the user doing anything, gate it by data in that game's profile,
  as `"update": true` in WoW Forever's `download` block gates the library
  updater (validated in `tools/check_profile.py`, `TKGameDownload` and their
  tests; keep `management/App/Core/Profile.swift` in step). A control that
  does nothing until tapped (Paste, run lock) needs no gate, but the PR says
  why it cannot affect other games.
- Update the docs the feature touches (`docs/`, `profiles/README.md`, the
  profile's README), without fork wording.

## 3. Test on the clean branch itself

Run on `core/phil-<feature>`, not only on the fork, and keep each command's real
result:

- The feature's own tests, built as `tools/test_emulation.sh` builds them
  (ASan/UBSan, `-Wall -Wextra -Werror`), and the suites around them:
  - touch or keyboard: `tools/test_translation_sim.sh` and
    `tools/test_touch_controls_ui.sh --self-test` on an iPhone **and**
    `SIMULATOR="iPad Pro 13-inch (M5)"`;
  - launcher or downloads: `test_game_download`, `test_app_library`, `test_steam_download`;
  - profiles: `python3 -m unittest tests/test_profile.py`, `tools/check_profile.py`
    on every profile, `tools/test_management.sh`.
- The whole app: `tools/generate.sh` then
  `xcodebuild -project Tolkara.xcodeproj -scheme Tolkara -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/integrated-sim ARCHS=arm64 build`.
- `tools/test_emulation.sh` is the suite `CONTRIBUTING.md` requires. If it
  fails in code the PR does not touch (it stopped at `test_bc_textures`, BC7
  against the Mac GPU, on macOS 27.2.1), say so plainly and name the
  directory the PR does not touch. Never claim a result you did not see.
- Device results come only from the owner, with device, iOS version,
  execution mode, game build and date (the fork PR's "On the device"
  section). Never add results the owner did not report.

## 4. Screenshots

Only the owner's screenshots, never invented ones.

- **Black out all personal details** before anything is published: email
  and account names, the character's name and guild (unit frames, name
  plates), other players' names, chat (all of it: it names players), Battle
  tags, friends lists, and anything else that could find the owner in or out
  of the game. Zone, map and UI are fine.
- **Draw a red box around the feature** the screenshot shows.
- Tool, in this skill: compile once with
  `xcrun swiftc -O .claude/skills/create-tolkara-pr/scripts/annotate.swift -o <scratchpad>/annotate`,
  then `annotate IN OUT --black X Y W H ... --box X Y W H ...` (pixels from
  the top left; writes PNG).
- **Look at the result** (Read the PNG, and crop around each black-out with
  `sips -c H W --cropOffset Y X`) until no letter of a name or chat line
  shows. Tell the owner what was blacked out.
- Publish on the fork's `pr-assets` branch (an orphan branch with only
  `screenshots/`), from a temporary worktree, as
  `screenshots/<feature>-<what>.png`; push; link with the commit-pinned
  `https://raw.githubusercontent.com/philippegirard/tolkara-phil/<sha>/screenshots/<file>.png`
  and check each link answers 200. Never commit screenshots to a code branch.

## 5. Title and description

**Title**: `<Area>: <what it does for the user>`, sentence case, no tags or
emoji, under about 70 characters. Examples: `On-screen keyboard: Paste button for long passwords`,
`Library: update WoW Forever on the device, without a Mac`.

**Description**, in this order (CONTRIBUTING asks for the problem, the
behaviour, the commands run with their results, what is untested, and the
device):

```markdown
## Why
The user's problem in plain words: what was slow, impossible or annoying, and when.

## What
What changes for the user, then how. A layout sketch if it helps.

<img src="<pinned raw URL>" alt="<what the image shows>" width="900">

*Caption: device, what is shown, "the feature is boxed in red; <what> is blacked out".*

Every entry point and when it shows or does not (and what happens offline,
or when a check fails). Code pointers: the new functions and files.

### Scope
Why other games are unaffected: the opt-in, or why the control is inert
until used. What is shared with every game, said honestly.

## How it was tested
| What | Command | Result |
| --- | --- | --- |
| … | `…` | PASS |
| **Device** | iPhone 17 Pro Max, iOS …, Developer service, WoW Forever <build> | What the owner confirmed, and when |

Known failures outside the PR, stated plainly.

### Not yet tested
iPad, other games, other regions or languages, anything the simulator cannot drive.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Write it as a reviewer would want: concrete, short sentences, no hype, every
claim backed by a test or by the owner's device report.

## 6. Open it

- `git push -u origin core/phil-<feature>`, then
  `gh pr create --draft --repo tolkara/tolkara --base main --head philippegirard:core/phil-<feature> --title … --body-file …`.
  Maintainer edits stay allowed (the default).
- Give the owner the link and a short summary of what was stripped, scoped,
  tested and blacked out. Mark it ready (`gh pr ready <n> --repo tolkara/tolkara`)
  only when the owner says so. Never push to `upstream`.
- The maintainer (kh4rit) often pushes fixes onto the PR branch before
  merging: pull `core/phil-<feature>` before changing it again. After an upstream
  merge, the owner syncs `main` and `phil` is rebased onto it (`AGENTS.md`).
