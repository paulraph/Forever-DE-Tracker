---
name: session-report
description: Reports how the user's Sniper and disenchanting sessions went since the last report - did they make or lose gold, what the disenchants were really worth, luck, best and worst items, and which reagent prices moved. Use when the user asks how a session or run went, whether they made money, says they finished disenchanting or reloaded and wants results, or asks about biggest movers. For changing the addon because of such results, use improve-sniper.
---

# Session report

Tells the user, from what the addon recorded in the game, whether sniping and disenchanting earned gold since the last report. The script does all the arithmetic; your work is judging what the figures mean.

## 1. Run the report

From the repository root:

```sh
nvim --clean -l .claude/skills/session-report/scripts/report.lua
```

It covers everything since the last saved snapshot in `.scratch/session-report/`. If the user names another start, add `--since "2026-12-25 18:00"`; to redo an earlier period, add `--from .scratch/session-report/<folder>`.

- **NO NEW DATA**, or the game saved before the session the user describes: ask them to `/reload` and stop here. The game writes its files only on `/reload` or logout.
- **Open session or items not disenchanted yet**: report anyway, and say which part is still an estimate.
- **"disenchants from"** names the source. The addon's own record (`db.disenchant`, written by the Disenchant tab) links every result to the purchase it came from, so ITEMS, TIERS and MONEY agree. It is used once it covers the whole period; until then the script falls back to ForeverForge and Disenchantry. Never add two sources together: they count the same disenchants.
- **NO MEASURED RESULTS**: every value is an average, so say the profit is expected, not measured.

## 2. Judge the figures

Read each of these before writing. They are where a plain reading goes wrong.

- **Profit is not gold in hand.** It is what the materials are worth at the last scan, after the 5% cut. Sales are listed apart and can include older stock. Say which one you mean.
- **Split the profit into its three causes.** *Predicted* tests the Sniper's prices, *price change* is the market, *luck* is the dice. A loss from bad luck is no reason to change a setting, and a lucky win does not confirm one.
- **Few disenchants prove nothing.** One item is mostly luck, because a single essence or shard is worth many dusts. Name an item a winner or loser, but draw a conclusion about it or its tier only from about 30 disenchants or a clear cause.
- **A repeated loser with a cause is a finding.** Compare the quantities with what the tier should give: six Unerring Purpose swords lost about 10g together because their item level put them in a lower tier than their required level.
- **MONEY and TIERS outrank ITEMS in the fallback.** Disenchantry misses some items, so ITEMS can be incomplete. The other two use ForeverForge's complete counts when the snapshot has them.
- **"Not from these purchases"** is usually the user's own tailoring (Runecloth) or older stock. It is outside the profit.
- **WITHOUT THE SALVAGER** disenchants give 15-24% less than the average they are compared with. That part of a low "luck" is a mistake with a fix, not bad luck: the tab has *Only at Salvager* for it.
- **"Bought before this period"** was already counted at average value in the last report. Mention its real result, but do not add it to this profit.
- **Unread loot or unknown items** should be rare. More than a few is a fault in `Disenchanter.lua`, for `improve-sniper`.
- **UNCONFIRMED purchases** may never have gone through. They are not in the cost.
- **The average is cautious.** A tier's average is the lower of the configured yields and the user's own record, and items with a bad record are predicted by it. So part of "luck" and "price change" can be that caution.
- **Yields already include the Arcane Salvager.** Never add it.

## 3. Tell the user

Plain language, in chat, short. Skip a part that has nothing to say.

1. **The answer**: made or lost how much, on how much spent, and how sure that is.
2. **Why**: predicted, price change, luck, one line each.
3. **What the disenchants gave** against the average, per tier.
4. **Biggest movers**: a table of the best and worst items, about three each, then the reagents that moved most and what that did to the result.
5. **The sessions**: sniping (time searching, bought, missed) and disenchanting (how many, how long, result). Name a pattern only if there is one.
6. **What to do**, if something follows: sell or hold a reagent, disenchant the rest, change a setting. If the evidence points at the addon's logic, say what it is and offer to look into it with `improve-sniper`.

Use the figures as printed. If you calculate another one, say so.

## 4. Close the period

After the report is delivered:

```sh
nvim --clean -l .claude/skills/session-report/scripts/report.lua --save
```

This makes the next report start here. It saves exactly the data this report read, even if the game has saved again since. Leave it out if the user asked for a look back with `--since` or `--from`, or if the items are not all disenchanted and they want one report for the whole batch.
