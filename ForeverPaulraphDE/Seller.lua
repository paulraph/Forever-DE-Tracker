local _, addon = ...
local Seller = {}
Seller.__index = Seller
addon.Seller = Seller
local config, model, auction = addon.config, addon.model, addon.auction
local settings = config.sell

-- Sells reagents in small stacks. It looks up prices by itself while the Sell tab is open, but every post and every
-- cancel is one click or key press of the player.
--
-- At the same price the newest listing sells first. The game merges all listings of one price into one row, so the
-- place in that queue is not visible: last[id] remembers how much others had listed when the player posted. More than
-- that now means somebody is in front.
--   db.sell       saved: batch (units per post), undercut, hours, low (also sell low prices), coverWait (seconds), last, posts
--   books[id]     what the last search of a reagent showed
--   request       the one search in progress; posting and cancelling are waiting for their answers
function Seller.new(scanner, sniper)
    local db = scanner.db
    local function tableOr(value) return type(value) == "table" and value or {} end
    local data = tableOr(db.sell)
    db.sell = data
    data.batch, data.last, data.posts = tableOr(data.batch), tableOr(data.last), tableOr(data.posts)
    data.undercut, data.low = data.undercut == true, data.low == true
    if not settings.hours[data.hours] then data.hours = 1 end
    data.coverWait = model.parseWhole(data.coverWait, settings.maxCoverWait) or 0
    for _, reagent in ipairs(config.reagents) do
        data.batch[reagent.id] = math.max(1, model.parseWhole(data.batch[reagent.id], settings.maxBatch) or reagent.batch)
        local last = data.last[reagent.id]
        if type(last) ~= "table" or type(last.price) ~= "number" or type(last.others) ~= "number" then data.last[reagent.id] = nil end
    end
    return setmetatable({scanner = scanner, sniper = sniper, db = db, data = data, books = {}, skipped = {}, owned = {}, auctions = {}, sold = {}, nextAt = 0, ownedAt = 0,
        visible = function() return false end, status = ""}, Seller)
end

-- Why nothing can be searched or posted now, or nil.
function Seller:blocked()
    if not self.scanner.opened then return "Open the Auction House" end
    if self.sniper.running then return "Stop the Sniper to sell" end
    if select(2, self.scanner:getStatus()) then return "Stop the price scan to sell" end
    local busy, _, other = addon.foreverForge.busy()
    if busy then return "Waiting for " .. (other or "another addon") end
end

-- Whether this is using the Auction House, for other addons.
function Seller:active()
    return self.visible() and not self:blocked()
end

-- The normal bags and the reagent bag, which the game numbers after them and leaves out of NUM_BAG_SLOTS.
local function bagList()
    local bags, last = {}, NUM_BAG_SLOTS or 4
    for bag = 0, last do bags[#bags + 1] = bag end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or last + 1
    if reagent > last then bags[#bags + 1] = reagent end
    return bags
end

-- Units in the bags that can be posted, and where a stack of them is. The bank cannot be sold from.
-- The bags are read once per frame.
function Seller:stock(id)
    if not self.bags or self.bags.at ~= GetTime() then
        self.bags = {at = GetTime(), counts = {}, places = {}}
        local counts, places = self.bags.counts, self.bags.places
        for _, bag in ipairs(bagList()) do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if type(info) == "table" and info.itemID and not info.isLocked then
                    counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
                    places[info.itemID] = places[info.itemID] or {bag = bag, slot = slot}
                end
            end
        end
    end
    return self.bags.counts[id] or 0, self.bags.places[id]
end

-- Reads a finished search: the lowest price, how much of it is the player's, and the player's own lowest price.
function Seller:read(id)
    local ah = C_AuctionHouse
    local book = {at = GetTime(), mine = 0, mineAtLow = 0, othersAtLow = 0}
    for index = 1, ah.GetNumCommoditySearchResults(id) or 0 do
        local row = ah.GetCommoditySearchResultInfo(id, index)
        if type(row) == "table" and type(row.unitPrice) == "number" and row.unitPrice > 0 then
            local quantity = row.quantity or 0
            local mine = math.min(quantity, row.numOwnerItems or row.containsOwnerItem and quantity or 0)
            if not book.low or row.unitPrice < book.low then book.low, book.mineAtLow, book.othersAtLow = row.unitPrice, 0, 0 end
            if row.unitPrice == book.low then
                book.mineAtLow, book.othersAtLow = book.mineAtLow + mine, book.othersAtLow + quantity - mine
            end
            book.mine = book.mine + mine
        end
    end
    self.books[id] = book
    local last = self.data.last[id]
    -- Listings of others that are gone cannot come back in front, so a later increase still counts.
    if last and last.price == book.low then last.others = math.min(last.others, book.othersAtLow) end
    return book
end

-- Where the player's listings stand:
-- none      nothing listed            undercut  somebody asks less
-- covered   others joined at this price after the player, so they sell first
-- alone     nobody else asks this price    first  listed last at this price
function Seller:position(id)
    local book, last = self.books[id], self.data.last[id]
    if not book then return "unknown" end
    if book.mine == 0 then return "none" end
    if book.mineAtLow == 0 then return "undercut" end
    if book.othersAtLow == 0 then return "alone" end
    return last and last.price == book.low and book.othersAtLow <= last.others and "first" or "covered"
end

-- Whether the player already went under others to reach the lowest price.
function Seller:led(id)
    local book, last = self.books[id], self.data.last[id]
    return last ~= nil and last.led == true and last.price == book.low
end

-- The price of the next post; the usual price without any listing. Undercutting happens once: at a price the player already
-- has a stack at, or led to, the newest listing sells first anyway, and going lower each time others match would cascade.
function Seller:price(id)
    local book = self.books[id]
    if not book then return nil end
    if not book.low then return self.sniper.materials:advice(id).usual and math.floor(self.sniper.materials:advice(id).usual) end
    return math.max(1, self.data.undercut and book.mineAtLow == 0 and not self:led(id) and book.low - 1 or book.low)
end

-- Seconds until another stack may go on top of the player's own, while nobody asks less. Others in front may sell out first.
function Seller:coverWait(id)
    local last = self.data.last[id]
    if self:position(id) ~= "covered" or not last or last.price ~= self.books[id].low or type(last.at) ~= "number" then return 0 end
    return math.min(self.data.coverWait, math.max(0, last.at + self.data.coverWait - time()))
end

function Seller:setCoverWait(seconds)
    self.data.coverWait = model.clamp(seconds, 0, settings.maxCoverWait)
end

-- What to do with a reagent: "post" when a new stack would come in front, else why not.
-- chosen means the player picked it, which overrules everything but a price that looks wrong.
function Seller:state(id, chosen)
    local stock = self:stock(id)
    if stock == 0 then return "empty" end
    if not self.books[id] then return "unknown" end
    local price, usual = self:price(id), self.sniper.materials:advice(id).usual
    if not price or usual and price < usual * settings.wrongPrice then return "price" end
    if chosen then return "post" end
    if self.skipped[id] then return "skipped" end
    if model.source(self.db, id) ~= id then return "combine" end
    if usual and price < usual * (1 - config.adviceLow) and not self.data.low then return "hold" end
    if self:coverWait(id) > 0 then return "waiting" end
    local position = self:position(id)
    return (position == "first" or position == "alone") and position or "post"
end

-- The reagent to post with the most value in the bags, leaving out one.
function Seller:best(except)
    local best, worth
    for _, reagent in ipairs(config.reagents) do
        local id = reagent.id
        if id ~= except and self:state(id) == "post" then
            local value = self:stock(id) * self:price(id)
            if not best or value > worth then best, worth = reagent, value end
        end
    end
    return best
end

-- The next stack to post: the reagent the player picked, else the best one.
function Seller:target()
    local state = self.chosen and self:state(self.chosen, true)
    if state and state ~= "post" and state ~= "unknown" then self.chosen = nil end
    local best
    if self.chosen then
        for _, reagent in ipairs(config.reagents) do if reagent.id == self.chosen and self.books[reagent.id] then best = reagent end end
    else
        best = self:best()
    end
    if not best then return nil end
    return {id = best.id, name = best.name, price = self:price(best.id), quantity = math.min(self.data.batch[best.id], (self:stock(best.id))),
        position = self:position(best.id)}
end

-- The deposit the game takes for a stack, or nil when it does not say. It comes back only when the stack sells.
function Seller:fee(target)
    local ok, fee = pcall(C_AuctionHouse.CalculateCommodityDeposit, target.id, self.data.hours, target.quantity)
    return ok and type(fee) == "number" and fee or nil
end

function Seller:choose(id)
    self.chosen, self.skipped[id] = self.chosen ~= id and id or nil, nil
end

-- Leaves a reagent out until it is picked or the Auction House is opened again.
function Seller:skip()
    local target = self:target()
    if target then self.skipped[target.id], self.chosen = true, nil end
end

function Seller:setBatch(id, value)
    self.data.batch[id] = model.clamp(value, 1, settings.maxBatch)
end

-- Why a click on this target would be refused for a moment, or nil when it posts at once.
function Seller:wait(target)
    if GetTime() - self.books[target.id].at > settings.priceAge then return "Checking the price..." end
    if not auction.ready() then return "Waiting for the Auction House..." end
end

-- Posts exactly what was shown, one stack per click. shown is the target on screen, so a change in between posts nothing.
function Seller:post(shown)
    local why = self:blocked()
    if why then self.status = why; return false end
    self.clickedAt = GetTime()
    if self.confirming then return self:confirm() end
    if self.posting or self.cancelling then return false end
    local target = self:target()
    if not target then return false end
    if shown and (shown.id ~= target.id or shown.price ~= target.price or shown.quantity ~= target.quantity) then return false end
    local book = self.books[target.id]
    local wait = self:wait(target)
    if wait then
        if GetTime() - book.at > settings.priceAge then self.first = target.id end
        self.status = wait
        return false
    end
    local _, place = self:stock(target.id)
    local location = ItemLocation:CreateFromBagAndSlot(place.bag, place.slot)
    local hours = self.data.hours
    self.posting = {id = target.id, name = target.name, price = target.price, quantity = target.quantity, at = GetTime(),
        others = target.price == book.low and book.othersAtLow or 0,
        led = book.low ~= nil and (target.price < book.low or self:led(target.id))}
    local ok, warn = pcall(C_AuctionHouse.PostCommodity, location, hours, target.quantity, target.price)
    if not ok then
        self.posting = nil
        self.status = "Could not post: " .. tostring(warn)
        return false
    end
    self.status = "Posting " .. target.quantity .. " " .. target.name
    if warn then
        self.confirming = {location = location, hours = hours, place = place}
        self.status = "The game asks to confirm this price — click again"
    end
    return true
end

-- The game can ask for a second click. The stack may have moved meanwhile, so it is checked first.
function Seller:confirm()
    local asked, posting = self.confirming, self.posting
    self.confirming = nil
    local info = posting and C_Container.GetContainerItemInfo(asked.place.bag, asked.place.slot)
    if type(info) ~= "table" or info.itemID ~= posting.id then
        self.posting = nil
        self.status = "The stack moved — nothing posted"
        return false
    end
    posting.at = GetTime()
    if not pcall(C_AuctionHouse.ConfirmPostCommodity, asked.location, asked.hours, posting.quantity, posting.price) then
        self.posting = nil
        self.status = "Could not post"
        return false
    end
    return true
end

-- The player's listing that somebody undercut the most, or nil. Small differences are left alone: they often still sell,
-- and a cancelled listing loses its deposit.
function Seller:undercutListing()
    local worst, share
    for _, listing in ipairs(self.owned) do
        local book = self.books[listing.id]
        local over = book and book.low and listing.price / book.low - 1
        if over and over > settings.cancelOver and (not worst or over > share) then worst, share = listing, over end
    end
    return worst, share
end

function Seller:cancel(shown)
    local why = self:blocked()
    if why then self.status = why; return false end
    local listing = self:undercutListing()
    if not listing or self.posting or self.cancelling or shown and shown.auction ~= listing.auction then return false end
    if not auction.ready() then self.status = "Auction House busy — try again"; return false end
    local ok = pcall(C_AuctionHouse.CancelAuction, listing.auction)
    if not ok then self.status = "Could not cancel"; return false end
    self.cancelling = {listing = listing, at = GetTime()}
    self.status = string.format("Cancelling %d %s", listing.quantity, listing.name)
    return true
end

local function reagentName(id)
    for _, reagent in ipairs(config.reagents) do if reagent.id == id then return reagent.name end end
end

function Seller:readOwned()
    self.owned, self.ownedAt = {}, GetTime()
    for index = 1, C_AuctionHouse.GetNumOwnedAuctions() or 0 do
        local row = C_AuctionHouse.GetOwnedAuctionInfo(index)
        local id = type(row) == "table" and type(row.itemKey) == "table" and row.itemKey.itemID
        local name = id and reagentName(id)
        -- status 1 is sold. The price of a reagent is per unit.
        if name and row.auctionID then self.auctions[row.auctionID] = id end
        if name and row.status ~= 1 and type(row.buyoutAmount) == "number" then
            self.owned[#self.owned + 1] = {auction = row.auctionID, id = id, name = name, quantity = row.quantity or 1, price = row.buyoutAmount}
        end
    end
end

-- A notice of the game. When a stack sells, its reagent is looked up next, so another one can be posted soon.
function Seller:notice(kind, text, auctionID)
    if kind ~= (Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold or 4) then return end
    local id = self.auctions[auctionID]
    for _, reagent in ipairs(config.reagents) do
        if not id and type(text) == "string" and text:find(reagent.name, 1, true) then id = reagent.id end
    end
    if id then self.sold[id], self.ownedAt = true, 0 end
end

-- Auction House answers. Returns true when the event was for this module.
function Seller:onEvent(event, argument)
    local posting = self.posting
    if event == "AUCTION_HOUSE_AUCTION_CREATED" then
        if not posting then return false end
        if argument then self.auctions[argument] = posting.id end
        self.data.last[posting.id] = {price = posting.price, others = posting.others, led = posting.led or nil, at = time()}
        table.insert(self.data.posts, 1, {at = time(), id = posting.id, price = posting.price, quantity = posting.quantity})
        while #self.data.posts > settings.postsKept do table.remove(self.data.posts) end
        self.status = string.format("Posted %d %s", posting.quantity, posting.name)
        self.posting, self.confirming, self.chosen = nil, nil, nil
        -- Until the next search shows it, count it as listed, so the next reagent is offered.
        local book = self.books[posting.id]
        if book then
            if posting.price ~= book.low then book.low, book.mineAtLow, book.othersAtLow = posting.price, 0, 0 end
            book.mine, book.mineAtLow = book.mine + posting.quantity, book.mineAtLow + posting.quantity
        end
        self.ownedAt = 0
        return true
    elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR" then
        if posting then
            self.posting, self.confirming = nil, nil
            self.status = "Not posted — the Auction House refused it"
            return true
        elseif self.cancelling then
            self.cancelling, self.ownedAt = nil, 0
            self.status = "Not cancelled — it may be sold already"
            return true
        end
    elseif event == "AUCTION_CANCELED" then
        if not self.cancelling then return false end
        local id = self.cancelling.listing.auction
        for index = #self.owned, 1, -1 do if self.owned[index].auction == id then table.remove(self.owned, index) end end
        self.status = "Cancelled — the items come by mail"
        self.cancelling, self.ownedAt = nil, 0
        return true
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        if not (self.request and self.request.owned) then return false end
        self.request = nil
        self:readOwned()
        return true
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        local id = self.request and self.request.id
        if not id or argument ~= id then return false end
        -- The results are empty for a moment while they are being replaced.
        local full = C_AuctionHouse.HasFullCommoditySearchResults(id)
        if (C_AuctionHouse.GetNumCommoditySearchResults(id) or 0) == 0 and not full then return true end
        self.request = nil
        local book = self:read(id)
        if book.low then self.scanner:observe(id, book.low, full) end
        return true
    end
    return false
end

-- Whether the player is posting right now.
function Seller:clicking(now)
    return self.clickedAt ~= nil and now - self.clickedAt < settings.quiet
end

-- The reagent to look up next: the one on offer stays fresh, the others follow in turn.
function Seller:due(now)
    if self.first then
        local id = self.first
        self.first = nil
        return id
    end
    local target = self:target()
    if target and now - self.books[target.id].at > settings.targetAge then return target.id end
    for _, reagent in ipairs(config.reagents) do
        if self.sold[reagent.id] then return reagent.id end
    end
    -- After a post the next reagent is on offer at once, so its price is kept ready too.
    local following = target and self:best(target.id)
    if following and now - self.books[following.id].at > settings.targetAge then return following.id end
    if target and self:clicking(now) then return nil end
    -- With nothing to post, no click can be in the way: look for a sold or undercut stack all the time.
    local age = target and settings.bookAge or settings.idleAge
    local oldest, at
    for _, reagent in ipairs(config.reagents) do
        local book = self.books[reagent.id]
        local seen = book and book.at or -math.huge
        if now - seen > age and (self:stock(reagent.id) > 0 or self:hasListed(reagent.id)) and (not at or seen < at) then oldest, at = reagent.id, seen end
    end
    return oldest
end

function Seller:hasListed(id)
    for _, listing in ipairs(self.owned) do if listing.id == id then return true end end
    return false
end

function Seller:tick()
    local now = GetTime()
    if self.posting and not self.confirming and now - self.posting.at > settings.answerTime then
        self.status = "No answer for " .. self.posting.name .. " — check your auctions"
        self.books[self.posting.id], self.posting, self.ownedAt = nil, nil, 0
    end
    if self.confirming and now - self.posting.at > settings.confirmTime then
        self.posting, self.confirming, self.status = nil, nil, "Not confirmed — nothing posted"
    end
    if self.cancelling and now - self.cancelling.at > settings.answerTime then self.cancelling, self.ownedAt = nil, 0 end
    if not self:active() then self.request = nil; return end
    if self.request then
        if now - self.request.at <= config.queryTimeout then return end
        self.request, self.nextAt = nil, now + config.timeoutBackoff
    end
    if now < self.nextAt or self.posting or self.cancelling or not auction.ready() then return end
    self.nextAt = now + settings.queryInterval
    if not self:clicking(now) and (self.ownedAt == 0 or now - self.ownedAt > settings.ownedEvery) then
        self.ownedAt, self.request = now, {owned = true, at = now}
        if not pcall(C_AuctionHouse.QueryOwnedAuctions, {}) then self.request = nil end
        return
    end
    local id = self:due(now)
    if not id then return end
    self.request, self.sold[id] = {id = id, at = now}, nil
    if not pcall(auction.query, id) then self.request, self.nextAt = nil, now + config.timeoutBackoff end
end

-- The Auction House was opened or closed: nothing seen before counts any more.
function Seller:reset()
    self.books, self.skipped, self.owned, self.ownedAt = {}, {}, {}, 0
    self.auctions, self.sold = {}, {}
    self.request, self.posting, self.confirming, self.cancelling, self.chosen, self.first = nil, nil, nil, nil, nil, nil
    self.clickedAt, self.status = nil, ""
end
