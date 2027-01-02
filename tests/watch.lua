-- Sniper query savings, consecutive listings, high priority items and reported profit.
local addon = {}
for _, name in ipairs({"Config", "Model", "Auction", "Scanner", "ForeverForge", "Session", "Watchlist", "Log", "Materials", "SoundFocus", "Sniper", "WatchView", "LimitsView"}) do
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
addon.foreverForge = {busy = function() return false end}
unpack = unpack or table.unpack
local config = addon.config
local clock, money = 100, 1e9
GetTime = function() return clock end
time = function() return 1000 + clock end
GetMoney = function() return money end
Enum = {AuctionHouseSortOrder = {Price = 0, Name = 1}, AuctionHouseFilter = {UncommonQuality = 8}}
-- Item IDs are names here: every item is a level 53 weapon.
GetItemInfo = function(item) return "Sword " .. tostring(item), nil, 2, 58, 53, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 0, 2 end
C_Item = nil
local sent, rows, listings, full, bids
local function setup(saved)
    sent, rows, listings, full, bids = {}, {}, {}, true, 0
    local function send(kind) return function(argument) sent[#sent + 1] = {kind = kind, argument = argument} end end
    C_AuctionHouse = {
        IsThrottledMessageSystemReady = function() return true end,
        MakeItemKey = function(id) return {itemID = id} end,
        GetItemKeySampleLink = function(key) return "item:" .. key.itemID end,
        SendBrowseQuery = send("browse"), RequestMoreBrowseResults = send("more"),
        SendSearchQuery = send("item"), SearchForItemKeys = send("watch"),
        GetBrowseResults = function() return rows end,
        HasFullBrowseResults = function() return full end,
        GetNumItemSearchResults = function() return #listings end,
        GetItemSearchResultInfo = function(_, i) return listings[i] end,
        PlaceBid = function() bids = bids + 1 end,
    }
    local db = addon.model.initialize(saved or {})
    for _, formula in ipairs(config.formulas) do db.profitMode[formula.group .. formula.level] = "silver" end
    for _, reagent in ipairs(config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    local market = addon.Scanner.new(db)
    market:setAuctionOpen(true)
    local session = addon.Session.new(db)
    return addon.Sniper.new(market, session), session, db, market
end
local function step(sniper, seconds) clock = clock + (seconds or 1); sniper:tick(); return sent[#sent] end
local function browsed(sniper) sniper:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
local function row(id, price) return {itemKey = {itemID = id}, minPrice = price} end
local function listing(id, price) return {auctionID = id, buyoutAmount = price} end

local function testBrowseSavings()
    local sniper = setup()
    sniper:start()
    local cap = sniper:limits()["Weapons51–55"].cap
    for _, formula in ipairs(config.formulas) do
        sniper:setTier(formula.group, formula.level, formula.group == "Weapons" and formula.level == "51–55")
    end
    -- Only the enabled class and levels are requested.
    local query = step(sniper).argument
    assert(#query.itemClassFilters == 1 and query.itemClassFilters[1].classID == 2 and query.minLevel == 51 and query.maxLevel == 55)
    -- More pages load while prices stay within the limit, and stop once they pass it.
    full = false
    rows = {row(1, cap - 10), row(2, cap)}
    browsed(sniper)
    assert(sniper.moreBrowse and #sniper.keys == 2)
    rows = {row(1, cap - 10), row(2, cap), row(3, cap + 1)}
    sniper.request = {kind = "browse", at = clock}
    browsed(sniper)
    assert(not sniper.moreBrowse and #sniper.keys == 2)
    -- Unsorted results do not prove that later pages are too expensive.
    rows = {row(4, cap + 5), row(5, 10), row(6, cap + 1)}
    sniper.request = {kind = "browse", at = clock}
    browsed(sniper)
    assert(sniper.moreBrowse)
end

-- An item's own disenchants can lower its limit, never raise it.
local function testItemRecords()
    local sniper, session, db = setup()
    local tier = sniper:limits()["Weapons51–55"]
    local _, _, _, itemLevel = GetItemInfo("item:1")
    local function recorded(id, count, each)
        db.disenchant.items[id .. ":2:" .. itemLevel .. ":2:salvager"] = {count = count, materials = {[16204] = {total = count * each}}}
    end
    db.disenchant = {items = {}}
    local full = config.recordFull
    recorded(1, full, 1); recorded(2, 4, 0.1); recorded(3, full, 50); recorded(4, 2 * full, 0.1)
    local net = 9500
    local limit = sniper:valuation("item:1")
    assert(limit.revenue == net and limit.cap == net - math.max(config.recordProfit, db.minProfit["Weapons51–55"] * 100) and limit.cap < tier.cap)
    assert(sniper:valuation("item:2").cap == tier.cap and sniper:valuation("item:3").cap == tier.cap and sniper:valuation("item:3").revenue == tier.revenue)
    assert(sniper:valuation("item:4").cap == 1) -- hardly returns anything
    -- Few disenchants lower it a little, more of them further.
    local previous = tier
    for _, count in ipairs({5, 20, 40}) do
        recorded(5, count, 1)
        local some = sniper:valuation("item:5")
        assert(some.cap < previous.cap and some.cap > limit.cap and some.revenue < previous.revenue and some.revenue > net)
        assert(math.abs(some.cap - (tier.cap - count / full * (tier.cap - limit.cap))) <= 1)
        previous = some
    end
    -- The same price buys another item, but not this one.
    assert(session:start(1000))
    assert(not sniper:entry({itemID = 1}, listing(11, limit.cap + 1)) and sniper:entry({itemID = 2}, listing(12, limit.cap + 1)))
    assert(sniper:entry({itemID = 1}, listing(13, limit.cap)).revenue == net)
    session:finish()
    -- Searches leave it out and count it once.
    sniper:start()
    sniper.watchAt = math.huge
    sniper.round = {config.formulas[5]}
    step(sniper)
    rows = {row(1, limit.cap + 1), row(2, limit.cap + 1)}
    browsed(sniper)
    assert(#sniper.keys == 1 and sniper.keys[1].itemID == 2 and sniper.log.current.counts.refusedByRecord == 1)
end

-- The Limits tab shows exactly what the Sniper applies.
local function testLimitsView()
    local sniper, _, db = setup()
    local _, _, _, itemLevel = GetItemInfo("item:1")
    local function control()
        return setmetatable({SetText = function(self, value) self.value = value end, SetEnabled = function(self, value) self.enabled = value end,
            SetScript = function(self, name, callback) self[name] = callback end}, {__index = function() return function() end end})
    end
    local widgets = {text = control, panel = function() end, button = function(_, _, _, _, _, click) local b = control(); b.click = click; return b end}
    local view = addon.LimitsView.new(control(), db, widgets, setmetatable({}, {__index = function() return {1} end}))
    db.disenchant = nil
    view:render()
    assert(view.itemsLabel.value:find("None", 1, true) and view.items[1].name.value == "")
    local key, usual = "Weapons51–55", sniper:limits()["Weapons51–55"]
    db.disenchant = {items = {broken = 1, ["9:2:x"] = {}}, tiers = {[key] = {salvager = {count = 30, materials = {[16204] = {total = 30 * 1.6}}}}}}
    local lowered = sniper:limits()[key]
    assert(lowered and lowered.cap < usual.cap)
    for id = 1, 9 do db.disenchant.items[id .. ":2:" .. itemLevel .. ":2:salvager"] = {name = "Sword " .. id, count = 5, materials = {[16204] = {total = 5 * (1 + id / 20)}}} end
    db.disenchant.items["10:2:" .. itemLevel .. ":2:salvager"] = {name = "Good", count = 5, materials = {[16204] = {total = 500}}}
    db.disenchant.items["11:2:" .. itemLevel .. ":2:salvager"] = {name = "Few", count = 4, materials = {}}
    local tiers, items = addon.model.adjustments(db)
    assert(#items == 9 and items[1].name == "Sword 1" and tiers[5].lowered and not tiers[1].lowered)
    assert(math.floor(tiers[5].after) == lowered.cap and math.floor(tiers[5].before) == usual.cap)
    for _, item in ipairs(items) do assert(item.after == sniper:valuation("item:" .. item.id).cap) end
    view:render()
    assert(view.tiers[5].reason.value:find("30", 1, true) and view.items[1].name.value == "Sword 1" and view.next.enabled)
    view.next.click()
    assert(view.items[2].name.value == "Sword 9" and view.items[3].name.value == "" and not view.next.enabled)
    -- Without prices there is nothing to calculate, and nothing breaks.
    db.prices = {}
    view:render()
    assert(view.tiers[5].after.value == "-")
end

local function testTierRounds()
    local sniper, _, db = setup()
    sniper:start()
    sniper.watchAt = math.huge
    rows = {}
    local function searched()
        local query = step(sniper).argument
        browsed(sniper)
        return query.itemClassFilters[1].classID .. ":" .. query.minLevel .. "-" .. query.maxLevel
    end
    local seen = {}
    for i = 1, 6 do seen[i] = searched() end
    assert(table.concat(seen, " ") == "4:46-50 4:51-55 4:56-60 2:46-50 2:51-55 2:56-60")
    assert(searched() == "4:46-50")
    -- A tier that is switched off or cannot reach its minimum is left out.
    db.minProfit["Armor51–55"] = 1e6
    assert(searched() == "4:56-60")
    sniper:setTier("Armor", "46–50", false)
    assert(searched() == "4:56-60" and searched() == "2:46-50")
    sniper:stop()
end

local function testDeadEnds()
    local sniper, _, db = setup()
    local readable = GetItemInfo
    sniper:start()
    sniper.watchAt = math.huge
    for _, formula in ipairs(config.formulas) do
        sniper:setTier(formula.group, formula.level, formula.group == "Weapons" and formula.level == "51–55")
    end
    GetItemInfo = function() end
    local function search(...)
        rows = {...}
        sniper.keys, sniper.index = {}, 1
        assert(step(sniper).kind == "browse")
        browsed(sniper)
        return #sniper.keys
    end
    -- An unreadable item is checked once, then again only when cheaper or much later.
    assert(search(row(1, 100)) == 1)
    assert(step(sniper).kind == "item")
    listings = {listing(1, 100)}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(not sniper.candidate and search(row(1, 100)) == 0 and search(row(1, 120)) == 0)
    assert(search(row(1, 99)) == 1)
    clock = clock + config.deadEndRepeat
    db.prices = {}
    for _, reagent in ipairs(config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    sniper.refreshAt = math.huge
    assert(search(row(1, 100)) == 1)
    -- Once the game can read it, it is treated like any other item.
    step(sniper)
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(search(row(1, 100)) == 0)
    GetItemInfo = readable
    assert(search(row(1, 100)) == 1)
    -- Queued items that no longer fit after a settings change are dropped without a query, unreadable ones too.
    local cap = sniper:limits()["Weapons51–55"].cap
    GetItemInfo = function(item) if tostring(item):find("9") then return end return readable(item) end
    sniper.metadata = {}
    assert(search(row(2, cap - 5), row(9, cap - 4), row(3, cap - 5000)) == 3)
    db.minProfit["Weapons51–55"] = db.minProfit["Weapons51–55"] + 10
    assert(step(sniper).argument.itemID == 3)
    listings = {}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 3})
    assert(step(sniper).kind == "browse")
    GetItemInfo = readable
    sniper:stop()
end

local function testRefreshKeepsQueue()
    local sniper, _, _, market = setup()
    sniper:start()
    sniper.watchAt = math.huge
    step(sniper)
    rows = {row(1, 10), row(2, 20), row(3, 30)}
    browsed(sniper)
    step(sniper)
    listings = {listing(1, 10)}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate)
    -- A due refresh waits for the item on offer, which can still be bought, but not for long.
    sniper.refreshAt = clock
    step(sniper)
    assert(not sniper.refreshing and sniper.candidate and sniper:canBuy())
    sniper.refreshAt = clock - config.refreshGrace
    assert(not sniper:canBuy())
    sniper:buy()
    assert(bids == 0)
    step(sniper)
    assert(sniper.refreshing and not sniper.candidate)
    addon.auction.results = function() return 10000, 1, true end
    local started = clock
    for _, reagent in ipairs(config.reagents) do
        sniper:tick()
        market:receive("commodity", reagent.id)
        clock = clock + config.sniperQueryInterval
    end
    assert(clock - started < 5 and market.mode == "idle")
    -- The item on offer is checked again first, then the rest of the queue. Nothing is browsed again.
    sniper:tick()
    assert(sent[#sent].kind == "item" and sent[#sent].argument.itemID == 1)
    listings = {}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(step(sniper).argument.itemID == 2)
    -- A manual scan keeps the slower interval.
    market:start(true)
    assert(market.interval == nil)
end

local function testDealDuringRefresh()
    local sniper, session = setup()
    sniper:start()
    sniper.watchAt = math.huge
    step(sniper)
    rows = {row(1, 10)}
    browsed(sniper)
    step(sniper)
    -- The answer arrives just after the refresh came due: the deal is announced and can be bought.
    sniper.refreshAt = clock
    listings = {listing(1, 10)}
    clock = clock + 0.2
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate and session:current().reported == 1)
    step(sniper)
    sniper:buy()
    assert(bids == 1)
    -- Nothing is left to wait for, so the refresh follows.
    step(sniper)
    assert(sniper.refreshing)
    sniper:stop()
    -- The longest wait still leaves prices recent enough to be used.
    for minutes = 1, 30 do
        assert(minutes * 60 + config.refreshGrace <= addon.model.maxAge({refreshMinutes = minutes}))
    end
end

local function testNextListing()
    local sniper, session = setup()
    sniper:start()
    sniper.watchAt = math.huge
    step(sniper)
    rows = {row(1, 100)}
    browsed(sniper)
    step(sniper)
    listings = {listing(12, 300), listing(11, 100), listing(13, 1e8), listing(10, 200)}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate.id == 11 and session:current().reported == 1)
    local queries, profit = #sent, sniper.candidate.revenue - 100
    -- A second wheel event straight after a purchase must not buy the next listing.
    sniper:buy(); sniper:buy(); sniper:tick(); sniper:buy()
    clock = clock + config.nextListingDelay - 0.1
    sniper:tick(); sniper:buy()
    assert(bids == 1 and not sniper.candidate)
    step(sniper, 0.2)
    assert(sniper.candidate.id == 10 and #sent == queries)
    -- A listing that disappeared makes way for the next one.
    table.remove(listings, 4)
    sniper:buy()
    assert(bids == 1 and not sniper.candidate)
    step(sniper, 1.1)
    assert(sniper.candidate.id == 12 and #sent == queries)
    assert(session:current().reported == 3 and session:current().reportedProfit == 3 * profit - 300)
    -- The same auction is reported once, and Skip drops the whole item.
    session:report(sniper.candidate)
    assert(session:current().reported == 3)
    sniper:skip()
    step(sniper)
    assert(not sniper.candidate and #sent == queries + 1)
    -- Results loaded too long ago are searched again instead of offered.
    listings = {listing(20, 100), listing(21, 100)}
    sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    sniper.listings.at = clock - config.listingMaxAge
    sniper:buy()
    assert(step(sniper, 1.1).kind == "item" and not sniper.candidate)
end

-- The buy key goes straight on to listings at the same price, one per press.
local function testBuyKeyListings()
    local sniper, session = setup()
    sniper:start()
    sniper.watchAt = math.huge
    local function find(...)
        listings = {...}
        sniper:clearCandidate()
        sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
        sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    end
    find(listing(30, 100), listing(31, 100), listing(32, 100), listing(33, 200))
    local queries, budget = #sent, session:remaining()
    sniper:buy(true)
    assert(bids == 1 and sniper.candidate and sniper.candidate.cost == 100)
    sniper:buy(true)
    assert(bids == 2 and sniper.candidate and sniper.candidate.cost == 100)
    -- Another price waits as usual.
    sniper:buy(true); sniper:buy(true); sniper:tick()
    assert(bids == 3 and not sniper.candidate and #sniper.listings == 1 and session:remaining() == budget - 300)
    step(sniper, config.nextListingDelay + 0.1)
    assert(sniper.candidate.id == 33 and #sent == queries)
    -- A listing that disappeared is passed over, but not for one at another price.
    find(listing(40, 100), listing(41, 100), listing(42, 200))
    local first = sniper.candidate.id
    for i = #listings, 1, -1 do
        if listings[i].auctionID ~= first and listings[i].auctionID ~= 42 then table.remove(listings, i) end
    end
    sniper:buy(true)
    assert(bids == 4 and not sniper.candidate and #sniper.listings == 1)
    -- The wheel and clicks keep the delay at the same price.
    find(listing(50, 100), listing(51, 100))
    sniper:buy(false); sniper:buy(false)
    assert(bids == 5 and not sniper.candidate)
    -- While the Auction House is throttled, a press buys nothing and keeps the offer.
    find(listing(60, 100), listing(61, 100))
    sniper:buy(true)
    C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end
    sniper:buy(true)
    assert(bids == 6 and sniper.candidate)
end

local function testFailedPurchases()
    local sniper, session, db = setup()
    local sounds = {}
    sniper.playSound = function(_, setting) sounds[#sounds + 1] = setting end
    sniper:start()
    sniper.watchAt = math.huge
    local budget = session:remaining()
    local function find(...)
        listings = {...}
        sniper:clearCandidate()
        sniper.keys, sniper.index, sniper.nextAt = {}, 1, 0
        sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
        sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    end
    -- A refused purchase: the next loaded listing is not offered, the item is searched again and the budget returns.
    find(listing(1, 100), listing(2, 200))
    sniper:buy()
    assert(bids == 1 and session:remaining() == budget - 100)
    clock = clock + 0.8
    sniper:purchaseError(4)
    assert(sounds[#sounds] == "missSound" and not sniper.listings and session:remaining() == budget - 100)
    assert(db.sniperLog[1].offers[1].result == "missed" and db.sniperLog[1].counts.purchaseError4 == 1)
    assert(step(sniper).kind == "item" and sent[#sent].argument.itemID == 1)
    -- The refused listing can still show up for a moment; it is not offered again.
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate.id == 2)
    step(sniper, config.failedHold)
    assert(session:remaining() == budget and #session:current().pending == 0 and #session:current().failed == 1)
    -- A confirmation arriving after all still counts, once.
    sniper:confirm(1)
    sniper:confirm(1)
    assert(session:remaining() == budget - 100 and #session:current().purchases == 1 and #session:current().failed == 0)
    assert(sounds[#sounds] == "buySound" and db.sniperLog[1].offers[1].result == "bought")
    -- Errors are matched in order. If the oldest is confirmed, the error belonged to the next one.
    find(listing(3, 100), listing(4, 100))
    sniper:buy()
    step(sniper, 1.1)
    sniper:buy()
    assert(bids == 3)
    sniper:purchaseError(4)
    sniper:confirm(3)
    step(sniper, config.failedHold)
    assert(#session:current().pending == 0 and session:current().failed[1].id == 4 and #session:current().purchases == 2)
    assert(session:remaining() == budget - 200)
    -- When the Auction House was only busy, the same listing may be tried again.
    find(listing(5, 100))
    sniper:buy()
    sniper:purchaseError(7)
    step(sniper, config.failedHold)
    find(listing(5, 100))
    assert(sniper.candidate and sniper.candidate.id == 5)
    sniper:buy()
    sniper:confirm(5)
    assert(#session:current().purchases == 3 and #session:current().failed == 1)
    -- Without an answer, a purchase stays reserved for review, and a later unrelated error changes nothing.
    find(listing(6, 100))
    sniper:buy()
    step(sniper, config.purchaseWindow + 1)
    local played = #sounds
    sniper:purchaseError(4)
    assert(#sounds == played and #session:current().pending == 1 and db.sniperLog[1].counts.purchasesUnanswered == 1)
    -- Stopping frees known failures at once; an error just after stopping is handled too.
    find(listing(7, 100))
    sniper:buy()
    sniper:purchaseError(4)
    find(listing(8, 100))
    sniper:buy()
    sniper:stop()
    assert(#session:current().pending == 2)
    sniper:purchaseError(4)
    assert(#session:current().pending == 1 and session:current().pending[1].id == 6 and #session:current().failed == 3)
    db.nativeSessions[1].failed = "bad"
    assert(not addon.Session.new(db):hasAuction(8))
end

local function testSkipMemory()
    local sniper, session, db = setup()
    sniper:start()
    sniper.watchAt = math.huge
    local function search(id, ...)
        listings = {...}
        sniper.request = {kind = "item", key = {itemID = id}, at = clock}
        sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = id})
        return sniper.candidate and sniper.candidate.id
    end
    assert(search(1, listing(1, 100), listing(2, 100)) == 1)
    sniper:skip()
    -- The same item at the same or a higher price stays hidden, whichever auction it is.
    clock = clock + 100
    assert(not search(1, listing(1, 100), listing(3, 100), listing(4, 120)) and sniper.status:find("none eligible", 1, true))
    -- It is not even queued, from the regular search or as a high priority item.
    local function browse(price)
        rows, sniper.keys, sniper.index, sniper.seenKeys, sniper.browseTier = {row(1, price), row(2, 100)}, {}, 1, {}, "Weapons51–55"
        sniper.request = {kind = "browse", at = clock}
        browsed(sniper)
        return #sniper.keys
    end
    assert(browse(100) == 1 and sniper.keys[1].itemID == 2)
    assert(browse(99) == 2)
    local function watched(price)
        rows, sniper.keys, sniper.index = {row(1, price)}, {}, 1
        sniper.request = {kind = "watch", at = clock, keys = {{itemID = 1}}}
        browsed(sniper)
        return #sniper.keys
    end
    assert(watched(100) == 0 and watched(99) == 1)
    -- Cheaper is offered again; skipping that lowers the bar. Other items are unaffected.
    assert(search(1, listing(5, 99)) == 5)
    sniper:skip()
    sniper:skip()
    assert(not search(1, listing(6, 99)) and search(1, listing(7, 98)) == 7)
    assert(search(2, listing(8, 100)) == 8)
    -- An item already queued when it was skipped is dropped without a query.
    sniper:clearCandidate()
    sniper:prioritize({itemID = 1}, 99, "Weapons51–55")
    assert(sniper:outdated({itemID = 1}, sniper:limits()))
    -- Continue keeps the skips, also after a reload. A new session forgets them.
    sniper:stop()
    local again = addon.Sniper.new(sniper.scanner, addon.Session.new(db))
    again:start(true)
    assert(again.session:isSkipped(addon.Watchlist.identity({itemID = 1}), 99))
    again:stop()
    again:start()
    assert(not again.session:isSkipped(addon.Watchlist.identity({itemID = 1}), 99))
    again:stop()
    db.nativeSessions[1].skipped = 5
    assert(not addon.Session.new(db):isSkipped("x", 1))
end

local function testOutOfMoney()
    local sniper, session, db = setup({sessionBudget = 50})
    local sounds, active = {}, false
    sniper.playSound = function(_, setting) sounds[#sounds + 1] = setting end
    local previous = addon.foreverForge.busy
    addon.foreverForge.busy = function() return active, "its sniper is running" end
    sniper:start()
    sniper.watchAt = math.huge
    local lowest = math.huge
    for _, limit in pairs((sniper:limits())) do lowest = math.min(lowest, limit.cap) end
    local needed = math.floor(lowest * config.minimumFunds)
    local current = session:current()
    -- Enough for one more cheap item: keeps searching.
    current.spent = current.budget - needed
    step(sniper)
    assert(not sniper.paused and #sent == 1)
    -- One copper less: pauses, keeps the session open and asks for more, with a reminder.
    current.spent = current.spent + 1
    step(sniper, 1)
    assert(sniper.paused.short == "budget" and sniper.running and not current.ended and not sniper.request)
    assert(sniper.status:find("OUT OF BUDGET", 1, true) and #sounds == 1 and sounds[1] == "pauseSound" and not sniper:canBuy())
    step(sniper, 5)
    assert(#sounds == 1)
    step(sniper, config.pauseRepeat)
    assert(#sounds == 2 and #sent == 1)
    -- ForeverForge takes over, and afterwards the budget is still short.
    active = true
    step(sniper)
    assert(sniper.paused and not sniper.paused.short and not sniper:addBudget(10))
    active = false
    step(sniper)
    step(sniper, config.pauseSettle)
    assert(sniper.paused.short == "budget" and #sent == 1)
    -- Prices going stale during a long pause does not resume it.
    clock = clock + 7200
    sniper:tick()
    assert(next((sniper:limits())) == nil and sniper.paused.needed == needed and not sniper.refreshing)
    -- Adding gold resumes the same session, with fresh prices first.
    assert(sniper:addBudget(10) and current.budget == 600000 and db.sessionBudget == 60)
    step(sniper)
    assert(not sniper.paused and sniper.refreshing and session:current() == current and #db.nativeSessions == 1)
    assert(db.sniperLog[1].counts["paused: out of budget"] == 2)
    assert(not sniper:addBudget(10) and current.budget == 600000)
    sniper:stop()
    -- Continue keeps the raised total.
    assert(session:continuable(db.sessionBudget) == 100000 + needed - 1)

    -- Too little gold in the bags resumes by itself.
    sniper, session = setup({sessionBudget = 50})
    sniper:start()
    money = needed - 1
    step(sniper)
    assert(sniper.paused.short == "bags" and #sent == 0)
    money = 1e9
    step(sniper)
    assert(not sniper.paused and #sent == 1)
    -- An unanswered purchase may still return its budget: wait for it without searching or asking.
    sniper.request = nil
    current = session:current()
    current.budget = needed
    session:reserve({id = 1, key = {itemID = 1}, cost = needed, revenue = needed + 1})
    sniper.submitted = {{id = 1, key = {itemID = 1}, cost = needed, tier = "Weapons51–55", at = clock}}
    step(sniper)
    assert(not sniper.paused and #sent == 1 and sniper.status:find("Waiting", 1, true))
    sniper:purchaseError(4)
    step(sniper, config.failedHold)
    step(sniper)
    assert(not sniper.paused and #sent == 2)
    -- Without an answer it pauses instead of ending the session.
    sniper.request = nil
    session:reserve({id = 2, key = {itemID = 2}, cost = needed, revenue = needed + 1})
    sniper.submitted = {{id = 2, key = {itemID = 2}, cost = needed, tier = "Weapons51–55", at = clock}}
    step(sniper)
    assert(not sniper.paused)
    step(sniper, config.purchaseWindow + 1)
    assert(sniper.paused.short == "budget" and sniper.running)
    sniper:stop()
    assert(not sniper.paused and session:current().ended)
    addon.foreverForge.busy = previous
end

local function testPause()
    local sniper, session, db, market = setup()
    local sounds, active = {}, nil
    sniper.playSound = function(_, setting) sounds[#sounds + 1] = setting end
    local previous = addon.foreverForge.busy
    addon.foreverForge.busy = function() return active ~= nil, active end
    sniper:start()
    sniper.watchAt = math.huge
    listings = {listing(1, 100)}
    sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate)
    -- ForeverForge starts: nothing is sent or offered, but the session stays open.
    active = "its sniper is running"
    local before = #sent
    sounds = {}
    step(sniper, 0.25)
    assert(sniper.paused and sniper.paused.reason == active and sniper.status:find("PAUSED", 1, true))
    assert(sniper.running and not session:current().ended and not sniper.candidate and not sniper:canBuy() and #sounds == 0)
    sniper:buy()
    sniper:refresh()
    assert(bids == 0 and #sent == before)
    -- One sound once it lasts, then a reminder.
    step(sniper, config.pauseAlert)
    step(sniper, 1)
    assert(#sounds == 1 and sounds[1] == "pauseSound")
    step(sniper, config.pauseRepeat)
    assert(#sounds == 2 and #sent == before)
    -- A short gap between two ForeverForge purchases does not resume.
    active = nil
    step(sniper, 0.25)
    active = "it is making a purchase"
    step(sniper, 0.25)
    active = nil
    step(sniper, 0.25)
    step(sniper, config.pauseSettle - 0.25)
    assert(sniper.paused and #sent == before)
    -- Then it resumes by itself, starting with the item it had found.
    step(sniper, 0.25)
    assert(not sniper.paused and sniper.running and #sent == before + 1)
    assert(sent[#sent].kind == "item" and sent[#sent].argument.itemID == 1)
    assert(db.sniperLog[1].counts["paused: its sniper is running"] == 1 and #db.nativeSessions == 1)
    -- An interrupted price refresh starts again afterwards.
    sniper.request = nil
    clock = sniper.refreshAt + config.refreshGrace
    sniper:tick()
    clock = clock + 2
    sniper:tick()
    assert(sniper.refreshing)
    active = "its sniper is running"
    step(sniper, 0.25)
    assert(sniper.paused and not sniper.refreshing and not select(2, market:getStatus()))
    active = nil
    step(sniper, 0.25)
    step(sniper, config.pauseSettle + 1)
    step(sniper, 1)
    assert(sniper.refreshing and not sniper.paused)
    -- Stopping while paused ends it normally.
    active = "its sniper is running"
    step(sniper, 0.25)
    sniper:stop()
    assert(not sniper.paused and not sniper.running and session:current().ended)
    addon.foreverForge.busy = previous
end

local function testWatchedItems()
    local sniper, session, db = setup()
    sniper:start()
    local cap = sniper:limits()["Weapons51–55"].cap
    step(sniper)
    rows = {row(1, math.floor(cap * 1.1)), row(2, math.floor(cap * 1.14)), row(3, math.floor(cap * 1.5))}
    browsed(sniper)
    local items = sniper.watch:list()
    assert(#items == 2 and items[1].key.itemID == 1 and items[2].key.itemID == 2 and #sniper.keys == 0)
    -- One batch query per interval; a price that dropped goes to the front of the queue.
    sniper.keys, sniper.index = {{itemID = 50}, {itemID = 1}}, 1
    assert(step(sniper).kind == "watch" and #sent[#sent].argument == 2)
    rows = {row(1, cap - 100)}
    browsed(sniper)
    assert(#sniper.keys == 2 and sniper.keys[1].itemID == 1 and sniper.keys[2].itemID == 50)
    assert(not sniper.watch:list()[2].price)
    assert(step(sniper).kind == "item" and sent[#sent].argument.itemID == 1)
    listings = {listing(1, cap - 100)}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    sniper:skip()
    sniper.keys, sniper.index = {}, 1
    -- A skipped item is not offered again at the same price straight away, but is after a price change.
    assert(step(sniper, config.watchInterval).kind == "watch")
    browsed(sniper)
    assert(#sniper.keys == 0)
    rows = {row(1, cap - 200)}
    assert(step(sniper, config.watchInterval).kind == "watch")
    browsed(sniper)
    assert(#sniper.keys == 1)
    -- Prices far above the limit are no longer watched.
    rows = {row(1, cap * 2)}
    sniper.keys = {}
    assert(step(sniper, config.watchInterval).kind == "watch")
    browsed(sniper)
    assert(#sniper.watch:list() == 1)
    -- The batch waits for the tier's remaining pages, but not forever.
    sniper.refreshAt = math.huge
    for _, reagent in ipairs(config.reagents) do db.prices[reagent.id].at = time() end
    sniper.moreBrowse = true
    assert(step(sniper, config.watchInterval).kind == "more")
    sniper.request, sniper.moreBrowse = nil, true
    assert(step(sniper, config.watchRepeat).kind == "watch" and not sniper.moreBrowse)
    -- One unanswered batch is tried again; after two in a row, single items are checked.
    step(sniper, config.queryTimeout + 1)
    assert(not sniper.watchSingle and step(sniper, config.watchInterval).kind == "watch")
    step(sniper, config.queryTimeout + 1)
    assert(step(sniper, config.watchInterval).kind == "item" and sniper.request.watched)
    sniper:stop()

    -- Confirmed purchases are remembered; the second one makes an item frequent in later sessions.
    for id = 1, 3 do
        sniper:start()
        assert(session:reserve({id = id, key = {itemID = id < 3 and 7 or 8}, name = "Sword 7", group = "Weapons", level = 53, cost = 100, revenue = 150}))
        sniper:confirm(id)
        sniper:confirm(id)
        sniper:stop()
    end
    local again = setup(db)
    items = again.watch:list()
    assert(#items == 1 and items[1].frequent and items[1].bought == 2 and items[1].key.itemID == 7)
    assert(again.watch.db.watch["7:0:0:0"].profit == 100)
    again:start()
    assert(step(again).kind == "watch")
    -- Disabled tiers stay in the list but are not queried.
    again:setTier("Weapons", "51–55", false)
    assert(#again.watch:list() == 1 and #again.watch:list(again:limits()) == 0)
    -- Earlier purchases seed the list once; malformed entries are dropped.
    db.watch = nil
    assert(#setup(db).watch:list() == 1)
    db.watch = {bad = {bought = 5}, worse = 3}
    assert(#setup(db).watch:list() == 0 and not next(db.watch))
    -- The saved list and the batch stay bounded.
    local watch = setup().watch
    for id = 1, config.watchSaved + 20 do
        for _ = 1, 2 do watch:purchase({key = {itemID = id}, name = "x", group = "Armor", level = 48, cost = 1, revenue = 2, at = id}) end
        watch:observe({itemID = 1000 + id}, {name = "y", group = "Armor", band = "46–50"}, 100, 100)
    end
    local count = 0
    for _ in pairs(watch.db.watch) do count = count + 1 end
    assert(count == config.watchSaved and #watch:list() == config.watchLimit)
end

local function testWatchView()
    local function control()
        return setmetatable({SetText = function(self, value) self.value = value end, SetEnabled = function(self, value) self.enabled = value end},
            {__index = function() return function() end end})
    end
    local widgets = {text = control, panel = function() end, button = function(_, _, _, _, _, click) local b = control(); b.click = click; return b end}
    local sniper = setup()
    local view = addon.WatchView.new(control(), sniper, widgets, {gold = {1}, muted = {1}, price = {1}, green = {1}, orange = {1}})
    view:render()
    assert(view.pageLabel.value:find("Nothing yet", 1, true) and view.rows[1].name.value == "")
    for id = 1, 15 do sniper.watch:observe({itemID = id}, {name = "Item " .. id, group = "Armor", band = "46–50"}, 90 + id, 100) end
    view:render()
    assert(view.rows[1].name.value == "Item 1" and view.rows[1].over.value == "-9%" and view.next.enabled)
    view.next.click()
    assert(view.rows[1].over.value == "+5%" and view.rows[2].name.value == "" and not view.next.enabled)
end

testItemRecords()
testLimitsView()
print("PASS: limits lowered by own results, per tier and item, as the Sniper applies them")
testBrowseSavings()
testTierRounds()
testDeadEnds()
testRefreshKeepsQueue()
testDealDuringRefresh()
testNextListing()
testBuyKeyListings()
testFailedPurchases()
testSkipMemory()
testPause()
testOutOfMoney()
print("PASS: pause without enough budget or bag gold, adding gold, waiting for refused purchases")
testWatchedItems()
testWatchView()
print("PASS: remembered skips, pausing for ForeverForge, refused purchases, deals found at refresh time, tier rounds, unreadable items, outdated queue entries and batch checks")
print("PASS: early page stop, tier search, kept queue, next listing, reported profit, high priority checks, memory and tab")

local function testSessionLog()
    local sniper, session, db = setup()
    sniper:start()
    sniper.watchAt = math.huge
    step(sniper)
    rows = {row(1, 100), row(2, 90)}
    browsed(sniper)
    local log = db.sniperLog[1]
    assert(#db.sniperLog == 1 and log.tiers["Weapons51–55"].lowest == 90 and log.tiers["Weapons51–55"].under == 2)
    assert(sniper.log:floor("Weapons51–55") == 90 and not sniper.log:floor("Armor51–55"))
    -- A finished search stays the known floor until the next one sees a listing.
    sniper.log:sweep()
    assert(sniper.log:floor("Weapons51–55") == 90)
    local function offer(id)
        -- The first one is skipped; later ones are cheaper, so they are still offered.
        listings = {listing(id, id == 1 and 100 or 99)}
        sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
        sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
        assert(sniper.candidate.id == id)
    end
    offer(1); clock = clock + 2; sniper:skip()
    offer(2); step(sniper, 16)
    offer(3); listings = {}; sniper:buy()
    offer(4); sniper:buy()
    assert(log.offers[4].result == "submitted")
    offer(5); sniper:recover("broken")
    offer(6); sniper:stop("Stopped")
    -- A purchase can be confirmed after the session ended.
    sniper:confirm(4)
    for index, result in ipairs({"skipped", "expired", "gone", "bought", "error", "stopped"}) do
        assert(log.offers[index].result == result and log.offers[index].tier == "Weapons51–55")
    end
    assert(log.offers[1].seconds == 2 and log.lastError == "broken" and log.counts.errors == 1)
    assert(log.ended and log.reason == "Stopped" and #log.samples == 1 and log.samples[1].prices[16203] == 10000)
    assert(log.samples[1].floors["Weapons51–55"] == 90 and log.queries.item.count == 6)
    assert(session:current().reported == 6)
    for _ = 1, 25 do sniper:start(); sniper:stop() end
    assert(#db.sniperLog == 20)
    db.sniperLog = "bad"
    assert(#addon.Log.new(db).db.sniperLog == 0)
end

testSessionLog()
print("PASS: session log of offers and outcomes, price floors, late confirmation, size limits")

local function testBreakEven()
    local sniper, _, db = setup()
    local function prices(copper)
        for _, reagent in ipairs(config.reagents) do db.prices[reagent.id] = {price = copper, at = time()} end
    end
    -- No setting or price level allows paying more than the materials return after the AH cut.
    for _, minimum in ipairs({0, 1, 45, 9999}) do
        for _, percent in ipairs({false, 0, 7, 50}) do
            for _, copper in ipairs({1, 37, 1999, 30303, 999999}) do
                for _, formula in ipairs(config.formulas) do db.minProfit[formula.group .. formula.level], db.profitMode[formula.group .. formula.level] = minimum, percent and "global" or "silver" end
                db.profitPercent = percent or 7
                prices(copper)
                for _, limit in pairs((sniper:limits())) do 
                    local kept = percent and limit.revenue * percent / 100 or minimum * 100
                    assert(limit.cap <= limit.revenue and limit.revenue - limit.cap >= kept - 1)
                end
            end
        end
    end
    assert(not addon.model.setMinProfit(db, config.formulas[1], "-1"))
    -- With a zero minimum, a price drop lowers the limit at once and blocks an item already on offer.
    for _, formula in ipairs(config.formulas) do db.minProfit[formula.group .. formula.level], db.profitMode[formula.group .. formula.level] = 0, "silver" end
    prices(10000)
    sniper:start()
    local before = sniper:limits()["Weapons51–55"].cap
    listings = {listing(1, before)}
    sniper.request = {kind = "item", key = {itemID = 1}, at = clock}
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", {itemID = 1})
    assert(sniper.candidate and sniper.candidate.cost <= sniper.candidate.revenue)
    prices(9000)
    assert(sniper:limits()["Weapons51–55"].cap < before)
    sniper:buy()
    assert(bids == 0 and not sniper.candidate)
    sniper:stop()
end

testBreakEven()
print("PASS: purchases never exceed break-even, and limits follow reagent prices")

local function testMaterials()
    local sniper, session, db, market = setup()
    local materials, model, dust = sniper.materials, addon.model, 16204
    local day = 86400
    clock = 20812 * day + 40000 - 1000
    local today = addon.Materials.today()
    local function history(...)
        db.priceDays[dust] = {}
        for index, price in ipairs({...}) do db.priceDays[dust][today - index] = {sum = price * 2, count = 2} end
    end
    local function state(price, ...)
        history(...)
        db.prices[dust] = {price = price, at = time()}
        materials:record(dust, price)
        return materials:advice(dust).state
    end
    assert(state(2000, 2000) == "learning")
    assert(state(2000, 2000, 2050, 1990) == "usual")
    assert(state(2600, 2000, 2050, 1990) == "high")
    assert(state(1600, 2000, 1990, 2050) == "low")
    -- Dropping two days running means sell, one low day means hold.
    assert(state(1500, 1800, 2200, 2400) == "falling")
    -- The dust prices recorded on 22-25 December: low, but not falling two days running.
    assert(state(2024, 2912, 2363, 1880) == "low")
    db.prices[dust].at = time() - config.adviceMaxAge - 1
    assert(materials:advice(dust).state == "stale")
    db.prices[dust] = nil
    assert(materials:advice(dust).state == "missing")
    -- Complete scan results are recorded; partial ones are not. Old days are dropped.
    db.priceDays[dust] = {[today - config.priceDaysKept] = {sum = 1, count = 1}}
    market.pending = {id = dust, name = "Illusion Dust"}
    market:finish("partial", 500, "", 0)
    assert(not db.priceDays[dust][today])
    market.pending = {id = dust, name = "Illusion Dust"}
    market:finish("ready", 2000, "", 0)
    assert(db.priceDays[dust][today].sum == 2000 and not db.priceDays[dust][today - config.priceDaysKept])
    -- ForeverForge fills missing days only, from its own scans; unknown data is ignored.
    local forge = {}
    assert(loadfile("ForeverPaulraphDE/ForeverForge.lua"))("x", forge)
    assert(not next(forge.foreverForge.dailyPrices(dust)))
    addon.foreverForge.dailyPrices = forge.foreverForge.dailyPrices
    local book = {[tostring(dust)] = {
        [today] = {1, 1, 9, 9, 1, 1, 1}, [today - 1] = {1, 1, 6000, 3, 1, 1, 1}, [today - 2] = {1, 1, 50, 1, 1, 1, 1, 1}, [today - 3] = {1}, x = 5,
    }}
    ForeverForgeAuction = {Market = {Book = function() return {days = book} end}}
    if next(forge.foreverForge.dailyPrices(dust)) then error("malformed history must be ignored as a whole") end
    book[tostring(dust)].x = nil
    materials:import()
    assert(db.priceDays[dust][today].sum == 2000 and db.priceDays[dust][today - 1].sum == 6000)
    assert(not db.priceDays[dust][today - 2] and not db.priceDays[dust][today - 3])
    ForeverForgeAuction = nil
    db.priceDays = {[dust] = {bad = 1, [5] = {sum = "x"}}}
    assert(not next(addon.Materials.new(db).db.priceDays[dust]))

    -- Purchases are revalued at the last scanned prices; the recorded profit stays as it was.
    for _, reagent in ipairs(config.reagents) do db.prices[reagent.id] = {price = 10000, at = 5} end
    sniper:start()
    local revenue = math.floor(model.net(config.formulas[5], db))
    assert(session:reserve({id = 1, key = {itemID = 1}, name = "Sword", group = "Weapons", level = 53, cost = 10000, revenue = revenue}))
    sniper:confirm(1)
    local bought = session:current().purchases
    assert(sniper.materials:worth(bought) == revenue)
    for _, reagent in ipairs(config.reagents) do db.prices[reagent.id].price = 5000 end
    assert(math.abs(sniper.materials:worth(bought) - revenue / 2) <= 1 and session:current().revenue == revenue)
    local count, cost, expected, now = sniper.materials:recent(db.nativeSessions, 7)
    assert(count == 1 and cost == 10000 and expected == revenue and now < expected)
    clock = clock + 8 * day
    assert(sniper.materials:recent(db.nativeSessions, 7) == 0)
    clock = clock - 8 * day
    assert(model.money(-12345) == "-1g 23s 45c" and model.money(12345) == "1g 23s 45c")
end

testMaterials()
print("PASS: reagent price history, sell or hold advice, imported days, current value of purchases")
