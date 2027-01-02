local _, addon = ...
local View = {}
View.__index = View
addon.SniperView = View

function View.new(parent, sniper, session, widgets, palette)
    local self = setmetatable({frame = parent, sniper = sniper, session = session, palette = palette}, View)
    local text, button = widgets.text, widgets.button
    self.status, self.progress = widgets.statusPanel(parent, 0, 36)
    self.status:SetHeight(25)
    self.status:SetWordWrap(true)
    local function start(resume)
        self.budgetInput:ClearFocus()
        self.intervalInput:ClearFocus()
        sniper:start(resume)
    end
    self.start = button(parent, "Start new", 12, -45, 126, function() start(false) end, nil, "start", 34, 13)
    self.continue = button(parent, "Continue", 142, -45, 126, function() start(true) end, nil, "start", 34, 13)
    self.stop = button(parent, "Stop", 272, -45, 126, function() sniper:stop() end, nil, "stop", 34, 13)
    local function refresh()
        local ok, err = pcall(sniper.refresh, sniper)
        if not ok then sniper:recover(err) end
    end
    self.refresh = button(parent, "Refresh", 12, -85, 386, refresh)
    self.review = button(parent, "Review purchases", 12, -85, 386, function()
        if self.openSession then self.openSession() end
    end, nil, "selected")
    self.review:Hide()
    local function section(title)
        local header = button(parent, title, 12, 0, 386, function() end)
        local body = CreateFrame("Frame", nil, parent)
        body:SetWidth(410)
        return {header = header, body = body, title = title, expanded = true}
    end
    self.limits = section("SESSION LIMITS")
    self.filters = section("EQUIPMENT FILTERS")
    local limits, filters = self.limits.body, self.filters.body
    text(limits, 14, -6, 180, "SESSION BUDGET (GOLD)", 10, palette.muted)
    text(limits, 214, -6, 180, "PRICE REFRESH (MIN)", 10, palette.muted)
    local function setting(x, field, limit)
        local input = CreateFrame("EditBox", nil, limits, "InputBoxTemplate")
        input:SetSize(82, 23)
        input:SetPoint("TOPLEFT", x, -23)
        input:SetNumeric(true)
        input:SetMaxLetters(5)
        input:SetAutoFocus(false)
        input:SetText(tostring(sniper.scanner.db[field]))
        input:SetScript("OnEditFocusLost", function(control)
            local value = tonumber(control:GetText())
            if value and value >= 1 and value <= limit then
                if not sniper.running then
                    sniper.scanner.db[field] = math.floor(value)
                elseif field == "sessionBudget" then
                    sniper:setBudget(math.floor(value))
                end
            end
            control:SetText(tostring(sniper.scanner.db[field]))
        end)
        input:SetScript("OnEnterPressed", function(control) control:ClearFocus() end)
        input:SetScript("OnEscapePressed", function(control) control:ClearFocus() end)
        return input
    end
    self.budgetInput = setting(14, "sessionBudget", 10000)
    self.intervalInput = setting(214, "refreshMinutes", 30)
    text(limits, 14, -52, 380, "Applies when you start. Continue counts what you already spent.", 10, palette.muted)
    local bands = {"46–50", "51–55", "56–60"}
    for column, band in ipairs(bands) do
        text(filters, 100 + (column - 1) * 99, -7, 92, band, 10, palette.muted, "CENTER")
    end
    for row, group in ipairs({"Armor", "Weapons"}) do
        local y = -24 - (row - 1) * 25
        widgets.panel(filters, 12, y, 386, 23, row == 1 and {0.13, 0.18, 0.23} or {0.20, 0.17, 0.12})
        text(filters, 20, y - 6, 80, group:upper(), 10, palette.muted)
        for column, band in ipairs(bands) do
            local category, level = group, band
            local x = 100 + (column - 1) * 99
            local check = CreateFrame("CheckButton", nil, filters, "BackdropTemplate")
            check:SetSize(22, 22)
            check:SetPoint("TOPLEFT", filters, "TOPLEFT", x + 35, y - 1)
            check:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
            check:SetBackdropColor(0.10, 0.12, 0.15, 1)
            check:SetBackdropBorderColor(0.37, 0.42, 0.48, 1)
            check:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
            check:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
            local highlight = check:GetHighlightTexture()
            highlight:SetVertexColor(0.20, 0.23, 0.27, 0.25)
            check:SetChecked(sniper:tierEnabled(category, level))
            check:SetScript("OnClick", function(control)
                local enabled = not not control:GetChecked()
                if enabled ~= sniper:tierEnabled(category, level) and sniper:setTier(category, level, enabled) and sniper.running then
                    self.filterNoticeUntil = GetTime() + 5
                end
                self:render()
            end)
        end
    end
    local opportunity = CreateFrame("Frame", nil, parent)
    opportunity:SetWidth(410)
    self.opportunity = opportunity
    local function soundButton(setting, x)
        return button(opportunity, "", x, 5, 126, function()
            sniper:nextSound(setting)
            self:render()
        end, nil, nil, 20)
    end
    self.foundSound, self.boughtSound, self.missedSound = soundButton("alertSound", 14), soundButton("buySound", 143), soundButton("missSound", 272)
    self.focus = button(opportunity, "", 14, 29, 255, function()
        sniper:nextFocus()
        self:render()
    end, nil, nil, 20)
    self.pausedSound = button(opportunity, "", 272, 29, 126, function()
        sniper:nextSound("pauseSound")
        self:render()
    end, nil, nil, 20)
    -- Buys only the item last shown, so a scroll never buys one that just replaced it.
    local function purchase(direct)
        if not self.offer or self.offer ~= sniper.candidate then return end
        local ok, err = pcall(sniper.buy, sniper, direct)
        if not ok then
            sniper:recover(err)
        end
        return true
    end
    local function buy() purchase(false) end
    self.purchase = buy
    -- The buy key. An identical listing offered by the purchase counts as shown, so the next press can buy it.
    self.press = function()
        local now = GetTime()
        if self.pressedAt and now - self.pressedAt < addon.config.keyPressGap then return end
        self.pressedAt = now
        if purchase(true) then self:updateOffer() end
    end
    -- The tile shows what the Sniper found, or why there is nothing, and buys the found item when clicked.
    local tile = button(opportunity, "", 14, -21, 318, buy, nil, "normal", 76)
    self.buy = tile
    self.item = text(tile, 12, -9, 180, "", 15, palette.gold)
    self.item:SetHeight(36)
    self.item:SetJustifyV("TOP")
    self.item:SetWordWrap(true)
    self.details = text(tile, 12, -56, 180, "", 11, palette.price)
    self.message = text(tile, 12, -32, 294, "", 10, palette.muted)
    self.message:SetHeight(38)
    self.message:SetJustifyV("TOP")
    self.message:SetWordWrap(true)
    self.profit = text(tile, 186, -10, 120, "", 18, palette.green, "RIGHT")
    self.profit:SetFont(STANDARD_TEXT_FONT, 18, "OUTLINE")
    self.hint = text(tile, 176, -57, 130, "", 9, palette.muted, "RIGHT")
    self.skip = button(opportunity, "Skip", 338, -21, 60, function()
        sniper:skip()
        self:render()
    end, nil, nil, 76)
    -- Shown under the tile while the Sniper waits for more budget. The rest then moves down.
    self.addBudget = {}
    for index, gold in ipairs(addon.config.budgetSteps) do
        self.addBudget[index] = button(opportunity, "Add " .. gold .. "g", 14 + (index - 1) * 130, -103, 124, function()
            sniper:addBudget(gold)
            -- Set before the focus is lost, so that a number typed earlier is not applied as well.
            self.budgetInput:SetText(tostring(sniper.scanner.db.sessionBudget))
            self.budgetInput:ClearFocus()
            self:render()
        end, nil, "start", 24)
        self.addBudget[index]:Hide()
    end
    local footer = CreateFrame("Frame", nil, opportunity)
    footer:SetSize(410, 160)
    self.footer = footer
    self.key = addon.BuyKey.new(sniper, function() self.press() end)
    self.keyButton = button(footer, "", 14, 0, 318, function() end, nil, nil, 24)
    self.keySwitch = button(footer, "", 338, 0, 60, function() end, nil, nil, 24)
    self.key:attach(self.keyButton, self.keySwitch)
    self.onMouseWheel = function(_, delta)
        if delta ~= 0 then buy() end
    end
    local function bindWheel(frame)
        frame:EnableMouseWheel(true)
        frame:SetScript("OnMouseWheel", self.onMouseWheel)
        for _, child in ipairs({frame:GetChildren()}) do
            bindWheel(child)
        end
    end
    bindWheel(parent)
    self.earned = text(footer, 14, -32, 380, "", 11, palette.green)
    self.budget = text(footer, 14, -48, 380, "", 11, palette.price)
    self.funds = text(footer, 14, -62, 380, "", 10, palette.muted)
    self.diagnostics = text(footer, 14, -77, 380, "", 10, palette.muted)
    self.diagnostics:SetHeight(40)
    self.diagnostics:SetWordWrap(true)
    self.pending = text(footer, 14, -123, 380, "", 10, palette.orange)
    text(footer, 14, -139, 380, "Scroll here or press the buy key to buy. Right-click removes the key.", 10, palette.muted)
    for _, section in ipairs({self.limits, self.filters}) do
        section.header:SetScript("OnClick", function()
            if self.budgetInput:HasFocus() then self.budgetInput:ClearFocus() end
            if self.intervalInput:HasFocus() then self.intervalInput:ClearFocus() end
            section.expanded = not section.expanded
            self:layout()
            self:render()
        end)
    end
    self:layout()
    return self
end

function View:layout()
    local y = -117
    for _, section in ipairs({self.limits, self.filters}) do
        section.header:ClearAllPoints()
        section.header:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 12, y)
        section.header:SetFDECaption((section.expanded and "-  " or "+  ") .. section.title)
        y = y - 25
        local height = section == self.limits and 71 or 78
        section.body:ClearAllPoints()
        section.body:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, y)
        section.body:SetHeight(height)
        section.body:SetShown(section.expanded)
        if section.expanded then y = y - height end
        y = y - 5
    end
    self.opportunity:ClearAllPoints()
    self.opportunity:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, y - 28)
    self.opportunity:SetHeight(290)
    self.height = 79 - y + 318
    if self.onResize then self.onResize(self.height) end
end

-- Runs even while the window is hidden, so the key is always given back.
function View:updateKey()
    self.key:update()
end

-- Runs on every tab, because a found item can be bought from all of them. Returns the item on offer.
function View:updateOffer()
    self.offer = self.sniper:buyable()
    return self.offer
end

function View:render()
    local sniper, entry, palette = self.sniper, self.sniper.candidate, self.palette
    local enabled = 0
    for _, formula in ipairs(addon.config.formulas) do
        if sniper:tierEnabled(formula.group, formula.level) then enabled = enabled + 1 end
    end
    local db = sniper.scanner.db
    self.limits.header:SetFDECaption(self.limits.expanded and "-  SESSION LIMITS" or string.format("+  SESSION LIMITS  |  %dg / %dm", db.sessionBudget, db.refreshMinutes))
    self.filters.title = string.format("EQUIPMENT FILTERS  |  %d/6", enabled)
    if not sniper.running or (self.filterNoticeUntil and GetTime() >= self.filterNoticeUntil) then
        self.filterNoticeUntil = nil
    end
    local notice = self.filterNoticeUntil and "  |  Changes applied" or ""
    self.filters.header:SetFDECaption((self.filters.expanded and "-  " or "+  ") .. self.filters.title .. notice)
    local paused = sniper.paused
    self.status:SetText(sniper.status)
    self.status:SetTextColor(unpack(paused and {1, 0.55, 0.3} or {0.51, 0.81, 0.60}))
    self.focus:SetFDECaption(db.soundFocus == 0 and "Sound focus: Off" or string.format("Sound focus: no music, volume %d%%", db.soundFocus * 100))
    self.pausedSound:SetFDECaption("Paused: " .. addon.model.sound(db, "pauseSound").name)
    self.foundSound:SetFDECaption("Found: " .. addon.model.sound(db, "alertSound").name)
    self.boughtSound:SetFDECaption("Bought: " .. addon.model.sound(db, "buySound").name)
    self.missedSound:SetFDECaption("Missed: " .. addon.model.sound(db, "missSound").name)
    if sniper.refreshing then
        local _, _, done, count = sniper.scanner:getStatus()
        self.progress:SetValue(count > 0 and done / count or 0)
        self.progress:Show()
    else
        self.progress:Hide()
    end
    local left = not sniper.running and self.session:continuable(db.sessionBudget)
    self.start:SetEnabled(not sniper.running)
    self.continue:SetEnabled(left ~= nil and left ~= false)
    if not sniper:hasEnabledTier() and not sniper.running then
        self.status:SetText("Select at least one equipment tier")
    end
    self.stop:SetEnabled(sniper.running == true)
    self.skip:SetEnabled(entry ~= nil and not sniper.refreshing)
    self.refresh:SetEnabled(sniper.running == true and not paused and not sniper.refreshing and not sniper.request and not entry)
    for _, control in ipairs({self.start, self.continue, self.stop, self.skip, self.refresh}) do control:SetAlpha(control:IsEnabled() and 1 or 0.45) end
    local short = paused and paused.short
    if sniper.running and short ~= "budget" then self.budgetInput:Disable() else self.budgetInput:Enable() end
    if sniper.running then self.intervalInput:Disable() else self.intervalInput:Enable() end
    self.diagnostics:SetText(not sniper.refreshing and sniper.diagnostics or "Prices refresh automatically. Stop other AH scanners.")
    local money = addon.model.money
    local title, message = "No opportunity ready", nil
    if short then
        local held = self.session:reserved(self.session:current())
        title = short == "budget" and "Out of budget — add more gold?" or "Not enough gold in your bags"
        message = string.format("%s left. Items cost about %s or more.\n", money(short == "budget" and self.session:remaining() or GetMoney()), money(paused.needed))
            .. (short == "bags" and "Resumes by itself once you have more gold."
                or held > 0 and money(held) .. " is held by unconfirmed purchases. Add gold or press Stop."
                or "Add gold below or type a new total budget. Or press Stop.")
    elseif paused then
        local seconds = GetTime() - paused.at
        title = "Paused for ForeverForge"
        message = string.format("Not searching for %d:%02d: %s.\nResumes by itself once ForeverForge stops.", math.floor(seconds / 60), math.floor(seconds % 60), paused.reason)
    elseif sniper.refreshing then
        message = "Updating all six reagents before searching again."
    elseif sniper.running then
        message = "Waiting for a profitable listing."
    elseif left then
        message = string.format("Start new: %s to spend.\nContinue the last session: %s left.", money(db.sessionBudget * 10000), money(left))
    else
        message = "Press Start new to scan and begin a session."
    end
    local offer = self:updateOffer()
    self.buy:SetEnabled(offer ~= nil)
    self.buy:SetFDEStyle(offer and "start" or paused and "paused" or "normal")
    self.buy:SetWidth(paused and 384 or 318)
    self.skip:SetShown(not paused)
    -- A found item needs room for its profit on the right; messages use the full width.
    self.item:SetWidth(entry and 172 or paused and 360 or 294)
    self.item:SetText(entry and entry.name or title)
    self.item:SetTextColor(unpack(entry and palette.gold or paused and palette.orange or palette.muted))
    self.message:SetWidth(paused and 360 or 294)
    self.message:SetText(entry and "" or message)
    self.details:SetText(entry and string.format("%s %s  |  %s", entry.group or "", addon.model.entryBand(entry), money(entry.cost)) or "")
    self.profit:SetText(entry and "+" .. money(entry.revenue - entry.cost) or "")
    self.hint:SetText(offer and (addon.BuyKey.active(db) and "Scroll, click or buy key" or "Scroll or click to buy") or "")
    for _, control in ipairs(self.addBudget) do control:SetShown(short == "budget") end
    self.footer:ClearAllPoints()
    self.footer:SetPoint("TOPLEFT", self.opportunity, "TOPLEFT", 0, short == "budget" and -133 or -103)
    local countdown = sniper.running and not sniper.refreshing and math.max(0, math.ceil((sniper.refreshAt or GetTime()) - GetTime()))
    local current = self.session:current()
    local pending = current and #current.pending or 0
    local missed = current and #(current.failed or {}) or 0
    self.budget:SetText("Budget left: " .. money(self.session:available()) .. (countdown and string.format("  |  Refresh %d:%02d", math.floor(countdown / 60), countdown % 60) or ""))
    self.earned:SetText(current and string.format("Session profit: %s bought (%d)  |  %s found (%d)", money(current.revenue - current.spent), #current.purchases, money(current.reportedProfit or 0), current.reported or 0) or "")
    local waiting = self.waiting and self.waiting() or 0
    self.funds:SetText("Bag gold: " .. money(GetMoney()) .. (waiting > 0 and string.format("  |  %d bought %s waiting to be disenchanted", waiting, waiting == 1 and "item" or "items") or ""))
    local review = not sniper.running and pending > 0
    self.review:SetShown(review)
    self.refresh:SetShown(not review)
    self.pending:SetText(pending > 0 and (review and string.format("%d unconfirmed — click Review purchases", pending) or string.format("%d unconfirmed — review after stopping", pending)) or missed > 0 and string.format("%d missed — bought by someone else, budget returned", missed) or "")
    self.key:render()
    self.buy:SetAlpha(self.buy:IsEnabled() and 1 or 0.45)
end
