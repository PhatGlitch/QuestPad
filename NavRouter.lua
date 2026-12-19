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
local DIRECT_CUT_FAST   = 180.0   -- Fastest mode can cut straight off-road within 180 yd (only if 3D navmesh confirms clear!)
local DIRECT_CUT_SAFE   = 75.0    -- Safest mode prefers paved roads until within 75 yd (only if 3D navmesh confirms clear!)
local ROUTE_RECALC_SEC  = 1.0
local OFF_PATH_RECALC   = 32.0

local graphBuilt = false
local nodeMap = {}       -- [idx] = continent (0 or 1)
local nodeX = {}         -- [idx] = world x (north)
local nodeY = {}         -- [idx] = world y (west)
local nodeKind = {}      -- [idx] = "ROAD" | "TAXI" | "DOCK" | "PORTAL"
local nodeRef = {}       -- [idx] = taxiId / dockId / portalIdx
local nodeMinLv = {}     -- [idx] = min recommended zone level
local nodeFaction = {}   -- [idx] = "Alliance" | "Horde" | nil (city/town guard ownership)
local roadCompSize = {}  -- [idx] = connected-component size on the road graph (prevents dead-end stub traps!)
local adjTo = {}         -- [idx] = { toIdx, ... }
local adjDist = {}       -- [idx] = { yardsOrSec, ... }
local adjKind = {}       -- [idx] = { "ROAD"|"CONN"|"FLIGHT"|"BOAT"|"ZEPPELIN"|"TRAM"|"PORTAL", ... }
local adjMeta = {}       -- [idx] = { extra table or nil, ... }
local spatialBuckets = { [0] = {}, [1] = {} }
local transitNodesByMap = {}
local teleportGraphNodes = {}
local totalNodes = 0

local cachedRoute = nil
local cachedKey = nil
local cachedAt = 0
local routeRevision = 0
local mapBoundsCache = {}
local perfStats = { routes = 0, lastMs = 0, maxMs = 0 }

function NavRouter.GetPerfStats()
    return perfStats
end

--------------------------------------------------------------------------------
-- Safe Helpers & World Coordinate Conversions
--------------------------------------------------------------------------------
local cachedPlayerFaction = nil
local cachedPlayerClass = nil

local function GetPlayerFaction()
    if type(UnitFactionGroup) == "function" then
        local ok, fac = pcall(UnitFactionGroup, "player")
        if ok then
            local s = ns.SafeString(fac, "")
            if s == "Alliance" or s == "Horde" then
                cachedPlayerFaction = s
                return s
            end
        end
    end
    return cachedPlayerFaction
end

local function GetPlayerClass()
    if cachedPlayerClass then return cachedPlayerClass end
    if type(UnitClass) == "function" then
        local ok, _, engClass = pcall(UnitClass, "player")
        if ok and type(engClass) == "string" and not ns.IsSecret(engClass) and engClass ~= "" then
            cachedPlayerClass = string.upper(engClass)
            return cachedPlayerClass
        end
    end
    return nil
end

function NavRouter.GetPlayerFaction()
    return GetPlayerFaction()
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
        local ok, curSpd, runSpd = pcall(GetUnitSpeed, "player")
        if ok then
            -- 2nd return value (runSpd) reports exact live foot/buff/mount speed even while standing still!
            local r = ns.SafeNumber(runSpd, 0)
            if r >= 4.0 and r <= 30.0 then return r end
            local c = ns.SafeNumber(curSpd, 0)
            if c >= 4.0 and c <= 30.0 then return c end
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

function NavRouter.GetRouteRevision()
    return routeRevision
end

function NavRouter.Invalidate()
    cachedRoute = nil
    cachedKey = nil
    cachedAt = 0
    routeRevision = routeRevision + 1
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
            if (c == 0 or c == 1 or c == 2991) and wx and wy then
                return c, wx, wy
            end
        end
    end
    return nil
end

-- Compute direct 2x2 world->map affine bounds for a single zone map using GetWorldPosFromMapPos corners
local function ComputeDirectMapBounds(uiMapId)
    local c0, wx0, wy0 = NavRouter.MapPosToWorld(uiMapId, 0.0, 0.0)
    local c1, wx10, wy10 = NavRouter.MapPosToWorld(uiMapId, 1.0, 0.0)
    local c2, wx01, wy01 = NavRouter.MapPosToWorld(uiMapId, 0.0, 1.0)
    if c0 and c1 == c0 and c2 == c0 then
        local a = wx10 - wx0
        local b = wx01 - wx0
        local c = wy10 - wy0
        local d = wy01 - wy0
        local det = a * d - b * c
        if math.abs(det) > 1e-4 then
            local invDet = 1.0 / det
            return {
                contId = c0,
                wx0 = wx0, wy0 = wy0,
                offX = 0.0, offY = 0.0,
                m11 = d * invDet,  m12 = -b * invDet,
                m21 = -c * invDet, m22 = a * invDet,
            }
        end
    end
    return nil
end

-- Cache exact 2x2 world->map affine transform per (targetUiMapId, contId).
-- Handles ALL zone maps, Continent maps (Eastern Kingdoms 1415, Kalimdor 1414), AND Azeroth World (947)!
local ANCHOR_ZONES = { [0] = 1429, [1] = 1411 }       -- Elwynn Forest (EK), Durotar (Kalimdor)
local CONTINENT_MAPS = { [0] = 1415, [1] = 1414 }     -- Eastern Kingdoms, Kalimdor

local function GetMapAffineBounds(targetUiMapId, contId)
    local key = tostring(targetUiMapId) .. ":" .. tostring(contId)
    local cached = mapBoundsCache[key]
    if cached ~= nil then
        return cached or nil
    end

    -- 1) Direct zone/city map bounds
    local direct = ComputeDirectMapBounds(targetUiMapId)
    if direct then
        if direct.contId == contId then
            mapBoundsCache[key] = direct
            return direct
        end
        mapBoundsCache[key] = false
        return nil
    end

    -- 2) Zoomed-out Continent (1415 / 1414) or Azeroth World (947) via C_Map.GetMapRectOnMap!
    local anchorZone = ANCHOR_ZONES[contId]
    local parentCont = CONTINENT_MAPS[contId]
    if anchorZone and C_Map and type(C_Map.GetMapRectOnMap) == "function" then
        local zb = ComputeDirectMapBounds(anchorZone)
        if zb and zb.contId == contId then
            local minX, maxX, minY, maxY = nil, nil, nil, nil
            -- Direct hop: Anchor Zone -> Continent (e.g. Elwynn 1429 -> Eastern Kingdoms 1415)
            local ok1, a1, a2, b1, b2 = pcall(C_Map.GetMapRectOnMap, anchorZone, targetUiMapId)
            if ok1 and type(a1) == "number" and type(a2) == "number" and type(b1) == "number" and type(b2) == "number"
                and not ns.IsSecret(a1) and (a2 > a1) and (b2 > b1) then
                minX, maxX, minY, maxY = a1, a2, b1, b2
            elseif parentCont and parentCont ~= targetUiMapId then
                -- Two-hop: Anchor Zone -> Continent -> World (e.g. Elwynn 1429 -> EK 1415 -> Azeroth 947)
                local okA, z1, z2, y1, y2 = pcall(C_Map.GetMapRectOnMap, anchorZone, parentCont)
                local okB, c1, c2, d1, d2 = pcall(C_Map.GetMapRectOnMap, parentCont, targetUiMapId)
                if okA and okB and type(z1) == "number" and type(c1) == "number"
                    and not ns.IsSecret(z1) and not ns.IsSecret(c1)
                    and (z2 > z1) and (y2 > y1) and (c2 > c1) and (d2 > d1) then
                    minX = c1 + z1 * (c2 - c1)
                    maxX = c1 + z2 * (c2 - c1)
                    minY = d1 + y1 * (d2 - d1)
                    maxY = d1 + y2 * (d2 - d1)
                end
            end

            if minX and maxX and minY and maxY then
                local spanX = maxX - minX
                local spanY = maxY - minY
                local composed = {
                    contId = contId,
                    wx0 = zb.wx0, wy0 = zb.wy0,
                    offX = minX, offY = minY,
                    m11 = zb.m11 * spanX, m12 = zb.m12 * spanX,
                    m21 = zb.m21 * spanY, m22 = zb.m22 * spanY,
                }
                mapBoundsCache[key] = composed
                return composed
            end
        end
    end

    mapBoundsCache[key] = false
    return nil
end

-- Convert (continentId, wx, wy) -> uiMapId normalized (x 0..1, y 0..1)
function NavRouter.WorldToMapPos(contId, wx, wy, targetUiMapId)
    if not contId or not wx or not wy or not targetUiMapId then return nil end
    local bounds = GetMapAffineBounds(targetUiMapId, contId)
    if bounds then
        local dx = wx - bounds.wx0
        local dy = wy - bounds.wy0
        return bounds.offX + bounds.m11 * dx + bounds.m12 * dy,
               bounds.offY + bounds.m21 * dx + bounds.m22 * dy
    end
    if C_Map and type(C_Map.GetMapPosFromWorldPos) == "function" and type(CreateVector2D) == "function" then
        local ok, _, mp = pcall(C_Map.GetMapPosFromWorldPos, contId, CreateVector2D(wx, wy), targetUiMapId)
        if ok and mp and not ns.IsSecret(mp) then
            local mx, my
            if type(mp.GetXY) == "function" then
                mx, my = mp:GetXY()
            else
                mx, my = mp.x, mp.y
            end
            mx = ns.SafeNumber(mx, nil)
            my = ns.SafeNumber(my, nil)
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
            if (c == 0 or c == 1 or c == 2991) and wx and wy then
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
local taxiTipShown = {}

local function GetKnownTaxiSet()
    if not ns.charDb then return nil, 0 end
    -- One-time cleanup of v1 syncs that accidentally included Blizzard's "DISTANT" (undiscovered/locked) nodes!
    if (ns.charDb.taxiSyncVer or 0) < 2 then
        ns.charDb.knownTaxiNodes = {}
        ns.charDb.taxiSyncedContinents = {}
        ns.charDb.taxiSyncVer = 2
    end
    ns.charDb.knownTaxiNodes = ns.charDb.knownTaxiNodes or {}
    ns.charDb.taxiSyncedContinents = ns.charDb.taxiSyncedContinents or {}
    local count = 0
    for _ in pairs(ns.charDb.knownTaxiNodes) do
        count = count + 1
    end
    return ns.charDb.knownTaxiNodes, count
end

local function NormTaxiName(s)
    if type(s) ~= "string" then return "" end
    local clean = string.lower(s)
    -- Strip both ASCII comma and CJK full-width comma (", Zone" / "，区域")
    clean = string.gsub(clean, ",.*$", "")
    clean = string.gsub(clean, "\239\188\140.*$", "")
    clean = string.gsub(clean, "^the%s+", "")
    -- Strip ASCII punctuation ONLY (%p) so UTF-8 multibyte bytes (>= 0x80) for CJK/Cyrillic/Latin accents stay intact!
    clean = string.gsub(clean, "[%p]", "")
    clean = string.gsub(clean, "%s+", " ")
    clean = string.gsub(clean, "^%s+", "")
    clean = string.gsub(clean, "%s+$", "")
    return clean
end

local locTaxiCache = nil

local function EnsureLocalizedTaxiCache()
    if locTaxiCache then return locTaxiCache end
    locTaxiCache = {}
    if not (C_TaxiMap and type(C_TaxiMap.GetAllTaxiNodes) == "function") then
        return locTaxiCache
    end
    local contMaps = { 1415, 1414 }
    for ci = 1, #contMaps do
        local okL, list = pcall(C_TaxiMap.GetAllTaxiNodes, contMaps[ci])
        if okL and type(list) == "table" then
            for i = 1, #list do
                local tn = list[i]
                if type(tn) == "table" then
                    local nid = ns.SafeNumber(tn.nodeID, nil)
                    local raw = ns.SafeString(tn.name, "")
                    if nid and raw ~= "" then
                        local norm = NormTaxiName(raw)
                        locTaxiCache[nid] = {
                            raw = raw,
                            norm = norm,
                            x = tn.position and ns.SafeNumber(tn.position.x, nil) or nil,
                            y = tn.position and ns.SafeNumber(tn.position.y, nil) or nil,
                        }
                    end
                end
            end
        end
    end
    return locTaxiCache
end

function NavRouter.GetLocalizedTaxiInfo(nodeId)
    if not nodeId then return nil end
    local cache = EnsureLocalizedTaxiCache()
    return cache[nodeId]
end

local function ContinentDisplayName(contId)
    if contId == 0 then
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(1415)
        return (info and info.name) or "Eastern Kingdoms"
    end
    if contId == 1 then
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(1414)
        return (info and info.name) or "Kalimdor"
    end
    if contId == 2991 then return "Zephras Isle" end
    return "this continent"
end

local function SyncKnownTaxiNodesFromMap()
    local T = ns.NavTransit
    if not (T and T.taxiNodes and ns.charDb) then return end
    -- Ensure v1->v2 cleanup runs across both continents before recording this continent's sync
    GetKnownTaxiSet()
    ns.charDb.knownTaxiNodes = ns.charDb.knownTaxiNodes or {}
    ns.charDb.taxiSyncedContinents = ns.charDb.taxiSyncedContinents or {}

    local pCont = NavRouter.GetPlayerWorldPos()
    local pFac = GetPlayerFaction()
    local locTaxi = EnsureLocalizedTaxiCache()
    local nameLookup = {}
    for nodeId, info in pairs(T.taxiNodes) do
        if (not info.faction or info.faction == pFac) and (pCont == nil or info.map == pCont) then
            local engNorm = NormTaxiName(info.name)
            if engNorm ~= "" then
                nameLookup[engNorm] = nodeId
            end
            local locInfo = locTaxi[nodeId]
            if locInfo and locInfo.norm and locInfo.norm ~= "" then
                nameLookup[locInfo.norm] = nodeId
            end
        end
    end

    local discovered = {}
    local foundAny = false

    -- 1) Classic universal API: NumTaxiNodes / TaxiNodeGetType / TaxiNodeName
    if type(NumTaxiNodes) == "function" and type(TaxiNodeName) == "function" and type(TaxiNodeGetType) == "function" then
        local okN, num = pcall(NumTaxiNodes)
        num = okN and ns.SafeNumber(num, 0) or 0
        for i = 1, num do
            local okT, nType = pcall(TaxiNodeGetType, i)
            local tStr = okT and ns.SafeString(nType, "NONE") or "NONE"
            -- STRICTLY CURRENT and REACHABLE only! ("DISTANT" / "NONE" are undiscovered/locked flight masters!)
            if tStr == "CURRENT" or tStr == "REACHABLE" then
                local okName, rawName = pcall(TaxiNodeName, i)
                local nm = okName and NormTaxiName(ns.SafeString(rawName, "")) or ""
                local matchedId = (nm ~= "") and nameLookup[nm] or nil
                if matchedId then
                    discovered[matchedId] = true
                    foundAny = true
                end
            end
        end
    end

    -- 2) Modern C_TaxiMap API fallback / supplement (matches exact Blizzard nodeID!)
    if C_TaxiMap and type(C_TaxiMap.GetAllTaxiNodes) == "function" then
        local taxiMapId = (pCont == 0) and 1415 or ((pCont == 1) and 1414 or nil)
        if not taxiMapId and C_Map and type(C_Map.GetBestMapForUnit) == "function" then
            local okM, mid = pcall(C_Map.GetBestMapForUnit, "player")
            if okM then taxiMapId = ns.SafeNumber(mid, nil) end
        end
        if taxiMapId then
            local okL, list = pcall(C_TaxiMap.GetAllTaxiNodes, taxiMapId)
            if okL and type(list) == "table" then
                local stCur = (Enum and Enum.FlightPathState and Enum.FlightPathState.Current) or 0
                local stReach = (Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable) or 1
                for i = 1, #list do
                    local tn = list[i]
                    if type(tn) == "table" then
                        local st = ns.SafeNumber(tn.state, -1)
                        if st == stCur or st == stReach then
                            local nid = ns.SafeNumber(tn.nodeID, nil)
                            if nid and T.taxiNodes[nid] then
                                discovered[nid] = true
                                foundAny = true
                            else
                                local nm = NormTaxiName(ns.SafeString(tn.name, ""))
                                local mid = (nm ~= "") and nameLookup[nm] or nil
                                if mid then
                                    discovered[mid] = true
                                    foundAny = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not foundAny then return end

    -- Replace this continent's known set accurately so we know BOTH unlocked AND locked nodes!
    local prevContCount = 0
    local newContCount = 0
    if pCont == 0 or pCont == 1 then
        for nid, info in pairs(T.taxiNodes) do
            if info.map == pCont then
                if ns.charDb.knownTaxiNodes[nid] then prevContCount = prevContCount + 1 end
                if discovered[nid] then
                    ns.charDb.knownTaxiNodes[nid] = true
                    newContCount = newContCount + 1
                else
                    ns.charDb.knownTaxiNodes[nid] = nil
                end
            end
        end
        local firstSync = not ns.charDb.taxiSyncedContinents[pCont]
        ns.charDb.taxiSyncedContinents[pCont] = true
        ns.charDb.taxiSyncVer = 2
        if firstSync or newContCount ~= prevContCount then
            ns.Print(string.format("Synced |cff00ff96%d|r unlocked Flight Master%s on |cff4fd1ff%s|r! GPS routes now match your unlocked flight paths.",
                newContCount, (newContCount == 1) and "" or "s", ContinentDisplayName(pCont)))
        end
    else
        for nid in pairs(discovered) do
            ns.charDb.knownTaxiNodes[nid] = true
            newContCount = newContCount + 1
        end
    end

    NavRouter.Invalidate()
    if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
    if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
    if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
end

local function DiscoverNearestFlightMaster()
    local T = ns.NavTransit
    if not (T and T.taxiNodes and ns.charDb) then return end
    local pCont, px, py = NavRouter.GetPlayerWorldPos()
    if not pCont or not px or not py then return end

    local pFac = GetPlayerFaction()
    local bestId, bestD, bestName = nil, 140.0, nil
    for nid, info in pairs(T.taxiNodes) do
        if info.map == pCont and (not info.faction or info.faction == pFac) then
            local d = math.sqrt((px - info.x) ^ 2 + (py - info.y) ^ 2)
            if d < bestD then
                bestD = d
                bestId = nid
                bestName = info.name
            end
        end
    end
    if bestId then
        ns.charDb.knownTaxiNodes = ns.charDb.knownTaxiNodes or {}
        if not ns.charDb.knownTaxiNodes[bestId] then
            ns.charDb.knownTaxiNodes[bestId] = true
            ns.Print("GPS unlocked new Flight Master: |cff00ff96" .. tostring(bestName or "Unknown") .. "|r!")
            NavRouter.Invalidate()
            if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
            if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
            if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        end
    end
end

local function IsTaxiNodeUsable(nodeId, nodeInfo, playerFaction, knownSet)
    if not nodeInfo then return false end
    if nodeInfo.faction then
        if not playerFaction or nodeInfo.faction ~= playerFaction then
            return false
        end
    end
    if nodeInfo.class then
        local engClass = GetPlayerClass()
        if not engClass or engClass ~= string.upper(nodeInfo.class) then
            return false
        end
    end
    local onlyKnown = not (ns.db and ns.db.gps and ns.db.gps.onlyKnownFlights == false)
    if onlyKnown then
        return (knownSet and knownSet[nodeId]) and true or false
    end
    return true
end

local function IsSpellReady(spellId, minLv, reagentItemId)
    if not spellId then return false end
    local playerLv = GetPlayerLevelSafe()
    if minLv and playerLv < minLv then return false end

    local known = false
    if type(IsSpellKnown) == "function" then
        local ok, k = pcall(IsSpellKnown, spellId)
        known = ok and ns.SafeBool(k, false)
    elseif type(IsPlayerSpell) == "function" then
        local ok, k = pcall(IsPlayerSpell, spellId)
        known = ok and ns.SafeBool(k, false)
    end
    if not known then return false end

    if reagentItemId then
        local cnt = 0
        if C_Item and type(C_Item.GetItemCount) == "function" then
            local okC, n = pcall(C_Item.GetItemCount, reagentItemId)
            if okC then cnt = ns.SafeNumber(n, 0) end
        elseif type(GetItemCount) == "function" then
            local okC, n = pcall(GetItemCount, reagentItemId)
            if okC then cnt = ns.SafeNumber(n, 0) end
        end
        if cnt < 1 then return false end
    end

    if C_Spell and type(C_Spell.GetSpellCooldown) == "function" then
        local okCd, cd = pcall(C_Spell.GetSpellCooldown, spellId)
        if okCd and type(cd) == "table" then
            local startT = ns.SafeNumber(cd.startTime, 0)
            local dur = ns.SafeNumber(cd.duration, 0)
            if startT > 0 and dur > 5 then
                local now = (type(GetTime) == "function") and GetTime() or 0
                if (startT + dur - now) > 5 then return false end
            end
        end
    elseif type(GetSpellCooldown) == "function" then
        local okCd, startT, dur = pcall(GetSpellCooldown, spellId)
        if okCd then
            startT = ns.SafeNumber(startT, 0)
            dur = ns.SafeNumber(dur, 0)
            if startT > 0 and dur > 5 then
                local now = (type(GetTime) == "function") and GetTime() or 0
                if (startT + dur - now) > 5 then return false end
            end
        end
    end

    return true
end

local function IsItemReady(itemId)
    if not itemId then return false end
    local cnt = 0
    if C_Item and type(C_Item.GetItemCount) == "function" then
        local okC, n = pcall(C_Item.GetItemCount, itemId)
        if okC then cnt = ns.SafeNumber(n, 0) end
    elseif type(GetItemCount) == "function" then
        local okC, n = pcall(GetItemCount, itemId)
        if okC then cnt = ns.SafeNumber(n, 0) end
    end
    if cnt < 1 then return false end

    local startT, dur = 0, 0
    if C_Container and type(C_Container.GetItemCooldown) == "function" then
        local okCd, s, d = pcall(C_Container.GetItemCooldown, itemId)
        if okCd then startT = ns.SafeNumber(s, 0); dur = ns.SafeNumber(d, 0) end
    elseif type(GetItemCooldown) == "function" then
        local okCd, s, d = pcall(GetItemCooldown, itemId)
        if okCd then startT = ns.SafeNumber(s, 0); dur = ns.SafeNumber(d, 0) end
    end
    if startT > 0 and dur > 5 then
        local now = (type(GetTime) == "function") and GetTime() or 0
        if (startT + dur - now) > 5 then return false end
    end
    return true
end

local function IsTeleportSpellUsable(tp, playerFaction, playerClass)
    if not tp or not tp.spellId then return false end
    if ns.db and ns.db.gps and ns.db.gps.useClassTeleports == false then return false end
    if tp.class and (not playerClass or playerClass ~= tp.class) then return false end
    if tp.faction and (not playerFaction or playerFaction ~= tp.faction) then return false end
    return IsSpellReady(tp.spellId, tp.minLv, tp.reagent)
end

local function IsPartyPortalUsable(tp, playerFaction, playerClass)
    if not tp or not tp.portalSpellId then return false end
    if ns.db and ns.db.gps and ns.db.gps.useClassTeleports == false then return false end
    if tp.class and (not playerClass or playerClass ~= tp.class) then return false end
    if tp.faction and (not playerFaction or playerFaction ~= tp.faction) then return false end
    return IsSpellReady(tp.portalSpellId, tp.portalMinLv, tp.portalReagent)
end

local function RecordCurrentBindLocation()
    if type(GetBindLocation) ~= "function" or not ns.charDb then return end
    local okB, bindName = pcall(GetBindLocation)
    local raw = okB and ns.SafeString(bindName, "") or ""
    if raw == "" then return end
    local pCont, px, py = NavRouter.GetPlayerWorldPos()
    if not (pCont and px and py) then return end
    ns.charDb.bindCoords = ns.charDb.bindCoords or {}
    ns.charDb.bindCoords[NormTaxiName(raw)] = { map = pCont, x = px, y = py, name = raw }
end

local INN_AREA_IDS = {
    [87]   = "goldshire",
    [9]    = "northshire valley",
    [1519] = "stormwind city",
    [131]  = "kharanos",
    [132]  = "coldridge valley",
    [1537] = "ironforge",
    [186]  = "dolanaar",
    [188]  = "shadowglen",
    [1657] = "darnassus",
    [108]  = "sentinel hill",
    [69]   = "lakeshire",
    [42]   = "darkshire",
    [144]  = "thelsamar",
    [150]  = "menethil harbor",
    [271]  = "southshore",
    [442]  = "auberdine",
    [415]  = "astranaar",
    [513]  = "theramore isle",
    [362]  = "razor hill",
    [363]  = "valley of trials",
    [1637] = "orgrimmar",
    [222]  = "bloodhoof village",
    [221]  = "camp narache",
    [1638] = "thunder bluff",
    [159]  = "brill",
    [154]  = "deathknell",
    [1497] = "undercity",
    [228]  = "the sepulcher",
    [380]  = "the crossroads",
    [378]  = "camp taurajo",
    [272]  = "tarren mill",
    [321]  = "hammerfall",
    [340]  = "kargath",
    [75]   = "stonard",
    [117]  = "grom'gol base camp",
    [460]  = "sun rock retreat",
    [485]  = "freewind post",
    [392]  = "ratchet",
    [35]   = "booty bay",
    [976]  = "gadgetzan",
    [2255] = "everlook",
    [2268] = "light's hope chapel",
}

local localizedInnsCache = nil

local function GetLocalizedInnTable(T)
    if localizedInnsCache then return localizedInnsCache end
    localizedInnsCache = {}
    if C_Map and type(C_Map.GetAreaInfo) == "function" and T and T.inns then
        for areaId, engKey in pairs(INN_AREA_IDS) do
            local inn = T.inns[engKey]
            if inn then
                local okA, locName = pcall(C_Map.GetAreaInfo, areaId)
                if okA and type(locName) == "string" and locName ~= "" then
                    local locNorm = NormTaxiName(locName)
                    if locNorm ~= "" then
                        localizedInnsCache[locNorm] = inn
                    end
                end
            end
        end
    end
    return localizedInnsCache
end

local function ResolveHearthstoneLocation()
    if type(GetBindLocation) ~= "function" then return nil end
    local okB, bindName = pcall(GetBindLocation)
    local raw = okB and ns.SafeString(bindName, "") or ""
    if raw == "" then return nil end
    local norm = NormTaxiName(raw)
    if norm == "" then return nil end

    -- 1) Exact saved player bind coordinates (auto-recorded at any Innkeeper!)
    if ns.charDb and ns.charDb.bindCoords and ns.charDb.bindCoords[norm] then
        local bc = ns.charDb.bindCoords[norm]
        if (bc.map == 0 or bc.map == 1) and bc.x and bc.y then
            return bc.map, bc.x, bc.y, raw
        end
    end

    local T = ns.NavTransit
    if not T then return nil end

    -- 2) Built-in Classic / Forever Inn table (English + native client localized AreaTable names)
    if T.inns then
        local inn = T.inns[norm] or T.inns[string.lower(raw)] or GetLocalizedInnTable(T)[norm]
        if inn and (inn.map == 0 or inn.map == 1) then
            return inn.map, inn.x, inn.y, raw
        end
    end

    -- 3) Fallback match against Flight Master town names (English + localized C_TaxiMap names)
    local fac = GetPlayerFaction()
    local locTaxi = EnsureLocalizedTaxiCache()
    if T.taxiNodes then
        for nodeId, info in pairs(T.taxiNodes) do
            if (info.map == 0 or info.map == 1) and (not info.faction or info.faction == fac) then
                local locInfo = locTaxi[nodeId]
                if NormTaxiName(info.name) == norm or (locInfo and locInfo.norm == norm) then
                    return info.map, info.x, info.y, raw
                end
            end
        end
    end
    return nil
end

local function GetReadyHearthMethod(playerClass)
    if ns.db and ns.db.gps and ns.db.gps.useClassTeleports == false then return nil end
    local hMap, hx, hy, hName = ResolveHearthstoneLocation()
    if not hMap then return nil end
    -- Prefer Shaman Astral Recall (15m CD, lv 30) when known & ready so Hearthstone is saved!
    if playerClass == "SHAMAN" and IsSpellReady(556, 30, nil) then
        return { kind = "ASTRAL", name = "Astral Recall", bindName = hName, map = hMap, x = hx, y = hy, sec = 16, minSave = 60 }
    end
    -- Standard Hearthstone (itemId 6948)
    if IsItemReady(6948) then
        return { kind = "HEARTH", name = "Hearthstone", bindName = hName, map = hMap, x = hx, y = hy, sec = 16, minSave = 75 }
    end
    return nil
end

function NavRouter.PrintKnownFlights()
    local T = ns.NavTransit
    if not (T and T.taxiNodes) then return end
    local fac = GetPlayerFaction()
    local cls = GetPlayerClass()
    local lv = GetPlayerLevelSafe()
    local facLbl = (fac == "Horde") and "|cffff5555Horde|r" or ((fac == "Alliance") and "|cff4fd1ffAlliance|r" or "|cffaaaaaaUnknown|r")
    local transitDesc = (fac == "Horde")
        and "Horde Wind Riders/Bats, Horde Zeppelins & Neutral Goblin Boats (Booty Bay/Ratchet, Steamwheedle/Riverglades)"
        or ((fac == "Alliance")
            and "Alliance Gryphons/Hippogryphs, Alliance & Neutral Boats, Deeprun Tram & Darnassus Portal"
            or "Neutral Boats only (waiting for faction)")
    ns.Print(string.format("GPS Profile: %s Lv%d %s — Transit: |cffc8d6e5%s|r", facLbl, lv, tostring(cls or ""), transitDesc))

    local availTps = {}
    for i = 1, #(T.teleports or {}) do
        local tp = T.teleports[i]
        if IsPartyPortalUsable(tp, fac, cls) then
            availTps[#availTps + 1] = tp.portalName .. " (Party)"
        elseif IsTeleportSpellUsable(tp, fac, cls) then
            availTps[#availTps + 1] = tp.name
        end
    end
    if #availTps > 0 then
        ns.Print("  |cffd2a4ffReady Class Teleports (Alt Shortcuts):|r " .. table.concat(availTps, ", "))
    end

    local hMap, _, _, hName = ResolveHearthstoneLocation()
    if hMap then
        local hm = GetReadyHearthMethod(cls)
        local st = hm and ("|cff00ff96Ready (" .. hm.name .. ")|r") or "|cff8899aaOn Cooldown|r"
        ns.Print("  |cffffd448Hearthstone Home:|r " .. tostring(hName) .. " — " .. st)
    elseif type(GetBindLocation) == "function" then
        local okB, bn = pcall(GetBindLocation)
        if okB and bn and bn ~= "" then
            ns.Print("  |cffffd448Hearthstone Home:|r " .. tostring(bn) .. " (re-bind once at Innkeeper to record coords)")
        end
    end

    local knownSet, count = GetKnownTaxiSet()
    if count == 0 then
        ns.Print("No Flight Masters synced yet for this character. Talk to any Flight Master once to auto-sync!")
        return
    end
    local ek, kal = {}, {}
    for nid in pairs(knownSet) do
        local info = T.taxiNodes[nid]
        if info and (not info.faction or info.faction == fac) then
            local short = string.gsub(info.name or ("#" .. tostring(nid)), ",.*$", "")
            if info.map == 0 then ek[#ek + 1] = short else kal[#kal + 1] = short end
        end
    end
    table.sort(ek)
    table.sort(kal)
    ns.Print(string.format("Synced Flight Masters (|cff00ff96%d|r total):", #ek + #kal))
    if #ek > 0 then
        ns.Print("  |cff4fd1ffEastern Kingdoms (" .. #ek .. "):|r " .. table.concat(ek, ", "))
    end
    if #kal > 0 then
        ns.Print("  |cff4fd1ffKalimdor (" .. #kal .. "):|r " .. table.concat(kal, ", "))
    end
end

--------------------------------------------------------------------------------
-- Zone Level & Enemy Town Classification (For Safest Mode!)
--------------------------------------------------------------------------------
-- Normalized (NormTaxiName) neutral towns that host both Alliance & Horde Flight Masters
-- or neutral guards and must NEVER be flagged as hostile enemy towns.
local NEUTRAL_TOWNS = {
    ["booty bay"] = true,
    ["gadgetzan"] = true,
    ["everlook"] = true,
    ["cenarion hold"] = true,
    ["lights hope chapel"] = true,
    ["thorium point"] = true,
    ["moonglade"] = true,
    ["nighthaven"] = true,
    ["ratchet"] = true,
    ["marshals refuge"] = true,
}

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

    -- 2) Check proximity (<= 240 yd) to any strictly single-faction Flight Master town
    if not cityFac then
        local bestR2 = 240 * 240
        for _, tn in pairs(T.taxiNodes or {}) do
            if tn.map == contId and tn.faction and not NEUTRAL_TOWNS[NormTaxiName(tn.name)] then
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
    elseif kind == "DOCK" or kind == "TAXI" or kind == "PORTAL" then
        local tList = transitNodesByMap[contId]
        if not tList then
            tList = {}
            transitNodesByMap[contId] = tList
        end
        tList[#tList + 1] = id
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

--------------------------------------------------------------------------------
-- Impassable Mountain / Cliff / Crater Terrain Barriers & Dirt Trail Spurs
-- Prevents DIRECT off-road lines and road snaps from punching straight through
-- sheer cliffs (e.g. Redridge Mountains north of Lakeshire, Un'Goro Crater rim,
-- Burning Steppes / Dun Morogh / Elwynn mountain walls).
--------------------------------------------------------------------------------
local TERRAIN_BARRIERS = {
    -- Eastern Kingdoms (cont = 0)
    [0] = {
        -- Redridge Mountains: sheer cliff ridge between Lakeshire and Redridge Canyons
        { -9176, -1811, -9161, -2202 },
        { -9161, -2202, -9089, -2398 },
        -- Redridge Mountains <-> Burning Steppes sheer north wall (west of the pass)
        { -8650, -1811, -8650, -2450 },
        -- Elwynn Forest <-> Burning Steppes sheer mountain wall (stops east of Stormwind City)
        { -8420, -1750, -8420,  -300 },
        -- Dun Morogh <-> Searing Gorge / Burning Steppes southern mountain wall (stops east of Coldridge Valley)
        { -6480, -3050, -6480,  -350 },
    },
    -- Kalimdor (cont = 1)
    [1] = {
        -- Un'Goro Crater sheer western rim (separating Un'Goro from Silithus)
        { -8200,  -450, -6300,  -450 },
        -- Un'Goro Crater sheer northeastern rim (north of the Tanaris entrance ramp)
        { -7550, -2420, -6200, -2420 },
    },
}

-- Curated walkable dirt-trail spurs where ADT road textures are absent (e.g. Redridge Canyons!)
local EXTRA_TRAIL_SPURS = {
    -- Redridge Canyons main trail: branches west off the Redridge Pass road (40.1, 20.2)
    {
        map = 0,
        pts = {
            { -8868, -2552 }, -- Redridge (40.1, 20.2) road junction
            { -8894, -2452 }, -- Redridge (35.5, 22.0) canyon mouth
            { -8908, -2343 }, -- Redridge (30.5, 23.0) canyon mid
            { -8930, -2235 }, -- Redridge (25.5, 24.5)
            { -8966, -2148 }, -- Redridge (21.5, 27.0)
            { -9024, -2094 }, -- Redridge (19.0, 31.0)
        },
    },
    -- Redridge Canyons northern branch (Alther's Mill / Render's Camp)
    {
        map = 0,
        pts = {
            { -8894, -2452 }, -- Redridge (35.5, 22.0)
            { -8790, -2420 }, -- Redridge (34.0, 14.8)
            { -8775, -2250 }, -- Redridge (26.2, 13.8)
        },
    },
    -- West Lakeshire lakeshore dirt path connecting west shore (18, 48) smoothly into Lakeshire road
    {
        map = 0,
        pts = {
            { -9270, -2072 }, -- Redridge (18.0, 48.0) west shore
            { -9256, -2185 }, -- Redridge (23.2, 47.0)
            { -9261, -2293 }, -- Redridge (28.2, 47.4) Lakeshire road junction
        },
    },
}

local function SegmentsIntersect2D(ax, ay, bx, by, cx, cy, dx, dy)
    -- Fast AABB reject first
    if math.max(ax, bx) < math.min(cx, dx) or math.max(cx, dx) < math.min(ax, bx)
        or math.max(ay, by) < math.min(cy, dy) or math.max(cy, dy) < math.min(ay, by) then
        return false
    end
    local function orient(px, py, qx, qy, rx, ry)
        return (qx - px) * (ry - py) - (qy - py) * (rx - px)
    end
    local o1 = orient(ax, ay, bx, by, cx, cy)
    local o2 = orient(ax, ay, bx, by, dx, dy)
    local o3 = orient(cx, cy, dx, dy, ax, ay)
    local o4 = orient(cx, cy, dx, dy, bx, by)
    return (o1 * o2 < 0) and (o3 * o4 < 0)
end

local function CrossesTerrainBarrier(contId, x1, y1, x2, y2)
    local list = TERRAIN_BARRIERS[contId]
    if not list then return false end
    for i = 1, #list do
        local b = list[i]
        if SegmentsIntersect2D(x1, y1, x2, y2, b[1], b[2], b[3], b[4]) then
            return true
        end
    end
    return false
end

local function FindNearestRoadNodes(contId, wx, wy, maxRadius, maxCount, ignoreBarriers, minCompSize)
    local buckets = spatialBuckets[contId]
    if not buckets then return {} end
    local bx0 = math.floor(wx / BUCKET_SIZE)
    local by0 = math.floor(wy / BUCKET_SIZE)
    local step = math.ceil((maxRadius or 600) / BUCKET_SIZE)
    local maxR2 = (maxRadius or 600) * (maxRadius or 600)
    local found = {}
    local fallback = {}

    for ox = -step, step do
        for oy = -step, step do
            local list = buckets[BucketKey(bx0 + ox, by0 + oy)]
            if list then
                for i = 1, #list do
                    local id = list[i]
                    local nx, ny = nodeX[id], nodeY[id]
                    local dx = wx - nx
                    local dy = wy - ny
                    local d2 = dx * dx + dy * dy
                    if d2 <= maxR2 and (ignoreBarriers or not CrossesTerrainBarrier(contId, wx, wy, nx, ny)) then
                        local entry = { id = id, dist = math.sqrt(d2) }
                        if not minCompSize or (roadCompSize[id] or 0) >= minCompSize then
                            found[#found + 1] = entry
                        else
                            fallback[#fallback + 1] = entry
                        end
                    end
                end
            end
        end
    end

    -- Fall back to smaller island/plateau components (e.g. Feathermoon, Rut'theran) only if no main road exists nearby
    if #found == 0 and #fallback > 0 then
        found = fallback
    end

    table.sort(found, function(a, b) return a.dist < b.dist end)
    if maxCount and #found > maxCount then
        local trimmed = {}
        for i = 1, maxCount do trimmed[i] = found[i] end
        return trimmed
    end
    return found
end

local function FindNearestTransitNodes(contId, wx, wy, maxRadius, maxCount)
    local list = transitNodesByMap[contId]
    if not list or #list == 0 then return {} end
    local maxR2 = (maxRadius or 6000) * (maxRadius or 6000)
    local found = {}
    for i = 1, #list do
        local id = list[i]
        local dx = wx - nodeX[id]
        local dy = wy - nodeY[id]
        local d2 = dx * dx + dy * dy
        if d2 <= maxR2 then
            found[#found + 1] = { id = id, dist = math.sqrt(d2) }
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

    -- 1b) Inject curated walkable dirt-trail spurs (e.g. Redridge Canyons & west Lakeshire path)
    for si = 1, #EXTRA_TRAIL_SPURS do
        local sp = EXTRA_TRAIL_SPURS[si]
        local prevId = nil
        for pi = 1, #sp.pts do
            local pt = sp.pts[pi]
            local near = FindNearestRoadNodes(sp.map, pt[1], pt[2], 140, 2)
            local gid = AddNode(sp.map, pt[1], pt[2], "ROAD", nil)
            if prevId then
                local d = math.sqrt((pt[1] - nodeX[prevId]) ^ 2 + (pt[2] - nodeY[prevId]) ^ 2)
                AddDirectedEdge(prevId, gid, d, "ROAD", nil)
                AddDirectedEdge(gid, prevId, d, "ROAD", nil)
            end
            for ni = 1, #near do
                if near[ni].id ~= gid and near[ni].id ~= prevId then
                    AddDirectedEdge(gid, near[ni].id, near[ni].dist, "ROAD", nil)
                    AddDirectedEdge(near[ni].id, gid, near[ni].dist, "ROAD", nil)
                end
            end
            prevId = gid
        end
    end

    -- Compute connected-component sizes on the loaded road graph so transit nodes
    -- and road-snapping never get trapped on isolated 1-25 node stubs (while respecting
    -- island & plateau components like Feathermoon [16] and Rut'theran [10]).
    roadCompSize = {}
    local compVisited = {}
    local bfsQ = {}
    for startId = 1, totalNodes do
        if not compVisited[startId] and nodeKind[startId] == "ROAD" then
            local head, tail = 1, 1
            bfsQ[1] = startId
            compVisited[startId] = true
            while head <= tail do
                local u = bfsQ[head]
                head = head + 1
                local edges = adjTo[u]
                if edges then
                    for ei = 1, #edges do
                        local v = edges[ei]
                        if not compVisited[v] and nodeKind[v] == "ROAD" then
                            compVisited[v] = true
                            tail = tail + 1
                            bfsQ[tail] = v
                        end
                    end
                end
            end
            for k = 1, tail do
                roadCompSize[bfsQ[k]] = tail
            end
        end
    end

    local function ConnectTransitToRoads(gid, contId, wx, wy, baseRadius, stubFallbackRadius)
        local near = FindNearestRoadNodes(contId, wx, wy, baseRadius, 2)
        local linked = {}
        local hasMainRoad = false
        local maxLocalComp = 0
        for i = 1, #near do
            local nid = near[i].id
            linked[nid] = true
            AddDirectedEdge(gid, nid, near[i].dist, "CONN", nil)
            AddDirectedEdge(nid, gid, near[i].dist, "CONN", nil)
            local cs = roadCompSize[nid] or 0
            if cs > maxLocalComp then maxLocalComp = cs end
            if cs >= 50 then
                hasMainRoad = true
            end
        end
        -- Only bridge past tiny 1-4 node local pier/town stubs (NEVER bridge across islands/cliffs like
        -- Feathermoon comp=16 or Rut'theran comp=10, and stay within safe terrain radius!).
        if not hasMainRoad and maxLocalComp <= 4 and stubFallbackRadius and stubFallbackRadius > 0 then
            local wide = FindNearestRoadNodes(contId, wx, wy, stubFallbackRadius, nil)
            for i = 1, #wide do
                local nid = wide[i].id
                if not linked[nid] and (roadCompSize[nid] or 0) >= 50 then
                    AddDirectedEdge(gid, nid, wide[i].dist, "CONN", nil)
                    AddDirectedEdge(nid, gid, wide[i].dist, "CONN", nil)
                    hasMainRoad = true
                    break
                end
            end
        end
        return (#near > 0) or hasMainRoad
    end

    -- 2) Add Flight Master Nodes & Connect to Nearest Road Nodes
    -- Also tag nearby road nodes (<= 95 yd) around strictly single-faction towns so Safe mode avoids hostile guards!
    local taxiGraphId = {}
    for tid, tn in pairs(T.taxiNodes or {}) do
        if tn.map == 0 or tn.map == 1 then
            local gid = AddNode(tn.map, tn.x, tn.y, "TAXI", tid)
            taxiGraphId[tid] = gid
            ConnectTransitToRoads(gid, tn.map, tn.x, tn.y, 650, 650)
            if tn.faction and not NEUTRAL_TOWNS[NormTaxiName(tn.name)] then
                nodeFaction[gid] = tn.faction
                local guardNear = FindNearestRoadNodes(tn.map, tn.x, tn.y, 95, 8)
                for i = 1, #guardNear do
                    if not nodeFaction[guardNear[i].id] then
                        nodeFaction[guardNear[i].id] = tn.faction
                    end
                end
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

    -- 3) Add Boat, Zeppelin & Airship Docks + Routes (Eastern Kingdoms, Kalimdor & Zephras Isle!)
    local dockGraphId = {}
    local noRoadDocks = {}
    for did, dk in pairs(T.docks or {}) do
        if dk.map == 0 or dk.map == 1 or dk.map == 2991 then
            local gid = AddNode(dk.map, dk.x, dk.y, "DOCK", did)
            dockGraphId[did] = gid
            local connected = ConnectTransitToRoads(gid, dk.map, dk.x, dk.y, 750, 1050)
            if not connected then
                noRoadDocks[dk.map] = noRoadDocks[dk.map] or {}
                noRoadDocks[dk.map][#noRoadDocks[dk.map] + 1] = gid
            end
        end
    end
    -- Connect docks on roadless islands (e.g. Zephras Isle 2991) to each other so players can walk between piers
    for _, gids in pairs(noRoadDocks) do
        for i = 1, #gids do
            for j = i + 1, #gids do
                local u, v = gids[i], gids[j]
                local d = math.sqrt((nodeX[u] - nodeX[v]) ^ 2 + (nodeY[u] - nodeY[v]) ^ 2)
                AddDirectedEdge(u, v, d, "CONN", nil)
                AddDirectedEdge(v, u, d, "CONN", nil)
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

    -- 5) Add Class Teleport Landing Nodes (Mage Teleports & Druid Teleport: Moonglade)
    for i = 1, #(T.teleports or {}) do
        local tp = T.teleports[i]
        if tp.map == 0 or tp.map == 1 then
            local gid = AddNode(tp.map, tp.x, tp.y, "TELEPORT", i)
            teleportGraphNodes[i] = gid
            local near = FindNearestRoadNodes(tp.map, tp.x, tp.y, 600, 2)
            for k = 1, #near do
                AddDirectedEdge(gid, near[k].id, near[k].dist, "CONN", nil)
            end
        end
    end

    graphBuilt = true
    return true
end

--------------------------------------------------------------------------------
-- Binary Min-Heap & Multimodal A* Search
--------------------------------------------------------------------------------
local function IsInsideCapitalCity(contId, wx, wy)
    local T = ns.NavTransit
    if not (T and type(T.zones) == "table") then return false end
    for _, z in pairs(T.zones) do
        if z.city and z.map == contId and wx >= z.minX and wx <= z.maxX and wy >= z.minY and wy <= z.maxY then
            return true
        end
    end
    return false
end

local function FilterCitySnapNodes(nearList)
    if not nearList or #nearList <= 1 then return nearList end
    local bestDist = nearList[1].dist or 0
    -- Inside walled cities, never snap 30-60yd across a wall/building to another district when a real street is right here!
    local maxAllowed = bestDist + 10.0
    local out = { nearList[1] }
    if nearList[2] and nearList[2].dist <= maxAllowed then
        out[2] = nearList[2]
    end
    return out
end

-- Terrain-aware road snapping: verifies each candidate road node against the real 8-yd 3D navmesh
-- so off-road start/goal points NEVER snap straight over an unclimbable hill, cliff, or canyon wall!
-- Respects slope direction: player -> road for start (isGoal=false), road -> goal for goal (isGoal=true).
local function FindWalkableRoadSnaps(contId, wx, wy, isGoal, inCity)
    if inCity then
        local near = FindNearestRoadNodes(contId, wx, wy, 1600, 4, false, 30)
        return FilterCitySnapNodes(near)
    end

    local NT = ns.NavTerrain
    if not (NT and NT.IsAvailable and NT.IsAvailable(contId)) then
        return FindNearestRoadNodes(contId, wx, wy, 1600, 4, false, 30)
    end

    local raw = FindNearestRoadNodes(contId, wx, wy, 1600, 60, false, 30)
    if #raw == 0 then
        return {}
    end

    -- Fast path: if already on or right beside a road (<= 65 yd) with clear 3D walkable line-of-sight!
    local c1 = raw[1]
    if c1 and c1.dist <= 65.0 then
        local ax, ay = isGoal and nodeX[c1.id] or wx, isGoal and nodeY[c1.id] or wy
        local bx, by = isGoal and wx or nodeX[c1.id], isGoal and wy or nodeY[c1.id]
        if NT.IsWalkableLine(contId, ax, ay, bx, by) then
            local fast = { { id = c1.id, dist = c1.dist, directClear = true } }
            for i = 2, math.min(#raw, 4) do
                local ci = raw[i]
                if ci.dist <= c1.dist + 55.0 then
                    local fax, fay = isGoal and nodeX[ci.id] or wx, isGoal and nodeY[ci.id] or wy
                    local fbx, fby = isGoal and wx or nodeX[ci.id], isGoal and wy or nodeY[ci.id]
                    if NT.IsWalkableLine(contId, fax, fay, fbx, fby) then
                        fast[#fast + 1] = { id = ci.id, dist = ci.dist, directClear = true }
                        if #fast >= 2 then break end
                    end
                end
            end
            return fast
        end
    end

    -- Select up to 10 spatially diverse road candidates so we test roads on BOTH sides of any hill/ridge!
    local diverse = { raw[1] }
    for i = 2, #raw do
        local cand = raw[i]
        local cx, cy = nodeX[cand.id], nodeY[cand.id]
        local tooClose = false
        for j = 1, #diverse do
            local prev = diverse[j]
            local dx = cx - nodeX[prev.id]
            local dy = cy - nodeY[prev.id]
            local minSep = (j <= 1) and 45.0 or 85.0
            if (dx * dx + dy * dy) < (minSep * minSep) then
                tooClose = true
                break
            end
        end
        if not tooClose then
            diverse[#diverse + 1] = cand
            if #diverse >= 10 then break end
        end
    end

    local verified = {}
    local astarBudget = 0
    for i = 1, #diverse do
        local cand = diverse[i]
        local nx, ny = nodeX[cand.id], nodeY[cand.id]
        local ax, ay = isGoal and nx or wx, isGoal and ny or wy
        local bx, by = isGoal and wx or nx, isGoal and wy or ny
        if NT.IsWalkableLine(contId, ax, ay, bx, by) then
            verified[#verified + 1] = { id = cand.id, dist = cand.dist, directClear = true }
        elseif astarBudget < 6 then
            astarBudget = astarBudget + 1
            local pts, pathYd = NT.FindLocalPath(contId, ax, ay, bx, by, {
                maxExpansions = 1800,
                padCells = 38,
                swimPenalty = 3.0,
            })
            if pts and pathYd then
                verified[#verified + 1] = { id = cand.id, dist = pathYd, terrainPts = pts }
            end
        end
    end

    if #verified == 0 then
        -- Graceful fallback (e.g. target deep inside an underground cave): return closest 4 main road nodes
        local fb = {}
        for i = 1, math.min(4, #raw) do fb[i] = raw[i] end
        return fb
    end

    table.sort(verified, function(a, b) return a.dist < b.dist end)
    local out = {}
    for i = 1, math.min(4, #verified) do
        out[i] = verified[i]
    end
    return out
end

local function RunAStar(startMap, startX, startY, goalMap, goalX, goalY, mode, opts)
    if not EnsureGraphBuilt() then return nil end

    local noPaidTransit = opts and opts.noPaidTransit or false
    local noFallback = opts and opts.noFallback or false
    local walkSpeed = EstimateWalkSpeed()
    local playerFac = GetPlayerFaction()
    local playerLv = GetPlayerLevelSafe()
    local knownSet, knownCount = GetKnownTaxiSet()
    local isSafe = (mode == "SAFE")
    local T = ns.NavTransit
    local NT = ns.NavTerrain
    local hasTerrain = (startMap == goalMap) and NT and NT.IsAvailable and NT.IsAvailable(startMap) or false
    local startInCity = IsInsideCapitalCity(startMap, startX, startY)
    local goalInCity = IsInsideCapitalCity(goalMap, goalX, goalY)
    local inCity = startInCity or goalInCity

    -- Quick direct-walk check if same continent & close AND verified clear on the 3D navmesh (never climbs cliffs!)
    if startMap == goalMap then
        local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
        local directCut = inCity and 22 or (isSafe and DIRECT_CUT_SAFE or DIRECT_CUT_FAST)
        if directDist <= directCut and not CrossesTerrainBarrier(startMap, startX, startY, goalX, goalY) then
            local clearLine = inCity or (not hasTerrain) or NT.IsWalkableLine(startMap, startX, startY, goalX, goalY)
            if clearLine then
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
                    goalMap = goalMap,
                    goalX = goalX,
                    goalY = goalY,
                }
            end
        end
    end

    local startNear = (opts and opts.startNear) or FindWalkableRoadSnaps(startMap, startX, startY, false, startInCity)
    local goalNear  = (opts and opts.goalNear)  or FindWalkableRoadSnaps(goalMap, goalX, goalY, true, goalInCity)
    if #startNear == 0 then
        startNear = FindNearestTransitNodes(startMap, startX, startY, 6000, 4)
    end
    if #goalNear == 0 then
        goalNear = FindNearestTransitNodes(goalMap, goalX, goalY, 6000, 4)
    end
    if #startNear == 0 or #goalNear == 0 then
        if noFallback then return nil end
        -- Fallback on roadless islands (e.g. Zephras Isle!): route around hills using 3D navmesh!
        if startMap == goalMap then
            local pts, yards = nil, nil
            if hasTerrain then
                pts, yards = NT.FindLocalPath(startMap, startX, startY, goalX, goalY, { maxExpansions = 5000, padCells = 64 })
            end
            if not pts then
                yards = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
                pts = { { x = startX, y = startY }, { x = goalX, y = goalY } }
            end
            return {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = startMap,
                        points = pts,
                        yards = yards,
                        sec = yards / walkSpeed,
                    },
                },
                totalSec = yards / walkSpeed,
                goalMap = goalMap,
                goalX = goalX,
                goalY = goalY,
            }
        end
        return nil
    end

    -- Cache terrain-verified off-road polylines for ENTER / EXIT so we never run duplicate A* calls!
    local startTerrainPts = {}
    local startDirectClear = {}
    for i = 1, #startNear do
        if startNear[i].terrainPts then startTerrainPts[startNear[i].id] = startNear[i].terrainPts end
        if startNear[i].directClear then startDirectClear[startNear[i].id] = true end
    end

    -- Virtual goal node ID = 0
    local goalReach = {}
    local goalTerrainPts = {}
    local goalDirectClear = {}
    local offRoadMult = isSafe and 2.20 or 1.15
    for i = 1, #goalNear do
        goalReach[goalNear[i].id] = goalNear[i].dist
        if goalNear[i].terrainPts then goalTerrainPts[goalNear[i].id] = goalNear[i].terrainPts end
        if goalNear[i].directClear then goalDirectClear[goalNear[i].id] = true end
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

    -- Admissible heuristic: use walk-speed bound when walking-only or no flights unlocked (3-4x faster on foot!)
    local onlyKnown = not (ns.db and ns.db.gps and ns.db.gps.onlyKnownFlights == false)
    local hDiv = ((noPaidTransit or (onlyKnown and knownCount == 0)) and startMap == goalMap)
        and math.max(12.0, walkSpeed * 1.40) or 36.0
    local function Heuristic(nd)
        if nodeMap[nd] ~= goalMap then return 45.0 end
        local dx = goalX - nodeX[nd]
        local dy = goalY - nodeY[nd]
        return math.sqrt(dx * dx + dy * dy) / hDiv
    end

    -- Seed start road nodes (primary route always stays universal / party-safe; personal teleports & Hearthstone
    -- are evaluated separately as alternate shortcut suggestions so party members are never left behind!)
    for i = 1, #startNear do
        local nd = startNear[i].id
        local enterSec = (startNear[i].dist / walkSpeed) * offRoadMult
        gScore[nd] = enterSec
        cameFrom[nd] = -1 -- virtual start
        cameEdgeKind[nd] = "ENTER"
        cameEdgeSec[nd] = startNear[i].dist / walkSpeed
        HeapPush(nd, enterSec + Heuristic(nd))
    end

    -- Direct / local terrain off-road walk (competes cleanly against paved roads using REAL 3D hill-detour distance!)
    local directTerrainPts = nil
    if startMap == goalMap and not inCity then
        local directDist = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
        local maxDirect = isSafe and 360 or 540
        if directDist <= maxDirect and not CrossesTerrainBarrier(startMap, startX, startY, goalX, goalY) then
            local directPen = isSafe and 2.40 or 1.35
            if not hasTerrain or NT.IsWalkableLine(startMap, startX, startY, goalX, goalY) then
                local dCost = (directDist / walkSpeed) * directPen
                gScore[0] = dCost
                cameFrom[0] = -1
                cameEdgeKind[0] = "DIRECT"
                cameEdgeSec[0] = directDist / walkSpeed
                HeapPush(0, dCost)
            else
                -- Straight line hits an unclimbable hill/cliff/river: compute the real walkable curve around it!
                local localPts, localYd = NT.FindLocalPath(startMap, startX, startY, goalX, goalY, {
                    maxExpansions = 3600,
                    padCells = 48,
                    swimPenalty = 3.0,
                })
                if localPts and localYd then
                    directTerrainPts = localPts
                    local dCost = (localYd / walkSpeed) * directPen
                    gScore[0] = dCost
                    cameFrom[0] = -1
                    cameEdgeKind[0] = "DIRECT"
                    cameEdgeSec[0] = localYd / walkSpeed
                    HeapPush(0, dCost)
                end
            end
        end
    end

    local maxExpansions = inCity and 16000 or 18000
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
                        local mult = (ek == "ROAD") and (isSafe and 0.90 or 1.0) or (isSafe and 1.15 or 1.05)

                        -- Safety / Common-Sense modifiers (avoid hostile capitals & enemy-guarded towns!)
                        local vFac = nodeFaction[v]
                        if vFac and playerFac and vFac ~= playerFac then
                            mult = mult * (isSafe and 25.0 or 1.45)
                        end
                        if isSafe then
                            local vLv = nodeMinLv[v] or 1
                            if vLv > playerLv + 3 then
                                mult = mult * (1.0 + (vLv - playerLv) * 0.75)
                            end
                        end
                        edgeCost = realSec * mult
                    elseif ek == "FLIGHT" then
                        if noPaidTransit then
                            allowed = false
                        else
                            local fromInfo = T.taxiNodes[meta.fromTaxi]
                            local toInfo = T.taxiNodes[meta.toTaxi]
                            if not IsTaxiNodeUsable(meta.fromTaxi, fromInfo, playerFac, knownSet)
                                or not IsTaxiNodeUsable(meta.toTaxi, toInfo, playerFac, knownSet) then
                                allowed = false
                            else
                                -- Realistic flight time + talk/takeoff/landing overhead; NEVER artificially discounted below walking!
                                realSec = (val or 60) + 15
                                edgeCost = realSec
                            end
                        end
                    elseif ek == "BOAT" or ek == "ZEPPELIN" then
                        if noPaidTransit or (meta and meta.faction and (not playerFac or meta.faction ~= playerFac)) then
                            allowed = false
                        else
                            realSec = val or 120
                            edgeCost = realSec
                        end
                    elseif ek == "TRAM" or ek == "PORTAL" then
                        if meta and meta.faction and (not playerFac or meta.faction ~= playerFac) then
                            allowed = false
                        else
                            realSec = val or 15
                            edgeCost = realSec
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
        if noFallback then return nil end
        if startMap == goalMap then
            local pts, yards = nil, nil
            if hasTerrain then
                pts, yards = NT.FindLocalPath(startMap, startX, startY, goalX, goalY, { maxExpansions = 5000, padCells = 64 })
            end
            if not pts then
                yards = math.sqrt((goalX - startX) ^ 2 + (goalY - startY) ^ 2)
                pts = { { x = startX, y = startY }, { x = goalX, y = goalY } }
            end
            return {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = startMap,
                        points = pts,
                        yards = yards,
                        sec = yards / walkSpeed,
                    },
                },
                totalSec = yards / walkSpeed,
                goalMap = goalMap,
                goalX = goalX,
                goalY = goalY,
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

    -- Smooth polygonal road bends into organic curves via Chaikin corner-cutting (pins exact start & end).
    -- Guards against pulling outdoor vertices onto impassable cliffs/water, and keeps city street corners tight!
    local function SmoothWalkPolyline(rawPts, legMap)
        if not rawPts or #rawPts <= 2 then return rawPts end
        local pts = rawPts
        local checkTerrain = (not inCity) and legMap ~= nil and NT and NT.IsAvailable and NT.IsAvailable(legMap)
        local passes = (#pts <= 45) and 3 or ((#pts <= 140) and 2 or 1)
        local minStep2 = inCity and 4.84 or 16.0 -- 2.2 yd in cities, 4.0 yd open world
        for _ = 1, passes do
            local out = { pts[1] }
            local n = #pts
            for k = 1, n - 1 do
                local a = pts[k]
                local b = pts[k + 1]
                local dx = b.x - a.x
                local dy = b.y - a.y
                local dist2 = dx * dx + dy * dy
                if dist2 > 4.0 then
                    local len = math.sqrt(dist2)
                    -- Clamp corner pull so steep hill switchbacks & city corners never clip into cliffs or walls
                    local maxPull = inCity and 3.2 or 10.0
                    local cut = math.min(inCity and 0.24 or 0.25, maxPull / len)
                    if k == 1 then
                        local p2x, p2y = a.x + dx * (1.0 - cut), a.y + dy * (1.0 - cut)
                        if (not checkTerrain) or NT.IsWalkablePoint(legMap, p2x, p2y) then
                            out[#out + 1] = { x = p2x, y = p2y }
                        end
                    elseif k == n - 1 then
                        local p1x, p1y = a.x + dx * cut, a.y + dy * cut
                        if (not checkTerrain) or NT.IsWalkablePoint(legMap, p1x, p1y) then
                            out[#out + 1] = { x = p1x, y = p1y }
                        else
                            out[#out + 1] = a
                        end
                    else
                        local p1x, p1y = a.x + dx * cut, a.y + dy * cut
                        local p2x, p2y = a.x + dx * (1.0 - cut), a.y + dy * (1.0 - cut)
                        if (not checkTerrain) or (NT.IsWalkablePoint(legMap, p1x, p1y) and NT.IsWalkablePoint(legMap, p2x, p2y)) then
                            out[#out + 1] = { x = p1x, y = p1y }
                            out[#out + 1] = { x = p2x, y = p2y }
                        else
                            out[#out + 1] = a
                        end
                    end
                elseif k > 1 then
                    out[#out + 1] = a
                end
            end
            out[#out + 1] = pts[n]
            -- Prune only tiny redundant micro-steps while keeping smooth dense curves
            local clean = { out[1] }
            for k = 2, #out - 1 do
                local prev = clean[#clean]
                local curP = out[k]
                local dx = curP.x - prev.x
                local dy = curP.y - prev.y
                if (dx * dx + dy * dy) >= minStep2 then
                    clean[#clean + 1] = curP
                end
            end
            clean[#clean + 1] = out[#out]
            pts = clean
            if #pts >= 220 then break end
        end
        return pts
    end

    local function FlushWalk()
        if curWalk and #curWalk.points >= 2 then
            curWalk.points = SmoothWalkPolyline(curWalk.points, curWalk.map)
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

    -- Helper: splice a precomputed or live 3D navmesh off-road curve around hills/cliffs
    local function PushTerrainChain(mp, chainPts, fallbackX, fallbackY, sec)
        if chainPts and #chainPts >= 2 then
            local n = #chainPts
            local perStep = (sec or 0) / math.max(1, n - 1)
            for k = 2, n do
                PushWalkPoint(mp, chainPts[k].x, chainPts[k].y, perStep)
            end
        else
            PushWalkPoint(mp, fallbackX, fallbackY, sec)
        end
    end

    PushWalkPoint(startMap, startX, startY, 0)

    for i = #rev, 1, -1 do
        local step = rev[i]
        local nd = step.node
        local ek = step.kind
        local meta = step.meta
        totalSec = totalSec + (step.sec or 0)

        if ek == "DIRECT" then
            PushTerrainChain(goalMap, directTerrainPts, goalX, goalY, step.sec)
        elseif ek == "ENTER" then
            local tPts = startTerrainPts[nd]
            if not tPts and not startInCity and not startDirectClear[nd]
                and NT and NT.IsAvailable and NT.IsAvailable(nodeMap[nd])
                and not NT.IsWalkableLine(nodeMap[nd], startX, startY, nodeX[nd], nodeY[nd]) then
                tPts = NT.FindLocalPath(nodeMap[nd], startX, startY, nodeX[nd], nodeY[nd], { maxExpansions = 2200, padCells = 40 })
            end
            PushTerrainChain(nodeMap[nd], tPts, nodeX[nd], nodeY[nd], step.sec)
        elseif ek == "ROAD" or ek == "CONN" then
            PushWalkPoint(nodeMap[nd], nodeX[nd], nodeY[nd], step.sec)
        elseif ek == "EXIT" then
            local prevNode = rev[i + 1] and rev[i + 1].node or nil
            local tPts = prevNode and goalTerrainPts[prevNode] or nil
            if not tPts and prevNode and prevNode > 0 and not goalInCity and not goalDirectClear[prevNode]
                and NT and NT.IsAvailable and NT.IsAvailable(goalMap)
                and not NT.IsWalkableLine(goalMap, nodeX[prevNode], nodeY[prevNode], goalX, goalY) then
                tPts = NT.FindLocalPath(goalMap, nodeX[prevNode], nodeY[prevNode], goalX, goalY, { maxExpansions = 2200, padCells = 40 })
            end
            PushTerrainChain(goalMap, tPts, goalX, goalY, step.sec)
        elseif ek == "FLIGHT" then
            FlushWalk()
            local fromTn = T.taxiNodes[meta.fromTaxi]
            local toTn = T.taxiNodes[meta.toTaxi]
            -- Merge consecutive flight hops into a single clean Flight leg!
            local prevLeg = legs[#legs]
            if prevLeg and prevLeg.kind == "FLIGHT" then
                prevLeg.toTaxi = meta.toTaxi
                prevLeg.toName = toTn and toTn.name or "Destination"
                prevLeg.toX = toTn and toTn.x or nodeX[nd]
                prevLeg.toY = toTn and toTn.y or nodeY[nd]
                prevLeg.sec = prevLeg.sec + (step.sec or 0)
                prevLeg.hops = (prevLeg.hops or 1) + 1
            else
                legs[#legs + 1] = {
                    kind = "FLIGHT",
                    map = fromTn and fromTn.map or nodeMap[nd],
                    fromTaxi = meta.fromTaxi,
                    toTaxi = meta.toTaxi,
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
        elseif ek == "TRAM" or ek == "PORTAL" or ek == "TELEPORT" then
            FlushWalk()
            local prevNode = rev[i + 1] and rev[i + 1].node or nil
            local fx = (prevNode and prevNode > 0) and nodeX[prevNode] or startX
            local fy = (prevNode and prevNode > 0) and nodeY[prevNode] or startY
            local fm = (prevNode and prevNode > 0) and nodeMap[prevNode] or startMap
            legs[#legs + 1] = {
                kind = ek,
                fromMap = fm,
                toMap = nodeMap[nd],
                name = (meta and meta.name) or (ek == "TRAM" and "Deeprun Tram" or (ek == "TELEPORT" and "Teleport" or "Portal")),
                spellId = meta and meta.spellId or nil,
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

    local result = {
        mode = mode,
        legs = cleanLegs,
        totalSec = totalSec,
        goalMap = goalMap,
        goalX = goalX,
        goalY = goalY,
    }

    -- Head-to-head guarantee: on same-continent routes, ONLY recommend Flight Points, Boats,
    -- or Zeppelins when walking would actually take longer than taking transit!
    if (not noPaidTransit) and startMap == goalMap then
        local usesPaidTransit = false
        for i = 1, #cleanLegs do
            local k = cleanLegs[i].kind
            if k == "FLIGHT" or k == "BOAT" or k == "ZEPPELIN" then
                usesPaidTransit = true
                break
            end
        end
        if usesPaidTransit then
            local walkRoute = RunAStar(startMap, startX, startY, goalMap, goalX, goalY, mode, {
                noPaidTransit = true,
                noFallback = true,
                startNear = startNear,
                goalNear = goalNear,
            })
            if walkRoute and walkRoute.totalSec then
                -- If walking is faster (or within 5s of flying/boating), walk instead!
                if walkRoute.totalSec <= (totalSec + 5.0) then
                    return walkRoute
                end
                -- Keep exact walk-only ETA so Compass Route Comparison shows real time saved!
                result.exactWalkSec = walkRoute.totalSec
            end
        end
    end

    return result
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
    if sec < 5 then
        return "<5s"
    end
    if sec < 60 then
        return sec .. "s"
    end
    local m = math.floor(sec / 60)
    local s = sec % 60
    if m >= 60 then
        local h = math.floor(m / 60)
        m = m % 60
        return string.format("%dh %dm", h, m)
    end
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
                local L = ns.L
                local turnWord = (cross > 0) and L["Turn Left"] or L["Turn Right"]
                if dot > 0.45 then
                    turnWord = (cross > 0) and L["Bear Left"] or L["Bear Right"]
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
    -- Use exact point-to-segment distance so walking parallel or backwards away from an old off-road start
    -- is measured accurately and triggers clean live re-routing onto the current road!
    local bestSegIdx = 1
    for li = #route.legs, 1, -1 do
        local lg = route.legs[li]
        if lg.kind == "WALK" and lg.map == pCont and lg.points then
            local pts = lg.points
            if #pts == 1 then
                local d = math.sqrt((px - pts[1].x) ^ 2 + (py - pts[1].y) ^ 2)
                if d < minDistToRoute then
                    minDistToRoute = d
                    activeLegIdx = li
                    bestWalkPtIdx = 1
                    bestSegIdx = 1
                end
            else
                for pi = 1, #pts - 1 do
                    local ax, ay = pts[pi].x, pts[pi].y
                    local bx, by = pts[pi + 1].x, pts[pi + 1].y
                    local vx, vy = bx - ax, by - ay
                    local len2 = vx * vx + vy * vy
                    local t = 0
                    if len2 > 1e-4 then
                        t = ((px - ax) * vx + (py - ay) * vy) / len2
                        if t < 0 then t = 0 elseif t > 1 then t = 1 end
                    end
                    local cx = ax + vx * t
                    local cy = ay + vy * t
                    local d = math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
                    if d < minDistToRoute then
                        minDistToRoute = d
                        activeLegIdx = li
                        bestSegIdx = pi
                        bestWalkPtIdx = math.min(#pts, pi + 1)
                    end
                end
            end
        elseif (lg.kind == "FLIGHT" or lg.kind == "BOAT" or lg.kind == "ZEPPELIN" or lg.kind == "TRAM" or lg.kind == "PORTAL") then
            local fm = lg.fromMap or lg.map
            if fm == pCont then
                local onTaxiNow = (lg.kind == "FLIGHT") and (type(UnitOnTaxi) == "function") and ns.SafeBool(UnitOnTaxi("player"), false) or false
                if onTaxiNow and lg.fromX and lg.fromY and lg.toX and lg.toY then
                    -- Keep the FLIGHT leg active while airborne along the flight corridor!
                    local vx, vy = lg.toX - lg.fromX, lg.toY - lg.fromY
                    local v2 = vx * vx + vy * vy
                    local t = (v2 > 1e-6) and ns.Clamp(((px - lg.fromX) * vx + (py - lg.fromY) * vy) / v2, 0, 1) or 0
                    local cx, cy = lg.fromX + vx * t, lg.fromY + vy * t
                    local corrDist = math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
                    if corrDist <= 1200 then
                        minDistToRoute = 0
                        activeLegIdx = li
                    end
                else
                    local d = math.sqrt((px - lg.fromX) ^ 2 + (py - lg.fromY) ^ 2)
                    if d < 55 and d < minDistToRoute then
                        minDistToRoute = d
                        activeLegIdx = li
                    end
                end
            end
        end
    end

    local curLeg = route.legs[activeLegIdx]
    local nextLeg = route.legs[activeLegIdx + 1]
    local totalLegs = #route.legs
    local accentHex = (route.mode == "SAFE") and "|cff00ff96" or "|cffffd100"
    local stepPrefix = (totalLegs > 1) and string.format("%s%d/%d|r ", accentHex, activeLegIdx, totalLegs) or (accentHex .. "»|r ")
    if curLeg.kind == "WALK" and curLeg.points then
        local curPt = curLeg.points[bestWalkPtIdx] or curLeg.points[1]
        if curPt and (curPt.danger or 0) >= 2 then
            local dTag = curPt.dangerHostile and ns.L["Hostile!"] or ("Lv" .. tostring(curPt.dangerLv or "?") .. "+!")
            stepPrefix = "|cffff3838[" .. dTag .. "]|r " .. stepPrefix
        elseif curPt and (curPt.danger or 0) == 1 then
            stepPrefix = "|cffff9428[Lv" .. tostring(curPt.dangerLv or "?") .. "+]|r " .. stepPrefix
        end
    end

    local steerX, steerY, steerMap = route.goalX, route.goalY, route.goalMap
    local stepText = ""
    local liveSpeed = EstimateWalkSpeed()
    local remainingSec = 0

    if curLeg.kind == "WALK" then
        -- Tighter waypoint advance radius inside capital cities (8.5 yd) so compass hugs rings & doorways cleanly
        local advanceYd = IsInsideCapitalCity(pCont, px, py) and 8.5 or 16.0
        while bestWalkPtIdx < #curLeg.points do
            local pt = curLeg.points[bestWalkPtIdx]
            local d = math.sqrt((px - pt.x) ^ 2 + (py - pt.y) ^ 2)
            if d < advanceYd then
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
        remainingSec = remYd / liveSpeed

        local dir = BearingToCardinal(aimPt.x - px, aimPt.y - py)
        local turnHint = ComputeTurnHint(curLeg.points, bestWalkPtIdx, px, py)

        if nextLeg then
            local L = ns.L
            local nextAction = ""
            if nextLeg.kind == "FLIGHT" then
                nextAction = L["Fly"] .. " " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "BOAT" then
                nextAction = L["Boat"] .. " " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "ZEPPELIN" then
                nextAction = L["Zep"] .. " " .. ShortPlaceName(nextLeg.toName)
            elseif nextLeg.kind == "TRAM" then
                nextAction = L["Ride"] .. " Tram"
            elseif nextLeg.kind == "PORTAL" then
                nextAction = L["Take"] .. " Portal"
            end
            if remYd < 45 then
                stepText = string.format("%s|cff4fd1ff%s|r", stepPrefix, nextAction)
            else
                stepText = string.format("%s|cff4fd1ff%s %s > %s|r",
                    stepPrefix, dir, ns.FormatYards(remYd), nextAction)
            end
        else
            local L = ns.L
            if turnHint then
                stepText = string.format("%s|cff4fd1ff%s %s • %s|r", stepPrefix, L["Road"], dir, turnHint)
            else
                stepText = string.format("%s|cff4fd1ff%s %s (%s)|r", stepPrefix, L["Road"], dir, ns.FormatYards(remYd))
            end
        end
    elseif curLeg.kind == "FLIGHT" then
        local onTaxi = (type(UnitOnTaxi) == "function") and ns.SafeBool(UnitOnTaxi("player"), false) or false
        if onTaxi and curLeg.toX and curLeg.toY then
            steerX, steerY, steerMap = curLeg.toX, curLeg.toY, curLeg.map
        else
            steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.map
        end
        local legSec = curLeg.sec or 60
        if onTaxi and curLeg.toX and curLeg.toY and curLeg.fromX and curLeg.fromY then
            local totD = math.sqrt((curLeg.toX - curLeg.fromX) ^ 2 + (curLeg.toY - curLeg.fromY) ^ 2)
            local remD = math.sqrt((curLeg.toX - px) ^ 2 + (curLeg.toY - py) ^ 2)
            if totD > 10 then
                legSec = legSec * ns.Clamp(remD / totD, 0.05, 1.0)
            end
        elseif curLeg.fromX and curLeg.fromY and curLeg.map == pCont then
            local toFm = math.sqrt((curLeg.fromX - px) ^ 2 + (curLeg.fromY - py) ^ 2)
            legSec = legSec + (toFm / liveSpeed)
        end
        remainingSec = legSec
        local note = curLeg.unverified and " (FP)" or ""
        stepText = string.format("%s|cff66d9ffFly %s > %s%s|r",
            stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName), note)
    elseif curLeg.kind == "BOAT" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        remainingSec = (curLeg.sec or 120)
        if curLeg.fromX and curLeg.fromY and curLeg.fromMap == pCont then
            remainingSec = remainingSec + math.sqrt((curLeg.fromX - px) ^ 2 + (curLeg.fromY - py) ^ 2) / liveSpeed
        end
        stepText = string.format("%s|cff55ccffBoat %s > %s|r",
            stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName))
    elseif curLeg.kind == "ZEPPELIN" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        remainingSec = (curLeg.sec or 120)
        if curLeg.fromX and curLeg.fromY and curLeg.fromMap == pCont then
            remainingSec = remainingSec + math.sqrt((curLeg.fromX - px) ^ 2 + (curLeg.fromY - py) ^ 2) / liveSpeed
        end
        stepText = string.format("%s|cffff9966Zep %s > %s|r",
            stepPrefix, ShortPlaceName(curLeg.fromName), ShortPlaceName(curLeg.toName))
    elseif curLeg.kind == "TRAM" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        remainingSec = (curLeg.sec or 75)
        stepText = string.format("%s|cffd2a4ffRide %s|r",
            stepPrefix, curLeg.name or "Deeprun Tram")
    elseif curLeg.kind == "PORTAL" then
        steerX, steerY, steerMap = curLeg.fromX, curLeg.fromY, curLeg.fromMap
        remainingSec = (curLeg.sec or 8)
        stepText = string.format("%s|cffd2a4ffTake %s|r",
            stepPrefix, curLeg.name or "Portal")
    elseif curLeg.kind == "TELEPORT" then
        steerX, steerY, steerMap = curLeg.toX, curLeg.toY, curLeg.toMap
        remainingSec = (curLeg.sec or 16)
        stepText = string.format("%s|cffd2a4ffCast %s|r",
            stepPrefix, curLeg.name or "Teleport")
    end

    -- Add remaining estimated time for all upcoming legs to destination
    for li = activeLegIdx + 1, #route.legs do
        local flg = route.legs[li]
        if flg.kind == "WALK" then
            remainingSec = remainingSec + ((flg.yards or 0) / liveSpeed)
        else
            remainingSec = remainingSec + (flg.sec or 0)
        end
    end

    route.activeLegIdx = activeLegIdx
    route.activeWalkPtIdx = bestWalkPtIdx
    route.activeSegIdx = bestSegIdx
    route.minDistToRoute = minDistToRoute
    route.remainingSec = remainingSec
    route.etaText = "~" .. FormatEta(remainingSec)
    -- Track how far player moved past/behind the initial start anchor (catches walking backwards away from destination!)
    local firstLeg = route.legs[1]
    if activeLegIdx == 1 and bestSegIdx == 1 and firstLeg and firstLeg.kind == "WALK" and firstLeg.points and firstLeg.points[1] then
        local s0 = firstLeg.points[1]
        route.distFromStartAnchor = math.sqrt((px - s0.x) ^ 2 + (py - s0.y) ^ 2)
    else
        route.distFromStartAnchor = 0
    end
    route.steerMap = steerMap
    route.steerX = steerX
    route.steerY = steerY
    route.stepText = stepText
    return route
end

--------------------------------------------------------------------------------
-- Public API for Compass & MapOverlay
--------------------------------------------------------------------------------
local function ResolveTargetLocKind(target)
    if type(target) ~= "table" then return nil end
    local loc = target.loc
    if type(loc) == "table" then
        if loc.isBattleground or loc.badgeType == "PVP" then return "PVP" end
        if loc.isDungeon or loc.pinInsideDungeon or loc.badgeType == "DUNGEON" then return "DUNGEON" end
        if loc.isCave or loc.badgeType == "CAVE" then return "CAVE" end
    end
    if target.uiMapId and target.x and target.y and ns.QuestData and ns.QuestData.CheckPointCave then
        if ns.QuestData.CheckPointCave(target.uiMapId, target.x, target.y) then
            return "CAVE"
        end
    end
    return nil
end

-- Pre-annotate each walk vertex with smooth color-fade weights when entering/approaching a Cave, Dungeon, or PvP area
local function AnnotateWalkLegLocations(route, destLocKind, destUiMapId)
    if not route or not route.legs then return end
    route.destLocKind = destLocKind
    route.destUiMapId = destUiMapId
    local checkCave = (destUiMapId and destUiMapId > 0 and ns.QuestData and ns.QuestData.CheckPointCave)
        and ns.QuestData.CheckPointCave or nil

    -- Find last walk leg (the approach to the destination)
    local lastWalkIdx = 0
    for li = #route.legs, 1, -1 do
        if route.legs[li].kind == "WALK" then
            lastWalkIdx = li
            break
        end
    end

    local gx, gy = route.goalX, route.goalY
    local fadeStart = (destLocKind == "DUNGEON") and 165.0 or 150.0
    local solidEnd  = (destLocKind == "DUNGEON") and 50.0 or 45.0
    local playerLv = GetPlayerLevelSafe()
    local playerFac = GetPlayerFaction()
    local T = ns.NavTransit
    local maxDanger = 0
    local maxDangerLv = 0
    local hasHostileDanger = false

    -- Helper: check if world point sits inside a hostile single-faction town (<= 105 yd from enemy Flight Master)
    local function IsNearEnemyTown(contId, wx, wy)
        if not (playerFac and T and T.taxiNodes) then return false end
        for _, tn in pairs(T.taxiNodes) do
            if tn.map == contId and tn.faction and tn.faction ~= playerFac then
                if not NEUTRAL_TOWNS[NormTaxiName(tn.name)] then
                    local dx = wx - tn.x
                    local dy = wy - tn.y
                    if (dx * dx + dy * dy) <= 105 * 105 then
                        return true
                    end
                end
            end
        end
        return false
    end

    for li = 1, #route.legs do
        local lg = route.legs[li]
        if lg.kind == "WALK" and lg.points then
            local isApproachLeg = (li == lastWalkIdx) and (destLocKind ~= nil) and (gx ~= nil) and (gy ~= nil)
            for pi = 1, #lg.points do
                local pt = lg.points[pi]
                local lk, lb = nil, 0.0

                -- 1) Direct cave footprint check (works for caves along or at the end of a route!)
                if checkCave then
                    local mx, my = NavRouter.WorldToMapPos(lg.map, pt.x, pt.y, destUiMapId)
                    if mx and my and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
                        if checkCave(destUiMapId, mx, my) then
                            lk = "CAVE"
                            lb = 1.0
                        end
                    end
                end

                -- 2) Smooth color fade approaching a Cave / Dungeon / PvP destination
                if isApproachLeg then
                    local dGoal = math.sqrt((pt.x - gx) ^ 2 + (pt.y - gy) ^ 2)
                    if dGoal <= fadeStart then
                        local t
                        if dGoal <= solidEnd then
                            t = 1.0
                        else
                            local u = (fadeStart - dGoal) / (fadeStart - solidEnd)
                            t = u * u * (3.0 - 2.0 * u) -- Smoothstep curve
                        end
                        if t >= lb then
                            lk = destLocKind
                            lb = t
                        end
                    end
                end

                -- 3) High-level / Hostile Danger Zone classification ("IRL GPS Construction/Hazard" stripes!)
                local zMinLv, zFac = ClassifyWorldPoint(lg.map, pt.x, pt.y)
                local hostileTown = (zFac and playerFac and zFac ~= playerFac) or IsNearEnemyTown(lg.map, pt.x, pt.y)
                local dLevel = 0
                if hostileTown or (zMinLv and zMinLv >= playerLv + 6) then
                    dLevel = 2 -- Red/Skull danger or Hostile guards!
                elseif zMinLv and zMinLv >= playerLv + 3 then
                    dLevel = 1 -- Caution: Orange-level zone!
                end
                if dLevel > maxDanger then maxDanger = dLevel end
                if zMinLv and zMinLv > maxDangerLv and dLevel >= 1 then maxDangerLv = zMinLv end
                if hostileTown then hasHostileDanger = true end

                pt.locKind = lk
                pt.locBlend = lb
                pt.danger = dLevel
                pt.dangerLv = zMinLv or 0
                pt.dangerHostile = hostileTown
            end
        end
    end
    route.maxDanger = maxDanger
    route.maxDangerLv = maxDangerLv
    route.hasHostileDanger = hasHostileDanger
end

-- Evaluate personal / party-portal / Hearthstone / Astral Recall shortcuts as ALTERNATE suggestions
-- (never replaces the normal party-safe route on the map or Compass arrow!)
local function EvaluateAlternateShortcuts(route, pCont, px, py, gCont, gx, gy, mode)
    if not route then return end
    route.altSuggestion = nil
    if ns.db and ns.db.gps and ns.db.gps.useClassTeleports == false then return end

    local normalSec = route.remainingSec or route.totalSec or 0
    if normalSec < 85 then return end -- Normal route is already short (< 1m 25s), no need to suggest teleports/hearth

    local T = ns.NavTransit
    if not T then return end
    local playerFac = GetPlayerFaction()
    local playerClass = GetPlayerClass()
    local inGroup = (type(IsInGroup) == "function") and ns.SafeBool(IsInGroup(), false) or false

    local candidates = {}

    -- 1) Eligible Class Teleports & Party Portals (strictly checks level, IsSpellKnown, reagents & cooldown!)
    if T.teleports and playerClass then
        for i = 1, #T.teleports do
            local tp = T.teleports[i]
            local canPortal = inGroup and IsPartyPortalUsable(tp, playerFac, playerClass)
            local canTp = (not canPortal) and IsTeleportSpellUsable(tp, playerFac, playerClass)
            if canPortal or canTp then
                local tooClose = (pCont == tp.map) and (((px - tp.x) ^ 2 + (py - tp.y) ^ 2) < 350 * 350)
                if not tooClose then
                    candidates[#candidates + 1] = {
                        kind = canPortal and "PARTY_PORTAL" or "TELEPORT",
                        label = canPortal and (tp.portalName .. " (Party)") or tp.name,
                        shortLabel = canPortal and (tp.portalName .. " (Party)") or tp.name,
                        map = tp.map, x = tp.x, y = tp.y,
                        castSec = tp.sec or 16,
                        minSave = 55,
                        partyFriendly = canPortal,
                    }
                end
            end
        end
    end

    -- 2) Hearthstone / Shaman Astral Recall (using live GetBindLocation() home detection!)
    local hm = GetReadyHearthMethod(playerClass)
    if hm then
        local tooClose = (pCont == hm.map) and (((px - hm.x) ^ 2 + (py - hm.y) ^ 2) < 350 * 350)
        if not tooClose then
            local shortBind = ShortPlaceName(hm.bindName or "Home")
            local isAstral = (hm.kind == "ASTRAL")
            candidates[#candidates + 1] = {
                kind = hm.kind,
                label = (isAstral and "Astral Recall" or "Hearthstone") .. " (" .. shortBind .. ")",
                shortLabel = (isAstral and "Astral" or "Hearth") .. " (" .. shortBind .. ")",
                map = hm.map, x = hm.x, y = hm.y,
                castSec = hm.sec or 16,
                minSave = hm.minSave or 75,
                partyFriendly = false,
            }
        end
    end

    if #candidates == 0 then return end

    local bestAlt = nil
    local bestSaved = 0
    for i = 1, #candidates do
        local c = candidates[i]
        -- Quick lower-bound check: if teleporting to opposite continent from goal, skip unless it actually helps
        local subRoute = RunAStar(c.map, c.x, c.y, gCont, gx, gy, mode)
        if subRoute and subRoute.totalSec then
            local altTotal = c.castSec + subRoute.totalSec
            local saved = normalSec - altTotal
            if saved >= c.minSave and saved > bestSaved then
                bestSaved = saved
                local col = c.partyFriendly and "|cffb49bff" or ((c.kind == "HEARTH" or c.kind == "ASTRAL") and "|cffffd448" or "|cffd2a4ff")
                local tag = c.partyFriendly and "Party shortcut" or "Solo shortcut"
                bestAlt = {
                    kind = c.kind,
                    label = c.label,
                    savedSec = saved,
                    altTotalSec = altTotal,
                    partyFriendly = c.partyFriendly,
                    shortText = string.format("%sAlt: %s|r |cffc8d6e5~%s (-%s)|r",
                        col, c.shortLabel, FormatEta(altTotal), FormatEta(saved)),
                    tooltipText = string.format("%s%s|r — ~%s total (saves |cff00ff96%s|r, %s)",
                        col, c.label, FormatEta(altTotal), FormatEta(saved), tag),
                }
            end
        end
    end

    route.altSuggestion = bestAlt
end

-- Compute subtle secondary branch paths to alternate spawn camps/areas for multi-area kill/collect quests!
-- Trims off the shared trunk with the primary route so branches fork cleanly right at the road split!
local function BuildAlternateAreaBranches(route, pCont, px, py, gCont, gx, gy, target, mode)
    if not route then return end
    route.altBranches = nil
    if not target or target.kind ~= "OBJECTIVE" or not target.questId or target.isWaypointPin then return end
    if pCont ~= gCont then return end
    if not (ns.QuestData and ns.QuestData.GetAlternateObjectiveAreas) then return end

    local alts = ns.QuestData.GetAlternateObjectiveAreas(target.questId, gCont, gx, gy, px, py, 2)
    if not alts or #alts == 0 then return end

    -- Collect primary route walk points so we can trim off any overlapping shared road trunk
    local primaryPts = {}
    if route.legs then
        for li = 1, #route.legs do
            local lg = route.legs[li]
            if lg.kind == "WALK" and lg.map == pCont and lg.points then
                for pi = 1, #lg.points do
                    primaryPts[#primaryPts + 1] = lg.points[pi]
                end
            end
        end
    end

    local branches = {}
    for ai = 1, #alts do
        local alt = alts[ai]
        -- Only build local/regional same-continent branches (within ~2200 yd of player so it stays relevant & fast)
        if alt.map == pCont and (alt.distPlayer or 0) <= 2200 then
            local sub = RunAStar(pCont, px, py, alt.map, alt.x, alt.y, mode)
            if sub and sub.legs and #sub.legs == 1 and sub.legs[1].kind == "WALK" and sub.legs[1].points then
                AnnotateWalkLegLocations(sub, alt.locKind, alt.uiMapId)
                local bPts = sub.legs[1].points
                -- Find the furthest point still riding along the primary route trunk (<= 34 yd)
                local lastShared = 1
                if #primaryPts > 0 then
                    for bi = 1, #bPts - 1 do
                        local bp = bPts[bi]
                        local onTrunk = false
                        for pi = 1, #primaryPts do
                            local dx = bp.x - primaryPts[pi].x
                            local dy = bp.y - primaryPts[pi].y
                            if (dx * dx + dy * dy) <= 34 * 34 then
                                onTrunk = true
                                break
                            end
                        end
                        if onTrunk then
                            lastShared = bi
                        else
                            break
                        end
                    end
                end
                local trimmed = {}
                for bi = lastShared, #bPts do
                    trimmed[#trimmed + 1] = bPts[bi]
                end
                if #trimmed >= 2 then
                    branches[#branches + 1] = {
                        map = alt.map,
                        points = trimmed,
                        startsAtPlayer = (lastShared == 1),
                    }
                end
            end
        end
    end

    if #branches > 0 then
        route.altBranches = branches
    end
end

-- Resolve a curated QuestNavGuides multi-step guide (e.g. Cozy Sleeping Bag wall climbs & dam drops)
local function ResolveCuratedGuideSteps(target, pCont, px, py)
    if not (ns.QuestNavGuides and ns.QuestNavGuides.GetGuide) then return nil end
    if not target or target.isComplete or target.isWaypointPin then return nil end
    local cleanTitle = target.title
    if target.isParty and type(cleanTitle) == "string" then
        cleanTitle = string.gsub(cleanTitle, "^[^:]+:%s*", "")
    end
    local guide = ns.QuestNavGuides.GetGuide(target.questId, cleanTitle, GetPlayerFaction(), target.uiMapId)
    if not guide or not guide.steps or #guide.steps == 0 then return nil end

    local resolved = {}
    for i = 1, #guide.steps do
        local st = guide.steps[i]
        local c, wx, wy = NavRouter.MapPosToWorld(st.map, st.x, st.y)
        if c and wx and wy then
            resolved[#resolved + 1] = {
                idx = i,
                cont = c,
                x = wx,
                y = wy,
                map = st.map,
                kind = st.kind or "TRAIL",
                tip = st.tip or "",
            }
        end
    end
    if #resolved == 0 then return nil end

    -- Pick active step: advance cleanly if player already reached step k (<= 22 yd) or is already right beside a later step!
    local activeStep = 1
    for i = 1, #resolved - 1 do
        local curS = resolved[i]
        local nxtS = resolved[i + 1]
        if curS.cont == pCont then
            local dCur = math.sqrt((px - curS.x) ^ 2 + (py - curS.y) ^ 2)
            if dCur <= 22 then
                activeStep = i + 1
            elseif nxtS.cont == pCont then
                local dNxt = math.sqrt((px - nxtS.x) ^ 2 + (py - nxtS.y) ^ 2)
                if dNxt < dCur and dNxt <= 75 then
                    activeStep = i + 1
                end
            end
        end
    end

    return {
        chain = guide.chain,
        steps = resolved,
        activeStep = activeStep,
    }
end

-- Build automatic Escort Quest path overlay from runtime QuestieDB (exact npc.waypoints or road from Escort Start -> Finish!)
local function BuildEscortPathOverlay(route, target)
    if not route or not target or target.isComplete or target.isWaypointPin or not target.questId then return end
    route.escortOverlay = nil
    local isEscort = target.isEscort or (ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(target.questId))
    if not isEscort then return end
    if not (ns.QuestData and ns.QuestData.GetEscortPath) then return end

    local ep = ns.QuestData.GetEscortPath(target.questId)
    if not ep then return end

    if ep.kind == "WAYPOINTS" and ep.points and #ep.points >= 2 then
        route.escortOverlay = {
            map = ep.map,
            points = ep.points,
            npcName = ep.npcName or "Escort",
        }
    elseif ep.kind == "ENDPOINTS" and ep.startX and ep.endX then
        local escRoute = RunAStar(ep.map, ep.startX, ep.startY, ep.map, ep.endX, ep.endY, "SAFE")
        if escRoute and escRoute.legs then
            local pts = {}
            for li = 1, #escRoute.legs do
                local lg = escRoute.legs[li]
                if lg.kind == "WALK" and lg.map == ep.map and lg.points then
                    for pi = 1, #lg.points do
                        pts[#pts + 1] = lg.points[pi]
                    end
                end
            end
            if #pts >= 2 then
                route.escortOverlay = {
                    map = ep.map,
                    points = pts,
                    npcName = ep.npcName or "Escort",
                }
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Multi-Floor / Elevation Awareness (Old Ironforge <-> High Seat, Undercity <->
-- Ruins of Lordaeron, & Sticky Dungeon-Exit Floor Memory)
-- Note: WoW's Lua UnitPosition() returns 0 for Z; we detect floor changes from
-- live subzone geometry, IsIndoors(), and instance-exit state so GPS routes
-- cleanly up/down stairs & elevators and displays crisp Up/Down floor badges!
--------------------------------------------------------------------------------
local floorState = {
    inOldIronforge = false,
    lastInstanceId = 0,
}

-- Old Ironforge L-shaped staircase & spiderweb doorway waypoints (uiMapId = 1455)
local OLD_IF_DOOR_X,  OLD_IF_DOOR_Y  = 0.435, 0.520 -- Spiderweb doorway left of King Magni (High Seat)
local OLD_IF_MID_X,   OLD_IF_MID_Y   = 0.456, 0.514 -- Upper landing corner inside spiderweb passage
local OLD_IF_BEND_X,  OLD_IF_BEND_Y  = 0.455, 0.473 -- North-east staircase bend down into Old Ironforge

local function IsTargetInOldIronforge(uiMapId, x, y, questId)
    if uiMapId ~= 1455 then return false end
    -- Known Old Ironforge quest pickups/turn-ins (Thom Filch 96403, Afadra Dunwall 96394)
    if questId == 96403 or questId == 96394 then
        return true
    end
    if type(x) == "number" and type(y) == "number" then
        local mx = (x <= 1.0) and (x * 100.0) or x
        local my = (y <= 1.0) and (y * 100.0) or y
        -- Lower Old Ironforge corridor & Hall of Thanes entrance pocket (25..36.5, 43..50.2)
        if mx >= 25.0 and mx <= 36.5 and my >= 43.0 and my <= 50.2 then
            return true
        end
    end
    return false
end

local function UpdatePlayerFloorState(playerPos)
    if not playerPos or playerPos.uiMapId ~= 1455 then
        floorState.inOldIronforge = false
        return
    end
    local sub = (type(GetSubZoneText) == "function") and string.lower(ns.SafeString(GetSubZoneText(), "")) or ""
    local mx = (playerPos.x or 0) * 100.0
    local my = (playerPos.y or 0) * 100.0
    local locOldIF = string.lower(ns.L["Old Ironforge"])
    local locHighSeat = string.lower(ns.L["The High Seat"])

    if sub == "old ironforge" or (locOldIF ~= "" and sub == locOldIF) then
        floorState.inOldIronforge = true
        return
    end
    -- On the main upper floor of Ironforge, north of y=50.5 is "The Great Forge" — NOT "The High Seat"!
    -- Seeing "The High Seat" north of y=50.5 (e.g. 45.5, 47.3) uniquely identifies the Old Ironforge stair tunnel!
    local isHighSeat = (sub == "the high seat") or (locHighSeat ~= "" and sub == locHighSeat)
    if isHighSeat and my < 50.5 then
        floorState.inOldIronforge = true
        return
    end
    if isHighSeat then
        -- Stay in Old Ironforge mode while still inside the east stair pocket until exiting through the spiderweb door (~43.5, 52.0)
        if floorState.inOldIronforge and mx >= 43.2 and my < 52.6 then
            return
        end
        floorState.inOldIronforge = false
        return
    end
    -- Any other main-floor Ironforge district clears Old Ironforge state
    if sub ~= "" then
        floorState.inOldIronforge = false
    end
end

function NavRouter.GetTargetFloorRelation(playerPos, uiMapId, x, y, questId, kind)
    if not playerPos or not playerPos.uiMapId or not uiMapId then return nil end
    UpdatePlayerFloorState(playerPos)

    local pMap = playerPos.uiMapId
    -- 1) Ironforge (1455): Old Ironforge (Lower Vaults) <-> Main Floor (The High Seat / Great Forge)
    if pMap == 1455 then
        local targetLower = IsTargetInOldIronforge(uiMapId, x, y, questId)
        if floorState.inOldIronforge and not targetLower then
            local mx = (playerPos.x or 0) * 100.0
            local my = (playerPos.y or 0) * 100.0
            local wps = {}
            if mx < 43.8 and my < 49.5 then
                wps[#wps + 1] = { map = 1455, x = OLD_IF_BEND_X, y = OLD_IF_BEND_Y }
            end
            if my < 50.6 then
                wps[#wps + 1] = { map = 1455, x = OLD_IF_MID_X, y = OLD_IF_MID_Y }
            end
            wps[#wps + 1] = { map = 1455, x = OLD_IF_DOOR_X, y = OLD_IF_DOOR_Y }
            return {
                dir = "UP",
                short = ns.L["Upstairs"],
                hint = ns.L["Exit Old Ironforge stairs UP to The High Seat"],
                mode = "PREPEND",
                waypoints = wps,
                anchor = { map = 1455, x = OLD_IF_DOOR_X, y = OLD_IF_DOOR_Y },
            }
        elseif (not floorState.inOldIronforge) and targetLower then
            return {
                dir = "DOWN",
                short = ns.L["Lower Floor"],
                hint = ns.L["Enter spiderweb passage left of King Magni down to Old Ironforge"],
                mode = "APPEND",
                waypoints = {
                    { map = 1455, x = OLD_IF_DOOR_X, y = OLD_IF_DOOR_Y },
                    { map = 1455, x = OLD_IF_MID_X,  y = OLD_IF_MID_Y },
                    { map = 1455, x = OLD_IF_BEND_X, y = OLD_IF_BEND_Y },
                },
                anchor = { map = 1455, x = OLD_IF_DOOR_X, y = OLD_IF_DOOR_Y },
            }
        end
    end

    -- 2) Undercity (1458): Underground City (IsIndoors) <-> Ruins of Lordaeron Surface (Outdoors / Tirisfal 1420)
    if pMap == 1458 then
        local indoors = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
        local tx = (type(x) == "number" and x <= 1.0) and (x * 100.0) or (x or 0)
        local ty = (type(y) == "number" and y <= 1.0) and (y * 100.0) or (y or 0)
        local targetSurface = (uiMapId == 1420) or (uiMapId == 1458 and tx >= 58 and tx <= 76 and ty <= 24)
        local targetUnderground = (uiMapId == 1458) and not targetSurface
        if indoors and targetSurface then
            return {
                dir = "UP",
                short = ns.L["Upstairs"],
                hint = ns.L["Take Undercity Elevator UP to Ruins of Lordaeron"],
            }
        elseif (not indoors) and targetUnderground then
            return {
                dir = "DOWN",
                short = ns.L["Lower Floor"],
                hint = ns.L["Take Undercity Elevator DOWN into Undercity"],
            }
        end
    end

    return nil
end

local function SpliceFloorWaypointsIntoRoute(route, floorRel, pCont, px, py, gCont, gx, gy)
    if not route or not route.legs or not floorRel or not floorRel.waypoints then return end
    local wpWorld = {}
    for i = 1, #floorRel.waypoints do
        local wp = floorRel.waypoints[i]
        local c, wx, wy = NavRouter.MapPosToWorld(wp.map, wp.x, wp.y)
        if c == pCont and wx and wy then
            wpWorld[#wpWorld + 1] = { x = wx, y = wy }
        end
    end
    if #wpWorld == 0 then return end

    if floorRel.mode == "PREPEND" then
        -- Replace/prepend onto first WALK leg on pCont: player -> staircase waypoints -> rest of route
        local firstWalk = route.legs[1]
        if firstWalk and firstWalk.kind == "WALK" and firstWalk.map == pCont and firstWalk.points then
            local newPts = { { x = px, y = py } }
            for i = 1, #wpWorld do newPts[#newPts + 1] = wpWorld[i] end
            for i = 1, #firstWalk.points do
                local lp = firstWalk.points[i]
                local prev = newPts[#newPts]
                if not prev or math.sqrt((lp.x - prev.x) ^ 2 + (lp.y - prev.y) ^ 2) > 4 then
                    newPts[#newPts + 1] = lp
                end
            end
            firstWalk.points = newPts
        else
            local newPts = { { x = px, y = py } }
            for i = 1, #wpWorld do newPts[#newPts + 1] = wpWorld[i] end
            table.insert(route.legs, 1, {
                kind = "WALK",
                map = pCont,
                points = newPts,
                yards = 60,
                sec = 8,
            })
        end
    elseif floorRel.mode == "APPEND" and pCont == gCont then
        local lastWalk = route.legs[#route.legs]
        if lastWalk and lastWalk.kind == "WALK" and lastWalk.map == gCont and lastWalk.points then
            local newPts = {}
            for i = 1, #lastWalk.points do newPts[#newPts + 1] = lastWalk.points[i] end
            for i = 1, #wpWorld do
                local prev = newPts[#newPts]
                if not prev or math.sqrt((wpWorld[i].x - prev.x) ^ 2 + (wpWorld[i].y - prev.y) ^ 2) > 4 then
                    newPts[#newPts + 1] = wpWorld[i]
                end
            end
            newPts[#newPts + 1] = { x = gx, y = gy }
            lastWalk.points = newPts
        end
    end
end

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

    -- Check for curated quest-aware step guide (e.g. Cozy Sleeping Bag wall climbs, dam drops, hidden trails!)
    local guideInfo = ResolveCuratedGuideSteps(target, pCont, px, py)
    local guideStepIdx = 0
    if guideInfo then
        guideStepIdx = guideInfo.activeStep
        local activeSt = guideInfo.steps[guideStepIdx]
        if activeSt then
            gCont, gx, gy = activeSt.cont, activeSt.x, activeSt.y
        end
    end

    -- Multi-floor transition check (Old Ironforge <-> High Seat, Undercity <-> Surface)
    local floorRel = NavRouter.GetTargetFloorRelation(playerPos, target.uiMapId, target.x, target.y, target.questId, target.kind)
    local floorKey = floorRel and (floorRel.dir .. ":" .. tostring(floorRel.waypoints and #floorRel.waypoints or 0)) or "SAME"

    local mode = NavRouter.GetMode()
    local destLocKind = ResolveTargetLocKind(target)
    local now = (type(GetTime) == "function") and GetTime() or 0
    local destKey = string.format("%s:%s:%s:%d:%d:%d:%d:%d",
        mode, floorKey, destLocKind or "OUT", target.questId or 0, guideStepIdx, gCont, math.floor(gx / 8), math.floor(gy / 8))

    local needRecalc = (not cachedRoute) or (cachedKey ~= destKey)
    if not needRecalc and cachedRoute then
        BuildStepSummary(cachedRoute, pCont, px, py)
        local onTaxiNow = (type(UnitOnTaxi) == "function") and ns.SafeBool(UnitOnTaxi("player"), false) or false
        local activeLeg = cachedRoute.legs and cachedRoute.legs[cachedRoute.activeLegIdx or 1]
        if not (onTaxiNow and activeLeg and activeLeg.kind == "FLIGHT") and (now - cachedAt) >= ROUTE_RECALC_SEC then
            if (cachedRoute.minDistToRoute or 0) > OFF_PATH_RECALC
                or (cachedRoute.distFromStartAnchor or 0) > 26.0 then
                needRecalc = true
            end
        end
    end

    if needRecalc then
        local t0 = (type(debugprofilestop) == "function") and debugprofilestop() or nil
        -- Gentle one-time tip on long trips if this continent's Flight Masters haven't been synced yet
        local onlyKnown = not (ns.db and ns.db.gps and ns.db.gps.onlyKnownFlights == false)
        if onlyKnown and ns.charDb and not (ns.charDb.taxiSyncedContinents and ns.charDb.taxiSyncedContinents[pCont])
            and not taxiTipShown[pCont] then
            local tripDist = (pCont == gCont) and math.sqrt((gx - px) ^ 2 + (gy - py) ^ 2) or 9999
            if tripDist >= 1100 then
                taxiTipShown[pCont] = true
                ns.Print("Tip: Talk to any Flight Master once on |cff4fd1ff" .. ContinentDisplayName(pCont) .. "|r so GPS knows your unlocked flight paths!")
            end
        end
        if floorRel and floorRel.anchor and floorRel.mode == "PREPEND" then
            -- Two-stage floor exit (e.g. Old Ironforge -> High Seat doorway):
            -- Route cleanly ONLY along the lower-floor staircase to the doorway so 2D projection never shortcuts through walls!
            local pts = { { x = px, y = py } }
            local totalYd = 0
            local lastX, lastY = px, py
            for wi = 1, #(floorRel.waypoints or {}) do
                local wp = floorRel.waypoints[wi]
                local wc, wx, wy = NavRouter.MapPosToWorld(wp.map, wp.x, wp.y)
                if wc == pCont and wx and wy then
                    local segD = math.sqrt((wx - lastX) ^ 2 + (wy - lastY) ^ 2)
                    if segD > 3 then
                        -- Insert gentle intermediate points for smooth ribbon curves along the stairs
                        if segD > 12 then
                            pts[#pts + 1] = { x = lastX + (wx - lastX) * 0.35, y = lastY + (wy - lastY) * 0.35 }
                            pts[#pts + 1] = { x = lastX + (wx - lastX) * 0.70, y = lastY + (wy - lastY) * 0.70 }
                        end
                        pts[#pts + 1] = { x = wx, y = wy }
                        totalYd = totalYd + segD
                        lastX, lastY = wx, wy
                    end
                end
            end
            local walkSpd = EstimateWalkSpeed()
            cachedRoute = {
                mode = mode,
                legs = {
                    {
                        kind = "WALK",
                        map = pCont,
                        points = pts,
                        yards = totalYd,
                        sec = totalYd / walkSpd,
                    },
                },
                totalSec = totalYd / walkSpd,
                goalMap = pCont,
                goalX = lastX,
                goalY = lastY,
            }
        elseif floorRel and floorRel.anchor and floorRel.mode == "APPEND" then
            -- Two-stage floor descent (e.g. Main Ironforge -> Old Ironforge spiderweb doorway):
            -- Route cleanly along upper streets ONLY to the stairs doorway (never drawing a straight laser across the lava to the lower floor)!
            local ac, ax, ay = NavRouter.MapPosToWorld(floorRel.anchor.map, floorRel.anchor.x, floorRel.anchor.y)
            if ac == pCont and ax and ay then
                cachedRoute = RunAStar(pCont, px, py, ac, ax, ay, mode)
            else
                cachedRoute = RunAStar(pCont, px, py, gCont, gx, gy, mode)
            end
        else
            cachedRoute = RunAStar(pCont, px, py, gCont, gx, gy, mode)
        end
        cachedKey = destKey
        cachedAt = now
        routeRevision = routeRevision + 1
        if cachedRoute then
            AnnotateWalkLegLocations(cachedRoute, destLocKind, target.uiMapId)
            BuildStepSummary(cachedRoute, pCont, px, py)
            EvaluateAlternateShortcuts(cachedRoute, pCont, px, py, gCont, gx, gy, mode)
            -- Build Route Comparison summary (Active ETA & est. Flight Copper Cost vs. Direct Walk vs. Shortcut)
            do
                local flightSec, hasFlight, hasShip = 0, false, false
                local legs = cachedRoute.legs or {}
                for li = 1, #legs do
                    local lg = legs[li]
                    if lg.kind == "FLIGHT" then
                        hasFlight = true
                        flightSec = flightSec + (lg.sec or 60)
                    elseif lg.kind == "BOAT" or lg.kind == "ZEPPELIN" or lg.kind == "TRAM" then
                        hasShip = true
                    end
                end
                local estCopper = hasFlight and math.max(50, math.floor(flightSec * 1.4 + 0.5) * 5) or 0
                local walkOnlySec = cachedRoute.exactWalkSec
                if not walkOnlySec and pCont == gCont and px and py and gx and gy then
                    local straightYd = math.sqrt((gx - px) ^ 2 + (gy - py) ^ 2)
                    local walkSpd = EstimateWalkSpeed()
                    -- Typical road detour factor ~1.22x straight line
                    walkOnlySec = (straightYd * 1.22) / math.max(4.5, walkSpd)
                end
                cachedRoute.estCopper = estCopper
                cachedRoute.compare = {
                    activeSec = cachedRoute.totalSec or 0,
                    activeKind = hasFlight and "Flight + Road" or (hasShip and "Transit + Road" or "Road / Walk"),
                    estCopper = estCopper,
                    walkOnlySec = walkOnlySec,
                    hasFlight = hasFlight,
                }
            end
            if guideInfo then
                cachedRoute.guideOverlay = guideInfo
            else
                BuildAlternateAreaBranches(cachedRoute, pCont, px, py, gCont, gx, gy, target, mode)
                BuildEscortPathOverlay(cachedRoute, target)
                if target.questId and ns.QuestData and ns.QuestData.GetQuestExtraStepHint then
                    cachedRoute.extraStepHint = ns.QuestData.GetQuestExtraStepHint(target.questId)
                end
            end
        end
        if t0 and type(debugprofilestop) == "function" then
            local dtMs = debugprofilestop() - t0
            perfStats.routes = perfStats.routes + 1
            perfStats.lastMs = dtMs
            if dtMs > perfStats.maxMs then perfStats.maxMs = dtMs end
        end
    end

    -- Apply live curated guide callout on the Compass GPS strip when approaching the trick/parkour step (<= 220 yd)!
    if cachedRoute and cachedRoute.guideOverlay then
        local gInf = cachedRoute.guideOverlay
        local st = gInf.steps[gInf.activeStep]
        if st and st.tip and st.tip ~= "" then
            cachedRoute.guideActiveTip = st.tip
            cachedRoute.guideActiveKind = st.kind
            if pCont == st.cont then
                local dSt = math.sqrt((px - st.x) ^ 2 + (py - st.y) ^ 2)
                if dSt <= 220 then
                    local kTag = (st.kind == "CLIMB" and "|cfff06cffClimb|r")
                        or (st.kind == "JUMP" and "|cffffb84dJump|r")
                        or (st.kind == "INTERACT" and "|cff00ff96Click|r")
                        or "|cffd2a4ffTrail|r"
                    cachedRoute.stepText = string.format("%s %s (%d yd)", kTag, st.tip, math.floor(dSt + 0.5))
                end
            end
        end
    end

    -- Apply live multi-floor elevation callout (Old Ironforge <-> High Seat, Undercity <-> Surface)
    if cachedRoute then
        if floorRel then
            cachedRoute.floorDir = floorRel.dir
            cachedRoute.floorShort = floorRel.short
            cachedRoute.floorHint = floorRel.hint
            local fBadge = (floorRel.dir == "UP") and "|cff00ff96▲ UP|r " or "|cffffb84d▼ DOWN|r "
            cachedRoute.stepText = fBadge .. "|cffd9f2ff" .. floorRel.hint .. "|r"
        else
            cachedRoute.floorDir = nil
            cachedRoute.floorShort = nil
            cachedRoute.floorHint = nil
        end
    end

    return cachedRoute
end

function NavRouter.GetCachedRoute()
    if not NavRouter.IsEnabled() then return nil end
    return cachedRoute
end

-- Reusable scratch buffers for GetMinimapPolyline (eliminates per-tick table allocations!)
local mmPolyPts = {}
local mmAnchorA = {}
local mmAnchorB = {}

-- Returns ordered remaining walking points { {wx, wy}, ... } on the player's current continent
-- (starting at player's live world position) for drawing the glowing Minimap GPS line!
function NavRouter.GetMinimapPolyline(playerPos)
    if not NavRouter.IsEnabled() or not cachedRoute or not cachedRoute.legs then return nil end
    local pCont, px, py = NavRouter.GetPlayerWorldPos(playerPos)
    if not pCont then return nil end

    local activeIdx = cachedRoute.activeLegIdx or 1
    local leg = cachedRoute.legs[activeIdx]
    if not leg then return nil end

    for i = #mmPolyPts, 1, -1 do mmPolyPts[i] = nil end
    local pts = mmPolyPts
    local playerIndoors = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
    local destLocKind = cachedRoute.destLocKind
    if leg.kind == "WALK" and leg.map == pCont and leg.points and #leg.points >= 2 then
        local lpts = leg.points
        local nPts = #lpts
        local hintIdx = ns.Clamp(cachedRoute.activeWalkPtIdx or 1, 1, nPts)
        -- Live closest-point projection on a tight window around hintIdx so the minimap ribbon
        -- glides smoothly at 60fps with ZERO 0.22s snap-back or twitchy hook under the player arrow!
        local winLo = math.max(1, hintIdx - 12)
        local winHi = math.min(nPts - 1, hintIdx + 18)
        local bestD2 = 1e18
        local bestSeg = math.min(hintIdx, nPts - 1)
        local projX, projY = lpts[bestSeg].x, lpts[bestSeg].y
        for si = winLo, winHi do
            local a, b = lpts[si], lpts[si + 1]
            local vx, vy = b.x - a.x, b.y - a.y
            local len2 = vx * vx + vy * vy
            local t = 0
            if len2 > 1e-4 then
                t = ((px - a.x) * vx + (py - a.y) * vy) / len2
                if t < 0 then t = 0 elseif t > 1 then t = 1 end
            end
            local cx, cy = a.x + vx * t, a.y + vy * t
            local d2 = (px - cx) * (px - cx) + (py - cy) * (py - cy)
            if d2 < bestD2 then
                bestD2 = d2
                bestSeg = si
                projX, projY = cx, cy
            end
        end

        local firstNext = lpts[bestSeg + 1] or lpts[nPts]
        local pLocKind = firstNext and firstNext.locKind or nil
        local pLocBlend = firstNext and firstNext.locBlend or 0.0
        local pDanger = firstNext and firstNext.danger or 0
        if playerIndoors then
            if destLocKind == "CAVE" then
                pLocKind = "CAVE"; pLocBlend = 1.0
            elseif not destLocKind then
                pLocKind = "INDOORS"; pLocBlend = 0.85
            end
        end

        -- When on/near the road (<= 10 yd), anchor smoothly at the exact projected road point so the
        -- ribbon stays rock-steady under the player arrow; when off-road, connect cleanly to (projX, projY).
        local anchorX, anchorY = projX, projY
        if bestD2 > 100.0 then
            mmAnchorA.x, mmAnchorA.y = px, py
            mmAnchorA.locKind, mmAnchorA.locBlend, mmAnchorA.danger = pLocKind, pLocBlend, pDanger
            pts[#pts + 1] = mmAnchorA
        end
        mmAnchorB.x, mmAnchorB.y = anchorX, anchorY
        mmAnchorB.locKind, mmAnchorB.locBlend, mmAnchorB.danger = pLocKind, pLocBlend, pDanger
        pts[#pts + 1] = mmAnchorB

        local startPt = bestSeg + 1
        for i = startPt, nPts do
            local lp = lpts[i]
            -- Skip ultra-close initial vertex right on top of the anchor (< 2.2 yd) to prevent micro-hooks
            if i == startPt and i < nPts then
                local dx0, dy0 = lp.x - anchorX, lp.y - anchorY
                if (dx0 * dx0 + dy0 * dy0) < 4.84 then
                    lp = nil
                end
            end
            if lp then
                if playerIndoors and destLocKind == "CAVE" and (lp.locBlend or 0) < 1.0 then
                    pts[#pts + 1] = { x = lp.x, y = lp.y, locKind = "CAVE", locBlend = 1.0, danger = lp.danger or 0 }
                else
                    pts[#pts + 1] = lp
                end
                -- Only need points within ~650 yards for the minimap
                local dx = lp.x - px
                local dy = lp.y - py
                if (dx * dx + dy * dy) > 650 * 650 then
                    break
                end
            end
        end
    elseif (leg.fromMap or leg.map) == pCont then
        local onTaxi = (leg.kind == "FLIGHT") and (type(UnitOnTaxi) == "function") and ns.SafeBool(UnitOnTaxi("player"), false) or false
        if onTaxi and leg.toX and leg.toY then
            mmAnchorA.x, mmAnchorA.y, mmAnchorA.locKind, mmAnchorA.locBlend, mmAnchorA.danger = px, py, nil, 0, 0
            mmAnchorB.x, mmAnchorB.y, mmAnchorB.locKind, mmAnchorB.locBlend, mmAnchorB.danger = leg.toX, leg.toY, nil, 0, 0
            pts[1] = mmAnchorA
            pts[2] = mmAnchorB
        elseif leg.fromX and leg.fromY then
            mmAnchorA.x, mmAnchorA.y, mmAnchorA.locKind, mmAnchorA.locBlend, mmAnchorA.danger = px, py, nil, 0, 0
            mmAnchorB.x, mmAnchorB.y, mmAnchorB.locKind, mmAnchorB.locBlend, mmAnchorB.danger = leg.fromX, leg.fromY, nil, 0, 0
            pts[1] = mmAnchorA
            pts[2] = mmAnchorB
        end
    end

    if #pts < 2 then return nil end

    -- Also gather any nearby alternate spawn-area branch polylines, escort path, or curated quest guide trail
    local branchPolylines = nil
    if cachedRoute.altBranches and #cachedRoute.altBranches > 0 then
        for bi = 1, #cachedRoute.altBranches do
            local br = cachedRoute.altBranches[bi]
            if br.map == pCont and br.points and #br.points >= 2 then
                local bpts = {}
                if br.startsAtPlayer then
                    bpts[1] = { x = px, y = py, locKind = br.points[1].locKind, locBlend = br.points[1].locBlend }
                end
                local startIdx = br.startsAtPlayer and 2 or 1
                local anyNear = false
                for pi = startIdx, #br.points do
                    local lp = br.points[pi]
                    local dx = lp.x - px
                    local dy = lp.y - py
                    if (dx * dx + dy * dy) <= 680 * 680 then
                        anyNear = true
                    end
                    bpts[#bpts + 1] = lp
                end
                if anyNear and #bpts >= 2 then
                    branchPolylines = branchPolylines or {}
                    branchPolylines[#branchPolylines + 1] = { kind = "BRANCH", points = bpts }
                end
            end
        end
    end

    -- Automatic Escort Path ribbon on Minimap!
    if cachedRoute.escortOverlay and cachedRoute.escortOverlay.map == pCont and cachedRoute.escortOverlay.points then
        local ePts = cachedRoute.escortOverlay.points
        local anyNear = false
        for pi = 1, #ePts do
            local dx = ePts[pi].x - px
            local dy = ePts[pi].y - py
            if (dx * dx + dy * dy) <= 680 * 680 then anyNear = true; break end
        end
        if anyNear and #ePts >= 2 then
            branchPolylines = branchPolylines or {}
            branchPolylines[#branchPolylines + 1] = { kind = "ESCORT", points = ePts }
        end
    end

    -- Curated Guide step trail on Minimap (e.g. Cozy Sleeping Bag wall climb -> tower -> satchel)!
    if cachedRoute.guideOverlay and cachedRoute.guideOverlay.steps and #cachedRoute.guideOverlay.steps >= 2 then
        local gPts = {}
        local gInf = cachedRoute.guideOverlay
        for si = gInf.activeStep, #gInf.steps do
            local st = gInf.steps[si]
            if st.cont == pCont then
                gPts[#gPts + 1] = { x = st.x, y = st.y }
            end
        end
        if #gPts >= 2 then
            branchPolylines = branchPolylines or {}
            branchPolylines[#branchPolylines + 1] = { kind = "GUIDE", points = gPts }
        end
    end

    return pts, pCont, px, py, cachedRoute.mode, branchPolylines
end

-- Liang-Barsky clip of segment (x1,y1)->(x2,y2) to [minV, maxV] x [minV, maxV]
local function ClipSegmentToUnitBox(x1, y1, x2, y2)
    local minV, maxV = 0.002, 0.998
    local dx = x2 - x1
    local dy = y2 - y1
    local t0, t1 = 0.0, 1.0
    local p, q
    for edge = 1, 4 do
        if edge == 1 then p = -dx; q = x1 - minV
        elseif edge == 2 then p = dx; q = maxV - x1
        elseif edge == 3 then p = -dy; q = y1 - minV
        else p = dy; q = maxV - y1 end
        if p == 0 then
            if q < 0 then return nil end
        else
            local r = q / p
            if p < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    local cx1 = x1 + t0 * dx
    local cy1 = y1 + t0 * dy
    local cx2 = x1 + t1 * dx
    local cy2 = y1 + t1 * dy
    if (cx2 - cx1) * (cx2 - cx1) + (cy2 - cy1) * (cy2 - cy1) < 1e-8 then
        return nil
    end
    return cx1, cy1, cx2, cy2
end

-- Returns projected 0..1 segments + transit hub stops for WorldMapFrame on viewUiMapId
function NavRouter.GetWorldMapSegments(viewUiMapId)
    if not NavRouter.IsEnabled() or not viewUiMapId then
        return nil
    end
    -- Lazy-compute route if World Map opens before Compass has ticked (or when Compass is hidden)
    if not cachedRoute and ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetCompassTarget then
        local pPos = ns.QuestData.GetPlayerPosition()
        local target = pPos and ns.QuestData.GetCompassTarget(pPos) or nil
        if pPos and target then
            NavRouter.GetActiveRoute(pPos, target)
        end
    end
    if not cachedRoute or not cachedRoute.legs then
        return nil
    end

    local segs = {}
    local stops = {}
    local activeIdx = cachedRoute.activeLegIdx or 1
    local pCont, px, py = NavRouter.GetPlayerWorldPos()

    local function PushClippedSeg(x1, y1, x2, y2, kind, locKind, locBlend, isBranch, danger)
        if not (x1 and y1 and x2 and y2) then return end
        local cx1, cy1, cx2, cy2 = ClipSegmentToUnitBox(x1, y1, x2, y2)
        if cx1 then
            segs[#segs + 1] = {
                x1 = cx1, y1 = cy1,
                x2 = cx2, y2 = cy2,
                kind = kind,
                locKind = locKind,
                locBlend = locBlend or 0.0,
                isBranch = isBranch and true or false,
                danger = danger or 0,
            }
        end
    end

    local function PushStop(mx, my, kind, title, detail)
        if mx and my and mx >= 0.005 and mx <= 0.995 and my >= 0.005 and my <= 0.995 then
            stops[#stops + 1] = {
                x = mx, y = my,
                kind = kind,
                title = title,
                detail = detail,
            }
        end
    end

    local playerIndoors = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
    local destLocKind = cachedRoute.destLocKind
    local minStep2 = 0.000016 -- ~0.004 normalized map units (~3px) keeps continent/world lines ultra-crisp!

    -- 1) Emit softer secondary branch paths FIRST so the bright primary route always renders crisply on top!
    if cachedRoute.altBranches and #cachedRoute.altBranches > 0 then
        for bi = 1, #cachedRoute.altBranches do
            local br = cachedRoute.altBranches[bi]
            if br.points and #br.points >= 2 then
                local prevMx, prevMy = nil, nil
                local prevLk, prevLb = nil, 0.0
                local startIdx = 1
                if br.startsAtPlayer and pCont == br.map and px and py then
                    prevMx, prevMy = NavRouter.WorldToMapPos(br.map, px, py, viewUiMapId)
                    prevLk = br.points[1].locKind
                    prevLb = br.points[1].locBlend or 0.0
                    startIdx = 2
                end
                local totalB = #br.points
                for pi = startIdx, totalB do
                    local pt = br.points[pi]
                    local mx, my = NavRouter.WorldToMapPos(br.map, pt.x, pt.y, viewUiMapId)
                    local curLk = pt.locKind
                    local curLb = pt.locBlend or 0.0
                    if mx and my then
                        if prevMx and prevMy then
                            local d2 = (mx - prevMx) * (mx - prevMx) + (my - prevMy) * (my - prevMy)
                            if d2 >= minStep2 or pi == totalB or curLk ~= prevLk then
                                PushClippedSeg(prevMx, prevMy, mx, my, "WALK", curLk or prevLk, (prevLb + curLb) * 0.5, true)
                                prevMx, prevMy = mx, my
                                prevLk, prevLb = curLk, curLb
                            end
                        else
                            prevMx, prevMy = mx, my
                            prevLk, prevLb = curLk, curLb
                        end
                    else
                        prevMx, prevMy = nil, nil
                        prevLk, prevLb = nil, 0.0
                    end
                end
            end
        end
    end

    -- 2) Emit primary route legs (Roads, Flights, Boats, Zeppelins, Tram, Portals)
    for li = activeIdx, #cachedRoute.legs do
        local lg = cachedRoute.legs[li]
        if lg.kind == "WALK" and lg.points then
            local prevMx, prevMy = nil, nil
            local prevLk, prevLb, prevDanger = nil, 0.0, 0
            local startPt = 1
            if li == activeIdx then
                startPt = cachedRoute.activeWalkPtIdx or 1
                if pCont == lg.map and px and py then
                    prevMx, prevMy = NavRouter.WorldToMapPos(lg.map, px, py, viewUiMapId)
                    local firstNext = lg.points[startPt]
                    prevLk = firstNext and firstNext.locKind or nil
                    prevLb = firstNext and firstNext.locBlend or 0.0
                    prevDanger = firstNext and firstNext.danger or 0
                    if playerIndoors then
                        if destLocKind == "CAVE" then
                            prevLk = "CAVE"; prevLb = 1.0
                        elseif not destLocKind then
                            prevLk = "INDOORS"; prevLb = 0.85
                        end
                    end
                end
            end
            local totalPts = #lg.points
            for pi = startPt, totalPts do
                local pt = lg.points[pi]
                local mx, my = NavRouter.WorldToMapPos(lg.map, pt.x, pt.y, viewUiMapId)
                local curLk = pt.locKind
                local curLb = pt.locBlend or 0.0
                local curDanger = pt.danger or 0
                if playerIndoors and destLocKind == "CAVE" and li == activeIdx then
                    curLk = "CAVE"; curLb = 1.0
                end
                if mx and my then
                    if prevMx and prevMy then
                        local d2 = (mx - prevMx) * (mx - prevMx) + (my - prevMy) * (my - prevMy)
                        if d2 >= minStep2 or pi == totalPts or curLk ~= prevLk or curDanger ~= prevDanger then
                            local segLk = curLk or prevLk
                            local segLb = (prevLb + curLb) * 0.5
                            local segDanger = math.max(prevDanger, curDanger)
                            PushClippedSeg(prevMx, prevMy, mx, my, "WALK", segLk, segLb, false, segDanger)
                            prevMx, prevMy = mx, my
                            prevLk, prevLb, prevDanger = curLk, curLb, curDanger
                        end
                    else
                        prevMx, prevMy = mx, my
                        prevLk, prevLb, prevDanger = curLk, curLb, curDanger
                    end
                else
                    prevMx, prevMy = nil, nil
                    prevLk, prevLb, prevDanger = nil, 0.0, 0
                end
            end
        elseif lg.kind == "FLIGHT" then
            local x1, y1 = NavRouter.WorldToMapPos(lg.map, lg.fromX, lg.fromY, viewUiMapId)
            local x2, y2 = NavRouter.WorldToMapPos(lg.map, lg.toX, lg.toY, viewUiMapId)
            local fInfo = string.format("Fly: %s > %s (~%s)",
                ShortPlaceName(lg.fromName or "?"), ShortPlaceName(lg.toName or "?"), FormatEta(lg.sec or 60))
            PushClippedSeg(x1, y1, x2, y2, "FLIGHT")
            PushStop(x1, y1, "FLIGHT", "Flight Master: " .. tostring(lg.fromName or "Depart"), fInfo)
            PushStop(x2, y2, "FLIGHT", "Flight Landing: " .. tostring(lg.toName or "Arrive"), fInfo)
        elseif lg.kind == "TRAM" or lg.kind == "PORTAL" or lg.kind == "BOAT" or lg.kind == "ZEPPELIN" then
            local x1, y1 = NavRouter.WorldToMapPos(lg.fromMap, lg.fromX, lg.fromY, viewUiMapId)
            local x2, y2 = NavRouter.WorldToMapPos(lg.toMap, lg.toX, lg.toY, viewUiMapId)
            -- Draws both same-continent routes AND cross-ocean Boat/Zeppelin routes on Azeroth World Map (947)!
            if x1 and y1 and x2 and y2 then
                PushClippedSeg(x1, y1, x2, y2, lg.kind)
            end
            if lg.kind == "BOAT" or lg.kind == "ZEPPELIN" then
                local lbl = (lg.kind == "BOAT") and "Boat" or "Zeppelin"
                local tInfo = string.format("%s: %s > %s (~%s)", lbl,
                    ShortPlaceName(lg.fromName or "?"), ShortPlaceName(lg.toName or "?"), FormatEta(lg.sec or 120))
                PushStop(x1, y1, lg.kind, "Board " .. lbl .. ": " .. tostring(lg.fromName or "Pier"), tInfo)
                PushStop(x2, y2, lg.kind, lbl .. " Arrival: " .. tostring(lg.toName or "Pier"), tInfo)
            else
                local pName = tostring(lg.name or (lg.kind == "TRAM" and "Deeprun Tram" or "Portal"))
                PushStop(x1, y1, lg.kind, "Enter: " .. pName, "GPS Transit Step (~" .. FormatEta(lg.sec or 15) .. ")")
                PushStop(x2, y2, lg.kind, "Exit: " .. pName, "GPS Transit Step")
            end
        end
    end

    -- 3) Automatic Escort Path Overlay (World Map — warm Escort Gold-Orange ribbon!)
    if cachedRoute.escortOverlay and cachedRoute.escortOverlay.points and #cachedRoute.escortOverlay.points >= 2 then
        local eo = cachedRoute.escortOverlay
        local prevMx, prevMy = nil, nil
        local nE = #eo.points
        local npcLbl = tostring(eo.npcName or "Escort NPC")
        for pi = 1, nE do
            local pt = eo.points[pi]
            local mx, my = NavRouter.WorldToMapPos(eo.map, pt.x, pt.y, viewUiMapId)
            if mx and my then
                if pi == 1 then
                    PushStop(mx, my, "ESCORT", "Escort Start: " .. npcLbl, "Quest escort path begins here")
                elseif pi == nE then
                    PushStop(mx, my, "ESCORT", "Escort Finish: " .. npcLbl, "Quest escort completes here")
                end
                if prevMx and prevMy then
                    local d2 = (mx - prevMx) * (mx - prevMx) + (my - prevMy) * (my - prevMy)
                    if d2 >= minStep2 or pi == nE then
                        PushClippedSeg(prevMx, prevMy, mx, my, "ESCORT")
                        prevMx, prevMy = mx, my
                    end
                else
                    prevMx, prevMy = mx, my
                end
            else
                prevMx, prevMy = nil, nil
            end
        end
    end

    -- 4) Curated Quest Guide Overlay (Cozy Sleeping Bag wall climbs, dam drops & custom trails!)
    if cachedRoute.guideOverlay and cachedRoute.guideOverlay.steps then
        local gInf = cachedRoute.guideOverlay
        local prevMx, prevMy = nil, nil
        for si = gInf.activeStep, #gInf.steps do
            local st = gInf.steps[si]
            local mx, my = NavRouter.WorldToMapPos(st.cont, st.x, st.y, viewUiMapId)
            if mx and my then
                local stepTitle = string.format("Quest Guide Step %d (%s)", si, tostring(st.kind or "Step"))
                PushStop(mx, my, "GUIDE", stepTitle, tostring(st.tip or ""))
                if prevMx and prevMy then
                    PushClippedSeg(prevMx, prevMy, mx, my, "GUIDE")
                end
                prevMx, prevMy = mx, my
            else
                prevMx, prevMy = nil, nil
            end
        end
    end

    return segs, cachedRoute.mode, stops
end

function NavRouter.NormTaxiName(s)
    return NormTaxiName(s)
end

-- Returns the recommended Flight Master destination when the player opens a Taxi Map (if GPS route uses a flight!)
function NavRouter.GetRecommendedFlightDestination()
    if not NavRouter.IsEnabled() then return nil end
    -- Ensure route is freshly computed (especially right after TAXIMAP_OPENED syncs unlocked flight paths!)
    if not cachedRoute and ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetCompassTarget then
        local pPos = ns.QuestData.GetPlayerPosition()
        local target = pPos and ns.QuestData.GetCompassTarget(pPos) or nil
        if pPos and target then
            NavRouter.GetActiveRoute(pPos, target)
        end
    end
    if not cachedRoute or not cachedRoute.legs then return nil end

    local pCont = NavRouter.GetPlayerWorldPos()
    local activeIdx = cachedRoute.activeLegIdx or 1
    for offset = 0, 1 do
        local lg = cachedRoute.legs[activeIdx + offset]
        if lg and lg.kind == "FLIGHT" and (pCont == nil or lg.map == pCont) and lg.toName then
            return {
                toTaxi = lg.toTaxi,
                toName = lg.toName,
                normToName = NormTaxiName(lg.toName),
                shortToName = ShortPlaceName(lg.toName),
                fromName = lg.fromName,
                sec = lg.sec or 60,
                etaText = FormatEta(lg.sec or 60),
                mode = cachedRoute.mode or "SAFE",
            }
        end
    end
    return nil
end

function NavRouter.FormatETA(sec)
    return FormatEta(sec)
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

ns.RegisterEvent("UI_INFO_MESSAGE", function(_, msg)
    local m = ns.SafeString(msg, "")
    if m ~= "" and (m == ERR_NEWTAXIPATH or string.find(string.lower(m), "new flight path", 1, true)) then
        DiscoverNearestFlightMaster()
    end
end)

-- Auto-record exact world coordinates whenever the player sets their Hearthstone home at any Innkeeper!
ns.RegisterEvent("CONFIRM_BINDER", function()
    RecordCurrentBindLocation()
    NavRouter.Invalidate()
end)

ns.RegisterEvent("BIND_LOCATION_CHANGED", function()
    RecordCurrentBindLocation()
    NavRouter.Invalidate()
end)

local function CheckInstanceExitFloorState()
    if type(GetInstanceInfo) ~= "function" then return end
    local ok, _, _, _, _, _, _, _, instId = pcall(GetInstanceInfo)
    instId = (ok and ns.SafeNumber(instId, 0)) or 0
    if floorState.lastInstanceId == 3065 and instId == 0 then
        -- Just exited The Hall of Thanes directly into Old Ironforge!
        floorState.inOldIronforge = true
        NavRouter.Invalidate()
    end
    floorState.lastInstanceId = instId
end

ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    CheckInstanceExitFloorState()
end)

ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
    CheckInstanceExitFloorState()
end)

ns.RegisterEvent("ZONE_CHANGED", function()
    if ns.QuestData and ns.QuestData.GetPlayerPosition then
        local prev = floorState.inOldIronforge
        UpdatePlayerFloorState(ns.QuestData.GetPlayerPosition())
        if prev ~= floorState.inOldIronforge then
            NavRouter.Invalidate()
        end
    end
end)

ns.RegisterCallback("PIN_CHANGED", function()
    NavRouter.Invalidate()
end)

ns.RegisterCallback("PLAYER_LOGIN", function()
    -- Warm up nothing at login (lazy build on first route = 0ms login impact!)
end)
