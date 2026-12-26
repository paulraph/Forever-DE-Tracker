---
name: improve-sniper
description: Improves the logic, pricing, architecture or interface of the Forever Paulraph DE addon from evidence - real Sniper logs, purchases, disenchant results and Auction House timings. Covers the Sniper and the Disenchant tab. Use when the user asks to review or tune the sniper, scanning, tiers, caps or disenchanting, says to check the log after a run, reports missed purchases, wrong valuations or disenchants that were not recorded, or wants a feature or fix for something that happened in a session. For only the profit of recent sessions, use session-report.
---

# Improve the Sniper and disenchanting

Every change starts from something that really happened in the user's sessions, and ends with a prediction the next session can check. The user plays with real gold, often listening for sounds without watching the screen.

## 1. Gather evidence

First check that the game runs the code you are about to read, otherwise the logs describe something else:

```sh
diff -r ForeverPaulraphDE "<game folder>/Interface/AddOns/ForeverPaulraphDE"
git status -sb && git log --oneline -5
```

The scripts print the path of the saved data, which shows the game folder. Only `LICENSE` should be extra there. Then:

```sh
nvim --clean -l .claude/skills/improve-sniper/scripts/evidence.lua 10
nvim --clean -l .claude/skills/session-report/scripts/report.lua
```

`evidence.lua` covers the logic: searches, caps, misses, the disenchanting record, yields, errors. `report.lua` covers the money, and changes nothing unless run with `--save`, which belongs to `session-report`. If the user's last run is missing, ask for a `/reload`. For a question neither answers, write a small script in the scratchpad that loads `gamedata.lua`.

Done when you can state the problem with numbers from the data, or say plainly that the data does not show one.

## 2. Find the cause

Trace each number to the line of code that produces it, and explain every case, not only the typical one. The outlier is often the bug: a review that looked like bad luck was one sword valued a tier too high.

Separate the four explanations before touching code:

| Looks like | Check |
| --- | --- |
| Luck | Number of disenchants, and the noise figure next to the yields |
| The market | Reagent price moves between scans; caps against the cheapest listing |
| A setting | Minimum profit, tiers and budget printed for that run |
| The logic | Same input gives the wrong result in the code |

Test a suspected change against the recorded data when you can: replay the logged prices or purchases through the new rule and count what would differ.

For disenchanting, start from the counts per session: `unknownItem` (the item was not identified), unread loot, `failed`, `interrupted` and `unanswered` casts, items without the Salvager, and the pace. While ForeverForge is installed it counts the same disenchants independently, so a difference between its totals and the addon's own over the same period is a recording bug.

The yields in `Config.lua` may change only on the evidence of the YIELDS section: enough disenchants, and a gap clearly larger than the noise.

If a finding needs data that is not logged, adding it to `Log.lua` or `DisenchantLog.lua` is a valid improvement. Say that the answer comes after the next run.

## 3. Propose

Rank findings by gold or missed purchases, most first. For each: what happened (numbers), why (`file:line`), the change, and its risk. Mark what is proven and what is a guess. Include findings that need no code, such as a setting.

Then ask which to build. When the user already named the change, go on to step 4 without asking. For a visible change, show how it will look first.

## 4. Build

`CLAUDE.md` describes the architecture; `docs/design/pricing.md` is required reading before any change to yields, caps or the fee. Limits that hold for every change:

- **A purchase happens only on the player's own click, scroll or key press.** No timers, macros or companion programs that buy or scroll. If asked, say it is botting and offer a better alert or fewer steps.
- **A disenchant happens only on the player's own click or key press**, through the secure button. It cannot be undone, so only Sniper purchases may be queued without asking; never widen that default.
- **Nothing protected changes in combat.** The secure button stays outside the window's frames and is put away on `PLAYER_REGEN_DISABLED`.
- **One Auction House request at a time**, no faster than `sniperQueryInterval`, and none while ForeverForge is busy. Gain speed by asking for less, not by asking faster.
- **Never above break-even.** No setting may lead to a cap higher than the revenue after the cut.
- **Old saved data keeps working**, because the user's settings and sessions survive every update.
- **The user hears it.** A new state that stops the Sniper needs a sound and a visible reason.

Add a test that fails without the change. Update `CHANGELOG.md` under Unreleased, and the README or `CLAUDE.md` where they describe the behaviour.

## 5. Verify

```sh
nvim --clean -l tests/run.lua
```

A run stops at the first failure, so check that the last lines are `PASS`, not only that some are. For a layout change, draw each affected state and look at the picture:

```sh
nvim --clean -l .claude/skills/improve-sniper/scripts/preview.lua found   # searching, budget, forge, stopped, disenchant, salvager
```

Then propose to install it. On a yes, copy `ForeverPaulraphDE/*` to the game's AddOns folder and repeat the `diff`. The user loads it with `/reload`, also when files were added; never propose restarting the game.

Passing tests use a mocked game, so report the change as installed but not seen in-game until the user or the next log confirms it.

## 6. Hand over

Tell the user what changed for them, what to do now (`/reload`), and what the next session should show if the change works, for example "missed Runecloth Belts should drop from 4 to about 1". Check that prediction first the next time this skill runs.

Commit and push only when asked. Commits are signed through 1Password: if signing fails, ask the user to unlock it, and keep signing on.
