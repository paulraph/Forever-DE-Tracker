local _, addon = ...
local config = addon.config
local model = {}
addon.model = model

function model.clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function model.parseWhole(value, maximum)
    local number = tonumber(value)
    if not number or number ~= number or number < 0 or number > maximum or number % 1 ~= 0 then
        return nil
    end
    return number
end

-- The band of a required level from 46 to 60, as used in config.formulas.
function model.band(level)
    return level <= 50 and "46–50" or level <= 55 and "51–55" or "56–60"
end

function model.alertSound(db)
    for index, sound in ipairs(config.alertSounds) do
        if sound.key == db.alertSound then return sound, index end
    end
    return config.alertSounds[1], 1
end

-- Earlier default minimum profits, by db.minProfitVersion. Values still equal to them were never edited.
local oldMinProfit = {
    [0] = {["Armor46–50"] = 12, ["Armor51–55"] = 12, ["Armor56–60"] = 15, ["Weapons46–50"] = 18, ["Weapons51–55"] = 30, ["Weapons56–60"] = 40},
    [1] = {["Armor46–50"] = 4, ["Armor51–55"] = 5, ["Armor56–60"] = 8, ["Weapons46–50"] = 6, ["Weapons51–55"] = 14, ["Weapons56–60"] = 20},
}

function model.initialize(saved)
    local db = type(saved) == "table" and saved or {}
    db.prices = type(db.prices) == "table" and db.prices or {}
    db.buffer = nil -- replaced by minProfit and profitFloor
    db.profitFloor = model.parseWhole(db.profitFloor, config.maxProfitFloor) or 0
    db.minProfit = type(db.minProfit) == "table" and db.minProfit or {}
    db.scale = model.clamp(tonumber(db.scale) or 1, 0.65, 1.5)
    db.sessionBudget = math.floor(model.clamp(tonumber(db.sessionBudget) or 50, 1, 10000))
    db.refreshMinutes = math.floor(model.clamp(tonumber(db.refreshMinutes) or 2, 1, 30))
    db.alertSound = model.alertSound(db).key
    db.sniperTiers = type(db.sniperTiers) == "table" and db.sniperTiers or {}
    local old = oldMinProfit[db.minProfitVersion or db.minProfitChecked and 1 or 0]
    for _, formula in ipairs(config.formulas) do
        local key = formula.group .. formula.level
        db.sniperTiers[key] = db.sniperTiers[key] ~= false
        if old and db.minProfit[key] == old[key] then db.minProfit[key] = nil end
        db.minProfit[key] = model.parseWhole(db.minProfit[key], config.maxMinProfit) or formula.minProfit
    end
    db.minProfitVersion, db.minProfitChecked = 2, nil
    return db
end

function model.setMinProfit(db, formula, value)
    local key = formula.group .. formula.level
    local silver = model.parseWhole(value, config.maxMinProfit)
    if not silver or silver == db.minProfit[key] then return false end
    db.minProfit[key] = silver
    return true
end

function model.setProfitFloor(db, value)
    local percent = model.parseWhole(value, config.maxProfitFloor)
    if not percent or percent == db.profitFloor then return false end
    db.profitFloor = percent
    return true
end

function model.money(value)
    value = math.floor(value)
    if value < 0 then return "-" .. model.money(-value) end
    return string.format("%dg %02ds %02dc", math.floor(value / 10000), math.floor(value / 100) % 100, value % 100)
end

function model.price(db, id, now)
    local entry = db.prices[id]
    if type(entry) ~= "table" or type(entry.price) ~= "number" or entry.price <= 0 or type(entry.at) ~= "number" then
        return nil
    end
    return entry.price, math.max(0, now - entry.at)
end

function model.maxAge(db)
    return math.max(config.maxAge, db.refreshMinutes * 60 + config.queryInterval * (#config.reagents - 1) + config.queryTimeout)
end

-- Expected revenue after the AH cut at the last scanned prices, however old, or nil when one is missing.
function model.net(formula, db)
    local total = 0
    for id, quantity in pairs(formula.yields) do
        local price = model.price(db, id, 0)
        if not price then return nil end
        total = total + price * quantity
    end
    return total * (1 - config.auctionFee)
end

-- Returns the maximum buyout, its state and the expected revenue after the AH cut.
function model.threshold(formula, db, phases, now)
    local total = 0
    local missing, stale, failed, partial = false, false, false, false
    for id, quantity in pairs(formula.yields) do
        local price, age = model.price(db, id, now)
        local phase = phases[id]
        if phase == "failed" or phase == "empty" then
            failed = true
        elseif not price then
            missing = true
        elseif age > model.maxAge(db) then
            stale = true
        else
            total = total + price * quantity
            partial = partial or db.prices[id].partial == true
        end
    end
    if failed then
        return nil, "failed"
    end
    if stale then
        return nil, "stale"
    end
    if missing then
        return nil, "missing"
    end
    local net = total * (1 - config.auctionFee)
    local profit = math.max(db.minProfit[formula.group .. formula.level] * 100, net * db.profitFloor / 100)
    local cap = net - profit
    if cap < 1 then
        return nil, partial and "partial" or "unprofitable", net
    end
    return cap, partial and "partial" or "ready", net
end
