-- Loads the real UI against mocked widgets and checks that edited profit settings are saved.
local addon = {}
for _, name in ipairs({"Config", "Model", "Scanner", "Session", "Watchlist", "Log", "Materials", "Sniper", "UI"}) do
    addon.auction = addon.auction or {ready = function() return true end}
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
addon.foreverForge = {detect = function() return false end, busy = function() return false end}
local rendered = 0
local function view(frame) return {frame = frame, height = 400, render = function() rendered = rendered + 1 end} end
addon.SniperView = {new = view}
addon.SessionView = {new = view}
addon.WatchView = {new = view}
addon.SellView = {new = view}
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
function methods:HasFocus() return self.focused == true end
function methods:ClearFocus()
    if not self.focused then return end
    self.focused = false
    self.scripts.OnEditFocusLost(self)
end
CreateFrame = widget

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

local ui, db, sniper = open(nil)
assert(#ui.fields == 7)
for index, formula in ipairs(addon.config.formulas) do
    assert(ui.fields[index]:GetText() == tostring(formula.minProfit))
end
-- Enter saves and drops an opportunity found under the old minimum.
sniper.candidate = {}
edit(ui.fields[1], "21")
ui.fields[1].scripts.OnEnterPressed(ui.fields[1])
assert(db.minProfit["Armor46–50"] == 21 and not sniper.candidate)
-- Closing the window and logging out save a value still being typed.
edit(ui.fields[6], "77")
ui.frame:Hide()
edit(ui.fields[7], "4")
ui:commitFields()
-- Mouse wheel changes by one silver; Escape cancels; rendering keeps text being typed.
ui.fields[2].scripts.OnMouseWheel(ui.fields[2], 1)
edit(ui.fields[3], "99")
ui.frame:Show()
ui:render()
assert(ui.fields[3]:GetText() == "99")
ui.fields[3].scripts.OnEscapePressed(ui.fields[3])
-- While the Sniper runs, scrolling buys, so it must not change the setting under the cursor.
sniper.running = true
ui.fields[5].scripts.OnMouseWheel(ui.fields[5], -1)
sniper.running = false
-- An empty field restores the saved value.
edit(ui.fields[4], "")
ui.fields[4]:ClearFocus()
assert(ui.fields[4]:GetText() == "12")

local again, reloaded = open(db)
for index, value in ipairs({21, 16, 25, 12, 30, 77, 4}) do
    assert(again.fields[index]:GetText() == tostring(value))
end
assert(reloaded.minProfit["Weapons56–60"] == 77 and reloaded.profitFloor == 4)

-- Market rows show each tier's own cap or "No profit".
for _, reagent in ipairs(addon.config.reagents) do reloaded.prices[reagent.id] = {price = 10000, at = time()} end
reloaded.minProfit["Armor46–50"] = 9999
rendered = 0
again:render()
assert(rendered == 1) -- the visible right-hand pane renders together with the market
assert(again.values[1]:GetText() == "No profit")
-- Hovering a minimum profit shows what the cheapest listing would earn.
assert(again:floorText(addon.config.formulas[4]):find("Run the Sniper", 1, true))
again.sniper.log:price("Weapons46–50", 20000, 1)
assert(again:floorText(addon.config.formulas[4]):find("would earn 0g 23s", 1, true))
local cap = addon.model.threshold(addon.config.formulas[4], reloaded, {}, time())
assert(math.abs(cap - ((1.5 + .8 + .05) * 9500 - 1200)) < 0.001)
assert(again.values[4]:GetText() == addon.model.money(cap))
print("PASS: seven profit fields save on Enter, close, logout and wheel, and reload")
