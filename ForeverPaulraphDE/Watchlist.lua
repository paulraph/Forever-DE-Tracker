local _, addon = ...
local Watchlist = {}
Watchlist.__index = Watchlist
addon.Watchlist = Watchlist
local config, model = addon.config, addon.model

function Watchlist.identity(key)
    return table.concat({key.itemID or 0, key.itemLevel or 0, key.itemSuffix or 0, key.battlePetSpeciesID or 0}, ":")
end

local function copyKey(key)
    return {itemID = key.itemID, itemLevel = key.itemLevel or 0, itemSuffix = key.itemSuffix or 0, battlePetSpeciesID = key.battlePetSpeciesID or 0}
end

local function validSaved(item)
    return type(item) == "table" and type(item.key) == "table" and type(item.key.itemID) == "number"
        and type(item.name) == "string" and type(item.group) == "string" and type(item.band) == "string"
        and type(item.bought) == "number" and type(item.profit) == "number" and type(item.at) == "number"
end

-- db.watch keeps confirmed purchases across sessions. live holds the prices seen this session and is not saved.
function Watchlist.new(db)
    local self = setmetatable({db = db, live = {}}, Watchlist)
    if type(db.watch) ~= "table" then
        db.watch = {}
        for _, session in ipairs(type(db.nativeSessions) == "table" and db.nativeSessions or {}) do
            for _, entry in ipairs(session.purchases or {}) do self:purchase(entry) end
        end
    end
    for id, item in pairs(db.watch) do
        if not validSaved(item) then
            db.watch[id] = nil
        elseif (tonumber(item.key.itemLevel) or 0) > 0 then
            -- Earlier versions chose the band by required level.
            item.band = model.entryBand(item)
        end
    end
    return self
end

function Watchlist:reset()
    self.live = {}
end

function Watchlist:purchase(entry)
    local key = entry.key
    if type(key) ~= "table" or type(key.itemID) ~= "number" or type(entry.level) ~= "number" or not entry.name or not entry.group then return end
    local id = Watchlist.identity(key)
    local item = self.db.watch[id] or {key = copyKey(key), bought = 0, profit = 0, at = 0}
    item.name, item.group, item.band = entry.name, entry.group, model.entryBand(entry)
    item.bought = item.bought + 1
    item.profit = item.profit + entry.revenue - entry.cost
    item.at = math.max(item.at, entry.at or time())
    self.db.watch[id] = item
    self:prune()
end

-- Forgets the least bought, then oldest, item once the saved list is full.
function Watchlist:prune()
    local count, worst = 0, nil
    for id, item in pairs(self.db.watch) do
        count = count + 1
        local other = worst and self.db.watch[worst]
        if not other or item.bought < other.bought or item.bought == other.bought and item.at < other.at then worst = id end
    end
    if count > config.watchSaved then self.db.watch[worst] = nil end
end

function Watchlist:frequent(id)
    local item = self.db.watch[id]
    return item ~= nil and item.bought >= config.watchMinBought
end

-- Starts watching prices at or near the maximum buyout; stops once they are clearly out of reach.
function Watchlist:observe(key, item, price, cap)
    local id = Watchlist.identity(key)
    local live, over = self.live[id], price / cap - 1
    if not self:frequent(id) and over > config.watchMargin * (live and 2 or 1) then
        self.live[id] = nil
        return
    end
    self.live[id] = {key = copyKey(key), name = item.name, group = item.group, band = item.band, price = price, cap = cap}
end

function Watchlist:unlisted(id)
    if self.live[id] then self.live[id].price = nil end
end

-- Frequent purchases first, then the items closest to their maximum buyout.
-- With limits, only includes tiers that can currently be bought.
function Watchlist:list(limits)
    local frequent, near = {}, {}
    local function add(rows, id, item, saved)
        if limits and not limits[item.group .. item.band] then return end
        local live = self.live[id]
        rows[#rows + 1] = {
            id = id, key = item.key, name = item.name, group = item.group, band = item.band,
            bought = saved and saved.bought or 0, frequent = rows == frequent,
            price = live and live.price, over = live and live.price and live.price / live.cap - 1, seen = live ~= nil,
        }
    end
    for id, item in pairs(self.db.watch) do
        if self:frequent(id) then add(frequent, id, item, item) end
    end
    for id, item in pairs(self.live) do
        if not self:frequent(id) then add(near, id, item, self.db.watch[id]) end
    end
    table.sort(frequent, function(a, b)
        if a.bought ~= b.bought then return a.bought > b.bought end
        return a.id < b.id
    end)
    table.sort(near, function(a, b)
        local x, y = a.over or math.huge, b.over or math.huge
        if x ~= y then return x < y end
        return a.id < b.id
    end)
    while #frequent > config.watchFrequent do table.remove(frequent) end
    for _, row in ipairs(near) do
        if #frequent >= config.watchLimit then break end
        frequent[#frequent + 1] = row
    end
    return frequent
end
