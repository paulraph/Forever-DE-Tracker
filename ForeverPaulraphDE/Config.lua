local _, addon = ...

addon.config = {
    auctionFee = 0.05,
    maxMinProfit = 9999,
    maxProfitPercent = 50,
    -- Default minimum profit, as a share of revenue after the AH cut, for tiers without their own percentage or silver amount.
    profitPercent = 7,
    -- No setting can lower the minimum profit below this, in copper.
    minimumProfit = 1000,
    -- Recorded disenchants a tier needs before its own average can lower the expected revenue, and the same for one item.
    -- An item valued by its own record must leave at least recordProfit, in copper.
    recordTier = 30,
    recordItem = 5,
    recordFull = 60, -- disenchants of an item before its own record counts fully; fewer lower its limit in proportion
    recordProfit = 1500,
    maxAge = 90,
    queryInterval = 3,
    queryTimeout = 15,
    timeoutBackoff = 5,
    tickInterval = 0.25,
    sniperQueryInterval = 0.75,
    -- Pause before offering the next listing, so one flick of the mouse wheel cannot buy twice.
    nextListingDelay = 1,
    -- The buy key skips that pause for listings at the same price. Presses closer together than this count as one:
    -- a mouse button can reach the addon through its binding and through the window.
    keyPressGap = 0.1,
    -- Listings loaded longer ago than this are searched again before being offered.
    listingMaxAge = 30,
    -- High priority items: seconds between checks and between repeats of an unchanged price.
    watchInterval = 15,
    watchRepeat = 60,
    -- Items whose details cannot be read are checked again after this many seconds, or when they get cheaper.
    deadEndRepeat = 600,
    -- Watch prices up to this share over the maximum buyout, and items bought at least this often.
    watchMargin = 0.15,
    watchMinBought = 2,
    -- One SearchForItemKeys query accepts at most 100 items; purchases take up to watchFrequent of them.
    watchLimit = 100,
    watchFrequent = 60,
    watchSaved = 300,
    -- A price refresh waits up to this many seconds for an item on offer or queued. Prices stay within model.maxAge().
    refreshGrace = 15,
    -- The game answers a purchase within about a second. An error is matched to one sent this recently.
    purchaseWindow = 10,
    -- A failed purchase keeps its budget this long, in case the error belonged to another one.
    failedHold = 3,
    -- While ForeverForge uses the Auction House the Sniper is paused. It resumes after pauseSettle quiet
    -- seconds, and plays a sound after pauseAlert seconds and then every pauseRepeat.
    pauseSettle = 2,
    pauseAlert = 2,
    pauseRepeat = 30,
    -- The Sniper also pauses when it cannot spend this share of the lowest maximum buyout: listings are
    -- rarely cheaper than that, so it would search for nothing.
    minimumFunds = 0.9,
    budgetSteps = { 10, 25, 50 },
    keyWait = 10, -- seconds to press a key when choosing the buy key
    -- Sell or hold: days of daily averages to keep and to compare with, and days needed before advising.
    priceDaysKept = 30,
    priceDaysUsed = 14,
    adviceMinDays = 3,
    adviceMaxAge = 1800,
    -- Shares above and below the usual price that count as high and low. Most reagents move 3-5% a day.
    adviceHigh = 0.05,
    adviceLow = 0.05,
    -- A price that dropped by more than this two days running is falling: selling beats waiting.
    adviceFalling = 0.03,
    recentDays = 7,
    -- Selling. batch in reagents is the first stack size per reagent.
    sell = {
        hours = {2, 8, 24}, -- the three auction lengths of WoW: Forever, by the game's own number
        maxBatch = 200,
        queryInterval = 1,
        targetAge = 10, -- seconds before the prices of the reagent on offer and the one after it are checked again
        quiet = 6, -- seconds after a click in which only those two are searched, so the next click is not refused
        priceAge = 15, -- nothing is posted at a price older than this
        bookAge = 20, -- the same check for the other reagents
        idleAge = 4, -- and while there is nothing to post
        ownedEvery = 120, -- seconds between two reads of the player's own auctions
        maxCoverWait = 600, -- the longest wait, in seconds, before posting on top of an own stack at the same lowest price
        coverStep = 15,
        answerTime = 8,
        confirmTime = 30, -- seconds to click again when the game asks to confirm a price
        wrongPrice = 0.5, -- a lowest price under this share of the usual one is never followed
        cancelOver = 0.03, -- listings further above the lowest price than this are offered for cancelling
        postsKept = 300,
    },
    disenchant = {
        spell = 13262,
        salvagerAura = 1283701, -- "Boosted Disenchanting", active near an Arcane Salvager
        clickDelay = 0.35, -- seconds between two clicks, so a double click cannot disenchant twice
        -- Seconds within which a cast belongs to the click or item lock before it, and a cast and its loot must follow.
        targetWindow = 2,
        lockWindow = 0.5,
        castWindow = 15,
        lootWindow = 8,
        idle = 900, -- a longer break starts a new session
        sessions = 40,
        entries = 1000,
        -- Purchases older than this can no longer be in the mail, so they are not matched to an item in the bags.
        purchaseDays = 30,
        -- Wands that enchanters make cannot be disenchanted, although their quality and level suggest it.
        impossible = {[11287] = true, [11288] = true, [11289] = true, [11290] = true, [247789] = true, [249144] = true,
            [249234] = true, [249232] = true, [249237] = true, [249385] = true},
        -- Everything disenchanting is known to give, to tell its loot from other loot.
        materials = {[10940] = true, [10938] = true, [10939] = true, [10978] = true, [10998] = true, [11083] = true, [11082] = true,
            [11084] = true, [11134] = true, [11138] = true, [11137] = true, [11135] = true, [11139] = true, [11174] = true, [11177] = true,
            [11176] = true, [11175] = true, [11178] = true, [16202] = true, [14343] = true, [16204] = true, [16203] = true, [14344] = true,
            [20725] = true, [274030] = true},
    },
    -- id is used when the client lacks the named SOUNDKIT entry.
    alertSounds = {
        { key = "whisper", name = "Whisper", kit = "TELL_MESSAGE", id = 3081 },
        { key = "ready", name = "Ready check", kit = "READY_CHECK", id = 8960 },
        { key = "raid", name = "Raid warning", kit = "RAID_WARNING", id = 8959 },
        { key = "coins", name = "Coins", kit = "LOOT_WINDOW_COIN_SOUND", id = 120 },
        { key = "quest", name = "Quest complete", kit = "IG_QUEST_LIST_COMPLETE", id = 878 },
        { key = "abandon", name = "Abandon quest", kit = "IG_QUEST_LOG_ABANDON_QUEST", id = 846 },
        { key = "off", name = "Off" },
    },
    -- Master volume while the Sniper runs with music and ambience muted. 0 changes nothing.
    soundFocusLevels = { 0, 0.25, 0.5, 1 },
    soundPreview = 2,
    -- Default sound per saved setting: an item is ready to buy, a purchase was confirmed, a purchase failed,
    -- the Sniper is paused.
    soundDefaults = { alertSound = "whisper", buySound = "quest", missSound = "abandon", pauseSound = "raid" },
    reagents = {
        { id = 11176, name = "Dream Dust", batch = 10 },
        { id = 16204, name = "Illusion Dust", batch = 10 },
        { id = 16202, name = "Lesser Eternal Essence", batch = 3 },
        { id = 16203, name = "Greater Eternal Essence", batch = 2 },
        { id = 14343, name = "Small Brilliant Shard", batch = 1 },
        { id = 14344, name = "Large Brilliant Shard", batch = 1 },
    },
    -- Reagents that can be combined into a better one, which sells faster. While db.combineEssence is on they are
    -- valued as that share of it instead of at their own price.
    combine = {[16202] = {into = 16203, count = 3}},
    -- Greater Eternal Essence drops 2-3 at required level 56-60, but 1-2 at 51-55. See docs/design/pricing.md.
    -- minProfit: first silver amount for a tier set to Silver, after the AH cut. Yields include the Arcane Salvager bonus.
    formulas = {
        { group = "Armor", level = "46–50", minProfit = 10, yields = { [11176] = 3, [16202] = 0.4554, [14343] = 0.02 } },
        { group = "Armor", level = "51–55", minProfit = 15, yields = { [16204] = 1.5, [16203] = 0.4, [14344] = 0.05 } },
        { group = "Armor", level = "56–60", minProfit = 25, provisional = true, yields = { [16204] = 3, [16203] = 0.6, [14344] = 0.05 } },
        { group = "Weapons", level = "46–50", minProfit = 12, yields = { [16202] = 1.5, [11176] = 0.8, [14343] = 0.05 } },
        { group = "Weapons", level = "51–55", minProfit = 30, yields = { [16203] = 1.5, [16204] = 0.4, [14344] = 0.05 } },
        { group = "Weapons", level = "56–60", minProfit = 45, yields = { [16203] = 2.25, [16204] = 0.8, [14344] = 0.05 } },
    },
}
