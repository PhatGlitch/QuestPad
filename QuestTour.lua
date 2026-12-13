--------------------------------------------------------------------------------
-- QuestPad Auto-Pilot Multi-Quest Zone Tour (Solo & Party-Aware TSP Optimizer)
-- Builds a zero-backtrack multi-stop loop of active quests & ready turn-ins in
-- your current zone, visualizes numbered stops on the World Map, and auto-advances
-- to the next stop as each objective or turn-in finishes.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local QuestTour = {}
ns.QuestTour = QuestTour

local tourActive = false
local tourStops = {}       -- ordered { questId, title, level, kind, uiMapId, x, y, cont, wx, wy, subtext, isPartyShared }
local tourIndex = 1
local tourZoneMapId = nil
local tourBuiltAt = 0
local syncingPin = false

local function Dist2D(ax, ay, bx, by)
    local dx = (bx or 0) - (ax or 0)
    local dy = (by or 0) - (ay or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function ResolveWorld(uiMapId, nx, ny)
    if not (uiMapId and type(nx) == "number" and type(ny) == "number") then
        return nil, nil, nil
    end
    if C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and type(CreateVector2D) == "function" then
        local ok, cont, wp = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, CreateVector2D(nx, ny))
        if ok and type(cont) == "number" and not ns.IsSecret(cont) and wp and not ns.IsSecret(wp) then
            local wx, wy = ns.SafeNumber(wp.x, nil), ns.SafeNumber(wp.y, nil)
            if wx and wy then return cont, wx, wy end
        end
    end
    return nil, nil, nil
end

local function CollectPartyQuestIdSet()
    local set = {}
    if ns.PartyQuests and type(ns.PartyQuests.GetAllPartyQuestIds) == "function" then
        local ok, res = pcall(ns.PartyQuests.GetAllPartyQuestIds)
        if ok and type(res) == "table" then
            return res
        end
    end
    if ns.charDb and type(ns.charDb.partyQuestsCache) == "table" then
        for _, mem in pairs(ns.charDb.partyQuestsCache) do
            if type(mem) == "table" and type(mem.quests) == "table" then
                for qid in pairs(mem.quests) do
                    if type(qid) == "number" then set[qid] = true end
                end
            end
        end
    end
    return set
end

-- Nearest-neighbor seed + 2-opt local search (O(n^2), n <= 20 => < 0.2ms in Lua 5.1!)
local function OptimizeTourOrder(startX, startY, candidates)
    local n = #candidates
    if n <= 1 then return candidates end

    local used = {}
    local ordered = {}
    local cx, cy = startX, startY

    for _ = 1, n do
        local bestIdx, bestScore = nil, 1e18
        for i = 1, n do
            if not used[i] then
                local c = candidates[i]
                local d = Dist2D(cx, cy, c.wx, c.wy)
                -- Small affinity bonus for party-shared quests & turn-ins near current spot
                if c.isPartyShared then d = d * 0.88 end
                if c.kind == "TURNIN" and d < 350 then d = d * 0.78 end
                if d < bestScore then
                    bestScore = d
                    bestIdx = i
                end
            end
        end
        if not bestIdx then break end
        used[bestIdx] = true
        local chosen = candidates[bestIdx]
        ordered[#ordered + 1] = chosen
        cx, cy = chosen.wx, chosen.wy
    end

    -- 2-opt refinement pass (eliminates crossed backtracking legs!)
    local improved = true
    local passes = 0
    while improved and passes < 8 and #ordered >= 3 do
        improved = false
        passes = passes + 1
        for i = 1, #ordered - 1 do
            local prevX = (i == 1) and startX or ordered[i - 1].wx
            local prevY = (i == 1) and startY or ordered[i - 1].wy
            for j = i + 1, #ordered do
                local a = ordered[i]
                local b = ordered[j]
                local nextNode = ordered[j + 1]
                local before = Dist2D(prevX, prevY, a.wx, a.wy)
                    + (nextNode and Dist2D(b.wx, b.wy, nextNode.wx, nextNode.wy) or 0)
                local after = Dist2D(prevX, prevY, b.wx, b.wy)
                    + (nextNode and Dist2D(a.wx, a.wy, nextNode.wx, nextNode.wy) or 0)
                if after + 15 < before then
                    local lo, hi = i, j
                    while lo < hi do
                        ordered[lo], ordered[hi] = ordered[hi], ordered[lo]
                        lo = lo + 1
                        hi = hi - 1
                    end
                    improved = true
                end
            end
        end
    end

    return ordered
end

local function ApplyCurrentStopToCompass()
    if not tourActive then return end
    local stop = tourStops[tourIndex]
    if not stop then
        QuestTour.Stop(true)
        return
    end
    syncingPin = true
    if ns.QuestData and ns.QuestData.PinQuest and stop.questId then
        ns.QuestData.PinQuest(stop.questId)
    elseif ns.QuestData and ns.QuestData.PinWaypoint then
        ns.QuestData.PinWaypoint({
            title = stop.title,
            subtext = stop.subtext or "",
            uiMapId = stop.uiMapId,
            x = stop.x,
            y = stop.y,
            kind = stop.kind or "OBJECTIVE",
            questId = stop.questId,
        })
    end
    syncingPin = false
    ns.FireCallback("TOUR_UPDATED")
    if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
    if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------
function QuestTour.IsActive()
    return tourActive and #tourStops > 0
end

function QuestTour.GetState()
    if not tourActive or #tourStops == 0 then return nil end
    return {
        active = true,
        index = tourIndex,
        total = #tourStops,
        current = tourStops[tourIndex],
        stops = tourStops,
        zoneMapId = tourZoneMapId,
    }
end

function QuestTour.GetWorldMapTour(viewUiMapId)
    if not tourActive or #tourStops == 0 or not viewUiMapId then return nil end
    if not (ns.NavRouter and ns.NavRouter.WorldToMapPos) then return nil end

    local pts = {}
    for i = tourIndex, #tourStops do
        local st = tourStops[i]
        if st.cont ~= nil and st.wx and st.wy then
            local mx, my = ns.NavRouter.WorldToMapPos(st.cont, st.wx, st.wy, viewUiMapId)
            if mx and my and mx > 0.005 and mx < 0.995 and my > 0.005 and my < 0.995 then
                pts[#pts + 1] = {
                    stopNum = i,
                    isCurrent = (i == tourIndex),
                    x = mx,
                    y = my,
                    title = st.title,
                    kind = st.kind,
                    questId = st.questId,
                    isPartyShared = st.isPartyShared,
                }
            end
        end
    end
    if #pts == 0 then return nil end
    return pts
end

function QuestTour.Start(opts)
    if not (ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetActiveQuests) then
        return false
    end
    local pPos = ns.QuestData.GetPlayerPosition()
    if not (pPos and pPos.uiMapId) then
        ns.Print("|cffffcc00Cannot build Zone Tour here (no outdoor zone position).|r")
        return false
    end

    local pCont = pPos.continentId
    local px = pPos.worldX
    local py = pPos.worldY
    if pCont == nil or not px or not py then
        pCont, px, py = ResolveWorld(pPos.uiMapId, pPos.x or 0.5, pPos.y or 0.5)
    end
    if pCont == nil or not px or not py then
        ns.Print("|cffffcc00Zone Tour requires an outdoor Azeroth zone.|r")
        return false
    end

    local includeContinentNear = (opts and opts.wide == true)
    local activeList = ns.QuestData.GetActiveQuests(true) or {}
    local partySet = CollectPartyQuestIdSet()
    local candidates = {}

    for i = 1, #activeList do
        local q = activeList[i]
        if q and q.questId and q.uiMapId and type(q.x) == "number" and type(q.y) == "number" then
            local cont, wx, wy = ResolveWorld(q.uiMapId, q.x, q.y)
            if cont == pCont and wx and wy then
                local dist = Dist2D(px, py, wx, wy)
                local sameZone = (q.uiMapId == pPos.uiMapId)
                local inScope = sameZone or (includeContinentNear and dist <= 2200) or (dist <= 900)
                if inScope then
                    candidates[#candidates + 1] = {
                        questId = q.questId,
                        title = q.title or ("Quest #" .. q.questId),
                        level = q.level or 0,
                        kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                        uiMapId = q.uiMapId,
                        x = q.x,
                        y = q.y,
                        cont = cont,
                        wx = wx,
                        wy = wy,
                        subtext = q.subtext or q.zoneName or "",
                        isPartyShared = partySet[q.questId] and true or false,
                    }
                end
            end
        end
    end

    -- Fallback: if no quests in immediate zone, widen to 2,800 yd on same continent!
    if #candidates == 0 and not includeContinentNear then
        for i = 1, #activeList do
            local q = activeList[i]
            if q and q.questId and q.uiMapId and type(q.x) == "number" and type(q.y) == "number" then
                local cont, wx, wy = ResolveWorld(q.uiMapId, q.x, q.y)
                if cont == pCont and wx and wy and Dist2D(px, py, wx, wy) <= 2800 then
                    candidates[#candidates + 1] = {
                        questId = q.questId,
                        title = q.title or ("Quest #" .. q.questId),
                        level = q.level or 0,
                        kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                        uiMapId = q.uiMapId,
                        x = q.x,
                        y = q.y,
                        cont = cont,
                        wx = wx,
                        wy = wy,
                        subtext = q.subtext or q.zoneName or "",
                        isPartyShared = partySet[q.questId] and true or false,
                    }
                end
            end
        end
    end

    if #candidates == 0 then
        ns.Print("|cffffcc00No active quest objectives with coordinates found in this zone.|r")
        return false
    end

    if #candidates > 20 then
        table.sort(candidates, function(a, b) return Dist2D(px, py, a.wx, a.wy) < Dist2D(px, py, b.wx, b.wy) end)
        local trimmed = {}
        for i = 1, 20 do trimmed[i] = candidates[i] end
        candidates = trimmed
    end

    tourStops = OptimizeTourOrder(px, py, candidates)
    tourIndex = 1
    tourZoneMapId = pPos.uiMapId
    tourActive = true
    tourBuiltAt = (type(GetTime) == "function") and GetTime() or 0

    local totalYds = 0
    local lx, ly = px, py
    for i = 1, #tourStops do
        totalYds = totalYds + Dist2D(lx, ly, tourStops[i].wx, tourStops[i].wy)
        lx, ly = tourStops[i].wx, tourStops[i].wy
    end

    ns.PlayClickSound(true)
    ns.Print(string.format("|cff00ff96Auto-Pilot Zone Tour started:|r %d stops (%s total). Stop 1: |cff4fd1ff%s|r",
        #tourStops, ns.FormatYards(totalYds), tourStops[1].title))
    ApplyCurrentStopToCompass()
    return true
end

function QuestTour.Stop(completed)
    if not tourActive then return end
    tourActive = false
    tourStops = {}
    tourIndex = 1
    tourZoneMapId = nil
    if completed then
        ns.PlayClickSound(true)
        ns.Print("|cff00ff96Zone Tour Complete!|r All planned stops finished.")
    else
        ns.PlayClickSound(false)
        ns.Print("|cff8899aaAuto-Pilot Zone Tour stopped.|r")
    end
    ns.FireCallback("TOUR_UPDATED")
    if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
    if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
end

function QuestTour.Toggle()
    if tourActive then
        QuestTour.Stop(false)
    else
        QuestTour.Start()
    end
end

function QuestTour.NextStop()
    if not tourActive or #tourStops == 0 then return end
    if tourIndex < #tourStops then
        tourIndex = tourIndex + 1
        ns.PlayClickSound(true)
        ns.Print(string.format("|cff4fd1ffTour Stop %d/%d:|r %s", tourIndex, #tourStops, tourStops[tourIndex].title))
        ApplyCurrentStopToCompass()
    else
        QuestTour.Stop(true)
    end
end

function QuestTour.PrevStop()
    if not tourActive or #tourStops == 0 then return end
    if tourIndex > 1 then
        tourIndex = tourIndex - 1
        ns.PlayClickSound(true)
        ApplyCurrentStopToCompass()
    end
end

-- Auto-advance whenever the current stop's quest completes (objective -> ready turn-in) or leaves the quest log!
local function ReconcileTourProgress()
    if not tourActive or #tourStops == 0 or syncingPin then return end
    if not (ns.QuestData and ns.QuestData.GetActiveQuests) then return end

    local activeById = {}
    local activeList = ns.QuestData.GetActiveQuests(false) or {}
    for i = 1, #activeList do
        local q = activeList[i]
        if q and q.questId then
            activeById[q.questId] = q
        end
    end

    local advanced = false
    while tourIndex <= #tourStops do
        local st = tourStops[tourIndex]
        local live = st and st.questId and activeById[st.questId] or nil
        if not live then
            -- Quest turned in or abandoned -> advance!
            tourIndex = tourIndex + 1
            advanced = true
        elseif st.kind == "OBJECTIVE" and live.isComplete then
            -- Objective just finished! Update stop or advance to next objective before returning to town
            local refreshed = ns.QuestData.ResolveQuestLocation and ns.QuestData.ResolveQuestLocation(live.questId, live.isComplete, live.objectives)
            if refreshed and refreshed.uiMapId and refreshed.x and refreshed.y then
                local cont, wx, wy = ResolveWorld(refreshed.uiMapId, refreshed.x, refreshed.y)
                if cont and wx and wy then
                    -- Push the newly-ready turn-in to the end of the tour so you finish nearby kills first!
                    tourStops[#tourStops + 1] = {
                        questId = live.questId,
                        title = live.title,
                        level = live.level or st.level,
                        kind = "TURNIN",
                        uiMapId = refreshed.uiMapId,
                        x = refreshed.x,
                        y = refreshed.y,
                        cont = cont,
                        wx = wx,
                        wy = wy,
                        subtext = refreshed.subtext or "",
                        isPartyShared = st.isPartyShared,
                    }
                end
            end
            tourIndex = tourIndex + 1
            advanced = true
        else
            break
        end
    end

    if tourIndex > #tourStops then
        QuestTour.Stop(true)
    elseif advanced then
        local nxt = tourStops[tourIndex]
        ns.PlayClickSound(true)
        ns.Print(string.format("|cff00ff96Tour Auto-Advance (%d/%d):|r |cff4fd1ff%s|r", tourIndex, #tourStops, nxt.title))
        ApplyCurrentStopToCompass()
    end
end

ns.RegisterCallback("QUESTDATA_UPDATED", ReconcileTourProgress)
ns.RegisterCallback("PIN_CHANGED", function()
    if tourActive and not syncingPin then
        -- If the player manually pinned a completely different quest outside the tour, keep tour paused/clear cleanly
        local cur = tourStops[tourIndex]
        local pinned = ns.QuestData and ns.QuestData.GetPinnedQuestId and ns.QuestData.GetPinnedQuestId()
        local wp = ns.QuestData and ns.QuestData.GetPinnedWaypoint and ns.QuestData.GetPinnedWaypoint()
        if wp or (cur and pinned and pinned ~= cur.questId) then
            tourActive = false
            tourStops = {}
            tourIndex = 1
            ns.FireCallback("TOUR_UPDATED")
            if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
        end
    end
end)
