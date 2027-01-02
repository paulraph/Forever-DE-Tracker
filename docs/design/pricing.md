# Pricing math

How the addon decides the most you should pay for an item to disenchant. The code is `Config.lua` (yields, fee), `model.threshold()` in `Model.lua`, and `Sniper:limits()` in `Sniper.lua`. All amounts are in copper.

**Two rules for any change here:** revenue is always net of the 5% Auction House cut, and the yields already include the Arcane Salvager bonus. Apply each exactly once.

## Formula

```
gross  = sum of (expected quantity × reagent unit price)
net    = gross × (1 − 0.05)          AH cut on selling the reagents
profit = net × global percentage / 100   tier on Global
         net × tier percentage / 100     tier on %
         tier amount in silver × 100     tier on Silver
cap    = net − profit                maximum buyout

net is the lower of this and the recorded average, and profit is at least 10 silver: see "Own record".
```

- The cut applies to the sale of the reagents. The buyer pays no cut on the equipment, so nothing is deducted from the buyout.
- `db.profitMode[group .. level]` picks one of the three. Percentages (`db.profitPercent`, `db.tierPercent`, 0–50, default 7) are a share of net revenue, not a return on cost. The amount kept is an average, after the cut.
- If the cap falls below 1 copper, the state is `unprofitable` and there is no cap. The Sniper ignores that tier and the ForeverForge export creates no target for it (and removes its previous managed one).
- The reagent price is the lowest unit buyout seen in the scan, regardless of how many units are listed at it.
- `model.threshold()` also returns net revenue, which the Sniper records as the expected return.

## Yields

Bands are **required** level. Uncommon items usually have an item level 5 higher, so band 46–50 corresponds to item level 51–55 in the usual disenchant tables.

Item level decides the materials, and a few items break the usual difference. Unerring Purpose has item level 56 *and* required level 56: it disenchants like band 51–55 (it gave single Illusion Dusts, impossible at 56–60). So the Sniper takes the band from item level − 5 (`model.disenchantLevel()`, `model.entryBand()`). Auction House searches and ForeverForge targets can only filter by required level: the Sniper corrects each result, the export cannot.

Expected quantity is `chance × average stack`. The table compares the values in `Config.lua` with this model:

- Armor: 75% dust, 20% essence, 5% shard. Weapons: 20% dust, 75% essence, 5% shard.
- Average stack is the midpoint of the base range, **plus 0.5 for the Arcane Salvager** on dust and essence. Shards get no bonus.

| Band | Material | Base stack | Average with Salvager | Armor (model / config) | Weapons (model / config) |
| --- | --- | --- | --- | --- | --- |
| 46–50 | Dream Dust | 2–5 | 4 | 3 / 3 | 0.8 / 0.8 |
| 46–50 | Lesser Eternal Essence | 1–2 | 2 | 0.4 / 0.4554 (see below) | 1.5 / 1.5 |
| 46–50 | Small Brilliant Shard | 1 | 1 | 0.05 / 0.02 | 0.05 / 0.05 |
| 51–55 | Illusion Dust | 1–2 | 2 | 1.5 / 1.5 | 0.4 / 0.4 |
| 51–55 | Greater Eternal Essence | 1–2 | 2 | 0.4 / 0.4 | 1.5 / 1.5 |
| 51–55 | Large Brilliant Shard | 1 | 1 | 0.05 / 0.05 | 0.05 / 0.05 |
| 56–60 | Illusion Dust | 2–5 | 4 | 3 / 3 | 0.8 / 0.8 |
| 56–60 | Greater Eternal Essence | 2–3 | 3 | 0.6 / 0.6 | 2.25 / 2.25 |
| 56–60 | Large Brilliant Shard | 1 | 1 | 0.05 / 0.05 | 0.05 / 0.05 |

Armor 46–50 is the exception: its implied split is 75 / 23 / 2. The essence yield 0.4554 comes from the original `0.23 * 2 * 0.33` of a Greater, times 3.

## Own record

The configured yields are never trusted above the player's own results (`db.disenchant`, with the Salvager only):

- **Tier:** with `recordTier` (30) disenchants, `model.net()` is the lower of `model.configuredNet()` and `model.tierRecord()`. It is revalued at current prices and applies to caps, the export, and the averages results are compared with.
- **Item:** from `recordItem` (5) disenchants, an item whose own average is below its tier moves from the tier's limit towards its own, by `count / recordFull` (60). Its own limit keeps at least `recordProfit` (15 silver). `model.itemCap()` does this for the Sniper and the Limits tab. A ForeverForge target covers a whole tier.
- **Floor:** `minimumProfit` (10 silver) is the least any setting can leave.

A good record never raises a cap. This makes every purchase profitable on average by both sources. It cannot rule out a losing session: 75% of armor gives only dust, which alone is worth less than most items cost.

**The item rule is a choice for caution, not a proven gain.** On 1 January 2027, essence rates differed between items of a tier no more than chance (chi-square 23.5 on 32 degrees of freedom for armor 46–50, 28.2 on 27 for 51–55). Items with a below-average record returned 97% of average afterwards, the others 104%. Replaying 280 disenchants of 31 December and 1 January with only earlier records: the tier rule and floor alone kept 217 for +33.7g, with the item rule at 5 kept 168 for +32.9g; unrestricted they made +44.9g on 504g. An item it blocks is no longer bought, so its record hardly changes.

It became gradual after a session in which 20 Runecloth Headbands, about one unlucky batch in eight, dropped from 147s to 103s at once. Replaying 1,006 recorded disenchants at the prices of 1 January 2027:

| Item rule | Kept | Profit | What the refused items really made |
| --- | --- | --- | --- |
| None | 1,006 | +202.6g on 1,341g | |
| Full at once (before) | 812 | +174.4g on 1,106g | +28.3g |
| Full at 30 | 829 | +179.9g on 1,127g | +22.7g |
| **Full at 60** | 841 | +181.3g on 1,141g | +21.3g |
| Full at 100 | 848 | +176.6g on 1,150g | +26.0g |

The differences between the strengths are within luck. Without an item rule the total would have been highest.

## Lesser Eternal Essence

Lesser sells slowly in large numbers, while three combine into one Greater, which sells fast. `db.combineEssence` (on by default, the **Combine** switch beside its price) decides its value:

- **On:** a third of the Greater price. The age and state of the Greater price count, not those of the Lesser price.
- **Off:** its own scanned price.

`config.combine` lists the pair and `model.unitValue()` applies it, for maximum buyouts and disenchant results alike, so both always use the same value. Use `model.price()` only to show or record the scanned price itself. Yields are always written in Lesser. Results are revalued when the switch changes; the expected return recorded with a purchase is not.

## What is known and what is inferred

- **Known:** the values in `Config.lua`, and that the upstream README says they assume the Arcane Salvager.
- **Published:** base stack sizes by required level for Forever, and the approximate dust / essence split, from [wow-professions](https://www.wow-professions.com/forever/disenchanting-guide). It gives shards as 3–5%. It lists Greater Eternal Essence at 56–60 as 1–3, which the recorded results below contradict.
- **Checked:** the +0.5 bonus and the 2–3 essence stack, see below. The [item tooltip](https://www.wowhead.com/forever/item=279985/arcane-salvager) gives no number.
- **Provisional:** armor 56–60 is marked `provisional` in the config.

Still thin: weapons in every band (13 disenchants in total), and armor at 56–60 with the Salvager active (39).

## Recorded disenchants (checked 25 December 2026)

With the Salvager active, recorded by ForeverForge Auction on the maintainer's account:

| Armor band | Disenchants | Dust | Essence | Shard | Expected quantities (recorded / config) |
| --- | --- | --- | --- | --- | --- |
| 46–50 | 469 | 77%, avg 3.98 | 19%, avg 2.11 Lesser | 3.6% | dust 3.07 / 3, Lesser 0.41 / 0.455, shard 0.036 / 0.02 |
| 51–55 | 277 | 75%, avg 1.92 | 21%, avg 2.12 Greater | 3.6% | dust 1.44 / 1.5, Greater 0.45 / 0.4, shard 0.036 / 0.05 |
| 56–60 | 39 | 77%, avg 3.97 | 23%, avg 2.89 Greater | 0% | dust 3.05 / 3, Greater 0.67 / 0.6, shard 0 / 0.05 |

Net revenue from the recorded armor 46–50 quantities is within 1% of the config. For armor 51–55 it is about 7% higher, which is within the sampling error of 59 essence drops, so the config was left alone. Armor 56–60 is mostly one item, Runecloth Shoulders; its stack sizes match the config, and 9 essence drops are too few to change the rate.

At 56–60, the data shipped with Mastercraft (118 armor disenchants without the Salvager) gives Greater Eternal Essence 22% of the time, 2–3 each, average 2.65. Disenchantry's table also says 2–3. The config assumed 1–3 until this was corrected.

The addon now keeps its own record (`db.disenchant.tiers`), which began with 869 results taken over from Disenchantry. `improve-sniper`'s `evidence.lua` compares it with the config.

## Sample numbers

At the sample prices in `tests/run.lua` (Dream Dust 29s, Illusion Dust 18s, Lesser Essence 1g40s (switch off), Greater Essence 4g14s, Small Shard 1g44s, Large Shard 2g71s), in silver. These are test prices, not current market prices.

| Tier | Net revenue | Net without Salvager | Profit at 5% | Profit at 8% | ROI at a flat 15s |
| --- | --- | --- | --- | --- | --- |
| Armor 46–50 | 145.1 | 119.1 | 7.3 | 11.6 | 11.5% |
| Armor 51–55 | 195.8 | 150.1 | 9.8 | 15.7 | 8.3% |
| Armor 56–60 | 300.1 | 254.4 | 15.0 | 24.0 | 5.3% |
| Weapons 46–50 | 228.4 | 175.8 | 11.4 | 18.3 | 7.0% |
| Weapons 51–55 | 609.7 | 460.5 | 30.5 | 48.8 | 2.5% |
| Weapons 56–60 | 911.4 | 762.3 | 45.6 | 72.9 | 1.7% |

- One percentage demands about six times more silver from the top tier than from the bottom one.
- If the +0.5 model is right, the Salvager is worth 15–24% of net revenue. Without it, buying at a 5–8% margin loses money.

## Not modelled

- Variance. The cap is an average; a single disenchant can return far less than the item cost.
- Reagent prices dropping, or being undercut, before the materials sell.
- Auction deposits lost on unsold listings.

## Percentage or silver

One percentage follows reagent prices without upkeep, but as the sample table shows, it asks little silver of the cheap tiers and a lot of the expensive ones. That is why each tier can have its own percentage or amount. They are never combined: an earlier version applied the higher of both, which was hard to follow.

The first silver amounts are in `Config.lua` (`minProfit`): about 7–10% of net revenue at real prices. That leaves room for reagent prices to fall before the materials sell: recorded purchases show the armor 51–55 materials moving between 153s and 174s within a few days. About 3% (4 / 5 / 8 and 6 / 14 / 20) is the bare minimum; it finds more items, but a 3% price drop removes the profit. `model.initialize()` replaces earlier defaults that were never edited (`db.minProfitVersion`).

A full Auction House scan on 25 December 2026, compared with reagent prices an hour later (silver):

| Tier | Net revenue | Cheapest listing | 5% of variants are at or below | Default minimum |
| --- | --- | --- | --- | --- |
| Armor 46–50 | 113.3 | 104 | 107 | 10 |
| Armor 51–55 | 153.1 | 145 | 154 | 15 |
| Armor 56–60 | 239.5 | 231 | 245 | 25 |
| Weapons 46–50 | 174.3 | 200 | 205 | 12 |
| Weapons 51–55 | 448.6 | 411 | 443 | 30 |
| Weapons 56–60 | 672.2 | 621 | 685 | 45 |

Listings sit close to break-even in most tiers, so a high minimum finds nothing except new, underpriced listings. No setting makes a tier profitable while its cheapest listing costs more than its net revenue.

A flat amount becomes a thinner margin as reagent prices rise; the percentage does not. The old `db.buffer` value is discarded on load. A `db.profitFloor` above 0 from an unreleased version becomes the percentage.
