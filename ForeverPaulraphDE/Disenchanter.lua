local _, addon = ...
local Disenchanter = {}
Disenchanter.__index = Disenchanter
addon.Disenchanter = Disenchanter
local settings = addon.config.disenchant

-- Follows one disenchant from the player's click to its loot and records it, whether it was cast with this addon's button or
-- not. It never casts anything itself: the secure button does, on the player's own click or key press.
Disenchanter.events = {"UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED", "ITEM_LOCK_CHANGED",
    "LOOT_READY", "LOOT_OPENED", "UI_ERROR_MESSAGE", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED"}

function Disenchanter.new(db)
    local log = addon.DisenchantLog.new(db)
    return setmetatable({db = db, log = log, data = log.data, bags = addon.Bags.new(log), clickAt = 0}, Disenchanter)
end

-- True while the Arcane Salvager's effect is on the player.
function Disenchanter.salvager()
    if not C_UnitAuras or not C_UnitAuras.GetPlayerAuraBySpellID then return false end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, settings.salvagerAura)
    return ok and aura ~= nil
end

function Disenchanter.known()
    local get = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell or IsSpellKnown
    return get and get(settings.spell) and true or false
end

-- The item a click may disenchant now, or nil and why not: combat, unknown, casting, salvager or empty.
function Disenchanter:target()
    if self.combat or InCombatLockdown() then return nil, "combat" end
    if not Disenchanter.known() then return nil, "unknown" end
    if self.cast or UnitCastingInfo("player") or UnitChannelInfo and UnitChannelInfo("player") then return nil, "casting" end
    local item = self.bags:next()
    if not item then return nil, "empty" end
    if self.data.needSalvager and not Disenchanter.salvager() then return nil, "salvager" end
    return item
end

-- Called just before a click casts. False when the click must do nothing: too fast, or the slot holds something else by now.
function Disenchanter:click(item)
    local now = GetTime()
    if now < self.clickAt or item ~= self:target() then return false end
    local actual = addon.Bags.read(item.bag, item.slot)
    if not actual or actual.key ~= item.key or actual.id ~= item.id then
        self.bags:changed()
        return false
    end
    self.clickAt = now + settings.clickDelay
    self.clicked, self.notice = {item = item, at = now}, nil
    return true
end

local function readLoot()
    local materials, known = {}, true
    local count = GetNumLootItems()
    for slot = 1, count do
        local link = GetLootSlotLink(slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        local quantity = select(3, GetLootSlotInfo(slot))
        -- Incomplete: LOOT_OPENED follows LOOT_READY and may have the rest.
        if not id or type(quantity) ~= "number" or quantity <= 0 then return nil end
        materials[id] = (materials[id] or 0) + quantity
        known = known and settings.materials[id] == true
    end
    if count > 0 then return materials, known end
end

function Disenchanter:finish(materials)
    local cast = self.cast
    self.cast = nil
    self.log:record(cast.item, materials, cast.salvager)
    if cast.item then self.bags.done[cast.item.key] = true else self.log:count("unknownItem") end
    self.bags:changed()
end

function Disenchanter:onEvent(event, a, b, c, d)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Fires just before the interface locks, so the button can still be put away.
        self.combat, self.clicked = true, nil
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        self.combat = nil
        self.bags:changed()
        return
    elseif event == "BAG_UPDATE_DELAYED" then
        self.bags:changed()
        return
    end
    -- Disenchanting is impossible in combat, and event values may be hidden from addons there.
    if self.combat then return end
    local now = GetTime()
    if event == "UNIT_SPELLCAST_SENT" then
        if a ~= "player" or d ~= settings.spell then return end
        local source = self.clicked and now - self.clicked.at <= settings.targetWindow and self.clicked
            or self.locked and now - self.locked.at <= settings.lockWindow and self.locked
        self.cast = {guid = c, at = now, item = source and source.item, salvager = Disenchanter.salvager()}
        self.clicked, self.locked = nil, nil
    elseif event == "ITEM_LOCK_CHANGED" then
        -- The game locks the item being disenchanted, which identifies it when it was not cast with this addon's button.
        if type(a) ~= "number" or type(b) ~= "number" or a < 0 then return end
        if self.cast and self.cast.item then return end
        local item = addon.Bags.read(a, b)
        if not item or not item.locked then return end
        if self.cast then self.cast.item = item else self.locked = {item = item, at = now} end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local cast = self.cast
        if a ~= "player" or c ~= settings.spell or not cast or cast.guid ~= b then return end
        cast.done = now
        if cast.loot then self:finish(cast.loot) end
    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        -- A press during a cast fails with another id and must not end the running one.
        if a ~= "player" or c ~= settings.spell or not self.cast or self.cast.guid ~= b or self.cast.done then return end
        self.log:count(event == "UNIT_SPELLCAST_FAILED" and "failed" or "interrupted")
        self.failed, self.cast = {item = self.cast.item, at = now}, nil
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        local cast = self.cast
        if not cast then return end
        local materials, known = readLoot()
        if not materials then return end
        if cast.done then self:finish(materials) elseif known then cast.loot = materials end
    elseif event == "UI_ERROR_MESSAGE" then
        self:refused(b)
    end
end

-- The game says an item cannot be disenchanted: never offer it again.
function Disenchanter:refused(message)
    if type(message) ~= "string" or issecretvalue and issecretvalue(message) then return end
    if message ~= ERR_CANT_BE_DISENCHANTED and not message:lower():find("cannot be disenchanted", 1, true) then return end
    local source = self.cast or self.clicked or self.failed
    local item = source and GetTime() - source.at <= settings.targetWindow and source.item
    if not item then return end
    self.data.never[item.id] = true
    self.cast, self.clicked, self.failed = nil, nil, nil
    self.notice = item.name .. " cannot be disenchanted. It is not offered again."
    self.bags:changed()
end

-- Ends casts whose events never came. A finished one still counts, without its materials.
function Disenchanter:tick()
    local cast, now = self.cast, GetTime()
    if not cast then return end
    if cast.done and now - cast.done > settings.lootWindow then
        self:finish(nil)
    elseif not cast.done and now - cast.at > settings.castWindow then
        self.log:count("unanswered")
        self.cast = nil
    end
end
