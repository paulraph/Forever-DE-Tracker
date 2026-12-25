local _, addon = ...
local View = {}
View.__index = View
addon.WatchView = View
local pageSize = 14

function View.new(parent, sniper, widgets, palette)
    local self = setmetatable({frame = parent, sniper = sniper, palette = palette, page = 1, rows = {}}, View)
    local text, button = widgets.text, widgets.button
    text(parent, 14, -9, 380, "HIGH PRIORITY ITEMS", 10, palette.gold)
    self.help = text(parent, 14, -26, 380, string.format("Checked about every %ds while sniping: items bought %d+ times (saved), and items seen this session up to %d%% over their maximum buyout.", addon.config.watchInterval, addon.config.watchMinBought, addon.config.watchMargin * 100), 10, palette.muted)
    self.help:SetHeight(28)
    self.help:SetWordWrap(true)
    text(parent, 14, -64, 180, "ITEM", 10, palette.muted)
    text(parent, 196, -64, 46, "BOUGHT", 10, palette.muted, "RIGHT")
    text(parent, 246, -64, 88, "LAST PRICE", 10, palette.muted, "RIGHT")
    text(parent, 338, -64, 56, "VS MAX", 10, palette.muted, "RIGHT")
    for i = 1, pageSize do
        local y = -80 - (i - 1) * 22
        local shade = (i % 2) * 0.025
        widgets.panel(parent, 12, y, 386, 21, {0.12 + shade, 0.135 + shade, 0.16 + shade})
        local row = {
            name = text(parent, 18, y - 5, 178, "", 10, palette.muted),
            bought = text(parent, 196, y - 5, 46, "", 10, palette.muted, "RIGHT"),
            price = text(parent, 246, y - 5, 88, "", 10, palette.price, "RIGHT"),
            over = text(parent, 338, y - 5, 56, "", 10, palette.muted, "RIGHT"),
        }
        row.name:SetWordWrap(false)
        self.rows[i] = row
    end
    self.pageLabel = text(parent, 14, -400, 240, "", 10, palette.muted)
    self.previous = button(parent, "<", 263, -394, 62, function() self.page = math.max(1, self.page - 1); self:render() end)
    self.next = button(parent, ">", 331, -394, 62, function() self.page = self.page + 1; self:render() end)
    return self
end

function View:render()
    local items = self.sniper.watch:list()
    local pages = math.max(1, math.ceil(#items / pageSize))
    self.page = math.min(self.page, pages)
    self.pageLabel:SetText(#items == 0 and "Nothing yet. The Sniper fills this list as it scans." or string.format("%d items  |  %d / %d pages", #items, self.page, pages))
    self.previous:SetEnabled(self.page > 1)
    self.next:SetEnabled(self.page < pages)
    local palette = self.palette
    for i, row in ipairs(self.rows) do
        local item = items[(self.page - 1) * pageSize + i]
        row.name:SetText(item and item.name or "")
        row.name:SetTextColor(unpack(item and item.frequent and palette.gold or palette.muted))
        row.bought:SetText(item and item.bought > 0 and item.bought .. "x" or "")
        row.price:SetText(item and (item.price and addon.model.money(item.price) or item.seen and "Not listed" or "Not seen yet") or "")
        row.price:SetTextColor(unpack(item and item.price and palette.price or palette.muted))
        local over = item and item.over
        row.over:SetText(over and string.format("%+.0f%%", over * 100) or "")
        row.over:SetTextColor(unpack(over and over <= 0 and palette.green or palette.orange))
    end
end
