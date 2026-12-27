local _, addon = ...
local integration = {}
addon.foreverForge = integration

local supportedVersion = "2.16.2"
local marker = "foreverPaulraphDEManagedTarget"

function integration.detect()
    local api = ForeverForgeAuction
    if type(api) ~= "table" then return nil end
    local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    if not metadata or metadata("ForeverForge_Auction", "Version") ~= supportedVersion then
        return nil
    end
    if type(api.Sniper) ~= "table" or type(api.Sniper.State) ~= "function"
        or type(api.Sniper.ForgetDef) ~= "function" or type(api.Sniper.ActiveTile) ~= "function"
        or type(api.Fire) ~= "function" or type(api.PurchaseChain) ~= "function"
        or type(api.SniperUI) ~= "table" or type(api.SniperUI.MAX_TARGETS) ~= "number" then
        return nil
    end
    return api
end

-- Works with any ForeverForge version: only the export changes its data and needs the exact version.
-- These signals were checked in 2.16.2 and 2.17.11. An error counts as busy.
-- The second result says what ForeverForge is doing.
local function foreverForgeBusy()
    local api = ForeverForgeAuction
    local sniper = type(api) == "table" and api.Sniper
    if type(sniper) ~= "table" then
        return false
    end
    if sniper.running then
        return true, "its sniper is running"
    end
    if type(sniper.ActiveTile) == "function" then
        local ok, tile = pcall(sniper.ActiveTile)
        if not ok or tile then return true, "it is repeating a search" end
    end
    if type(api.PurchaseChain) == "function" then
        local ok, busy = pcall(api.PurchaseChain)
        if not ok or busy then return true, "it is making a purchase" end
    end
    return false
end

-- Paulraph's addons each register a function that says whether they are using the Auction House:
-- ForeverPaulraphAuction[addon name]() -> busy, reason. An error counts as busy.
local own = "ForeverPaulraphDE"

function integration.register(check)
    ForeverPaulraphAuction = type(ForeverPaulraphAuction) == "table" and ForeverPaulraphAuction or {}
    ForeverPaulraphAuction[own] = check
end

-- Whether another addon is using the Auction House, what it is doing, and its name.
function integration.busy()
    local busy, reason = foreverForgeBusy()
    if busy then return true, reason, "ForeverForge" end
    for name, check in pairs(type(ForeverPaulraphAuction) == "table" and ForeverPaulraphAuction or {}) do
        if name ~= own and type(check) == "function" then
            local ok, active, doing = pcall(check)
            if not ok or active then
                return true, "it is " .. (ok and doing or "using the Auction House"), name == "ForeverPaulraphCooking" and "Forever Paulraph Cooking" or tostring(name)
            end
        end
    end
    return false
end

-- Daily price averages from ForeverForge's own scans: [day] = {sum, count}. Read-only, so it
-- checks the shape of the data instead of the version; anything unexpected gives an empty table.
function integration.dailyPrices(id)
    local ok, result = pcall(function()
        local found = {}
        local days = ForeverForgeAuction.Market.Book().days[tostring(id)]
        for day, values in pairs(days) do
            local own = values[7] and not values[8]
            if own and type(day) == "number" and type(values[3]) == "number" and type(values[4]) == "number" then
                found[day] = {sum = values[3], count = values[4]}
            end
        end
        return found
    end)
    return ok and result or {}
end

local function categoryPath(classID)
    local match
    for index, category in ipairs(AuctionCategories or {}) do
        local filters = category.filters
        if type(filters) == "table" and #filters > 0 then
            local valid = true
            for _, filter in ipairs(filters) do
                if type(filter) ~= "table" or filter.classID ~= classID then
                    valid = false
                    break
                end
            end
            if valid then
                if match then return nil end
                match = tostring(index)
            end
        end
    end
    return match
end

function integration.targetCounts()
    local api = integration.detect()
    if not api then return nil end
    local ok, state = pcall(api.Sniper.State)
    if not ok or type(state) ~= "table" or type(state.targets) ~= "table" then
        return nil
    end
    local managed = 0
    for _, target in ipairs(state.targets) do
        if type(target) == "table" and target[marker] ~= nil then
            managed = managed + 1
        end
    end
    return managed, #state.targets, api.SniperUI.MAX_TARGETS
end

function integration.sync(scanner, budgetGold, experimental)
    local api = integration.detect()
    if not api then return nil, "Unsupported ForeverForge version" end
    if integration.busy() then return nil, "Stop ForeverForge Sniper first" end
    if select(2, scanner:getStatus()) then return nil, "Stop the Forever Paulraph DE scan first" end
    if not budgetGold or budgetGold ~= math.floor(budgetGold) or budgetGold < 1 or budgetGold > 10000 then
        return nil, "Enter a budget of 1–10000 gold per target"
    end
    local classes = Enum and Enum.ItemClass or {}
    local paths = { Armor = categoryPath(classes.Armor or 4), Weapons = categoryPath(classes.Weapon or 2) }
    if not paths.Armor or not paths.Weapons or paths.Armor == paths.Weapons then
        return nil, "Could not resolve equipment categories"
    end
    local rarity = ((Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.PoorQuality) or 6) + 2
    local targets = {}
    local known = {}
    local now = time()
    for _, formula in ipairs(addon.config.formulas) do
        local key = formula.group .. ":" .. formula.level
        known[key] = true
        if not formula.provisional or experimental then
            local price, state = scanner:getThreshold(formula, now)
            -- An unprofitable tier gets no target; its previous managed target is removed below.
            if state ~= "unprofitable" then
                if state ~= "ready" or not price or price ~= price or price == math.huge or price < 1 then
                    return nil, formula.group .. " " .. formula.level .. ": refresh prices (" .. state .. ")"
                end
                local lower, upper = formula.level:match("^(%d+).-(%d+)$")
                if not lower or not upper then return nil, "Invalid level range" end
                local cap = math.floor(price)
                local target = { catPath = paths[formula.group], qualities = {[rarity] = true},
                    minLevel = tonumber(lower), maxLevel = tonumber(upper), maxPrice = cap,
                    maxAvg = cap, spendCap = budgetGold * 10000, on = false }
                target[marker] = key
                targets[#targets + 1] = target
            end
        end
    end
    local sniper = api.Sniper
    local ok, state = pcall(sniper.State)
    if not ok or type(state) ~= "table" or type(state.targets) ~= "table" then
        return nil, "Cannot read ForeverForge targets"
    end
    local list = state.targets
    local existing, seen = {}, {}
    for index, target in ipairs(list) do
        if type(target) ~= "table" then return nil, "Unexpected target format" end
        local key = target[marker]
        if key ~= nil then
            if not known[key] or seen[key] then return nil, "Ambiguous managed targets; review in ForeverForge" end
            seen[key] = true
            existing[#existing + 1] = index
        end
    end
    if #list - #existing + #targets > api.SniperUI.MAX_TARGETS then
        return nil, "Not enough free ForeverForge target slots"
    end
    for _, index in ipairs(existing) do
        local cleared = pcall(sniper.ForgetDef, list[index])
        if not cleared then return nil, "Could not reset managed target state" end
    end
    for index = #existing, 1, -1 do table.remove(list, existing[index]) end
    for _, target in ipairs(targets) do list[#list + 1] = target end
    local notified = pcall(api.Fire, api, "SNIPER_CHANGED")
    return #targets, notified and string.format("%d targets saved (unchecked). Open ForeverForge Auction > Sniper > Targets.", #targets) or "Targets saved; reopen ForeverForge to refresh."
end
