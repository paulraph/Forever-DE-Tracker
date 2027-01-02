local _, addon = ...
local Sniper = {}
Sniper.__index = Sniper
addon.Sniper = Sniper
local model, config = addon.model, addon.config

local function validKey(key)
    if type(key) ~= "table" or type(key.itemID) ~= "number" or key.itemID <= 0 then return false end
    for _, field in ipairs({"itemLevel", "itemSuffix", "battlePetSpeciesID"}) do
        if key[field] ~= nil and type(key[field]) ~= "number" then return false end
    end
    return true
end

local function sampleLink(key)
    local get = C_AuctionHouse.GetItemKeySampleLink
    if type(get) ~= "function" then return nil end
    local ok, link = pcall(get, key)
    if ok and type(link) == "string" and link ~= "" then return link end
end

local function keyIdentity(key)
    return addon.Watchlist.identity(key)
end

local function sameKey(a, b)
    if not validKey(a) or not validKey(b) then return false end
    for _, field in ipairs({"itemID", "itemLevel", "itemSuffix", "battlePetSpeciesID"}) do
        if (a[field] or 0) ~= (b[field] or 0) then return false end
    end
    return true
end

function Sniper.new(scanner, session)
    local watch = addon.Watchlist.new(scanner.db)
    local materials = addon.Materials.new(scanner.db)
    scanner.onPrice = function(id, price) materials:record(id, price) end
    session.onPurchase = function(entry) watch:purchase(entry) end
    return setmetatable({scanner = scanner, session = session, watch = watch, log = addon.Log.new(scanner.db), materials = materials, focus = addon.SoundFocus.new(scanner.db), checked = {}, queued = {}, deadEnds = {}, refused = {}, submitted = {}, status = "Press Start new or Continue to begin buying", nextAt = 0, watchAt = 0, keys = {}, index = 1}, Sniper)
end

-- result says what happened to the item on offer, for the session log.
function Sniper:clearCandidate(result)
    if self.candidate and result then self.log:result(self.candidate.id, result) end
    self.candidate, self.listings = nil, nil
end

-- Moves an item to the front of the queue without checking it twice.
function Sniper:prioritize(key, price, tier)
    local identity = keyIdentity(key)
    self.queued[identity] = {price = price, tier = tier}
    for i = #self.keys, self.index, -1 do
        if keyIdentity(self.keys[i]) == identity then table.remove(self.keys, i) end
    end
    table.insert(self.keys, self.index, key)
end

function Sniper:offer(entry)
    self.candidate = entry
    if self:canBuy() then
        self:alert("alertSound")
        self.log:offer(entry)
        self.session:report(entry)
    end
end

-- False once a price refresh can no longer wait.
function Sniper:canBuy()
    return self.running == true and not self.paused and not self.refreshing and GetTime() < self.refreshAt + config.refreshGrace
end

-- The found item, if it can be bought now.
function Sniper:buyable()
    local entry = self.candidate
    return entry and self:canBuy() and entry.cost <= GetMoney() and entry.cost <= self.session:remaining() and entry or nil
end

-- Reads a loaded listing again; returns nothing when it is gone or no longer eligible.
function Sniper:reload(target, limits)
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(target.key) or 0 do
        local ok, row = pcall(C_AuctionHouse.GetItemSearchResultInfo, target.key, i)
        if ok and type(row) == "table" and row.auctionID == target.id then return (self:entry(target.key, row, limits)) end
    end
end

-- Offers the next listing of the item just bought from the results already loaded.
-- With bought, only one that looks the same on screen; any other stays loaded for after the usual delay.
function Sniper:offerNext(bought)
    local listings, limits = self.listings, self:limits()
    while listings[1] do
        local nextUp = listings[1]
        if bought and (nextUp.cost ~= bought.cost or nextUp.revenue ~= bought.revenue or nextUp.name ~= bought.name) then return end
        if GetTime() - listings.at > config.listingMaxAge then
            self:prioritize(listings[1].key, listings[1].cost, listings[1].group .. listings[1].band)
            break
        end
        local fresh = self:reload(table.remove(listings, 1), limits)
        if fresh then
            self:offer(fresh)
            self.status = "Another listing ready — confirm purchase"
            return
        end
    end
    self.listings = nil
end

function Sniper:stop(message)
    self.focus:stop()
    if self.refreshing then self.scanner:stop() end
    self.refreshing = false
    if self.running then self.session:finish() end
    self:clearCandidate("stopped")
    if self.running then self.log:stop(message or "Stopped") end
    self:releaseFailures(true)
    self.running, self.request, self.paused = false, nil, nil
    self.keys, self.index, self.moreBrowse = {}, 1, false
    self.nextAt = math.max(self.nextAt, GetTime() + config.sniperQueryInterval)
    self.status = message or "Stopped"
end

function Sniper:tierEnabled(group, band)
    return self.scanner.db.sniperTiers[group .. band] ~= false
end

function Sniper:playSound(setting)
    local sound = model.sound(self.scanner.db, setting)
    if sound.id and PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT[sound.kit] or sound.id, "Master") end
end

-- For what needs the player: also flashes the game's taskbar icon, which only shows while tabbed out.
function Sniper:alert(setting)
    self:playSound(setting)
    if FlashClientIcon then pcall(FlashClientIcon) end
end

function Sniper:nextSound(setting)
    local _, index = model.sound(self.scanner.db, setting)
    self.scanner.db[setting] = config.alertSounds[index % #config.alertSounds + 1].key
    self:playSound(setting)
end

function Sniper:nextFocus()
    self.focus:next(self.running)
    self:playSound("alertSound")
end

function Sniper:hasEnabledTier()
    for _, formula in ipairs(config.formulas) do
        if self:tierEnabled(formula.group, formula.level) then return true end
    end
    return false
end

function Sniper:setTier(group, band, enabled)
    for _, formula in ipairs(config.formulas) do
        if formula.group == group and formula.level == band then
            self.scanner.db.sniperTiers[group .. band] = enabled == true
            self:clearCandidate("filters changed")
            self.keys, self.index, self.moreBrowse = {}, 1, false
            self.seenKeys, self.round = {}, nil
            self.status = self:hasEnabledTier() and "Equipment filters updated" or "Select at least one equipment tier"
            return true
        end
    end
    return false
end

function Sniper:recover(message)
    if self.refreshing then self.scanner:stop() end
    self.refreshing, self.request = false, nil
    self:clearCandidate("error")
    self.log:error(message)
    self.moreBrowse = false
    self.nextAt = GetTime() + config.timeoutBackoff
    if self.refreshAt and self.refreshAt <= GetTime() then
        self.refreshAt = self.nextAt
    end
    self.status = "Search interrupted — retrying"
    self.diagnostics = tostring(message)
end

-- resume continues the last session instead of starting a new one.
function Sniper:start(resume)
    if self.running then return end
    if not self:hasEnabledTier() then self.status = "Select at least one equipment tier"; return end
    if not self.scanner.opened then self.status = "Open the Auction House"; return end
    local busy, _, other = addon.foreverForge.busy()
    if busy then self.status = "Stop " .. (other or "ForeverForge") .. " first"; return end
    if select(2, self.scanner:getStatus()) then self.status = "Stop Market scanning first"; return end
    local budget = self.scanner.db.sessionBudget
    local ok, err
    if resume then ok, err = self.session:continue(budget) else ok, err = self.session:start(budget) end
    if not ok then self.status = err; return end
    self.running, self.keys, self.index = true, {}, 1
    local oldest = 0
    for _, reagent in ipairs(config.reagents) do
        local price, age = model.price(self.scanner.db, reagent.id, time())
        if not price or self.scanner.db.prices[reagent.id].partial or self.scanner.phase[reagent.id] == "failed" or self.scanner.phase[reagent.id] == "empty" then
            oldest = math.huge
        else
            oldest = math.max(oldest, age)
        end
    end
    self.refreshAt = GetTime() + math.max(0, self.scanner.db.refreshMinutes * 60 - oldest)
    self.diagnostics = nil
    self.metadata, self.checked, self.queued, self.deadEnds, self.refused = {}, {}, {}, {}, {}
    self.round, self.watchTimeouts = nil, 0
    self.watch:reset()
    self.log:start()
    self.watchAt, self.watchIndex, self.watchSingle = GetTime(), 0, false
    self.focus:start()
    self.status = "Searching equipment"
end

function Sniper:limits()
    local limits, highest, unprofitable = {}, 0, false
    for _, formula in ipairs(config.formulas) do
        local cap, state, net = self.scanner:getThreshold(formula, time())
        local enabled = self:tierEnabled(formula.group, formula.level)
        unprofitable = unprofitable or enabled and state == "unprofitable"
        if enabled and cap and state == "ready" then
            limits[formula.group .. formula.level] = {
                cap = math.floor(cap),
                revenue = math.floor(net),
                formula = formula,
            }
            highest = math.max(highest, cap)
        end
    end
    return limits, highest, unprofitable
end

-- An item whose own disenchants brought less than its tier gets a lower limit, more so the more of them there are; one that
-- keeps returning hardly anything ends up with a limit no seller asks. A good record never raises a limit. limit is only kept for one pass.
function Sniper:itemLimit(limit, item)
    if not item.id then return limit end
    limit.items = limit.items or {}
    local key = item.id .. ":" .. item.itemLevel
    if not limit.items[key] then
        local db = self.scanner.db
        local net, count = model.itemRecord(db, item.id, item.itemLevel, item.group)
        if net and net < limit.revenue then
            local cap, revenue = model.itemCap(limit.formula, db, limit.cap, limit.revenue, net, count)
            limit.items[key] = {cap = cap, revenue = revenue}
        else
            limit.items[key] = limit
        end
    end
    return limit.items[key]
end

function Sniper:valuation(link, limits)
    if type(link) ~= "string" and type(link) ~= "number" then return nil, "metadata" end
    self.metadata = self.metadata or {}
    local item = self.metadata[link]
    if not item then
        local get = C_Item and C_Item.GetItemInfo or GetItemInfo
        local ok, name, _, quality, itemLevel, level, _, _, stack, equip, _, _, class = pcall(get, link)
        if not ok or type(name) ~= "string" or type(quality) ~= "number" or type(itemLevel) ~= "number" or type(level) ~= "number" or type(class) ~= "number" or type(stack) ~= "number" or type(equip) ~= "string" then
            if type(link) == "number" and C_Item and C_Item.RequestLoadItemDataByID then
                pcall(C_Item.RequestLoadItemDataByID, link)
            end
            return nil, "metadata"
        end
        if quality ~= 2 then return nil, "rarity" end
        local tierLevel = model.disenchantLevel(itemLevel)
        if tierLevel < 46 or tierLevel > 60 then return nil, "level" end
        local group = class == 2 and "Weapons" or class == 4 and "Armor"
        if not group or stack ~= 1 or not equip or equip == "" or equip == "INVTYPE_NON_EQUIP" or equip == "INVTYPE_BAG" or equip == "INVTYPE_TABARD" or equip == "INVTYPE_BODY" or equip == "INVTYPE_RELIC" then
            return nil, "type"
        end
        item = {id = tonumber(link) or tonumber(link:match("item:(%d+)")), name = name, level = level, itemLevel = itemLevel, group = group, band = model.band(tierLevel)}
        self.metadata[link] = item
    end
    if not self:tierEnabled(item.group, item.band) then return nil, "tier" end
    limits = limits or self:limits()
    local limit = limits[item.group .. item.band]
    if not limit then return nil, "prices" end
    return self:itemLimit(limit, item), item
end

function Sniper:entry(key, row, limits)
    if not validKey(key) or type(row) ~= "table" or type(row.auctionID) ~= "number" or row.auctionID <= 0 or type(row.buyoutAmount) ~= "number" or row.buyoutAmount <= 0 or row.buyoutAmount ~= row.buyoutAmount then return nil, "listing" end
    if self.session:hasAuction(row.auctionID) then return nil, "listing" end
    if row.containsOwnerItem or row.containsAccountItem then return nil, "owned" end
    if row.itemKey and not sameKey(key, row.itemKey) then return nil, "type" end
    local link = type(row.itemLink) == "string" and row.itemLink ~= "" and row.itemLink or sampleLink(key)
    if not link then return nil, "metadata" end
    local limit, item = self:valuation(link, limits)
    if not limit then return nil, item end
    if row.buyoutAmount > limit.cap then return nil, "price" end
    if self.session:isSkipped(keyIdentity(key), row.buyoutAmount) then return nil, "skipped" end
    if row.buyoutAmount > self.session:remaining() then return nil, "budget" end
    if row.buyoutAmount > GetMoney() then return nil, "gold" end
    return {id = row.auctionID, key = key, link = link, name = item.name, level = item.level, itemLevel = item.itemLevel, group = item.group, band = item.band, cost = row.buyoutAmount, revenue = limit.revenue, seen = GetTime()}
end

function Sniper:refresh()
    if not self.running or self.paused or self.refreshing or self.request or self.candidate then return end
    self:tick()
end

-- Each tier is searched on its own, cheapest first, so one page usually covers everything within its limit.
-- A round visits every tier that can currently be bought once.
function Sniper:nextTier(limits)
    while self.round and self.round[1] do
        local formula = table.remove(self.round, 1)
        if limits[formula.group .. formula.level] then return formula end
    end
    self.round = {}
    for _, formula in ipairs(config.formulas) do
        if limits[formula.group .. formula.level] then self.round[#self.round + 1] = formula end
    end
    self.log:sweep()
    return table.remove(self.round, 1)
end

-- True when a queued item no longer fits, for example after it was skipped or the minimum profit or reagent prices changed.
function Sniper:outdated(key, limits)
    local queued = self.queued[keyIdentity(key)]
    if not queued then return false end
    local limit = limits[queued.tier]
    return not limit or queued.price > limit.cap or self.session:isSkipped(keyIdentity(key), queued.price)
end

local function priceSorts()
    return {{sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}, {sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false}}
end

function Sniper:searchItem(key, now, watched)
    local ah = C_AuctionHouse
    self.request = {kind = "item", key = key, at = now, watched = watched}
    if type(ah.HasSearchResults) == "function" and ah.HasSearchResults(key) and type(ah.RefreshItemSearchResults) == "function" then
        ah.RefreshItemSearchResults(key)
    else
        ah.SendSearchQuery(key, priceSorts(), true, 46, 60)
    end
end

-- Uses one regular query slot per watchInterval for high priority items. Returns true when a query was sent.
function Sniper:checkWatched(limits, now)
    if now < self.watchAt then return false end
    -- A batch replaces the browse results, so let the current tier finish loading first, within reason.
    if self.moreBrowse and now < self.watchAt + config.watchRepeat then return false end
    local items = self.watch:list(limits)
    if #items == 0 then return false end
    self.watchAt = now + config.watchInterval
    local ah = C_AuctionHouse
    if not self.watchSingle and type(ah.SearchForItemKeys) == "function" then
        local keys = {}
        for i, item in ipairs(items) do keys[i] = item.key end
        self.moreBrowse = false
        self.request = {kind = "watch", at = now, keys = keys}
        self.status = string.format("Checking %d high priority items", #keys)
        local ok = pcall(ah.SearchForItemKeys, keys, priceSorts())
        if not ok then self.request, self.watchSingle = nil, true end
        return true
    end
    self.watchIndex = self.watchIndex % #items + 1
    self.status = "Checking high priority: " .. items[self.watchIndex].name
    self:searchItem(items[self.watchIndex].key, now, true)
    return true
end

-- Waits while ForeverForge uses the Auction House, without ending the session.
function Sniper:pause(reason, now)
    -- ForeverForge takes over from a pause for money, which is checked again afterwards.
    if not self.paused or self.paused.short then
        local offered = self.candidate or self.listings and self.listings[1]
        if offered then self:prioritize(offered.key, offered.cost, offered.group .. offered.band) end
        self:clearCandidate("paused")
        if self.refreshing then
            self.scanner:stop()
            self.refreshing, self.refreshAt = false, now
        end
        -- ForeverForge's searches replace the browse results, so no more pages can be loaded.
        self.request, self.moreBrowse = nil, false
        self.paused = {at = now, alertAt = now + config.pauseAlert}
        self.log:count("paused: " .. reason)
    end
    self.paused.reason, self.paused.clearAt = reason, nil
    self.status = "PAUSED — not searching while ForeverForge is active"
    if now >= self.paused.alertAt then
        self.paused.alertAt = now + config.pauseRepeat
        self:alert("pauseSound")
    end
end

-- True while paused.
function Sniper:checkPause(now)
    local busy, reason = addon.foreverForge.busy()
    if busy then
        self:pause(reason or "it is using the Auction House", now)
        return true
    end
    if not self.paused or self.paused.short then return false end
    self.paused.clearAt = self.paused.clearAt or now
    if now - self.paused.clearAt < config.pauseSettle then return true end
    self.paused = nil
    self.nextAt = math.max(self.nextAt, now)
    self.status = "Resuming search"
    return false
end

-- "budget" or "bags" when the money left cannot buy anything worth searching for, and the amount needed.
function Sniper:shortOf()
    local lowest
    for _, limit in pairs((self:limits())) do lowest = math.min(lowest or limit.cap, limit.cap) end
    -- Prices can become stale during the pause; keep using the last known amount then.
    local needed = lowest and math.max(1, math.floor(lowest * config.minimumFunds)) or self.paused and self.paused.needed or 1
    if self.session:remaining() < needed then return "budget", needed end
    if GetMoney() < needed then return "bags", needed end
end

-- Pauses while there is too little money, without ending the session. True while waiting or paused.
function Sniper:checkMoney(now)
    local short, needed = self:shortOf()
    if not short then
        if self.paused then
            self.paused = nil
            self.nextAt = math.max(self.nextAt, now)
            self.status = "Resuming search"
        end
        return false
    end
    if not self.paused then
        -- A refused purchase returns its budget, so wait for the answers first.
        if short == "budget" and #self.submitted > 0 then
            self.status = "Waiting for purchase confirmations"
            return true
        end
        self.request, self.moreBrowse = nil, false
        self.paused = {at = now, alertAt = now}
        self.log:count("paused: " .. (short == "budget" and "out of budget" or "out of bag gold"))
    end
    self.paused.short, self.paused.needed = short, needed
    self.status = short == "budget" and "OUT OF BUDGET — add gold to continue" or "NOT ENOUGH GOLD IN YOUR BAGS"
    if now >= self.paused.alertAt then
        self.paused.alertAt = now + config.pauseRepeat
        self:alert("pauseSound")
    end
    return true
end

-- Changes the budget while paused for money. The setting follows, so that Continue keeps the same total.
function Sniper:setBudget(gold)
    if not self.running or not self.paused or not self.paused.short then return false end
    local ok, err = self.session:setBudget(gold)
    if ok then self.scanner.db.sessionBudget = gold else self.status = err end
    return ok
end

function Sniper:addBudget(gold)
    local current = self.session:current()
    return current ~= nil and self:setBudget(math.min(10000, math.floor(current.budget / 10000) + gold))
end

function Sniper:tick()
    if not self.running then return end
    if not self.scanner.opened then
        self:stop("AH closed")
        return
    end
    self:releaseFailures()
    if self:checkPause(GetTime()) then return end
    if not self.refreshing and select(2, self.scanner:getStatus()) then
        self:stop("Market scan active")
        return
    end
    local now = GetTime()
    if self.paused and self:checkMoney(now) then return end
    if self.refreshing then
        local status, active, done, count = self.scanner:getStatus()
        if active then
            self.scanner:tick()
            self.status = string.format("Refreshing prices %d/%d — %s", done, count, status)
            return
        end
        self.refreshing, self.checked = false, {}
        self.refreshAt = now + self.scanner.db.refreshMinutes * 60
        self.nextAt = math.max(self.nextAt, self.scanner.nextAt)
        self.log:sample()
        self.status = "Prices refreshed — resuming search"
    end
    -- Finish what was found first: a good deal is often gone by the time a refresh is done.
    local busy = self.candidate or self.listings or self.keys[self.index]
    if now >= self.refreshAt and not self.request and not (busy and self:canBuy()) then
        -- Keep the queue: every listing is checked against the new limits anyway.
        local offered = self.candidate or self.listings and self.listings[1]
        if offered then self:prioritize(offered.key, offered.cost, offered.group .. offered.band) end
        self:clearCandidate("price refresh")
        if now < self.nextAt then return end
        self.refreshing = true
        self.scanner:start(true, config.sniperQueryInterval)
        self.status = "Refreshing market prices (0/6)"
        return
    end
    if self.candidate then
        if self.candidate.cost > self.session:remaining() or self.candidate.cost > GetMoney() then
            self:clearCandidate("unaffordable")
            self.status = "Listing no longer affordable — searching again"
        elseif now - self.candidate.seen <= 15 then
            return
        else
            self:clearCandidate("expired")
        end
    end
    if self.listings then
        if now < self.nextAt then return end
        self:offerNext()
        if self.candidate then return end
    end
    if self:checkMoney(now) then return end
    if self.request then
        if now - self.request.at > config.queryTimeout then
            self.log:count("timeouts")
            if self.request.kind == "watch" then
                self.watchTimeouts = self.watchTimeouts + 1
                self.watchSingle = self.watchTimeouts >= 2
            end
            self.request = nil
            self.nextAt = now + config.timeoutBackoff
            self.status = "Search timed out; retrying"
        end
        return
    end
    if now < self.nextAt then return end
    if not addon.auction.ready() then
        self.log:count("throttledTicks")
        return
    end
    if not self:hasEnabledTier() then
        self.status = "Select at least one equipment tier"
        return
    end
    local limits, highest, unprofitable = self:limits()
    if highest <= 0 then
        self.status = unprofitable and "No tier can reach its minimum profit" or "No usable prices — waiting for next refresh"
        return
    end
    self.nextAt = now + config.sniperQueryInterval
    if self:checkWatched(limits, now) then return end
    local ah = C_AuctionHouse
    while self.keys[self.index] and self:outdated(self.keys[self.index], limits) do
        self.index = self.index + 1
        self.log:count("outdatedSkipped")
    end
    if self.moreBrowse and not self.keys[self.index] then
        self.moreBrowse = false
        self.request = {kind = "browse", at = now}
        self.status = "Loading more " .. self.browseLabel
        ah.RequestMoreBrowseResults()
        return
    end
    local key = self.keys[self.index]
    if key then
        self.index = self.index + 1
        self.status = "Checking equipment " .. (self.index - 1) .. "/" .. #self.keys
        self:searchItem(key, now)
    else
        local formula = self:nextTier(limits)
        self.keys, self.index, self.seenKeys, self.queued = {}, 1, {}, {}
        self.browsePages, self.browseTier, self.floorSeen = 0, formula.group .. formula.level, false
        self.request = {kind = "browse", at = now}
        self.browseLabel = formula.group:lower() .. " " .. formula.level
        self.status = "Searching " .. self.browseLabel
        local low, high = formula.level:match("^(%d+)%D+(%d+)$")
        ah.SendBrowseQuery({searchString = "", sorts = priceSorts(), minLevel = tonumber(low), maxLevel = tonumber(high), filters = {Enum.AuctionHouseFilter.UncommonQuality or ((Enum.AuctionHouseFilter.PoorQuality or 6) + 2)}, itemClassFilters = {{classID = formula.group == "Weapons" and 2 or 4}}})
    end
end

function Sniper:receive(event, arg)
    local request = self.request
    if not self.running or self.paused or self.refreshing or not request then return end
    local ah = C_AuctionHouse
    local started = GetTime()
    local profile = debugprofilestop or function() return GetTime() * 1000 end
    local processingStarted = profile()
    local limits = self:limits()
    if request.kind == "browse" and event:find("BROWSE_RESULTS", 1, true) then
        local rows = ah.GetBrowseResults() or {}
        if type(rows) ~= "table" then rows = {} end
        local unknown, rejected = 0, 0
        local highest = limits[self.browseTier] and limits[self.browseTier].cap or 0
        local ranked = {}
        self.seenKeys = self.seenKeys or {}
        local funds = math.min(self.session:remaining(), GetMoney())
        local last, sorted = 0, true
        for _, row in ipairs(rows) do
            local key = type(row) == "table" and row.itemKey
            local price = validKey(key) and type(row.minPrice) == "number" and row.minPrice > 0 and row.minPrice
            if price then
                sorted, last = sorted and price >= last, price
            end
            local identity = price and keyIdentity(key)
            -- Rows accumulate across pages; each one only needs filtering once.
            local seen = identity and self.seenKeys[identity]
            -- Rows past the limit only matter until one shows the tier's cheapest price.
            if not seen and identity and (price <= highest * (1 + config.watchMargin) or not self.floorSeen) then
                self.seenKeys[identity] = true
                local link = sampleLink(key)
                local limit, item = self:valuation(link or key.itemID, limits)
                local eligible = limit and price <= limit.cap
                if limit then
                    -- The search uses required levels, so it can also return items worth another tier.
                    self.floorSeen = self.floorSeen or item.group .. item.band == self.browseTier
                    self.watch:observe(key, item, price, limit.cap)
                    self.log:price(item.group .. item.band, price, limit.cap)
                    -- Counted once per item and price, to see what the item records keep out.
                    local refused = identity .. "@" .. price
                    if not eligible and price <= limits[item.group .. item.band].cap and not self.refused[refused] then
                        self.refused[refused] = true
                        self.log:count("refusedByRecord")
                    end
                elseif item == "metadata" and price <= highest then
                    unknown = unknown + 1
                    local dead = self.deadEnds[identity]
                    eligible = not dead or price < dead.price or started - dead.at >= config.deadEndRepeat
                    if not eligible then self.log:count("deadEndsSkipped") end
                end
                if eligible and self.session:isSkipped(identity, price) then
                    eligible = false
                    self.log:count("skippedHidden")
                end
                if eligible then
                    self.queued[identity] = {price = price, tier = limit and item.group .. item.band or self.browseTier, unread = not limit}
                    ranked[#ranked + 1] = {key = key, affordable = row.minPrice <= funds, score = limit and limit.revenue - row.minPrice or -row.minPrice}
                else
                    rejected = rejected + 1
                end
            elseif not seen then
                rejected = rejected + 1
            end
        end
        table.sort(ranked, function(a, b)
            if a.affordable ~= b.affordable then return a.affordable end
            return a.score > b.score
        end)
        for _, item in ipairs(ranked) do self.keys[#self.keys + 1] = item.key end
        self.browsePages = (self.browsePages or 0) + 1
        self.moreBrowse = self.browsePages < 10 and type(ah.HasFullBrowseResults) == "function" and type(ah.RequestMoreBrowseResults) == "function" and not ah.HasFullBrowseResults()
        -- Results are requested cheapest first, so later pages are too expensive once this one passes the tier's limit.
        if sorted and last > highest then self.moreBrowse = false end
        self.diagnostics = string.format("Browse: %d rows | %d queued | %d uncached | %d rejected", #rows, #self.keys, unknown, rejected)
        self.status = self.diagnostics
    elseif request.kind == "watch" and event:find("BROWSE_RESULTS", 1, true) then
        self.watchTimeouts = 0
        self:receiveWatched(request, ah.GetBrowseResults(), limits)
    elseif request.kind == "item" and event:find("ITEM_SEARCH_RESULTS", 1, true) and sameKey(request.key, arg) then
        local found, counts, lowest = {}, {}, nil
        local total = ah.GetNumItemSearchResults(arg) or 0
        for i = 1, total do
            local ok, row = pcall(ah.GetItemSearchResultInfo, arg, i)
            local entry, reason
            if ok then
                local price = type(row) == "table" and row.buyoutAmount
                if type(price) == "number" and price > 0 then lowest = math.min(lowest or price, price) end
                entry, reason = self:entry(arg, row, limits)
            else
                reason = "metadata"
            end
            if entry then
                counts.eligible = (counts.eligible or 0) + 1
                found[#found + 1] = entry
            else
                counts[reason] = (counts[reason] or 0) + 1
            end
        end
        table.sort(found, function(a, b) return a.revenue - a.cost > b.revenue - b.cost end)
        local best = table.remove(found, 1)
        self:clearCandidate()
        if best then
            self:offer(best)
            found.at = started
            self.listings = found[1] and found
        end
        self.log:count(best and "itemsWithOffer" or "itemsWithoutOffer")
        local queued = self.queued[keyIdentity(request.key)]
        if queued and queued.unread then
            self.deadEnds[keyIdentity(request.key)] = not best and {price = queued.price, at = started} or nil
        end
        self.checked[keyIdentity(request.key)] = {price = lowest, at = started}
        if request.watched then
            local limit, item = self:valuation(sampleLink(request.key) or request.key.itemID, limits)
            if not lowest then
                self.watch:unlisted(keyIdentity(request.key))
            elseif limit then
                self.watch:observe(request.key, item, lowest, limit.cap)
            end
        end
        self.status = best and "Opportunity ready — confirm purchase" or string.format("Checked %d listings — none eligible", total)
        self.diagnostics = string.format("%d eligible | %d over cap | %d bag gold | %d budget\n%d metadata | %d filtered | %d no prices | %d invalid/owned", counts.eligible or 0, counts.price or 0, counts.gold or 0, counts.budget or 0, counts.metadata or 0, (counts.level or 0) + (counts.rarity or 0) + (counts.type or 0) + (counts.tier or 0) + (counts.skipped or 0), counts.prices or 0, (counts.listing or 0) + (counts.owned or 0))
    else
        return
    end
    self.diagnostics = self.diagnostics .. string.format("\nQuery %.0fms | filter %.0fms", (started - request.at) * 1000, profile() - processingStarted)
    self.log:query(request.watched and "watched item" or request.kind, (started - request.at) * 1000)
    self.request = nil
end

-- Queues high priority items that can be bought now, ahead of the regular search.
function Sniper:receiveWatched(request, rows, limits)
    local listed, ready = {}, {}
    local funds = math.min(self.session:remaining(), GetMoney())
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local key = type(row) == "table" and row.itemKey
        if validKey(key) and type(row.minPrice) == "number" and row.minPrice > 0 then
            local identity = keyIdentity(key)
            listed[identity] = true
            local limit, item = self:valuation(sampleLink(key) or key.itemID, limits)
            if limit then
                self.watch:observe(key, item, row.minPrice, limit.cap)
                local last = self.checked[identity]
                local repeated = last and last.price == row.minPrice and GetTime() - last.at < config.watchRepeat
                if row.minPrice <= limit.cap and row.minPrice <= funds and not repeated and not self.session:isSkipped(identity, row.minPrice) then
                    ready[#ready + 1] = {key = key, price = row.minPrice, tier = item.group .. item.band, profit = limit.revenue - row.minPrice}
                end
            end
        end
    end
    for _, key in ipairs(request.keys) do
        if not listed[keyIdentity(key)] then self.watch:unlisted(keyIdentity(key)) end
    end
    table.sort(ready, function(a, b) return a.profit < b.profit end)
    for _, item in ipairs(ready) do self:prioritize(item.key, item.price, item.tier) end
    self.diagnostics = string.format("High priority: %d checked | %d worth buying", #request.keys, #ready)
    self.status = self.diagnostics
end

-- Drops the item's other listings too: they earn the same or less.
-- The item is not offered again this session unless it gets cheaper.
function Sniper:skip()
    local target = self.candidate
    if not target then return end
    self.session:skip(keyIdentity(target.key), target.cost)
    self:clearCandidate("skipped")
    self.status = "Skipped for this session unless it gets cheaper"
end

-- direct: bought with the buy key, where one press is one event, so the next listing at the same price needs no delay.
function Sniper:buy(direct)
    local target = self.candidate
    if not self:canBuy() or not target or not self.scanner.opened or addon.foreverForge.busy() or select(2, self.scanner:getStatus()) then return end
    if GetTime() - target.seen > 15 then self:clearCandidate("expired"); return end
    if not addon.auction.ready() then self.status = "AH throttled — try again"; return end
    self.metadata[target.link] = nil
    local fresh = self:reload(target, self:limits())
    if not fresh or fresh.cost ~= target.cost or fresh.link ~= target.link or fresh.revenue ~= target.revenue then
        self.log:result(target.id, "gone")
        self.candidate = nil
        self.nextAt = math.max(self.nextAt, GetTime() + config.nextListingDelay)
        self.status = "Listing changed or no longer profitable"
        return
    end
    fresh.requestedAt = time()
    if not self.session:reserve(fresh) then return end
    self.candidate = nil
    self.checked[keyIdentity(target.key)] = nil
    self.log:result(target.id, "submitted")
    table.insert(self.submitted, {id = fresh.id, key = fresh.key, cost = fresh.cost, tier = fresh.group .. fresh.band, at = GetTime()})
    local ok, err = pcall(C_AuctionHouse.PlaceBid, fresh.id, fresh.cost)
    self.nextAt = math.max(self.nextAt, GetTime() + (self.listings and config.nextListingDelay or config.sniperQueryInterval))
    self.status = ok and "Purchase submitted — continuing search" or "Purchase uncertain — review after session"
    if direct and ok and self.listings then self:offerNext(fresh) end
end

-- Marks the oldest unanswered purchase as failed. The game does not say which one an error is about,
-- but answers them in order.
function Sniper:failOldest(retry)
    local now = GetTime()
    for _, sent in ipairs(self.submitted) do
        if not sent.failedAt and now - sent.at <= config.purchaseWindow then
            sent.failedAt, sent.retry = now, retry
            self.log:result(sent.id, "missed")
            return sent
        end
    end
end

-- AUCTION_HOUSE_SHOW_ERROR: usually someone else bought the item first.
function Sniper:purchaseError(code)
    if addon.foreverForge.busy() then return end
    local sent = self:failOldest(code == (Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.IsBusy or 7))
    if not sent then return end
    self.log:count("purchaseError" .. tostring(code))
    self:playSound("missSound")
    if not self.running then self:releaseFailures(true); return end
    -- The item's other loaded listings may be gone too, so search it again.
    local shown = self.candidate or self.listings and self.listings[1]
    if shown and sameKey(shown.key, sent.key) then self:clearCandidate("searched again") end
    self.checked[keyIdentity(sent.key)] = nil
    self:prioritize(sent.key, sent.cost, sent.tier)
    self.status = "Not bought — someone else was faster"
end

-- Frees the budget of failed purchases, shortly after the error unless now is true.
function Sniper:releaseFailures(now)
    for i = #self.submitted, 1, -1 do
        local sent = self.submitted[i]
        if sent.failedAt and (now or GetTime() - sent.failedAt >= config.failedHold) then
            self.session:release(sent.id, sent.retry)
            table.remove(self.submitted, i)
        elseif not sent.failedAt and GetTime() - sent.at > config.purchaseWindow then
            -- No answer at all: it stays unconfirmed until reviewed.
            self.log:count("purchasesUnanswered")
            table.remove(self.submitted, i)
        end
    end
end

function Sniper:confirm(id)
    for i, sent in ipairs(self.submitted) do
        if sent.id == id then
            table.remove(self.submitted, i)
            -- The error was about a later purchase after all.
            if sent.failedAt then self:failOldest(sent.retry) end
            break
        end
    end
    if self.session:confirm(id) then
        self.log:result(id, "bought")
        self:playSound("buySound")
        self.status = "Purchase confirmed"
        self.nextAt = math.max(self.nextAt, GetTime() + config.sniperQueryInterval)
    end
end

