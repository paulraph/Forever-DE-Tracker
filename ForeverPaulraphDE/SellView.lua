local _, addon = ...
local View = {}
View.__index = View
addon.SellView = View
local config, model = addon.config, addon.model
local settings = config.sell
local buttonName = "ForeverPaulraphDESellButton"

local states = {
    empty = {"None in your bags", "muted"},
    unknown = {"Checking...", "muted"},
    price = {"Price looks wrong", "red"},
    skipped = {"Skipped - click to pick", "muted"},
    combine = {"Combine into Greater", "orange"},
    hold = {"HOLD - low price", "orange"},
    waiting = {"Lowest - waiting", "green"},
    first = {"First in line", "green"},
    alone = {"Yours is the lowest", "green"},
}
local positions = {
    none = {"Ready - none listed", "price"},
    undercut = {"Ready - undercut", "orange"},
    covered = {"Ready - others in front", "orange"},
    first = {"Ready", "price"},
    alone = {"Ready", "price"},
}

function View.new(parent, seller, session, widgets, palette)
    local self = setmetatable({frame = parent, seller = seller, session = session, palette = palette, rows = {}, height = 606}, View)
    local text, button, data = widgets.text, widgets.button, seller.data
    local function act(callback)
        return function(...)
            callback(...)
            self:render()
        end
    end
    local function tooltip(control, title, help)
        control:SetScript("OnEnter", function()
            GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
            GameTooltip:SetText(title)
            GameTooltip:AddLine(help, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        control:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    -- Only what is on screen can be posted.
    self.post = act(function() if self.target or seller.confirming then seller:post(self.target) end end)
    local tile = button(parent, "", 14, 0, 318, self.post, nil, "normal", 70)
    self.tile = tile
    self.title = text(tile, 12, -9, 294, "", 15, palette.gold)
    self.details = text(tile, 12, -31, 294, "", 11, palette.price)
    self.hint = text(tile, 12, -51, 294, "", 10, palette.muted)
    self.skip = button(parent, "Skip", 338, 0, 60, act(function() seller:skip() end), nil, nil, 70)
    local target = CreateFrame("Button", buttonName, UIParent)
    target:RegisterForClicks("AnyDown")
    target:SetScript("OnClick", self.post)
    self.key = addon.KeyBinding.new({db = seller.db, setting = "sellKey", label = "Sell key", target = target, name = buttonName,
        wanted = function() return seller:active() end})
    self.key:attach(button(parent, "", 14, -75, 318, function() end, nil, nil, 22), button(parent, "", 338, -75, 60, function() end, nil, nil, 22))
    self.undercut = button(parent, "", 14, -101, 150, act(function() data.undercut = not data.undercut end), nil, nil, 20)
    tooltip(self.undercut, "Price of a new stack", "Same as lowest: the newest listing at a price sells first, so this is enough to be in front. 1c under lowest: goes under others once to take the lead. When they match you, new stacks stay at that price and are in front again. It only goes lower when somebody asks less than you. Your own stacks at the lowest price are never undercut.")
    self.low = button(parent, "", 168, -101, 140, act(function() data.low = not data.low end), nil, nil, 20)
    tooltip(self.low, "Low prices", string.format("Hold: leaves out reagents more than %.0f%% below their usual price. You can still pick one in the list.", config.adviceLow * 100))
    self.hours = button(parent, "", 312, -101, 86, act(function() data.hours = data.hours % #settings.hours + 1 end), nil, nil, 20)
    tooltip(self.hours, "How long a stack is listed", "Shorter costs a lower posting fee. The fee comes back when the stack sells, and is lost when it expires or is cancelled.")
    text(parent, 14, -130, 230, "Wait before posting on top of mine", 11, palette.price)
    self.less = button(parent, "-", 240, -125, 22, act(function() seller:setCoverWait(data.coverWait - settings.coverStep) end), nil, nil, 20)
    self.wait = text(parent, 264, -130, 108, "", 11, palette.price, "CENTER")
    self.more = button(parent, "+", 374, -125, 22, act(function() seller:setCoverWait(data.coverWait + settings.coverStep) end), nil, nil, 20)
    for _, control in ipairs({self.less, self.more}) do
        tooltip(control, "When others post at your price", "The newest listing sells first, so they are now in front of you. Another stack is then offered to put you back at the top of the queue. If nobody posted after you, you are still first and are not asked to post again until your stack sells. This sets how long to wait after your last post, while nobody asks less. No wait: at once.")
    end
    self.cancel = button(parent, "", 14, -149, 384, act(function() if self.listing then seller:cancel(self.listing) end end), nil, nil, 20)
    tooltip(self.cancel, "Cancel an undercut listing", string.format("For listings more than %.0f%% above the lowest price. The items come back by mail and the posting fee is lost.", settings.cancelOver * 100))
    self.status = text(parent, 14, -175, 290, "", 10, palette.muted)
    text(parent, 306, -175, 90, "STACK SIZE", 9, palette.muted, "RIGHT")
    for index, reagent in ipairs(config.reagents) do
        local id, y = reagent.id, -190 - (index - 1) * 42
        local row = button(parent, "", 12, y, 304, act(function() seller:choose(id) end), nil, nil, 40)
        row.name = text(row, 8, -6, 150, reagent.name, 12, palette.price)
        row.state = text(row, 140, -7, 156, "", 10, palette.muted, "RIGHT")
        row.details = text(row, 8, -24, 290, "", 10, palette.muted)
        button(parent, "-", 320, y - 9, 22, act(function() seller:setBatch(id, data.batch[id] - 1) end), nil, nil, 22)
        row.batch = text(parent, 343, y - 14, 30, "", 12, palette.price, "CENTER")
        button(parent, "+", 374, y - 9, 22, act(function() seller:setBatch(id, data.batch[id] + 1) end), nil, nil, 22)
        tooltip(row, reagent.name, "Click to sell this one next, whatever the advice. Click again to undo.")
        self.rows[id] = row
    end
    self.total = text(parent, 14, -448, 380, "", 12, palette.price)
    self.recent = text(parent, 14, -468, 380, "", 11, palette.muted)
    self.recent:SetHeight(44)
    self.recent:SetWordWrap(true)
    seller.visible = function() return parent:IsVisible() and true or false end
    return self
end

-- Runs on every render, also while the tab is hidden, so the key is always given back.
function View:update()
    self.key:update()
end

function View:renderTile(blocked)
    local seller, palette, money = self.seller, self.palette, model.money
    local target = not blocked and seller:target() or nil
    self.target = not seller.posting and target or nil
    local wait = self.target and seller:wait(target)
    local ready = self.target ~= nil and not wait or seller.confirming ~= nil
    self.tile:SetFDEStyle(ready and "start" or "normal")
    self.skip:SetEnabled(self.target ~= nil)
    self.skip:SetAlpha(self.target and 1 or 0.45)
    if seller.confirming then
        self.title:SetText("Click again to confirm")
        self.details:SetText(string.format("%d %s at %s each", seller.posting.quantity, seller.posting.name, money(seller.posting.price)))
        self.hint:SetText("The game wants this price confirmed.")
    elseif seller.posting then
        self.title:SetText("Posting...")
        self.details:SetText(string.format("%d %s", seller.posting.quantity, seller.posting.name))
        self.hint:SetText("")
    elseif target then
        self.title:SetText(string.format("Post %d %s", target.quantity, target.name))
        local fee = seller:fee(target)
        self.details:SetText(string.format("%s each  |  Posting fee %s", money(target.price), fee and money(fee) or "unknown"))
        self.hint:SetText(wait or string.format("You get %s. ", money(target.price * target.quantity * (1 - config.auctionFee))) .. (addon.KeyBinding.active(seller.db, "sellKey") and "Click or press the sell key." or "Click to post."))
    else
        local waiting
        for _, reagent in ipairs(config.reagents) do waiting = waiting or not blocked and seller:state(reagent.id) == "unknown" end
        self.title:SetText(blocked or waiting and "Checking prices..." or "Nothing to post now")
        self.details:SetText("")
        self.hint:SetText(blocked and "" or waiting and "" or "Prices are checked again while this tab is open.")
    end
end

function View:render()
    local seller, palette, money = self.seller, self.palette, model.money
    local data, blocked = seller.data, seller:blocked()
    self:renderTile(blocked)
    self.key:render()
    self.undercut:SetFDECaption(data.undercut and "Price: 1c under lowest" or "Price: same as lowest")
    self.low:SetFDECaption("Low prices: " .. (data.low and "Sell" or "Hold"))
    local wait = data.coverWait
    self.wait:SetText(wait == 0 and "No wait" or wait < 60 and wait .. "s" or string.format("%d:%02d min", math.floor(wait / 60), wait % 60))
    self.hours:SetFDECaption("Time: " .. settings.hours[data.hours] .. "h")
    local listing, over = nil, nil
    if not blocked then listing, over = seller:undercutListing() end
    self.listing = not seller.cancelling and listing or nil
    self.cancel:SetFDECaption(listing and string.format("Cancel %d %s at %s (%.0f%% too high)", listing.quantity, listing.name, money(listing.price), over * 100) or "No listing worth cancelling")
    self.cancel:SetEnabled(self.listing ~= nil)
    self.cancel:SetAlpha(self.listing and 1 or 0.45)
    self.status:SetText(seller.status)
    local materials, total = seller.sniper.materials, 0
    for _, reagent in ipairs(config.reagents) do
        local id = reagent.id
        local row, advice, book = self.rows[id], materials:advice(id), seller.books[id]
        local stock, owned = seller:stock(id), materials:owned(id)
        local picked = seller.chosen == id
        local state = seller:state(id, picked)
        local label = state == "post" and (picked and {"Picked", "gold"} or positions[seller:position(id)]) or states[state]
        if state == "waiting" then label = {string.format("Lowest - next in %ds", seller:coverWait(id)), "green"} end
        if blocked and state == "unknown" then label = {"", "muted"} end
        row:SetFDEStyle(picked and "selected" or "normal")
        row.state:SetText(label[1])
        row.state:SetTextColor(unpack(palette[label[2]]))
        local details = "Bags " .. stock .. (owned > stock and string.format(" (+%d bank)", owned - stock) or "")
        if book then details = details .. "  |  Listed " .. book.mine end
        local price = book and book.low or advice.price
        if price then details = details .. "  |  " .. money(price) end
        if advice.usual and price then details = details .. string.format(" (%+.0f%%)", (price / advice.usual - 1) * 100) end
        row.details:SetText(details)
        row.batch:SetText(tostring(data.batch[id]))
        total = total + owned * (model.unitValue(seller.db, id, 0) or 0) * (1 - config.auctionFee)
    end
    self.total:SetText("Bags and bank: " .. money(total) .. " after the AH cut")
    local count, cost, expected, now = materials:recent(self.session.db.nativeSessions, config.recentDays)
    self.recent:SetText(count == 0 and string.format("No confirmed purchases in the last %d days.", config.recentDays)
        or string.format("%d items bought in the last %d days for %s\nExpected return when bought: %s\nAt last scanned prices: %s", count, config.recentDays, money(cost), money(expected), now and money(now) or "scan all prices first"))
end
