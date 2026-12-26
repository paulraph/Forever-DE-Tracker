local _, addon = ...
local Bags = {}
Bags.__index = Bags
addon.Bags = Bags
local model, settings = addon.model, addon.config.disenchant

-- Equipment in the bags that can be disenchanted, and which of it may be disenchanted without asking.
-- Disenchanting cannot be undone, so only Sniper purchases are ready by themselves. Everything else needs a click,
-- or db.disenchant.others for uncommon items that are not soulbound.
function Bags.new(log)
    return setmetatable({log = log, data = log.data, items = {}, chosen = {}, done = {}, dirty = true, retryAt = 0, retries = 0}, Bags)
end

local function identity(bag, slot, id)
    if C_Item and C_Item.GetItemGUID and ItemLocation then
        local ok, guid = pcall(function()
            local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
            return C_Item.DoesItemExist(location) and C_Item.GetItemGUID(location) or nil
        end)
        if ok and guid then return guid end
    end
    return bag .. ":" .. slot .. ":" .. id
end

-- The item in a slot when it can be disenchanted. The second result is true when the game has not loaded it yet.
function Bags.read(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local link = info and info.hyperlink
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return nil end
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name, _, quality, itemLevel, _, _, _, _, equip, texture, _, class = get(link)
    if not name then return nil, true end
    if class ~= 2 and class ~= 4 or quality < 2 or quality > 4 or not equip or equip == "" or equip == "INVTYPE_NON_EQUIP_IGNORE" or equip == "INVTYPE_BODY" or equip == "INVTYPE_TABARD" or settings.impossible[id] then return nil end
    return {id = id, key = identity(bag, slot, id), bag = bag, slot = slot, link = link, name = name, quality = quality, itemLevel = itemLevel, class = class,
        texture = info.iconFileID or texture, bound = info.isBound == true, locked = info.isLocked == true, tier = model.itemTier(quality, itemLevel, class)}
end

-- Why an item is not in the queue: "never", "skipped" (left out by hand), "quality", "bound" or "other". nil when it is ready.
function Bags:reason(item)
    if self.data.never[item.id] then return "never" end
    local chosen = self.chosen[item.key]
    if chosen ~= nil then return not chosen and "skipped" or nil end
    if item.quality > 2 then return "quality" end
    if item.bound then return "bound" end
    if not item.purchase and not self.data.others then return "other" end
end

function Bags:changed()
    self.dirty, self.retries = true, 0
end

-- Rereads the bags when something changed. Items the game has not loaded yet are tried again for a while.
function Bags:update()
    if not self.dirty or GetTime() < self.retryAt then return end
    self.dirty = false
    local items, taken, live, missing = {}, {}, {}, false
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local item, loading = Bags.read(bag, slot)
            missing = missing or loading
            if item and self.done[item.key] then
                live[item.key] = true -- disenchanted, but its loot is not taken yet
            elseif item then
                items[#items + 1], live[item.key] = item, true
                item.purchase = self.log:purchase(item.id, item.name, taken)
                if item.purchase then taken[item.purchase] = true end
            end
        end
    end
    if missing and self.retries < 20 then
        self.dirty, self.retries, self.retryAt = true, self.retries + 1, GetTime() + 0.5
    else
        for _, keys in ipairs({self.chosen, self.done}) do
            for key in pairs(keys) do if not live[key] then keys[key] = nil end end
        end
    end
    self.items = items
    self:sort()
end

local order = {other = 2, skipped = 3, bound = 4, quality = 5, never = 6}

-- Ready items first, equal items together.
function Bags:sort()
    self.ready = 0
    for _, item in ipairs(self.items) do
        item.reason = self:reason(item)
        if not item.reason then self.ready = self.ready + 1 end
    end
    table.sort(self.items, function(a, b)
        local x, y = a.reason and order[a.reason] or 1, b.reason and order[b.reason] or 1
        if x ~= y then return x < y end
        if a.name ~= b.name then return a.name < b.name end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
end

-- The item to disenchant next.
function Bags:next()
    for _, item in ipairs(self.items) do
        if item.reason then return nil end
        if not item.locked then return item end
    end
end

-- Adds an item to the queue or takes it out, until it leaves the bags or the interface reloads.
function Bags:toggle(item)
    if self.data.never[item.id] then return end
    self.chosen[item.key] = item.reason ~= nil
    self:sort()
end

-- Marks every copy of an item as never to disenchant, or removes that mark. Saved.
function Bags:toggleNever(item)
    self.data.never[item.id] = not self.data.never[item.id] or nil
    self:sort()
end

function Bags:setOthers(enabled)
    self.data.others = enabled
    self:sort()
end
