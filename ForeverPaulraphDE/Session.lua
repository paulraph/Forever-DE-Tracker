local _, addon = ...
local Session = {}
Session.__index = Session
addon.Session = Session

function Session.new(db)
    db.nativeSessions = type(db.nativeSessions) == "table" and db.nativeSessions or {}
    for _, session in ipairs(db.nativeSessions) do
        session.pending = session.pending or {}
        session.failed = type(session.failed) == "table" and session.failed or nil
        session.skipped = type(session.skipped) == "table" and session.skipped or nil
        session.ended = session.ended or time()
    end
    if db.nativePending then
        local current = db.nativeSessions[1]
        if not current then
            current = {started = time(), ended = time(), budget = db.nativePending.cost, spent = 0, revenue = 0, purchases = {}, pending = {}}
            table.insert(db.nativeSessions, 1, current)
        end
        table.insert(current.pending, db.nativePending)
        db.nativePending = nil
    end
    return setmetatable({db = db}, Session)
end

function Session:current()
    return self.db.nativeSessions[1]
end

local function validBudget(gold)
    return gold and gold >= 1 and gold <= 10000 and gold == math.floor(gold)
end

function Session:start(gold)
    if not validBudget(gold) then return false, "Enter a budget of 1–10000 gold" end
    self:finish()
    table.insert(self.db.nativeSessions, 1, {budget = gold * 10000, started = time(), spent = 0, revenue = 0, reported = 0, reportedProfit = 0, purchases = {}, pending = {}})
    self.reportedIDs = {}
    for i = #self.db.nativeSessions, 21, -1 do
        if #self.db.nativeSessions[i].pending == 0 then table.remove(self.db.nativeSessions, i) end
    end
    return true
end

-- What continuing the last session with this budget would leave to spend, or nil without a session.
function Session:continuable(gold)
    local current = self:current()
    return current and math.max(0, gold * 10000 - current.spent - self:reserved(current)) or nil
end

-- Reopens the last session. gold is its new total budget, so earlier purchases count towards it.
function Session:continue(gold)
    if not validBudget(gold) then return false, "Enter a budget of 1–10000 gold" end
    local left = self:continuable(gold)
    if not left then return false, "No session to continue" end
    if left <= 0 then return false, "Budget already used — raise it to continue" end
    local current = self:current()
    current.budget, current.ended = gold * 10000, nil
    return true
end

-- Changes the total budget of the open session.
function Session:setBudget(gold)
    local current = self:current()
    if not current or current.ended then return false, "No session is running" end
    if not validBudget(gold) then return false, "Enter a budget of 1–10000 gold" end
    current.budget = gold * 10000
    return true
end

-- Remembers a skipped item for the rest of the session, by item and price.
function Session:skip(identity, price)
    local current = self:current()
    if not current then return end
    current.skipped = current.skipped or {}
    current.skipped[identity] = math.min(price, tonumber(current.skipped[identity]) or price)
end

-- True unless the item is now cheaper than when it was skipped.
function Session:isSkipped(identity, price)
    local current = self:current()
    local skipped = current and current.skipped and tonumber(current.skipped[identity])
    return skipped ~= nil and price >= skipped
end

function Session:finish()
    local current = self:current()
    if current and not current.ended then current.ended = time() end
    return true
end

function Session:merge(index)
    local sessions = self.db.nativeSessions
    local newer, older = sessions[index - 1], sessions[index]
    if not newer or not older or not newer.ended or not older.ended or #newer.pending > 0 or #older.pending > 0 then
        return false, "Review both ended sessions before merging"
    end
    newer.started = math.min(newer.started, older.started)
    newer.ended = math.max(newer.ended, older.ended)
    newer.budget = newer.budget + older.budget
    newer.spent = newer.spent + older.spent
    newer.revenue = newer.revenue + older.revenue
    newer.reported = (newer.reported or 0) + (older.reported or 0)
    newer.reportedProfit = (newer.reportedProfit or 0) + (older.reportedProfit or 0)
    for _, entry in ipairs(older.purchases) do table.insert(newer.purchases, entry) end
    table.sort(newer.purchases, function(a, b) return a.at > b.at end)
    table.remove(sessions, index)
    return true
end

function Session:reserved(session)
    local total = 0
    for _, entry in ipairs(session.pending) do total = total + entry.cost end
    return total
end

function Session:available()
    local current = self:current()
    if not current or current.ended then return 0 end
    return math.max(0, current.budget - current.spent - self:reserved(current))
end

function Session:remaining()
    return self:available()
end

function Session:hasAuction(id)
    for _, session in ipairs(self.db.nativeSessions) do
        for _, entry in ipairs(session.pending) do if entry.id == id then return true end end
        for _, entry in ipairs(session.purchases) do if entry.id == id then return true end end
        for _, entry in ipairs(session.failed or {}) do if entry.id == id and not entry.retry then return true end end
    end
    return false
end

-- Counts an opportunity shown to the player, once per auction.
function Session:report(entry)
    local current = self:current()
    if not current or current.ended or not entry.id then return end
    self.reportedIDs = self.reportedIDs or {}
    if self.reportedIDs[entry.id] then return end
    self.reportedIDs[entry.id] = true
    current.reported = (current.reported or 0) + 1
    current.reportedProfit = (current.reportedProfit or 0) + entry.revenue - entry.cost
end

function Session:reserve(entry)
    if entry.cost > self:remaining() or self:hasAuction(entry.id) then return false end
    self:takeFailed(entry.id)
    table.insert(self:current().pending, entry)
    return true
end

-- Removes and returns a failed purchase and its session.
function Session:takeFailed(id)
    for _, session in ipairs(self.db.nativeSessions) do
        for i, entry in ipairs(session.failed or {}) do
            if entry.id == id then return table.remove(session.failed, i), session end
        end
    end
end

-- Frees the budget of a purchase the game refused. It is remembered in case a confirmation still arrives.
-- retry allows the same listing to be offered again.
function Session:release(id, retry)
    for _, session in ipairs(self.db.nativeSessions) do
        for i, entry in ipairs(session.pending) do
            if entry.id == id then
                table.remove(session.pending, i)
                entry.retry = retry or nil
                session.failed = session.failed or {}
                table.insert(session.failed, 1, entry)
                while #session.failed > 100 do table.remove(session.failed) end
                return true
            end
        end
    end
    return false
end

function Session:settle(session, entry, purchased)
    for i, pending in ipairs(session.pending) do
        if pending == entry then
            table.remove(session.pending, i)
            if purchased then
                session.spent = session.spent + entry.cost
                session.revenue = session.revenue + entry.revenue
                entry.at = entry.requestedAt or time()
                table.insert(session.purchases, 1, entry)
                if self.onPurchase then self.onPurchase(entry) end
            end
            return true
        end
    end
    return false
end

function Session:confirm(id)
    if type(id) ~= "number" then return false end
    for _, session in ipairs(self.db.nativeSessions) do
        for _, entry in ipairs(session.pending) do
            if entry.id == id then return self:settle(session, entry, true) end
        end
    end
    local entry, session = self:takeFailed(id)
    if not entry then return false end
    table.insert(session.pending, entry)
    return self:settle(session, entry, true)
end

function Session:review(session, entry, purchased)
    if not session or not session.ended then return false end
    return self:settle(session, entry, purchased)
end
