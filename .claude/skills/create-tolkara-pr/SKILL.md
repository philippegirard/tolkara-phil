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

- Fetch both remotes, as two commands: `git fetch origin`, then
  `git fetch upstream` (`git fetch origin upstream` would fetch a branch
  named `upstream` from the fork).
- Look for an existing Tolkara PR first:
  `gh pr list --repo tolkara/tolkara --state all --search "<feature words>"`.
  If one exists, update it rather than opening another.
- Find the feature's own commits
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
- `git switch --no-track -c core/phil-<feature> upstream/main` (without
  `--no-track` the branch would track `upstream`, and a bare `git push` would
  aim there), then `git cherry-pick` the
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
  - touch or keyboard: **both** `tools/test_translation_sim.sh` and
    `tools/test_touch_controls_ui.sh --self-test`, **each on both**
    `SIMULATOR="iPhone 17 Pro"` and `SIMULATOR="iPad Pro 13-inch (M5)"`
    (their defaults differ: the first runs on an iPad, the second on an
    iPhone). Where `xcrun simctl list devices available` shows two simulators
    with one name (two iOS runtimes), pass the UDID, or say which runtime ran;
  - launcher or downloads: `test_game_download`, `test_app_library`, `test_steam_download`;
  - profiles: `python3 -m unittest tests/test_profile.py`, `tools/check_profile.py`
    on every profile, `tools/test_management.sh`.
- The whole app: `tools/generate.sh` then
  `xcodebuild -project Tolkara.xcodeproj -scheme Tolkara -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build/integrated-sim ARCHS=arm64 build`.
- `tools/test_emulation.sh` is the suite `CONTRIBUTING.md` requires. If it
  fails in code the PR does not touch (it stopped at `test_bc_textures`, BC7
  against the Mac GPU, on macOS 27.2.1), say so plainly and name the
  directory the PR does not touch. The script stops at the first failure,
  so the steps after it did not run: say so, and name them. Never claim a
  result you did not see.
- Report compiler warnings as they are. The xcodebuild line above does not
  turn warnings into errors, so never write "with warnings as errors" for
  it; name any warning it prints and whether the PR touches that file.
- Device results come only from the owner, with device, iOS version,
  execution mode, game build and date (the fork PR's "On the device"
  section, and what the owner says now). Never add results the owner did not
  report, even ones the fork PR's wording implies. Behaviour checked only in
  the simulator goes under "Not yet tested" as "on the device: …".

## 4. Screenshots

Only the owner's screenshots, never invented ones.

- **Find the real pixel size first:** `sips -g pixelWidth -g pixelHeight IN`.
  Rectangles are in those pixels, never in a scaled-down preview's.
  `annotate` reads PNG, JPEG, HEIC and the WebP that pasted screenshots
  arrive as.
- **Black out only what identifies the owner, and as little as possible.**
  One small, tight black box over each of the owner's own identifiers: the
  owner's character name (the unit frame, or a name plate over the owner's
  character), and the owner's email, account or Battle tag where shown.
  Nothing else: other players' and enemies' names, NPCs, chat, zone, map,
  quests and UI stay visible. The owner asked for exactly this: one small
  dark box over the in-game name, not over chat or name plates.
- **Draw a red box around the feature** the screenshot shows.
- Tool, in this skill: compile once with
  `xcrun swiftc -O <skill folder>/scripts/annotate.swift -o <scratchpad>/annotate`,
  where `<skill folder>` is where this skill was loaded from. When it is not
  in the checkout (the branch that adds it is not merged), take it from git:
  `git show phil:.claude/skills/create-tolkara-pr/scripts/annotate.swift > <scratchpad>/annotate.swift`
  (or the skill's own branch),
  then `annotate IN OUT --black X Y W H ... --box X Y W H ...` (pixels from
  the top left; writes PNG).
- **Look at the result** (Read the PNG, and crop around each black-out with
  `sips -c H W --cropOffset Y X`) until no letter of the owner's name or
  email shows and nothing else is covered. Tell the owner what was blacked out.
- Publish on the fork's `pr-assets` branch (an orphan branch: a short
  `README.md` and `screenshots/`), from a temporary worktree
  (`git worktree add <scratchpad>/pr-assets origin/pr-assets`, then a local
  branch, `git push origin HEAD:pr-assets`), as
  `screenshots/<feature>-<what>.png`. Use a new file name: never overwrite a
  file an open PR may link to. Commit message: `Screenshot for the <feature>
  pull request (<what> blacked out)` with the usual attribution trailer.
  Link with the commit-pinned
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

## 6. Open it, ready for review

- `git push -u origin core/phil-<feature>`, then
  `gh pr create --repo tolkara/tolkara --base main --head philippegirard:core/phil-<feature> --title … --body-file …`.
  **Open it ready for review, never as a draft** (no `--draft`): the owner
  wants it in the maintainer's queue at once. Maintainer edits stay allowed
  (the default).
- Give the owner the link and a short summary of what was stripped, scoped,
  tested and blacked out. Never push to `upstream`.
- Finish clean: `git switch phil`, `git worktree remove` every temporary
  worktree, and a clean `git status`.
- The maintainer (kh4rit) often pushes fixes onto the PR branch before
  merging: pull `core/phil-<feature>` before changing it again. After an upstream
  merge, the owner syncs `main` and `phil` is rebased onto it (`AGENTS.md`).
