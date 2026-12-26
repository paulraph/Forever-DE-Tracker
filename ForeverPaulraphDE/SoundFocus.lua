local _, addon = ...
local config = addon.config
local Focus = {}
Focus.__index = Focus
addon.SoundFocus = Focus

-- While the Sniper runs, keeps the game audible in the background. With a level chosen, also mutes music and ambience and raises the volume. db.soundBefore keeps the player's own
-- values until they are restored, so a session that ended without restoring is repaired at the next login.
function Focus.new(db)
    local self = setmetatable({db = db}, Focus)
    self:restore()
    return self
end

local function read(name)
    local ok, value = pcall(GetCVar, name)
    return ok and tonumber(value) or nil
end

function Focus:apply()
    self:restore()
    local level = self.db.soundFocus
    if level == 0 and not self.active or not GetCVar or not SetCVar then return end
    local wanted = {}
    if level > 0 then
        local master = read("Sound_MasterVolume")
        wanted = {
            Sound_EnableMusic = 0,
            Sound_EnableAmbience = 0,
            Sound_EnableSFX = 1,
            Sound_SFXVolume = 1,
            -- Never quieter than the player's own volume.
            Sound_MasterVolume = master and math.max(master, level),
        }
    end
    if self.active then wanted.Sound_EnableSoundWhenGameIsInBG = 1 end
    local before = {}
    self.db.soundBefore = before
    for name, value in pairs(wanted) do
        local current = read(name)
        if current and current ~= value then
            before[name] = {was = current, set = value}
            pcall(SetCVar, name, tostring(value))
        end
    end
end

-- Leaves alone what the player changed in the meantime.
function Focus:restore()
    local before = self.db.soundBefore
    self.db.soundBefore = nil
    if type(before) ~= "table" or not GetCVar or not SetCVar then return end
    for name, value in pairs(before) do
        if type(value) == "table" and tonumber(value.was) and tonumber(value.set) then
            local current = read(name)
            if current and math.abs(current - value.set) < 0.005 then pcall(SetCVar, name, tostring(value.was)) end
        end
    end
end

-- Selects the next level. active keeps it applied; otherwise it is only applied briefly as a preview.
function Focus:next(active)
    local levels, position = config.soundFocusLevels, 1
    for index, level in ipairs(levels) do if level == self.db.soundFocus then position = index end end
    self.db.soundFocus = levels[position % #levels + 1]
    self:apply()
    self.preview = (self.preview or 0) + 1
    if active or self.db.soundFocus == 0 then return end
    local preview = self.preview
    C_Timer.After(config.soundPreview, function()
        if self.preview == preview then self:restore() end
    end)
end

-- For the length of a Sniper session. Also ends a running preview, so its timer cannot restore too early.
function Focus:start()
    self.preview = (self.preview or 0) + 1
    self.active = true
    self:apply()
end

function Focus:stop()
    self.active = false
    self:restore()
end
