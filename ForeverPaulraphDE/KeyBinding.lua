local _, addon = ...
local config = addon.config
local KeyBinding = {}
KeyBinding.__index = KeyBinding
addon.KeyBinding = KeyBinding
local modifiers = {LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true, UNKNOWN = true}
local mouse = {MiddleButton = "BUTTON3"}

-- A key chosen by the player that clicks a button of the addon while wanted() is true. The key's normal action
-- returns afterwards, or when it is switched off. One press is one click.
-- spec: db, setting (db field of the key; setting .. "On" is its switch), label, target (the button), name (its global name), wanted.
function KeyBinding.new(spec)
    return setmetatable(spec, KeyBinding)
end

-- The binding name of a key or mouse button with the modifiers held, or nil when it cannot be used.
-- The left and right mouse buttons are needed for everything else.
function KeyBinding.name(key)
    key = mouse[key] or key:match("^Button%d+$") and key:upper() or key
    if modifiers[key] or key == "LeftButton" or key == "RightButton" then return end
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
end

-- The key while it is switched on.
function KeyBinding.active(db, setting)
    return db[setting .. "On"] and db[setting] or nil
end

function KeyBinding:caption()
    local key = self.db[self.setting]
    return key and (GetBindingText and GetBindingText(key) or key)
end

-- Bindings cannot change in combat, so this runs on every render and catches up afterwards.
function KeyBinding:update()
    local key = self.wanted() and KeyBinding.active(self.db, self.setting) or nil
    if key == self.bound or InCombatLockdown() then return end
    ClearOverrideBindings(self.target)
    self.bound = key
    if key then pcall(SetOverrideBindingClick, self.target, true, key, self.name, "LeftButton") end
end

-- Makes a button that asks for the key: click it, then press a key, or another mouse button while over it.
-- Escape or a left click cancels; a right click removes the key. switch turns the key on and off.
function KeyBinding:attach(control, switch)
    self.control, self.switch = control, switch
    switch:SetScript("OnClick", function()
        self.db[self.setting .. "On"] = not self.db[self.setting .. "On"]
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

function KeyBinding:listen()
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

function KeyBinding:cancel()
    self.listening = nil
    self.control:EnableKeyboard(false)
    self:render()
end

function KeyBinding:capture(key)
    if not self.listening then return end
    if key == "ESCAPE" or key == "LeftButton" then self:cancel(); return end
    local name = KeyBinding.name(key)
    if name then self:choose(name) end
end

function KeyBinding:choose(name)
    self.db[self.setting] = name
    if name then self.db[self.setting .. "On"] = true end
    self:cancel()
    self:update()
end

function KeyBinding:render()
    self.control:SetFDECaption(self.listening and "Press a key..." or self.label .. ": " .. (self:caption() or "None"))
    self.control:SetFDEStyle((self.listening or self.bound) and "selected" or "normal")
    local key, active = self.db[self.setting], KeyBinding.active(self.db, self.setting)
    self.switch:SetEnabled(key ~= nil)
    self.switch:SetAlpha(key and 1 or 0.45)
    self.switch:SetFDECaption(active and "On" or "Off")
    self.switch:SetFDEStyle(active and "start" or "normal")
end
