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

-- The band of a level from 46 to 60, as used in config.formulas.
function model.band(level)
    return level <= 50 and "46–50" or level <= 55 and "51–55" or "56–60"
end

-- Item level decides the disenchant results. It is usually 5 above the required level the bands are named after,
-- but not always, so the required level alone can overvalue an item.
function model.disenchantLevel(itemLevel)
    return itemLevel - 5
end

-- The band of a found or purchased item. Older entries only have the item level in their key.
function model.entryBand(entry)
    local itemLevel = entry.itemLevel or type(entry.key) == "table" and entry.key.itemLevel
    if type(itemLevel) == "number" and itemLevel > 0 then return model.band(model.disenchantLevel(itemLevel)) end
    return model.band(entry.level)
end

-- The tier of an item by its real quality, item level and class, or nil when no formula covers it.
function model.itemTier(quality, itemLevel, class)
    local level = model.disenchantLevel(itemLevel)
    if quality ~= 2 or level < 46 or level > 60 or class ~= 2 and class ~= 4 then return nil end
    return (class == 2 and "Weapons" or "Armor") .. model.band(level)
end

-- The chosen sound for a setting in config.soundDefaults, and its position in the list.
function model.sound(db, setting)
    local default, position
    for index, sound in ipairs(config.alertSounds) do
        if sound.key == db[setting] then return sound, index end
        if sound.key == config.soundDefaults[setting] then default, position = sound, index end
    end
    return default, position
end

-- Earlier default minimum profits, by db.minProfitVersion. Values still equal to them were never edited.
local oldMinProfit = {
    [0] = {["Armor46–50"] = 12, ["Armor51–55"] = 12, ["Armor56–60"] = 15, ["Weapons46–50"] = 18, ["Weapons51–55"] = 30, ["Weapons56–60"] = 40},
    [1] = {["Armor46–50"] = 4, ["Armor51–55"] = 5, ["Armor56–60"] = 8, ["Weapons46–50"] = 6, ["Weapons51–55"] = 14, ["Weapons56–60"] = 20},
}

function model.initialize(saved)
    local db = type(saved) == "table" and saved or {}
    db.prices = type(db.prices) == "table" and db.prices or {}
    db.buffer = nil -- replaced by profitPercent and minProfit
    local floor = model.parseWhole(db.profitFloor, config.maxProfitPercent)
    db.profitPercent = model.parseWhole(db.profitPercent, config.maxProfitPercent) or floor and floor > 0 and floor or config.profitPercent
    db.profitFloor = nil -- replaced by profitPercent
    -- How each tier sets its minimum profit: "global" (profitPercent), "percent" (tierPercent) or "silver" (minProfit).
    db.profitMode = type(db.profitMode) == "table" and db.profitMode or {}
    db.tierPercent = type(db.tierPercent) == "table" and db.tierPercent or {}
    local manual = type(db.manualProfit) == "table" and db.manualProfit or {}
    db.manualProfit = nil -- replaced by profitMode
    db.minProfit = type(db.minProfit) == "table" and db.minProfit or {}
    db.combineEssence = db.combineEssence ~= false -- value Lesser Eternal Essence as a third of a Greater
    db.autoOpen = db.autoOpen == true -- open the window with the Auction House
    db.scale = model.clamp(tonumber(db.scale) or 1, 0.65, 1.5)
    db.sessionBudget = math.floor(model.clamp(tonumber(db.sessionBudget) or 50, 1, 10000))
    db.refreshMinutes = math.floor(model.clamp(tonumber(db.refreshMinutes) or 2, 1, 30))
    local focus = 0
    for _, level in ipairs(config.soundFocusLevels) do if level == db.soundFocus then focus = level end end
    db.soundFocus = focus
    for setting in pairs(config.soundDefaults) do db[setting] = model.sound(db, setting).key end
    for _, setting in ipairs({"buyKey", "disenchantKey", "sellKey"}) do
        local key = db[setting]
        db[setting] = type(key) == "string" and key ~= "" and #key < 40 and key or nil
        db[setting .. "On"] = db[setting .. "On"] ~= false
    end
    db.sniperTiers = type(db.sniperTiers) == "table" and db.sniperTiers or {}
    local old = oldMinProfit[db.minProfitVersion or db.minProfitChecked and 1 or 0]
    for _, formula in ipairs(config.formulas) do
        local key = formula.group .. formula.level
        db.sniperTiers[key] = db.sniperTiers[key] ~= false
        local mode = db.profitMode[key]
        if mode ~= "percent" and mode ~= "silver" then db.profitMode[key] = mode == nil and manual[key] == true and "silver" or "global" end
        db.tierPercent[key] = model.parseWhole(db.tierPercent[key], config.maxProfitPercent)
        if not db.tierPercent[key] and mode == "percent" then db.tierPercent[key] = db.profitPercent end
        if old and db.minProfit[key] == old[key] then db.minProfit[key] = nil end
        db.minProfit[key] = math.max(config.minimumProfit / 100, model.parseWhole(db.minProfit[key], config.maxMinProfit) or formula.minProfit)
    end
    db.minProfitVersion, db.minProfitChecked = 2, nil
    return db
end

function model.setMinProfit(db, formula, value)
    local key = formula.group .. formula.level
    local silver = model.parseWhole(value, config.maxMinProfit)
    silver = silver and math.max(config.minimumProfit / 100, silver)
    if not silver or silver == db.minProfit[key] then return false end
    db.minProfit[key] = silver
    return true
end

function model.setProfitPercent(db, value)
    local percent = model.parseWhole(value, config.maxProfitPercent)
    if not percent or percent == db.profitPercent then return false end
    db.profitPercent = percent
    return true
end

function model.profitMode(db, formula)
    return db.profitMode[formula.group .. formula.level]
end

-- Changes how a tier sets its minimum. Its own percentage and silver amount are kept for later;
-- the percentage starts at the global one.
function model.setProfitMode(db, formula, mode)
    local key = formula.group .. formula.level
    if db.profitMode[key] == mode then return false end
    db.profitMode[key] = mode
    if mode == "percent" then db.tierPercent[key] = db.tierPercent[key] or db.profitPercent end
    return true
end

function model.setTierPercent(db, formula, value)
    local key = formula.group .. formula.level
    local percent = model.parseWhole(value, config.maxProfitPercent)
    if not percent or percent == db.tierPercent[key] then return false end
    db.tierPercent[key] = percent
    return true
end

-- The minimum profit in copper for a tier whose items return net copper after the AH cut.
-- Without net, only a silver amount is known.
function model.minimum(formula, db, net)
    local key = formula.group .. formula.level
    local mode = db.profitMode[key]
    if mode == "silver" then return math.max(config.minimumProfit, db.minProfit[key] * 100) end
    return net and math.max(config.minimumProfit, net * (mode == "percent" and db.tierPercent[key] or db.profitPercent) / 100)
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

-- The reagent whose price decides what this one is worth, and how many of this one make one of it.
function model.source(db, id)
    local combine = db.combineEssence and config.combine[id]
    if combine then return combine.into, combine.count end
    return id, 1
end

-- What one reagent is worth before the AH cut, and the age of the price it is based on.
-- model.price() is the scanned price itself.
function model.unitValue(db, id, now)
    local source, count = model.source(db, id)
    local price, age = model.price(db, source, now)
    return price and price / count, age
end

function model.maxAge(db)
    return math.max(config.maxAge, db.refreshMinutes * 60 + config.queryInterval * (#config.reagents - 1) + config.queryTimeout)
end

-- The average revenue after the AH cut of recorded disenchants, {count, materials = {[id] = {total}}}, at the last scanned
-- prices. nil with fewer than least of them, or without all prices.
function model.recordedNet(db, sample, least)
    if type(sample) ~= "table" or type(sample.count) ~= "number" or sample.count < least or type(sample.materials) ~= "table" then return nil end
    local total = 0
    for id, amounts in pairs(sample.materials) do
        local price = model.unitValue(db, id, 0)
        if not price or type(amounts) ~= "table" or type(amounts.total) ~= "number" then return nil end
        total = total + price * amounts.total
    end
    return total / sample.count * (1 - config.auctionFee)
end

local function record(db, store)
    local value = type(db.disenchant) == "table" and db.disenchant[store]
    return type(value) == "table" and value or {}
end

-- What a tier's own disenchants with the Salvager brought on average, and how many there are.
function model.tierRecord(formula, db)
    local sample = record(db, "tiers")[formula.group .. formula.level]
    sample = type(sample) == "table" and sample.salvager
    return model.recordedNet(db, sample, config.recordTier), type(sample) == "table" and sample.count or 0
end

-- The same for one item.
function model.itemRecord(db, id, itemLevel, group)
    local class = group == "Weapons" and 2 or 4
    local sample = record(db, "items")[table.concat({id, 2, itemLevel, class, "salvager"}, ":")]
    return model.recordedNet(db, sample, config.recordItem), type(sample) == "table" and sample.count or 0
end

-- Expected revenue after the AH cut at the last scanned prices, however old, or nil when one is missing.
-- The lower of the configured yields and what the player's own disenchants gave, so a tier is never valued above its record.
function model.net(formula, db)
    local net = model.configuredNet(formula, db)
    return net and math.min(net, model.tierRecord(formula, db) or net)
end

-- The same by the configured yields alone.
function model.configuredNet(formula, db)
    local total = 0
    for id, quantity in pairs(formula.yields) do
        local price = model.unitValue(db, id, 0)
        if not price then return nil end
        total = total + price * quantity
    end
    return total * (1 - config.auctionFee)
end

-- Returns the maximum buyout, its state and the expected revenue after the AH cut.
-- The maximum buyout and revenue of an item with a worse record than its tier, whose maximum is tierCap and revenue tierNet.
-- A few poor disenchants are mostly luck, so the limit moves from the tier's to the item's own as count grows. The third
-- result is how far it has moved, the fourth the limit at the full record.
function model.itemCap(formula, db, tierCap, tierNet, net, count)
    local share = math.min(1, count / config.recordFull)
    local full = math.min(tierCap, net - math.max(config.recordProfit, model.minimum(formula, db, net)))
    return math.max(1, math.floor(tierCap - share * (tierCap - full))), math.floor(tierNet - share * (tierNet - net)), share, math.max(1, math.floor(full))
end

-- What the player's own results change about the maximum buyouts, at the last scanned prices, for display.
-- tiers: {formula, count, usual, own, before, after, lowered}; items: {name, count, usual, own, before, after, share, full, tier}, the
-- largest change first. usual and own are revenue after the AH cut, before and after the maximum buyouts.
function model.adjustments(db)
    local tiers, items, byKey = {}, {}, {}
    for _, formula in ipairs(config.formulas) do
        local usual = model.configuredNet(formula, db)
        local own, count = model.tierRecord(formula, db)
        local tier = {formula = formula, count = count, usual = usual, own = own}
        if usual then
            local net = model.net(formula, db)
            tier.net, tier.lowered = net, net < usual
            tier.before, tier.after = usual - model.minimum(formula, db, usual), net - model.minimum(formula, db, net)
        end
        tiers[#tiers + 1], byKey[formula.group .. formula.level] = tier, tier
    end
    for key, sample in pairs(record(db, "items")) do
        local id, itemLevel, class = tostring(key):match("^(%d+):2:(%d+):(%d+):salvager$")
        local group = class == "2" and "Weapons" or class == "4" and "Armor"
        local tier = group and byKey[group .. tostring(model.band(model.disenchantLevel(tonumber(itemLevel))))]
        local own = tier and tier.net and tier.after >= 1 and model.itemRecord(db, tonumber(id), tonumber(itemLevel), group)
        if own and own < math.floor(tier.net) then
            local before = math.floor(tier.after)
            local after, _, share, full = model.itemCap(tier.formula, db, before, tier.net, own, sample.count)
            items[#items + 1] = {id = tonumber(id), name = sample.name, count = sample.count, usual = tier.net, own = own, tier = tier.formula,
                before = before, after = after, share = share, full = full}
        end
    end
    table.sort(items, function(a, b)
        local first, second = a.before - a.after, b.before - b.after
        if first ~= second then return first > second end
        return a.id < b.id
    end)
    return tiers, items
end

function model.threshold(formula, db, phases, now)
    local total = 0
    local missing, stale, failed, partial = false, false, false, false
    for id, quantity in pairs(formula.yields) do
        local price, age = model.unitValue(db, id, now)
        local source = model.source(db, id)
        local phase = phases[source]
        if phase == "failed" or phase == "empty" then
            failed = true
        elseif not price then
            missing = true
        elseif age > model.maxAge(db) then
            stale = true
        else
            total = total + price * quantity
            partial = partial or db.prices[source].partial == true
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
    net = math.min(net, model.tierRecord(formula, db) or net)
    local cap = net - model.minimum(formula, db, net)
    if cap < 1 then
        return nil, partial and "partial" or "unprofitable", net
    end
    return cap, partial and "partial" or "ready", net
end
