-- Draws the real addon window with stand-in widgets, to check a layout without the game.
--   nvim --clean -l .claude/skills/improve-sniper/scripts/preview.lua [found|searching|budget|forge|stopped|disenchant|salvager|newsession|sell|limits]
-- Writes .scratch/preview/<state>.html, and <state>.png when Edge or Chrome is installed.
-- Approximate: the font is wider than the game's, long lines wrap even where the game cuts them off, buttons
-- without a size and checkboxes are not drawn, and the other tabs are empty.
local state = arg[1] or "found"
StaticPopupDialogs = {}
local addon={} addon.auction={ready=function() return true end}
local views = {SessionView = true, WatchView = true, ExportView = true, ForeverForge = true, Auction = true, ForeverPaulraphDE = true}
for file in io.lines("ForeverPaulraphDE/ForeverPaulraphDE.toc") do
    local name = file:match("^([A-Za-z]+)%.lua")
    if name and not views[name] then assert(loadfile("ForeverPaulraphDE/" .. name .. ".lua"))("ForeverPaulraphDE", addon) end
end
addon.foreverForge={detect=function() return false end,busy=function() return false end}
unpack=unpack or table.unpack; time=os.time; GetMoney=function() return 500000 end GetTime=function() return 0 end; GetAddOnMetadata=function() return "1.2.5" end
InCombatLockdown=function() return false end UnitCastingInfo=function() end IsPlayerSpell=function() return true end date=os.date NUM_BAG_SLOTS=0
C_UnitAuras={GetPlayerAuraBySpellID=function() return state ~= "salvager" and {} or nil end} GetSpellInfo=function() return "Disenchant" end
local bagItems={{"Runecloth Belt",2,53},{"Runecloth Belt",2,53},{"Swashbuckler's Gloves of Arcane Protection",2,53},{"Burnside Rifle of Defense",2,58,2},{"Nightshade Gloves of Spirit",2,58},{"Truestrike Shoulders",3,63},{"Emerald Vambraces",2,57}}
GetItemInfo=function(link) local id=type(link)=="number" and link or tonumber(link:match("%d+")); local i=bagItems[id] if i then return i[1],link,i[2],i[3],50,"","",1,"INVTYPE_HAND",1,1,i[4] or 4 end if id==20725 then return "Nexus Crystal" end end
C_Container={GetContainerNumSlots=function() return #bagItems end,GetContainerItemInfo=function(_,s) return {hyperlink="item:"..s} end}
ClearOverrideBindings=function() end SetOverrideBindingClick=function() end UIParent={}; STANDARD_TEXT_FONT="f"
local all,order={},0; local M={}
local function new(kind,parent) order=order+1; local w=setmetatable({kind=kind,parent=parent,x=0,y=0,shown=true,scripts={},o=order,size=10},{__index=function(_,k) if k=="color" or k=="bg" or k=="border" or k=="text" or k=="w" or k=="h" or k=="align" or k=="layer" or k=="center" then return nil end return M[k] or function() end end}); all[#all+1]=w; return w end
function M:CreateFontString() return new("text",self) end
function M:CreateTexture(_,layer) local t=new("tex",self); t.layer=layer; return t end
CreateFrame=function(k,_,p) return new(k,p) end
function M:SetPoint(a,b,c,d,e) if type(b)=="number" then self.x,self.y=b,c elseif d then self.x,self.y=d,e end if a=="CENTER" then self.center=true; if not d then self.x,self.y=0,0 end end end
function M:SetSize(w,h) self.w,self.h=w,h end function M:SetWidth(w) self.w=w end function M:SetHeight(h) self.h=h end
function M:SetText(v) self.text=tostring(v) end function M:GetText() return self.text end
function M:SetFont(_,s) self.size=s end function M:SetTextColor(r,g,b) self.color={r,g,b} end function M:SetJustifyH(a) self.align=a end
function M:SetColorTexture(r,g,b) self.bg={r,g,b} end function M:SetBackdropColor(r,g,b) self.bg={r,g,b} end function M:SetBackdropBorderColor(r,g,b) self.border={r,g,b} end
function M:SetScript(n,f) self.scripts[n]=f end function M:IsShown() return self.shown end function M:Show() self.shown=true end function M:Hide() self.shown=false end
function M:IsVisible() local w=self while w and w.kind do if not w.shown then return false end w=w.parent end return true end
function M:HasFocus() return false end
function M:GetHighlightTexture() return new("hl",self) end function M:GetChildren() end function M:IsEnabled() return true end function M:SetShown(v) self.shown=not not v end
local function view(f) return {frame=f,height=500,render=function() end} end
for _,n in ipairs{"SessionView","WatchView"} do addon[n]={new=view} end
local db=addon.model.initialize({}); local P={[11176]=2200,[16204]=2153,[16202]=10683,[16203]=30300,[14343]=7590,[14344]=19800}
for id,p in pairs(P) do db.prices[id]={price=p,at=time()-40} end
db.profitPercent=8; db.sessionBudget=30; db.nativeSessions={{budget=300000,started=1,ended=2,spent=143391,revenue=160000,purchases={},pending={}}}; db.soundFocus=1; db.profitMode["Armor56–60"]="silver"; db.profitMode["Weapons51–55"]="percent"; db.tierPercent["Weapons51–55"]=10; db.profitMode["Weapons56–60"]="silver"; db.minProfit["Weapons56–60"]=100
local sc=addon.Scanner.new(db); local se=addon.Session.new(db); local tracker=addon.Disenchanter.new(db); local sn=addon.Sniper.new(sc,se); local ui=addon.UI.new(sc,db,"x",sn,se,tracker,addon.Seller.new(sc,sn)); 
local sniper, session = ui.sniper, db.nativeSessions[1]
db.buyKey = "F9"
tracker.data.waitingFrom = 0
for i = 1, 23 do session.purchases[i] = {id = 500 + i, key = {itemID = 500 + i}, name = "Bought " .. i, group = "Armor", level = 48, cost = 13326, revenue = 15000, at = time() - 60} end
sniper.running, sniper.refreshAt, sniper.status, session.ended = true, 60, "Searching", nil
if state == "found" then
    sniper.status, sniper.candidate = "Opportunity ready", {name = "Swashbuckler's Gloves of Arcane Protection", group = "Armor", level = 46, cost = 9389, revenue = 10973}
elseif state == "budget" then
    sniper.status, sniper.paused, session.spent = "Out of budget", {at = -34, short = "budget", needed = 9460}, 296490
elseif state == "forge" then
    sniper.status, sniper.paused = "Paused for ForeverForge", {at = -65, reason = "its sniper is running"}
elseif state == "stopped" then
    sniper.running, sniper.status, session.ended = false, "Stopped", 2
elseif state == "disenchant" or state == "salvager" or state == "newsession" then
    sniper.running, sniper.status, session.ended = false, "Stopped", 2
    db.disenchantKey = "F8"
    for i = 1, 5 do session.purchases[i] = {id = i, key = {itemID = i}, name = bagItems[i][1], cost = i == 4 and 33900 or 9900, at = time() - i} end
    for i = 1, 60 do tracker.log:record({id = 90, name = "x", quality = 2, itemLevel = 53, class = 4, tier = "Armor46–50", purchase = {cost = 9400, id = 100 + i}}, i % 5 == 0 and {[16202] = 2} or i == 7 and {[20725] = 1} or {[11176] = 4}, i > 3) end
    tracker.data.sessions[1].started = time() - 260
    if state == "newsession" then tracker.log:close(); tracker.log:clearWaiting() end
    ui.frame:Show()
    ui.openDisenchant()
elseif state == "limits" then
    sniper.running, sniper.status, session.ended = false, "Stopped", 2
    db.disenchant.tiers["Armor56–60"] = {salvager = {count = 41, materials = {[16204] = {total = 41 * 2.4}, [16203] = {total = 41 * 0.5}}}}
    for i, item in ipairs({{"Nightshade Helmet", 62, 7, 2}, {"Wicked Leather Belt", 58, 6, 1.5}, {"Runecloth Belt", 51, 21, 3}, {"Swashbuckler's Gloves of Arcane Protection", 52, 5, 2.8}, {"Warmonger's Gauntlets", 63, 9, 6}}) do
        db.disenchant.items[i .. ":2:" .. item[2] .. ":4:salvager"] = {name = item[1], count = item[3], materials = {[16204] = {total = item[3] * item[4]}}}
    end
    ui.frame:Show()
    ui.openLimits()
elseif state == "sell" then
    sniper.running, sniper.status, session.ended = false, "Stopped", 2
    local seller = ui.sellView.seller
    sc.opened = true
    C_AuctionHouse = {CalculateCommodityDeposit = function() return 1 end}
    GetItemCount = function(id) return ({[11176] = 412, [16204] = 342, [16203] = 41, [16202] = 31, [14344] = 2})[id] or 0 end
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end
    C_Container.GetContainerItemInfo = function(_, i) return {itemID = ({11176, 16204, 16203, 16202, 14344})[i], stackCount = ({212, 342, 41, 31, 2})[i]} end
    for day = 1, 5 do for id, price in pairs({[11176] = 2250, [16204] = 2100, [16203] = 30900, [16202] = 10800, [14344] = 20600}) do db.priceDays[id][addon.Materials.today() - day] = {sum = price, count = 1} end end
    for id, book in pairs({[11176] = {2200, 20, 300}, [16204] = {2153, 0, 410}, [16203] = {30300, 2, 30}, [16202] = {10683, 0, 90}, [14344] = {19300, 0, 4}}) do seller.books[id] = {at = 0, low = book[1], mine = book[2], mineAtLow = book[2], othersAtLow = book[3]} end
    db.sell.last[11176], db.sell.last[16203] = {price = 2200, others = 300}, {price = 30300, others = 10}
    seller.owned = {{auction = 1, id = 11176, name = "Dream Dust", quantity = 10, price = 2390}}
    seller.status, db.sellKey = "Posted 2 Greater Eternal Essence", "F7"
    ui.frame:Show()
    ui.openSell()
else
    assert(state == "searching", "unknown state: " .. state)
end
ui:render()
local function css(c) return c and string.format("rgb(%d,%d,%d)",c[1]*255,c[2]*255,c[3]*255) or "transparent" end
local function pos(w) local x,y,p=w.x,w.y,w.parent; while p and p.kind do x,y=x+p.x,y+p.y; p=p.parent end return x,-y end
local function vis(w) while w and w.kind do if not w.shown then return false end w=w.parent end return true end
ui.frame.x,ui.frame.y=0,0; local out={"<body style='margin:0;background:#17191f;font-family:Verdana;white-space:pre-line;zoom:2'>"}
for _,w in ipairs(all) do if vis(w) and w~=ui.frame and not (w.kind=="Button" and not w.w) then local x,y=pos(w); local s
 if w.kind=="tex" and w.bg then s=string.format("<div style='position:absolute;left:%gpx;top:%gpx;width:%gpx;height:%gpx;background:%s'></div>",x,y,w.w or 0,w.h or 0,css(w.bg))
 elseif w.kind=="Button" then s=string.format("<div style='position:absolute;box-sizing:border-box;left:%gpx;top:%gpx;width:%gpx;height:%gpx;background:%s;border:1px solid %s'></div>",x,y,w.w,w.h or 22,css(w.bg),css(w.border))
 elseif w.kind=="EditBox" then s=string.format("<div style='position:absolute;box-sizing:border-box;left:%gpx;top:%gpx;width:%gpx;height:20px;background:#000;border:1px solid #666;text-align:center;font-size:12px;line-height:18px;color:%s'>%s</div>",x-5,y,w.w+5,css(w.color or {1,1,1}),w.text or "")
 elseif w.kind=="text" and w.text then if w.parent.kind=="Button" and w.center then s=string.format("<div style='position:absolute;left:%gpx;top:%gpx;width:%gpx;line-height:%gpx;text-align:center;font-size:10px;color:%s'>%s</div>",x-w.x,y+w.y,w.parent.w,w.parent.h or 22,css(w.color),w.text)
  else s=string.format("<div style='position:absolute;left:%gpx;top:%gpx;width:%gpx;text-align:%s;font-size:%gpx;color:%s'>%s</div>",x,y,w.w or 100,(w.align or "LEFT"):lower(),w.size,css(w.color),w.text) end end
 out[#out+1]=s end end
vim.fn.mkdir(".scratch/preview", "p")
local path = vim.fn.fnamemodify(".scratch/preview/" .. state, ":p"):gsub("\\", "/")
local f = assert(io.open(path .. ".html", "wb"))
f:write("<meta charset=utf-8>" .. table.concat(out, "\n"))
f:close()
io.write(path .. ".html\n")
for _, browser in ipairs({"C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", "C:/Program Files/Google/Chrome/Application/chrome.exe", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}) do
    if vim.uv.fs_stat(browser) then
        vim.fn.delete(path .. ".png")
        vim.system({browser, "--headless", "--disable-gpu", "--hide-scrollbars", "--window-size=1700,1450", "--screenshot=" .. path .. ".png", "file:///" .. path .. ".html"}, {timeout = 40000}):wait()
        io.write(vim.uv.fs_stat(path .. ".png") and path .. ".png\n" or "No screenshot: open the html file instead.\n")
        break
    end
end
