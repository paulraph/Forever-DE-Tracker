# Changelog

## Unreleased

- Start a new disenchant session with a **New session** button, and always show whether the next disenchant starts a new session or adds to the current one. The tab opens on that session instead of an old one.
- Ask before the waiting count is reset, and allow undoing it. The button is now called **Forget** instead of Clear.
- Buy several listings of an item at the same price without a pause: with the buy key, the next one is ready at once. Each press still buys one. Scrolling and clicking keep the one-second pause, so a flick of the wheel cannot buy twice.
- Turn the Sell tab into a tool that sells materials in small stacks. It offers the next stack with its price and posting fee, and posts it on a click or a **Sell key**. At the same price the newest listing sells first, so it offers another stack when others have joined in front of yours. Choose the lowest price or 1 copper less, the stack size per material and the listing time, and cancel undercut listings one per click.
- Add a Limits tab: every tier and item whose maximum buyout your own results lower, with the maximum before and after. Hover a line for the calculation.
- Never value a tier above what your own disenchants returned. Once 30 are recorded with the Salvager, the lower of the usual yields and your average sets the maximum buyout. Hover a minimum profit to see when yours is used.
- Lower the maximum buyout of items whose own disenchants returned less than their tier: a little from 5 disenchants, fully from 60, where it leaves at least 15 silver expected profit. Items that keep returning very little are in effect no longer bought.
- Keep at least 10 silver expected profit, whatever a tier's setting.
- Add a **Combine** switch beside Lesser Eternal Essence. On (default), a Lesser counts as a third of a Greater Eternal Essence; off, at its own price. It applies to maximum buyouts, the Sniper, the ForeverForge export and disenchant results. Before, only armor 46–50 counted it as Greater.
- Find the game on any drive in the Windows install script: first in the usual folders, such as `E:\Blizzard\World of Warcraft`, then by searching the drives.
- Open the window only with `/prde`. To open it by itself at the Auction House, as before, switch on **Open with AH** at the bottom left.
- Share the Auction House with Forever Paulraph Cooking: neither addon searches or buys while the other one does.
- Add a Disenchant tab, which replaces Disenchantry for disenchanting. It lists the equipment in your bags and disenchants the next item on a click or a key of your choice. Type `/prde de` to open it anywhere.
- Queue only items the Sniper bought. Other green items can be switched on; soulbound, rare and epic items always need a click. Right-click an item to never disenchant it.
- Show how many purchases still wait to be disenchanted, in the Sniper tab and, split into bags and mail, in the Disenchant tab.
- Hold back disenchanting while no Arcane Salvager is nearby, unless switched off.
- Record every disenchant, also when cast without the addon: item, materials, what you paid and whether the Salvager was active. See profit, materials and luck per session and in total.
- Take over the results and blacklist saved by Disenchantry, once, if it is enabled at the first login.
- Rename the fork to Forever Paulraph DE, with its own folder, saved settings, ForeverForge targets and `/prde` command, so it does not overwrite the original Forever DE. Settings from the original are not imported.
- Show market values and maximum buyouts beside the Sniper in one wider window; tabs now switch only the right side.
- Play a sound when an item is ready to buy. Choose Whisper (default), Ready check, Raid warning, Coins, Quest complete, Abandon quest or Off in the Sniper; the choice is saved.
- Replace the profit buffer with a minimum profit after the Auction House fee: a global percentage (7% by default), which each tier can replace with its own percentage or silver amount. The previous buffer setting is not carried over.
- Show each tier's minimum both as a percentage and in silver, with the value not in use locked, and a bar comparing your profit with the most you would pay. A tier's own values are kept when switching. Silver amounts start at 10 / 15 / 25 for armor and 12 / 30 / 45 for weapons.
- Show "No profit" for tiers that cannot reach their minimum, and leave them out of Sniper and ForeverForge targets.
- Correct the Greater Eternal Essence yield at required level 56–60 (2–3 per disenchant, not 1–3). Maximum buyouts for armor and weapons in that band rise.
- Show the equipment tier of a found item beside its profit. Hover a minimum profit to see what the cheapest listing in the last search would earn.
- Add a Sell tab: for each reagent, how many you have, its usual price over up to 14 days and whether to sell now or hold. Also shows what the last 7 days of purchases are worth at current prices.
- Show each session's profit at the last scanned prices beside the profit expected when buying.
- Stop searching while ForeverForge Auction is active in any version, not only 2.16.2. The Export tab still requires 2.16.2.
- Save a log of the last 20 Sniper sessions with the character's settings: prices, cheapest listings per tier, offers and their outcome, and query times.
- Add a High prio tab: items bought at least twice (remembered across sessions) and items seen this session up to 15% over their maximum buyout. The Sniper checks them about every 15 seconds within its normal query rate.
- Show the profit of a found item in large green text, and track the profit of all found and bought items per session.
- Offer the next eligible listing of an item after a purchase, without another search. Skip drops all of that item's listings.
- Search each enabled tier separately, cheapest first, and stop once prices pass that tier's maximum buyout. A full round now needs far fewer pages.
- Check items the game cannot identify once, then again only when they get cheaper or after 10 minutes.
- Play a sound when a purchase is confirmed and another when it fails, each chosen separately from the sound for a found item.
- Remember skipped items for the rest of the session. They are only offered again when they get cheaper.
- Pause the Sniper while ForeverForge Auction is active instead of ending the session, with a clear notice and a repeating sound. It resumes by itself.
- Pause the Sniper when the budget or bag gold left cannot buy anything worth searching for, and ask for more. Add 10, 25 or 50 gold or type a new total to go on with the same session. It no longer ends when the budget is used up.
- Show a found item beside the title on every tab, with its profit, and buy it by scrolling or clicking without returning to the Sniper tab. Scrolling over a minimum profit box now buys too while the Sniper runs.
- Add a buy key: choose a key or mouse button in the Sniper that buys the found item from anywhere in the game. It only works while the Sniper runs; its normal action returns afterwards. Switch it off to use the key normally during a session.
- Flash the game's taskbar icon when an item is found or the Sniper is paused, and keep the game's sound on in the background while the Sniper runs.
- Show the found item in the Sniper tab as one large tile that buys it when clicked, with Skip beside it. The tile turns orange while the Sniper is paused, and the buttons to add gold appear below it.
- Continue the last session instead of starting a new one, keeping its purchases and counting them towards the budget.
- End the Sniper session when the addon window is closed.
- Add Sound focus: mute music and ambience and raise the volume while the Sniper runs, then restore your own sound settings. Off by default.
- Return the budget of a failed purchase after a few seconds instead of holding it until you review it, and search the item again. A late confirmation still counts.
- Choose an item's tier by its item level, which decides the materials, instead of its required level. Items such as Unerring Purpose were valued a tier too high. Past purchases are revalued in the Session and Sell tabs.
- Let an item already found finish before a price refresh, for up to 15 seconds, instead of dropping it without an alert.
- Drop queued items that no longer fit after the minimum profit or reagent prices change.
- Shorten the Sniper's price refresh and keep its queue, instead of starting the search again.

## 1.2.5

- Remove the permanent equipment-filter hint; show a five-second confirmation in the section header when filters change during an active Sniper session.

- Allow mouse-wheel up or down anywhere over the addon window while the Sniper tab is visible to submit one player-initiated purchase when an opportunity is ready; retain click purchasing.

- Align Sniper limits and equipment filters with the dashboard palette; add collapsible sections and consistent square checkboxes; emphasize Start, Stop and Buy controls.

- Keep Sniper sessions running when item metadata or auction results are temporarily unavailable; skip unreadable listings and retry interrupted searches.
- Separate market profitability from available bag gold and session budget. Validate the actual auction buyout before displaying or purchasing an opportunity.
- Add six persistent equipment-tier checkboxes in Sniper, with independent armor and weapon selection for required levels 46–50, 51–55 and 56–60.
- Apply equipment filters immediately without ending the active session; prevent purchases from disabled tiers.
- Show separate bag gold and session budget rejection counts.

## 1.2.2

- Continue sniping after unconfirmed purchase requests; reserve their costs and review them individually after the session ends.
- Persist unresolved requests per session, match late confirmations by auction ID, and prevent repeat submissions.

## 1.2.1

- Keep the active session and its remaining budget while reviewing an uncertain purchase; resume automatically after reconciliation. Add direct navigation from Sniper to purchase review.

- Clarify pending purchases in Sniper and Session, display the item and cost, show a countdown before manual review, and explain how to record or clear a purchase.

- Allow direct entry of the profit buffer (whole percentages from 0 to 50), with mouse-wheel adjustment and existing plus/minus controls.
- Reject invalid entries, preserve the last valid buffer, and clear the displayed sniper opportunity when the buffer changes.

## 1.2.0

- Move navigation to the top: Market, Sniper, Session and optional Export.
- Add native equipment browse and single-item search with manual purchase confirmation.
- Add session budgets, confirmed purchase records, expected returns and ROI.
- Automatically start and end buying sessions with the native Sniper. Merge adjacent completed sessions from history.
- Automatically pause equipment searches for a single reagent refresh cycle at a configurable interval (default two minutes), then resume the same session.
- Reuse the Market status panel styling in Sniper, with a reagent refresh progress bar.
- Move session budget and refresh settings into Sniper, display the refresh countdown, and disable conflicting controls during scans.
- Preserve the existing optional ForeverForge export.
- Improve native sniper browse handling, cached search refresh and scan diagnostics.
- Fix rejection of grouped non-stackable equipment listings; use sample links when available.
- Shorten the native query interval to 750ms while retaining AH throttling, rank browse candidates and report rejection reasons and timing.
- Add a manual Refresh control with mouse-wheel support; include experimental 56–60 armor with a warning.
- Keep native Sniper independent of optional ForeverForge; explain pending purchases and allow manual reconciliation from Session.
- Development candidate: in-game API and layout testing pending.

## 1.1.1

- Refined native UI colors, hover states, active tabs and tab-specific window height. No new assets.
- Positioned scan controls below the status bar and grouped buffer and zoom controls in one row.

## 1.1.0

- Added optional ForeverForge Snipe Fill tab for ForeverForge Auction 2.16.2.
- Explicitly synchronize disabled fixed-price targets using fresh complete reagent prices.
- Preserve manual targets and enforce target capacity.
- Stop Forever DE scanning while ForeverForge sniper or purchase activity is detected.
- Experimental armor rules remain opt-in.
- Show the number of saved managed targets, available capacity, and actionable price validation messages.

## 1.0.3

- Encapsulated scanner presentation state and simplified scan modes.
- Removed positional formula grouping and duplicate version metadata.
- Mark incomplete auction results and dependent estimates as provisional.
- Consolidated CI validation and added author metadata.
- Expanded regression coverage.

## 1.0.2

- Split the monolithic addon into configuration, model, auction adapter, scanner, UI and entry point.
- Preserved formulas, query arguments, layout and saved-variable format.
- Added mocked scanner and calculation regression tests.
- Preserve last known price after unsuccessful scans; block dependent estimates on failed data.
- Continue scanning after individual query or result errors.
- Added validation and tag-triggered release workflows.

## 1.0.1

- Added loading animations, scan progress and per-reagent retry controls.
