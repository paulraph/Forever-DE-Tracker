local addon = {}
local root = "ForeverPaulraphDE/"
for _, file in ipairs({"Config", "Model", "Auction", "Scanner", "Session", "Watchlist", "Log", "Materials", "SoundFocus", "Sniper"}) do assert(loadfile(root .. file .. ".lua"))("ForeverPaulraphDE", addon) end
local clock = 100
GetTime = function() return clock end
time = function() return 1000 end
GetMoney = function() return 1000000 end
local db = addon.model.initialize({})
for _, r in ipairs(addon.config.reagents) do db.prices[r.id] = {price = 10000, at = time()} end
local scanner = addon.Scanner.new(db)
scanner:setAuctionOpen(true)
ForeverForgeAuction = nil
assert(loadfile(root .. "ForeverForge.lua"))("ForeverPaulraphDE", addon)
assert(not addon.foreverForge.detect() and not addon.foreverForge.busy())
local session = addon.Session.new(db)
local sniper = addon.Sniper.new(scanner, session)
local key = {itemID = 123}
local row = {auctionID = 1, quantity = 1, containsOwnerItem = false, buyoutAmount = 10000, itemLink = "item:123"}
GetItemInfo = function() return "Test Sword", "item:123", 2, 58, 53, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 0, 2 end
Enum = {AuctionHouseSortOrder = {Price = 0, Name = 1}, AuctionHouseFilter = {UncommonQuality = 8}}
local bids, browse, searches = 0, 0, 0
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return true end,
    SendBrowseQuery = function() browse = browse + 1 end,
    GetBrowseResults = function() return {{itemKey = key, minPrice = 10000}} end,
    GetItemKeySampleLink = function() return "item:123" end,
    SendSearchQuery = function() searches = searches + 1 end,
    GetNumItemSearchResults = function() return 1 end,
    GetItemSearchResultInfo = function() return row end,
    PlaceBid = function(id, cost) assert(id == 1 and cost == 10000); bids = bids + 1 end,
}
sniper:start(); sniper:tick(); assert(browse == 1 and bids == 0)
sniper:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); clock = clock + 4; sniper:tick(); assert(searches == 1)
sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", key); assert(sniper.candidate and bids == 0)
sniper:tick(); assert(bids == 0)
row.buyoutAmount = 11000; sniper:buy(); assert(bids == 0 and not sniper.candidate)
row.buyoutAmount = 10000; sniper.candidate = sniper:entry(key, row); sniper:buy(); sniper:buy(); assert(bids == 1 and session:current().spent == 0)
assert(not session:confirm(2)); sniper:confirm(1); sniper:confirm(1); assert(session:current().spent == 10000 and #session:current().purchases == 1)
assert(session:remaining() == 490000)
row.containsOwnerItem = true; assert(not sniper:entry(key, row)); row.containsOwnerItem = false
for _, r in ipairs(addon.config.reagents) do db.prices[r.id].at = 0 end
assert(not sniper:entry(key, row))
print("Mock native browse, detail search, changed price, manual purchase, duplicate prevention, confirmation, budget, ownership and staleness: PASS")

local function testBrowseFallbackAndRefresh()
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id].at = time() end
    local originalGet = GetItemInfo
    GetItemInfo = function(item)
        if item == 123 then return nil end
        return originalGet(item)
    end
    C_AuctionHouse.GetItemKeySampleLink = nil
    local loadRequests = 0
    C_Item = {RequestLoadItemDataByID = function(id) assert(id == 123); loadRequests = loadRequests + 1 end}
    sniper:stop()
    sniper:start()
    clock = clock + 4
    sniper:tick()
    sniper:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(#sniper.keys == 1 and loadRequests == 1)
    local refreshed = 0
    C_AuctionHouse.HasSearchResults = function() return true end
    C_AuctionHouse.RefreshItemSearchResults = function(k) assert(k == key); refreshed = refreshed + 1 end
    clock = clock + 4
    sniper:tick()
    assert(refreshed == 1)
    sniper:receive("ITEM_SEARCH_RESULTS_UPDATED", key)
    assert(not sniper.candidate and bids == 1)
    row.auctionID = 99
    assert(sniper:entry(key, row))
    row.auctionID = 1
    sniper:stop()
    GetItemInfo = originalGet
    C_Item = nil
end

testBrowseFallbackAndRefresh()

local function testBrowsePagination()
    local page = 1
    C_AuctionHouse.GetBrowseResults = function()
        return page == 1 and {} or {{itemKey = key, minPrice = 10000}}
    end
    C_AuctionHouse.HasFullBrowseResults = function() return page == 2 end
    C_AuctionHouse.RequestMoreBrowseResults = function() page = 2 end
    sniper:start()
    clock = clock + 4
    sniper:tick()
    sniper:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(sniper.moreBrowse)
    clock = clock + 4
    sniper:tick()
    assert(page == 2)
    sniper:receive("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    assert(#sniper.keys == 1 and not sniper.moreBrowse)
    sniper:stop()
end

testBrowsePagination()
print("PASS: uncached item metadata, cached search refresh and browse pagination")

local function testAutomaticSessionAndRefresh()
    local startClock = clock
    time = function() return 1000 + clock - startClock end
    local fresh = addon.model.initialize({sessionBudget = 25})
    assert(fresh.refreshMinutes == 2)
    local market = addon.Scanner.new(fresh)
    market:setAuctionOpen(true)
    local history = addon.Session.new(fresh)
    local native = addon.Sniper.new(market, history)
    local queries = 0
    addon.auction.query = function() queries = queries + 1 end
    addon.auction.results = function() return 10000, 1, true end
    C_AuctionHouse.GetBrowseResults = function() return {} end
    native:start()
    local active = history:current()
    assert(active and active.budget == 250000 and not active.ended)
    native:tick()
    assert(native.refreshing and market.mode == "once")
    for _, reagent in ipairs(addon.config.reagents) do
        clock = clock + 4
        native:tick()
        assert(market.pending.id == reagent.id)
        market:receive("commodity", reagent.id)
    end
    assert(queries == 6 and market.mode == "idle")
    native:tick()
    assert(not native.refreshing and native.running and history:current() == active)
    local due = native.refreshAt
    assert(due == clock + 120)
    clock = due
    native:tick()
    assert(native.refreshing and not native.candidate and history:current() == active)
    native:stop()
    assert(active.ended and market.mode == "idle" and not native.running)
    native:start()
    assert(history:current() ~= active and #fresh.nativeSessions == 2)
    native:stop()
    assert(history:merge(2) and #fresh.nativeSessions == 1 and history:current().budget == 500000)
    native:start()
    local pendingSession = history:current()
    assert(history:reserve({id = 777, name = "Test", cost = 10000, revenue = 20000}))
    native:stop()
    assert(pendingSession.ended and not history:merge(2))
    native:start()
    assert(native.running)
    native:stop()
    native:confirm(777)
    assert(pendingSession.spent == 10000 and pendingSession.revenue == 20000)
    assert(history:merge(2) and history:current().spent == 10000 and #history:current().purchases == 1)
end

testAutomaticSessionAndRefresh()
print("PASS: automatic sessions, scheduled single-cycle refresh, stop during refresh, pending confirmation and session merging")

local function testFastGroupedEquipment()
    local db = addon.model.initialize({})
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    local market = addon.Scanner.new(db)
    market:setAuctionOpen(true)
    local history = addon.Session.new(db)
    local native = addon.Sniper.new(market, history)
    local ready, queries = true, 0
    C_AuctionHouse.IsThrottledMessageSystemReady = function() return ready end
    C_AuctionHouse.SendBrowseQuery = function() queries = queries + 1 end
    C_AuctionHouse.GetBrowseResults = function() return {{itemKey = key, minPrice = 10000}} end
    C_AuctionHouse.HasFullBrowseResults = function() return true end
    C_AuctionHouse.HasSearchResults = function() return false end
    C_AuctionHouse.SendSearchQuery = function() queries = queries + 1 end
    C_AuctionHouse.GetItemKeySampleLink = function() return "item:123" end
    C_AuctionHouse.GetNumItemSearchResults = function() return 1 end
    C_AuctionHouse.GetItemSearchResultInfo = function() return row end
    row.quantity = 7
    row.itemLink = nil
    native:start()
    native:refresh()
    assert(queries == 1)
    native:refresh()
    assert(queries == 1)
    native:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    native:refresh()
    assert(queries == 1)
    clock = clock + 1
    ready = false
    native:refresh()
    assert(queries == 1)
    ready = true
    native:refresh()
    assert(queries == 2)
    native:receive("ITEM_SEARCH_RESULTS_UPDATED", key)
    assert(native.candidate and native.candidate.cost == 10000 and native.candidate.link == "item:123")
    assert(native.diagnostics:find("1 eligible", 1, true))
    native:refresh()
    assert(queries == 2)
    native:buy()
    assert(bids == 2 and history:current().spent == 0)
    native:confirm(1)
    assert(history:current().spent == 10000)
    GetItemInfo = function() return "Test Armor", "item:124", 2, 63, 58, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 0, 4 end
    local armor = {auctionID = 2, buyoutAmount = 10000, itemLink = "item:124", quantity = 4}
    assert(native:entry({itemID = 124}, armor))
    GetItemInfo = function() return "Stackable", "item:125", 2, 63, 58, "Armor", "Cloth", 20, "INVTYPE_CHEST", 1, 0, 4 end
    local entry, reason = native:entry({itemID = 125}, {auctionID = 3, buyoutAmount = 10000, itemLink = "item:125", quantity = 4})
    assert(not entry and reason == "type")
    native:stop()
end

testFastGroupedEquipment()
print("PASS: grouped equipment, missing link fallback, refresh throttle, manual purchase, experimental armor and stackable rejection")

local function testDeferredReview()
    local db = addon.model.initialize({sessionBudget = 25})
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    local market = addon.Scanner.new(db)
    market:setAuctionOpen(true)
    local history = addon.Session.new(db)
    local native = addon.Sniper.new(market, history)
    native:start()
    local active = history:current()
    local first = {id = 810, cost = 10000, revenue = 20000, requestedAt = time()}
    local second = {id = 811, cost = 20000, revenue = 30000, requestedAt = time()}
    assert(history:reserve(first) and history:reserve(second))
    assert(not history:reserve(first) and history:remaining() == 220000)
    assert(not history:review(active, first, true))
    local queries = 0
    C_AuctionHouse.SendBrowseQuery = function() queries = queries + 1 end
    clock = clock + 1
    native:tick()
    assert(queries == 1 and native.running and history:current() == active)
    native:stop()
    assert(active.ended and #active.pending == 2)
    native:start()
    assert(native.running and history:current() ~= active)
    native:confirm(811)
    native:confirm(811)
    assert(active.spent == 20000 and #active.pending == 1 and history:current().spent == 0)
    assert(history:review(active, first, false) and not history:review(active, first, true))
    assert(#active.pending == 0 and active.spent == 20000)
    local migrated = addon.Session.new({nativeSessions = {active}, nativePending = first})
    assert(#migrated:current().pending == 1 and not migrated.db.nativePending)
    assert(migrated:review(active, first, true) and active.spent == 30000)
end

testDeferredReview()
print("PASS: deferred review, reserved budget, continued scanning, cross-session confirmations and migration")

local function testTierFiltersAndLowGold()
    local db = addon.model.initialize({sessionBudget = 50})
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    local market = addon.Scanner.new(db)
    market:setAuctionOpen(true)
    local history = addon.Session.new(db)
    local native = addon.Sniper.new(market, history)
    local gold = 12000
    -- The prices here are far below the limits; do not pause for the low gold.
    local minimumFunds = addon.config.minimumFunds
    addon.config.minimumFunds = 0
    GetMoney = function() return gold end
    GetItemInfo = function(link)
        if link == "item:unknown" or link == 999 then error("Unknown item status") end
        if link == "item:bad" then return "Bad", nil, 2, 55, "unknown" end
        return "Test Sword", "item:123", 2, 58, 53, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 0, 2
    end
    local unknownKey = {itemID = 999}
    C_AuctionHouse.GetItemKeySampleLink = function(k)
        if k.itemID == 999 then error("Unknown item status") end
        return "item:123"
    end
    C_AuctionHouse.GetBrowseResults = function()
        return {
            false,
            {itemKey = {itemID = "invalid"}, minPrice = 1},
            {itemKey = unknownKey, minPrice = 10000},
            {itemKey = key, minPrice = 13000},
        }
    end
    C_AuctionHouse.HasFullBrowseResults = function() return true end
    C_AuctionHouse.SendBrowseQuery = function() end
    C_AuctionHouse.HasSearchResults = function() return false end
    C_AuctionHouse.SendSearchQuery = function() end
    C_AuctionHouse.GetNumItemSearchResults = function() return 5 end
    C_AuctionHouse.GetItemSearchResultInfo = function(k, i)
        if k.itemID == 999 or i == 1 then error("Unknown item status") end
        if i == 2 then return {auctionID = 401, buyoutAmount = 10000, itemLink = "item:unknown"} end
        if i == 3 then return {auctionID = 402, buyoutAmount = 10000, itemLink = "item:bad"} end
        if i == 4 then return {auctionID = 403, buyoutAmount = 13000, itemLink = "item:123"} end
        return {auctionID = 404, buyoutAmount = 10000, itemLink = "item:123"}
    end
    for _, formula in ipairs(addon.config.formulas) do
        assert(native:tierEnabled(formula.group, formula.level))
    end
    native:start()
    local active = history:current()
    local limits = native:limits()
    assert(limits["Weapons51–55"].cap > gold)
    native:tick()
    native:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(#native.keys == 2 and native.keys[1] == unknownKey and native.keys[2] == key)
    clock = clock + 1
    native:tick()
    native:receive("ITEM_SEARCH_RESULTS_UPDATED", unknownKey)
    assert(not native.candidate and native.running)
    clock = clock + 1
    native:tick()
    native:receive("ITEM_SEARCH_RESULTS_UPDATED", key)
    assert(native.running and not active.ended and history:current() == active)
    assert(native.candidate and native.candidate.id == 404 and native.candidate.cost < gold)
    assert(native.diagnostics:find("1 bag gold", 1, true) and native.diagnostics:find("3 metadata", 1, true))
    gold = 9000
    native:buy()
    assert(not native.candidate and #active.pending == 0)
    gold = 12000
    local entry = native:entry(key, {auctionID = 405, buyoutAmount = 10000, itemLink = "item:123"})
    assert(entry)
    native.candidate = entry
    assert(native:setTier("Weapons", "51–55", false))
    assert(not native.candidate and native.running and history:current() == active)
    local disabled, reason = native:entry(key, {auctionID = 405, buyoutAmount = 10000, itemLink = "item:123"})
    assert(not disabled and reason == "tier")
    assert(not addon.model.initialize(db).sniperTiers["Weapons51–55"])
    for _, formula in ipairs(addon.config.formulas) do native:setTier(formula.group, formula.level, false) end
    clock = clock + 1
    native:tick()
    assert(native.running and history:current() == active and not native.request)
    native:setTier("Weapons", "51–55", true)
    assert(native:entry(key, {auctionID = 405, buyoutAmount = 10000, itemLink = "item:123"}))
    local enabledLimits = native:limits()
    for _, formula in ipairs(addon.config.formulas) do
        local id = formula.group .. formula.level
        assert((enabledLimits[id] ~= nil) == (id == "Weapons51–55"))
    end
    native.keys, native.index = {key}, 1
    C_AuctionHouse.HasSearchResults = function() error("Unknown item status") end
    clock = clock + 1
    local ok, err = pcall(native.tick, native)
    assert(not ok)
    native:recover(err)
    assert(native.running and not active.ended and native.nextAt == clock + addon.config.timeoutBackoff)
    assert(native.diagnostics:find("Unknown item status", 1, true) and not native.request)
    C_AuctionHouse.HasSearchResults = function() return false end
    clock = native.nextAt
    native:tick()
    assert(native.running and native.request and native.request.kind == "browse")
    native:stop()
    for _, formula in ipairs(addon.config.formulas) do native:setTier(formula.group, formula.level, false) end
    native:start()
    assert(not native.running and #db.nativeSessions == 1)
    addon.config.minimumFunds = minimumFunds
    GetMoney = function() return 1000000 end
end

testTierFiltersAndLowGold()
print("PASS: unknown item status, malformed metadata, low bag gold with higher threshold, six persistent tier filters and session recovery")

local function testTierCheckboxes()
    InCombatLockdown = function() return false end
    ClearOverrideBindings = function() end
    assert(loadfile(root .. "KeyBinding.lua"))("ForeverPaulraphDE", addon)
    assert(loadfile(root .. "BuyKey.lua"))("ForeverPaulraphDE", addon)
    assert(loadfile(root .. "SniperView.lua"))("ForeverPaulraphDE", addon)
    local previousCreateFrame = CreateFrame
    local checks = {}
    local function noop() end
    local function control()
        return setmetatable({
            children = {},
            GetChildren = function(self) return (table.unpack or unpack)(self.children) end,
            IsVisible = function(self) return self.visible ~= false end,
            SetScript = function(self, event, callback) self[event] = callback end,
            CreateFontString = function() return control() end,
            GetHighlightTexture = function() return control() end,
            SetCheckedTexture = function(self, texture) self.checkedTexture = texture end,
            SetSize = function(self, width, height) self.width, self.height = width, height end,
            SetShown = function(self, shown) self.shown = shown end,
            SetFDECaption = function(self, caption) self.caption = caption end,
            SetFDEStyle = function(self, style) self.style = style end,
            SetChecked = function(self, checked) self.checked = checked end,
            GetChecked = function(self) return self.checked end,
            SetText = function(self, text) self.text = text end,
            GetText = function(self) return self.text end,
            SetEnabled = function(self, enabled) self.enabled = enabled end,
            IsEnabled = function(self) return self.enabled end,
        }, {__index = function() return noop end})
    end
    CreateFrame = function(kind, _, parent)
        local frame = control()
        if parent then parent.children[#parent.children + 1] = frame end
        if kind == "CheckButton" then checks[#checks + 1] = frame end
        return frame
    end
    local widgets = {
        text = control,
        button = function(parent, _, _, _, width, callback, _, _, height)
            local frame = CreateFrame("Button", nil, parent)
            frame:SetScript("OnClick", callback)
            frame:SetSize(width, height or 22)
            return frame
        end,
        panel = noop,
        statusPanel = function() return control(), control() end,
    }
    local db = addon.model.initialize({})
    local market = addon.Scanner.new(db)
    local session = addon.Session.new(db)
    local native = addon.Sniper.new(market, session)
    local view = addon.SniperView.new(control(), native, session, widgets, {green = {1, 1, 1}, muted = {1, 1, 1}, gold = {1, 1, 1}, orange = {1, 1, 1}, price = {1, 1, 1}})
    local expandedHeight = view.height
    view.filters.header.OnClick()
    assert(not view.filters.body.shown and view.height == expandedHeight - 78)
    view.limits.header.OnClick()
    assert(not view.limits.body.shown and view.height == expandedHeight - 149)
    view.filters.header.OnClick()
    view.limits.header.OnClick()
    assert(view.height == expandedHeight)
    assert(view.foundSound.caption == "Found: Whisper" and view.boughtSound.caption == "Bought: Quest complete" and view.missedSound.caption == "Missed: Abandon quest")
    assert(#checks == 6)
    for _, check in ipairs(checks) do
        assert(check.checked and check.checkedTexture and check.width == 22 and check.height == 22)
    end
    assert(view.start.width == view.stop.width and view.start.width == view.continue.width and view.start.height > view.refresh.height)
    assert(view.buy.height == view.skip.height and view.buy.height > view.start.height)
    session:start(50)
    native.candidate = {id = 1, name = "Test Sword", group = "Weapons", level = 53, cost = 10000, revenue = 12345}
    session:report(native.candidate)
    view:render()
    assert(view.item.text == "Test Sword" and view.message.text == "")
    assert(view.profit.text == "+" .. addon.model.money(2345) and view.details.text == "Weapons 51–55  |  " .. addon.model.money(10000))
    -- Shown, but it cannot be bought while the Sniper is stopped.
    assert(view.buy.enabled == false and view.buy.style == "normal" and view.hint.text == "")
    assert(view.earned.text:find(addon.model.money(2345) .. " found (1)", 1, true))
    native.candidate = nil
    view:render()
    assert(view.profit.text == "" and view.details.text == "" and view.item.text == "No opportunity ready" and view.message.text ~= "")
    session:finish()
    for index, check in ipairs(checks) do
        check.checked = false
        check.OnClick(check)
        local formula = addon.config.formulas[index]
        assert(not native:tierEnabled(formula.group, formula.level))
    end
    assert(view.status.text == "Select at least one equipment tier")
    checks[5].checked = true
    checks[5].OnClick(checks[5])
    assert(native:tierEnabled("Weapons", "51–55"))
    assert(not native:tierEnabled("Armor", "51–55"))
    assert(addon.model.initialize(db).sniperTiers["Weapons51–55"])
    assert(not view.filters.header.caption:find("Changes applied", 1, true))
    native.running = true
    checks[1].checked = true
    checks[1].OnClick(checks[1])
    assert(view.filters.header.caption:find("Changes applied", 1, true))
    clock = clock + 4
    view:render()
    assert(view.filters.header.caption:find("Changes applied", 1, true))
    checks[1].checked = false
    checks[1].OnClick(checks[1])
    clock = clock + 4
    view:render()
    assert(view.filters.header.caption:find("Changes applied", 1, true))
    clock = clock + 1
    view:render()
    assert(not view.filters.header.caption:find("Changes applied", 1, true))
    -- Out of budget: offers more gold under the tile, in place of Skip, and the budget box can be used.
    session:start(50)
    native.scanner.db.sessionBudget = 50
    assert(view.skip.shown and not view.addBudget[1].shown)
    local boxEnabled
    view.budgetInput.Enable, view.budgetInput.Disable = function() boxEnabled = true end, function() boxEnabled = false end
    native.paused = {at = clock, alertAt = clock, short = "budget", needed = 9000}
    view:render()
    assert(boxEnabled and not view.skip.shown and view.addBudget[1].shown and view.buy.style == "paused")
    assert(view.item.text:find("Out of budget", 1, true) and view.message.text:find("Add gold below", 1, true))
    view.budgetInput.text = "70"
    view.addBudget[2].OnClick()
    assert(session:current().budget == 750000 and db.sessionBudget == 75 and view.budgetInput.text == "75")
    view.budgetInput.text = "90"
    view.budgetInput.OnEditFocusLost(view.budgetInput)
    assert(session:current().budget == 900000 and db.sessionBudget == 90)
    session:reserve({id = 5, cost = 100, revenue = 200})
    view:render()
    assert(view.message.text:find("held by unconfirmed", 1, true))
    native.paused.short = "bags"
    view:render()
    assert(not boxEnabled and not view.skip.shown and not view.addBudget[1].shown and view.item.text:find("in your bags", 1, true))
    native.paused = {at = clock - 65, reason = "its sniper is running"}
    view:render()
    assert(view.item.text == "Paused for ForeverForge" and view.message.text:find("1:05: its sniper is running", 1, true))
    native.paused = nil
    native.refreshAt, native.candidate = clock + 100, {id = 2, name = "Test Sword", group = "Weapons", level = 53, cost = 10000, revenue = 12345}
    view:render()
    assert(view.buy.enabled and view.buy.style == "start" and view.hint.text ~= "" and view.skip.shown)
    native.candidate = nil
    -- Not while searching.
    view.budgetInput.text = "95"
    view.budgetInput.OnEditFocusLost(view.budgetInput)
    assert(session:current().budget == 900000 and view.budgetInput.text == "90")
    session:settle(session:current(), session:current().pending[1], false)
    session:finish()
    native.running = false
    view:render()
    local purchases = 0
    native.buy = function(self)
        purchases = purchases + 1
        self.candidate = nil
    end
    -- Every scroll or click buys the item last shown, once.
    local function found()
        native.candidate = {}
        view.offer = native.candidate
    end
    found()
    view.buy.OnMouseWheel(view.buy, 1)
    assert(purchases == 1)
    view.buy.OnMouseWheel(view.buy, -1)
    assert(purchases == 1)
    found()
    view.buy.OnMouseWheel(view.buy, -1)
    assert(purchases == 2)
    found()
    view.buy.OnClick(view.buy)
    assert(purchases == 3)
    found()
    view.offer = nil
    view.buy.OnMouseWheel(view.buy, 1)
    assert(purchases == 3)
    found()
    view.buy.OnMouseWheel(view.buy, 0)
    assert(purchases == 3)
    found()
    view.frame.OnMouseWheel(view.frame, 1)
    assert(purchases == 4)
    found()
    view.refresh.OnMouseWheel(view.refresh, -1)
    assert(purchases == 5)
    found()
    checks[1].OnMouseWheel(checks[1], 1)
    assert(purchases == 6)
    -- Also from another tab, but never an item that has not been shown yet.
    found()
    view.frame.visible = false
    view.frame.OnMouseWheel(view.frame, 1)
    assert(purchases == 7)
    found()
    native.candidate = {}
    view.frame.OnMouseWheel(view.frame, 1)
    view.purchase()
    assert(purchases == 7)
    -- Neither does the buy key, however often it is pressed.
    for _ = 1, 3 do
        clock = clock + 1
        view.press()
    end
    assert(purchases == 7)
    -- The buy key goes on to an identical listing at once; one press arriving twice still buys once.
    local usualBuy, usualBuyable = native.buy, native.buyable
    native.buyable = function(self) return self.candidate end
    native.buy = function(self, direct)
        assert(direct == true)
        purchases = purchases + 1
        self.candidate = {}
    end
    found()
    clock = clock + 1
    view.press(); view.press()
    assert(purchases == 8)
    clock = clock + addon.config.keyPressGap + 0.01
    view.press()
    assert(purchases == 9)
    native.buy, native.buyable = usualBuy, usualBuyable
    -- Only an affordable item is on offer.
    session:start(50)
    native.running, native.refreshAt, native.candidate = true, clock + 100, {cost = 500000}
    assert(view:updateOffer() == native.candidate)
    native.candidate.cost = 500001
    assert(not view:updateOffer())
    native.running, native.candidate = false, nil
    session:finish()
    CreateFrame = previousCreateFrame
end

local function testAlertSound()
    local played = {}
    local previousPlay, previousKit = PlaySound, SOUNDKIT
    PlaySound = function(id, channel) played[#played + 1] = {id, channel} end
    SOUNDKIT = {TELL_MESSAGE = 5000}
    local db = addon.model.initialize({})
    assert(db.alertSound == "whisper" and addon.model.initialize({alertSound = "gone"}).alertSound == "whisper")
    local native = addon.Sniper.new(addon.Scanner.new(db), addon.Session.new(db))
    native.running, native.refreshAt = true, GetTime() + 100
    local key, found = {itemID = 1}, nil
    native.limits = function() return {}, 0 end
    native.entry = function() if found then return found end return nil, "price" end
    local previousAH = C_AuctionHouse
    C_AuctionHouse = {GetNumItemSearchResults = function() return 3 end, GetItemSearchResultInfo = function() return {} end}
    local function results()
        native.request = {kind = "item", key = key, at = GetTime()}
        native:receive("ITEM_SEARCH_RESULTS_UPDATED", key)
    end
    results()
    assert(#played == 0)
    -- One sound per opportunity, however many listings match.
    found = {cost = 1, revenue = 2}
    results()
    assert(native.candidate and #played == 1 and played[1][1] == 5000 and played[1][2] == "Master")
    -- Changing the sound previews it, uses the fallback ID and is saved.
    native:nextSound("alertSound")
    assert(#played == 2 and played[2][1] == 8960 and addon.model.initialize(db).alertSound == "ready")
    for _ = 1, 5 do native:nextSound("alertSound") end
    assert(db.alertSound == "off" and #played == 6)
    results()
    assert(#played == 6)
    native:nextSound("alertSound")
    assert(db.alertSound == "whisper" and #played == 7)
    -- A purchase plays its own sound, once, and only when the game confirms it.
    local session = native.session
    assert(db.buySound == "quest" and addon.model.initialize({buySound = "gone"}).buySound == "quest" and session:start(50))
    assert(session:reserve({id = 71, key = key, name = "Belt", group = "Armor", level = 46, cost = 1, revenue = 2}))
    native:confirm(99)
    assert(#played == 7)
    native:confirm(71)
    native:confirm(71)
    assert(#played == 8 and played[8][1] == 878)
    native:nextSound("buySound")
    native:nextSound("buySound")
    assert(db.buySound == "off" and db.alertSound == "whisper" and #played == 9)
    session:reserve({id = 72, key = key, name = "Belt", group = "Armor", level = 46, cost = 1, revenue = 2})
    native:confirm(72)
    assert(#played == 9 and #session:current().purchases == 2)
    -- No sound when the listing cannot be bought because a price refresh can no longer wait.
    native.refreshAt = GetTime() - addon.config.refreshGrace
    results()
    assert(#played == 9)
    -- A failing sound must not break the search.
    PlaySound = function() error("sound") end
    native.refreshAt = GetTime() + 100
    results()
    assert(native.candidate)
    PlaySound, SOUNDKIT, C_AuctionHouse = previousPlay, previousKit, previousAH
end

testAlertSound()

local function testSoundFocus()
    local previousGet, previousSet, previousTimer = GetCVar, SetCVar, C_Timer
    local original = {Sound_EnableMusic = "1", Sound_EnableAmbience = "1", Sound_EnableSFX = "1", Sound_SFXVolume = "0.8", Sound_MasterVolume = "0.10000000149012"}
    local cvars, timers = {}, {}
    for name, value in pairs(original) do cvars[name] = value end
    GetCVar = function(name) return cvars[name] end
    SetCVar = function(name, value) cvars[name] = value end
    C_Timer = {After = function(_, callback) timers[#timers + 1] = callback end}
    local function restored()
        for name, value in pairs(original) do
            if math.abs(tonumber(cvars[name]) - tonumber(value)) > 0.0001 then return false end
        end
        return true
    end
    local db = addon.model.initialize({soundFocus = "loud"})
    assert(db.soundFocus == 0)
    local market = addon.Scanner.new(db)
    market.opened = true
    local native = addon.Sniper.new(market, addon.Session.new(db))
    -- Off changes nothing.
    native:start()
    assert(native.running and restored())
    native:stop()
    -- Choosing a level while idle is only a preview.
    native:nextFocus()
    assert(db.soundFocus == 0.25 and cvars.Sound_EnableMusic == "0" and cvars.Sound_MasterVolume == "0.25")
    timers[1]()
    assert(restored() and not db.soundBefore)
    -- A preview still running when the session starts must not end the focus.
    native:nextFocus()
    native:start()
    timers[2]()
    assert(db.soundFocus == 0.5 and cvars.Sound_MasterVolume == "0.5" and cvars.Sound_EnableAmbience == "0" and cvars.Sound_SFXVolume == "1")
    -- Changing it during a session applies at once and keeps the original values.
    native:nextFocus()
    assert(db.soundFocus == 1 and cvars.Sound_MasterVolume == "1" and #timers == 2)
    native:stop()
    assert(restored())
    -- What the player changes in the meantime is kept.
    native:start()
    cvars.Sound_MasterVolume = "0.3"
    native:stop()
    assert(cvars.Sound_MasterVolume == "0.3" and cvars.Sound_EnableMusic == "1")
    cvars.Sound_MasterVolume = original.Sound_MasterVolume
    -- Turning it off during a session restores, and a leftover is repaired at the next login.
    native:start()
    native:nextFocus()
    assert(db.soundFocus == 0 and restored())
    native:stop()
    db.soundFocus = 0.5
    native:start()
    assert(not restored())
    addon.SoundFocus.new(addon.model.initialize(db))
    assert(restored())
    native:stop()
    -- Never quieter than the player's own volume; malformed saved values are ignored.
    cvars.Sound_MasterVolume = "0.9"
    native:start()
    assert(cvars.Sound_MasterVolume == "0.9")
    native:stop()
    assert(cvars.Sound_MasterVolume == "0.9")
    addon.SoundFocus.new({soundFocus = 0, soundBefore = {Sound_MasterVolume = "x"}})
    addon.SoundFocus.new({soundFocus = 0, soundBefore = 5})
    assert(cvars.Sound_MasterVolume == "0.9")
    GetCVar, SetCVar, C_Timer = previousGet, previousSet, previousTimer
end
testSoundFocus()

local function testContinue()
    local db = addon.model.initialize({sessionBudget = 10})
    local market = addon.Scanner.new(db)
    market.opened = true
    local session = addon.Session.new(db)
    local native = addon.Sniper.new(market, session)
    assert(not session:continuable(10))
    native:start(true)
    assert(not native.running and native.status == "No session to continue")
    native:start()
    local first = session:current()
    local function buy(id, cost, confirmed)
        assert(session:reserve({id = id, key = {itemID = 1}, name = "Belt", group = "Armor", level = 46, cost = cost, revenue = cost + 100}))
        if confirmed then assert(session:confirm(id)) end
    end
    buy(1, 60000, true)
    buy(2, 10000)
    native:stop()
    assert(first.ended and session:available() == 0 and session:continuable(10) == 30000)
    -- Continuing keeps the purchases, what is reserved and the totals.
    native:start(true)
    assert(native.running and session:current() == first and #db.nativeSessions == 1 and not first.ended)
    assert(session:available() == 30000 and first.spent == 60000 and #first.purchases == 1 and #first.pending == 1)
    native:stop()
    -- The budget in the box is the new total. If it is already used, nothing changes.
    db.sessionBudget = 7
    native:start(true)
    assert(not native.running and first.ended and first.budget == 100000 and native.status == "Budget already used — raise it to continue")
    db.sessionBudget = 20
    -- After a reload the last session can still be continued, and a late confirmation still counts.
    local reloaded = addon.Session.new(db)
    local again = addon.Sniper.new(market, reloaded)
    again:start(true)
    assert(again.running and reloaded:available() == 130000)
    assert(reloaded:confirm(2) and reloaded:available() == 130000 and first.spent == 70000)
    -- Repeating Continue while running does nothing, and starting anew keeps the old session.
    again:start(true)
    again:stop()
    again:start()
    assert(#db.nativeSessions == 2 and reloaded:available() == 200000 and first.ended and #first.purchases == 2)
    again:stop()
end
testContinue()
print("PASS: the last session continues with its purchases, reserved money and budget")
print("PASS: sound focus previews, applies while sniping and restores the player's settings")
print("PASS: alert sound plays once per buyable opportunity, previews, turns off and is saved; confirmed purchases play their own")

testTierCheckboxes()
print("PASS: six Sniper checkbox controls, correct tier mapping and saved selection")

-- Item level decides what an item disenchants into, even when its required level belongs to a higher tier.
local function testTierFromItemLevel()
    local model = addon.model
    local db = model.initialize({sessionBudget = 50})
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
    local swordKey = {itemID = 274517, itemLevel = 56, itemSuffix = 0, battlePetSpeciesID = 0}
    local id = addon.Watchlist.identity(swordKey)
    db.watch = {[id] = {key = swordKey, name = "Unerring Purpose", group = "Weapons", band = "56–60", bought = 6, profit = 1, at = 1}}
    local market = addon.Scanner.new(db)
    market:setAuctionOpen(true)
    local native = addon.Sniper.new(market, addon.Session.new(db))
    assert(native.watch.db.watch[id].band == "51–55")
    local required, itemLevel = 56, 56
    GetItemInfo = function() return "Unerring Purpose", "item:274517", 2, itemLevel, required, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 0, 2 end
    GetMoney = function() return 10000000 end
    native:start()
    local limits = native:limits()
    local low, high = limits["Weapons51–55"], limits["Weapons56–60"]
    assert(low.cap < high.cap)
    local listing = {auctionID = 9001, buyoutAmount = low.cap + 1, itemLink = "item:274517"}
    local entry, reason = native:entry(swordKey, listing)
    assert(not entry and reason == "price")
    listing.buyoutAmount = low.cap
    entry = native:entry(swordKey, listing)
    assert(entry.band == "51–55" and entry.revenue == low.revenue and entry.level == 56 and model.entryBand(entry) == "51–55")
    -- Found by the 56–60 search, but too expensive for its own tier: not queued, and not that search's cheapest item.
    C_AuctionHouse.GetItemKeySampleLink = function() return "item:274517" end
    C_AuctionHouse.GetBrowseResults = function() return {{itemKey = swordKey, minPrice = low.cap + 1}} end
    native.browseTier, native.seenKeys, native.floorSeen, native.keys = "Weapons56–60", {}, false, {}
    native.request = {kind = "browse", at = GetTime()}
    native:receive("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(#native.keys == 0 and not native.floorSeen)
    -- The usual difference of 5 keeps the tier; item levels outside the formulas are rejected.
    native.metadata, itemLevel = {}, 61
    assert(select(2, native:valuation("item:274517")).band == "56–60")
    native.metadata, itemLevel = {}, 50
    assert(select(2, native:valuation("item:274517")) == "level")
    native.metadata, itemLevel = {}, 66
    assert(select(2, native:valuation("item:274517")) == "level")
    -- Purchases saved without an item level use the one in their key, or else the required level.
    assert(model.entryBand({key = swordKey, level = 56}) == "51–55")
    assert(model.entryBand({key = {itemID = 1}, level = 56}) == "56–60" and model.entryBand({level = 56}) == "56–60")
    local materials = addon.Materials.new(db)
    assert(materials:worth({{key = swordKey, group = "Weapons", level = 56}}) == low.revenue)
    native:stop()
end

testTierFromItemLevel()
print("PASS: tier chosen by item level, saved high priority items and purchases corrected")

-- The buy key is bound only while the Sniper runs, and one press buys once.
local function testBuyKey()
    local saved = {CreateFrame, C_Timer, UIParent, GetBindingText}
    local bound, combat, held, timers, flashes = nil, false, "", {}, 0
    CreateFrame = function()
        return {scripts = {}, RegisterForClicks = function() end, SetScript = function(self, name, callback) self.scripts[name] = callback end}
    end
    C_Timer = {After = function(_, callback) timers[#timers + 1] = callback end}
    InCombatLockdown = function() return combat end
    ClearOverrideBindings = function() assert(not combat); bound = nil end
    SetOverrideBindingClick = function(_, priority, key, name) assert(not combat and priority and name == "ForeverPaulraphDEBuyButton"); bound = key end
    IsAltKeyDown = function() return held:find("ALT", 1, true) ~= nil end
    IsControlKeyDown = function() return held:find("CTRL", 1, true) ~= nil end
    IsShiftKeyDown = function() return held:find("SHIFT", 1, true) ~= nil end
    local native, purchases = {running = false, scanner = {db = addon.model.initialize({buyKey = 5})}}, 0
    local db = native.scanner.db
    assert(db.buyKey == nil)
    local key = addon.BuyKey.new(native, function() purchases = purchases + 1 end)
    local control = {scripts = {}, RegisterForClicks = function() end, SetPropagateKeyboardInput = function() end}
    function control:SetScript(name, callback) self.scripts[name] = callback end
    function control:SetFDECaption(value) self.caption = value end
    function control:SetFDEStyle(value) self.style = value end
    function control:EnableKeyboard(value) self.keyboard = value end
    local switch = {SetScript = function(self, _, callback) self.click = callback end, SetAlpha = function() end}
    function switch:SetFDECaption(value) self.caption = value end
    function switch:SetFDEStyle(value) self.style = value end
    function switch:SetEnabled(value) self.enabled = value end
    key:attach(control, switch)
    assert(switch.enabled == false and switch.caption == "Off")
    local click, press = control.scripts.OnClick, control.scripts.OnKeyDown
    assert(control.caption == "Buy key: None" and not control.keyboard)
    -- Keys are only read after a click, and a lone modifier waits for the rest.
    press(control, "F")
    assert(not db.buyKey)
    click(control, "LeftButton")
    assert(control.keyboard and control.caption == "Press a key...")
    held = "CTRL SHIFT"
    press(control, "LSHIFT")
    assert(control.keyboard and not db.buyKey)
    press(control, "F")
    held = ""
    assert(db.buyKey == "CTRL-SHIFT-F" and not control.keyboard and control.caption == "Buy key: CTRL-SHIFT-F" and not bound)
    assert(addon.model.initialize(db).buyKey == "CTRL-SHIFT-F")
    -- Escape, a left click and waiting too long keep the old key.
    click(control, "LeftButton"); press(control, "ESCAPE")
    assert(not control.keyboard)
    click(control, "LeftButton"); click(control, "LeftButton")
    assert(not control.keyboard)
    click(control, "LeftButton")
    timers[1]()
    assert(control.keyboard)
    timers[#timers]()
    assert(not control.keyboard and db.buyKey == "CTRL-SHIFT-F")
    -- Mouse buttons other than left and right.
    click(control, "LeftButton"); click(control, "Button4")
    assert(db.buyKey == "BUTTON4" and addon.BuyKey.name("MiddleButton") == "BUTTON3" and not addon.BuyKey.name("RightButton"))
    -- Live only during a session.
    key:update()
    assert(not bound)
    native.running = true
    key:update(); key:render()
    assert(bound == "BUTTON4" and control.style == "selected")
    key.target.scripts.OnClick()
    assert(purchases == 1)
    -- Combat delays the change until it is over.
    combat, native.running = true, false
    key:update()
    assert(bound == "BUTTON4")
    click(control, "LeftButton")
    assert(not control.keyboard)
    combat = false
    key:update()
    assert(not bound)
    -- Changing or removing the key during a session applies at once.
    native.running = true
    key:update()
    click(control, "LeftButton"); press(control, "F9")
    assert(bound == "F9")
    -- Switched off, the key has its normal function during a session too, and is remembered.
    assert(switch.enabled and switch.caption == "On")
    switch.click()
    assert(not bound and switch.caption == "Off" and db.buyKey == "F9" and control.caption == "Buy key: F9" and control.style == "normal")
    key:update()
    assert(not bound and addon.model.initialize(db).buyKeyOn == false)
    switch.click()
    assert(bound == "F9" and switch.caption == "On")
    -- Choosing a new key switches it on.
    switch.click()
    click(control, "LeftButton"); press(control, "F10")
    assert(bound == "F10" and db.buyKeyOn)
    click(control, "RightButton")
    assert(not bound and not db.buyKey and control.caption == "Buy key: None")

    -- A find flashes the taskbar icon; the game stays audible in the background for the session only.
    local cvars = {Sound_EnableSoundWhenGameIsInBG = "0", Sound_EnableMusic = "1"}
    local previousGet, previousSet = GetCVar, SetCVar
    GetCVar = function(name) return cvars[name] end
    SetCVar = function(name, value) cvars[name] = value end
    FlashClientIcon = function() flashes = flashes + 1 end
    local market = addon.Scanner.new(addon.model.initialize({}))
    market.opened = true
    local real = addon.Sniper.new(market, addon.Session.new(market.db))
    real:start()
    assert(cvars.Sound_EnableSoundWhenGameIsInBG == "1" and cvars.Sound_EnableMusic == "1")
    real.refreshAt = clock + 100
    real:offer({id = 1, name = "x", group = "Armor", band = "46–50", cost = 1, revenue = 2})
    assert(flashes == 1)
    real:stop()
    assert(cvars.Sound_EnableSoundWhenGameIsInBG == "0")
    -- A volume preview while idle does not change it.
    real:nextFocus()
    assert(cvars.Sound_EnableSoundWhenGameIsInBG == "0" and cvars.Sound_EnableMusic == "0")
    timers[#timers]()
    assert(cvars.Sound_EnableMusic == "1")
    GetCVar, SetCVar, FlashClientIcon = previousGet, previousSet, nil
    CreateFrame, C_Timer, UIParent, GetBindingText = saved[1], saved[2], saved[3], saved[4]
end

testBuyKey()
print("PASS: buy key only during a session, choosing and removing it, combat, taskbar flash and background sound")
