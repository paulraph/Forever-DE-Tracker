# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Forever Paulraph DE is a fork of Findaa's Forever DE, a World of Warcraft: Forever addon (Lua 5.1, no libraries, no build step). It scans Auction House prices for six enchanting reagents, derives maximum buyout prices for equipment worth disenchanting, has a built-in "Sniper" that finds such equipment for the player to buy, and a Disenchant tab that disenchants it and records what came out. The addon itself is `ForeverPaulraphDE/`.

## Commands

Run everything from the repository root; tests load modules by relative path.

```sh
bash scripts/validate.sh    # what CI runs: luac5.1 syntax check, TOC file check, tests
lua5.1 tests/run.lua        # all tests (also loads tests/native.lua, tests/watch.lua, tests/disenchant.lua, tests/sell.lua and tests/ui.lua)
lua5.1 tests/native.lua     # Sniper/Session/SniperView tests only
```

Without Lua 5.1 installed, Neovim's LuaJIT runs the tests: `nvim --clean -l tests/run.lua`.

There is no test framework or per-test filter: tests are plain `assert`s in sequential `local function testX()` blocks, and the first failure aborts the run. The files mock WoW globals (`C_AuctionHouse`, `GetTime`, `time`, `CreateFrame`, ...) and share that global state, so order matters. `tests/ui.lua` loads `UI.lua` with mocked widgets, so layout still needs checking in-game; `ForeverPaulraphDE.lua` is not loaded by any test.

## Installing in the game

- When a change to the addon is finished and the tests pass, always propose to install it: copy `ForeverPaulraphDE/*` to `C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/ForeverPaulraphDE`, then compare the folders with `diff -r` (only `LICENSE` is extra there).
- `install.cmd -Local` does this copy; without `-Local` it installs the newest `develop` from GitHub.
- It can be installed while WoW runs. The user then types `/reload`, also when files were added. Never propose closing or restarting the game.

## Architecture

Every file receives the private namespace via `local _, addon = ...` and attaches its module to it. Load order is the TOC order, and modules capture dependencies such as `addon.config` at load time. A new file must be added to `ForeverPaulraphDE.toc`, which also drives release packaging (file names must match `^[A-Za-z]+\.lua$`).

`ForeverPaulraphDE.lua` wires everything together: it creates the objects on `ADDON_LOADED`, runs a 0.25s ticker that calls `scanner:tick()` / `sniper:tick()` and then `ui:render()`, and routes AH events. Views are polled: `render()` re-reads state every tick, and only visible views are rendered. The market is always visible on the left; tabs switch the right pane (Sniper, Session, High prio, Sell, Disenchant, Limits, Export).

**One AH query stream, four possible owners.** The Scanner, the Sniper, the Seller and the external ForeverForge addon must never query at once:
- While `sniper.running`, the main ticker does not tick the scanner. For its periodic price refresh, the Sniper sets `refreshing`, starts the scanner in `once` mode and ticks it itself. Result events go to the scanner during a refresh and to the Sniper otherwise.
- The Seller only works while the Sell tab is visible and nobody else is active (`seller:blocked()`).
- When `foreverForge.busy()`, the scanner stops, the Sniper pauses (`sniper.paused`, session stays open, resumes after `pauseSettle` quiet seconds), and events are ignored.
- `foreverForge.busy()` also covers other addons that register in the global `ForeverPaulraphAuction` table, such as Forever Paulraph Cooking; `foreverForge.register()` adds this addon to it. Cooking only starts when this addon is idle, so the Sniper is refused a start rather than paused by it.
- Both keep a single outstanding request (`scanner.pending`, `sniper.request`), check `auction.ready()` before sending, and discard results that don't match it.

**Pricing.** `Config.lua` holds the reagents and the six formulas (group × level band). `model.threshold()` returns a value plus a state: `ready`, `partial`, `stale`, `missing`, `failed` or `unprofitable` (cannot reach its minimum profit), plus revenue after the AH cut. `db.profitMode[key]` says how a tier sets its minimum profit: `global` (`db.profitPercent` of net revenue), `percent` (its own `db.tierPercent`) or `silver` (its own `db.minProfit`). Exactly one applies; use `model.minimum()`. The values not in use are kept. Yields already include the Arcane Salvager bonus: read `docs/design/pricing.md` before changing the math. The market pane displays `partial` values with `~`, but the Sniper and ForeverForge export must only act on `ready`. Stale age depends on `db.refreshMinutes` (`model.maxAge`). `model.net()` is the lower of the configured yields (`configuredNet()`) and the player's recorded average of the tier, `Sniper:itemLimit()` lowers the cap of items with a bad record of their own, and `config.minimumProfit` is a floor under every setting; none of them may raise a cap. `db.combineEssence` values Lesser Essence as a third of a Greater: use `model.unitValue()` for what a reagent is worth and `model.price()` only for the scanned price. All prices are in copper; budgets are entered in gold.

**Tier of an item.** Item level − 5 decides the band, not the required level: use `model.entryBand()` for found or saved items. A browse by required level can therefore return items of another tier.

**Band keys.** Level bands such as `"46–50"` contain an en dash, not a hyphen. `group .. level` is the key for saved tier filters and price limits, and the same literals are repeated in `Sniper.lua` and `SniperView.lua`.

**Purchases (`Sniper.lua`, `Session.lua`).** The Sniper browses, queues item keys, checks individual listings, and sets one `candidate`. `buy()` revalidates the listing, reserves its cost in the session, and only then calls `PlaceBid`. A purchase counts as spent only when `AUCTION_HOUSE_PURCHASE_COMPLETED` confirms its auction ID, which can arrive after the session has ended. Unconfirmed entries stay in `pending`, reserving budget, until confirmed or reviewed manually after the session ends. `AUCTION_HOUSE_SHOW_ERROR` carries no auction ID, so `purchaseError()` blames the oldest unanswered purchase in `submitted`; after `failedHold` it moves to `session.failed`, which frees its budget but still accepts a late confirmation. A purchase with no answer at all stays in `pending`. `buy()` must only ever be triggered by player input (click or mouse wheel); the addon does not automate purchases.

A found item can be bought from every tab: `SniperView:updateOffer()` runs on each `UI:render()`, and the wheel and buttons only buy `view.offer`, the item last shown, never one that replaced it since. `UI:renderOffer()` shows it in the header on the other tabs.

**Buy key (`BuyKey.lua`).** `KeyBinding.lua` is the shared part for the buy key and the disenchant key. `db.buyKey` is an override binding on a hidden button, set only while `sniper.running` and `db.buyKeyOn` (use `BuyKey.active()`). Bindings cannot change in combat, so `UI:render()` calls `update()` every time, also while the window is hidden. It is player input like a click: never trigger it from code or a timer.

After a purchase, the item's other loaded listings (`sniper.listings`) are offered without a new query, but only after `nextListingDelay`: one wheel flick fires several events and must not buy twice. The buy key (`view.press()`, `buy(true)`) skips that delay for listings with the same name, price and revenue; presses within `keyPressGap` count as one, because a mouse button can arrive through both its binding and the window.

**Out of money.** `checkMoney()` pauses when the budget or bag gold left is below `minimumFunds` of the lowest enabled maximum buyout; `sniper.paused.short` (`"budget"` or `"bags"`) tells this pause from a ForeverForge one, which takes precedence. It first waits for unanswered purchases, which may return their budget. `setBudget()` also changes `db.sessionBudget`, so Continue keeps the raised total.

**Skips.** `session.skipped[identity]` holds the lowest price an item was skipped at. `isSkipped()` hides it at that price or above for the rest of the session, including after Continue.

**Sound focus (`SoundFocus.lua`).** Changes the game's sound CVars while the Sniper runs. The player's values are kept in `db.soundBefore` until restored, on stop, logout or the next login; values the player changed in the meantime are left alone.

**Search rounds.** The Sniper browses one tier per query (`nextTier()`), sorted by price, so one page usually covers everything within that tier's cap. `queued` remembers the price and tier each queued item was accepted for, so `outdated()` can drop it without a query. `deadEnds` holds items whose details could not be read and that had no offer. A `sweeps` count in the log (version 2 and later) is one round over all enabled tiers.

**High priority items (`Watchlist.lua`).** `db.watch` stores confirmed purchases across sessions; `live` holds prices seen this session and is not saved. Every `watchInterval` the Sniper spends one regular query slot on them: a `SearchForItemKeys` batch, or a single item search when the batch is unavailable or went unanswered twice in a row. A batch replaces the browse results, so it waits (up to `watchRepeat`) for remaining pages.

**Session log (`Log.lua`).** `db.sniperLog` keeps the last 20 Sniper sessions (settings, reagent prices, caps, price floors per tier, offers with outcomes, query times) for tuning. Pass a result to `clearCandidate()` whenever an offer ends, or the log loses its outcome.

**Disenchanting.** Independent of the Auction House and the Sniper; it has its own event frame in `ForeverPaulraphDE.lua`. `/prde de` opens it anywhere, and the window stays open on this tab when the Auction House closes.
- `Bags.lua` lists what can be disenchanted. Only items matched to a Sniper purchase are queued by themselves; other green items need `db.disenchant.others` or a click, soulbound, rare and epic ones always a click. Disenchanting cannot be undone: keep it that way.
- `Disenchanter.lua` follows a cast from `UNIT_SPELLCAST_SENT` to its loot, by cast id. The item comes from the click, or from `ITEM_LOCK_CHANGED` when it was cast without the addon's button. Loot may arrive before the success event. Nothing is dropped: an unknown item or unreadable loot is still recorded, but kept out of yields and profit.
- `DisenchantLog.lua` saves `db.disenchant`: sessions (closed by `idle` seconds without a disenchant), lifetime results per item and per tier (with and without the Salvager apart), and totals. `purchase()` links a result to the latest matching purchase and marks it with `entry.disenchanted`; `auction` in the log is that purchase's id. `waiting()` counts purchases without that mark since `waitingFrom`; older ones went through Disenchantry and were never marked. Results are valued at the last scanned prices. `import()` takes over Disenchantry's results once, into items and tiers only.
- `DisenchantButton.lua` is the only secure frame. It is a child of `UIParent` laid over the tile, because inside the window it would make the window protected in combat. `DisenchantView:update()` runs on every `UI:render()`, also while hidden, to arm it or put it away.

**Sell or hold (`Materials.lua`).** `db.priceDays[id][day]` keeps daily averages of complete reagent scans (UTC days). `advice()` compares the last price with them. Recorded purchase revenue is never changed; `worth()` revalues purchases at the last scanned prices. Missing days are filled from ForeverForge through `foreverForge.dailyPrices()`, which is read-only and checks the data shape instead of the version.

**Selling (`Seller.lua`, `SellView.lua`).** Searches prices by itself while the tab is visible, but `post()`, `confirm()` and `cancel()` must only ever be triggered by a click or key press, one stack each. `post(shown)` refuses anything other than what was on screen, and prices older than `priceAge`.
- At the same price the newest listing sells first, and the game merges equal prices into one row. `db.sell.last[id].others` remembers how much others had listed at that price; more than that now means somebody is in front (`position()`).
- While the player is clicking (`quiet`), only the reagent on offer, the one after it and sold ones (`notice()`) are searched: any other query makes the next click fail. With nothing on offer, everything is checked every `idleAge`.
- `price()` undercuts once: not at a price where the player has a stack or already led to (`db.sell.last[id].led`), or it would go down each time others match. Lengths are 2, 8 and 24 hours on Forever, sent as 1, 2 and 3.
- Answers arrive as events; `onEvent()` returns whether the event was its own, so `AUCTION_HOUSE_SHOW_ERROR` still reaches the Sniper.

**Limits tab (`LimitsView.lua`).** Displays `model.adjustments()`, which shares `itemCap()`, `net()` and `minimum()` with the Sniper. Keep any new rule that changes a cap in those, so that the tab cannot differ from what is applied.

**Clocks.** `time()` is for saved data (price age, sessions); `GetTime()` is for in-session scheduling and timeouts.

**Saved data.** `ForeverPaulraphDEDB` is per character. `model.initialize()` validates and defaults settings, and `Session.new()` migrates session data, so new saved fields need to tolerate old or malformed data.

**ForeverForge export (`ForeverForge.lua`, `ExportView.lua`).** This optional integration uses ForeverForge internals and is gated to exactly version 2.16.2; the Export tab only exists when `detect()` succeeds. `busy()` is not version-gated: it must keep protecting the shared query stream on any version. Targets it creates carry a `foreverPaulraphDEManagedTarget` marker and are always disabled. Sync replaces only marked targets and must never touch the user's own.

The README's architecture table predates the built-in Sniper: it omits `Session.lua`, `Sniper.lua`, `SessionView.lua` and `ExportView.lua`, and `SniperView.lua` is now the native Sniper tab rather than the ForeverForge one.

## Releases

Work happens on `develop`; `master` holds stable releases and is updated by pull request. To release, set `## Version` in `ForeverPaulraphDE/ForeverPaulraphDE.toc`, add a matching `## X.Y.Z` section to `CHANGELOG.md`, merge to `master`, then push an annotated `release/X.Y.Z` tag from there. The tag triggers publishing to GitHub Releases and CurseForge. The workflow fails if the tag and TOC version differ, the changelog section is empty, or the commit is not on `master`.

## Agent skills

### Issue tracker

Issues and specs live as local markdown files under `.scratch/<feature-slug>/`, which is gitignored. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default roles: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
