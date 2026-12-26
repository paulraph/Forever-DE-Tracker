local _, addon = ...
local config = addon.config
local BuyKey = {}
BuyKey.__index = BuyKey
addon.BuyKey = BuyKey
local buttonName = "ForeverPaulraphDEBuyButton"
local modifiers = {LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true}
local mouse = {MiddleButton = "BUTTON3"}

-- A key chosen by the player (db.buyKey) that buys the found item. It is bound only while the Sniper runs;
-- the key's normal action returns afterwards, or when db.buyKeyOn is off. One press is one purchase at most.
function BuyKey.new(sniper, purchase)
    local self = setmetatable({sniper = sniper, db = sniper.scanner.db, purchase = purchase}, BuyKey)
    self.target = CreateFrame("Button", buttonName, UIParent)
    self.target:RegisterForClicks("AnyDown")
    self.target:SetScript("OnClick", purchase)
    return self
end

-- The binding name of a key or mouse button with the modifiers held, or nil when it cannot be used.
-- The left and right mouse buttons are needed for everything else.
function BuyKey.name(key)
    key = mouse[key] or key:match("^Button%d+$") and key:upper() or key
    if modifiers[key] or key == "LeftButton" or key == "RightButton" then return end
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
end

-- The key while it is switched on.
function BuyKey.active(db)
    return db.buyKeyOn and db.buyKey or nil
end

function BuyKey:label()
    local key = self.db.buyKey
    return key and (GetBindingText and GetBindingText(key) or key)
end

-- Bindings cannot change in combat, so this runs on every render and catches up afterwards.
function BuyKey:update()
    local wanted = self.sniper.running and BuyKey.active(self.db) or nil
    if wanted == self.bound or InCombatLockdown() then return end
    ClearOverrideBindings(self.target)
    self.bound = wanted
    if wanted then pcall(SetOverrideBindingClick, self.target, true, wanted, buttonName, "LeftButton") end
end

-- Makes a button that asks for the key: click it, then press a key, or another mouse button while over it.
-- Escape or a left click cancels; a right click removes the key. switch turns the key on and off.
function BuyKey:attach(control, switch)
    self.control, self.switch = control, switch
    switch:SetScript("OnClick", function()
        self.db.buyKeyOn = not self.db.buyKeyOn
        self:update()
        self:render()
    end)
    control:RegisterForClicks("AnyUp")
    control:SetScript("OnClick", function(_, pressed)
        if self.listening then
            if pressed == "RightButton" then self:choose(nil) else self:capture(pressed) end
        elseif pressed == "RightButton" then
            self:choose(nil)
        elseif pressed == "LeftButton" then
            self:listen()
        end
    end)
    control:SetScript("OnKeyDown", function(_, key) self:capture(key) end)
    control:SetScript("OnHide", function() self:cancel() end)
    self:cancel()
end

function BuyKey:listen()
    if InCombatLockdown() then return end
    local token = {}
    self.listening = token
    self.control:EnableKeyboard(true)
    self.control:SetPropagateKeyboardInput(false)
    self:render()
    -- Never hold the keyboard for long.
    C_Timer.After(config.keyWait, function()
        if self.listening == token then self:cancel() end
    end)
end

function BuyKey:cancel()
    self.listening = nil
    self.control:EnableKeyboard(false)
    self:render()
end

function BuyKey:capture(key)
    if not self.listening then return end
    if key == "ESCAPE" or key == "LeftButton" then self:cancel(); return end
    local name = BuyKey.name(key)
    if name then self:choose(name) end
end

function BuyKey:choose(name)
    self.db.buyKey = name
    if name then self.db.buyKeyOn = true end
    self:cancel()
    self:update()
end

function BuyKey:render()
    self.control:SetFDECaption(self.listening and "Press a key..." or "Buy key: " .. (self:label() or "None"))
    self.control:SetFDEStyle((self.listening or self.bound) and "selected" or "normal")
    local key = self.db.buyKey
    self.switch:SetEnabled(key ~= nil)
    self.switch:SetAlpha(key and 1 or 0.45)
    self.switch:SetFDECaption(BuyKey.active(self.db) and "On" or "Off")
    self.switch:SetFDEStyle(BuyKey.active(self.db) and "start" or "normal")
end
