local addon = {}
for _, name in ipairs({"Config", "Model", "Auction", "Scanner"}) do
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
addon.config.minimumProfit = 0 -- its own test sets it; the others check the math below it
local clock = 0
function GetTime() return clock end
function time() return 1000 + clock end
local model = addon.model
local db = model.initialize({scale = 1})
local function setMinimums(target, silver)
    for _, formula in ipairs(addon.config.formulas) do
        target.minProfit[formula.group .. formula.level] = silver
        target.profitMode[formula.group .. formula.level] = "silver"
    end
end
setMinimums(db, 0)
local prices = {2900, 1800, 14000, 41400, 14400, 27100}
for index, reagent in ipairs(addon.config.reagents) do
    db.prices[reagent.id] = {price = prices[index], at = time()}
end
local expected = {
    (3*2900 + .23*2*.33*41400 + .02*14400)*.95,
    (1.5*1800 + .4*41400 + .05*27100)*.95,
    (3*1800 + .6*41400 + .05*27100)*.95,
    (1.5*41400/3 + .8*2900 + .05*14400)*.95,
    (1.5*41400 + .4*1800 + .05*27100)*.95,
    (2.25*41400 + .8*1800 + .05*27100)*.95,
}
for index, formula in ipairs(addon.config.formulas) do
    local value = model.threshold(formula, db, {}, time())
    assert(math.abs(value - expected[index]) < 0.00001)
    model.setProfitMode(db, formula, "global")
    db.profitPercent = 20
    local cap, state, net = model.threshold(formula, db, {}, time())
    assert(math.abs(cap - expected[index]*.8) < 0.00001 and state == "ready" and math.abs(net - expected[index]) < 0.00001)
    model.setProfitMode(db, formula, "silver")
    -- Only this tier's minimum applies, in silver, after the AH cut.
    assert(model.setMinProfit(db, formula, "15"))
    assert(math.abs(model.threshold(formula, db, {}, time()) - (expected[index] - 1500)) < 0.00001)
    -- Switching to the percentage ignores the amount but keeps it for later.
    db.profitPercent = 50
    assert(model.setProfitMode(db, formula, "global") and not model.setProfitMode(db, formula, "global"))
    assert(math.abs(model.threshold(formula, db, {}, time()) - expected[index]*.5) < 0.00001)
    assert(math.abs(model.minimum(formula, db, 1000) - 500) < 0.00001 and not model.minimum(formula, db, nil))
    -- A tier's own percentage starts at the global one and then no longer follows it.
    assert(model.setProfitMode(db, formula, "percent") and math.abs(model.minimum(formula, db, 1000) - 500) < 0.00001)
    db.profitPercent = 40
    assert(model.setTierPercent(db, formula, "10") and not model.setTierPercent(db, formula, "51"))
    assert(math.abs(model.threshold(formula, db, {}, time()) - expected[index]*.9) < 0.00001)
    model.setProfitMode(db, formula, "silver")
    assert(math.abs(model.threshold(formula, db, {}, time()) - (expected[index] - 1500)) < 0.00001)
    db.minProfit[formula.group .. formula.level] = 9999
    cap, state = model.threshold(formula, db, {}, time())
    assert(cap == nil and state == "unprofitable")
    db.minProfit[formula.group .. formula.level] = 0
end
assert(model.money(12345) == "1g 23s 45c")
-- No setting goes below the lowest minimum profit, and recorded disenchants can only lower what a tier is worth.
do
    addon.config.minimumProfit = 1000
    local formula = addon.config.formulas[3]
    local key, configured = formula.group .. formula.level, expected[3]
    local own = model.initialize({minProfit = {[key] = 2}, minProfitVersion = 2, prices = db.prices})
    assert(own.minProfit[key] == 10 and model.setMinProfit(own, formula, "12") and model.setMinProfit(own, formula, "0") and own.minProfit[key] == 10)
    for _, mode in ipairs({"silver", "global", "percent"}) do
        own.profitPercent, own.tierPercent[key], own.profitMode[key] = 0, 0, mode
        assert(math.abs(model.threshold(formula, own, {}, time()) - (configured - 1000)) < 0.00001)
    end
    local function recorded(count, dust) own.disenchant = {tiers = {[key] = {salvager = {count = count, materials = {[16204] = {total = dust}}}}}} end
    recorded(29, 29)
    assert(model.net(formula, own) == model.configuredNet(formula, own))
    recorded(30, 90)
    local cap, state, net = model.threshold(formula, own, {}, time())
    assert(math.abs(net - 3 * 1800 * .95) < 0.00001 and math.abs(model.net(formula, own) - net) < 0.00001 and math.abs(cap - (net - 1000)) < 0.00001 and state == "ready")
    recorded(30, 3000)
    assert(model.net(formula, own) == model.configuredNet(formula, own))
    -- Damaged records are ignored.
    for _, broken in ipairs({5, {tiers = 5}, {tiers = {[key] = 5}}, {tiers = {[key] = {salvager = {count = 50}}}}, {tiers = {[key] = {salvager = {count = 50, materials = {[16204] = 5}}}}}}) do
        own.disenchant = broken
        assert(model.net(formula, own) == model.configuredNet(formula, own))
    end
    addon.config.minimumProfit = 0
end
-- Lesser Essence counts as a third of a Greater, or at its own price when switched off.
do
    local armor, weapons, scanned = addon.config.formulas[1], addon.config.formulas[4], db.prices[16203]
    assert(db.combineEssence == true and model.initialize({combineEssence = false}).combineEssence == false)
    assert(model.unitValue(db, 16202, time()) == 13800 and model.price(db, 16202, time()) == 14000)
    -- The state of the price follows the reagent it comes from.
    assert(select(2, model.threshold(weapons, db, {[16203] = "failed"}, time())) == "failed")
    assert(select(2, model.threshold(weapons, db, {[16202] = "failed"}, time())) == "ready")
    db.prices[16203] = {price = 41400, at = time(), partial = true}
    assert(select(2, model.threshold(armor, db, {}, time())) == "partial")
    db.combineEssence = false
    assert(select(2, model.threshold(armor, db, {}, time())) == "ready")
    db.prices[16203] = nil
    assert(math.abs(model.threshold(weapons, db, {}, time()) - (1.5*14000 + .8*2900 + .05*14400)*.95) < 0.00001)
    assert(math.abs(model.net(armor, db) - (3*2900 + .4554*14000 + .02*14400)*.95) < 0.00001)
    db.combineEssence = true
    assert(select(2, model.threshold(weapons, db, {}, time())) == "missing" and not model.net(armor, db))
    db.prices[16203] = scanned
end
local function testProfitSettings()
    local key = "Weapons56–60"
    -- Upgrading from 1.2.5: the old buffer is dropped and defaults appear.
    local saved = model.initialize({buffer = 8})
    assert(saved.buffer == nil and saved.profitPercent == addon.config.profitPercent and not next({saved.profitFloor}))
    for _, formula in ipairs(addon.config.formulas) do
        assert(saved.minProfit[formula.group .. formula.level] == formula.minProfit and formula.minProfit > 0)
        assert(model.profitMode(saved, formula) == "global")
    end
    -- The earlier optional floor becomes the shared percentage.
    assert(model.initialize({profitFloor = 4}).profitPercent == 4)
    assert(model.initialize({profitPercent = 0}).profitPercent == 0)
    -- Malformed modes fall back to global; a tier set to Manual before the modes existed uses silver.
    local modes = model.initialize({manualProfit = {[key] = true}, profitMode = {["Armor46–50"] = 5, ["Armor51–55"] = "percent"}, tierPercent = {["Armor51–55"] = 99}})
    assert(modes.profitMode[key] == "silver" and modes.profitMode["Armor46–50"] == "global" and modes.manualProfit == nil)
    assert(modes.profitMode["Armor51–55"] == "percent" and modes.tierPercent["Armor51–55"] == addon.config.profitPercent)
    -- Edits, including 0, survive a reload; other tiers keep their values.
    assert(model.setMinProfit(saved, addon.config.formulas[6], "55") and model.setMinProfit(saved, addon.config.formulas[1], "0"))
    assert(model.setProfitPercent(saved, "3") and model.setProfitMode(saved, addon.config.formulas[6], "silver"))
    assert(model.setProfitMode(saved, addon.config.formulas[5], "percent") and model.setTierPercent(saved, addon.config.formulas[5], "0"))
    saved = model.initialize(saved)
    assert(saved.minProfit[key] == 55 and saved.minProfit["Armor46–50"] == 0 and saved.minProfit["Armor51–55"] == 15 and saved.profitPercent == 3)
    assert(model.profitMode(saved, addon.config.formulas[6]) == "silver" and model.profitMode(saved, addon.config.formulas[1]) == "global")
    assert(model.profitMode(saved, addon.config.formulas[5]) == "percent" and saved.tierPercent["Weapons51–55"] == 0)
    -- Invalid or unchanged input leaves the saved value alone.
    for _, value in ipairs({"", "abc", "-1", "2.5", "10000", "55"}) do
        assert(not model.setMinProfit(saved, addon.config.formulas[6], value) and saved.minProfit[key] == 55)
    end
    assert(not model.setProfitPercent(saved, "51") and saved.profitPercent == 3)
    -- Malformed saved data falls back to defaults.
    saved = model.initialize({minProfit = {[key] = "x", ["Armor46–50"] = -4}, profitPercent = {}, profitMode = 5, tierPercent = "x"})
    assert(saved.minProfit[key] == 45 and saved.minProfit["Armor46–50"] == 10 and saved.profitPercent == addon.config.profitPercent)
    assert(model.initialize({minProfit = "bad"}).minProfit[key] == 45)
    -- Untouched first defaults are replaced once; edited values stay, even when set to an old default later.
    saved = model.initialize({minProfit = {[key] = 40, ["Armor46–50"] = 9}})
    assert(saved.minProfit[key] == 45 and saved.minProfit["Armor46–50"] == 9)
    saved = model.initialize({minProfitChecked = true, minProfit = {[key] = 20, ["Armor46–50"] = 12}})
    assert(saved.minProfit[key] == 45 and saved.minProfit["Armor46–50"] == 12 and saved.minProfitVersion == 2)
    model.setMinProfit(saved, addon.config.formulas[6], "20")
    assert(model.initialize(saved).minProfit[key] == 20)
end
testProfitSettings()
assert(model.initialize({scale = 0}).scale == .65)
assert(select(2, model.threshold(addon.config.formulas[1], db, {[11176] = "failed"}, time())) == "failed")
assert(select(2, model.threshold(addon.config.formulas[1], db, {}, time()+model.maxAge(db)+1)) == "stale")
assert(select(2, model.threshold(addon.config.formulas[1], model.initialize(), {}, time())) == "missing")
print("PASS: six formulas, minimum profit, floor, formatting, persistence, failed/stale/missing prices")
local requests = {}
local ready = true
Enum = {AuctionHouseSortOrder = {Price = 0}}
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ready end,
    MakeItemKey = function(id) return {itemID = id} end,
    SendSearchQuery = function(key) table.insert(requests, key.itemID) end,
    GetNumCommoditySearchResults = function() return 2 end,
    GetCommoditySearchResultInfo = function(_, index) return {unitPrice = index == 1 and 200 or 100} end,
    HasFullCommoditySearchResults = function() return true end,
    GetNumItemSearchResults = function() return 2 end,
    GetItemSearchResultInfo = function(_, index) return {buyoutAmount = index == 1 and 500 or 300, quantity = index == 1 and 5 or 1} end,
    HasFullItemSearchResults = function() return true end,
}
assert(addon.auction.results("item", {itemID = 11176}) == 100)
local scanner = addon.Scanner.new(db)
scanner:start(); scanner:tick(); assert(#requests == 0)
scanner:setAuctionOpen(true); scanner:start(); ready = false; scanner:tick(); assert(#requests == 0)
ready = true; scanner:tick(); assert(requests[1] == 11176)
scanner:receive("commodity", 16204); assert(scanner.pending.id == 11176)
scanner:receive("commodity", 11176); assert(db.prices[11176].price == 100)
scanner:tick(); assert(#requests == 1)
clock = 3; scanner:tick(); assert(requests[2] == 16204)
clock = 19; scanner:tick(); assert(scanner.phase[16204] == "failed")
assert(db.prices[16204].price == 1800)
scanner:stop(); scanner:retry(16204); scanner:tick(); assert(#requests == 2)
clock = 24; scanner:tick(); assert(requests[3] == 16204)
scanner:receive("commodity", 16204); assert(scanner.mode == "idle" and scanner.phase[16204] == "ready")
scanner:start(); clock = 27; scanner:tick(); assert(scanner.pending)
scanner:stop(); assert(not scanner.pending and scanner.mode == "idle")
C_AuctionHouse.SendSearchQuery = function() error("mock failure") end
scanner:start(); clock = 30; scanner:tick(); assert(scanner.mode == "continuous" and scanner.phase[11176] == "failed")
print("PASS: mocked AH API, throttle, minimum unit price, unmatched events, timeout, retry, stop, recovery")

local function testPartialResults()
    C_AuctionHouse.SendSearchQuery = function() end
    C_AuctionHouse.HasFullCommoditySearchResults = function() return false end
    local price, _, full = addon.auction.results("commodity", 11176)
    assert(price == 100 and not full)
    local partialScanner = addon.Scanner.new(db)
    partialScanner:setAuctionOpen(true)
    partialScanner:retry(11176)
    partialScanner:tick()
    partialScanner:receive("commodity", 11176)
    assert(partialScanner:getReagentState(11176, time(), GetTime()).partial)
    assert(select(2, partialScanner:getThreshold(addon.config.formulas[1], time())) == "partial")
    assert(not select(2, partialScanner:getStatus()))
end

testPartialResults()
print("PASS: incomplete auction data remains explicitly provisional")

local function testForeverForgeIntegration()
    assert(loadfile("ForeverPaulraphDE/ForeverForge.lua"))("ForeverPaulraphDE", addon)
    local integration = addon.foreverForge
    local version = "2.16.2"
    C_AddOns = {GetAddOnMetadata = function() return version end}
    AuctionCategories = {{filters = {{classID = 4}}}, {filters = {{classID = 2}}}}
    local manual = {search = "Manual", on = true, maxPrice = 42}
    local targets = {manual}
    local notified = 0
    local forgotten = 0
    ForeverForgeAuction = {
        Sniper = {
            State = function() return {targets = targets} end,
            ForgetDef = function() forgotten = forgotten + 1 end,
            ActiveTile = function() return nil end,
        },
        SniperUI = {MAX_TARGETS = 20},
        PurchaseChain = function() return false end,
        Fire = function(_, event)
            assert(event == "SNIPER_CHANGED")
            notified = notified + 1
        end,
    }
    local fresh = model.initialize({profitPercent = 10})
    for index, reagent in ipairs(addon.config.reagents) do
        fresh.prices[reagent.id] = {price = prices[index], at = time()}
    end
    local scanner = addon.Scanner.new(fresh)
    assert(integration.detect())
    local managed, total, limit = integration.targetCounts()
    assert(managed == 0 and total == 1 and limit == 20)
    assert(integration.sync(scanner, 50, false) == 5)
    assert(#targets == 6 and targets[1] == manual and manual.maxPrice == 42)
    managed, total, limit = integration.targetCounts()
    assert(managed == 5 and total == 6 and limit == 20)
    assert(targets[2].catPath == "1" and targets[4].catPath == "2")
    assert(targets[2].qualities[8] and targets[2].minLevel == 46 and targets[2].maxLevel == 50)
    assert(targets[2].maxPrice == math.floor(expected[1] * .9))
    for i = 2, #targets do
        assert(targets[i].on == false and targets[i].spendCap == 500000 and targets[i].maxAvg == targets[i].maxPrice)
    end
    assert(integration.sync(scanner, 20, true) == 6 and #targets == 7 and forgotten == 5)
    assert(integration.sync(scanner, 20, false) == 5 and #targets == 6 and forgotten == 11)
    -- A tier that cannot reach its minimum is skipped and its old target removed.
    fresh.minProfit["Weapons56–60"], fresh.profitMode["Weapons56–60"] = 9999, "silver"
    assert(integration.sync(scanner, 20, false) == 4 and #targets == 5 and forgotten == 16)
    fresh.minProfit["Weapons56–60"] = 0
    assert(integration.sync(scanner, 20, false) == 5 and #targets == 6 and forgotten == 20)
    assert(not integration.sync(scanner, 0, false))
    ForeverForgeAuction.Sniper.running = true
    assert(not integration.sync(scanner, 50, false))
    ForeverForgeAuction.Sniper.running = false
    scanner:setAuctionOpen(true)
    scanner:start()
    assert(not integration.sync(scanner, 50, false))
    scanner:stop()
    fresh.prices[11176].partial = true
    assert(not integration.sync(scanner, 50, false))
    fresh.prices[11176].partial = false
    fresh.prices[11176].at = time() - model.maxAge(fresh) - 1
    assert(not integration.sync(scanner, 50, false))
    fresh.prices[11176].at = time()
    ForeverForgeAuction.SniperUI.MAX_TARGETS = 5
    assert(not integration.sync(scanner, 50, false) and #targets == 6)
    ForeverForgeAuction.SniperUI.MAX_TARGETS = 20
    targets[7] = targets[2]
    assert(not integration.sync(scanner, 50, false))
    targets[7] = nil
    version = "2.17.11"
    assert(not integration.detect() and not integration.sync(scanner, 50, false))
    -- Other versions cannot export, but their activity still stops our searches.
    local api = ForeverForgeAuction
    assert(not integration.busy())
    api.Sniper.running = true
    assert(select(2, integration.busy()) == "its sniper is running")
    api.Sniper.running = false
    api.Sniper.ActiveTile = function() return {} end
    assert(integration.busy())
    api.Sniper.ActiveTile = function() error("changed") end
    assert(integration.busy())
    api.Sniper.ActiveTile = nil
    api.PurchaseChain = function() return true end
    assert(select(2, integration.busy()) == "it is making a purchase")
    api.PurchaseChain = nil
    assert(not integration.busy())
    ForeverForgeAuction = {}
    assert(not integration.busy())
    ForeverForgeAuction = nil
    assert(not integration.detect() and not integration.busy())
    -- Other addons say themselves whether they use the Auction House. Our own entry is ignored.
    integration.register(function() return true, "running its Sniper" end)
    assert(ForeverPaulraphAuction.ForeverPaulraphDE() and not integration.busy())
    local cooking = true
    ForeverPaulraphAuction.ForeverPaulraphCooking = function() return cooking, "scanning prices" end
    local busy, reason, name = integration.busy()
    assert(busy and reason == "it is scanning prices" and name == "Forever Paulraph Cooking")
    cooking = false
    assert(not integration.busy())
    ForeverPaulraphAuction.ForeverPaulraphCooking = function() error("changed") end
    assert(integration.busy())
    ForeverPaulraphAuction = nil
    assert(not integration.busy())
    assert(notified == 5 and targets[1] == manual)
end

testForeverForgeIntegration()
print("PASS: optional integration, target mapping, disabled targets, resync, experimental opt-in, freshness, capacity, busy guards, version gating")

assert(loadfile("tests/native.lua"))()

for _, value in ipairs({0, 1, 23, 50, "17"}) do
    assert(model.parseWhole(value, 50) == tonumber(value))
end
for _, value in ipairs({-1, 51, 2.5, "", "abc", "1e309", 0/0}) do
    assert(model.parseWhole(value, 50) == nil)
end
print("PASS: whole-number input validation")

local function testPurchaseReview()
    local addon = {}
    for _, name in ipairs({"Config", "Model", "Session", "Watchlist", "Log", "Materials", "SoundFocus", "Sniper", "SessionView"}) do
        assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
    end
    local now = 1000
    time = function() return now end
    date = os.date
    unpack = unpack or table.unpack
    local function control()
        return {
            SetHeight = function() end,
            SetWordWrap = function() end,
            SetTextColor = function() end,
            SetAlpha = function() end,
            SetText = function(self, value) self.value = value end,
            SetEnabled = function(self, enabled) self.enabled = enabled end,
            IsEnabled = function(self) return self.enabled end,
            SetShown = function(self, shown) self.shown = shown end,
        }
    end
    local widgets = {
        text = control,
        button = function(_, _, _, _, _, click)
            local result = control()
            result.click = click
            return result
        end,
    }
    local opened
    StaticPopupDialogs = {}
    StaticPopup_Show = function(_, name, cost, data)
        opened = {name = name, cost = cost, data = data}
    end
    local session = addon.Session.new({prices = {}})
    assert(session:start(50))
    local sniper = addon.Sniper.new({db = session.db}, session)
    sniper.running = true
    local active = session:current()
    local view = addon.SessionView.new({}, session, sniper, widgets, {orange = {1, 0.5, 0}, muted = {0.5, 0.5, 0.5}})
    local popup = StaticPopupDialogs.FOREVERPAULRAPHDE_RESOLVE_PENDING
    view:render()
    assert(not view.resolve.shown)
    local pending = {id = 10, name = "Test Sword", cost = 10000, revenue = 15000, requestedAt = now}
    assert(session:reserve(pending))
    view:render()
    assert(not view.resolve.shown and view.rows[1].value:find("Test Sword", 1, true))
    view.resolve.click()
    assert(not opened)
    local second = {id = 11, name = "Test Armor", cost = 20000, revenue = 30000, requestedAt = now}
    assert(session:reserve(second))
    session:finish()
    view:render()
    assert(view.resolve.shown and view.resolve.enabled and view.rows[2].value:find("Test Armor", 1, true))
    view.resolve.click()
    assert(opened.name == "Test Sword" and opened.data.entry == pending)
    popup.OnAccept(nil, opened.data)
    popup.OnAccept(nil, opened.data)
    view:render()
    assert(active.spent == 10000 and #active.pending == 1)
    view.resolve.click()
    assert(opened.data.entry == second)
    assert(session:confirm(11))
    popup.OnAlt(nil, opened.data)
    view:render()
    assert(active.spent == 30000 and #active.purchases == 2 and not view.resolve.shown)
end

testPurchaseReview()
print("PASS: review list only actionable after session ends, duplicate and late callback protection")

assert(loadfile("tests/watch.lua"))()
assert(loadfile("tests/disenchant.lua"))()
assert(loadfile("tests/sell.lua"))()
assert(loadfile("tests/ui.lua"))()
