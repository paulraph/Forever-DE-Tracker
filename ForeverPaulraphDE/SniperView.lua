local _, addon = ...
local View = {}
View.__index = View
addon.SniperView = View

function View.new(parent, sniper, session, widgets, palette)
    local self = setmetatable({frame = parent, sniper = sniper, session = session}, View)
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
    self.refresh = button(parent, "Refresh", 12, -85, 190, refresh)
    self.review = button(parent, "Review purchases", 12, -85, 190, function()
        if self.openSession then self.openSession() end
    end, nil, "selected")
    self.review:Hide()
    self.skip = button(parent, "Skip", 208, -85, 190, function() sniper:skip() end)
    -- Shown instead of Refresh and Skip while the Sniper waits for more budget.
    self.addBudget = {}
    for index, gold in ipairs(addon.config.budgetSteps) do
        self.addBudget[index] = button(parent, "Add " .. gold .. "g", 12 + (index - 1) * 130, -85, 126, function()
            sniper:addBudget(gold)
            -- Set before the focus is lost, so that a number typed earlier is not applied as well.
            self.budgetInput:SetText(tostring(sniper.scanner.db.sessionBudget))
            self.budgetInput:ClearFocus()
            self:render()
        end, nil, "start")
        self.addBudget[index]:Hide()
    end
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
    self.item = text(opportunity, 14, -19, 380, "", 13, palette.gold)
    self.item:SetHeight(30)
    self.item:SetWordWrap(true)
    self.profit = text(opportunity, 14, -51, 232, "", 20, palette.green)
    self.profit:SetFont(STANDARD_TEXT_FONT, 20, "OUTLINE")
    self.tier = text(opportunity, 246, -54, 150, "", 14, palette.gold, "RIGHT")
    self.tier:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
    self.details = text(opportunity, 14, -77, 380, "", 11, palette.muted)
    self.details:SetHeight(30)
    self.details:SetWordWrap(true)
    -- Buys only the item last shown, so a scroll never buys one that just replaced it.
    local function buy()
        if not self.offer or self.offer ~= sniper.candidate then return end
        local ok, err = pcall(sniper.buy, sniper)
        if not ok then
            sniper:recover(err)
        end
    end
    self.purchase = buy
    self.buy = button(opportunity, "Buy displayed item", 14, -113, 210, buy, nil, "start", 32, 13)
    self.key = addon.BuyKey.new(sniper, function() self.purchase() end)
    self.keyButton = button(opportunity, "", 228, -113, 126, function() end, nil, nil, 32)
    self.keySwitch = button(opportunity, "", 358, -113, 40, function() end, nil, nil, 32)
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
    self.earned = text(opportunity, 14, -153, 380, "", 11, palette.green)
    self.budget = text(opportunity, 14, -169, 380, "", 11, palette.price)
    self.funds = text(opportunity, 14, -183, 380, "", 10, palette.muted)
    self.diagnostics = text(opportunity, 14, -198, 380, "", 10, palette.muted)
    self.diagnostics:SetHeight(40)
    self.diagnostics:SetWordWrap(true)
    self.pending = text(opportunity, 14, -244, 380, "", 10, palette.orange)
    text(opportunity, 14, -260, 380, "Scroll here or press the buy key to buy. Right-click removes the key.", 10, palette.muted)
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
    self.opportunity:SetHeight(278)
    self.height = 79 - y + 306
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
    local sniper, entry = self.sniper, self.sniper.candidate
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
    self.item:SetText(short == "budget" and "OUT OF BUDGET — ADD MORE GOLD?" or short and "NOT ENOUGH GOLD IN YOUR BAGS" or paused and "PAUSED FOR FOREVERFORGE" or entry and entry.name or "No opportunity ready")
    self.item:SetTextColor(unpack(paused and {1, 0.55, 0.3} or {0.90, 0.74, 0.40}))
    local money = addon.model.money
    local shortText
    if short then
        local held = self.session:reserved(self.session:current())
        shortText = string.format("%s left. Items worth buying cost about %s or more.\n", money(short == "budget" and self.session:remaining() or GetMoney()), money(paused.needed))
            .. (short == "bags" and "Resumes by itself once you have more gold."
                or held > 0 and money(held) .. " is held by unconfirmed purchases. Add gold or press Stop."
                or "Add gold above or type a new total budget. Or press Stop.")
    end
    self.profit:SetText(entry and "Profit: " .. money(entry.revenue - entry.cost) or "")
    self.tier:SetText(entry and entry.group and entry.group:upper() .. " " .. addon.model.entryBand(entry) or "")
    self.tier:SetTextColor(unpack(entry and entry.group == "Armor" and {0.55, 0.75, 1} or {0.90, 0.74, 0.40}))
    self.details:SetText(entry and string.format("Required level %d\nBuyout: %s   Expected return: %s", entry.level, money(entry.cost), money(entry.revenue)) or shortText or paused and string.format("Not searching for %d:%02d: %s.\nResumes by itself once ForeverForge stops.", math.floor((GetTime() - paused.at) / 60), math.floor((GetTime() - paused.at) % 60), paused.reason) or (sniper.refreshing and "Updating all six reagents before searching again." or sniper.running and "Waiting for a profitable listing." or left and string.format("Start new: %s to spend.\nContinue the last session: %s left.", money(db.sessionBudget * 10000), money(left)) or "Press Start new to scan and begin a session."))
    local countdown = sniper.running and not sniper.refreshing and math.max(0, math.ceil((sniper.refreshAt or GetTime()) - GetTime()))
    local current = self.session:current()
    local pending = current and #current.pending or 0
    local missed = current and #(current.failed or {}) or 0
    self.budget:SetText("Budget left: " .. money(self.session:available()) .. (countdown and string.format("  |  Refresh %d:%02d", math.floor(countdown / 60), countdown % 60) or ""))
    self.earned:SetText(current and string.format("Session profit: %s bought (%d)  |  %s found (%d)", money(current.revenue - current.spent), #current.purchases, money(current.reportedProfit or 0), current.reported or 0) or "")
    self.funds:SetText("Bag gold: " .. money(GetMoney()))
    local review = not sniper.running and pending > 0
    self.review:SetShown(review)
    self.refresh:SetShown(not review and short ~= "budget")
    self.skip:SetShown(short ~= "budget")
    for _, control in ipairs(self.addBudget) do control:SetShown(short == "budget") end
    self.pending:SetText(pending > 0 and (review and string.format("%d unconfirmed — click Review purchases", pending) or string.format("%d unconfirmed — review after stopping", pending)) or missed > 0 and string.format("%d missed — bought by someone else, budget returned", missed) or "")
    self.buy:SetEnabled(self:updateOffer() ~= nil)
    self.key:render()
    self.buy:SetAlpha(self.buy:IsEnabled() and 1 or 0.45)
end
