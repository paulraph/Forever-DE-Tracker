-- Finds and reads the game's saved data. Run from the repository root with: nvim --clean -l <script>
local M = {}
time = os.time

function M.load(path)
    local chunk = assert(loadfile(path))
    local env = {}
    setfenv(chunk, env)
    chunk()
    return env
end

function M.exists(path) return path and vim.uv.fs_stat(path) ~= nil end
function M.modified(path) return vim.uv.fs_stat(path).mtime.sec end

-- The newest character file of the addon, and the account-wide files that belong to it.
-- FDE_GAME overrides the game folder.
function M.find()
    local roots = {vim.env.FDE_GAME, "C:/Program Files (x86)/World of Warcraft/_forever_", "C:/Program Files/World of Warcraft/_forever_", "/Applications/World of Warcraft/_forever_"}
    local addon, newest
    for _, root in pairs(roots) do
        for _, path in ipairs(vim.fn.glob(root .. "/WTF/Account/*/*/*/SavedVariables/ForeverPaulraphDE.lua", false, true)) do
            local at = M.modified(path)
            if not newest or at > newest then addon, newest = path:gsub("\\", "/"), at end
        end
    end
    assert(addon, "ForeverPaulraphDE.lua not found. Set FDE_GAME to the _forever_ folder.")
    local character = addon:match("^(.*)/[^/]+$")
    local account = character:match("^(.*)/[^/]+/[^/]+/SavedVariables$") .. "/SavedVariables"
    local function optional(path) return M.exists(path) and path or nil end
    return {
        addon = addon,
        disenchantry = optional(account .. "/Disenchantry.lua"),
        forge = optional(account .. "/ForeverForge_Auction.lua"),
        forgeCharacter = optional(character .. "/ForeverForge_Auction.lua"),
    }
end

-- The addon's own pricing modules, so this math cannot drift from the game.
function M.modules()
    local addon = {}
    for _, name in ipairs({"Config", "Model", "Materials", "DisenchantLog"}) do
        assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"), "run this from the repository root")("ForeverPaulraphDE", addon)
    end
    return addon
end

-- Units sold and gross copper received per reagent, as lifetime totals (ForeverForge PostLog format 1).
function M.sales(forge, ids)
    local result = {}
    local history = forge and forge.ForeverForgeAuctionDB and forge.ForeverForgeAuctionDB.postHist
    if type(history) ~= "table" then return nil end
    for _, book in pairs(history) do
        if type(book) == "table" then
            for id in pairs(ids) do
                -- Keys are item ids, stored as text or as numbers.
                local text = book[id] or book[tostring(id)]
                local units, gross = tostring(text):match("^1;[^;]*;%d+,(%d+),[^;]*;(%d+),")
                if units then
                    local total = result[id] or {units = 0, gross = 0}
                    total.units, total.gross = total.units + tonumber(units), total.gross + tonumber(gross)
                    result[id] = total
                end
            end
        end
    end
    return result
end

-- ForeverForge's lifetime disenchants of uncommon items: [tier][with or without the Salvager] = {count, materials}.
-- It records every disenchant, but by item level band, not by item.
local levels = {["55"] = "46–50", ["60"] = "51–55", ["999"] = "56–60"}
function M.bands(forge)
    local learned = forge and forge.ForeverForgeAuctionDB and forge.ForeverForgeAuctionDB.deLearn2
    if type(learned) ~= "table" then return nil end
    local result = {}
    for key, band in pairs(learned) do
        local group, level, salvager = key:match("^2:([aw]):(%d+)(:?s?)$")
        if group and levels[level] then
            local tier = (group == "w" and "Weapons" or "Armor") .. levels[level]
            local materials = {}
            for id, amounts in pairs(band.r or {}) do materials[tonumber(id)] = {hits = amounts.hits, sum = amounts.sum} end
            result[tier] = result[tier] or {}
            result[tier][salvager == ":s" and "salvager" or "normal"] = {count = band.n or 0, materials = materials}
        end
    end
    return result
end

-- The same shape from the addon's own record (db.disenchant.tiers), which includes results taken over from Disenchantry.
function M.ownBands(db)
    local result
    for tier, kinds in pairs(db.disenchant and db.disenchant.tiers or {}) do
        for kind, sample in pairs(kinds) do
            local materials = {}
            for id, amounts in pairs(sample.materials) do materials[id] = {hits = amounts.hits, sum = amounts.total} end
            result = result or {}
            result[tier] = result[tier] or {}
            result[tier][kind] = {count = sample.count, materials = materials}
        end
    end
    return result
end

function M.gold(copper)
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    return string.format("%s%dg %02ds", sign, math.floor(copper / 10000), math.floor(copper / 100) % 100)
end

return M
