-- Facts about everything since the last saved snapshot.
--   nvim --clean -l .claude/skills/session-report/scripts/report.lua [--since "YYYY-MM-DD HH:MM"] [--from <snapshot folder>]
--   nvim --clean -l .claude/skills/session-report/scripts/report.lua --save    the next report starts after the last one
local here = arg[0]:gsub("\\", "/"):match("^(.*)/[^/]+$")
local data = dofile(here .. "/gamedata.lua")
local addon = data.modules()
local config, model, gold = addon.config, addon.model, data.gold
local store = ".scratch/session-report"
local pending = store .. "/pending"

-- Neovim's own print() drops line breaks after long lines.
local function print(line) io.write(line, "\n") end
local function read(path) local f = assert(io.open(path, "rb")); local s = f:read("*a"); f:close(); return s end
local function write(path, s) local f = assert(io.open(path, "wb")); f:write(s); f:close() end
local function clock(at) return os.date("%b %d %H:%M", at) end

local option = {}
for i = 1, #arg do
    if arg[i] == "--save" then option.save = true
    elseif arg[i] == "--since" or arg[i] == "--from" then option[arg[i]:sub(3)] = assert(arg[i + 1], arg[i] .. " needs a value") end
end

if option.save then
    assert(data.exists(pending .. "/addon.lua"), "Nothing to save: run the report first.")
    local target = store .. "/" .. os.date("%Y%m%d-%H%M%S", tonumber(read(pending .. "/at")))
    vim.fn.delete(target, "rf")
    assert(vim.uv.fs_rename(pending, target))
    print("Saved. The next report starts after " .. target:match("[^/]+$"))
    os.exit(0)
end

local files = data.find()
local db = model.initialize(data.load(files.addon).ForeverPaulraphDEDB)
local materials = addon.Materials.new(db)
local log = addon.DisenchantLog.new(db)
local at = data.modified(files.addon)

local reagents = {}
for _, reagent in ipairs(config.reagents) do reagents[reagent.id] = reagent.name end
local net = {}
for _, formula in ipairs(config.formulas) do net[formula.group .. formula.level] = model.net(formula, db) or 0 end
-- price is the scanned price, worth what the addon counts it as (Lesser Essence can count as a third of a Greater).
local price, worth = {}, {}
for id in pairs(reagents) do price[id], worth[id] = db.prices[id] and db.prices[id].price or 0, model.unitValue(db, id, 0) or 0 end
local keep = 1 - config.auctionFee

local forge = files.forge and data.load(files.forge)
local sales, bands = data.sales(forge, reagents), data.bands(forge)

-- Baseline -------------------------------------------------------------------------------------------------
local folder = option.from
if not folder and not option.since then
    local all = vim.fn.glob(store .. "/2*", false, true)
    table.sort(all)
    folder = all[#all]
end
local before, since = {}, 0
if folder then
    since = tonumber(read(folder .. "/at"))
    before.db = data.load(folder .. "/addon.lua").ForeverPaulraphDEDB
    if data.exists(folder .. "/disenchantry.lua") then before.de = data.load(folder .. "/disenchantry.lua").DisenchantryDB end
    if data.exists(folder .. "/sales.lua") then before.sales = data.load(folder .. "/sales.lua").sales end
    if data.exists(folder .. "/bands.lua") then before.bands = data.load(folder .. "/bands.lua").bands end
elseif option.since then
    local y, m, d, h, n = option.since:match("^(%d+)%-(%d+)%-(%d+)[ T]?(%d*):?(%d*)$")
    assert(y, "--since needs YYYY-MM-DD or YYYY-MM-DD HH:MM")
    since = os.time({year = y, month = m, day = d, hour = tonumber(h) or 0, min = tonumber(n) or 0})
end

print("PERIOD")
print("  from " .. (since > 0 and clock(since) or "the oldest saved session") .. " to " .. clock(at) .. " (when the game last saved, " .. math.floor((os.time() - at) / 60) .. " min ago)")
if folder and at <= since then
    print("  NO NEW DATA since the last report. The game saves on /reload or logout.")
    os.exit(0)
end
local priced = math.huge
for id in pairs(reagents) do priced = math.min(priced, db.prices[id] and db.prices[id].at or 0) end
-- The addon's own disenchant record links each result to its purchase. It is used when it covers the whole period.
local own = log.data.since <= since
print("  disenchants from: " .. (own and "the addon's own record" or "ForeverForge and Disenchantry, because the addon's own record starts " .. (log.data.since < os.time() - 60 and clock(log.data.since) or "with its next version")))
print("  prices: " .. (priced > 0 and "scanned " .. clock(priced) or "INCOMPLETE, values below are too low") .. "; Lesser Essence valued " .. (db.combineEssence and "as a third of a Greater" or "at its own price"))

-- Purchases ------------------------------------------------------------------------------------------------
-- By auction id, so late confirmations and continued sessions are counted exactly once.
local known = {}
for _, session in ipairs(before.db and before.db.nativeSessions or {}) do
    for _, entry in ipairs(session.purchases or {}) do if entry.id then known[entry.id] = true end end
end
local results = {}
for _, session in ipairs(log.data.sessions) do
    for _, entry in ipairs(session.entries) do if entry.auction and not entry.unread then results[entry.auction] = entry end end
end
local isNew = {}
local items, total = {}, {count = 0, cost = 0, predicted = 0, now = 0}
local function item(id, name)
    items[id] = items[id] or {id = id, name = name, bought = 0, cost = 0, predicted = 0, now = 0, done = 0, value = 0, expected = 0}
    return items[id]
end

print("\nSESSIONS (oldest first)")
for i = #db.nativeSessions, 1, -1 do
    local session, count, cost, revenue = db.nativeSessions[i], 0, 0, 0
    for _, entry in ipairs(session.purchases) do
        if not known[entry.id] and (before.db or (entry.at or 0) >= since) then
            local tier = entry.group .. model.entryBand(entry)
            local row = item(type(entry.key) == "table" and entry.key.itemID or entry.name, entry.name)
            row.tier = tier
            isNew[entry.id] = true
            local result = own and results[entry.id]
            if result then row.matched, row.got = (row.matched or 0) + 1, (row.got or 0) + log:value(result.materials) end
            row.bought, row.cost, row.predicted, row.now = row.bought + 1, row.cost + entry.cost, row.predicted + entry.revenue, row.now + net[tier]
            count, cost, revenue = count + 1, cost + entry.cost, revenue + entry.revenue
        end
    end
    total.count, total.cost, total.predicted = total.count + count, total.cost + cost, total.predicted + revenue
    if count > 0 or session.started >= since or (session.ended or at) >= since then
        local failed, pendingCost = 0, 0
        for _, entry in ipairs(session.failed or {}) do if (entry.requestedAt or 0) >= since then failed = failed + 1 end end
        for _, entry in ipairs(session.pending) do pendingCost = pendingCost + entry.cost end
        print(string.format("  %s-%s  bought %d for %s, predicted profit %s, failed purchases %d, budget %s%s", clock(session.started),
            session.ended and os.date("%H:%M", session.ended) or "open", count, gold(cost), gold(revenue - cost), failed, gold(session.budget),
            pendingCost > 0 and string.format(", UNCONFIRMED %d for %s", #session.pending, gold(pendingCost)) or ""))
    end
end

-- Disenchants ----------------------------------------------------------------------------------------------
local de = files.disenchantry and data.load(files.disenchantry).DisenchantryDB
local measured = own or de and before.de
local gained, recorded, counted, recordedValue, gainedValue = {}, 0, 0, 0, 0
local carried, extraOwn, unread, bare = {count = 0, cost = 0, value = 0}, {count = 0, value = 0, names = {}}, 0, 0
if own then
    for _, session in ipairs(log.data.sessions) do
        for _, entry in ipairs(session.entries) do
            if entry.at > since then
                local value = log:value(entry.materials)
                if not entry.salvager then bare = bare + 1 end
                if entry.unread then
                    unread = unread + 1
                else
                    counted, gainedValue = counted + 1, gainedValue + value
                    for id, amount in pairs(entry.materials) do gained[id] = (gained[id] or 0) + amount end
                    if entry.id then
                        recorded, recordedValue = recorded + 1, recordedValue + value
                        if not entry.auction then
                            extraOwn.count, extraOwn.value = extraOwn.count + 1, extraOwn.value + value
                            extraOwn.names[entry.name] = (extraOwn.names[entry.name] or 0) + 1
                        elseif not isNew[entry.auction] then
                            carried.count, carried.cost, carried.value = carried.count + 1, carried.cost + entry.cost, carried.value + value
                        end
                    end
                end
            end
        end
    end
elseif measured then
    local function samples(source) return source.disenchantSamples or {} end
    local names = {}
    for id, character in pairs(de.statistics and de.statistics.characters or {}) do
        local old = before.de.statistics and before.de.statistics.characters[id]
        old = old and old.total or {count = 0, materials = {}}
        counted = counted + character.total.count - old.count
        for reagent, amount in pairs(character.total.materials) do gained[reagent] = (gained[reagent] or 0) + amount - (old.materials[reagent] or 0) end
        for link in pairs(character.total.items) do
            local key, name = link:match("item:(%d+)"), link:match("%[(.-)%]")
            if key then names[tonumber(key)] = name end
        end
    end
    for key, sample in pairs(samples(de)) do
        local old = samples(before.de)[key] or {count = 0, materials = {}}
        local count = sample.count - old.count
        local id, quality, level, class = key:match("^[^:]+:[^:]+:(%d+):(%d+):(%d+):(%d+)")
        id, level = tonumber(id), tonumber(level)
        if id and count > 0 then
            local group = class == "2" and "Weapons" or "Armor"
            local band = quality == "2" and level > 50 and level <= 65 and model.band(model.disenchantLevel(level))
            local row = item(id, names[id] or "item " .. id)
            row.tier = row.tier or band and group .. band
            row.done, recorded = row.done + count, recorded + count
            row.expected = row.expected + (band and net[group .. band] or 0) * count
            for reagent, amounts in pairs(sample.materials) do
                local value = (worth[reagent] or 0) * keep * (amounts.total - (old.materials[reagent] and old.materials[reagent].total or 0))
                row.value, recordedValue = row.value + value, recordedValue + value
            end
        end
    end
end

if not own then
    for reagent, amount in pairs(gained) do gainedValue = gainedValue + (worth[reagent] or 0) * keep * amount end
end

-- Result: bought items with their measured materials, the rest at their average value -----------------------
local list, tiers, luck, extra = {}, {}, 0, {count = extraOwn.count, value = extraOwn.value}
for name, count in pairs(extraOwn.names) do extra[#extra + 1] = count .. "x " .. name end
local usedCount, usedCost, usedValue, leftCount, leftCost, leftValue = 0, 0, 0, 0, 0, 0
for _, row in pairs(items) do
    local used = own and (row.matched or 0) or math.min(row.bought, row.done)
    local left = row.bought - used
    if not own and row.done > used then
        extra.count, extra.value = extra.count + row.done - used, extra.value + row.value * (row.done - used) / row.done
        extra[#extra + 1] = (row.done - used) .. "x " .. row.name
    end
    if row.bought > 0 then
        local each, average = row.cost / row.bought, row.now / row.bought
        local got = own and (row.got or 0) or used > 0 and row.value * used / row.done or 0
        row.used, row.result = used, got + average * left - row.cost
        row.luck = got - average * used
        usedCount, usedCost, usedValue = usedCount + used, usedCost + each * used, usedValue + got
        leftCount, leftCost, leftValue = leftCount + left, leftCost + each * left, leftValue + average * left
        total.now, luck = total.now + row.now, luck + row.luck
        list[#list + 1] = row
        local tier = tiers[row.tier] or {bought = 0, cost = 0, predicted = 0, used = 0, got = 0, average = 0, result = 0}
        tiers[row.tier] = tier
        tier.bought, tier.cost, tier.predicted, tier.used, tier.got, tier.average, tier.result = tier.bought + row.bought, tier.cost + row.cost,
            tier.predicted + row.predicted, tier.used + used, tier.got + got, tier.average + average * used, tier.result + row.result
    end
end

-- ForeverForge knows the tier of every disenchant, so with its counts the profit needs no guessing.
local exact = not own and bands and before.bands
if exact then
    usedCount, usedCost, usedValue, leftCount, leftCost, leftValue, luck = 0, 0, 0, 0, 0, 0, 0
    extra = {count = 0, value = 0}
    for _, formula in ipairs(config.formulas) do
        local key = formula.group .. formula.level
        local tier, count, value = tiers[key], 0, 0
        for kind, now in pairs(bands[key] or {}) do
            local old = before.bands[key] and before.bands[key][kind] or {count = 0, materials = {}}
            count = count + now.count - old.count
            for id, amounts in pairs(now.materials) do value = value + (worth[id] or 0) * keep * (amounts.sum - (old.materials[id] and old.materials[id].sum or 0)) end
        end
        local bought = tier and tier.bought or 0
        local used = math.min(bought, count)
        if count > used then
            extra.count, extra.value = extra.count + count - used, extra.value + value * (count - used) / count
            extra[#extra + 1] = (count - used) .. "x " .. key
        end
        if tier then
            local got, average = used > 0 and value * used / count or 0, net[key]
            tier.used, tier.got, tier.average = used, got, average * used
            tier.result = got + average * (bought - used) - tier.cost
            local each = tier.cost / bought
            usedCount, usedCost, usedValue = usedCount + used, usedCost + each * used, usedValue + got
            leftCount, leftCost, leftValue = leftCount + bought - used, leftCost + each * (bought - used), leftValue + average * (bought - used)
            luck = luck + got - average * used
        end
    end
end

-- Without them, disenchants whose item was not recorded: bought items without a result come first. Leaving them out would
-- bias the profit, because their materials are known from the totals.
local lostCount, lostValue = math.max(0, counted - recorded), math.max(0, gainedValue - recordedValue)
local unknown = exact and 0 or math.min(leftCount, lostCount)
local unknownCost, unknownValue, unknownAverage = 0, 0, 0
if unknown > 0 then
    unknownCost, unknownAverage, unknownValue = leftCost * unknown / leftCount, leftValue * unknown / leftCount, lostValue * unknown / lostCount
    leftCount, leftCost, leftValue = leftCount - unknown, leftCost - unknownCost, leftValue - unknownAverage
    luck = luck + unknownValue - unknownAverage
end
if not exact and lostCount > unknown then
    extra.count, extra.value = extra.count + lostCount - unknown, extra.value + lostValue * (lostCount - unknown) / lostCount
    extra[#extra + 1] = (lostCount - unknown) .. "x unknown item"
end

print("\nMONEY (after the 5% cut, at the last scanned prices)")
print(string.format("  bought %d items for %s", total.count, gold(total.cost)))
if measured or exact then
    print(string.format("  disenchanted %d of them: cost %s, materials worth %s, result %s", usedCount, gold(usedCost), gold(usedValue), gold(usedValue - usedCost)))
    if unknown > 0 then print(string.format("  probably disenchanted, item not recorded %d: cost %s, share of the unassigned materials %s, result %s", unknown, gold(unknownCost), gold(unknownValue), gold(unknownValue - unknownCost))) end
    print(string.format("  not disenchanted yet %d: cost %s, average value %s, estimate %s", leftCount, gold(leftCost), gold(leftValue), gold(leftValue - leftCost)))
else
    print("  NO MEASURED RESULTS: disenchant data is missing now or at the start of the period. Values are averages.")
end
print(string.format("  profit: %s%s", gold(total.now + luck - total.cost), total.cost > 0 and string.format(" (%.1f%% of the cost)", 100 * (total.now + luck - total.cost) / total.cost) or ""))
print(string.format("  = predicted when buying %s, reagent prices since then %s, disenchant luck %s", gold(total.predicted - total.cost), gold(total.now - total.predicted), gold(luck)))

local function sorted(source, compare) local keys = {} for key in pairs(source) do keys[#keys + 1] = key end table.sort(keys, compare) return keys end
if measured or exact then
    print("\nDISENCHANTS")
    print(string.format("  %d in total, item known for %d%s", counted, recorded, recorded < counted and " (" .. (exact and "ITEMS uses" or "TIERS and ITEMS use") .. " the average for the rest, so it does not add up to the profit)" or ""))
    if carried.count > 0 then print(string.format("  bought before this period, left out of the profit (the last report counted them at average value): %d, cost %s, materials worth %s", carried.count, gold(carried.cost), gold(carried.value))) end
    if unread > 0 then print("  loot could not be read for " .. unread .. ": counted as not disenchanted, at average value") end
    if bare > 0 then print("  WITHOUT THE SALVAGER: " .. bare .. ". They give less than the average, which looks like bad luck") end
    if extra.count > 0 then print(string.format("  not from these purchases (crafted, looted or bought earlier), left out of the profit: %d worth %s: %s", extra.count, gold(extra.value), table.concat(extra, ", "))) end
end
print("\nTIERS                bought   cost       result     disenchanted   got / average")
for _, key in ipairs(sorted(tiers)) do
    local tier = tiers[key]
    print(string.format("  %-19s %4d   %-10s %-10s %4d           %s", key, tier.bought, gold(tier.cost), gold(tier.result), tier.used,
        tier.used > 0 and string.format("%s / %s (%.0f%%)", gold(tier.got), gold(tier.average), 100 * tier.got / tier.average) or "-"))
end

table.sort(list, function(a, b) return a.result > b.result end)
print("\nITEMS (best to worst; result = predicted profit + price change + luck)")
for _, row in ipairs(list) do
    print(string.format("  %-9s %3dx %-42s %-15s avg cost %s, predicted %s, prices %s, luck %s%s", gold(row.result), row.bought, row.name, row.tier, gold(row.cost / row.bought),
        gold(row.predicted - row.cost), gold(row.now - row.predicted), gold(row.luck), row.used < row.bought and string.format(", %d without a recorded result", row.bought - row.used) or ""))
end

-- Disenchant sessions --------------------------------------------------------------------------------------
print("\nDISENCHANT SESSIONS (oldest first; profit covers bought items only, got / average only items with the Salvager)")
local shown = 0
for i = #log.data.sessions, 1, -1 do
    local session = log.data.sessions[i]
    if session.ended > since then
        shown = shown + 1
        local sum, counts = log:summary(session), {}
        for _, key in ipairs(sorted(session.counts)) do counts[#counts + 1] = session.counts[key] .. " " .. key end
        print(string.format("  %s  %.0f min, %d disenchanted, %d bought for %s, all materials worth %s%s, profit %s%s%s%s%s", clock(session.started), sum.minutes, sum.count, sum.bought, gold(sum.cost),
            gold(sum.worth), sum.complete and "" or " + unpriced", gold(sum.profit), sum.average > 0 and string.format(", got / average %.0f%%", 100 * sum.got / sum.average) or "",
            sum.withoutSalvager > 0 and ", " .. sum.withoutSalvager .. " WITHOUT SALVAGER" or "", sum.unread > 0 and ", " .. sum.unread .. " unread" or "", #counts > 0 and " (" .. table.concat(counts, ", ") .. ")" or ""))
    end
end
if shown == 0 then print("  none recorded by the addon") end

-- Reagents -------------------------------------------------------------------------------------------------
local first
for i = #(db.sniperLog or {}), 1, -1 do
    for _, sample in ipairs(db.sniperLog[i].samples or {}) do if not first and sample.at >= since then first = sample.prices end end
end
local rows = {}
for id, name in pairs(reagents) do
    local old = before.db and before.db.prices[id] and before.db.prices[id].price or first and first[id]
    local row = {id = id, name = name, old = old, change = old and old > 0 and price[id] / old - 1 or 0, gained = gained[id] or 0}
    if sales and before.sales then
        local now, was = sales[id] or {units = 0, gross = 0}, before.sales[id] or {units = 0, gross = 0}
        row.units, row.gross = now.units - was.units, now.gross - was.gross
    end
    rows[#rows + 1] = row
end
table.sort(rows, function(a, b) return math.abs(a.change) > math.abs(b.change) end)
print("\nREAGENTS (biggest price change first; all disenchants of the period, and all sales on the account)")
local soldGross = 0
for _, row in ipairs(rows) do
    local advice = materials:advice(row.id)
    soldGross = soldGross + (row.gross or 0)
    print(string.format("  %-23s %s -> %s (%+.1f%%), %s, usual %s | gained %d worth %s%s", row.name, row.old and gold(row.old) or "?", gold(price[row.id]), row.change * 100,
        advice.state, advice.usual and gold(advice.usual) or "?", row.gained, gold(row.gained * worth[row.id] * keep),
        row.units and string.format(" | sold %d for %s after the cut%s", row.units, gold(row.gross * keep), row.units > 0 and ", " .. gold(row.gross / row.units) .. " each" or "") or ""))
end
if sales and before.sales then print("  sales received after the cut: " .. gold(soldGross * keep))
else
    print("  sales totals: unknown for this period (no ForeverForge totals at its start)")
    local character = files.forgeCharacter and data.load(files.forgeCharacter).ForeverForgeAuctionCharDB
    local units, gross, oldest = 0, 0, math.huge
    for _, sale in ipairs(character and character.sold or {}) do
        oldest = math.min(oldest, sale.at)
        if reagents[sale.itemID] and sale.at >= since then units, gross = units + sale.qty, gross + sale.qty * sale.unit end
    end
    if oldest < math.huge then print(string.format("  from this character's last 50 sale notices%s: %d reagents for %s after the cut", oldest > since and " (INCOMPLETE, they start " .. clock(oldest) .. ")" or "", units, gold(gross * keep))) end
end

-- Sniper runs ----------------------------------------------------------------------------------------------
print("\nSNIPER RUNS (oldest first)")
local results, missed, minutes, offers, runs = {}, {}, 0, 0, 0
for i = #(db.sniperLog or {}), 1, -1 do
    local log = db.sniperLog[i]
    if log.started >= since then
        runs = runs + 1
        local length, outcome = ((log.ended or at) - log.started) / 60, {}
        minutes = minutes + length
        for _, offer in ipairs(log.offers or {}) do
            offers = offers + 1
            local result = offer.result or "no outcome"
            results[result], outcome[result] = (results[result] or 0) + 1, (outcome[result] or 0) + 1
            if result == "missed" then
                local key = offer.name .. " at " .. gold(offer.cost)
                missed[key] = (missed[key] or 0) + 1
            end
        end
        local text = {}
        for _, key in ipairs(sorted(outcome)) do text[#text + 1] = outcome[key] .. " " .. key end
        print(string.format("  %s  %.0f min, %d rounds, ended by %s: %s", clock(log.started), length, log.counts and log.counts.sweeps or 0, tostring(log.reason), #text > 0 and table.concat(text, ", ") or "no offers"))
    end
end
local text = {}
for _, key in ipairs(sorted(results)) do text[#text + 1] = results[key] .. " " .. key end
print(string.format("  total: %.0f min searching, %d offers: %s", minutes, offers, table.concat(text, ", ")))
for _, key in ipairs(sorted(missed, function(a, b) return missed[a] > missed[b] end)) do print("  missed " .. missed[key] .. "x " .. key) end
if runs == #(db.sniperLog or {}) and runs >= 20 then print("  INCOMPLETE: only the last 20 runs are kept, earlier ones of this period are gone.") end

-- Keep what this report covered, so --save cannot skip data the game wrote since.
vim.fn.delete(pending, "rf")
vim.fn.mkdir(pending, "p")
write(pending .. "/addon.lua", read(files.addon))
if files.disenchantry then write(pending .. "/disenchantry.lua", read(files.disenchantry)) end
if sales then
    local out = {"sales = {"}
    for id, sale in pairs(sales) do out[#out + 1] = string.format("[%d] = {units = %d, gross = %d},", id, sale.units, sale.gross) end
    write(pending .. "/sales.lua", table.concat(out, "\n") .. "\n}\n")
end
if bands then
    local out = {"bands = {"}
    for tier, kinds in pairs(bands) do
        out[#out + 1] = string.format("[%q] = {", tier)
        for kind, band in pairs(kinds) do
            local amounts = {}
            for id, x in pairs(band.materials) do amounts[#amounts + 1] = string.format("[%d] = {hits = %d, sum = %d}", id, x.hits, x.sum) end
            out[#out + 1] = string.format("%s = {count = %d, materials = {%s}},", kind, band.count, table.concat(amounts, ", "))
        end
        out[#out + 1] = "},"
    end
    write(pending .. "/bands.lua", table.concat(out, "\n") .. "\n}\n")
end
write(pending .. "/at", tostring(at))
