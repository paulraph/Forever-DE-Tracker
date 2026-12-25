local _, addon = ...
local View = {}
View.__index = View
addon.SellView = View
local config, model = addon.config, addon.model

local labels = {
    missing = {"Scan prices", "muted"},
    stale = {"Scan prices", "muted"},
    learning = {"Learning", "muted"},
    high = {"SELL - high", "green"},
    usual = {"SELL - usual price", "green"},
    falling = {"SELL - falling", "red"},
    low = {"HOLD - low", "orange"},
}

function View.new(parent, sniper, session, widgets, palette)
    local self = setmetatable({frame = parent, sniper = sniper, session = session, palette = palette, rows = {}}, View)
    local text = widgets.text
    text(parent, 14, -9, 380, "SELL OR HOLD", 10, palette.gold)
    local help = text(parent, 14, -26, 380, string.format("Compares the last scanned price with the average of up to %d days. Past prices are a guide, not a guarantee.", config.priceDaysUsed), 10, palette.muted)
    help:SetHeight(28)
    help:SetWordWrap(true)
    for index, reagent in ipairs(config.reagents) do
        local y = -62 - (index - 1) * 42
        local shade = (index % 2) * 0.025
        widgets.panel(parent, 12, y, 386, 40, {0.12 + shade, 0.135 + shade, 0.16 + shade})
        text(parent, 20, y - 6, 190, reagent.name, 12, palette.price)
        local row = {
            advice = text(parent, 214, y - 6, 176, "", 12, palette.muted, "RIGHT"),
            details = text(parent, 20, y - 24, 370, "", 10, palette.muted),
        }
        row.advice:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
        self.rows[reagent.id] = row
    end
    self.total = text(parent, 14, -322, 380, "", 12, palette.price)
    self.recent = text(parent, 14, -344, 380, "", 11, palette.muted)
    self.recent:SetHeight(44)
    self.recent:SetWordWrap(true)
    return self
end

function View:render()
    local materials, money, palette = self.sniper.materials, model.money, self.palette
    local total = 0
    for _, reagent in ipairs(config.reagents) do
        local row, advice, owned = self.rows[reagent.id], materials:advice(reagent.id), materials:owned(reagent.id)
        local label = labels[advice.state]
        row.advice:SetText(advice.state == "learning" and string.format("Learning (%d/%d days)", advice.days, config.adviceMinDays) or label[1])
        row.advice:SetTextColor(unpack(palette[label[2]]))
        local details = "Have " .. owned
        if advice.price then details = details .. "  |  Now " .. money(advice.price) end
        if advice.change then details = details .. string.format("  |  Usual %s (%+.0f%%, %d days)", money(advice.usual), advice.change * 100, advice.days) end
        row.details:SetText(details)
        total = total + owned * (advice.price or 0) * (1 - config.auctionFee)
    end
    self.total:SetText("Bags and bank: " .. money(total) .. " after the AH cut")
    local count, cost, expected, now = materials:recent(self.session.db.nativeSessions, config.recentDays)
    self.recent:SetText(count == 0 and string.format("No confirmed purchases in the last %d days.", config.recentDays)
        or string.format("%d items bought in the last %d days for %s\nExpected return when bought: %s\nAt last scanned prices: %s", count, config.recentDays, money(cost), money(expected), now and money(now) or "scan all prices first"))
end
