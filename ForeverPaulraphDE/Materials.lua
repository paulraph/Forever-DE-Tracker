local _, addon = ...
local Materials = {}
Materials.__index = Materials
addon.Materials = Materials
local config, model = addon.config, addon.model
local daySeconds = 86400

local function validDay(day)
    return type(day) == "table" and type(day.sum) == "number" and type(day.count) == "number" and day.count > 0 and day.sum > 0
end

-- db.priceDays keeps each reagent's average scanned price per day: [id][day] = {sum, count}.
function Materials.new(db)
    db.priceDays = type(db.priceDays) == "table" and db.priceDays or {}
    for _, reagent in ipairs(config.reagents) do
        local days = type(db.priceDays[reagent.id]) == "table" and db.priceDays[reagent.id] or {}
        db.priceDays[reagent.id] = days
        for key, day in pairs(days) do
            if type(key) ~= "number" or not validDay(day) then days[key] = nil end
        end
    end
    return setmetatable({db = db}, Materials)
end

function Materials.today()
    return math.floor(time() / daySeconds)
end

function Materials:record(id, price)
    local days, today = self.db.priceDays[id], Materials.today()
    if not days or not price or price <= 0 then return end
    local day = days[today] or {sum = 0, count = 0}
    day.sum, day.count = day.sum + price, day.count + 1
    days[today] = day
    for key in pairs(days) do
        if key <= today - config.priceDaysKept then days[key] = nil end
    end
end

-- Fills days this addon did not scan from ForeverForge's own history, when available.
function Materials:import()
    for _, reagent in ipairs(config.reagents) do
        local days = self.db.priceDays[reagent.id]
        for key, day in pairs(addon.foreverForge.dailyPrices(reagent.id)) do
            if not days[key] and key < Materials.today() and key > Materials.today() - config.priceDaysKept and validDay(day) then
                days[key] = {sum = day.sum, count = day.count}
            end
        end
    end
end

-- Compares the last scanned price with its usual daily average.
-- state: missing, stale, learning, high, usual, low or falling. Only "low" means hold.
function Materials:advice(id)
    local price, age = model.price(self.db, id, time())
    local days, today = self.db.priceDays[id], Materials.today()
    local sum, count = 0, 0
    for key, day in pairs(days) do
        if key > today - config.priceDaysUsed then sum, count = sum + day.sum / day.count, count + 1 end
    end
    local result = {price = price, days = count, usual = count > 0 and sum / count or nil}
    if not price then result.state = "missing"; return result end
    if age > config.adviceMaxAge then result.state = "stale"; return result end
    if count < config.adviceMinDays then result.state = "learning"; return result end
    result.change = price / result.usual - 1
    local function average(key) local day = days[key]; return day and day.sum / day.count end
    local yesterday, before = average(today - 1), average(today - 2)
    local drop = 1 - config.adviceFalling
    if result.change >= config.adviceHigh then
        result.state = "high"
    elseif result.change > -config.adviceLow then
        result.state = "usual"
    elseif yesterday and before and yesterday < before * drop and price < yesterday * drop then
        result.state = "falling"
    else
        result.state = "low"
    end
    return result
end

-- Reagents in the bags and bank.
function Materials:owned(id)
    local get = C_Item and C_Item.GetItemCount or GetItemCount
    local ok, count = pcall(get, id, true)
    return ok and type(count) == "number" and count or 0
end

-- What purchased items are expected to return at the last scanned prices, or nil without all prices.
function Materials:worth(purchases)
    local net, total = {}, 0
    for _, formula in ipairs(config.formulas) do net[formula.group .. formula.level] = model.net(formula, self.db) end
    for _, entry in ipairs(purchases) do
        local value = type(entry.level) == "number" and entry.group and net[entry.group .. model.band(entry.level)]
        if not value then return nil end
        total = total + math.floor(value)
    end
    return total
end

-- Purchases of the last days in all sessions: count, cost, expected return when bought and now.
function Materials:recent(sessions, days)
    local entries, cost, expected = {}, 0, 0
    for _, session in ipairs(sessions) do
        for _, entry in ipairs(session.purchases or {}) do
            if (entry.at or 0) >= time() - days * daySeconds then
                entries[#entries + 1] = entry
                cost, expected = cost + entry.cost, expected + entry.revenue
            end
        end
    end
    return #entries, cost, expected, self:worth(entries)
end
