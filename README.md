# Forever Paulraph DE

A fork of [Forever DE Tracker](https://github.com/Findaa/Forever-DE-Tracker) by Findaa. It installs beside the original with its own folder, settings and slash command. Enable only one of the two at a time, because both would search the Auction House at once.

**Know what to buy. Know what to disenchant.**

[![Latest release](https://img.shields.io/github/v/release/paulraph/wow-paulraph-disenchant?label=release&color=gold)](https://github.com/paulraph/wow-paulraph-disenchant/releases/latest)
[![Validation](https://github.com/paulraph/wow-paulraph-disenchant/actions/workflows/validate.yml/badge.svg?branch=develop)](https://github.com/paulraph/wow-paulraph-disenchant/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-yellow.svg)](https://opensource.org/license/mit)

A lightweight gold-making companion for **World of Warcraft: Forever**. Track enchanting material prices, calculate equipment buyout thresholds and turn your market data into disenchanting opportunities — all inside the game.

No spreadsheets. No manual calculations. No external software.

<p align="center">
  <a href="https://github.com/paulraph/wow-paulraph-disenchant/releases">GitHub Releases</a> ·
  <a href="https://github.com/paulraph/wow-paulraph-disenchant/issues">Report an issue</a>
</p>

## Live market dashboard

<p align="center">
  <img src="assets/fde1.webp" alt="Forever Paulraph DE v1.1.1 market dashboard showing live reagent prices, scan progress and disenchanting buyout thresholds" width="650">
</p>

| Market tracking | Disenchanting calculator |
| --- | --- |
| Live reagent prices while scanning | Separate armor and weapon thresholds |
| Lowest observed unit buyout | Required levels 46–50, 51–55 and 56–60 |
| Animated loading and scan progress | Global minimum profit, or an own percentage or silver amount per tier |
| Individual retries for failed queries | 5% Auction House fee included |
| Price age and stale-data warnings | Automatic recalculation |

The compact dashboard uses native WoW item icons, adjustable zoom, movable positioning and persistent settings.

> **Important:** Disenchanting formulas assume the use of [Arcane Salvager (Wowhead)](https://www.wowhead.com/forever/item=279985/arcane-salvager).

## ForeverForge Auction integration

**Turn calculated buyout thresholds into sniper targets without entering prices manually.**

Forever Paulraph DE optionally integrates with [ForeverForge Auction](https://www.curseforge.com/wow/addons/foreverforge-auction). The dedicated **ForeverForge Snipe Fill** tab lets you preview, create and update sniper targets using your current market data and minimum profits.

<p align="center">
  <img src="assets/fde2.webp" alt="ForeverForge Snipe Fill tab showing equipment thresholds, target budgets, experimental armor option and synchronization controls" width="650">
</p>

- Generate up to six targets for uncommon armor and weapons.
- Populate required-level ranges, maximum buyout and confirmation prices automatically.
- Set a spending cap per target and preview the combined caps.
- Update managed targets without duplicating them or replacing manual rules.
- Include experimental level 56–60 armor if desired.
- Block synchronization when required prices are stale, missing or incomplete, or when detected sniper activity is ongoing.

### How to synchronize

1. Install a compatible version of ForeverForge Auction (the current adapter supports **2.16.2**).
2. Scan all six materials in Forever Paulraph DE and stop the market scan.
3. Stop the ForeverForge sniper and open **ForeverForge Snipe Fill**.
4. Review the prices, set your budget per target and choose whether to include experimental armor.
5. Click **Create / update targets**.
6. Open ForeverForge Auction → Sniper → Targets. Review and manually enable the generated rules.

Generated targets are disabled by default, including after synchronization. Forever Paulraph DE never starts sniper sessions or purchases items itself. Each target has its own spending cap; the combined caps are not a shared spending limit.

**ForeverForge is not required.** The integration tab is hidden when a compatible installation is not detected. The market dashboard remains fully standalone. ForeverForge is a separate addon and is not included in this repository or release packages.

## Getting started

On Windows, with the install script:

1. Install [git](https://git-scm.com).
2. Open a terminal in the folder where you want to keep the files, and run `git clone https://github.com/paulraph/wow-paulraph-disenchant`. While the repository is private, sign in with a GitHub account that has access.
3. Double-click `install.cmd` in the new `wow-paulraph-disenchant` folder. If Windows does not allow writing to the AddOns folder, right-click it and choose **Run as administrator**.
4. Type `/reload` in the game. If the addon does not show up, restart the game.

To update, repeat steps 3 and 4: the script always gets the newest version from GitHub (`develop`). It does not touch your branch, unsaved work or addon settings.

- `install.cmd -Local` installs the files in the folder as they are.
- The script looks for the game in the usual folders on every drive, then searches the drives for up to a minute. If it finds more than one, it asks which to use.
- `install.cmd -Find` only shows where the game is found.
- `install.cmd -AddOns "<path>"` is for a game it does not find. Give the path of its `Interface\AddOns` folder.

The script does not update itself. To get a newer script, run `git pull` in the folder.

To install a release instead:

1. Download Forever Paulraph DE from [GitHub Releases](https://github.com/paulraph/wow-paulraph-disenchant/releases).
2. Extract the `ForeverPaulraphDE` folder into your game's `Interface/AddOns` directory.
3. Restart WoW or type `/reload`.
4. Open the Auction House, type `/prde`. To open the window by itself there, switch on **Open with AH** at the bottom left. Market values are on the left: click **Scan prices** to update them. The Sniper is on the right: click **Start new** to search, and scroll or click the tile when an item is found. The tile turns green for an item you can buy and orange while the Sniper is paused. On the other tabs, a found item appears at the top of the window and can be bought the same way. To buy with a key instead, click **Buy key**, then press a key, or a mouse button while pointing at it; right-click removes it. **On** / **Off** beside it lets you use the key normally during a session without losing your choice. Each press buys at most one item, with the cursor anywhere in the game. When an item has several listings at the same price, the next one is ready at once, so you can press repeatedly; scrolling and clicking wait a second in between. The key only does this while the Sniper runs, and has its normal function again afterwards. If a mouse button does not respond over other windows, use a keyboard key. While you are in another program, the game's taskbar icon flashes and its sound stays on when an item is found, but you have to switch back to buy it. **Skip** hides that item for the rest of the session unless it gets cheaper. Click **Found**, **Bought**, **Missed** or **Paused** to change or turn off the sound played when an item is ready to buy, when a purchase is confirmed, when it fails (usually because someone else was faster) and while the Sniper is paused. It pauses while ForeverForge Auction is searching or buying, repeats the sound every 30 seconds, and resumes by itself. It also pauses when your remaining budget or bag gold is too low to buy anything: click **Add 10g**, **Add 25g** or **Add 50g** below the tile, or type a new total budget, to go on with the same session. A failed purchase returns its budget after a few seconds. Click **Sound focus** to mute music and ambience and raise the volume to 25%, 50% or 100% while the Sniper runs. It is off by default, never lowers your volume, and your own sound settings return when the Sniper stops. Closing the window also stops the Sniper and ends the session. Click **Continue** to go on with the last session, even after a reload: its purchases and totals are kept, and the budget in the box is its new total, including what you already spent.

Under **Minimum profit**, set the share of the materials' value (after the Auction House fee) that you want to keep; the global percentage starts at 7%. Each tier can follow it (**Global**), use its own percentage (**%**) or use its own silver amount (**Silver**). Both values are always shown: the one in use can be edited, the other is locked and shows what it comes to at the last scanned prices. Your own values are kept when you switch. The bar shows how much of the value is your profit (gold) and how much you may pay (green). These settings are saved per character. Use the zoom controls to adjust the window size.

The **High prio** tab lists items worth watching: those you have bought at least twice (gold names, remembered between sessions) and those seen this session within 15% of their maximum buyout. While sniping, they are checked about every 15 seconds. The Sniper and Session tabs show the total profit of the items found and bought in a session.

Hover a minimum profit to see the cheapest listing found in that tier and what it would earn. Each Sniper session is also logged in the addon's saved settings file (`WTF/Account/<account>/<realm>/<character>/SavedVariables/ForeverPaulraphDE.lua`), which WoW writes on `/reload` or logout.

The **Limits** tab shows what your own disenchants change: each tier and item with a lowered maximum buyout, before and after, and why. Hover a line for the calculation.

### Selling

The **Sell** tab sells your materials in small stacks. Stop the Sniper, open the tab, and it keeps the prices of what you have up to date. The large tile shows the next stack to post, its price per unit, the posting fee and what you get. Click it, or press the **Sell key**, to post that one stack. Each click posts one stack; nothing is posted or cancelled by itself. **Skip** leaves a material out, and a click on a line in the list picks that material next.

At the same price, the newest listing sells first. So the tab offers a material when you have none listed, when somebody asks less, or when others have joined at your price since your last post. The game does not show the exact order, so this is worked out from the amounts listed.

- **Price**: the same as the lowest, or 1 copper under it. Undercutting happens once, to take the lead: when others match you, new stacks stay at that price, and it only goes lower when somebody asks less. A price under half the usual one is not followed.
- **Low prices**: hold, or also sell, materials at least 5% below their average over up to 14 days. This needs prices from three different days; with ForeverForge Auction installed, its earlier scans count too. Past prices are a guide, not a guarantee.
- **Wait before posting on top of mine**: how long after your last post a new stack is offered when others have joined at your price, while nobody asks less. No wait by default, up to 10 minutes.
- **Time**: 2, 8 or 24 hours. The posting fee comes back when the stack sells, and is lost when it expires or is cancelled.
- **Cancel** offers your listing that is furthest above the lowest price, if that is more than 3%.

Only materials in your bags can be posted, not those in the bank. With **Combine** on, Lesser Eternal Essence is left for combining unless you pick it.

### Disenchanting

Open the **Disenchant** tab, or type `/prde de` anywhere in the game. Items the Sniper bought are queued by themselves, with what you paid. Click the large tile to disenchant the next one, or choose a **Disenchant key** and press it; each press disenchants one item, and the key only does this while the tab is open and you are out of combat. **Skip** leaves an item out for now.

Click an item in the list to add it or leave it out, and right-click it to never disenchant that item. **Other green items** also queues green equipment you did not buy with the Sniper. Soulbound, rare and epic items always need a click. **Only at Salvager** stops you from disenchanting without an [Arcane Salvager](https://www.wowhead.com/forever/item=279985/arcane-salvager) nearby, which would give fewer materials.

**Waiting** counts the items you bought but have not disenchanted, and how many of them are not in your bags yet. The Sniper tab shows the number too. **Forget** stops counting them, for items you sold or kept. It asks first, deletes nothing, and **Undo** brings the count back.

The heading at the bottom says which session you see: **New session - ready**, **Current** or **Older**. A session starts by itself with the first disenchant and ends after 15 minutes without one. Click **New session** to start at zero sooner; the old one is kept under **Older**. It shows the profit on bought items, all materials, and how the results compare with the average (luck). Disenchants cast without the addon are recorded too. Values use the last scanned prices after the Auction House fee.

Coming from Disenchantry: log in once with both addons enabled, so that its results and blacklist are taken over. Then disable it.

### Tracked materials

| Dust | Essences | Shards |
| --- | --- | --- |
| Dream Dust | Lesser Eternal Essence | Small Brilliant Shard |
| Illusion Dust | Greater Eternal Essence | Large Brilliant Shard |

Lesser Eternal Essence is hard to sell in large numbers, but three combine into one Greater. With **Combine** on, beside its price, a Lesser counts as a third of a Greater. Switch it off to count it at its own price. The maximum buyouts, the Sniper and your disenchant results follow at once, so you can compare both; the list always shows the scanned price.

The maximum buyouts also learn from your own disenchants near an Arcane Salvager. A tier with 30 or more is never valued above what it really gave you. An item that gave less than its tier gets a lower maximum: a little from 5 disenchants, because few results are mostly luck, and fully from 60, with at least 15 silver expected profit. No setting leaves less than 10 silver. These are averages: a single item, or an unlucky session, can still lose gold.

### Slash commands

| Command | Action |
| --- | --- |
| `/prde` | Show or hide the dashboard |
| `/prde de` | Open the Disenchant tab, also away from the Auction House |
| `/prde start` | Start market scanning |
| `/prde stop` | Stop market scanning |
| `/prde debug` | Display diagnostic information |

## Understanding the numbers

The maximum buyout is the expected reagent revenue after the Auction House fee, minus your minimum profit for that tier. "No profit" means the tier cannot reach its minimum at current prices. The Sniper picks an item's tier from its item level minus 5, because item level decides the materials; for a few items this differs from the required level. ForeverForge targets can only filter by required level, so check those items yourself there. Disenchanting is probabilistic: individual yields may vary and listed reagent prices do not guarantee successful sales.

Incomplete auction results are marked in orange with `~`. Stale or unavailable prices cannot be used for synchronization. The level 56–60 armor formula remains experimental.

## Privacy & performance

Forever Paulraph DE runs entirely inside the WoW client using native game APIs. Settings and cached prices are stored locally. No credentials, external connections, telemetry or desktop companion are required. The addon respects Auction House query throttling and does not automate purchases, bids, sales or disenchanting.

## Development

<details>
<summary>Architecture, testing and release workflow</summary>

### Architecture

| Module | Responsibility |
| --- | --- |
| `Config.lua` | Reagents, formulas and shared constants |
| `Model.lua` | Calculations, currency formatting and saved settings |
| `Auction.lua` | Native Auction House API adapter |
| `Scanner.lua` | Query scheduling, state transitions and retries |
| `ForeverForge.lua` | Optional integration adapter and target synchronization |
| `Materials.lua` | Reagent price history, sell or hold advice and current value of purchases |
| `Seller.lua` | Prices, place in line, posting and cancelling of reagents |
| `SellView.lua` | Sell tab |
| `LimitsView.lua` | Limits tab |
| `Log.lua` | Saved log of recent Sniper sessions |
| `Watchlist.lua` | High priority items: purchase memory and prices near the limit |
| `WatchView.lua` | High prio tab |
| `KeyBinding.lua` | Keys chosen by the player, for buying and disenchanting |
| `Bags.lua` | Items that can be disenchanted, and which are queued |
| `Disenchanter.lua` | Follows each disenchant from click to loot |
| `DisenchantLog.lua` | Saved disenchant sessions, yields and totals |
| `DisenchantButton.lua` | Secure button that casts Disenchant |
| `DisenchantView.lua` | Disenchant tab |
| `SniperView.lua` | Integration-specific interface |
| `UI.lua` | Dashboard rendering and controls |
| `ForeverPaulraphDE.lua` | Application lifecycle and slash commands |

Modules communicate through WoW's private addon namespace. There are no additional runtime libraries. The optional ForeverForge adapter uses version-checked integration interfaces, including internal interfaces that may change in future ForeverForge releases.

### Testing

From the repository root, using Lua 5.1:

```sh
bash scripts/validate.sh
```

Automated tests use mocked game APIs. Changes should also be tested in-game.

### Releases

- `develop` — ongoing development.
- `master` — stable releases.
- `release/X.Y.Z` — immutable release tags.

Update the TOC version and `CHANGELOG.md`, merge into `master` through a pull request, then create and push an annotated release tag. For example, for a future 1.1.2 release:

```sh
git switch master
git pull --ff-only origin master
git tag -a release/1.1.2 -m "Forever Paulraph DE 1.1.2"
git push origin release/1.1.2
```

The configured release pipeline validates the addon, packages the installable ZIP, creates a GitHub release and submits the package to CurseForge. Monitor publishing in GitHub Actions.

</details>

## Feedback & contributions

Found a bug or have an idea for a new feature? Open an [issue on GitHub](https://github.com/paulraph/wow-paulraph-disenchant/issues). See [CHANGELOG.md](CHANGELOG.md) for release history.

## License

Forever Paulraph DE is licensed under the [MIT License](https://opensource.org/license/mit).

Copyright © 2026 Findaa.

The Disenchant tab was modelled on Disenchantry by x_Raven_x and Rakuga (MIT License).

---

*Forever Paulraph DE is an independent community addon and is not affiliated with Blizzard Entertainment or the ForeverForge developers.*
