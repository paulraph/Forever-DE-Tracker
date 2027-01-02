local _, addon = ...
local View = {}
View.__index = View
addon.LimitsView = View
local config, model = addon.config, addon.model
local pageSize = 7

-- Explains every maximum buyout that the player's own results lower: what it was, what it is, and the calculation.
function View.new(parent, db, widgets, palette)
    local self = setmetatable({frame = parent, db = db, palette = palette, page = 1, tiers = {}, items = {}, height = 560}, View)
    local text, button = widgets.text, widgets.button
    local function row(y, height)
        local made = button(parent, "", 12, y, 386, function() end, nil, nil, height)
        made:SetScript("OnEnter", function()
            if not made.lines then return end
            GameTooltip:SetOwner(made, "ANCHOR_RIGHT")
            GameTooltip:SetText(made.title)
            for _, line in ipairs(made.lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        made:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return made
    end
    text(parent, 14, 0, 380, "TIERS", 10, palette.gold)
    text(parent, 172, 0, 90, "WITHOUT", 10, palette.muted, "RIGHT")
    text(parent, 290, 0, 100, "YOUR MAXIMUM", 10, palette.muted, "RIGHT")
    for index in ipairs(config.formulas) do
        local made = row(-15 - (index - 1) * 32, 31)
        made.name = text(made, 6, -4, 150, "", 11, palette.price)
        made.before = text(made, 160, -4, 90, "", 11, palette.muted, "RIGHT")
        made.after = text(made, 278, -4, 100, "", 11, palette.green, "RIGHT")
        made.reason = text(made, 6, -18, 372, "", 10, palette.muted)
        self.tiers[index] = made
    end
    self.itemsLabel = text(parent, 14, -215, 250, "", 10, palette.gold)
    self.previous = button(parent, "<", 338, -211, 28, function() self.page = math.max(1, self.page - 1); self:render() end, nil, nil, 18)
    self.next = button(parent, ">", 370, -211, 28, function() self.page = self.page + 1; self:render() end, nil, nil, 18)
    for index = 1, pageSize do
        local made = row(-232 - (index - 1) * 32, 31)
        made.name = text(made, 6, -4, 190, "", 11, palette.price)
        made.name:SetWordWrap(false)
        made.before = text(made, 196, -4, 84, "", 11, palette.muted, "RIGHT")
        made.after = text(made, 284, -4, 94, "", 11, palette.orange, "RIGHT")
        made.reason = text(made, 6, -18, 372, "", 10, palette.muted)
        self.items[index] = made
    end
    self.note = text(parent, 14, -460, 380, "", 10, palette.muted)
    self.note:SetHeight(28)
    self.note:SetWordWrap(true)
    return self
end

local function signed(value)
    return value < 1 and "No profit" or model.money(value)
end

function View:renderTier(row, tier)
    local palette, money, formula = self.palette, model.money, tier.formula
    row.name:SetText(formula.group .. " " .. formula.level)
    row.title = formula.group .. " " .. formula.level
    row.before:SetText(tier.lowered and signed(tier.before) or "")
    row.after:SetText(tier.after and signed(tier.after) or "-")
    row.after:SetTextColor(unpack(tier.lowered and palette.orange or palette.green))
    if not tier.usual then
        row.reason:SetText("Scan all prices first")
        row.lines = nil
        return
    end
    local lines = {string.format("Usual yields: %s after the AH cut", money(tier.usual))}
    if tier.own then
        lines[2] = string.format("Your %d disenchants: %s on average", tier.count, money(tier.own))
        row.reason:SetText(tier.lowered and string.format("Your %d returned %s each, %.0f%% under usual", tier.count, money(tier.own), (1 - tier.own / tier.usual) * 100)
            or string.format("Your %d returned %s each: no change", tier.count, money(tier.own)))
    else
        lines[2] = string.format("Your own average counts from %d disenchants; you have %d.", config.recordTier, tier.count)
        row.reason:SetText(string.format("Usual yields (%d of %d own disenchants)", tier.count, config.recordTier))
    end
    lines[3] = string.format("Lower of the two: %s", money(tier.net))
    lines[4] = string.format("- minimum profit: %s", money(model.minimum(formula, self.db, tier.net)))
    lines[5] = "= maximum buyout: " .. signed(tier.after)
    row.lines = lines
end

function View:renderItem(row, item)
    if not item then
        row:Hide()
        row.lines = nil
        row.name:SetText("")
        return
    end
    local money = model.money
    row:Show()
    local name = item.name or "Item " .. item.id
    row.title = name
    row.name:SetText(name)
    row.before:SetText(money(item.before))
    row.after:SetText(item.after <= 1 and "Not bought" or money(item.after))
    row.reason:SetText(string.format("%d returned %s each, tier %s: counts %.0f%%", item.count, money(item.own), money(item.usual), item.share * 100))
    local profit = math.max(config.recordProfit, model.minimum(item.tier, self.db, item.own))
    row.lines = {
        string.format("Tier: %s %s, %s after the AH cut", item.tier.group, item.tier.level, money(item.usual)),
        string.format("Your %d of this item: %s on average", item.count, money(item.own)),
        string.format("- minimum profit: %s (at least %s for an adjusted item)", money(profit), money(config.recordProfit)),
        "= its own maximum: " .. (item.full <= 1 and "too low to buy" or money(item.full)),
        string.format("%d of %d disenchants: %.0f%% of the way from %s to there", math.min(item.count, config.recordFull), config.recordFull, item.share * 100, money(item.before)),
        "= maximum buyout: " .. (item.after <= 1 and "too low to buy" or money(item.after)),
    }
end

function View:render()
    local db = self.db
    local tiers, items = model.adjustments(db)
    for index, row in ipairs(self.tiers) do self:renderTier(row, tiers[index]) end
    local pages = math.max(1, math.ceil(#items / pageSize))
    self.page = math.min(self.page, pages)
    self.itemsLabel:SetText(#items == 0 and "ITEMS WITH A LOWER MAXIMUM: None" or string.format("ITEMS WITH A LOWER MAXIMUM: %d  (%d/%d)", #items, self.page, pages))
    self.previous:SetEnabled(self.page > 1)
    self.next:SetEnabled(self.page < pages)
    for index, row in ipairs(self.items) do self:renderItem(row, items[(self.page - 1) * pageSize + index]) end
    self.note:SetText(string.format("An item is lowered from %d disenchants, a little at first and fully at %d. Nothing raises a maximum. Lesser Eternal Essence counts as %s.",
        config.recordItem, config.recordFull, db.combineEssence and "a third of a Greater" or "its own price"))
end
