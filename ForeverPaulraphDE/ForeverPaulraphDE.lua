local addonName, addon = ...
local scanner, ui, sniper, session, disenchanter, seller
local auctionOpen = false
local events = CreateFrame("Frame")
local eventNames = {
    "ADDON_LOADED",
    "PLAYER_LOGOUT",
    "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED",
    "COMMODITY_SEARCH_RESULTS_UPDATED",
    "COMMODITY_SEARCH_RESULTS_ADDED",
    "ITEM_SEARCH_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_ADDED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_SHOW_ERROR",
    "AUCTION_HOUSE_AUCTION_CREATED",
    "AUCTION_HOUSE_POST_ERROR",
    "AUCTION_CANCELED",
    "OWNED_AUCTIONS_UPDATED",
    "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
}

for _, event in ipairs(eventNames) do events:RegisterEvent(event) end

local disenchantEvents = CreateFrame("Frame")
for _, event in ipairs(addon.Disenchanter.events) do disenchantEvents:RegisterEvent(event) end
disenchantEvents:SetScript("OnEvent", function(_, ...)
    if not disenchanter then return end
    disenchanter:onEvent(...)
    ui:render()
end)

events:SetScript("OnEvent", function(_, event, argument, ...)
    if event == "ADDON_LOADED" then
        if argument ~= addonName then
            return
        end
        ForeverPaulraphDEDB = addon.model.initialize(ForeverPaulraphDEDB)
        scanner = addon.Scanner.new(ForeverPaulraphDEDB)
        session = addon.Session.new(ForeverPaulraphDEDB)
        sniper = addon.Sniper.new(scanner, session)
        seller = addon.Seller.new(scanner, sniper)
        disenchanter = addon.Disenchanter.new(ForeverPaulraphDEDB)
        disenchanter.log:import(DisenchantryDB)
        ui = addon.UI.new(scanner, ForeverPaulraphDEDB, addonName, sniper, session, disenchanter, seller)
        ui.frame:Hide()
        ui:render()
        addon.foreverForge.register(function()
            if sniper.running then return true, "running its Sniper" end
            if seller:active() then return true, "selling reagents" end
            return select(2, scanner:getStatus()), "scanning prices"
        end)
        events:UnregisterEvent("ADDON_LOADED")
        C_Timer.NewTicker(addon.config.tickInterval, function()
            local busy, _, other = addon.foreverForge.busy()
            if busy then
                if select(2, scanner:getStatus()) then
                    scanner:stop(other .. " busy — scan stopped")
                end
            else
                if not sniper.running then scanner:tick() end
            end
            local ok, err = pcall(sniper.tick, sniper)
            if not ok then sniper:recover(err) end
            disenchanter:tick()
            ui:render()
            seller:tick()
        end)
        return
    end
    if not scanner then
        return
    end
    if event == "PLAYER_LOGOUT" then
        ui:commitFields()
        sniper:stop("Logged out")
        return
    elseif event == "AUCTION_HOUSE_SHOW" then
        auctionOpen = true
        scanner:setAuctionOpen(true)
        seller:reset()
        sniper.materials:import()
        if ForeverPaulraphDEDB.autoOpen then ui.frame:Show() end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        auctionOpen = false
        scanner:setAuctionOpen(false)
        seller:reset()
        sniper:stop("AH closed")
        -- Disenchanting goes on away from the Auction House.
        if not ui.disenchantView.frame:IsShown() then ui.frame:Hide() end
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        sniper:confirm(argument)
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        if not seller:onEvent(event, argument) then sniper:purchaseError(argument) end
    elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        seller:notice(argument, ...)
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" or event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_CANCELED" or event == "OWNED_AUCTIONS_UPDATED" then
        seller:onEvent(event, argument)
    elseif not sniper.running and seller:onEvent(event, argument) then
        -- It was the answer to the Sell tab's search.
    else
        local kind = event:find("COMMODITY", 1, true) and "commodity" or "item"
        if not addon.foreverForge.busy() then
            if sniper.running and not sniper.refreshing then
                local ok, err = pcall(sniper.receive, sniper, event, argument)
                if not ok then sniper:recover(err) end
            elseif not event:find("BROWSE_RESULTS", 1, true) then
                scanner:receive(kind, argument)
            end
        end
    end
    ui:render()
end)

SLASH_FOREVERPAULRAPHDE1 = "/prde"
SlashCmdList.FOREVERPAULRAPHDE = function(message)
    if not scanner then
        return
    end
    local command = message:match("^%s*(%S+)")
    if command == "de" or not auctionOpen and not command and not ui.frame:IsShown() then
        ui.frame:Show()
        ui.openDisenchant()
        return
    end
    if not auctionOpen and command and command ~= "debug" and command ~= "stop" then
        return
    end
    if command == "start" then
        ui.frame:Show()
        if not sniper.running then scanner:start() end
    elseif command == "stop" then
        if sniper.running then sniper:stop() else scanner:stop() end
    elseif command == "debug" then
        ui:log()
    elseif ui.frame:IsShown() then
        ui.frame:Hide()
    else
        ui.frame:Show()
    end
    ui:render()
end
