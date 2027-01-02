local _, addon = ...
local Log = {}
Log.__index = Log
addon.DisenchantLog = Log
local config, model = addon.config, addon.model
local settings = config.disenchant

local function tableOr(value) return type(value) == "table" and value or {} end

-- Every disenchant of this character, saved as db.disenchant:
--   sessions  newest first: {started, ended, closed, counts, entries = {{at, id, name, quality, itemLevel, tier, salvager,
--             materials = {[id] = quantity}, value, expected, cost, auction, unread}}}
--   items     lifetime results per item, [id:quality:itemLevel:class:salvager|normal]
--   tiers     lifetime results per tier, [tier][salvager|normal] = {count, materials = {[id] = {total, hits, min, max}}}
--   total     lifetime count, cost and materials of what this addon recorded
--   waitingFrom  purchases since then that were not disenchanted yet are counted as waiting
--   clearedFrom  waitingFrom before the player cleared the count, to undo it
--   since     when this addon began recording; never = item ids the player does not want to disenchant
function Log.new(db)
    local data = tableOr(db.disenchant)
    db.disenchant = data
    data.version = 1
    data.since = tonumber(data.since) or time()
    data.sessions, data.items, data.tiers, data.never = tableOr(data.sessions), tableOr(data.items), tableOr(data.tiers), tableOr(data.never)
    for i = #data.sessions, 1, -1 do
        local session = data.sessions[i]
        if type(session) ~= "table" or type(session.started) ~= "number" or type(session.entries) ~= "table" then
            table.remove(data.sessions, i)
        else
            session.ended, session.counts = tonumber(session.ended) or session.started, tableOr(session.counts)
        end
    end
    local total = tableOr(data.total)
    data.total = total
    for _, field in ipairs({"count", "bought", "cost", "unread"}) do total[field] = tonumber(total[field]) or 0 end
    total.materials, total.boughtMaterials = tableOr(total.materials), tableOr(total.boughtMaterials)
    data.waitingFrom = tonumber(data.waitingFrom) or Log.firstWaiting(db, data.since)
    data.needSalvager = data.needSalvager ~= false
    data.others = data.others == true
    return setmetatable({db = db, data = data}, Log)
end

-- Purchases from before this record began were never marked as disenchanted. Only those of the last buying session before it
-- are assumed to be still waiting.
function Log.firstWaiting(db, since)
    local from
    for _, session in ipairs(tableOr(db.nativeSessions)) do
        if type(session.started) == "number" and session.started <= since and #tableOr(session.purchases) > 0 then
            from = math.max(from or 0, session.started)
        end
    end
    return from or since
end

local function add(store, key, materials, name)
    local sample = store[key]
    if type(sample) ~= "table" or type(sample.count) ~= "number" or type(sample.materials) ~= "table" then
        sample = {count = 0, materials = {}}
        store[key] = sample
    end
    sample.name = name or sample.name
    sample.count = sample.count + 1
    for id, quantity in pairs(materials) do
        local seen = sample.materials[id] or {total = 0, hits = 0, min = quantity, max = quantity}
        seen.total, seen.hits = seen.total + quantity, seen.hits + 1
        seen.min, seen.max = math.min(seen.min, quantity), math.max(seen.max, quantity)
        sample.materials[id] = seen
    end
end

local function kind(salvager) return salvager and "salvager" or "normal" end

-- What materials bring after the AH cut at the last scanned prices, and whether every one has a price.
function Log:value(materials)
    local value, complete = 0, true
    for id, quantity in pairs(materials) do
        local price = model.unitValue(self.db, id, 0)
        if price then value = value + price * quantity else complete = false end
    end
    return value * (1 - config.auctionFee), complete
end

-- The average return of a tier at the last scanned prices. Assumes an active Arcane Salvager.
function Log:average(tier)
    for _, formula in ipairs(config.formulas) do
        if formula.group .. formula.level == tier then return model.net(formula, self.db) end
    end
end

-- The session a disenchant now would belong to, or nil when the last one is over.
function Log:current()
    local session = self.data.sessions[1]
    if session and not session.closed and time() - session.ended <= settings.idle then return session end
end

function Log:open()
    local session = self:current()
    if session then return session end
    session = {started = time(), ended = time(), counts = {}, entries = {}}
    table.insert(self.data.sessions, 1, session)
    while #self.data.sessions > settings.sessions do table.remove(self.data.sessions) end
    return session
end

-- The next disenchant starts a new session.
function Log:close()
    local session = self:current()
    if session then session.closed = true end
end

-- Failed casts and the like, for finding problems later. They do not start a session.
function Log:count(name)
    local session = self:current()
    if session then session.counts[name] = (session.counts[name] or 0) + 1 end
end

-- True when both names mean the same item. Either may still lack its random suffix.
local function sameName(a, b)
    return type(a) == "string" and type(b) == "string" and (a == b or a:find(b, 1, true) == 1 or b:find(a, 1, true) == 1)
end

-- The latest Sniper purchase of this item that was not disenchanted yet. taken holds purchases already matched to other
-- items in the bags. Latest first, because older ones may have been disenchanted before this addon kept a record.
function Log:purchase(id, name, taken)
    local best
    for _, session in ipairs(self.db.nativeSessions or {}) do
        for _, entry in ipairs(session.purchases or {}) do
            local at = tonumber(entry.at) or 0
            if not entry.disenchanted and not (taken and taken[entry]) and type(entry.key) == "table" and entry.key.itemID == id
                and sameName(entry.name, name) and time() - at <= settings.purchaseDays * 86400 and (not best or at > best.at) then
                best = entry
            end
        end
    end
    return best
end

-- Purchases not disenchanted yet: how many, what they cost, and the set of them. They are in the mail, bags or bank.
function Log:waiting()
    local count, cost, entries = 0, 0, {}
    local from = math.max(self.data.waitingFrom, time() - settings.purchaseDays * 86400)
    for _, session in ipairs(self.db.nativeSessions or {}) do
        for _, entry in ipairs(session.purchases or {}) do
            local id = type(entry.key) == "table" and entry.key.itemID
            if not entry.disenchanted and (tonumber(entry.at) or 0) >= from and not (id and self.data.never[id]) then
                count, cost, entries[entry] = count + 1, cost + entry.cost, true
            end
        end
    end
    return count, cost, entries
end

-- Starts counting again, for purchases that were sold or kept. Nothing is deleted: they can still be disenchanted, and
-- restoreWaiting() counts them again.
function Log:clearWaiting()
    self.data.clearedFrom = self.data.clearedFrom and self:cleared() > 0 and self.data.clearedFrom or self.data.waitingFrom
    self.data.waitingFrom = time() + 1
end

-- How many purchases restoreWaiting() would bring back.
function Log:cleared()
    local data = self.data
    if type(data.clearedFrom) ~= "number" or data.clearedFrom >= data.waitingFrom then return 0 end
    local from, shown = data.waitingFrom, self:waiting()
    data.waitingFrom = data.clearedFrom
    local all = self:waiting()
    data.waitingFrom = from
    return all - shown
end

function Log:restoreWaiting()
    if self:cleared() > 0 then self.data.waitingFrom = self.data.clearedFrom end
    self.data.clearedFrom = nil
end

-- Records one disenchant. item is nil when it could not be identified, materials nil when the loot could not be read.
function Log:record(item, materials, salvager)
    local session, total = self:open(), self.data.total
    local entry = {at = time(), salvager = salvager and true or false, materials = materials or {}, unread = not materials or nil}
    if item then
        entry.id, entry.name, entry.quality, entry.itemLevel, entry.tier = item.id, item.name, item.quality, item.itemLevel, item.tier
        local purchase = item.purchase
        if not purchase or purchase.disenchanted then purchase = self:purchase(item.id, item.name) end
        if purchase then
            purchase.disenchanted = entry.at
            entry.cost, entry.auction = purchase.cost, purchase.id
        end
        entry.expected = item.tier and self:average(item.tier)
        entry.expected = entry.expected and math.floor(entry.expected)
        if materials then
            add(self.data.items, table.concat({item.id, item.quality, item.itemLevel, item.class, kind(salvager)}, ":"), materials, item.name)
            if item.tier then
                self.data.tiers[item.tier] = tableOr(self.data.tiers[item.tier])
                add(self.data.tiers[item.tier], kind(salvager), materials)
            end
        end
    end
    entry.value = math.floor((self:value(entry.materials)))
    session.ended = entry.at
    if #session.entries < settings.entries then
        table.insert(session.entries, entry)
    else
        self:count("entriesNotLogged")
    end
    total.count = total.count + 1
    if entry.unread then total.unread = total.unread + 1 end
    if entry.cost and materials then total.bought, total.cost = total.bought + 1, total.cost + entry.cost end
    for id, quantity in pairs(entry.materials) do
        total.materials[id] = (total.materials[id] or 0) + quantity
        if entry.cost then total.boughtMaterials[id] = (total.boughtMaterials[id] or 0) + quantity end
    end
    return entry
end

-- Figures of one session, or of everything recorded when session is nil. Values are at the last scanned prices:
-- worth is all materials; bought, cost and profit only cover items with a known cost and readable loot. got and average compare results with the
-- tier's average and only cover items disenchanted with the Salvager, like the yields themselves.
function Log:summary(session)
    if not session then
        local total = self.data.total
        local worth, complete = self:value(total.materials)
        return {count = total.count, bought = total.bought, cost = total.cost, unread = total.unread, materials = total.materials,
            worth = worth, complete = complete, profit = self:value(total.boughtMaterials) - total.cost, got = 0, average = 0}
    end
    local result = {count = #session.entries, bought = 0, cost = 0, unread = 0, materials = {}, worth = 0, complete = true,
        profit = 0, got = 0, average = 0, withoutSalvager = 0, minutes = (session.ended - session.started) / 60}
    for _, entry in ipairs(session.entries) do
        local value, complete = self:value(entry.materials)
        result.worth, result.complete = result.worth + value, result.complete and complete
        if entry.unread then result.unread = result.unread + 1 end
        if not entry.salvager then result.withoutSalvager = result.withoutSalvager + 1 end
        if entry.cost and not entry.unread then
            result.bought, result.cost, result.profit = result.bought + 1, result.cost + entry.cost, result.profit + value - entry.cost
        end
        local average = entry.tier and entry.salvager and not entry.unread and self:average(entry.tier)
        if average then result.got, result.average = result.got + value, result.average + average end
        for id, quantity in pairs(entry.materials) do result.materials[id] = (result.materials[id] or 0) + quantity end
    end
    return result
end

-- Takes over Disenchantry's results per item and its blacklist, once, so that earlier disenchants still count for the yields.
-- They have no date or cost, so they are not part of any session or of the totals.
function Log:import(source)
    local data = self.data
    if data.imported or type(source) ~= "table" or type(source.disenchantSamples) ~= "table" then return false end
    local names, count = {}, 0
    for _, character in pairs(tableOr(tableOr(source.statistics).characters)) do
        for link in pairs(tableOr(tableOr(tableOr(character).total).items)) do
            local id, name = tostring(link):match("item:(%d+)"), tostring(link):match("%[(.-)%]")
            if id then names[tonumber(id)] = name end
        end
    end
    local function merge(store, key, sample, name)
        local own = tableOr(store[key])
        own.count, own.materials, own.name = tonumber(own.count) or 0, tableOr(own.materials), own.name or name
        own.count = own.count + sample.count
        for id, amounts in pairs(sample.materials) do
            local seen = own.materials[id] or {total = 0, hits = 0, min = amounts.min, max = amounts.max}
            seen.total, seen.hits = seen.total + amounts.total, seen.hits + amounts.hits
            seen.min, seen.max = math.min(seen.min, amounts.min), math.max(seen.max, amounts.max)
            own.materials[id] = seen
        end
        store[key] = own
    end
    local function valid(sample)
        if type(sample) ~= "table" or type(sample.count) ~= "number" or type(sample.materials) ~= "table" then return false end
        for id, amounts in pairs(sample.materials) do
            if type(id) ~= "number" or type(amounts) ~= "table" then return false end
            for _, field in ipairs({"total", "hits", "min", "max"}) do if type(amounts[field]) ~= "number" then return false end end
        end
        return true
    end
    for key, sample in pairs(source.disenchantSamples) do
        local id, quality, level, class, salvager = tostring(key):match(":(%d+):(%d+):(%d+):(%d+):(%a+)$")
        if id and valid(sample) then
            id, quality, level, class = tonumber(id), tonumber(quality), tonumber(level), tonumber(class)
            merge(data.items, table.concat({id, quality, level, class, salvager}, ":"), sample, names[id])
            local tier = model.itemTier(quality, level, class)
            if tier then
                data.tiers[tier] = tableOr(data.tiers[tier])
                merge(data.tiers[tier], salvager, sample)
            end
            count = count + sample.count
        end
    end
    for id, blocked in pairs(tableOr(tableOr(source.blacklist).disenchant)) do
        if blocked == true and tonumber(id) then data.never[tonumber(id)] = true end
    end
    data.imported = {at = time(), count = count}
    return true
end
