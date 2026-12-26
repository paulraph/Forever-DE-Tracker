local _, addon = ...
local Button = {}
Button.__index = Button
addon.DisenchantButton = Button
local settings = addon.config.disenchant
local buttonName = "ForeverPaulraphDEDisenchantButton"

-- The invisible secure button that casts Disenchant on one item when the player clicks it or presses the disenchant key.
-- It lies over place, a region of the addon window, but is not part of the window: a secure button inside it would stop the
-- window from being closed in combat. It can only change outside combat.
function Button.new(place, disenchanter)
    local self = setmetatable({place = place, disenchanter = disenchanter, name = buttonName}, Button)
    local frame = CreateFrame("Button", buttonName, UIParent, "SecureActionButtonTemplate")
    self.frame = frame
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    frame:SetScript("PreClick", function()
        -- Emptying the button here stops this click from casting. It is filled again on the next render.
        if not InCombatLockdown() and not (self.item and disenchanter:click(self.item)) then self:arm(nil) end
    end)
    frame:SetScript("OnEnter", function()
        if not self.item then return end
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(self.item.bag, self.item.slot)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return self
end

function Button:arm(item)
    if self.item == item then return end
    self.item = item
    local frame, spell = self.frame, item and (C_Spell and C_Spell.GetSpellName or GetSpellInfo)(settings.spell)
    if not spell then
        self.item = nil
        frame:SetAttribute("type", nil)
        return
    end
    -- The game only acts on the press or on the release, depending on this setting.
    frame:RegisterForClicks(GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
    frame:SetAttribute("spell", spell)
    frame:SetAttribute("target-item", item.bag .. " " .. item.slot)
    frame:SetAttribute("target-bag", item.bag)
    frame:SetAttribute("target-slot", item.slot)
    frame:SetAttribute("type", "spell")
end

-- Shows the button over its place while visible is true, ready to disenchant item.
function Button:update(item, visible)
    if InCombatLockdown() then return end
    local frame, place = self.frame, self.place
    local left, bottom = place:GetLeft(), place:GetBottom()
    if not visible or not left or not bottom then
        self.shown = false
        self:arm(nil)
        frame:Hide()
        return
    end
    self:arm(item)
    local scale, width, height = place:GetEffectiveScale() / UIParent:GetEffectiveScale(), place:GetWidth(), place:GetHeight()
    local position = table.concat({left, bottom, scale, width, height}, ":")
    if position ~= self.position then
        self.position = position
        frame:SetScale(scale)
        frame:SetSize(width, height)
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    end
    frame:SetFrameLevel(place:GetFrameLevel() + 20)
    self.shown = true
    frame:Show()
end
