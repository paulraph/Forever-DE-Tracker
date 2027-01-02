-- Selling: prices, the newest-first queue, posting and cancelling one per click, and the Sell tab.
local addon = {}
for _, name in ipairs({"Config", "Model", "Auction", "Scanner", "ForeverForge", "Session", "Watchlist", "Log", "Materials", "SoundFocus", "Sniper", "Seller", "SellView"}) do
    assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon)
end
local config, model = addon.config, addon.model
local dust, illusion, lesser, greater = 11176, 16204, 16202, 16203
local clock, day = 1000, 86400
function GetTime() return clock end
function time() return 100 * day + clock end
ForeverForgeAuction, ForeverPaulraphAuction = nil, nil
NUM_BAG_SLOTS = 0
local reagentBag = {}
local bag, rows, owned, sent, warn, visible, ready = {}, {}, {}, {}, false, true, true
C_Container = {
    GetContainerNumSlots = function(index) return index == 0 and #bag or index == 5 and #reagentBag or 0 end,
    GetContainerItemInfo = function(index, slot) return (index == 5 and reagentBag or bag)[slot] end,
}
ItemLocation = {CreateFromBagAndSlot = function(_, bagIndex, slot) return {bag = bagIndex, slot = slot} end}
GetItemCount = function() return 0 end
Enum = {AuctionHouseSortOrder = {Price = 0, Name = 1}, BagIndex = {ReagentBag = 5}}
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ready end,
    MakeItemKey = function(id) return {itemID = id} end,
    SendSearchQuery = function(key) sent[#sent + 1] = {kind = "search", id = key.itemID} end,
    QueryOwnedAuctions = function() sent[#sent + 1] = {kind = "owned"} end,
    GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, index) return rows[id][index] end,
    HasFullCommoditySearchResults = function() return true end,
    GetNumOwnedAuctions = function() return #owned end,
    GetOwnedAuctionInfo = function(index) return owned[index] end,
    CalculateCommodityDeposit = function(_, hours, quantity) return hours * quantity end,
    PostCommodity = function(location, hours, quantity, price) sent[#sent + 1] = {kind = "post", location = location, hours = hours, quantity = quantity, price = price}; return warn end,
    ConfirmPostCommodity = function(_, _, quantity, price) sent[#sent + 1] = {kind = "confirm", quantity = quantity, price = price} end,
    CancelAuction = function(id) sent[#sent + 1] = {kind = "cancel", id = id} end,
}
local function row(price, quantity, mine) return {unitPrice = price, quantity = quantity, numOwnerItems = mine or 0, containsOwnerItem = (mine or 0) > 0} end
local function setup(saved)
    sent, owned, rows, warn, visible, ready = {}, {}, {}, false, true, true
    local db = model.initialize(saved or {})
    local scanner = addon.Scanner.new(db)
    scanner:setAuctionOpen(true)
    local session = addon.Session.new(db)
    local sniper = addon.Sniper.new(scanner, session)
    local seller = addon.Seller.new(scanner, sniper)
    seller.visible = function() return visible end
    return seller, db, sniper, scanner, session
end
local function usual(db, id, price)
    for back = 1, 5 do db.priceDays[id][addon.Materials.today() - back] = {sum = price, count = 1} end
end
local function last(kind)
    for index = #sent, 1, -1 do if sent[index].kind == kind then return sent[index] end end
end
local function count(kind)
    local total = 0
    for _, entry in ipairs(sent) do if entry.kind == kind then total = total + 1 end end
    return total
end
-- Runs the searches until nothing is due.
local function search(seller)
    for _ = 1, 12 do
        clock = clock + 1
        seller:tick()
        local request = seller.request
        if request then assert(seller:onEvent(request.owned and "OWNED_AUCTIONS_UPDATED" or "COMMODITY_SEARCH_RESULTS_UPDATED", request.id)) end
    end
end
local function later(seller)
    clock = clock + 60
    search(seller)
end

local function testQueue()
    local seller, db = setup({sell = {batch = {[dust] = 0, [illusion] = "x"}, last = {[dust] = 5}, hours = 9}})
    assert(db.sell.batch[dust] == 1 and db.sell.batch[illusion] == 10 and not db.sell.last[dust] and db.sell.hours == 1 and not db.sell.undercut)
    db.sell.batch[dust] = 10
    bag = {{itemID = dust, stackCount = 100, isLocked = true}, {itemID = dust, stackCount = 200}, {itemID = dust, stackCount = 5}}
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50), row(2300, 10)}
    search(seller)
    assert(seller.books[dust].low == 2200 and db.prices[dust].price == 2200 and not db.prices[dust].partial)
    local target = seller:target()
    assert(target.id == dust and target.quantity == 10 and target.price == 2200 and target.position == "none" and seller:stock(dust) == 205)
    assert(seller:fee(target) == 10)
    -- Nothing is ever posted without a click, and one click posts once.
    assert(count("post") == 0)
    assert(seller:post(target) and not seller:post(target) and count("post") == 1)
    local post = last("post")
    assert(post.location.slot == 2 and post.hours == 1 and post.quantity == 10 and post.price == 2200)
    assert(seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 7) and db.sell.posts[1].quantity == 10)
    -- Listed last, so first in line: nothing more to do.
    assert(seller:position(dust) == "first" and not seller:target())
    rows[dust] = {row(2200, 60, 10)}
    later(seller)
    assert(seller:position(dust) == "first")
    -- Others sold, then somebody joins: in front of the player, although the total is not higher than at the post.
    rows[dust] = {row(2200, 40, 10)}
    later(seller)
    rows[dust] = {row(2200, 50, 10)}
    later(seller)
    target = seller:target()
    assert(seller:position(dust) == "covered" and target.price == 2200)
    -- With the undercut on, 1 copper less, but not while the player has a stack at the lowest price.
    db.sell.undercut = true
    assert(seller:target().price == 2200)
    rows[dust] = {row(2200, 50)}
    later(seller)
    assert(seller:target().price == 2199)
    assert(seller:post(seller:target()) and seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 8))
    assert(seller:position(dust) == "alone" and not seller:target())
    seller:choose(dust)
    assert(seller:target().price == 2199)
    seller:choose(dust)
    -- Others match that price: back in front at the same price, also when the own stack is sold, without going down again.
    for _, listed in ipairs({row(2199, 40, 10), row(2199, 60), row(2199, 90, 10)}) do
        rows[dust] = {listed}
        later(seller)
        assert(seller:target().price == 2199)
        assert(seller:post(seller:target()) and seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 9))
    end
    -- Somebody asks less: under them, once.
    rows[dust] = {row(2100, 5), row(2199, 10, 10)}
    later(seller)
    assert(seller:position(dust) == "undercut" and seller:target().price == 2099)
end

local function testAdvice()
    local seller, db = setup()
    bag = {{itemID = dust, stackCount = 100}, {itemID = lesser, stackCount = 9}, {itemID = greater, stackCount = 1}}
    usual(db, dust, 2200); usual(db, lesser, 10000); usual(db, greater, 30000)
    rows[dust], rows[lesser], rows[greater] = {row(2000, 50)}, {row(10000, 5)}, {row(30000, 5)}
    search(seller)
    assert(seller:state(dust) == "hold" and seller:state(lesser) == "combine")
    assert(seller:target().id == greater and seller:target().quantity == 1)
    -- Picking overrules the advice; skipping leaves one out.
    seller:choose(lesser)
    assert(seller:target().id == lesser)
    seller:skip()
    assert(seller:target().id == greater and seller:state(lesser) == "skipped")
    seller:skip()
    assert(not seller:target())
    db.sell.low = true
    assert(seller:target().id == dust)
    db.combineEssence = false
    seller:choose(lesser); seller:choose(lesser)
    assert(seller:state(lesser) == "post")
    -- A price far below the usual one is never followed, not even when picked.
    rows[dust] = {row(500, 1)}
    later(seller)
    seller:choose(dust)
    assert(seller:state(dust, true) == "price" and seller:target().id ~= dust and not seller.chosen)
    -- Without any listing the usual price is used.
    rows[dust] = {}
    later(seller)
    local price = seller:price(dust)
    assert(price > 1000 and price <= 2200)
end

local function testSafety()
    local seller, db, sniper, scanner = setup()
    bag = {{itemID = dust, stackCount = 100}}
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50)}
    search(seller)
    local shown = seller:target()
    -- The price changed since it was shown.
    rows[dust] = {row(2190, 50)}
    later(seller)
    assert(not seller:post(shown) and count("post") == 0)
    shown = seller:target()
    -- An old price is checked again first.
    clock = clock + config.sell.priceAge + 1
    assert(not seller:post(shown) and count("post") == 0 and seller.first == dust)
    search(seller)
    assert(not seller.first and GetTime() - seller.books[dust].at < config.sell.priceAge)
    ready = false
    assert(not seller:post(shown)); ready = true
    -- One user of the Auction House at a time.
    sniper.running = true
    assert(not seller:post(shown) and not seller:active()); sniper.running = false
    scanner:start()
    assert(not seller:post(shown) and not seller:active()); scanner:stop()
    ForeverForgeAuction = {Sniper = {running = true}}
    assert(not seller:post(shown) and not seller:active()); ForeverForgeAuction = nil
    assert(count("post") == 0)
    visible = false
    local before = #sent
    clock = clock + 100; seller:tick()
    assert(#sent == before and not seller:active()); visible = true
    search(seller)
    -- A refusal and a missing answer leave nothing behind.
    assert(seller:post(seller:target()) and seller:onEvent("AUCTION_HOUSE_POST_ERROR") and not seller.posting and not db.sell.last[dust])
    assert(seller:post(seller:target()))
    clock = clock + config.sell.answerTime + 1
    seller:tick()
    assert(not seller.posting and #db.sell.posts == 0)
    assert(not seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 9) and not seller:onEvent("AUCTION_HOUSE_SHOW_ERROR", 1))
    -- The game may want a second click, for the same stack only.
    seller.request = nil
    search(seller)
    warn = true
    assert(seller:post(seller:target()) and seller.confirming and count("confirm") == 0)
    assert(seller:post(nil) and last("confirm").price == 2190 and seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 10))
    seller:choose(dust)
    assert(seller:post(seller:target()))
    bag = {{itemID = greater, stackCount = 1}}
    assert(not seller:post(nil) and count("confirm") == 1 and not seller.posting)
    bag = {{itemID = dust, stackCount = 100}}
    clock = clock + 1
    seller.chosen = dust
    assert(seller:post(seller:target()))
    clock = clock + config.sell.confirmTime + 1; seller:tick()
    assert(not seller.posting and not seller.confirming)
end

-- Materials usually lie in the reagent bag.
local function testReagentBag()
    local seller, db = setup()
    bag, reagentBag = {{itemID = illusion, stackCount = 3}}, {{itemID = greater, stackCount = 1}, {itemID = illusion, stackCount = 40}, {itemID = dust, stackCount = 50}}
    clock = clock + 1
    assert(seller:stock(dust) == 50 and seller:stock(illusion) == 43)
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50)}
    search(seller)
    seller:choose(dust)
    assert(seller:post(seller:target()))
    assert(last("post").location.bag == 5 and last("post").location.slot == 3)
    reagentBag = {}
end

-- The next reagent is ready right after a post, and nothing else is searched while the player is clicking.
local function testReady()
    local seller, db = setup()
    bag = {{itemID = dust, stackCount = 900}, {itemID = illusion, stackCount = 500}, {itemID = greater, stackCount = 1}}
    clock = clock + 1
    for id, price in pairs({[dust] = 2200, [illusion] = 2100, [greater] = 30000}) do usual(db, id, price); rows[id] = {row(price, 50)} end
    for _ = 1, 5 do search(seller) end
    for _, id in ipairs({dust, illusion}) do
        local target = seller:target()
        assert(target.id == id and not seller:wait(target) and seller:post(target))
        clock = clock + 1
        assert(seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 1))
    end
    -- The list of own auctions waits until the clicking stops.
    local lists = count("owned")
    for _ = 1, config.sell.quiet - 2 do clock = clock + 1; seller:tick(); assert(count("owned") == lists)
        if seller.request then seller:onEvent("COMMODITY_SEARCH_RESULTS_UPDATED", seller.request.id) end end
    search(seller)
    assert(count("owned") == lists + 1)
    ready = false
    assert(seller:wait(seller:target()) == "Waiting for the Auction House...")
end

-- A sold stack is noticed at once, and with nothing to post everything is checked every few seconds.
local function testSold()
    local seller, db = setup()
    bag = {{itemID = dust, stackCount = 900}, {itemID = greater, stackCount = 9}}
    clock = clock + 1
    for id, price in pairs({[dust] = 2200, [greater] = 30000}) do usual(db, id, price); rows[id] = {row(price, 50, 10)}; db.sell.last[id] = {price = price, others = 40} end
    search(seller)
    assert(not seller:target())
    local before = count("search")
    for _ = 1, 10 do clock = clock + 1; seller:tick()
        if seller.request then seller:onEvent("COMMODITY_SEARCH_RESULTS_UPDATED", seller.request.id) end end
    assert(count("search") - before >= 4)
    -- By the number of the auction, also while the player is clicking; other notices do nothing.
    seller.auctions[77], seller.clickedAt = greater, GetTime()
    seller:notice(5, "Greater Eternal Essence", 77); seller:notice(4, "Linen Cloth", 78)
    assert(not next(seller.sold))
    seller:notice(4, nil, 77)
    rows[greater] = {row(30000, 40)}
    clock = clock + 1; seller:tick()
    assert(seller.request.id == greater and not seller.sold[greater])
    seller:onEvent("COMMODITY_SEARCH_RESULTS_UPDATED", greater)
    assert(seller:target().id == greater and not seller:wait(seller:target()))
    -- Or by its name when the number is unknown.
    seller:notice(4, "|cff|Hitem:11176|h[Dream Dust]|h|r", 99)
    assert(seller.sold[dust])
end

-- While still the lowest, a new stack on top of the player's own waits; when undercut, sold out or picked it does not.
local function testCoverWait()
    local seller, db = setup()
    bag = {{itemID = dust, stackCount = 900}}
    clock = clock + 1
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50)}
    search(seller)
    assert(seller:post(seller:target()) and seller:onEvent("AUCTION_HOUSE_AUCTION_CREATED", 1))
    local function seen(...)
        rows[dust] = {...}
        seller:read(dust)
        return seller:state(dust)
    end
    -- Without a wait, which is the default, a stack is offered as soon as somebody is in front.
    assert(db.sell.coverWait == 0 and seen(row(2200, 80, 10)) == "post")
    seller:setCoverWait(-5); assert(db.sell.coverWait == 0)
    seller:setCoverWait(9999); assert(db.sell.coverWait == config.sell.maxCoverWait)
    seller:setCoverWait(120)
    assert(seen(row(2200, 80, 10)) == "waiting" and seller:coverWait(dust) == db.sell.coverWait and not seller:target())
    assert(seller:state(dust, true) == "post")
    assert(seen(row(2190, 5), row(2200, 80, 10)) == "post" and seen(row(2200, 70)) == "post")
    clock = clock + db.sell.coverWait - 1
    assert(seen(row(2200, 80, 10)) == "waiting")
    clock = clock + 1
    assert(seen(row(2200, 80, 10)) == "post")
end

local function testCancel()
    local seller, db = setup()
    bag = {}
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50), row(2400, 10, 10)}
    owned = {
        {auctionID = 1, itemKey = {itemID = dust}, quantity = 10, buyoutAmount = 2400, status = 0},
        {auctionID = 2, itemKey = {itemID = dust}, quantity = 10, buyoutAmount = 2210, status = 0},
        {auctionID = 3, itemKey = {itemID = dust}, quantity = 10, buyoutAmount = 9000, status = 1},
        {auctionID = 4, itemKey = {itemID = 5}, quantity = 1, buyoutAmount = 9000, status = 0},
    }
    search(seller)
    assert(#seller.owned == 2 and seller.books[dust]) -- looked up because it is listed, without any in the bags
    local listing = seller:undercutListing()
    assert(listing.auction == 1 and count("cancel") == 0)
    assert(seller:cancel(listing) and not seller:cancel(listing) and last("cancel").id == 1)
    assert(seller:onEvent("AUCTION_CANCELED") and not seller:undercutListing() and not seller:onEvent("AUCTION_CANCELED"))
    seller:reset()
    assert(not next(seller.books) and #seller.owned == 0)
end

local function testView()
    local seller, db, sniper, _, session = setup()
    bag = {{itemID = dust, stackCount = 100}}
    clock = clock + 1
    GetItemCount = function(id, bank) assert(bank); return id == dust and 110 or 0 end
    usual(db, dust, 2200)
    rows[dust] = {row(2200, 50)}
    local function control()
        return setmetatable({SetText = function(self, value) self.value = value end, SetFDECaption = function(self, value) self.value = value end},
            {__index = function() return function() end end})
    end
    CreateFrame = control
    addon.KeyBinding = {active = function() end, new = function(spec)
        spec.attach, spec.update, spec.render = function() end, function() end, function() end
        return spec
    end}
    local colors = setmetatable({}, {__index = function() return {1} end})
    local function button(_, caption, _, _, _, callback)
        local made = control()
        made.value, made.click = caption, callback
        return made
    end
    local view = addon.SellView.new(control(), seller, session, {text = control, button = button, panel = function() end}, colors)
    seller.visible = function() return true end
    view:render()
    assert(view.title.value == "Checking prices..." and not view.target)
    view.tile.click()
    assert(count("post") == 0)
    search(seller)
    view:render()
    assert(view.title.value == "Post 10 Dream Dust" and view.details.value:find("Posting fee " .. model.money(10), 1, true))
    assert(view.rows[dust].state.value == "Ready - none listed" and view.rows[dust].details.value:find("Bags 100 (+10 bank)", 1, true))
    assert(view.total.value:find(model.money(110 * 2200 * 0.95), 1, true))
    -- The fee follows the chosen time.
    view.hours.click()
    assert(view.details.value:find("Posting fee " .. model.money(20), 1, true) and view.hours.value == "Time: 8h")
    assert(view.wait.value == "No wait")
    for _ = 1, 5 do view.more.click() end
    assert(view.wait.value == "1:15 min" and db.sell.coverWait == 75)
    view.undercut.click()
    assert(view.target.price == 2199 and view.undercut.value == "Price: 1c under lowest")
    view.tile.click()
    assert(count("post") == 1 and last("post").price == 2199 and view.title.value == "Posting..." and not view.target)
    sniper.running, seller.posting = true, nil
    view:render()
    assert(view.title.value == "Stop the Sniper to sell" and not view.key.wanted())
    sniper.running = false
end

testQueue()
testAdvice()
testSafety()
testReagentBag()
testReady()
testSold()
testCoverWait()
testCancel()
testView()
print("PASS: selling small stacks: place in line, undercutting, advice, one post or cancel per click, refusals and Sell tab")
