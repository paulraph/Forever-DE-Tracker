-- What the Sniper's own logs say about its logic: settings, searches, prices against caps, offers, yields, errors.
--   nvim --clean -l .claude/skills/improve-sniper/scripts/evidence.lua [runs, default 10]
local here = arg[0]:gsub("\\", "/"):match("^(.*)/[^/]+$")
local data = dofile(here .. "/../../session-report/scripts/gamedata.lua")
local addon = data.modules()
local config, model, gold = addon.config, addon.model, data.gold
local files = data.find()
local db = model.initialize(data.load(files.addon).ForeverPaulraphDEDB)
local at = data.modified(files.addon)
local limit = tonumber(arg[1]) or 10
local function say(...) io.write(string.format(...), "\n") end
local function sorted(source) local keys = {} for key in pairs(source or {}) do keys[#keys + 1] = key end table.sort(keys, function(a, b) return tostring(a) < tostring(b) end) return keys end

say("SOURCE %s, saved %s", files.addon, os.date("%b %d %H:%M", at))

say("\nRUNS (newest first)")
local offers, shown = {}, 0
for index, log in ipairs(db.sniperLog or {}) do
    if index > limit then break end
    shown = index
    local length = math.max(1, (log.ended or at) - log.started)
    say("%d. %s, %.1f min, log version %s, ended by %s%s", index, os.date("%b %d %H:%M:%S", log.started), length / 60, tostring(log.version), tostring(log.reason), log.lastError and ", last error: " .. log.lastError or "")
    local text = {}
    for _, tier in ipairs(sorted(log.profitMode)) do
        local mode = log.profitMode[tier]
        text[#text + 1] = tier .. " " .. (log.tiersEnabled and log.tiersEnabled[tier] == false and "OFF" or mode == "silver" and log.minProfit[tier] .. "s" or (mode == "percent" and log.tierPercent[tier] or log.profitPercent) .. "%")
    end
    say("   minimum profit: %s; budget %s, refresh %s min", table.concat(text, ", "), tostring(log.budget), tostring(log.refreshMinutes))
    text = {}
    for _, key in ipairs(sorted(log.counts)) do text[#text + 1] = key .. " " .. log.counts[key] end
    say("   counts: %s", table.concat(text, ", "))
    local queries = 0
    text = {}
    for _, kind in ipairs(sorted(log.queries)) do
        local query = log.queries[kind]
        queries = queries + query.count
        text[#text + 1] = string.format("%s %d (avg %d ms, slowest %d)", kind, query.count, query.total / math.max(1, query.count), query.slowest)
    end
    say("   queries: %s", table.concat(text, ", "))
    say("   pace: %.0f queries/min (limit %.0f), %s s per round", queries / length * 60, 60 / config.sniperQueryInterval, log.counts and log.counts.sweeps and string.format("%.1f", length / log.counts.sweeps) or "?")
    local last = log.samples and log.samples[#log.samples]
    for _, tier in ipairs(sorted(log.tiers)) do
        local seen = log.tiers[tier]
        say("   %-15s %d listings seen, %d within the cap, cheapest %s, last cap %s", tier, seen.rows, seen.under, gold(seen.lowest), last and last.caps[tier] and gold(last.caps[tier]) or "none")
    end
    for _, offer in ipairs(log.offers or {}) do offers[#offers + 1] = offer end
end
if #(db.sniperLog or {}) > shown then say("(%d older runs not shown)", #db.sniperLog - shown) end

say("\nOFFERS BY TIER AND OUTCOME in these runs (seconds = how long the offer stood)")
local groups = {}
for _, offer in ipairs(offers) do
    local key = offer.tier .. "  " .. (offer.result or "no outcome")
    local group = groups[key] or {count = 0, seconds = 0, slowest = 0, profit = 0}
    groups[key] = group
    group.count, group.seconds, group.slowest, group.profit = group.count + 1, group.seconds + (offer.seconds or 0), math.max(group.slowest, offer.seconds or 0), group.profit + offer.revenue - offer.cost
end
for _, key in ipairs(sorted(groups)) do
    local group = groups[key]
    say("  %-32s %3d, avg %.1f s, longest %d s, predicted profit %s", key, group.count, group.seconds / group.count, group.slowest, gold(group.profit))
end

say("\nMISSED OFFERS (the same item and price again soon after is a stale or contested listing)")
table.sort(offers, function(a, b) return a.at < b.at end)
for _, offer in ipairs(offers) do
    if offer.result == "missed" then say("  %s  %-45s %s, predicted profit %s, stood %s s, auction %s", os.date("%b %d %H:%M:%S", offer.at), offer.name, gold(offer.cost), gold(offer.revenue - offer.cost), tostring(offer.seconds), tostring(offer.id)) end
end

say("\nCAP AGAINST CHEAPEST LISTING over all kept runs (a tier whose cheapest listing never gets near its cap costs queries for nothing)")
local gaps, drift = {}, {}
for _, log in ipairs(db.sniperLog or {}) do
    for i, sample in ipairs(log.samples or {}) do
        for tier, cap in pairs(sample.caps) do
            local floor = sample.floors and sample.floors[tier]
            if floor then
                local gap = gaps[tier] or {count = 0, under = 0, sum = 0, best = math.huge}
                gaps[tier] = gap
                local over = floor / cap - 1
                gap.count, gap.sum, gap.best = gap.count + 1, gap.sum + over, math.min(gap.best, over)
                if over <= 0 then gap.under = gap.under + 1 end
            end
        end
        local old = log.samples[i - 1]
        for id, price in pairs(old and old.prices or {}) do
            local now = sample.prices[id]
            if now and price > 0 then
                local move = drift[id] or {count = 0, sum = 0, worst = 0}
                drift[id] = move
                move.count, move.sum = move.count + 1, move.sum + math.abs(now / price - 1)
                if math.abs(now / price - 1) > math.abs(move.worst) then move.worst = now / price - 1 end
            end
        end
    end
end
for _, tier in ipairs(sorted(gaps)) do
    local gap = gaps[tier]
    say("  %-15s cheapest is on average %+.1f%% from the cap, at best %+.1f%%, within it in %d of %d samples", tier, 100 * gap.sum / gap.count, 100 * gap.best, gap.under, gap.count)
end

say("\nREAGENT PRICE MOVES between two refreshes")
for _, reagent in ipairs(config.reagents) do
    local move = drift[reagent.id]
    if move then say("  %-24s avg %.1f%%, largest %+.1f%% (%d refreshes)", reagent.name, 100 * move.sum / move.count, 100 * move.worst, move.count) end
end

say("\nDISENCHANTING (the addon's own record; pace is seconds per item, a cast takes 3)")
local record = addon.DisenchantLog.new(db)
for index, session in ipairs(record.data.sessions) do
    if index > limit then break end
    local sum, text = record:summary(session), {}
    for _, key in ipairs(sorted(session.counts)) do text[#text + 1] = key .. " " .. session.counts[key] end
    say("  %s, %d items, pace %s, %d without the Salvager, %d with unread loot, counts: %s", os.date("%b %d %H:%M", session.started), sum.count,
        sum.count > 1 and string.format("%.1f s", (session.ended - session.started) / (sum.count - 1)) or "?", sum.withoutSalvager, sum.unread, #text > 0 and table.concat(text, ", ") or "none")
end
if #record.data.sessions == 0 then say("  nothing recorded yet") end

-- Both sources count the same disenchants, so they are never added up: the larger one is used.
local function size(source) local count = 0 for _, kinds in pairs(source or {}) do count = count + (kinds.salvager and kinds.salvager.count or 0) end return count end
local bands, source = data.bands(files.forge and data.load(files.forge)), "ForeverForge"
local ownBands, imported = data.ownBands(db), record.data.imported
if size(ownBands) >= size(bands) then bands, source = ownBands, "own record" .. (imported and ", " .. imported.count .. " taken over from Disenchantry" or "") end
say("\nYIELDS against Config.lua (disenchants with the Salvager, uncommon items, by item level; source: %s)", source)
if not bands then say("  no data") end
for _, formula in ipairs(bands and config.formulas or {}) do
    local tier = formula.group .. formula.level
    local band = bands[tier] and bands[tier].salvager
    if band and band.count > 0 then
        -- Standard error of the average value, from hit chances and average stacks.
        local value, square, text = 0, 0, {}
        for _, reagent in ipairs(config.reagents) do
            local amounts = band.materials[reagent.id]
            if amounts then
                local worth = db.prices[reagent.id] and db.prices[reagent.id].price * (1 - config.auctionFee) or 0
                value, square = value + worth * amounts.sum / band.count, square + amounts.hits / band.count * (worth * amounts.sum / amounts.hits) ^ 2
                text[#text + 1] = string.format("%s %.0f%% x %.2f = %.3f (config %s)", reagent.name, 100 * amounts.hits / band.count, amounts.sum / amounts.hits, amounts.sum / band.count, formula.yields[reagent.id] and string.format("%.3f", formula.yields[reagent.id])
                    or reagent.id == 16202 and formula.yields[16203] and string.format("%.3f, written as Greater", formula.yields[16203] * 3) or "-")
            end
        end
        local expected = model.net(formula, db) or 0
        local spread = math.sqrt(math.max(0, square - value * value) / band.count)
        say("  %-15s %4d disenchants: %s against %s in the config (%+.1f%%, %s)", tier, band.count, gold(value), gold(expected), 100 * (value / expected - 1),
            band.count < 30 and "TOO FEW to compare" or string.format("noise +/- %.1f%%", 200 * spread / expected))
        say("                  %s", table.concat(text, ", "))
    else
        say("  %-15s none", tier)
    end
end

say("\nBOUGHT ITEMS WHOSE LEVELS ARE UNUSUAL (item level is normally required level + 5)")
local odd = {}
for _, session in ipairs(db.nativeSessions) do
    for _, entry in ipairs(session.purchases) do
        local level = entry.itemLevel or type(entry.key) == "table" and entry.key.itemLevel
        if level and level > 0 and entry.level and level - entry.level ~= 5 then
            local key = string.format("%s, item level %d, required %d, valued as %s%s", entry.name, level, entry.level, entry.group, model.entryBand(entry))
            odd[key] = (odd[key] or 0) + 1
        end
    end
end
for _, key in ipairs(sorted(odd)) do say("  %dx %s", odd[key], key) end

say("\nADDON ERRORS (BugGrabber)")
local grabber, found = files.addon:match("^(.*)/[^/]+/[^/]+/SavedVariables/") .. "/SavedVariables/!BugGrabber.lua", 0
if data.exists(grabber) then
    local saved = data.load(grabber).BugGrabberDB
    for _, bug in ipairs(saved and saved.errors or {}) do
        if (tostring(bug.message) .. tostring(bug.stack)):find("ForeverPaulraphDE", 1, true) then
            found = found + 1
            say("  %s, %sx: %s", tostring(bug.time), tostring(bug.counter), tostring(bug.message))
        end
    end
    if found == 0 then say("  none") end
else
    say("  BugGrabber data not found")
end
