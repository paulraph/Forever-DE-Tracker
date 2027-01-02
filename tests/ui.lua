-- Loads the real UI against mocked widgets and checks that edited profit settings are saved.
local addon = {}
for _, name in ipairs({"Config", "Model", "Scanner", "Session", "Watchlist", "Log", "Materials", "SoundFocus", "Sniper", "UI"}) do
    addon.auction = addon.auction or {ready = function() return true end}
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
addon.foreverForge = {detect = function() return false end, busy = function() return false end}
local rendered = 0
local function view(frame) return {frame = frame, height = 400, render = function() rendered = rendered + 1 end} end
local bought, scrolled, keyUpdates = 0, 0, 0
addon.BuyKey = {active = function(db) return db.buyKeyOn and db.buyKey or nil end, name = function(pressed) return pressed == "Button4" and "BUTTON4" or nil end}
addon.SniperView = {new = function(frame, sniper)
    local native = view(frame)
    native.updateKey = function() keyUpdates = keyUpdates + 1 end
    native.updateOffer = function() return sniper.candidate end
    native.purchase = function() bought = bought + 1 end
    native.press = native.purchase
    native.onMouseWheel = function() scrolled = scrolled + 1 end
    return native
end}
addon.SessionView = {new = view}
addon.WatchView = {new = view}
addon.LimitsView = {new = view}
addon.SellView = {new = function(frame) local sell = view(frame); sell.update = function() end; return sell end}
local secureUpdates = 0
addon.DisenchantView = {new = function(frame)
    local disenchant = view(frame)
    disenchant.update = function() secureUpdates = secureUpdates + 1 end
    return disenchant
end}
unpack = unpack or table.unpack
time = function() return 1000 end
GetTime = function() return 0 end
UIParent, STANDARD_TEXT_FONT = {}, "font"
GetAddOnMetadata = function() return "test" end

local methods = {}
local function widget()
    return setmetatable({scripts = {}, shown = true, value = ""}, {__index = function(_, name) return methods[name] or function() end end})
end
function methods:CreateFontString() return widget() end
function methods:CreateTexture() return widget() end
function methods:SetScript(name, callback) self.scripts[name] = callback end
function methods:SetText(value) self.value = value end
function methods:GetText() return self.value end
function methods:IsShown() return self.shown end
function methods:Show() self.shown = true end
function methods:Hide()
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetEnabled(value) self.enabled = value end
function methods:SetSize(width) self.width = width end
function methods:HasFocus() return self.focused == true end
function methods:ClearFocus()
    if not self.focused then return end
    self.focused = false
    self.scripts.OnEditFocusLost(self)
end
CreateFrame = widget
local formulas = addon.config.formulas
local function allSilver(target)
    for _, formula in ipairs(formulas) do target.profitMode[formula.group .. formula.level] = "silver" end
end

local function open(saved)
    local db = addon.model.initialize(saved)
    local scanner = addon.Scanner.new(db)
    local session = addon.Session.new(db)
    local sniper = addon.Sniper.new(scanner, session)
    return addon.UI.new(scanner, db, "ForeverPaulraphDE", sniper, session), db, sniper
end
local function edit(input, value)
    input.focused, input.value = true, value
end

-- The window opens by itself at the Auction House only when switched on, and that is saved.
do
    local first, settings = open(nil)
    assert(settings.autoOpen == false)
    first.autoOpen.scripts.OnClick()
    assert(settings.autoOpen == true and select(2, open(settings)).autoOpen == true)
    first.autoOpen.scripts.OnClick()
    assert(settings.autoOpen == false)
end

-- The essence switch is saved, changes the shown maximum buyout and drops an offer found under the old one.
do
    local window, settings, hunter = open(nil)
    for _, reagent in ipairs(addon.config.reagents) do settings.prices[reagent.id] = {price = 10000, at = time()} end
    window:render()
    local before = window.values[4]:GetText()
    hunter.candidate = {}
    window.combine.scripts.OnClick()
    assert(settings.combineEssence == false and not hunter.candidate and window.values[4]:GetText() ~= before)
    assert(select(2, open(settings)).combineEssence == false)
    window.combine.scripts.OnClick()
    assert(settings.combineEssence == true and window.values[4]:GetText() == before)
end

-- Every tier starts on the global percentage: both of its boxes are shown but locked.
local ui, db, sniper = open(nil)
assert(#ui.fields == 13 and ui.fields[13]:GetText() == "7")
local tier = ui.tiers[1]
local global, percent, silver = ui.fields[13], tier.percent, tier.silver
assert(percent:GetText() == "7" and silver:GetText() == "" and percent:isLocked() and silver:isLocked() and not tier.profitBar:IsShown())
for _, reagent in ipairs(addon.config.reagents) do db.prices[reagent.id] = {price = 10000, at = time()} end
ui:render()
local net = addon.model.net(formulas[1], db)
local function amount(share) return tostring(math.floor(net * share / 10000 + 0.5)) end
assert(silver:GetText() == amount(7) and silver.enabled == false and percent.enabled == false)
assert(tier.profitBar:IsShown() and math.abs(tier.profitBar.width - 42 * 0.07) < 0.001)
silver.scripts.OnMouseWheel(silver, 1)
percent.scripts.OnMouseWheel(percent, 1)
silver:commit("99")
assert(db.minProfit["Armor46–50"] == 10 and db.profitPercent == 7 and not db.tierPercent["Armor46–50"])
-- Both boxes follow the global percentage.
global.scripts.OnMouseWheel(global, 1)
ui:render()
assert(db.profitPercent == 8 and percent:GetText() == "8" and silver:GetText() == amount(8))
-- An own percentage starts at the global one, unlocks only its box and drops an opportunity found under the old limit.
sniper.candidate = {}
tier.buttons.percent.scripts.OnClick()
-- That is not a skip: the item may be offered again if it still fits.
assert(not (sniper.session:current() or {}).skipped)
assert(not sniper.candidate and percent.enabled == true and silver.enabled == false and percent:GetText() == "8")
assert(ui.tiers[2].percent:isLocked() and ui.tiers[2].silver:isLocked())
percent.scripts.OnMouseWheel(percent, 1)
global.scripts.OnMouseWheel(global, -1)
ui:render()
assert(percent:GetText() == "9" and silver:GetText() == amount(9) and ui.tiers[2].percent:GetText() == "7")
-- Silver shows the percentage it comes to.
tier.buttons.silver.scripts.OnClick()
assert(silver.enabled == true and percent.enabled == false and silver:GetText() == "10")
-- A value still being typed is kept when switching away, and returns later.
edit(silver, "31")
tier.buttons.global.scripts.OnClick()
assert(silver:isLocked() and silver:GetText() == amount(7) and db.minProfit["Armor46–50"] == 31)
tier.buttons.percent.scripts.OnClick()
assert(percent:GetText() == "9")
tier.buttons.silver.scripts.OnClick()
assert(silver:GetText() == "31" and percent:GetText() == string.format("%d", math.floor(310000 / net + 0.5)))
-- Everything is saved.
local reopened, saved = open(db)
assert(saved.profitPercent == 7 and saved.tierPercent["Armor46–50"] == 9 and reopened.tiers[1].silver:GetText() == "31")
assert(not reopened.tiers[1].silver:isLocked() and reopened.tiers[1].percent:isLocked() and reopened.tiers[2].silver:isLocked())

ui, db, sniper = open({profitPercent = 0})
allSilver(db)
ui:render()
for index, formula in ipairs(addon.config.formulas) do
    assert(ui.tiers[index].silver:GetText() == tostring(formula.minProfit))
end
-- Enter saves and drops an opportunity found under the old minimum.
sniper.candidate = {}
edit(ui.tiers[1].silver, "21")
ui.tiers[1].silver.scripts.OnEnterPressed(ui.tiers[1].silver)
assert(db.minProfit["Armor46–50"] == 21 and not sniper.candidate)
-- Closing the window and logging out save a value still being typed.
edit(ui.tiers[6].silver, "77")
ui.frame:Hide()
edit(ui.fields[13], "4")
ui:commitFields()
-- Mouse wheel changes by one silver; Escape cancels; rendering keeps text being typed.
ui.tiers[2].silver.scripts.OnMouseWheel(ui.tiers[2].silver, 1)
edit(ui.tiers[3].silver, "99")
ui.frame:Show()
ui:render()
assert(ui.tiers[3].silver:GetText() == "99")
ui.tiers[3].silver.scripts.OnEscapePressed(ui.tiers[3].silver)
-- While the Sniper runs, scrolling buys, so it must not change the setting under the cursor.
sniper.running = true
assert(scrolled == 0)
ui.tiers[5].silver.scripts.OnMouseWheel(ui.tiers[5].silver, -1)
assert(scrolled == 1)
sniper.running = false
-- A found item is shown beside the title on every tab except the Sniper's own.
sniper.candidate = {name = "Test Sword", group = "Weapons", level = 53, cost = 10000, revenue = 12345}
ui:render()
assert(not ui.offer:IsShown() and not ui.offer.skip:IsShown())
ui.nativeView.frame:Hide()
ui:render()
assert(ui.offer:IsShown() and ui.offer.skip:IsShown() and ui.offer.name:GetText() == "Test Sword")
assert(ui.offer.details:GetText() == "Weapons 51–55  |  " .. addon.model.money(10000) and ui.offer.profit:GetText() == "+" .. addon.model.money(2345))
ui.offer.scripts.OnClick()
ui.offer.scripts.OnMouseWheel(ui.offer, 1)
ui.frame.scripts.OnMouseWheel(ui.frame, 1)
assert(bought == 1 and scrolled == 3)
-- A mouse button chosen as buy key also works over the window, only while the Sniper runs.
db.buyKey = "BUTTON4"
ui.frame.scripts.OnMouseDown(ui.frame, "Button4")
assert(bought == 1)
sniper.running = true
ui.frame.scripts.OnMouseDown(ui.frame, "LeftButton")
ui.frame.scripts.OnMouseDown(ui.frame, "Button4")
assert(bought == 2)
db.buyKeyOn = false
ui.frame.scripts.OnMouseDown(ui.frame, "Button4")
assert(bought == 2)
db.buyKeyOn = true
sniper.running, db.buyKey = false, nil
sniper.candidate = nil
ui:render()
assert(not ui.offer:IsShown() and not ui.offer.skip:IsShown())
ui.nativeView.frame:Show()
-- An empty field restores the saved value.
edit(ui.tiers[4].silver, "")
ui.tiers[4].silver:ClearFocus()
assert(ui.tiers[4].silver:GetText() == "12")

local again, reloaded = open(db)
for index, value in ipairs({21, 16, 25, 12, 30, 77}) do
    assert(again.tiers[index].silver:GetText() == tostring(value))
end
assert(reloaded.minProfit["Weapons56–60"] == 77 and reloaded.profitPercent == 4)

-- Market rows show each tier's own cap or "No profit".
for _, reagent in ipairs(addon.config.reagents) do reloaded.prices[reagent.id] = {price = 10000, at = time()} end
reloaded.minProfit["Armor46–50"] = 9999
reloaded.combineEssence = false -- every reagent is worth the same here
rendered = 0
again:render()
assert(rendered == 1) -- the visible right-hand pane renders together with the market
assert(again.values[1]:GetText() == "No profit" and again.tiers[1].profitBar.width == 42 and again.tiers[1].percent:GetText() ~= "")
-- Hovering a minimum profit shows what the cheapest listing would earn.
assert(again:floorText(addon.config.formulas[4]):find("Run the Sniper", 1, true))
again.sniper.log:price("Weapons46–50", 20000, 1)
assert(again:floorText(addon.config.formulas[4]):find("would earn 0g 23s", 1, true))
local cap = addon.model.threshold(addon.config.formulas[4], reloaded, {}, time())
assert(math.abs(cap - ((1.5 + .8 + .05) * 9500 - 1200)) < 0.001)
assert(again.values[4]:GetText() == addon.model.money(cap))
-- Closing the window ends the Sniper session; hiding the whole interface does not.
again.sniper.scanner.opened = true
again.sniper:start()
assert(again.sniper.running)
again.frame.scripts.OnHide(again.frame)
assert(again.sniper.running)
again.frame:Hide()
assert(not again.sniper.running and again.sniper.status == "Window closed" and again.sniper.session:current().ended)
-- An already stopped Sniper keeps its status.
again.frame:Show()
again.sniper.status = "AH closed"
again.frame:Hide()
assert(again.sniper.status == "AH closed")
-- The keys and the disenchant button are still updated while the window is hidden, so that they are given back.
keyUpdates, secureUpdates = 0, 0
again:render()
assert(keyUpdates == 1 and secureUpdates == 1)
-- Away from the Auction House the window opens on the Disenchant tab.
again.openDisenchant()
assert(again.disenchantView.frame:IsShown() and not again.nativeView.frame:IsShown())
print("PASS: closing the window ends the session; global, own % and own silver minimum profit per tier: locking, switching, display, saving and reloading")
