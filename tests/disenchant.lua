-- Disenchanting: bags and queue, following casts to their loot, sessions, import, the secure button and the tab.
local addon = {}
for _, name in ipairs({"Config", "Model", "KeyBinding", "DisenchantLog", "Bags", "Disenchanter", "DisenchantButton", "DisenchantView"}) do
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
local model, spell = addon.model, addon.config.disenchant.spell
unpack = unpack or table.unpack
date = os.date
local now, clock, combat, aura, casting = 1000000, 100, false, true, nil
time = function() return now end
GetTime = function() return clock end
InCombatLockdown = function() return combat end
UnitCastingInfo = function() return casting end
UnitChannelInfo, IsSpellKnown, IsPlayerSpell, C_SpellBook, issecretvalue = nil, nil, function() return true end, nil, nil
C_UnitAuras = {GetPlayerAuraBySpellID = function(id) return id == 1283701 and aura and {} or nil end}
ERR_CANT_BE_DISENCHANTED = "Item cannot be disenchanted"
NUM_BAG_SLOTS = 0

-- id = name, quality, item level, class, equip slot
local info = {
    [1] = {"Runecloth Belt", 2, 53, 4, "INVTYPE_WAIST"},
    [2] = {"Test Sword of Power", 2, 58, 2, "INVTYPE_WEAPON"},
    [3] = {"Rare Helm", 3, 60, 4, "INVTYPE_HEAD"},
    [4] = {"Linen Cloth", 1, 5, 7, ""},
    [11287] = {"Lesser Magic Wand", 2, 10, 2, "INVTYPE_RANGEDRIGHT"},
}
local bag, unloaded = {}, false
GetItemInfo = function(link)
    local id = type(link) == "number" and link or tonumber(link:match("item:(%d+)"))
    local item = info[id]
    if not item or unloaded then return nil end
    return item[1], link, item[2], item[3], 50, "", "", 1, item[5], 1, 100, item[4]
end
C_Item = {DoesItemExist = function(place) return bag[place] ~= nil end, GetItemGUID = function(place) return bag[place].guid end}
ItemLocation = {CreateFromBagAndSlot = function(_, _, slot) return slot end}
C_Container = {
    GetContainerNumSlots = function(index) return index == 0 and 16 or 0 end,
    GetContainerItemInfo = function(_, slot)
        local item = bag[slot]
        return item and {hyperlink = "item:" .. item.id, isBound = item.bound, isLocked = item.locked}
    end,
}
local function put(slot, id, guid, bound) bag[slot] = {id = id, guid = guid, bound = bound} end
local loot = {}
GetNumLootItems = function() return #loot end
GetLootSlotLink = function(i) return loot[i][1] and "item:" .. loot[i][1] end
GetLootSlotInfo = function(i) return 1, "", loot[i][2] end

local function purchase(id, name, cost, at, auction)
    return {id = auction, key = {itemID = id}, name = name, cost = cost, revenue = cost + 100, at = at}
end
local function fresh(saved)
    local db = model.initialize(saved)
    for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 1000, at = now} end
    db.combineEssence = false -- every reagent is worth the same here
    db.nativeSessions = db.nativeSessions or {}
    return addon.Disenchanter.new(db), db
end
local function cast(tracker, guid)
    tracker:onEvent("UNIT_SPELLCAST_SENT", "player", "", guid, spell)
end
local function finish(tracker, guid, ...)
    loot = {...}
    tracker:onEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spell)
    tracker:onEvent("LOOT_READY")
    tracker:onEvent("LOOT_OPENED")
end
local function near(a, b) return math.abs(a - b) < 0.01 end

-- Tiers follow the real item level and quality.
assert(model.itemTier(2, 55, 4) == "Armor46–50" and model.itemTier(2, 56, 2) == "Weapons51–55" and model.itemTier(2, 65, 4) == "Armor56–60")
assert(not model.itemTier(3, 58, 4) and not model.itemTier(2, 50, 4) and not model.itemTier(2, 66, 4) and not model.itemTier(2, 58, 7))

-- Only purchases are ready by themselves, matched one to one, latest first.
do
    local tracker, db = fresh({})
    local old, new = purchase(1, "Runecloth Belt", 9000, now - 500, 11), purchase(1, "Runecloth Belt", 9500, now - 100, 12)
    local gone = purchase(2, "Test Sword of Power", 30000, now - 31 * 86400, 13)
    db.nativeSessions = {{purchases = {new, old, gone}}}
    put(1, 1, "a"); put(2, 1, "b"); put(3, 1, "c"); put(4, 2, "d"); put(5, 3, "e"); put(6, 4, "f"); put(7, 11287, "g"); put(8, 2, "h", true)
    local bags = tracker.bags
    bags:update()
    assert(#bags.items == 6 and bags.ready == 2 and bags.items[1].purchase == new and bags.items[2].purchase == old)
    local byKey = {}
    for _, item in ipairs(bags.items) do byKey[item.key] = item end
    assert(byKey.c.reason == "other" and byKey.d.reason == "other" and byKey.e.reason == "quality" and byKey.h.reason == "bound")
    -- Other green items need the setting; rare and soulbound ones always need a click.
    bags:setOthers(true)
    assert(bags.ready == 4 and byKey.e.reason == "quality" and byKey.h.reason == "bound")
    bags:setOthers(false)
    bags:toggle(byKey.e)
    assert(not byKey.e.reason and bags.ready == 3)
    bags:toggle(byKey.a)
    assert(byKey.a.reason == "skipped" and bags.ready == 2)
    -- A choice belongs to one item and is forgotten once it is gone. Never applies to every copy and is saved.
    bags:changed(); bags:update()
    assert(bags.ready == 2)
    bag[5] = nil
    bags:changed(); bags:update()
    assert(bags.chosen.e == nil and bags.chosen.a == false)
    bags:toggleNever(byKey.b)
    assert(bags.ready == 0 and db.disenchant.never[1])
    bags:toggle(byKey.b)
    assert(bags.ready == 0)
    bags:toggleNever(byKey.b)
    assert(bags.ready == 1 and not db.disenchant.never[1])
    -- Items the game has not loaded are read again later.
    unloaded = true
    bags:changed(); bags:update()
    assert(#bags.items == 0 and bags.dirty)
    unloaded, clock = false, clock + 1
    bags:update()
    assert(#bags.items == 5 and not bags.dirty)
end

-- A click, its cast and its loot become one entry with the real cost.
local function ready()
    bag = {}
    local tracker, db = fresh({})
    db.nativeSessions = {{purchases = {purchase(1, "Runecloth Belt", 2000, now, 21), purchase(1, "Runecloth Belt", 2100, now - 1, 22)}}}
    put(1, 1, "a"); put(2, 1, "b")
    tracker.bags:update()
    return tracker, db
end
do
    local tracker, db = ready()
    local item = tracker:target()
    assert(item and tracker:click(item) and not tracker:click(item)) -- the second click is too fast
    cast(tracker, "c1")
    assert(select(2, tracker:target()) == "casting")
    -- Pressing again during the cast fails with another id and changes nothing.
    tracker:onEvent("UNIT_SPELLCAST_FAILED", "player", "c2", spell)
    now = now + 3
    finish(tracker, "c1", {11176, 2}, {11176, 1}, {16202, 1})
    local session = db.disenchant.sessions[1]
    assert(#session.entries == 1 and not tracker.cast)
    local entry = session.entries[1]
    assert(entry.materials[11176] == 3 and entry.materials[16202] == 1 and entry.tier == "Armor46–50" and entry.salvager and entry.cost == 2000 and entry.auction == 21)
    -- With the switch on, the Lesser in it is worth a third of a Greater.
    db.combineEssence = true
    assert(near(tracker.log:value(entry.materials), (3 + 1 / 3) * 950))
    db.combineEssence = false
    assert(entry.value == 3800 and entry.expected == math.floor(model.net(addon.config.formulas[1], db)))
    assert(db.nativeSessions[1].purchases[1].disenchanted == now)
    -- Still in the bags while its loot is open, but not offered again.
    tracker.bags:update()
    assert(#tracker.bags.items == 1 and tracker:target().key == "b" and tracker:target().purchase.id == 22)
    bag[1] = nil
    tracker:onEvent("BAG_UPDATE_DELAYED"); tracker.bags:update()
    assert(next(tracker.bags.done) == nil)
    local result = tracker.log:summary(session)
    assert(result.count == 1 and result.bought == 1 and near(result.profit, 1800) and near(result.worth, 3800) and near(result.got, 3800) and result.average > 0)
    local total = tracker.log:summary()
    assert(total.count == 1 and near(total.profit, 1800) and total.materials[11176] == 3)
    local sample = db.disenchant.items["1:2:53:4:salvager"]
    assert(sample.count == 1 and sample.name == "Runecloth Belt" and sample.materials[11176].total == 3 and db.disenchant.tiers["Armor46–50"].salvager.count == 1)
end

-- Casts from outside the addon are identified by the item lock, before or after the cast is sent.
for _, first in ipairs({true, false}) do
    local tracker, db = ready()
    bag[2].locked = true
    if first then tracker:onEvent("ITEM_LOCK_CHANGED", 0, 2) end
    cast(tracker, "m1")
    if not first then tracker:onEvent("ITEM_LOCK_CHANGED", 0, 2) end
    tracker:onEvent("ITEM_LOCK_CHANGED", 0, 1) -- not locked: an unlock is no target
    finish(tracker, "m1", {11176, 4})
    assert(db.disenchant.sessions[1].entries[1].id == 1 and tracker.bags.done.b)
end

-- Nothing is lost: loot before success, unreadable loot, unknown items; other loot is not taken for materials.
do
    local tracker, db = ready()
    cast(tracker, "x1")
    loot = {{4, 1}}
    tracker:onEvent("LOOT_READY")
    assert(not tracker.cast.loot)
    loot = {{11176, 2}}
    tracker:onEvent("LOOT_READY")
    assert(not db.disenchant.sessions[1])
    tracker:onEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "x1", spell)
    local session = db.disenchant.sessions[1]
    assert(#session.entries == 1 and not session.entries[1].id and session.entries[1].materials[11176] == 2 and session.counts.unknownItem == 1)
    assert(tracker:click(tracker:target()))
    cast(tracker, "x2")
    finish(tracker, "x2", {nil, 1})
    assert(tracker.cast)
    clock = clock + 9
    tracker:tick()
    assert(#session.entries == 2 and session.entries[2].unread and session.entries[2].cost == 2000 and not tracker.cast)
    -- Unknown results count as disenchanted, but cannot distort profit or yields.
    local result = tracker.log:summary(session)
    assert(result.count == 2 and result.unread == 1 and result.bought == 0 and result.profit == 0 and not next(db.disenchant.items))
    assert(tracker.log:summary().bought == 0)
    -- Interrupted and unanswered casts record nothing.
    cast(tracker, "x3")
    tracker:onEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "x3", spell)
    cast(tracker, "x4")
    clock = clock + 16
    tracker:tick()
    assert(#session.entries == 2 and session.counts.interrupted == 1 and session.counts.unanswered == 1 and not tracker.cast)
    -- Another spell or unit is ignored.
    tracker:onEvent("UNIT_SPELLCAST_SENT", "player", "", "y", 1)
    tracker:onEvent("UNIT_SPELLCAST_SENT", "target", "", "y", spell)
    assert(not tracker.cast)
end

-- Reasons not to disenchant, moved items and refused ones.
do
    local tracker, db = ready()
    local item = tracker:target()
    aura = false
    assert(select(2, tracker:target()) == "salvager" and not tracker:click(item))
    db.disenchant.needSalvager = false
    assert(tracker:target() == item)
    tracker:onEvent("PLAYER_REGEN_DISABLED")
    assert(select(2, tracker:target()) == "combat")
    tracker:onEvent("PLAYER_REGEN_ENABLED")
    aura, casting = true, "Mount"
    assert(select(2, tracker:target()) == "casting")
    casting, clock = nil, clock + 1
    tracker.bags:update()
    item = tracker:target()
    bag[item.slot] = {id = 3, guid = "swapped"}
    assert(not tracker:click(item) and tracker.bags.dirty)
    tracker.bags:update()
    item = tracker:target()
    assert(item.key == "b" and tracker:click(item))
    tracker:onEvent("UI_ERROR_MESSAGE", 1, "Not enough mana")
    assert(not db.disenchant.never[1])
    tracker:onEvent("UI_ERROR_MESSAGE", 1, ERR_CANT_BE_DISENCHANTED)
    tracker.bags:update()
    assert(db.disenchant.never[1] and tracker.notice and select(2, tracker:target()) == "empty")
end

-- Sessions end by a long break or by hand, stay limited and survive malformed data.
do
    local tracker, db = ready()
    local log = tracker.log
    local item = tracker:target()
    log:record(item, {[11176] = 2}, false)
    now = now + 899
    log:record(nil, {[11176] = 1}, true)
    assert(#db.disenchant.sessions == 1 and log:summary(log:current()).withoutSalvager == 1 and log:summary(log:current()).average == 0)
    now = now + 901
    assert(not log:current())
    log:record(nil, {[11176] = 1}, true)
    log:close()
    log:record(nil, {[999] = 1}, true)
    assert(#db.disenchant.sessions == 3 and not log:summary(log:current()).complete)
    for _ = 1, 60 do log:close(); log:record(nil, {}, true) end
    assert(#db.disenchant.sessions == addon.config.disenchant.sessions)
    local reloaded = addon.DisenchantLog.new({prices = {}, disenchant = {since = "x", sessions = {1, {started = 5}, {started = 5, entries = {}}}, total = 3, never = "no", others = 1}})
    assert(#reloaded.data.sessions == 1 and reloaded.data.sessions[1].ended == 5 and reloaded.data.total.count == 0 and reloaded.data.needSalvager and not reloaded.data.others)
end

-- Purchases waiting to be disenchanted: only the last buying session from before the record began, then every new one.
do
    local db = {prices = {}, nativeSessions = {
        {started = now - 100, purchases = {purchase(1, "Runecloth Belt", 2000, now - 90, 1), purchase(2, "Test Sword of Power", 3000, now - 80, 2)}},
        {started = now - 900, purchases = {purchase(1, "Runecloth Belt", 1000, now - 890, 3)}}}}
    local log = addon.DisenchantLog.new(db)
    local count, cost = log:waiting()
    assert(count == 2 and cost == 5000)
    now = now + 50
    table.insert(db.nativeSessions, 1, {started = now, purchases = {purchase(1, "Runecloth Belt", 2500, now, 4)}})
    assert(addon.DisenchantLog.new(db):waiting() == 3) -- a later session does not move the start
    log:record({id = 1, name = "Runecloth Belt", quality = 2, itemLevel = 53, class = 4, tier = "Armor46–50"}, {[11176] = 1}, true)
    assert(log:waiting() == 2)
    db.disenchant.never[2] = true
    assert(log:waiting() == 1)
    log:clearWaiting()
    assert(log:cleared() == 1)
    log:restoreWaiting()
    assert(log:waiting() == 1 and log:cleared() == 0)
    log:clearWaiting(); now = now + 2; log:clearWaiting() -- a second click does not lose the way back
    assert(log:cleared() == 1); now = now - 2
    log:clearWaiting()
    assert(log:waiting() == 0 and log:purchase(1, "Runecloth Belt")) -- still known when it turns up in the bags
    now = now + 5
    table.insert(db.nativeSessions[1].purchases, purchase(1, "Runecloth Belt", 2500, now, 5))
    assert(log:waiting() == 1)
    now = now + 31 * 86400
    assert(log:waiting() == 0)
end

-- Disenchantry's results are taken over once, outside sessions and totals.
do
    local tracker, db = ready()
    local sample = {count = 2, materials = {[11176] = {total = 5, hits = 2, min = 2, max = 3}}}
    local source = {disenchantSamples = {["1.60.1:1:1:2:53:4:salvager"] = sample, ["1.60.1:2:1:2:53:4:salvager"] = sample, ["1.60.1:2:3:3:60:4:normal"] = sample, broken = 1, ["1:1:1:2:53:4:normal"] = {count = "x"}},
        statistics = {characters = {x = {total = {items = {["|Hitem:1:0|h[Runecloth Belt]|h"] = 4}}}}}, blacklist = {disenchant = {["16309"] = true}}}
    assert(not tracker.log:import(nil) and tracker.log:import(source) and not tracker.log:import(source))
    local data = db.disenchant
    assert(data.imported.count == 6 and data.items["1:2:53:4:salvager"].count == 4 and data.items["1:2:53:4:salvager"].name == "Runecloth Belt")
    assert(data.tiers["Armor46–50"].salvager.materials[11176].total == 10 and data.never[16309] and #data.sessions == 0 and data.total.count == 0)
    assert(sample.materials[11176].total == 5) -- the other addon's data is not changed
end

-- The secure button and the tab.
do
    local methods = {}
    local function widget()
        return setmetatable({scripts = {}, attributes = {}, shown = true, value = ""}, {__index = function(_, name) return methods[name] or function() end end})
    end
    function methods:SetScript(name, callback) self.scripts[name] = callback end
    function methods:SetAttribute(name, value) assert(not combat); self.attributes[name] = value end
    function methods:Show() self.shown = true end
    function methods:Hide() assert(not combat); self.shown = false end
    function methods:SetShown(value) self.shown = value end
    function methods:IsVisible() return self.shown end
    function methods:SetText(value) self.value = value end
    function methods:SetFDECaption(value) self.value = value end
    for name, value in pairs({GetLeft = 10, GetBottom = 20, GetWidth = 318, GetHeight = 70, GetEffectiveScale = 1, GetFrameLevel = 3}) do methods[name] = function() return value end end
    CreateFrame = widget
    UIParent, STANDARD_TEXT_FONT, GameTooltip = widget(), "font", widget()
    GetSpellInfo, C_Spell, GetCVarBool, GetBindingText = function() return "Disenchant" end, nil, function() return true end, nil
    local bound = {}
    ClearOverrideBindings = function() assert(not combat); bound = {} end
    SetOverrideBindingClick = function(_, _, key, name) bound[key] = name end
    local widgets = {text = function(_, _, _, _, value) local label = widget(); label.value = value; return label end, panel = widget,
        button = function(_, caption, _, _, _, callback) local control = widget(); control.value = caption; control.scripts.OnClick = callback; return control end}
    local palette = {gold = {}, muted = {}, green = {}, red = {}, orange = {}, price = {}}
    local tracker, db = ready()
    db.disenchantKey = "F8"
    local asked
    StaticPopupDialogs, StaticPopup_Show = {}, function(name, count) asked = {StaticPopupDialogs[name], count} end
    local buyKey
    local view = addon.DisenchantView.new(widget(), tracker, widgets, palette, function() return buyKey end)
    view:update(); view:render()
    local secure = view.button.frame
    assert(secure.shown and secure.attributes.type == "spell" and secure.attributes.spell == "Disenchant" and secure.attributes["target-item"] == "0 1" and secure.attributes["target-slot"] == 1)
    assert(bound.F8 == "ForeverPaulraphDEDisenchantButton" and view.item.value == "Runecloth Belt" and view.rows[1].state.value:find("Ready, paid", 1, true) and not view.rows[3].shown)
    table.insert(db.nativeSessions[1].purchases, purchase(2, "Test Sword of Power", 30000, now, 23))
    db.disenchant.waitingFrom = 0
    view:render()
    assert(view.waiting.value:find("Waiting: 3  |  2 in bags, 1 in mail or bank", 1, true) and view.clear.shown)
    -- Forgetting them asks first, can be undone and does not touch sessions.
    view.clear.scripts.OnClick()
    assert(asked[2] == 3 and view.waiting.value:find("Waiting: 3", 1, true))
    asked[1].OnAccept()
    assert(view.waiting.value:find("3 no longer counted", 1, true) and view.clear.value == "Undo")
    view.clear.scripts.OnClick()
    assert(view.waiting.value:find("Waiting: 3", 1, true) and view.clear.value == "Forget")
    assert(view.sessionHeading.value == "NEW SESSION - READY" and view.profit.value:find("^Profit"))
    -- The buy key wins when it is the same key.
    buyKey = "F8"
    view:update()
    assert(not bound.F8)
    buyKey = nil
    view:update()
    -- A click casts once; a second one right after it does nothing.
    secure.scripts.PreClick()
    assert(secure.attributes.type == "spell")
    secure.scripts.PreClick()
    assert(not secure.attributes.type)
    cast(tracker, "u1")
    view:update(); view:render()
    assert(not secure.attributes.type and view.item.value == "Disenchanting...")
    finish(tracker, "u1", {11176, 5}, {20725, 1})
    clock = clock + 1
    view:update(); view:render()
    assert(secure.attributes["target-slot"] == 2 and view.profit.value:find("^Profit") and view.materials[11176].value == "5x Dream Dust" and view.more.value == "No price: 1x Item 20725")
    assert(view.sessionHeading.value:find("^CURRENT"))
    -- A new session shows zero at once and keeps the old one.
    view.finish.scripts.OnClick()
    assert(view.sessionHeading.value == "NEW SESSION - READY" and view.profit.value == "Profit " .. addon.model.money(0) and view.summary.value:find("Your last one", 1, true))
    assert(#db.disenchant.sessions == 1 and tracker.log:waiting() == 2)
    view.older.scripts.OnClick()
    assert(view.sessionHeading.value:find("^OLDER 1/1") and view.materials[11176].value == "5x Dream Dust")
    view.newer.scripts.OnClick()
    assert(view.sessionHeading.value == "NEW SESSION - READY")
    view.total.scripts.OnClick()
    assert(view.sessionHeading.value:find("^ALL SINCE"))
    view.total.scripts.OnClick()
    -- Skipping, then the total over all sessions.
    view.skip.scripts.OnClick()
    assert(not secure.attributes.type and view.rows[1].state.value:find("Left out", 1, true))
    view.rows[1].scripts.OnClick(view.rows[1], "LeftButton")
    assert(secure.attributes.type == "spell")
    view.index = 0
    view:render()
    assert(view.sessionHeading.value:find("^ALL SINCE") and view.summary.value:find("Disenchanted: 1", 1, true))
    -- Put away before combat locks it and when the window closes, never touched during combat.
    tracker:onEvent("PLAYER_REGEN_DISABLED")
    view:update()
    assert(not secure.shown and not secure.attributes.type and not bound.F8)
    combat = true
    view:update(); view:render()
    combat = false
    tracker:onEvent("PLAYER_REGEN_ENABLED")
    view:update()
    assert(secure.shown)
    view.frame.shown = false
    view.frame.scripts.OnHide()
    assert(not secure.shown and not bound.F8 and view.index == nil)
end
print("PASS: disenchant queue, safety, casts to loot, real cost, sessions, import from Disenchantry, secure button and tab")
