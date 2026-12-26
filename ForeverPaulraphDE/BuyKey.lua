local _, addon = ...
local KeyBinding = addon.KeyBinding
local BuyKey = {name = KeyBinding.name}
addon.BuyKey = BuyKey
local buttonName = "ForeverPaulraphDEBuyButton"

-- A key chosen by the player (db.buyKey) that buys the found item. It is bound only while the Sniper runs.
-- One press is one purchase at most.
function BuyKey.new(sniper, purchase)
    local target = CreateFrame("Button", buttonName, UIParent)
    target:RegisterForClicks("AnyDown")
    target:SetScript("OnClick", purchase)
    return KeyBinding.new({db = sniper.scanner.db, setting = "buyKey", label = "Buy key", target = target, name = buttonName,
        wanted = function() return sniper.running end})
end

-- The key while it is switched on.
function BuyKey.active(db)
    return KeyBinding.active(db, "buyKey")
end
