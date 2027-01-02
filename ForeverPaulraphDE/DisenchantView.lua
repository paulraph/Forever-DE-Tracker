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
    local self = setmetatable({frame = parent, disenchanter = disenchanter, palette = palette, page = 1, height = 567, rows = {}, materials = {}}, View)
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
    -- Only resets the counter, and asks first: it is easily mistaken for starting a new session.
    StaticPopupDialogs["FOREVERPAULRAPHDE_FORGET_WAITING"] = {
        text = "Stop counting %s purchases as waiting?\n\nOnly for items you sold or kept. Nothing is deleted, and Undo brings the count back.\nThis does not start a new disenchant session.",
        button1 = "Stop counting", button2 = "Cancel", timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = act(function() log:clearWaiting() end),
    }
    self.clear = button(parent, "Forget", 349, -124, 49, act(function()
        local waiting = log:waiting()
        if waiting > 0 then StaticPopup_Show("FOREVERPAULRAPHDE_FORGET_WAITING", waiting) else log:restoreWaiting() end
    end), nil, nil, 18)
    self.clear:SetScript("OnEnter", function()
        GameTooltip:SetOwner(self.clear, "ANCHOR_RIGHT")
        GameTooltip:SetText(log:waiting() > 0 and "Stop counting these purchases" or "Count them again")
        GameTooltip:AddLine("For purchases you sold or kept. Asks first. Your purchases, profit and sessions stay as they are.", 1, 1, 1, true)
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
    self.sessionHeading = text(parent, 14, -300, 280, "", 11, palette.gold)
    self.finish = button(parent, "New session", 300, -294, 98, act(function() log:close(); self.index = nil end), nil, nil, 20)
    self.finish:SetScript("OnEnter", function()
        GameTooltip:SetOwner(self.finish, "ANCHOR_RIGHT")
        GameTooltip:SetText("Start a new disenchant session")
        GameTooltip:AddLine("The profit starts at zero again with your next disenchant. The session so far is kept under Older. Waiting purchases and what you paid are not touched.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    self.finish:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.profit = text(parent, 14, -322, 246, "", 13, palette.green)
    self.older = button(parent, "Older", 262, -319, 46, act(function()
        self.index = math.min(#data.sessions, self.index == 0 and 1 or self.index and self.index + 1 or log:current() and 2 or 1)
        self:settle()
    end), nil, nil, 18)
    self.newer = button(parent, "Newer", 311, -319, 46, act(function()
        self.index = self.index and self.index > 1 and self.index - 1 or nil
        self:settle()
    end), nil, nil, 18)
    self.total = button(parent, "Total", 360, -319, 38, act(function() self.index = self.index ~= 0 and 0 or nil end), nil, nil, 18)
    self.summary = text(parent, 14, -344, 380, "", 11, palette.price)
    self.summary:SetHeight(58)
    self.summary:SetWordWrap(true)
    for index, reagent in ipairs(config.reagents) do
        local column, line = (index - 1) % 2, math.floor((index - 1) / 2)
        self.materials[reagent.id] = text(parent, 14 + column * 194, -408 - line * 16, 190, "", 10, palette.muted)
    end
    self.more = text(parent, 14, -456, 380, "", 10, palette.muted)
    -- Leaving the tab or closing the window must also put the secure button away.
    parent:SetScript("OnHide", function()
        self.index = nil -- opens on the session that the next disenchant belongs to
        self:update()
    end)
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

-- index is nil for the session the next disenchant belongs to, 0 for the total, else a place in data.sessions.
function View:settle()
    if self.index and self.index >= 1 and (not self.disenchanter.data.sessions[self.index] or self.index == 1 and self.disenchanter.log:current()) then self.index = nil end
end

local function result(summary)
    return summary.bought > 0 and string.format("%s %s on %d bought", summary.profit < 0 and "Loss" or "Profit", model.money(math.abs(summary.profit)), summary.bought) or "No bought items"
end

function View:renderSession()
    local data, log, palette, money = self.disenchanter.data, self.disenchanter.log, self.palette, model.money
    if self.latest ~= data.sessions[1] then
        self.latest, self.index = data.sessions[1], nil
    end
    local current = log:current()
    local session = self.index ~= 0 and (self.index and data.sessions[self.index] or not self.index and current) or nil
    self.finish:SetEnabled(current ~= nil)
    self.finish:SetAlpha(current and 1 or 0.45)
    self.total:SetFDEStyle(self.index == 0 and "selected" or "normal")
    if self.index ~= 0 and not session then
        local last = data.sessions[1]
        self.sessionHeading:SetText("NEW SESSION - READY")
        self.sessionHeading:SetTextColor(unpack(palette.green))
        self.profit:SetText("Profit " .. money(0))
        self.profit:SetTextColor(unpack(palette.muted))
        self.summary:SetText("Starts by itself with your next disenchant." .. (last and string.format("\nYour last one, %s: %s.", date("%d %b %H:%M", last.started), result(log:summary(last))) or ""))
        for _, label in pairs(self.materials) do label:SetText("") end
        self.more:SetText("")
        return
    end
    local caption = result
    local result = log:summary(session)
    self.sessionHeading:SetText(not session and "ALL SINCE " .. date("%d %b", data.since)
        or session == current and string.format("CURRENT, since %s  |  ends after %d min idle", date("%H:%M", session.started), config.disenchant.idle / 60)
        or string.format("OLDER %d/%d  |  %s, ended", self.index, #data.sessions, date("%d %b %H:%M", session.started)))
    self.sessionHeading:SetTextColor(unpack(session and session == current and palette.green or palette.gold))
    self.profit:SetText(caption(result))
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
    local cleared = waiting == 0 and disenchanter.log:cleared() or 0
    if cleared > 0 then self.waiting:SetText(string.format("No purchases waiting  |  %d no longer counted", cleared)) end
    self.clear:SetShown(waiting > 0 or cleared > 0)
    self.clear:SetFDECaption(cleared > 0 and "Undo" or "Forget")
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
