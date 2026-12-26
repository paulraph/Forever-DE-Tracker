local _, addon = ...
local View = {}
View.__index = View
addon.DisenchantView = View
local config, model = addon.config, addon.model
local pageSize = 6

local reasons = {
    combat = {"In combat", "Continues after the fight."},
    unknown = {"Disenchant not learned", "This character cannot disenchant."},
    casting = {"Disenchanting...", ""},
    salvager = {"No Arcane Salvager nearby", "Stand near one for more materials, or switch off Only at Salvager."},
    empty = {"Nothing to disenchant", "Take your purchases from the mail, or click an item below to add it."},
}
local states = {
    other = {"Not bought - click to add", "muted"},
    skipped = {"Left out - click to add", "muted"},
    bound = {"Soulbound - click to add", "orange"},
    quality = {"Rare or epic - click to add", "orange"},
    never = {"Never", "red"},
}

function View.new(parent, disenchanter, widgets, palette, otherKey)
    local self = setmetatable({frame = parent, disenchanter = disenchanter, palette = palette, page = 1, index = 1, height = 545, rows = {}, materials = {}}, View)
    local text, button, data = widgets.text, widgets.button, disenchanter.data
    local bags, log = disenchanter.bags, disenchanter.log
    local function act(callback)
        return function(...)
            callback(...)
            self:update()
            self:render()
        end
    end
    -- What the secure button above it does. This one is only drawn.
    local tile = button(parent, "", 14, 0, 318, function() end, nil, "normal", 70)
    self.tile = tile
    self.item = text(tile, 12, -9, 294, "", 15, palette.gold)
    self.item:SetWordWrap(false)
    self.details = text(tile, 12, -30, 294, "", 11, palette.price)
    self.details:SetHeight(28)
    self.details:SetWordWrap(true)
    self.hint = text(tile, 12, -54, 294, "", 9, palette.muted)
    self.skip = button(parent, "Skip", 338, 0, 60, act(function()
        local item = bags:next()
        if item then bags:toggle(item) end
    end), nil, nil, 70)
    self.button = addon.DisenchantButton.new(tile, disenchanter)
    self.key = addon.KeyBinding.new({db = disenchanter.db, setting = "disenchantKey", label = "Disenchant key", target = self.button.frame, name = self.button.name,
        -- The buy key wins when both are the same.
        wanted = function() return self.button.shown and disenchanter.db.disenchantKey ~= otherKey() end})
    self.key:attach(button(parent, "", 14, -75, 318, function() end, nil, nil, 22), button(parent, "", 338, -75, 60, function() end, nil, nil, 22))
    self.salvager = button(parent, "", 14, -100, 190, act(function() data.needSalvager = not data.needSalvager end), nil, nil, 20)
    self.others = button(parent, "", 208, -100, 190, act(function() bags:setOthers(not data.others) end), nil, nil, 20)
    self.waiting = text(parent, 14, -128, 326, "", 11, palette.price)
    self.clear = button(parent, "Clear", 349, -124, 49, act(function() log:clearWaiting() end), nil, nil, 18)
    self.clear:SetScript("OnEnter", function()
        GameTooltip:SetOwner(self.clear, "ANCHOR_RIGHT")
        GameTooltip:SetText("Start counting again")
        GameTooltip:AddLine("For purchases you sold or kept. Items in your bags can still be disenchanted.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    self.clear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.heading = text(parent, 14, -149, 250, "", 10, palette.gold)
    self.previous = button(parent, "<", 338, -145, 28, act(function() self.page = math.max(1, self.page - 1) end), nil, nil, 18)
    self.next = button(parent, ">", 370, -145, 28, act(function() self.page = self.page + 1 end), nil, nil, 18)
    for i = 1, pageSize do
        local y = -166 - (i - 1) * 20
        local row
        row = button(parent, "", 12, y, 386, act(function(_, pressed)
            if not row.item then return end
            if pressed == "RightButton" then bags:toggleNever(row.item) else bags:toggle(row.item) end
        end), nil, nil, 19)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnEnter", function()
            if not row.item then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetBagItem(row.item.bag, row.item.slot)
            GameTooltip:AddLine("Click to add or leave out. Right-click: never disenchant this item.", 0.57, 0.60, 0.64, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.name = text(row, 6, -5, 212, "", 10, palette.price)
        row.name:SetWordWrap(false)
        row.state = text(row, 220, -5, 160, "", 10, palette.muted, "RIGHT")
        self.rows[i] = row
    end
    self.sessionHeading = text(parent, 14, -298, 190, "", 10, palette.gold)
    button(parent, "Older", 208, -294, 46, act(function() self.index = math.min(math.max(1, #data.sessions), self.index + 1) end), nil, nil, 18)
    button(parent, "Newer", 257, -294, 46, act(function() self.index = math.max(1, self.index - 1) end), nil, nil, 18)
    button(parent, "Total", 306, -294, 40, act(function() self.index = self.index == 0 and 1 or 0 end), nil, nil, 18)
    self.finish = button(parent, "End", 349, -294, 49, act(function() log:close() end), nil, nil, 18)
    self.profit = text(parent, 14, -318, 380, "", 14, palette.green)
    self.summary = text(parent, 14, -338, 380, "", 11, palette.price)
    self.summary:SetHeight(58)
    self.summary:SetWordWrap(true)
    for index, reagent in ipairs(config.reagents) do
        local column, line = (index - 1) % 2, math.floor((index - 1) / 2)
        self.materials[reagent.id] = text(parent, 14 + column * 194, -400 - line * 16, 190, "", 10, palette.muted)
    end
    self.more = text(parent, 14, -448, 380, "", 10, palette.muted)
    -- Leaving the tab or closing the window must also put the secure button away.
    parent:SetScript("OnHide", function() self:update() end)
    return self
end

-- Runs on every render, also while the tab or window is hidden, so the button and its key are always given back.
function View:update()
    local visible = self.frame:IsVisible() and not self.disenchanter.combat
    if visible then
        self.disenchanter.bags:update()
        self.target, self.why = self.disenchanter:target()
    end
    self.button:update(visible and self.target or nil, visible)
    self.key:update()
end

local function name(id)
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    return get(id) or "Item " .. id
end

function View:renderSession()
    local data, log, palette, money = self.disenchanter.data, self.disenchanter.log, self.palette, model.money
    if self.latest ~= data.sessions[1] then
        self.latest, self.index = data.sessions[1], 1
    end
    local session = data.sessions[self.index]
    self.finish:SetEnabled(log:current() ~= nil)
    self.finish:SetAlpha(log:current() and 1 or 0.45)
    if self.index ~= 0 and not session then
        self.sessionHeading:SetText("NO SESSION YET")
        self.profit:SetText("")
        self.summary:SetText("Starts with your first disenchant and ends after " .. config.disenchant.idle / 60 .. " minutes without one. Disenchants cast elsewhere count too.")
        for _, label in pairs(self.materials) do label:SetText("") end
        self.more:SetText("")
        return
    end
    local result = log:summary(session)
    self.sessionHeading:SetText(session and string.format("%d/%d  %s%s", self.index, #data.sessions, date("%d %b %H:%M", session.started), session == log:current() and "  ACTIVE" or "")
        or "ALL SINCE " .. date("%d %b", data.since))
    self.profit:SetText(result.bought > 0 and string.format("%s %s on %d bought", result.profit < 0 and "Loss" or "Profit", money(math.abs(result.profit)), result.bought) or "No bought items")
    self.profit:SetTextColor(unpack(result.bought == 0 and palette.muted or result.profit < 0 and palette.red or palette.green))
    local lines = {string.format("Disenchanted: %d%s", result.count, result.minutes and result.minutes >= 1 and string.format(" in %d min", result.minutes) or ""),
        string.format("Materials: %s%s  |  Cost: %s", money(result.worth), result.complete and "" or "+", money(result.cost))}
    if result.average > 0 then lines[#lines + 1] = string.format("Luck: %.0f%% of the average return", 100 * result.got / result.average) end
    local notes = {}
    if (result.withoutSalvager or 0) > 0 then notes[#notes + 1] = result.withoutSalvager .. " without Salvager" end
    if result.unread > 0 then notes[#notes + 1] = result.unread .. " with unknown results" end
    if #notes > 0 then lines[#lines + 1] = table.concat(notes, ", ") end
    self.summary:SetText(table.concat(lines, "\n"))
    for _, reagent in ipairs(config.reagents) do
        local count = result.materials[reagent.id] or 0
        self.materials[reagent.id]:SetText(count .. "x " .. reagent.name)
        self.materials[reagent.id]:SetTextColor(unpack(count > 0 and palette.price or palette.muted))
    end
    local more = {}
    for id, count in pairs(result.materials) do
        if not self.materials[id] then more[#more + 1] = count .. "x " .. name(id) end
    end
    table.sort(more)
    self.more:SetText(#more > 0 and "No price: " .. table.concat(more, ", ") or "At the last scanned prices, after the AH cut.")
end

function View:render()
    local disenchanter, palette, money = self.disenchanter, self.palette, model.money
    local bags, data, target = disenchanter.bags, disenchanter.data, self.target
    local reason = reasons[self.why or "empty"]
    local waiting, cost, entries = disenchanter.log:waiting()
    local away = waiting
    for _, item in ipairs(bags.items) do if item.purchase and entries[item.purchase] then away = away - 1 end end
    self.waiting:SetText(waiting == 0 and "No purchases waiting" or string.format("Waiting: %d  |  %d in bags, %d in mail or bank  |  %s", waiting, waiting - away, away, money(cost)))
    self.clear:SetShown(waiting > 0)
    self.tile:SetFDEStyle(target and "start" or (self.why == "salvager" or self.why == "combat") and "paused" or "normal")
    self.item:SetText(target and target.name or reason[1])
    self.item:SetTextColor(unpack(target and palette.gold or palette.muted))
    if target then
        local average = target.tier and disenchanter.log:average(target.tier)
        self.details:SetText(string.format("%s%s%s", target.tier and target.tier:gsub("(%a)(%d)", "%1 %2") or "Item level " .. target.itemLevel, target.purchase and "  |  Paid " .. money(target.purchase.cost) or "",
            average and "  |  Average " .. money(average) or ""))
        self.hint:SetText(string.format("%s to disenchant  |  Salvager %s", addon.KeyBinding.active(disenchanter.db, "disenchantKey") and "Click or press the key" or "Click",
            disenchanter.salvager() and "active" or "NOT active"))
    else
        self.details:SetText(disenchanter.notice or self.why == "empty" and away > 0 and string.format("%d of your purchases are not in your bags yet. Check the mail.", away) or reason[2])
        self.hint:SetText("")
    end
    self.skip:SetEnabled(target ~= nil)
    self.skip:SetAlpha(target and 1 or 0.45)
    self.salvager:SetFDECaption("Only at Salvager: " .. (data.needSalvager and "On" or "Off"))
    self.salvager:SetFDEStyle(data.needSalvager and "start" or "normal")
    self.others:SetFDECaption("Other green items: " .. (data.others and "On" or "Off"))
    self.others:SetFDEStyle(data.others and "start" or "normal")
    self.key:render()
    local pages = math.max(1, math.ceil(#bags.items / pageSize))
    self.page = math.min(self.page, pages)
    self.heading:SetText(string.format("IN YOUR BAGS  |  %d ready of %d  |  %d/%d", bags.ready or 0, #bags.items, self.page, pages))
    self.previous:SetEnabled(self.page > 1)
    self.next:SetEnabled(self.page < pages)
    for i, row in ipairs(self.rows) do
        local item = bags.items[(self.page - 1) * pageSize + i]
        row.item = item
        row:SetShown(item ~= nil)
        if item then
            local state = states[item.reason]
            row.name:SetText(item.name)
            row.name:SetTextColor(unpack(item.reason and palette.muted or palette.price))
            row.state:SetText(state and state[1] or item.purchase and "Ready, paid " .. money(item.purchase.cost) or "Ready")
            row.state:SetTextColor(unpack(palette[state and state[2] or "green"]))
        end
    end
    self:renderSession()
end
