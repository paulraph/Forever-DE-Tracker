local _, addon = ...
local Log = {}
Log.__index = Log
addon.Log = Log
local config, model = addon.config, addon.model
local maxSessions, maxOffers, maxSamples = 20, 300, 120

-- A compact record of each Sniper session for tuning, saved as db.sniperLog (newest first).
function Log.new(db)
    db.sniperLog = type(db.sniperLog) == "table" and db.sniperLog or {}
    return setmetatable({db = db, floors = {}, sweeping = {}}, Log)
end

local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

function Log:start()
    local db = self.db
    self.current = {
        version = 4, started = time(), profitPercent = db.profitPercent, profitMode = copy(db.profitMode), tierPercent = copy(db.tierPercent), minProfit = copy(db.minProfit),
        tiersEnabled = copy(db.sniperTiers), refreshMinutes = db.refreshMinutes, combineEssence = db.combineEssence, budget = db.sessionBudget,
        counts = {}, queries = {}, tiers = {}, offers = {}, samples = {},
    }
    self.floors, self.sweeping = {}, {}
    table.insert(db.sniperLog, 1, self.current)
    while #db.sniperLog > maxSessions do table.remove(db.sniperLog) end
end

function Log:stop(reason)
    if not self.current then return end
    self:sample()
    self.current.ended, self.current.reason = time(), reason
    self.current = nil
end

function Log:count(name)
    local counts = self.current and self.current.counts
    if counts then counts[name] = (counts[name] or 0) + 1 end
end

function Log:error(message)
    self:count("errors")
    if self.current then self.current.lastError = tostring(message) end
end

function Log:query(kind, milliseconds)
    if not self.current then return end
    local query = self.current.queries[kind] or {count = 0, total = 0, slowest = 0}
    query.count, query.total = query.count + 1, math.floor(query.total + milliseconds)
    query.slowest = math.max(query.slowest, math.floor(milliseconds))
    self.current.queries[kind] = query
end

-- A new equipment search starts: the previous one becomes the known price floor.
function Log:sweep()
    self:count("sweeps")
    for tier, price in pairs(self.sweeping) do self.floors[tier] = price end
    self.sweeping = {}
end

function Log:price(tier, price, cap)
    self.sweeping[tier] = math.min(self.sweeping[tier] or price, price)
    if not self.current then return end
    local seen = self.current.tiers[tier] or {rows = 0, under = 0, lowest = price}
    seen.rows, seen.lowest = seen.rows + 1, math.min(seen.lowest, price)
    if price <= cap then seen.under = seen.under + 1 end
    self.current.tiers[tier] = seen
end

-- The cheapest listing of a tier in the latest search that saw one.
function Log:floor(tier)
    return self.sweeping[tier] or self.floors[tier]
end

-- Reagent prices, maximum buyouts and price floors at one moment.
function Log:sample()
    local current = self.current
    if not current or #current.samples >= maxSamples then return end
    local sample = {at = time(), prices = {}, caps = {}, floors = {}}
    for _, reagent in ipairs(config.reagents) do sample.prices[reagent.id] = model.price(self.db, reagent.id, time()) end
    for _, formula in ipairs(config.formulas) do
        local tier = formula.group .. formula.level
        local cap = model.threshold(formula, self.db, {}, time())
        sample.caps[tier], sample.floors[tier] = cap and math.floor(cap), self:floor(tier)
    end
    table.insert(current.samples, sample)
end

function Log:offer(entry)
    local current = self.current
    if not current or not entry.id then return end
    if #current.offers >= maxOffers then self:count("offersNotLogged"); return end
    table.insert(current.offers, {id = entry.id, at = time(), name = entry.name, tier = entry.group .. entry.band, cost = entry.cost, revenue = entry.revenue})
end

-- Records what happened to an offer. Confirmations can arrive after the session ended.
function Log:result(id, result)
    if not id then return end
    for _, session in ipairs(self.db.sniperLog) do
        for i = #(session.offers or {}), 1, -1 do
            local offer = session.offers[i]
            if offer.id == id then
                offer.result, offer.seconds = result, offer.seconds or math.max(0, time() - offer.at)
                return
            end
        end
    end
end
