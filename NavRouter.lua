--------------------------------------------------------------------------------
-- QuestPad Multimodal A* GPS Router (Fastest vs. Safest / Common-Sense Modes)
-- Computes road-following paths & transit legs (Gryphons/Wind Riders, Boats,
-- Zeppelins, Deeprun Tram, Portals) across Eastern Kingdoms & Kalimdor.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local NavRouter = {}
ns.NavRouter = NavRouter

--------------------------------------------------------------------------------
-- Constants & State
--------------------------------------------------------------------------------
local BUCKET_SIZE       = 250.0
local WALK_SPEED_FOOT   = 7.0
local WALK_SPEED_M60    = 11.2
local WALK_SPEED_M100   = 14.0
local DIRECT_CUT_FAST   = 260.0   -- Fastest mode can cut straight off-road within 260 yd
local DIRECT_CUT_SAFE   = 95.0    -- Safest mode prefers paved roads until within 95 yd
local ROUTE_RECALC_SEC  = 2.2
local OFF_PATH_RECALC   = 110.0

local graphBuilt = false
local nodeMap = {}       -- [idx] = continent (0 or 1)
local nodeX = {}         -- [idx] = world x (north)
local nodeY = {}         -- [idx] = world y (west)
local nodeKind = {}      -- [idx] = "ROAD" | "TAXI" | "DOCK" | "PORTAL"
local nodeRef = {}       -- [idx] = taxiId / dockId / portalIdx
local nodeMinLv = {}     -- [idx] = min recommended zone level
local nodeFaction = {}   -- [idx] = "Alliance" | "Horde" | nil (city/town guard ownership)
local adjTo = {}         -- [idx] = { toIdx, ... }
local adjDist = {}       -- [idx] = { yardsOrSec, ... }
local adjKind = {}       -- [idx] = { "ROAD"|"CONN"|"FLIGHT"|"BOAT"|"ZEPPELIN"|"TRAM"|"PORTAL", ... }
local adjMeta = {}       -- [idx] = { extra table or nil, ... }
local spatialBuckets = { [0] = {}, [1] = {} }
local totalNodes = 0

local cachedRoute = nil
local cachedKey = nil
local cachedAt = 0

--------------------------------------------------------------------------------
-- Safe Helpers & World Coordinate Conversions
--------------------------------------------------------------------------------
local function GetPlayerFaction()
    if type(UnitFactionGroup) == "function" then
        local ok, fac = pcall(UnitFactionGroup, "player")
        if ok then
            local s = ns.SafeString(fac, "")
            if s == "Alliance" or s == "Horde" then return s end
        end
    end
    return "Alliance"
end

local function GetPlayerLevelSafe()
    if type(UnitLevel) == "function" then
        local ok, lv = pcall(UnitLevel, "player")
        if ok then
            local n = ns.SafeNumber(lv, 0)
            if n > 0 then return n end
        end
    end
    return 60
end

local function EstimateWalkSpeed()
    if type(GetUnitSpeed) == "function" then
        local ok, spd = pcall(GetUnitSpeed, "player")
        if ok then
            local s = ns.SafeNumber(spd, 0)
            if s >= 12.5 then return WALK_SPEED_M100 end
            if s >= 9.5 then return WALK_SPEED_M60 end
        end
    end
    local lv = GetPlayerLevelSafe()
    if lv >= 60 then return WALK_SPEED_M100 end
    if lv >= 40 then return WALK_SPEED_M60 end
    return WALK_SPEED_FOOT
end

function NavRouter.IsEnabled()
    return not (ns.db and ns.db.gps and ns.db.gps.enabled == false)
end

function NavRouter.GetMode()
    local m = (ns.db and ns.db.gps and ns.db.gps.mode) or "SAFE"
    if m == "FAST" then return "FAST" end
    return "SAFE"
end

function NavRouter.SetMode(mode, silent)
    if not (ns.db and ns.db.gps) then return end
    local target = (string.upper(tostring(mode or "")) == "FAST") and "FAST" or "SAFE"
    ns.db.gps.mode = target
    NavRouter.Invalidate()
    if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
    if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    if not silent then
        ns.Print("GPS Routing Mode: " .. (target == "SAFE"
            and "|cff00ff96Safest / Common-Sense|r (sticks to roads, avoids danger zones & enemy towns)"
            or "|cffffd100Shortest / Fastest|r (raw fastest travel time)"))
    end
end

function NavRouter.Invalidate()
    cachedRoute = nil
    cachedKey = nil
    cachedAt = 0
end

-- Convert (uiMapId, x 0..1 or 0..100, y 0..1 or 0..100) -> continentId (0 or 1), wx (north), wy (west)
function NavRouter.MapPosToWorld(uiMapId, mx, my)
    if not uiMapId or type(mx) ~= "number" or type(my) ~= "number" then return nil end
    local nx, ny = mx, my
    if nx > 1.0 or ny > 1.0 then
        nx = nx / 100.0
        ny = ny / 100.0
    end
    if C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and type(CreateVector2D) == "function" then
        local ok, contId, wp = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, CreateVector2D(nx, ny))
        if ok and wp then
            local c = ns.SafeNumber(contId, -1)
            local wx = ns.SafeNumber(wp.x, nil)
            local wy = ns.SafeNumber(wp.y, nil)
            if (c == 0 or c == 1) and wx and wy then
                return c, wx, wy
            end
        end
    end
    return nil
end

-- Convert (continentId, wx, wy) -> uiMapId normalized (x 0..1, y 0..1)
function NavRouter.WorldToMapPos(contId, wx, wy, targetUiMapId)
    if not contId or not wx or not wy or not targetUiMapId then return nil end
    if C_Map and type(C_Map.GetMapPosFromWorldPos) == "function" and type(CreateVector2D) == "function" then
        local ok, _, mp = pcall(C_Map.GetMapPosFromWorldPos, contId, CreateVector2D(wx, wy), targetUiMapId)
        if ok and mp then
            local mx = ns.SafeNumber(mp.x, nil)
            local my = ns.SafeNumber(mp.y, nil)
            if mx and my then
                return mx, my
            end
        end
    end
    return nil
end

-- Get player's live world position (continentId, wx, wy)
function NavRouter.GetPlayerWorldPos(playerPos)
    if type(UnitPosition) == "function" then
        local ok, py, px, _, instId = pcall(UnitPosition, "player")
        if ok then
            local c = ns.SafeNumber(instId, -1)
            local wx = ns.SafeNumber(py, nil)
            local wy = ns.SafeNumber(px, nil)
            if (c == 0 or c == 1) and wx and wy then
                return c, wx, wy
            end
        end
    end
    if playerPos and playerPos.uiMapId and playerPos.x and playerPos.y then
        return NavRouter.MapPosToWorld(playerPos.uiMapId, playerPos.x, playerPos.y)
    end
    return nil
end

--------------------------------------------------------------------------------
-- Per-Character Unlocked Flight Path Tracking
--------------------------------------------------------------------------------
local function GetKnownTaxiSet()
    if not ns.charDb then return nil, 0 end
    ns.charDb.knownTaxiNodes = ns.charDb.knownTaxiNodes or {}
    local count = 0
    for _ in pairs(ns.charDb.knownTaxiNodes) do
        count = count + 1
    end
    return ns.charDb.knownTaxiNodes, count
end

local function NormTaxiName(s)
    if type(s) ~= "string" then return "" end
    local clean = string.lower(s)
    clean = string.gsub(clean, ",.*$", "")
    clean = string.gsub(clean, "^the%s+", "")
    clean = string.gsub(clean, "[^%w%s]", "")
    clean = string.gsub(clean, "%s+", " ")
    clean = string.gsub(clean, "^%s+", "")
    clean = string.gsub(clean, "%s+$", "")
    return clean
end

local function SyncKnownTaxiNodesFromMap()
    if type(NumTaxiNodes) ~= "function" or type(TaxiNodeName) ~= "function" or type(TaxiNodeGetType) ~= "function" then
        return
    end
    local T = ns.NavTransit
    if not (T and T.taxiNodes and ns.charDb) then return end
    ns.charDb.knownTaxiNodes = ns.charDb.knownTaxiNodes or {}

    local okN, num = pcall(NumTaxiNodes)
    num = okN and ns.SafeNumber(num, 0) or 0
    if num <= 0 then return end

    local nameLookup = {}
    local pFac = GetPlayerFaction()
    for nodeId, info in pairs(T.taxiNodes) do
        if not info.faction or info.faction == pFac then
            nameLookup[NormTaxiName(info.name)] = nodeId
        end
    end

    local learned = 0
    for i = 1, num do
        local okT, nType = pcall(TaxiNodeGetType, i)
        local tStr = okT and ns.SafeString(nType, "NONE") or "NONE"
        if tStr == "CURRENT" or tStr == "REACHABLE" then
            local okName, rawName = pcall(TaxiNodeName, i)
            local nm = okName and NormTaxiName(ns.SafeString(rawName, "")) or ""
            local matchedId = (nm ~= "") and nameLookup[nm] or nil
            if matchedId and not ns.charDb.knownTaxiNodes[matchedId] then
                ns.charDb.knownTaxiNodes[matchedId] = true
                learned = learned + 1
            end
        end
    end
    if learned > 0 then
        NavRouter.Invalidate()
    end
end

local function IsTaxiNodeUsable(nodeId, nodeInfo, playerFaction, knownSet, knownCount)
    if not nodeInfo then return false end
    if nodeInfo.faction and nodeInfo.faction ~= playerFaction then
        return false
    end
    if nodeInfo.class then
        local _, engClass = (type(UnitClass) == "function") and UnitClass("player") or nil, nil
        if engClass and string.upper(engClass) ~= string.upper(nodeInfo.class) then
            return false
        end
    end
    local onlyKnown = not (ns.db and ns.db.gps and ns.db.gps.onlyKnownFlights == false)
    if onlyKnown and knownCount > 0 then
        return (knownSet and knownSet[nodeId]) and true or false
    end
    return true
end

--------------------------------------------------------------------------------
-- Zone Level & Enemy Town Classification (For Safest Mode!)
--------------------------------------------------------------------------------
local function ClassifyWorldPoint(contId, wx, wy)
    local T = ns.NavTransit
    if not T then return 1, nil end

    -- 1) Determine tightest-fitting zone bounding box -> zone minimum level & capital faction
    local bestArea = 1e18
    local minLv = 1
    local cityFac = nil
    for _, z in pairs(T.zones or {}) do
        if z.map == contId and wx >= z.minX and wx <= z.maxX and wy >= z.minY and wy <= z.maxY then
            local area = (z.maxX - z.minX) * (z.maxY - z.minY)
            if z.city then
                cityFac = z.city
                if area < bestArea then
                    bestArea = area
                    minLv = 1
                end
            elseif area < bestArea then
                bestArea = area
                minLv = z.low or 1
            end
        end
    end

    -- 2) Check proximity (<= 240 yd) to any faction-owned Flight Master town
    if not cityFac then
        local bestR2 = 240 * 240
        for _, tn in pairs(T.taxiNodes or {}) do
            if tn.map == contId and tn.faction then
                local dx = wx - tn.x
                local dy = wy - tn.y
                local d2 = dx * dx + dy * dy
                if d2 < bestR2 then
                    bestR2 = d2
                    cityFac = tn.faction
                end
            end
        end
    end

    return minLv, cityFac
end

--------------------------------------------------------------------------------
-- Unified Multimodal Graph Builder (Lazy One-Time Init)
--------------------------------------------------------------------------------
local function BucketKey(bx, by)
    return bx * 100000 + by
end

local function AddNode(contId, wx, wy, kind, ref)
    totalNodes = totalNodes + 1
    local id = totalNodes
    nodeMap[id] = contId
    nodeX[id] = wx
    nodeY[id] = wy
    nodeKind[id] = kind
    nodeRef[id] = ref
    local lv, fac = ClassifyWorldPoint(contId, wx, wy)
    nodeMinLv[id] = lv
    nodeFaction[id] = fac
    adjTo[id] = {}
    adjDist[id] = {}
    adjKind[id] = {}
    adjMeta[id] = {}

    if kind == "ROAD" and (contId == 0 or contId == 1) then
        local bx = math.floor(wx / BUCKET_SIZE)
        local by = math.floor(wy / BUCKET_SIZE)
        local bk = BucketKey(bx, by)
        local list = spatialBuckets[contId][bk]
        if not list then
            list = {}
            spatialBuckets[contId][bk] = list
        end
        list[#list + 1] = id
    end
    return id
end

local function AddDirectedEdge(u, v, val, kind, meta)
    local t = adjTo[u]
    local n = #t + 1
    t[n] = v
    adjDist[u][n] = val
    adjKind[u][n] = kind
    adjMeta[u][n] = meta
end

local function FindNearestRoadNodes(contId, wx, wy, maxRadius, maxCount)
    local buckets = spatialBuckets[contId]
    if not buckets then return {} end
    local bx0 = math.floor(wx / BUCKET_SIZE)
    local by0 = math.floor(wy / BUCKET_SIZE)
    local step = math.ceil((maxRadius or 600) / BUCKET_SIZE)
    local maxR2 = (maxRadius or 600) * (maxRadius or 600)
    local found = {}

    for ox = -step, step do
        for oy = -step, step do
            local list = buckets[BucketKey(bx0 + ox, by0 + oy)]
            if list then
                for i = 1, #list do
                    local id = list[i]
                    local dx = wx - nodeX[id]
                    local dy = wy - nodeY[id]
                    local d2 = dx * dx + dy * dy
                    if d2 <= maxR2 then
                        found[#found + 1] = { id = id, dist = math.sqrt(d2) }
                    end
                end
            end
        end
    end

    table.sort(found, function(a, b) return a.dist < b.dist end)
    if maxCount and #found > maxCount then
        local trimmed = {}
        for i = 1, maxCount do trimmed[i] = found[i] end
        return trimmed
    end
    return found
end

local function EnsureGraphBuilt()
    if graphBuilt then return true end
    local R = ns.NavRoadData
    local T = ns.NavTransit
    if not (R and T) then return false end
    graphBuilt = true

    -- 1) Load Road Graph for Eastern Kingdoms (0) and Kalimdor (1)
    for _, contId in ipairs({ 0, 1 }) do
        local cData = R[contId]
        if cData and cData.nodes and cData.edges then
            local baseIdx = totalNodes
            for ci = 1, #cData.nodes do
                for sx, sy in string.gmatch(cData.nodes[ci], "(-?%d+) (-?%d+) ") do
                    AddNode(contId, tonumber(sx), tonumber(sy), "ROAD", nil)
                end
            end
            for ci = 1, #cData.edges do
                for sa, sb, sd, sk in string.gmatch(cData.edges[ci], "(%d+) (%d+) (%d+) (%d+) ") do
                    local u = baseIdx + tonumber(sa)
                    local v = baseIdx + tonumber(sb)
                    local dist = tonumber(sd)
                    local ek = (tonumber(sk) == 2) and "CONN" or "ROAD"
                    if u <= totalNodes and v <= totalNodes then
                        AddDirectedEdge(u, v, dist, ek, nil)
                        AddDirectedEdge(v, u, dist, ek, nil)
                    end
                end
            end
        end
    end

    -- 2) Add Flight Master Nodes & Connect to Nearest Road Nodes
    local taxiGraphId = {}
    for tid, tn in pairs(T.taxiNodes or {}) do
        if tn.map == 0 or tn.map == 1 then
            local gid = AddNode(tn.map, tn.x, tn.y, "TAXI", tid)
            taxiGraphId[tid] = gid
            local near = FindNearestRoadNodes(tn.map, tn.x, tn.y, 650, 2)
            for i = 1, #near do
                AddDirectedEdge(gid, near[i].id, near[i].dist, "CONN", nil)
                AddDirectedEdge(near[i].id, gid, near[i].dist, "CONN", nil)
            end
        end
    end

    -- Flight Path Directed Edges
    for i = 1, #(T.taxiEdges or {}) do
        local e = T.taxiEdges[i]
        local u = taxiGraphId[e[1]]
        local v = taxiGraphId[e[2]]
        if u and v then
            AddDirectedEdge(u, v, e[3], "FLIGHT", { fromTaxi = e[1], toTaxi = e[2], sec = e[3] })
        end
    end

    -- 3) Add Boat & Zeppelin Docks + Routes
    local dockGraphId = {}
    for did, dk in pairs(T.docks or {}) do
        if dk.map == 0 or dk.map == 1 then
            local gid = AddNode(dk.map, dk.x, dk.y, "DOCK", did)
            dockGraphId[did] = gid
            local near = FindNearestRoadNodes(dk.map, dk.x, dk.y, 750, 2)
            for i = 1, #near do
                AddDirectedEdge(gid, near[i].id, near[i].dist, "CONN", nil)
                AddDirectedEdge(near[i].id, gid, near[i].dist, "CONN", nil)
            end
        end
    end

    for i = 1, #(T.transports or {}) do
        local tr = T.transports[i]
        local u = dockGraphId[tr.a]
        local v = dockGraphId[tr.b]
        if u and v then
            local kind = (tr.kind == "zeppelin") and "ZEPPELIN" or "BOAT"
            AddDirectedEdge(u, v, tr.secAB, kind, {
                faction = tr.faction,
                fromDock = tr.a,
                toDock = tr.b,
                sec = tr.secAB,
            })
            AddDirectedEdge(v, u, tr.secBA, kind, {
                faction = tr.faction,
                fromDock = tr.b,
                toDock = tr.a,
                sec = tr.secBA,
            })
        end
    end

    -- 4) Add Portals & Deeprun Tram
    for i = 1, #(T.portals or {}) do
        local p = T.portals[i]
        if (p.from.map == 0 or p.from.map == 1) and (p.to.map == 0 or p.to.map == 1) then
            local u = AddNode(p.from.map, p.from.x, p.from.y, "PORTAL", i)
            local v = AddNode(p.to.map, p.to.x, p.to.y, "PORTAL", i)
            local nearU = FindNearestRoadNodes(p.from.map, p.from.x, p.from.y, 600, 2)
            for k = 1, #nearU do
                AddDirectedEdge(u, nearU[k].id, nearU[k].dist, "CONN", nil)
                AddDirectedEdge(nearU[k].id, u, nearU[k].dist, "CONN", nil)
            end
            local nearV = FindNearestRoadNodes(p.to.map, p.to.x, p.to.y, 600, 2)
            for k = 1, #nearV do
                AddDirectedEdge(v, nearV[k].id, nearV[k].dist, "CONN", nil)
                AddDirectedEdge(nearV[k].id, v, nearV[k].dist, "CONN", nil)
            end
            local kind = (p.kind == "tram") and "TRAM" or "PORTAL"
            AddDirectedEdge(u, v, p.sec or 15, kind, {
                faction = p.faction,
                name = p.name,
                sec = p.sec or 15,
            })
        end
    end

    return true
end

--------------------------------------------------------------------------------
-- Binary Min-Heap & Multimodal A* Search
--------------------------------------------------------------------------------
local function RunAStar(startMap, startX, startY, goalMap, goalX, goalY, mode)
    if not EnsureGraphBuilt() then return nil end

    local walkSpeed = EstimateWalkSpeed()
    local playerFac = GetPlayerFaction()
    local playerLv = GetPlayerLevelSafe()
    local knownSet, knownCount = GetKnownTaxiSet()
    local isSafe = (mode == "SAFE")
    local T = ns.NavTransit

    -- Quick direct-walk check if same continent & very close
    if startMap == goalMap then
        local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
        local directCut = isSafe and DIRECT_CUT_SAFE or DIRECT_CUT_FAST
        if directDist <= directCut then
            return {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = startMap,
                        points = { { x = startX, y = startY }, { x = goalX, y = goalY } },
                        yards = directDist,
                        sec = directDist / walkSpeed,
                    },
                },
                totalSec = directDist / walkSpeed,
            }
        end
    end

    local startNear = FindNearestRoadNodes(startMap, startX, startY, 1600, 4)
    local goalNear = FindNearestRoadNodes(goalMap, goalX, goalY, 1600, 4)
    if #startNear == 0 or #goalNear == 0 then
        -- Fallback: straight line if same continent
        if startMap == goalMap then
            local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
            return {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = startMap,
                        points = { { x = startX, y = startY }, { x = goalX, y = goalY } },
                        yards = directDist,
                        sec = directDist / walkSpeed,
                    },
                },
                totalSec = directDist / walkSpeed,
            }
        end
        return nil
    end

    -- Virtual goal node ID = 0
    local goalReach = {}
    local offRoadMult = isSafe and 1.65 or 1.10
    for i = 1, #goalNear do
        goalReach[goalNear[i].id] = goalNear[i].dist
    end

    local gScore = {}
    local cameFrom = {}
    local cameEdgeKind = {}
    local cameEdgeMeta = {}
    local cameEdgeSec = {}
    local closed = {}

    -- Min-heap of { node, f }
    local heapN = {}
    local heapF = {}
    local heapSize = 0

    local function HeapPush(nd, fVal)
        heapSize = heapSize + 1
        local i = heapSize
        heapN[i] = nd
        heapF[i] = fVal
        while i > 1 do
            local p = math.floor(i / 2)
            if heapF[p] <= heapF[i] then break end
            heapN[p], heapN[i] = heapN[i], heapN[p]
            heapF[p], heapF[i] = heapF[i], heapF[p]
            i = p
        end
    end

    local function HeapPop()
        if heapSize == 0 then return nil end
        local topN = heapN[1]
        heapN[1] = heapN[heapSize]
        heapF[1] = heapF[heapSize]
        heapN[heapSize] = nil
        heapF[heapSize] = nil
        heapSize = heapSize - 1
        local i = 1
        while true do
            local l = i * 2
            local r = l + 1
            local sm = i
            if l <= heapSize and heapF[l] < heapF[sm] then sm = l end
            if r <= heapSize and heapF[r] < heapF[sm] then sm = r end
            if sm == i then break end
            heapN[i], heapN[sm] = heapN[sm], heapN[i]
            heapF[i], heapF[sm] = heapF[sm], heapF[i]
            i = sm
        end
        return topN
    end

    -- Admissible heuristic (fastest theoretical speed ~32 yd/s flight)
    local function Heuristic(nd)
        if nodeMap[nd] ~= goalMap then return 45.0 end
        local dx = goalX - nodeX[nd]
        local dy = goalY - nodeY[nd]
        return math.sqrt(dx * dx + dy * dy) / 36.0
    end

    -- Seed start road nodes
    for i = 1, #startNear do
        local nd = startNear[i].id
        local enterSec = (startNear[i].dist / walkSpeed) * offRoadMult
        gScore[nd] = enterSec
        cameFrom[nd] = -1 -- virtual start
        cameEdgeKind[nd] = "ENTER"
        cameEdgeSec[nd] = startNear[i].dist / walkSpeed
        HeapPush(nd, enterSec + Heuristic(nd))
    end

    -- Also allow direct off-road walk if same continent & reasonable distance (so A* picks it if roads detour wildly)
    if startMap == goalMap then
        local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
        if directDist <= 900 then
            local directPen = isSafe and 2.35 or 1.25
            local dCost = (directDist / walkSpeed) * directPen
            gScore[0] = dCost
            cameFrom[0] = -1
            cameEdgeKind[0] = "DIRECT"
            cameEdgeSec[0] = directDist / walkSpeed
            HeapPush(0, dCost)
        end
    end

    local maxExpansions = 4800
    local expansions = 0
    local goalFound = false

    while heapSize > 0 and expansions < maxExpansions do
        local u = HeapPop()
        if u == 0 then
            goalFound = true
            break
        end
        if not closed[u] then
            closed[u] = true
            expansions = expansions + 1
            local gu = gScore[u]

            -- Can we exit directly to goal from u?
            local exitDist = goalReach[u]
            if exitDist then
                local exitCost = (exitDist / walkSpeed) * offRoadMult
                local ng = gu + exitCost
                if not gScore[0] or ng < gScore[0] then
                    gScore[0] = ng
                    cameFrom[0] = u
                    cameEdgeKind[0] = "EXIT"
                    cameEdgeSec[0] = exitDist / walkSpeed
                    HeapPush(0, ng)
                end
            end

            -- Expand outgoing graph edges
            local toList = adjTo[u]
            local dList = adjDist[u]
            local kList = adjKind[u]
            local mList = adjMeta[u]
            for i = 1, #toList do
                local v = toList[i]
                if not closed[v] then
                    local ek = kList[i]
                    local val = dList[i]
                    local meta = mList[i]
                    local allowed = true
                    local edgeCost = 0
                    local realSec = 0

                    if ek == "ROAD" or ek == "CONN" then
                        realSec = val / walkSpeed
                        local mult = (ek == "ROAD") and (isSafe and 0.85 or 1.0) or (isSafe and 1.15 or 1.05)

                        -- Safety / Common-Sense modifiers!
                        local vFac = nodeFaction[v]
                        if vFac and vFac ~= playerFac then
                            mult = mult * (isSafe and 25.0 or 1.35)
                        end
                        if isSafe then
                            local vLv = nodeMinLv[v] or 1
                            if vLv > playerLv + 3 then
                                mult = mult * (1.0 + (vLv - playerLv) * 0.75)
                            end
                        end
                        edgeCost = realSec * mult
                    elseif ek == "FLIGHT" then
                        local fromInfo = T.taxiNodes[meta.fromTaxi]
                        local toInfo = T.taxiNodes[meta.toTaxi]
                        if not IsTaxiNodeUsable(meta.fromTaxi, fromInfo, playerFac, knownSet, knownCount)
                            or not IsTaxiNodeUsable(meta.toTaxi, toInfo, playerFac, knownSet, knownCount) then
                            allowed = false
                        else
                            realSec = (val or 60) + 12
                            edgeCost = realSec * (isSafe and 0.80 or 1.0)
                        end
                    elseif ek == "BOAT" or ek == "ZEPPELIN" then
                        if meta and meta.faction and meta.faction ~= playerFac then
                            allowed = false
                        else
                            realSec = val or 120
                            edgeCost = realSec * (isSafe and 0.82 or 1.0)
                        end
                    elseif ek == "TRAM" or ek == "PORTAL" then
                        if meta and meta.faction and meta.faction ~= playerFac then
                            allowed = false
                        else
                            realSec = val or 15
                            edgeCost = realSec * (isSafe and 0.78 or 1.0)
                        end
                    end

                    if allowed then
                        local ng = gu + edgeCost
                        if not gScore[v] or ng < gScore[v] then
                            gScore[v] = ng
                            cameFrom[v] = u
                            cameEdgeKind[v] = ek
                            cameEdgeMeta[v] = meta
                            cameEdgeSec[v] = realSec
                            HeapPush(v, ng + Heuristic(v))
                        end
                    end
                end
            end
        end
    end

    if not goalFound then
        if startMap == goalMap then
            local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
            return {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = startMap,
                        points = { { x = startX, y = startY }, { x = goalX, y = goalY } },
                        yards = directDist,
                        sec = directDist / walkSpeed,
                    },
                },
                totalSec = directDist / walkSpeed,
            }
        end
        return nil
    end

    -- Reconstruct reversed node chain
    local rev = {}
    local cur = 0
    local guard = 0
    while cur and cur ~= -1 and guard < 4000 do
        guard = guard + 1
        rev[#rev + 1] = {
            node = cur,
            kind = cameEdgeKind[cur],
            meta = cameEdgeMeta[cur],
            sec = cameEdgeSec[cur] or 0,
        }
        cur = cameFrom[cur]
    end

    -- Forward-walk reconstruction into clean multimodal legs!
    local legs = {}
    local curWalk = nil
    local totalSec = 0

    local function FlushWalk()
        if curWalk and #curWalk.points >= 2 then
            legs[#legs + 1] = curWalk
        end
        curWalk = nil
    end

    local function PushWalkPoint(mp, wx, wy, sec)
        if not curWalk or curWalk.map ~= mp then
            FlushWalk()
            curWalk = { kind = "WALK", map = mp, points = {}, yards = 0, sec = 0 }
        end
        local pts = curWalk.points
        local prev = pts[#pts]
        if prev then
            local d = math.sqrt((wx - prev.x) ^ 2 + (wy - prev.y) ^ 2)
            if d < 4 then return end
            curWalk.yards = curWalk.yards + d
        end
        pts[#pts + 1] = { x = wx, y = wy }
        curWalk.sec = curWalk.sec + (sec or 0)
    end

    PushWalkPoint(startMap, startX, startY, 0)

    for i = #rev, 1, -1 do
        local step = rev[i]
        local nd = step.node
        local ek = step.kind
        local meta = step.meta
        totalSec = totalSec + (step.sec or 0)

        if ek == "DIRECT" then
            PushWalkPoint(goalMap, goalX, goalY, step.sec)
        elseif ek == "ENTER" or ek == "ROAD" or ek == "CONN" then
            PushWalkPoint(nodeMap[nd], nodeX[nd], nodeY[nd], step.sec)
        elseif ek == "EXIT" then
            PushWalkPoint(goalMap, goalX, goalY, step.sec)
        elseif ek == "FLIGHT" then
            FlushWalk()
            local fromTn = T.taxiNodes[meta.fromTaxi]
            local toTn = T.taxiNodes[meta.toTaxi]
            -- Merge consecutive flight hops into a single clean Flight leg!
            local prevLeg = legs[#legs]
            if prevLeg and prevLeg.kind == "FLIGHT" then
                prevLeg.toName = toTn and toTn.name or "Destination"
                prevLeg.toX = toTn and toTn.x or nodeX[nd]
                prevLeg.toY = toTn and toTn.y or nodeY[nd]
                prevLeg.sec = prevLeg.sec + (step.sec or 0)
                prevLeg.hops = (prevLeg.hops or 1) + 1
            else
                legs[#legs + 1] = {
                    kind = "FLIGHT",
                    map = fromTn and fromTn.map or nodeMap[nd],
                    fromName = fromTn and fromTn.name or "Flight Master",
                    toName = toTn and toTn.name or "Destination",
                    fromX = fromTn and fromTn.x or 0,
                    fromY = fromTn and fromTn.y or 0,
                    toX = toTn and toTn.x or nodeX[nd],
                    toY = toTn and toTn.y or nodeY[nd],
                    sec = step.sec or 60,
                    hops = 1,
                    unverified = (knownCount == 0),
                }
            end
            PushWalkPoint(nodeMap[nd], nodeX[nd], nodeY[nd], 0)
        elseif ek == "BOAT" or ek == "ZEPPELIN" then
            FlushWalk()
            local dA = T.docks[meta.fromDock]
            local dB = T.docks[meta.toDock]
            legs[#legs + 1] = {
                kind = ek,
                fromMap = dA and dA.map or 0,
                toMap = dB and dB.map or nodeMap[nd],
                fromName = dA and dA.name or "Pier",
                toName = dB and dB.name or "Destination",
                fromX = dA and dA.x or 0,
                fromY = dA and dA.y or 0,
                toX = dB and dB.x or nodeX[nd],
                toY = dB and dB.y or nodeY[nd],
                sec = step.sec or 120,
            }
            PushWalkPoint(nodeMap[nd], nodeX[nd], nodeY[nd], 0)
        elseif ek == "TRAM" or ek == "PORTAL" then
            FlushWalk()
            local prevNode = rev[i + 1] and rev[i + 1].node or nil
            local fx = (prevNode and prevNode > 0) and nodeX[prevNode] or startX
            local fy = (prevNode and prevNode > 0) and nodeY[prevNode] or startY
            local fm = (prevNode and prevNode > 0) and nodeMap[prevNode] or startMap
            legs[#legs + 1] = {
                kind = ek,
                fromMap = fm,
                toMap = nodeMap[nd],
                name = (meta and meta.name) or (ek == "TRAM" and "Deeprun Tram" or "Portal"),
                fromX = fx,
                fromY = fy,
                toX = nodeX[nd],
                toY = nodeY[nd],
                sec = step.sec or 15,
            }
            PushWalkPoint(nodeMap[nd], nodeX[nd], nodeY[nd], 0)
        end
    end
    FlushWalk()

    -- Remove tiny trailing/leading walk legs (< 12 yards) right beside a transit leg
    local cleanLegs = {}
    for i = 1, #legs do
        local lg = legs[i]
        if lg.kind ~= "WALK" or (lg.yards and lg.yards >= 14) or #legs == 1 then
            cleanLegs[#cleanLegs + 1] = lg
        end
    end

    return {
        mode = mode,
        legs = cleanLegs,
        totalSec = totalSec,
        goalMap = goalMap,
        goalX = goalX,
        goalY = goalY,
    }
end

--------------------------------------------------------------------------------
-- Turn-by-Turn Guidance & Live Progress Tracking
--------------------------------------------------------------------------------
local function ShortPlaceName(name)
    if type(name) ~= "string" then return "" end
    local short = string.gsub(name, ",.*$", "")
    short = string.gsub(short, "%s*%b()", "")
    return short
end

local function FormatEta(sec)
    sec = math.max(0, math.floor((sec or 0) + 0.5))
    if sec < 60 then
        return sec .. "s"
    end
    local m = math.floor(sec / 60)
    local s = sec % 60
    if s < 5 then
        return m .. "m"
    end
    return string.format("%dm %ds", m, s)
end

local function BearingToCardinal(dxNorth, dyWest)
    -- dxNorth > 0 = North, dyWest > 0 = West (so East = -dyWest)
    local deg = math.deg(math.atan2(-dyWest, dxNorth))
    if deg < 0 then deg = deg + 360 end
    local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    local idx = math.floor(((deg + 22.5) % 360) / 45) + 1
    return dirs[idx] or "N"
end

local function ComputeTurnHint(pts, fromIdx, px, py)
    if not pts or fromIdx >= #pts then return nil end
    -- Walk ahead along segments to find first meaningful bend (> 38 deg) within 260 yd
    local prevX, prevY = px, py
    local curX, curY = pts[fromIdx].x, pts[fromIdx].y
    local vx1, vy1 = curX - prevX, curY - prevY
    local len1 = math.sqrt(vx1 * vx1 + vy1 * vy1)
    if len1 < 12 and fromIdx + 1 <= #pts then
        curX, curY = pts[fromIdx + 1].x, pts[fromIdx + 1].y
        vx1, vy1 = curX - prevX, curY - prevY
        len1 = math.sqrt(vx1 * vx1 + vy1 * vy1)
        fromIdx = fromIdx + 1
    end
    if len1 < 1 then return nil end
    local accDist = len1

    for i = fromIdx, math.min(#pts - 1, fromIdx + 6) do
        local a = pts[i]
        local b = pts[i + 1]
        local vx2, vy2 = b.x - a.x, b.y - a.y
        local len2 = math.sqrt(vx2 * vx2 + vy2 * vy2)
        if len2 >= 15 then
            local dot = (vx1 * vx2 + vy1 * vy2) / (len1 * len2)
            -- In (x=north, y=west) right-handed frame: cross = vx1*vy2 - vy1*vx2 > 0 means LEFT turn!
            local cross = (vx1 * vy2 - vy1 * vx2) / (len1 * len2)
            if dot < 0.78 then
                local turnWord = (cross > 0) and "Turn Left" or "Turn Right"
                if dot > 0.45 then
                    turnWord = (cross > 0) and "Bear Left" or "Bear Right"
                end
                if accDist <= 260 then
                    return string.format("%s in %d yd", turnWord, math.floor(accDist + 0.5))
                end
                break
            end
            vx1, vy1, len1 = vx2, vy2, len2
        end
        accDist = accDist + len2
        if accDist > 260 then break end
    end
    return nil
end

local function BuildStepSummary(route, pCont, px, py)
    if not route or not route.legs or #route.legs == 0 then return nil end

    -- Locate which leg we are currently on
    local activeLegIdx = 1
    local bestWalkPtIdx = 2
    local minDistToRoute = 1e9

    -- First check if player already transitioned onto a later leg (e.g., landed from flight/boat/tram!)
    for li = #route.legs, 1, -1 do
        local lg = route.legs[li]
        if lg.kind == "WALK" and lg.map == pCont and lg.points then
            for pi = 1, #lg.points do
                local d = math.sqrt((px - lg.points[pi].x) ^ 2 + (py - lg.points[pi].y) ^ 2)
                if d < minDistToRoute then
                    minDistToRoute = d
                    activeLegIdx = li
                    bestWalkPtIdx = math.min(#lg.points, pi + 1)
                end
            end
        elseif (lg.kind == "FLIGHT" or lg.kind == "BOAT" or lg.kind == "ZEPPELIN" or lg.kind == "TRAM" or lg.kind == "PORTAL") then
            local fm = lg.fromMap or lg.map
            if fm == pCont then
                local d = math.sqrt((px - lg.fromX) ^ 2 + (py - lg.fromY) ^ 2)
                if d < 55 and d < minDistToRoute then
                    minDistToRoute = d
                    activeLegIdx = li
                end
            end
        end
    end

    local curLeg = route.legs[activeLegIdx]
    local nextLeg = route.legs[activeLegIdx + 1]
    local totalLegs = #route.legs
    local stepPrefix = (totalLegs > 1) and string.format("Step %d/%d: ", activeLegIdx, totalLegs) or ""
    local modeTag = (route.mode == "SAFE") and "|cff00ff96GPS Safe|r" or "|cffffd100GPS Fast|r"

    local steerX, steerY, steerMap = route.goalX, route.goalY, route.goalMap
    local stepText = ""

    if curLeg.kind == "WALK" then
        -- Advance past any waypoint within 28 yards
        while bestWalkPtIdx < #curLeg.points do
            local pt = curLeg.points[bestWalkPtIdx]
            local d = math.sqrt((px - pt.x) ^ 2 + (py - pt.y) ^ 2)
            if d < 28 then
                bestWalkPtIdx = bestWalkPtIdx + 1
            else
                break
            end
        end
        local aimPt = curLeg.points[bestWalkPtIdx] or curLeg.points[#curLeg.points]
        steerX, steerY, steerMap = aimPt.x, aimPt.y, curLeg.map

        -- Remaining yards on this walk leg
        local remYd = math.sqrt((px - aimPt.x) ^ 2 + (py - aimPt.y) ^ 2)
        for pi = bestWalkPtIdx, #curLeg.points - 1 do
            local a = curLeg.points[pi]
            local b = curLeg.points[pi + 1]
            remYd = remYd + math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        end

        local dir = BearingToCardinal(aimPt.x - px, aimPt.y - py)
        local turnHint = ComputeTurnHint(curLeg.points, bestWalkPtIdx, px, py)

        if nextLeg then
            local nextAction = ""
            if nextLeg.kind == "FLIGHT" then
                nextAction = "Fly to " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "BOAT" then
                nextAction = "Board Boat to " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "ZEPPELIN" then
                nextAction = "Board Zeppelin to " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "TRAM" then
                nextAction = "Ride " .. (nextLeg.name or "Deeprun Tram")
            elseif nextLeg.kind == "PORTAL" then
                nextAction = "Take " .. (nextLeg.name or "Portal")
            end
            if remYd < 45 then
                stepText = string.format("%s |cff4fd1ff%s%s|r", modeTag, stepPrefix, nextAction)
            else
                stepText = string.format("%s |cff4fd1ff%sHead %s (%s) -> %s|r",
                    modeTag, stepPrefix, dir, ns.FormatYards(remYd), nextAction)
            end
        else
            if turnHint then
                stepText = string.format("%s |cff4fd1ff%sFollow road %s • %s|r", modeTag, stepPrefix, dir, turnHint)
            else
                stepText = string.format("%s |cff4fd1ff%sFollow road %s (%s)|r", modeTag, stepPrefix, dir, ns.FormatYards(remYd))
            end
        end
    elseif curLeg.kind == "FLIGHT" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.map
        local note = curLeg.unverified and " (unlock FP)" or ""
        stepText = string.format("%s |cff66d9ff%sFly %s -> %s (%s)%s|r",
            modeTag, stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName), FormatEta(curLeg.sec), note)
    elseif curLeg.kind == "BOAT" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        stepText = string.format("%s |cff55ccff%sBoard Boat: %s -> %s (~%s)|r",
            modeTag, stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName), FormatEta(curLeg.sec))
    elseif curLeg.kind == "ZEPPELIN" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        stepText = string.format("%s |cffff9966%sBoard Zeppelin: %s -> %s (~%s)|r",
            modeTag, stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName), FormatEta(curLeg.sec))
    elseif curLeg.kind == "TRAM" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        stepText = string.format("%s |cffd2a4ff%sRide %s (~%s)|r",
            modeTag, stepPrefix, curLeg.name or "Deeprun Tram", FormatEta(curLeg.sec))
    elseif curLeg.kind == "PORTAL" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        stepText = string.format("%s |cffd2a4ff%sTake %s|r",
            modeTag, stepPrefix, curLeg.name or "Portal")
    end

    route.activeLegIdx = activeLegIdx
    route.activeWalkPtIdx = bestWalkPtIdx
    route.minDistToRoute = minDistToRoute
    route.steerMap = steerMap
    route.steerX = steerX
    route.steerY = steerY
    route.stepText = stepText
    return route
end

--------------------------------------------------------------------------------
-- Public API for Compass & MapOverlay
--------------------------------------------------------------------------------
function NavRouter.GetActiveRoute(playerPos, target)
    if not NavRouter.IsEnabled() or not playerPos or not target then
        return nil
    end
    if not target.uiMapId or not target.x or not target.y then
        return nil
    end

    local pCont, px, py = NavRouter.GetPlayerWorldPos(playerPos)
    local gCont, gx, gy = NavRouter.MapPosToWorld(target.uiMapId, target.x, target.y)
    if not pCont or not gCont then
        return nil
    end

    local mode = NavRouter.GetMode()
    local now = (type(GetTime) == "function") and GetTime() or 0
    local destKey = string.format("%s:%d:%d:%d", mode, gCont, math.floor(gx / 8), math.floor(gy / 8))

    local needRecalc = (not cachedRoute) or (cachedKey ~= destKey)
    if not needRecalc and cachedRoute then
        BuildStepSummary(cachedRoute, pCont, px, py)
        if (cachedRoute.minDistToRoute or 0) > OFF_PATH_RECALC and (now - cachedAt) >= ROUTE_RECALC_SEC then
            needRecalc = true
        end
    end

    if needRecalc then
        cachedRoute = RunAStar(pCont, px, py, gCont, gx, gy, mode)
        cachedKey = destKey
        cachedAt = now
        if cachedRoute then
            BuildStepSummary(cachedRoute, pCont, px, py)
        end
    end

    return cachedRoute
end

function NavRouter.GetCachedRoute()
    if not NavRouter.IsEnabled() then return nil end
    return cachedRoute
end

-- Returns ordered remaining walking points { {wx, wy}, ... } on the player's current continent
-- (starting at player's live world position) for drawing the glowing Minimap GPS line!
function NavRouter.GetMinimapPolyline(playerPos)
    if not NavRouter.IsEnabled() or not cachedRoute or not cachedRoute.legs then return nil end
    local pCont, px, py = NavRouter.GetPlayerWorldPos(playerPos)
    if not pCont then return nil end

    local activeIdx = cachedRoute.activeLegIdx or 1
    local leg = cachedRoute.legs[activeIdx]
    if not leg then return nil end

    local pts = {}
    if leg.kind == "WALK" and leg.map == pCont and leg.points then
        pts[1] = { x = px, y = py }
        local startPt = cachedRoute.activeWalkPtIdx or 1
        for i = startPt, #leg.points do
            pts[#pts + 1] = leg.points[i]
            -- Only need points within ~650 yards for the minimap
            local dx = leg.points[i].x - px
            local dy = leg.points[i].y - py
            if (dx * dx + dy * dy) > 650 * 650 then
                break
            end
        end
    elseif (leg.fromMap or leg.map) == pCont and leg.fromX and leg.fromY then
        pts[1] = { x = px, y = py }
        pts[2] = { x = leg.fromX, y = leg.fromY }
    end

    if #pts < 2 then return nil end
    return pts, pCont, px, py, cachedRoute.mode
end

-- Returns projected 0..100 segments for WorldMapFrame on viewUiMapId
function NavRouter.GetWorldMapSegments(viewUiMapId)
    if not NavRouter.IsEnabled() or not cachedRoute or not cachedRoute.legs or not viewUiMapId then
        return nil
    end
    local segs = {}
    local activeIdx = cachedRoute.activeLegIdx or 1

    for li = activeIdx, #cachedRoute.legs do
        local lg = cachedRoute.legs[li]
        if lg.kind == "WALK" and lg.points then
            local startPt = (li == activeIdx) and math.max(1, (cachedRoute.activeWalkPtIdx or 2) - 1) or 1
            local prevMx, prevMy = nil, nil
            for pi = startPt, #lg.points do
                local pt = lg.points[pi]
                local mx, my = NavRouter.WorldToMapPos(lg.map, pt.x, pt.y, viewUiMapId)
                if mx and my then
                    if prevMx and prevMy then
                        -- Include segment if at least one endpoint is near the visible 0..1 map bounds
                        if (prevMx >= -0.10 and prevMx <= 1.10 and prevMy >= -0.10 and prevMy <= 1.10)
                            or (mx >= -0.10 and mx <= 1.10 and my >= -0.10 and my <= 1.10) then
                            segs[#segs + 1] = {
                                x1 = prevMx, y1 = prevMy,
                                x2 = mx, y2 = my,
                                kind = "WALK",
                            }
                        end
                    end
                    prevMx, prevMy = mx, my
                else
                    prevMx, prevMy = nil, nil
                end
            end
        elseif lg.kind == "FLIGHT" then
            local x1, y1 = NavRouter.WorldToMapPos(lg.map, lg.fromX, lg.fromY, viewUiMapId)
            local x2, y2 = NavRouter.WorldToMapPos(lg.map, lg.toX, lg.toY, viewUiMapId)
            if x1 and y1 and x2 and y2 then
                segs[#segs + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, kind = "FLIGHT" }
            end
        elseif lg.kind == "TRAM" or lg.kind == "PORTAL" then
            if lg.fromMap == lg.toMap then
                local x1, y1 = NavRouter.WorldToMapPos(lg.fromMap, lg.fromX, lg.fromY, viewUiMapId)
                local x2, y2 = NavRouter.WorldToMapPos(lg.toMap, lg.toX, lg.toY, viewUiMapId)
                if x1 and y1 and x2 and y2 then
                    segs[#segs + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, kind = lg.kind }
                end
            end
        elseif lg.kind == "BOAT" or lg.kind == "ZEPPELIN" then
            if lg.fromMap == lg.toMap then
                local x1, y1 = NavRouter.WorldToMapPos(lg.fromMap, lg.fromX, lg.fromY, viewUiMapId)
                local x2, y2 = NavRouter.WorldToMapPos(lg.toMap, lg.toX, lg.toY, viewUiMapId)
                if x1 and y1 and x2 and y2 then
                    segs[#segs + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, kind = lg.kind }
                end
            end
        end
    end
    return segs, cachedRoute.mode
end

function NavRouter.GetKnownFlightCount()
    local _, cnt = GetKnownTaxiSet()
    return cnt
end

--------------------------------------------------------------------------------
-- Event Hooks (Zero-Taint)
--------------------------------------------------------------------------------
ns.RegisterEvent("TAXIMAP_OPENED", function()
    SyncKnownTaxiNodesFromMap()
end)

ns.RegisterCallback("PLAYER_LOGIN", function()
    -- Warm up nothing at login (lazy build on first route = 0ms login impact!)
end)
