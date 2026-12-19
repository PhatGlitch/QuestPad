local _, ns = ...

local MapOverlay = {}
ns.MapOverlay = MapOverlay

-- Forward-declared so ApplyBlizzardMinimapIcons can safely exclude QuestPad's own overlay frame
local mmOverlay = nil

--------------------------------------------------------------------------------
-- Constants & Texture Paths
--------------------------------------------------------------------------------
local ICON_BASE      = "Interface\\AddOns\\QuestPad\\Icons\\"
local TEX_AVAIL      = ICON_BASE .. "map_available.tga"
local TEX_TURNIN     = ICON_BASE .. "map_turnin.tga"
local TEX_OBJ        = ICON_BASE .. "map_objective.tga"
local TEX_PINNED     = ICON_BASE .. "map_pinned.tga"
local TEX_SPAWN      = ICON_BASE .. "map_spawn_dot.tga"
local TEX_SPAWN_OBJ  = ICON_BASE .. "map_spawn_obj.tga"
local TEX_AREA_CLOUD    = ICON_BASE .. "map_area_cloud.tga"
local TEX_BADGE_DUNGEON = ICON_BASE .. "map_badge_dungeon.tga"
local TEX_BADGE_PVP     = ICON_BASE .. "map_badge_pvp.tga"
local TEX_BADGE_CAVE    = ICON_BASE .. "map_badge_cave.tga"
local TEX_NAV_LINE      = ICON_BASE .. "nav_line.tga"
local TEX_NAV_HAZARD    = ICON_BASE .. "nav_hazard.tga"
local TEX_NAV_JOINT     = ICON_BASE .. "nav_joint.tga"
local TEX_DOT           = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Standard WoW Minimap yard radii per zoom level (0 = zoomed out .. 5 = zoomed in)
local MINIMAP_RADII_OUTDOOR = { [0] = 233.33, [1] = 200.0, [2] = 166.67, [3] = 133.33, [4] = 100.0, [5] = 66.67 }
local MINIMAP_RADII_INDOOR  = { [0] = 150.0,  [1] = 120.0, [2] = 90.0,   [3] = 60.0,   [4] = 40.0,  [5] = 25.0  }

-- NOTE: Deliberately KEEP "QuestBlobPinTemplate" visible so Blizzard's native hand-drawn organic quest areas stay on!
local BLIZZARD_QUEST_TEMPLATES = {
    "QuestPinTemplate",
    "StorylineQuestPinTemplate",
    "QuestOfferPinTemplate",
    "QuestHubPinTemplate",
    "QuestSessionPinTemplate",
    "QuestWaypointPinTemplate",
    "BonusObjectivePinTemplate",
    "WorldQuestPinTemplate",
    "ThreatObjectivePinTemplate",
}

-- Questie-style vibrant per-quest color wheel so overlapping quests in the same zone stay distinct
local QUEST_COLOR_PALETTE = {
    { 0.30, 0.85, 1.00 }, -- Sky Cyan
    { 1.00, 0.78, 0.25 }, -- Warm Gold
    { 1.00, 0.44, 0.40 }, -- Coral Red
    { 0.32, 0.94, 0.62 }, -- Mint Emerald
    { 1.00, 0.58, 0.26 }, -- Tangerine
    { 0.88, 0.48, 0.96 }, -- Orchid Pink
    { 0.46, 0.96, 0.92 }, -- Aqua
    { 0.82, 0.94, 0.34 }, -- Lime Gold
}

local function GetQuestColor(questId, isPinned, isParty)
    if isParty then
        return 0.78, 0.52, 1.00
    end
    if isPinned then
        return 0.26, 0.92, 1.00
    end
    local idx = ((tonumber(questId) or 1) % #QUEST_COLOR_PALETTE) + 1
    local c = QUEST_COLOR_PALETTE[idx]
    return c[1], c[2], c[3]
end

local QuestieDB = nil
local ZoneDB = nil

local featureCache = {}       -- [uiMapId] = { pins={}, areas={}, patrols={}, builtAt=time }
local areaQuestIndex = {}
local areaIndexBuilt = {}
local savedQuestPOICVar = nil
local savedMinimapBlobsCVar = nil
local savedMinimapTracking = {}
local applyingMinimapTracking = false
local pendingCVarApply = false
local pendingMinimapApply = false
local lastMinimapBlobHide = nil

local function SetCVarIfChanged(name, value)
    if ns.InCombat() or not (C_CVar and type(C_CVar.SetCVar) == "function" and type(C_CVar.GetCVar) == "function") then
        return false
    end
    local okG, cur = pcall(C_CVar.GetCVar, name)
    if okG and cur ~= nil and not ns.IsSecret(cur) then
        local a, b = tostring(cur), tostring(value)
        if a == b then return false end
        local na, nb = tonumber(a), tonumber(b)
        if na and nb and na == nb then return false end
    end
    pcall(C_CVar.SetCVar, name, tostring(value))
    return true
end

--------------------------------------------------------------------------------
-- QuestieDB & Coordinate Helpers
--------------------------------------------------------------------------------
local function BindQuestie()
    if QuestieDB and ZoneDB then return true end
    if ns.QuestData and ns.QuestData.GetDB and ns.QuestData.GetZoneDB then
        local db = ns.QuestData.GetDB()
        local zdb = ns.QuestData.GetZoneDB()
        if db and zdb then
            QuestieDB = db
            ZoneDB = zdb
            return true
        end
    end
    return false
end

local function UiMapToAreaId(uiMapId)
    if not uiMapId or not ZoneDB or type(ZoneDB.GetAreaIdByUiMapId) ~= "function" then return nil end
    local ok, id = pcall(ZoneDB.GetAreaIdByUiMapId, ZoneDB, uiMapId)
    if ok and type(id) == "number" and id > 0 then return id end
    return nil
end

local function AreaIdMatchesMap(areaId, targetUiMapId, targetAreaId)
    if not areaId then return false end
    if targetAreaId and areaId == targetAreaId then return true end
    if ZoneDB and type(ZoneDB.GetUiMapIdByAreaId) == "function" then
        local ok, mId = pcall(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaId)
        if ok and mId == targetUiMapId then return true end
    end
    return false
end

local function ToWorldCoords(uiMapId, nx, ny)
    if not (C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and type(CreateVector2D) == "function") then
        return nil, nil, nil
    end
    local ok, cont, wPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, CreateVector2D(nx, ny))
    if ok and cont and not ns.IsSecret(cont) and wPos and not ns.IsSecret(wPos) then
        local wx, wy = wPos.x, wPos.y
        if type(wx) == "number" and type(wy) == "number" and not ns.IsSecret(wx) and not ns.IsSecret(wy) then
            return cont, wx, wy
        end
    end
    return nil, nil, nil
end

local function GetMapWorldSize(uiMapId)
    if C_Map and type(C_Map.GetMapWorldSize) == "function" then
        local ok, w, h = pcall(C_Map.GetMapWorldSize, uiMapId)
        if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            return w, h
        end
    end
    return 2500, 1667
end

-- Check if viewedMapId is a zoomed-out Continent or World map
local function IsZoomedOutMap(uiMapId)
    if not (C_Map and type(C_Map.GetMapInfo) == "function" and uiMapId) then return false end
    local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
    if not ok or not info or ns.IsSecret(info) then return false end
    local mt = info.mapType
    if Enum and Enum.UIMapType then
        return mt == Enum.UIMapType.Continent or mt == Enum.UIMapType.World or mt == Enum.UIMapType.Cosmic
    end
    return mt == 0 or mt == 1 or mt == 2
end

-- Project a child zone coordinate (srcMapId, sx, sy) onto a zoomed-out Continent or World map (dstMapId)
local function ProjectZoneToParentMap(srcMapId, sx, sy, dstMapId)
    if not (srcMapId and dstMapId and type(sx) == "number" and type(sy) == "number") then
        return nil, nil
    end
    if srcMapId == dstMapId then
        return sx, sy
    end
    if not C_Map then return nil, nil end

    -- Path 1: Direct GetMapRectOnMap (handles Zone -> Continent AND Continent -> World cleanly!)
    if type(C_Map.GetMapRectOnMap) == "function" then
        local okR, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, srcMapId, dstMapId)
        if okR and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number"
            and not ns.IsSecret(minX) and (maxX > minX) and (maxY > minY) then
            local px = minX + sx * (maxX - minX)
            local py = minY + sy * (maxY - minY)
            if px > 0.01 and px < 0.99 and py > 0.01 and py < 0.99 then
                return px, py
            end
        end

        -- Two-hop projection (Zone -> Parent Continent -> World Map)
        if type(C_Map.GetMapInfo) == "function" then
            local okI, sInfo = pcall(C_Map.GetMapInfo, srcMapId)
            local parentId = (okI and sInfo and not ns.IsSecret(sInfo.parentMapID)) and sInfo.parentMapID or nil
            if parentId and parentId > 0 and parentId ~= srcMapId and parentId ~= dstMapId then
                local ok1, a1, a2, b1, b2 = pcall(C_Map.GetMapRectOnMap, srcMapId, parentId)
                local ok2, c1, c2, d1, d2 = pcall(C_Map.GetMapRectOnMap, parentId, dstMapId)
                if ok1 and ok2 and type(a1) == "number" and type(c1) == "number"
                    and (a2 > a1) and (b2 > b1) and (c2 > c1) and (d2 > d1) then
                    local midX = a1 + sx * (a2 - a1)
                    local midY = b1 + sy * (b2 - b1)
                    local px = c1 + midX * (c2 - c1)
                    local py = d1 + midY * (d2 - d1)
                    if px > 0.01 and px < 0.99 and py > 0.01 and py < 0.99 then
                        return px, py
                    end
                end
            end
        end
    end

    -- Path 2: World-coordinate projection (C_Map.GetWorldPosFromMapPos -> GetMapPosFromWorldPos)
    if type(C_Map.GetWorldPosFromMapPos) == "function" and type(C_Map.GetMapPosFromWorldPos) == "function"
        and type(CreateVector2D) == "function" then
        local okW, contId, wPos = pcall(C_Map.GetWorldPosFromMapPos, srcMapId, CreateVector2D(sx, sy))
        if okW and contId and not ns.IsSecret(contId) and wPos and not ns.IsSecret(wPos) then
            local okP, _, mPos = pcall(C_Map.GetMapPosFromWorldPos, contId, wPos, dstMapId)
            if okP and mPos and not ns.IsSecret(mPos) then
                local px, py = mPos:GetXY()
                if type(px) == "number" and type(py) == "number" and not ns.IsSecret(px) and not ns.IsSecret(py)
                    and px > 0.01 and px < 0.99 and py > 0.01 and py < 0.99 then
                    return px, py
                end
            end
        end
    end

    return nil, nil
end

-- Fast proximity clustering for objective spawns -> clean centroids + shaded areas!
local function ClusterPoints(points, clusterRadius)
    local clusters = {}
    local r2 = clusterRadius * clusterRadius
    for i = 1, #points do
        local p = points[i]
        local placed = false
        for c = 1, #clusters do
            local cl = clusters[c]
            local dx = p.x - cl.cx
            local dy = p.y - cl.cy
            if (dx * dx + dy * dy) <= r2 then
                table.insert(cl.pts, p)
                local n = #cl.pts
                cl.cx = cl.cx + (p.x - cl.cx) / n
                cl.cy = cl.cy + (p.y - cl.cy) / n
                placed = true
                break
            end
        end
        if not placed then
            table.insert(clusters, { cx = p.x, cy = p.y, pts = { p } })
        end
    end

    for c = 1, #clusters do
        local cl = clusters[c]
        local maxD = 0
        for i = 1, #cl.pts do
            local d = math.sqrt((cl.pts[i].x - cl.cx)^2 + (cl.pts[i].y - cl.cy)^2)
            if d > maxD then maxD = d end
        end
        cl.radius = ns.Clamp(maxD + 0.020, 0.026, 0.095)
    end
    return clusters
end

-- Build smooth organic spawn-hugging shaded cloud blobs (follows coastlines/camps/roads instead of straight polygons!)
local function BuildOrganicAreaBlobs(pts, uiMapId, questId, title, isPinned, isParty, outAreas)
    if type(pts) ~= "table" or #pts == 0 then return end
    local r, g, b = GetQuestColor(questId, isPinned, isParty)
    local mapW, mapH = GetMapWorldSize(uiMapId)
    local avgWorld = (mapW + mapH) * 0.5

    -- Tight micro-clustering (0.026 normalized) lets adjacent spawn clouds blend organically into terrain-hugging shapes
    local micro = ClusterPoints(pts, 0.026)
    local maxBlobs = isPinned and 32 or 18
    for c = 1, math.min(maxBlobs, #micro) do
        local cl = micro[c]
        local maxD = 0
        for i = 1, #cl.pts do
            local d = math.sqrt((cl.pts[i].x - cl.cx)^2 + (cl.pts[i].y - cl.cy)^2)
            if d > maxD then maxD = d end
        end
        local radNorm = ns.Clamp(maxD + 0.017, 0.020, 0.048)
        local cont, wx, wy = ToWorldCoords(uiMapId, cl.cx, cl.cy)
        table.insert(outAreas, {
            questId = questId,
            title = title,
            x = cl.cx,
            y = cl.cy,
            radiusNorm = radNorm,
            radiusYds = radNorm * avgWorld,
            cont = cont, wx = wx, wy = wy,
            r = r, g = g, b = b,
            isPinned = isPinned and true or false,
            isParty = isParty and true or false,
            priority = isPinned and 3 or (isParty and 2 or 1),
        })
    end
end

-- Collect ALL exact known mob/object spawn dots from QuestieDB (like Questie's exact spawn plotting!)
local function EmitAllExactSpawns(pts, uiMapId, questId, title, level, progressSummary, isPinned, isParty, outSpawns)
    if type(pts) ~= "table" or #pts == 0 then return end
    local r, g, b = GetQuestColor(questId, isPinned, isParty)
    local kept = {}
    -- Tight deduplication (0.0045 normalized ~= 0.45 map units) so every real mob spawn shows a crisp dot
    local minDist2 = 0.0045 * 0.0045
    local maxPerQuest = (isPinned or isParty) and 180 or 90
    local added = 0
    for i = 1, #pts do
        if added >= maxPerQuest then break end
        local p = pts[i]
        local tooClose = false
        for j = 1, #kept do
            local dx, dy = p.x - kept[j].x, p.y - kept[j].y
            if (dx * dx + dy * dy) <= minDist2 then
                tooClose = true
                break
            end
        end
        if not tooClose then
            table.insert(kept, p)
            local cont, wx, wy = ToWorldCoords(uiMapId, p.x, p.y)
            table.insert(outSpawns, {
                questId = questId,
                title = title,
                level = level,
                npcId = p.npcId,
                npcName = ns.SafeString(p.npcName, "Quest Target"),
                levelText = p.levelText or "",
                rankLabel = p.rankLabel or "",
                itemId = p.itemId,
                dropRate = p.dropRate,
                isVendor = p.isVendor and true or false,
                objText = ns.SafeString(p.objText, progressSummary or ""),
                spawnType = p.spawnType or "slay",
                uiMapId = uiMapId,
                x = p.x,
                y = p.y,
                cont = cont, wx = wx, wy = wy,
                r = r, g = g, b = b,
                isPinned = isPinned and true or false,
                isParty = isParty and true or false,
                priority = isPinned and 3 or (isParty and 2 or 1),
            })
            added = added + 1
        end
    end
end

local function EnsureAreaQuestIndex(areaId)
    if not areaId then return {} end
    if ns.QuestData and type(ns.QuestData.GetAreaStarterQuestIds) == "function" then
        return ns.QuestData.GetAreaStarterQuestIds(areaId)
    end
    return {}
end

--------------------------------------------------------------------------------
-- Feature Collector for Any uiMapId (Pins + Objective Areas + NPC Patrol Paths)
--------------------------------------------------------------------------------
local function CollectNPCSpawnsAndPatrols(npcIds, uiMapId, areaId, requireFriendly, outPts, outPatrols, seenPatrols, meta, spawnType, objText, itemId)
    if type(npcIds) ~= "table" or not QuestieDB then return end
    spawnType = spawnType or "slay"
    for _, npcId in pairs(npcIds) do
        local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
        if ok and npc and ((not requireFriendly) or npc.friendly ~= false) then
            local npcName = ns.SafeString(npc.name, "NPC")
            local info = ns.QuestData and ns.QuestData.GetNPCInfo and ns.QuestData.GetNPCInfo(npcId) or nil
            local lvText = (info and info.levelText) or ""
            local rkLabel = (info and info.rankLabel) or ""
            local dropRate = nil
            if type(itemId) == "number" and itemId > 0 and ns.QuestData and ns.QuestData.GetItemDropRate then
                dropRate = ns.QuestData.GetItemDropRate(itemId, npcId)
            end
            local addedStatic = false
            -- 1) Static / spawn coordinates
            if type(npc.spawns) == "table" then
                for sArea, coords in pairs(npc.spawns) do
                    if AreaIdMatchesMap(sArea, uiMapId, areaId) and type(coords) == "table" then
                        for i = 1, #coords do
                            local pair = coords[i]
                            if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number"
                                and pair[1] >= 0 and pair[2] >= 0 then
                                table.insert(outPts, {
                                    x = pair[1] / 100.0,
                                    y = pair[2] / 100.0,
                                    npcId = npcId,
                                    npcName = npcName,
                                    levelText = lvText,
                                    rankLabel = rkLabel,
                                    itemId = itemId,
                                    dropRate = dropRate,
                                    isVendor = requireFriendly and (itemId ~= nil),
                                    spawnType = spawnType,
                                    objText = objText,
                                })
                                addedStatic = true
                            end
                        end
                    end
                end
            end

            -- 2) Patrol Paths (npc.waypoints = { [areaId] = { { {x, y}, ... }, ... } })
            local hasPatrolHere = false
            if type(npc.waypoints) == "table" then
                for wArea, routes in pairs(npc.waypoints) do
                    if AreaIdMatchesMap(wArea, uiMapId, areaId) and type(routes) == "table" then
                        hasPatrolHere = true
                        local pKey = tostring(npcId) .. ":" .. tostring(wArea)
                        if not seenPatrols[pKey] then
                            seenPatrols[pKey] = true
                            for rIdx = 1, #routes do
                                local route = routes[rIdx]
                                if type(route) == "table" and #route >= 2 then
                                    local pts = {}
                                    for pIdx = 1, #route do
                                        local pt = route[pIdx]
                                        if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number"
                                            and pt[1] >= 0 and pt[2] >= 0 then
                                            local nx, ny = pt[1] / 100.0, pt[2] / 100.0
                                            local cont, wx, wy = ToWorldCoords(uiMapId, nx, ny)
                                            table.insert(pts, { x = nx, y = ny, cont = cont, wx = wx, wy = wy })
                                        end
                                    end
                                    if #pts >= 2 then
                                        table.insert(outPatrols, {
                                            npcId = npcId,
                                            npcName = npcName,
                                            questId = meta.questId,
                                            questTitle = meta.title,
                                            hostile = meta.hostile,
                                            isPinned = meta.isPinned,
                                            kind = meta.kind,
                                            points = pts,
                                        })
                                        -- If NPC had no static spawns, add patrol start/midpoint so it still gets exact dots
                                        if not addedStatic then
                                            local mid = pts[math.max(1, math.floor(#pts / 2))]
                                            table.insert(outPts, {
                                                x = mid.x, y = mid.y, npcId = npcId, npcName = npcName,
                                                levelText = lvText, rankLabel = rkLabel, itemId = itemId, dropRate = dropRate,
                                                spawnType = spawnType, objText = objText, isPatrolling = true,
                                            })
                                            if #pts >= 4 then
                                                table.insert(outPts, {
                                                    x = pts[1].x, y = pts[1].y, npcId = npcId, npcName = npcName,
                                                    levelText = lvText, rankLabel = rkLabel, itemId = itemId, dropRate = dropRate,
                                                    spawnType = spawnType, objText = objText, isPatrolling = true,
                                                })
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if hasPatrolHere then
                for k = #outPts, 1, -1 do
                    if outPts[k].npcId == npcId then
                        outPts[k].isPatrolling = true
                    else
                        break
                    end
                end
            end
        end
    end
end

local function CollectObjectSpawns(objIds, uiMapId, areaId, outPts, objText)
    if type(objIds) ~= "table" or not QuestieDB then return end
    for _, objId in pairs(objIds) do
        local ok, obj = pcall(QuestieDB.GetObject, QuestieDB, objId)
        if ok and obj and type(obj.spawns) == "table" then
            local objName = ns.SafeString(obj.name, "Object")
            for sArea, coords in pairs(obj.spawns) do
                if AreaIdMatchesMap(sArea, uiMapId, areaId) and type(coords) == "table" then
                    for i = 1, #coords do
                        local pair = coords[i]
                        if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number"
                            and pair[1] >= 0 and pair[2] >= 0 then
                            table.insert(outPts, {
                                x = pair[1] / 100.0,
                                y = pair[2] / 100.0,
                                npcName = objName,
                                spawnType = "object",
                                objText = objText,
                            })
                        end
                    end
                end
            end
        end
    end
end

local function BuildMapFeatures(uiMapId)
    local cached = featureCache[uiMapId]
    local now = GetTime and GetTime() or 0
    if cached and (now - cached.builtAt) < 4.0 then
        return cached
    end

    local pins = {}
    local areas = {}
    local patrols = {}
    local spawns = {}
    local seenPatrols = {}

    local hasQuestie = ns.QuestData and ns.QuestData.IsQuestieReady() and BindQuestie()
    local areaId = hasQuestie and UiMapToAreaId(uiMapId) or nil
    local pinnedQuestId = ns.QuestData and ns.QuestData.GetPinnedQuestId() or nil
    local pinnedWp = ns.QuestData and ns.QuestData.GetPinnedWaypoint() or nil

    local activeQuests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    local activeIds = {}
    for i = 1, #activeQuests do
        activeIds[activeQuests[i].questId] = true
    end

    -- Zoomed-out Continent / World map: project EVERY active quest's target onto the continent/world map!
    if IsZoomedOutMap(uiMapId) then
        for i = 1, #activeQuests do
            local q = activeQuests[i]
            local isPinned = (pinnedQuestId == q.questId)
            local srcMap, srcX, srcY, targetLabel = nil, nil, nil, nil

            if q.target and q.target.uiMapId and q.target.x and q.target.y then
                srcMap, srcX, srcY = q.target.uiMapId, q.target.x, q.target.y
                targetLabel = q.target.targetName
            elseif C_QuestLog and type(C_QuestLog.GetNextWaypoint) == "function" then
                local okW, mId, wx, wy = pcall(C_QuestLog.GetNextWaypoint, q.questId)
                if okW and not ns.IsSecret(mId) and not ns.IsSecret(wx) and not ns.IsSecret(wy)
                    and type(mId) == "number" and mId > 0 and type(wx) == "number" and type(wy) == "number"
                    and (wx > 0 or wy > 0) then
                    srcMap, srcX, srcY = mId, wx, wy
                end
            end
            if not srcMap and type(GetQuestUiMapID) == "function" then
                local okQ, qMap = pcall(GetQuestUiMapID, q.questId)
                if okQ and not ns.IsSecret(qMap) and type(qMap) == "number" and qMap > 0 then
                    srcMap, srcX, srcY = qMap, 0.5, 0.5
                end
            end

            if srcMap and srcX and srcY then
                local px, py = ProjectZoneToParentMap(srcMap, srcX, srcY, uiMapId)
                if px and py then
                    local sub
                    if q.isComplete then
                        sub = "Turn in: " .. ns.SafeString(targetLabel, "Quest Giver")
                    else
                        sub = ns.Truncate(q.progressSummary, 38)
                    end
                    if q.zoneName and q.zoneName ~= "" then
                        sub = q.zoneName .. " — " .. sub
                    end
                    table.insert(pins, {
                        kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                        questId = q.questId,
                        title = q.title,
                        level = q.level,
                        subtext = sub,
                        uiMapId = uiMapId,
                        questMapId = srcMap,
                        x = px,
                        y = py,
                        isPinned = isPinned,
                        isZoomedOut = true,
                    })
                end
            end
        end

        -- Also show pinned Nearby Radar '!' waypoint on zoomed-out maps
        if pinnedWp and pinnedWp.uiMapId and pinnedWp.x and pinnedWp.y then
            local px, py = ProjectZoneToParentMap(pinnedWp.uiMapId, pinnedWp.x, pinnedWp.y, uiMapId)
            if px and py then
                table.insert(pins, {
                    kind = pinnedWp.kind or "PICKUP",
                    questId = pinnedWp.questId,
                    title = pinnedWp.title or "Waypoint",
                    level = 0,
                    subtext = pinnedWp.subtext or pinnedWp.zoneName or "",
                    zoneName = pinnedWp.zoneName,
                    uiMapId = uiMapId,
                    questMapId = pinnedWp.uiMapId,
                    origMapId = pinnedWp.uiMapId,
                    origX = pinnedWp.x,
                    origY = pinnedWp.y,
                    x = px,
                    y = py,
                    isPinned = true,
                    isWaypointPin = true,
                    isParty = pinnedWp.isParty and true or false,
                    isZoomedOut = true,
                })
            end
        end

        local zoomedResult = { pins = pins, areas = areas, patrols = patrols, spawns = spawns, builtAt = now }
        featureCache[uiMapId] = zoomedResult
        return zoomedResult
    end

    -- 1) Active Quests (Ready '?' Turn-Ins & Incomplete Objectives + Areas + Patrols)
    for i = 1, #activeQuests do
        local q = activeQuests[i]
        local isPinned = (pinnedQuestId == q.questId)
        local qObj = nil
        if hasQuestie and type(QuestieDB.GetQuest) == "function" then
            local okQ, res = pcall(QuestieDB.GetQuest, q.questId)
            if okQ and type(res) == "table" then qObj = res end
        end

        local pts = {}
        if q.isComplete then
            if qObj and qObj.Finisher then
                CollectNPCSpawnsAndPatrols(qObj.Finisher.NPC, uiMapId, areaId, true, pts, patrols, seenPatrols,
                    { questId = q.questId, title = q.title, hostile = false, isPinned = isPinned, kind = "TURNIN" })
                CollectObjectSpawns(qObj.Finisher.GameObject, uiMapId, areaId, pts)
            end
            if #pts == 0 and q.target and q.target.uiMapId == uiMapId then
                table.insert(pts, { x = q.target.x, y = q.target.y, npcName = q.target.targetName or "Quest Giver" })
            end
            if #pts > 0 then
                local cl = ClusterPoints(pts, 0.06)
                for c = 1, #cl do
                    local cont, wx, wy = ToWorldCoords(uiMapId, cl[c].cx, cl[c].cy)
                    table.insert(pins, {
                        kind = "TURNIN",
                        questId = q.questId,
                        title = q.title,
                        level = q.level,
                        subtext = "Turn in: " .. ns.SafeString(cl[c].pts[1].npcName, "Quest Giver"),
                        uiMapId = uiMapId,
                        x = cl[c].cx,
                        y = cl[c].cy,
                        cont = cont, wx = wx, wy = wy,
                        isPinned = isPinned,
                    })
                end
            end
        else
            -- Incomplete quest: gather ALL unfinished objective spawns + organic shaded areas + patrol routes
            local fromDB = false
            if qObj and type(qObj.ObjectiveData) == "table" then
                local sameCount = (q.objectives and #q.objectives == #qObj.ObjectiveData)
                for idx = 1, #qObj.ObjectiveData do
                    local skip = sameCount and q.objectives[idx] and q.objectives[idx].finished
                    if not skip then
                        local od = qObj.ObjectiveData[idx]
                        if od then
                            local logText = (sameCount and q.objectives[idx] and q.objectives[idx].text) or od.Text or q.progressSummary
                            local meta = { questId = q.questId, title = q.title, hostile = true, isPinned = isPinned, kind = "OBJECTIVE" }
                            local prevN = #pts
                            if od.Type == "monster" and od.Id then
                                CollectNPCSpawnsAndPatrols({ od.Id }, uiMapId, areaId, false, pts, patrols, seenPatrols, meta, "slay", logText)
                            elseif od.Type == "object" and od.Id then
                                CollectObjectSpawns({ od.Id }, uiMapId, areaId, pts, logText)
                            elseif od.Type == "killcredit" and type(od.IdList) == "table" then
                                CollectNPCSpawnsAndPatrols(od.IdList, uiMapId, areaId, false, pts, patrols, seenPatrols, meta, "slay", logText)
                            elseif od.Type == "item" and od.Id then
                                local okI, item = pcall(QuestieDB.GetItem, QuestieDB, od.Id)
                                if okI and item and type(item.Sources) == "table" then
                                    local itemNote = logText or ("Drops: " .. ns.SafeString(item.name, "Quest Item"))
                                    for s = 1, #item.Sources do
                                        local src = item.Sources[s]
                                        if src and src.Id then
                                            if src.Type == "monster" then
                                                CollectNPCSpawnsAndPatrols({ src.Id }, uiMapId, areaId, src.Vendor == true, pts, patrols, seenPatrols, meta, "loot", itemNote, od.Id)
                                            elseif src.Type == "object" then
                                                CollectObjectSpawns({ src.Id }, uiMapId, areaId, pts, itemNote)
                                            end
                                        end
                                    end
                                end
                            elseif od.Type == "event" and type(od.Coordinates) == "table" then
                                for eArea, coords in pairs(od.Coordinates) do
                                    if AreaIdMatchesMap(eArea, uiMapId, areaId) and type(coords) == "table" then
                                        for k = 1, #coords do
                                            local pair = coords[k]
                                            if type(pair) == "table" and pair[1] and pair[2] and pair[1] >= 0 and pair[2] >= 0 then
                                                table.insert(pts, { x = pair[1] / 100.0, y = pair[2] / 100.0, npcName = od.Text or "Event Area", spawnType = "event", objText = logText })
                                            end
                                        end
                                    end
                                end
                            end
                            if #pts > prevN then fromDB = true end
                        end
                    end
                end
            end

            -- Fallback to Blizzard C_QuestLog waypoint if QuestieDB had no spawns on this map
            if #pts == 0 and q.target and q.target.uiMapId == uiMapId then
                table.insert(pts, { x = q.target.x, y = q.target.y, npcName = q.target.targetName or q.progressSummary, spawnType = "slay", objText = q.progressSummary })
            end

            if #pts > 0 then
                -- Smooth organic drawn-out shaded area clouds hugging every spawn pocket!
                BuildOrganicAreaBlobs(pts, uiMapId, q.questId, q.title, isPinned, false, areas)
                -- Plot ALL exact known mob/object spawn dots from QuestieDB!
                EmitAllExactSpawns(pts, uiMapId, q.questId, q.title, q.level, q.progressSummary, isPinned, false, spawns)

                -- Only place a big 'O' pin on World Map if no DB spawns exist (Blizzard fallback),
                -- OR as a minimap-edge-only guide for the pinned quest so the minimap rim guides you from afar!
                if not fromDB or isPinned then
                    local tx = (q.target and q.target.uiMapId == uiMapId and q.target.x) or pts[1].x
                    local ty = (q.target and q.target.uiMapId == uiMapId and q.target.y) or pts[1].y
                    local cont, wx, wy = ToWorldCoords(uiMapId, tx, ty)
                    table.insert(pins, {
                        kind = "OBJECTIVE",
                        questId = q.questId,
                        title = q.title,
                        level = q.level,
                        subtext = ns.Truncate(q.progressSummary, 38),
                        uiMapId = uiMapId,
                        x = tx,
                        y = ty,
                        cont = cont, wx = wx, wy = wy,
                        isPinned = isPinned,
                        minimapEdgeOnly = fromDB and true or false,
                    })
                end
            end
        end
    end

    -- 2) Available '!' Quest Pickups (and patrolling quest givers!) from QuestieDB
    local pinnedWpEmitted = false
    if ns.db and ns.db.map and ns.db.map.showAvailable and hasQuestie and areaId then
        local zIds = EnsureAreaQuestIndex(areaId)
        local playerLv = ns.SafeNumber(UnitLevel("player"), 1)
        local isDoable = QuestieDB.IsDoable
        local querySingle = QuestieDB.QueryQuestSingle
        local availCount = 0

        -- Always keep companion pickups for any dungeon the player currently has an active quest in!
        local activeDungeonAreas = {}
        if type(querySingle) == "function" then
            for aqid in pairs(activeIds) do
                local okAZ, azos = pcall(querySingle, aqid, "zoneOrSort")
                if okAZ and type(azos) == "number" and azos > 0 then
                    if ns.DungeonData and type(ns.DungeonData.GetByAreaId) == "function" and ns.DungeonData.GetByAreaId(azos) then
                        activeDungeonAreas[azos] = true
                    elseif ns.QuestData and type(ns.QuestData.GetZoneDB) == "function" then
                        local zdb = ns.QuestData.GetZoneDB()
                        if zdb and type(zdb.GetDungeonInfo) == "function" and zdb:GetDungeonInfo(azos) then
                            activeDungeonAreas[azos] = true
                        end
                    end
                end
            end
        end

        for i = 1, #zIds do
            local qid = zIds[i]
            if not activeIds[qid] and availCount < 80 then
                local okD, doable = pcall(isDoable, qid)
                if okD and doable == true then
                    local doneFlag = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and ns.SafeBool(C_QuestLog.IsQuestFlaggedCompleted(qid), false)
                    if not doneFlag then
                        local okRL, reqLv = pcall(querySingle, qid, "requiredLevel")
                        local okQL, qLv = pcall(querySingle, qid, "questLevel")
                        reqLv = (okRL and type(reqLv) == "number") and reqLv or 0
                        qLv = (okQL and type(qLv) == "number") and qLv or playerLv
                        local skipLow = ns.db and ns.db.map and ns.db.map.hideLowLevel
                            and ns.QuestData and ns.QuestData.IsLowLevelQuest and ns.QuestData.IsLowLevelQuest(qLv, playerLv)
                        if skipLow and next(activeDungeonAreas) ~= nil then
                            local okZ, zos = pcall(querySingle, qid, "zoneOrSort")
                            if okZ and type(zos) == "number" and activeDungeonAreas[zos] then
                                skipLow = false
                            end
                        end
                        -- Note: Blizzard uses requiredLevel (NOT questLevel) to gate quests! Many real live quests
                        -- (e.g. Capital Cloth Quartermaster donations: reqLv 12/26, questLevel 60) are acceptable now!
                        local meetsLevel = (reqLv > 0 and reqLv <= playerLv) or (reqLv <= 0 and qLv <= (playerLv + 6))
                        if not skipLow and meetsLevel then
                            local okSB, startedBy = pcall(querySingle, qid, "startedBy")
                            if okSB and type(startedBy) == "table" then
                                local okN, qName = pcall(querySingle, qid, "name")
                                local title = (okN and ns.SafeString(qName, "Quest #" .. qid)) or ("Quest #" .. qid)
                                local isPinWp = (pinnedWp and pinnedWp.questId == qid and pinnedWp.kind == "PICKUP")
                                local pts = {}
                                CollectNPCSpawnsAndPatrols(startedBy[1], uiMapId, areaId, true, pts, patrols, seenPatrols,
                                    { questId = qid, title = title, hostile = false, isPinned = isPinWp, kind = "PICKUP" })
                                CollectObjectSpawns(startedBy[2], uiMapId, areaId, pts)
                                if #pts > 0 then
                                    local p = pts[1]
                                    local cont, wx, wy = ToWorldCoords(uiMapId, p.x, p.y)
                                    local patTag = p.isPatrolling and " |cffffd448(Patrols)|r" or ""
                                    table.insert(pins, {
                                        kind = "PICKUP",
                                        questId = qid,
                                        title = title,
                                        level = qLv,
                                        subtext = "Pickup: " .. ns.SafeString(p.npcName, "Quest Giver") .. patTag,
                                        isPatrolling = p.isPatrolling and true or false,
                                        uiMapId = uiMapId,
                                        x = p.x,
                                        y = p.y,
                                        cont = cont, wx = wx, wy = wy,
                                        isPinned = isPinWp,
                                    })
                                    if isPinWp then pinnedWpEmitted = true end
                                    availCount = availCount + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3) Pinned Party Quest or Radar Waypoint on Zone Map & Minimap (Full Exact Spawns, Organic Areas & Patrol Paths!)
    if pinnedWp and not pinnedWpEmitted and (not pinnedWp.questId or not activeIds[pinnedWp.questId]) then
        local pts = {}
        local pKind = pinnedWp.kind or "OBJECTIVE"
        local pTitle = pinnedWp.title or "Pinned Target"
        local pLevel = 0
        local fromDB = false

        if hasQuestie and pinnedWp.questId and pinnedWp.questId > 0 and type(QuestieDB.GetQuest) == "function" then
            local okQ, qObj = pcall(QuestieDB.GetQuest, pinnedWp.questId)
            if okQ and type(qObj) == "table" then
                pLevel = ns.SafeNumber(qObj.level or qObj.questLevel, 0)
                local meta = {
                    questId = pinnedWp.questId,
                    title = pTitle,
                    hostile = (pKind == "OBJECTIVE"),
                    isPinned = true,
                    kind = pKind,
                }
                if pKind == "TURNIN" and qObj.Finisher then
                    CollectNPCSpawnsAndPatrols(qObj.Finisher.NPC, uiMapId, areaId, true, pts, patrols, seenPatrols, meta, "slay", pinnedWp.subtext)
                    CollectObjectSpawns(qObj.Finisher.GameObject, uiMapId, areaId, pts, pinnedWp.subtext)
                elseif pKind == "OBJECTIVE" and type(qObj.ObjectiveData) == "table" then
                    for idx = 1, #qObj.ObjectiveData do
                        local od = qObj.ObjectiveData[idx]
                        if od then
                            local objNote = pinnedWp.subtext or od.Text or "Party Objective"
                            local prevN = #pts
                            if od.Type == "monster" and od.Id then
                                CollectNPCSpawnsAndPatrols({ od.Id }, uiMapId, areaId, false, pts, patrols, seenPatrols, meta, "slay", objNote)
                            elseif od.Type == "object" and od.Id then
                                CollectObjectSpawns({ od.Id }, uiMapId, areaId, pts, objNote)
                            elseif od.Type == "killcredit" and type(od.IdList) == "table" then
                                CollectNPCSpawnsAndPatrols(od.IdList, uiMapId, areaId, false, pts, patrols, seenPatrols, meta, "slay", objNote)
                            elseif od.Type == "item" and od.Id then
                                local okI, item = pcall(QuestieDB.GetItem, QuestieDB, od.Id)
                                if okI and item and type(item.Sources) == "table" then
                                    local itemNote = objNote or ("Drops: " .. ns.SafeString(item.name, "Quest Item"))
                                    for s = 1, #item.Sources do
                                        local src = item.Sources[s]
                                        if src and src.Id then
                                            if src.Type == "monster" then
                                                CollectNPCSpawnsAndPatrols({ src.Id }, uiMapId, areaId, src.Vendor == true, pts, patrols, seenPatrols, meta, "loot", itemNote, od.Id)
                                            elseif src.Type == "object" then
                                                CollectObjectSpawns({ src.Id }, uiMapId, areaId, pts, itemNote)
                                            end
                                        end
                                    end
                                end
                            elseif od.Type == "event" and type(od.Coordinates) == "table" then
                                for eArea, coords in pairs(od.Coordinates) do
                                    if AreaIdMatchesMap(eArea, uiMapId, areaId) and type(coords) == "table" then
                                        for k = 1, #coords do
                                            local pair = coords[k]
                                            if type(pair) == "table" and pair[1] and pair[2] and pair[1] >= 0 and pair[2] >= 0 then
                                                table.insert(pts, { x = pair[1] / 100.0, y = pair[2] / 100.0, npcName = od.Text or "Event Area", spawnType = "event", objText = objNote })
                                            end
                                        end
                                    end
                                end
                            end
                            if #pts > prevN then fromDB = true end
                        end
                    end
                end
            end
        end

        -- Always ensure at least the pinned waypoint's exact coordinate appears on its map
        if #pts == 0 and pinnedWp.uiMapId == uiMapId and pinnedWp.x and pinnedWp.y then
            table.insert(pts, { x = pinnedWp.x, y = pinnedWp.y, npcName = pinnedWp.subtext or "Pinned Target", spawnType = "slay", objText = pinnedWp.subtext })
        end

        if #pts > 0 then
            if pKind == "OBJECTIVE" then
                BuildOrganicAreaBlobs(pts, uiMapId, pinnedWp.questId or 99999, pTitle, true, pinnedWp.isParty and true or false, areas)
                EmitAllExactSpawns(pts, uiMapId, pinnedWp.questId or 99999, pTitle, pLevel, pinnedWp.subtext, true, pinnedWp.isParty and true or false, spawns)
            end
            local tx = (pinnedWp.uiMapId == uiMapId and pinnedWp.x) or pts[1].x
            local ty = (pinnedWp.uiMapId == uiMapId and pinnedWp.y) or pts[1].y
            local cont, wx, wy = ToWorldCoords(uiMapId, tx, ty)
            table.insert(pins, {
                kind = pKind,
                questId = pinnedWp.questId,
                title = pTitle,
                level = pLevel,
                subtext = ns.SafeString(pinnedWp.subtext, ""),
                zoneName = pinnedWp.zoneName,
                uiMapId = uiMapId,
                origMapId = pinnedWp.uiMapId,
                origX = pinnedWp.x,
                origY = pinnedWp.y,
                x = tx,
                y = ty,
                cont = cont, wx = wx, wy = wy,
                isPinned = true,
                isWaypointPin = true,
                isParty = pinnedWp.isParty and true or false,
                minimapEdgeOnly = (pKind == "OBJECTIVE" and fromDB) and true or false,
            })
        end
    end

    -- Tag every pin with Dungeon / Underground-Cave location context (cached in QuestData)
    if ns.QuestData and ns.QuestData.GetLocationContext then
        for i = 1, #pins do
            local pd = pins[i]
            pd.loc = ns.QuestData.GetLocationContext({
                questId = pd.questId,
                kind = pd.kind,
                uiMapId = pd.questMapId or pd.uiMapId or uiMapId,
                x = pd.x,
                y = pd.y,
                areaId = areaId,
                extraText = pd.subtext,
            })
        end
    end

    -- Prioritize Pinned & Party Quest spawns/areas first so they always render on top and never hit pool caps
    table.sort(spawns, function(a, b)
        return (a.priority or 1) > (b.priority or 1)
    end)
    table.sort(areas, function(a, b)
        return (a.priority or 1) > (b.priority or 1)
    end)

    local result = { pins = pins, areas = areas, patrols = patrols, spawns = spawns, builtAt = now }
    featureCache[uiMapId] = result
    return result
end

function MapOverlay.InvalidateCache()
    featureCache = {}
end

--------------------------------------------------------------------------------
-- Safe Blizzard Icon Replacement (Zero Taint: CVar + SetAlpha(0) on Quest Pins)
--------------------------------------------------------------------------------
local function IsBlizzardQuestPinTemplate(tpl)
    if type(tpl) ~= "string" or ns.IsSecret(tpl) or tpl == "" then return false end
    local low = string.lower(tpl)
    -- Always keep Blizzard's native organic hand-drawn quest area blobs visible when showAreas is ON!
    if string.find(low, "blob", 1, true) then
        return false
    end
    return string.find(low, "quest", 1, true) ~= nil
        or string.find(low, "storyline", 1, true) ~= nil
        or string.find(low, "bonusobjective", 1, true) ~= nil
        or string.find(low, "supertrack", 1, true) ~= nil
end

local function ApplyBlizzardWorldMapPins()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    if ns.InCombat() then
        pendingCVarApply = true
        return
    end
    local hide = ns.db and ns.db.map and ns.db.map.enabled and ns.db.map.replaceBlizzardIcons
    local alpha = hide and 0 or 1
    local seen = {}

    local function ApplyToPin(pin)
        if not pin or seen[pin] then return end
        seen[pin] = true
        if pin.IsForbidden and pin:IsForbidden() then return end
        if type(pin.SetAlpha) == "function" then
            if type(pin.GetAlpha) == "function" then
                local curA = ns.SafeNumber(pin:GetAlpha(), -1)
                if math.abs(curA - alpha) < 0.01 then return end
            end
            pin:SetAlpha(alpha)
        end
    end

    local function HidePinList(iter, state, init)
        if type(iter) ~= "function" then return end
        for pin in iter, state, init do
            ApplyToPin(pin)
        end
    end

    -- 1) Enumerate ALL dynamic Blizzard quest pin templates registered on WorldMapFrame.pinPools
    if type(WorldMapFrame.pinPools) == "table" and type(WorldMapFrame.EnumeratePinsByTemplate) == "function" then
        for tpl in pairs(WorldMapFrame.pinPools) do
            if IsBlizzardQuestPinTemplate(tpl) then
                local ok, iter, state, init = pcall(WorldMapFrame.EnumeratePinsByTemplate, WorldMapFrame, tpl)
                if ok and type(iter) == "function" then
                    pcall(HidePinList, iter, state, init)
                end
            end
        end
    end

    -- 2) Explicit known template list (covers pools even if pinPools isn't directly iterable)
    if type(WorldMapFrame.EnumeratePinsByTemplate) == "function" then
        for i = 1, #BLIZZARD_QUEST_TEMPLATES do
            local ok, iter, state, init = pcall(WorldMapFrame.EnumeratePinsByTemplate, WorldMapFrame, BLIZZARD_QUEST_TEMPLATES[i])
            if ok and type(iter) == "function" then
                pcall(HidePinList, iter, state, init)
            end
        end
    end

    -- 3) Catch-all via EnumerateAllPins: catches any Blizzard quest pin with questID/GetQuestID (never blobs/units/flight points!)
    if type(WorldMapFrame.EnumerateAllPins) == "function" then
        local okA, iter, state, init = pcall(WorldMapFrame.EnumerateAllPins, WorldMapFrame)
        if okA and type(iter) == "function" then
            pcall(function()
                for pin in iter, state, init do
                    if pin and not seen[pin] and type(pin.SetAlpha) == "function" then
                        local otype = (type(pin.GetObjectType) == "function") and ns.SafeString(pin:GetObjectType(), "") or ""
                        local tpl = ns.SafeString(pin.pinTemplate, "")
                        if otype ~= "QuestPOIFrame" and not string.find(string.lower(tpl), "blob", 1, true) then
                            local qid = ns.SafeNumber(pin.questID or pin.questId, 0)
                            if qid <= 0 and type(pin.GetQuestID) == "function" then
                                local okQ, got = pcall(pin.GetQuestID, pin)
                                if okQ then qid = ns.SafeNumber(got, 0) end
                            end
                            if qid > 0 or IsBlizzardQuestPinTemplate(tpl) then
                                ApplyToPin(pin)
                            end
                        end
                    end
                end
            end)
        end
    end
end

local function ApplyBlizzardMinimapIcons(syncTracking)
    if not (ns.db and ns.db.map) then return end
    if ns.InCombat() then
        pendingMinimapApply = true
        return
    end
    local hide = ns.db.map.enabled and ns.db.map.replaceBlizzardIcons and ns.db.map.showMinimap
    local targetAlpha = hide and 0 or 1

    -- 1) Hide/restore Blizzard's native Minimap quest blobs & rings (only when state changes!)
    if Minimap and lastMinimapBlobHide ~= hide then
        lastMinimapBlobHide = hide
        local blobMethods = {
            "SetQuestBlobInsideAlpha",
            "SetQuestBlobOutsideAlpha",
            "SetQuestBlobRingAlpha",
            "SetTaskBlobInsideAlpha",
            "SetTaskBlobOutsideAlpha",
            "SetTaskBlobRingAlpha",
        }
        for i = 1, #blobMethods do
            local fn = Minimap[blobMethods[i]]
            if type(fn) == "function" then
                pcall(fn, Minimap, targetAlpha)
            end
        end
    end

    -- 2) Hide/restore Blizzard Minimap QuestPOI / QuestPin child frames (NEVER touch QuestPadMinimapOverlay!)
    if Minimap and type(Minimap.GetChildren) == "function" then
        local okC, children = pcall(function() return { Minimap:GetChildren() } end)
        if okC and type(children) == "table" then
            for i = 1, #children do
                local child = children[i]
                if child and child ~= mmOverlay and not (child.IsForbidden and child:IsForbidden()) then
                    local cname = (type(child.GetName) == "function") and ns.SafeString(child:GetName(), "") or ""
                    local otype = (type(child.GetObjectType) == "function") and ns.SafeString(child:GetObjectType(), "") or ""
                    if not string.find(cname, "^QuestPad") then
                        if otype == "QuestPOIFrame"
                            or string.find(cname, "QuestPOI", 1, true)
                            or string.find(cname, "QuestPin", 1, true)
                            or string.find(cname, "QuestBlob", 1, true) then
                            if type(child.SetAlpha) == "function" then
                                local curA = (type(child.GetAlpha) == "function") and ns.SafeNumber(child:GetAlpha(), -1) or -1
                                if math.abs(curA - targetAlpha) >= 0.01 then
                                    child:SetAlpha(targetAlpha)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3) Hide/restore minimapShowQuestBlobs CVar (ONLY if value actually differs!)
    if C_CVar and type(C_CVar.GetCVar) == "function" then
        if savedMinimapBlobsCVar == nil then
            local okB, curB = pcall(C_CVar.GetCVar, "minimapShowQuestBlobs")
            if okB and curB ~= nil then
                savedMinimapBlobsCVar = curB
            end
        end
        if savedMinimapBlobsCVar ~= nil then
            SetCVarIfChanged("minimapShowQuestBlobs", hide and "0" or savedMinimapBlobsCVar)
        end
    end

    -- 4) Disable/restore Blizzard's Minimap Quest Tracking filters (Available Quests & Quest Objectives ONLY).
    -- IMPORTANT: NEVER disable "Low-Level Quests" / "Trivial Quests" tracking here — Blizzard's client
    -- also uses that tracking flag to show 3D overhead (!) icons above low-level NPCs' heads!
    if syncTracking and not applyingMinimapTracking and not ns.InCombat() then
        local getNum = (C_Minimap and C_Minimap.GetNumTrackingTypes) or GetNumTrackingTypes
        local getInfo = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
        local setTrack = (C_Minimap and C_Minimap.SetTracking) or SetTracking
        if type(getNum) == "function" and type(getInfo) == "function" and type(setTrack) == "function" then
            applyingMinimapTracking = true
            local okN, num = pcall(getNum)
            num = (okN and type(num) == "number" and not ns.IsSecret(num)) and num or 0
            for i = 1, num do
                local okI, r1, _, r3 = pcall(getInfo, i)
                if okI and r1 then
                    local tName, tActive
                    if type(r1) == "table" then
                        tName = ns.SafeString(r1.name, "")
                        tActive = ns.SafeBool(r1.active, false)
                    else
                        tName = ns.SafeString(r1, "")
                        tActive = ns.SafeBool(r3, false)
                    end
                    local low = string.lower(tName)
                    local isTrivialTrack = string.find(low, "low", 1, true) or string.find(low, "trivial", 1, true)
                    if low ~= "" and string.find(low, "quest", 1, true) and not isTrivialTrack then
                        if hide then
                            if savedMinimapTracking[tName] == nil then
                                savedMinimapTracking[tName] = tActive
                            end
                            if tActive then
                                pcall(setTrack, i, false)
                            end
                        else
                            if savedMinimapTracking[tName] ~= nil then
                                local prev = savedMinimapTracking[tName]
                                savedMinimapTracking[tName] = nil
                                if tActive ~= prev then
                                    pcall(setTrack, i, prev)
                                end
                            end
                        end
                    end
                end
            end
            applyingMinimapTracking = false
        end
    end
end

-- Sync Blizzard's "Low-Level Quests" / "Trivial Quests" tracking flag when the user explicitly toggles
-- QuestPad's Hide Low-Level (!) Quests setting so 3D overhead (!) icons above low-level NPCs match!
function MapOverlay.SyncBlizzardLowLevelTracking(showLowLevel)
    if ns.InCombat() then return false end
    local getNum = (C_Minimap and C_Minimap.GetNumTrackingTypes) or GetNumTrackingTypes
    local getInfo = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
    local setTrack = (C_Minimap and C_Minimap.SetTracking) or SetTracking
    if type(getNum) ~= "function" or type(getInfo) ~= "function" or type(setTrack) ~= "function" then
        return false
    end
    local changed = false
    applyingMinimapTracking = true
    local okN, num = pcall(getNum)
    num = (okN and type(num) == "number" and not ns.IsSecret(num)) and num or 0
    for i = 1, num do
        local okI, r1, _, r3 = pcall(getInfo, i)
        if okI and r1 then
            local tName, tActive
            if type(r1) == "table" then
                tName = ns.SafeString(r1.name, "")
                tActive = ns.SafeBool(r1.active, false)
            else
                tName = ns.SafeString(r1, "")
                tActive = ns.SafeBool(r3, false)
            end
            local low = string.lower(tName)
            if low ~= "" and string.find(low, "quest", 1, true)
                and (string.find(low, "low", 1, true) or string.find(low, "trivial", 1, true)) then
                local want = showLowLevel and true or false
                if tActive ~= want then
                    pcall(setTrack, i, want)
                    changed = true
                end
            end
        end
    end
    applyingMinimapTracking = false
    return changed
end

function MapOverlay.ApplyBlizzardIconReplacement()
    if not (ns.db and ns.db.map) then return end
    local showNativeBlobs = ns.db.map.enabled and ns.db.map.showAreas

    -- Keep Blizzard's native organic hand-drawn quest area blobs ON when showAreas is enabled!
    -- ApplyBlizzardWorldMapPins() cleanly hides only Blizzard's cluttered POI pins while preserving QuestBlobPinTemplate!
    if C_CVar and type(C_CVar.SetCVar) == "function" and type(C_CVar.GetCVar) == "function" then
        if ns.InCombat() then
            pendingCVarApply = true
        else
            if savedQuestPOICVar == nil then
                local ok, cur = pcall(C_CVar.GetCVar, "questPOI")
                savedQuestPOICVar = (ok and cur) or "1"
            end
            if showNativeBlobs then
                SetCVarIfChanged("questPOI", "1")
                SetCVarIfChanged("showQuestObjectivesOnMap", "1")
            elseif ns.db.map.enabled and ns.db.map.replaceBlizzardIcons then
                SetCVarIfChanged("questPOI", "0")
                SetCVarIfChanged("showQuestObjectivesOnMap", "0")
            else
                SetCVarIfChanged("questPOI", savedQuestPOICVar or "1")
                SetCVarIfChanged("showQuestObjectivesOnMap", "1")
            end
        end
    end

    ApplyBlizzardWorldMapPins()
    ApplyBlizzardMinimapIcons(true)
end

--------------------------------------------------------------------------------
-- World Map Canvas Renderer (Pins + Shaded Areas + NPC Patrol Polylines)
--------------------------------------------------------------------------------
local wmOverlay = nil
local wmPinPool = {}
local wmSpawnPool = {}
local wmAreaPool = {}
local wmLinePool = {}
local wmDotPool = {}
local wmGpsBgLinePool = {}
local wmGpsLinePool = {}
local wmGpsDotPool = {}
local wmLastMapId = nil
local wmLastScale = nil
local wmLastRouteRev = -1
local wmDirty = true
local wmHooked = false

local function GetPinTexture(kind)
    if kind == "TURNIN" then return TEX_TURNIN end
    if kind == "PICKUP" then return TEX_AVAIL end
    if kind == "CUSTOM" then return TEX_PINNED end
    return TEX_OBJ
end

local function AcquireWMPin(idx)
    local btn = wmPinPool[idx]
    if btn then return btn end
    btn = CreateFrame("Button", nil, wmOverlay)
    btn:SetSize(22, 22)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local halo = btn:CreateTexture(nil, "BACKGROUND")
    halo:SetPoint("CENTER", btn, "CENTER", 0, 0)
    halo:SetSize(32, 32)
    halo:SetTexture(TEX_PINNED)
    halo:SetVertexColor(0.31, 0.85, 1.0, 0.90)
    halo:Hide()
    btn.halo = halo

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    btn.tex = tex

    local badge = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 4, -4)
    badge:SetSize(12, 12)
    badge:Hide()
    btn.badge = badge

    local floorFS = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    floorFS:SetPoint("BOTTOM", btn, "TOP", 0, -1)
    floorFS:Hide()
    btn.floorFS = floorFS

    btn:SetScript("OnClick", function(self, button)
        local d = self._data
        if not d then return end
        ns.PlayClickSound(true)
        if button == "RightButton" and d.isZoomedOut and d.questMapId and not ns.InCombat() then
            if C_Map and type(C_Map.OpenWorldMap) == "function" then
                pcall(C_Map.OpenWorldMap, d.questMapId)
            end
            return
        end
        if d.kind == "CUSTOM" then
            if button == "RightButton" then
                ns.PlayClickSound(false)
                ns.QuestData.ClearPin()
                ns.Print("Custom Map Pin cleared — resuming quest navigation.")
            end
            return
        end
        if d.kind == "PICKUP" or d.isWaypointPin or d.isParty or not d.questId then
            ns.QuestData.PinWaypoint({
                uiMapId = d.origMapId or d.questMapId or d.uiMapId,
                x = d.origX or d.x,
                y = d.origY or d.y,
                title = d.title,
                subtext = d.subtext,
                zoneName = d.zoneName,
                kind = d.kind,
                questId = d.questId,
                isParty = d.isParty and true or false,
            })
        else
            ns.QuestData.PinQuest(d.questId)
        end
        ns.Print("Compass pinned: |cff4fd1ff" .. ns.SafeString(d.title, "") .. "|r")
    end)

    btn:SetScript("OnEnter", function(self)
        local d = self._data
        if not GameTooltip or not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 16, 0)
        local isPickup = (d.kind == "PICKUP")
        local isTurnIn = (d.kind == "TURNIN")
        local tr, tg, tb = 0.31, 0.85, 1.0
        if isPickup then
            tr, tg, tb = 1.0, 0.83, 0.28
        elseif isTurnIn then
            tr, tg, tb = 0.12, 0.95, 0.36
        end
        local lvPrefix = (d.level and d.level > 0) and string.format("[%d] ", d.level) or ""
        GameTooltip:AddLine(lvPrefix .. ns.SafeString(d.title, ""), tr, tg, tb)

        if d.kind == "CUSTOM" then
            if ns.IsGamepadActive and ns.IsGamepadActive() then
                local pad = ns.GetPadIcons(18)
                GameTooltip:AddLine(pad.LB .. " |cffff6666Clear Custom Map Pin|r", 1.0, 0.55, 0.45)
            else
                GameTooltip:AddLine("|cffff6666Right-Click:|r Clear Custom Map Pin", 1.0, 0.55, 0.45)
            end
            if d.subtext and d.subtext ~= "" then
                GameTooltip:AddLine(d.subtext, 0.80, 0.90, 1.0)
            end
            GameTooltip:Show()
            return
        end

        -- Action prompt(s) right below title (pixel-for-pixel identical to Blizzard's native crosshair tooltip!)
        if ns.IsGamepadActive and ns.IsGamepadActive() then
            local iconA = (ns.GetNativePadIcon and ns.GetNativePadIcon("PAD1", 18)) or ns.GetPadIcons(18).A
            local iconX = (ns.GetNativePadIcon and ns.GetNativePadIcon("PAD3", 18)) or ns.GetPadIcons(18).X
            GameTooltip:AddLine(iconA .. " Pin to QuestPad Compass", 0.12, 0.92, 0.38)
            if d.isZoomedOut and d.questMapId then
                GameTooltip:AddLine(iconX .. " Open Quest Zone Map", 0.12, 0.92, 0.38)
            end
        else
            GameTooltip:AddLine("|cffc8d6e5Left-Click:|r Pin to QuestPad Compass", 0.12, 0.92, 0.38)
            if d.isZoomedOut and d.questMapId then
                GameTooltip:AddLine("|cffc8d6e5Right-Click:|r Open Quest Zone Map", 0.12, 0.92, 0.38)
            end
        end

        -- Unified QuestPad Intel Footer (identical format to Turn-In & Active Quest crosshair popups!)
        GameTooltip:AddLine(" ", 1, 1, 1)
        local intel = (d.questId and ns.QuestData and ns.QuestData.GetQuestIntel) and ns.QuestData.GetQuestIntel(d.questId) or nil
        local xpVal = (intel and intel.xp) or 0
        if xpVal <= 0 and d.questId and ns.QuestData and ns.QuestData.GetQuestXP then
            local _, x = ns.QuestData.GetQuestXP(d.questId)
            xpVal = x or 0
        end
        if xpVal and xpVal > 0 then
            GameTooltip:AddLine("|cff4fd1ffQuestPad:|r |cff00ff96+" .. ns.QuestData.FormatXP(xpVal) .. "|r", 0.31, 0.82, 1.0)
        end

        local isEscort = (intel and intel.isEscort) or (d.questId and ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(d.questId))
        if isPickup then
            local giver = (intel and intel.starterName and intel.starterName ~= "") and intel.starterName
                or ns.SafeString(d.subtext, "Quest Giver"):gsub("^Pickup:%s*", "")
            local patTag = d.isPatrolling and " |cffffd448(Patrols)|r" or ""
            local escTag = isEscort and " |cffffa834(Escort)|r" or ""
            GameTooltip:AddLine("|cffffd448Quest Giver:|r |cffffffff" .. giver .. "|r" .. patTag .. escTag, 1.0, 0.85, 0.35)
        elseif isTurnIn then
            local fin = (intel and intel.finisherName and intel.finisherName ~= "") and intel.finisherName
                or ns.SafeString(d.subtext, "Quest Giver"):gsub("^Turn in:%s*", "")
            GameTooltip:AddLine("|cff00ff96Turn in:|r |cffffffff" .. fin .. "|r", 0.85, 0.96, 0.90)
        elseif d.subtext and d.subtext ~= "" then
            GameTooltip:AddLine("|cff4fd1ffObjective:|r |cffffffff" .. d.subtext .. "|r", 0.84, 0.90, 0.96, true)
        end
        local availTip = (isPickup or isTurnIn) and ns.QuestData and ns.QuestData.GetNPCAvailabilityTip
            and ns.QuestData.GetNPCAvailabilityTip(d.questId, d.kind) or nil
        if availTip then
            GameTooltip:AddLine("|cffffa834Heads up:|r " .. availTip, 1.0, 0.72, 0.28, true)
        elseif isEscort then
            if isPickup then
                GameTooltip:AddLine("|cffffa834Escort Quest:|r NPC may be away if another player is escorting them", 1.0, 0.72, 0.28, true)
            else
                GameTooltip:AddLine("|cffffa834Escort Quest|r", 1.0, 0.72, 0.28)
            end
        end
        if d.isPatrolling then
            GameTooltip:AddLine("|cffffd448Patrolling NPC:|r Follow the gold route on the map", 1.0, 0.85, 0.35, true)
        end
        if d.loc and ns.QuestData and ns.QuestData.FormatLocationTooltipLine then
            local locLine = ns.QuestData.FormatLocationTooltipLine(d.loc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if ns.NavRouter and ns.NavRouter.GetTargetFloorRelation and ns.QuestData and ns.QuestData.GetPlayerPosition then
            local fRel = ns.NavRouter.GetTargetFloorRelation(ns.QuestData.GetPlayerPosition(), d.uiMapId, d.x, d.y, d.questId, d.kind)
            if fRel then
                local fCol = (fRel.dir == "UP") and "|cff00ff96▲ Above you|r" or "|cffffb84d▼ Below you|r"
                GameTooltip:AddLine("|cff8899aaFloor:|r " .. fCol .. " — " .. (fRel.hint or fRel.short), 0.90, 0.96, 1.0, true)
            end
        end

        if intel then
            if intel.prevNames and #intel.prevNames > 0 then
                GameTooltip:AddLine("|cff8899aaFollows:|r " .. table.concat(intel.prevNames, ", "), 0.78, 0.84, 0.90, true)
            end
            if intel.nextName and intel.nextName ~= "" then
                GameTooltip:AddLine("|cff8899aaLeads to:|r " .. intel.nextName, 0.78, 0.84, 0.90, true)
            end
        end
        if not d.isZoomedOut then
            GameTooltip:AddLine(string.format("|cff8899aaCoords:|r %.1f, %.1f", (d.x or 0) * 100, (d.y or 0) * 100), 0.70, 0.76, 0.84)
        end
        GameTooltip:Show()
        if ns.PreviewCard and ns.PreviewCard.ShowForQuest and d.questId and d.questId > 0 then
            ns.PreviewCard.ShowForQuest(GameTooltip, d.questId, {
                isComplete = isTurnIn,
                kindHint = d.kind,
                dockSide = "MAP_TOOLTIP",
            })
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    end)

    wmPinPool[idx] = btn
    return btn
end

local function AcquireWMArea(idx)
    local tex = wmAreaPool[idx]
    if tex then return tex end
    tex = wmOverlay:CreateTexture(nil, "BACKGROUND", nil, 1)
    tex:SetTexture(TEX_AREA_CLOUD)
    wmAreaPool[idx] = tex
    return tex
end

local function AcquireWMSpawn(idx)
    local btn = wmSpawnPool[idx]
    if btn then return btn end
    btn = CreateFrame("Button", nil, wmOverlay)
    btn:SetSize(11, 11)
    btn:RegisterForClicks("LeftButtonUp")

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    tex:SetTexture(TEX_SPAWN)
    btn.tex = tex

    btn:SetScript("OnClick", function(self)
        local d = self._data
        if not d then return end
        ns.PlayClickSound(true)
        ns.QuestData.PinWaypoint({
            uiMapId = d.uiMapId,
            x = d.x,
            y = d.y,
            title = d.title,
            subtext = string.format("%s (%.1f, %.1f)", ns.SafeString(d.npcName, "Spawn"), d.x * 100, d.y * 100),
            kind = "OBJECTIVE",
            questId = d.questId,
            isParty = d.isParty,
        })
        ns.Print(string.format("Compass pinned to exact spawn: |cff4fd1ff%s|r (%.1f, %.1f)",
            ns.SafeString(d.npcName, "Target"), d.x * 100, d.y * 100))
    end)

    btn:SetScript("OnEnter", function(self)
        local d = self._data
        if not GameTooltip or not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 16, 0)
        local tag = (d.spawnType == "object") and "|cffffd448[Object]|r "
            or ((d.spawnType == "loot") and "|cff00ff96[Loot]|r " or "|cffff6655[Mob]|r ")
        local lvMeta = ""
        if d.levelText and d.levelText ~= "" then
            local rk = (d.rankLabel and d.rankLabel ~= "") and (" " .. d.rankLabel) or ""
            lvMeta = " |cff8899aa(" .. d.levelText .. rk .. ")|r"
        end
        local dropPart = ""
        if d.isVendor then
            dropPart = " — |cff00ff96Vendor|r"
        elseif type(d.dropRate) == "number" and ns.QuestData and ns.QuestData.FormatDropRate then
            dropPart = " — " .. ns.QuestData.FormatDropRate(d.dropRate) .. " drop"
        end
        GameTooltip:AddLine(tag .. ns.SafeString(d.npcName, "Quest Spawn") .. lvMeta .. dropPart, 1, 1, 1)
        if d.objText and d.objText ~= "" then
            GameTooltip:AddLine("  " .. d.objText, 0.86, 0.92, 0.98, true)
        end
        local lvStr = (d.level and d.level > 0) and string.format("[%d] ", d.level) or ""
        local xpTag = ""
        if d.questId and ns.QuestData and ns.QuestData.GetQuestXP then
            local _, xp = ns.QuestData.GetQuestXP(d.questId)
            if xp and xp > 0 then
                xpTag = " |cff8899aa(+" .. ns.QuestData.FormatXP(xp) .. ")|r"
            end
        end
        GameTooltip:AddLine(lvStr .. ns.SafeString(d.title, "") .. xpTag, d.r or 0.31, d.g or 0.85, d.b or 1.0)
        if d.spawnType ~= "object" and d.npcId and ns.db and ns.db.map and ns.db.map.showKillXP ~= false
            and ns.QuestData and ns.QuestData.GetNPCInfo and ns.QuestData.EstimateMobKillXP then
            local info = ns.QuestData.GetNPCInfo(d.npcId)
            if info and not info.friendly and (info.maxLevel or 0) > 0 then
                local avgLv = math.floor((((info.minLevel or info.maxLevel) + info.maxLevel) * 0.5) + 0.5)
                local isEl = (info.rank == 1 or info.rank == 2)
                local est = ns.QuestData.EstimateMobKillXP(avgLv, isEl)
                if est and not est.isMaxLevel then
                    if est.isGray or est.xp <= 0 then
                        GameTooltip:AddLine("|cff8899aaEst. Kill XP:|r |cff7788990 XP (Grey)|r")
                    else
                        local valStr = (est.isRested and est.restedXP > est.xp)
                            and string.format("|cff4fd1ff~%d XP|r (Rested)", est.restedXP)
                            or string.format("|cff00ff96~%d XP|r", est.xp)
                        local pNote = (est.partyCount > 1) and string.format(" |cffb49bff(Party %d)|r", est.partyCount) or ""
                        GameTooltip:AddLine("|cff8899aaEst. Kill XP:|r " .. valStr .. pNote)
                    end
                end
            end
        end
        GameTooltip:AddLine(string.format("|cff8899aaExact Spawn:|r %.1f, %.1f", (d.x or 0) * 100, (d.y or 0) * 100), 0.70, 0.78, 0.86)
        if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTooltipLine then
            local sLoc = ns.QuestData.GetLocationContext({
                questId = d.questId,
                kind = "SPAWN",
                uiMapId = d.uiMapId,
                x = d.x,
                y = d.y,
                npcId = (d.spawnType ~= "object") and d.npcId or nil,
                objectId = (d.spawnType == "object") and d.npcId or nil,
                extraText = d.objText,
            })
            local locLine = ns.QuestData.FormatLocationTooltipLine(sLoc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if ns.IsGamepadActive and ns.IsGamepadActive() then
            local iconA = (ns.GetNativePadIcon and ns.GetNativePadIcon("PAD1", 18)) or ns.GetPadIcons(18).A
            GameTooltip:AddLine(iconA .. " Pin Exact Spawn to Compass", 0.12, 0.92, 0.38)
        else
            GameTooltip:AddLine("|cffc8d6e5Left-Click:|r Pin Exact Spawn to Compass", 0.12, 0.92, 0.38)
        end
        GameTooltip:Show()
        if ns.PreviewCard and ns.PreviewCard.ShowForSpawn then
            ns.PreviewCard.ShowForSpawn(GameTooltip, d)
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    end)

    wmSpawnPool[idx] = btn
    return btn
end

local function AcquireWMLine(idx)
    local line = wmLinePool[idx]
    if line then return line end
    line = wmOverlay:CreateLine(nil, "ARTWORK")
    wmLinePool[idx] = line
    return line
end

local function AcquireWMDot(idx)
    local dot = wmDotPool[idx]
    if dot then return dot end
    dot = wmOverlay:CreateTexture(nil, "ARTWORK", nil, 2)
    dot:SetTexture(TEX_DOT)
    wmDotPool[idx] = dot
    return dot
end

local function AcquireWMGpsBgLine(idx)
    local line = wmGpsBgLinePool[idx]
    if line then return line end
    line = wmOverlay:CreateLine(nil, "OVERLAY", nil, 1)
    line:SetTexture(TEX_NAV_LINE)
    line:SetTexCoord(0, 1, 0, 1)
    wmGpsBgLinePool[idx] = line
    return line
end

local function AcquireWMGpsLine(idx)
    local line = wmGpsLinePool[idx]
    if line then return line end
    line = wmOverlay:CreateLine(nil, "OVERLAY", nil, 2)
    line:SetTexture(TEX_NAV_LINE)
    line:SetTexCoord(0, 1, 0, 1)
    wmGpsLinePool[idx] = line
    return line
end

local function AcquireWMGpsDot(idx)
    local btn = wmGpsDotPool[idx]
    if btn then return btn end
    btn = CreateFrame("Button", nil, wmOverlay)
    btn:SetSize(12, 12)
    btn:EnableMouse(true)
    local tex = btn:CreateTexture(nil, "OVERLAY", nil, 3)
    tex:SetAllPoints(btn)
    tex:SetTexture(TEX_NAV_JOINT)
    btn.tex = tex

    btn:SetScript("OnEnter", function(self)
        local d = self._data
        if not GameTooltip or not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 12, 0)
        local r, g, b = 0.35, 0.85, 1.00
        if d.kind == "ZEPPELIN" then
            r, g, b = 1.00, 0.56, 0.28
        elseif d.kind == "TRAM" or d.kind == "PORTAL" then
            r, g, b = 0.78, 0.52, 1.00
        elseif d.kind == "ESCORT" then
            r, g, b = 1.00, 0.66, 0.16
        elseif d.kind == "GUIDE" then
            r, g, b = 0.96, 0.42, 1.00
        end
        GameTooltip:AddLine(ns.SafeString(d.title, "GPS Transit Waypoint"), r, g, b)
        if d.detail and d.detail ~= "" then
            GameTooltip:AddLine(d.detail, 0.88, 0.93, 1.0, true)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    wmGpsDotPool[idx] = btn
    return btn
end

local function HideWorldMapGPS()
    for i = 1, #wmGpsBgLinePool do wmGpsBgLinePool[i]:Hide() end
    for i = 1, #wmGpsLinePool do wmGpsLinePool[i]:Hide() end
    for i = 1, #wmGpsDotPool do wmGpsDotPool[i]:Hide() end
end

local wmExtraPools = { tourLines = {}, tourBadges = {}, pois = {} }

local function HideWorldMapExtras()
    for i = 1, #wmExtraPools.tourLines do wmExtraPools.tourLines[i]:Hide() end
    for i = 1, #wmExtraPools.tourBadges do wmExtraPools.tourBadges[i]:Hide() end
    for i = 1, #wmExtraPools.pois do wmExtraPools.pois[i]:Hide() end
end

local function HideAllWorldMapElements()
    for i = 1, #wmPinPool do wmPinPool[i]:Hide() end
    for i = 1, #wmSpawnPool do wmSpawnPool[i]:Hide() end
    for i = 1, #wmAreaPool do wmAreaPool[i]:Hide() end
    for i = 1, #wmLinePool do wmLinePool[i]:Hide() end
    for i = 1, #wmDotPool do wmDotPool[i]:Hide() end
    HideWorldMapGPS()
    HideWorldMapExtras()
end

-- Smoothly blends the GPS road ribbon into QuestPad's Cave / Dungeon / PvP / Indoor accent colors!
-- Matches QuestData.lua tags: Cave (#ffbe44), Dungeon/Raid (#b49bff), PvP (#ff6666), Indoors (#4fd1ff)
local function BlendGpsLocationColor(r, g, b, locKind, blend)
    if not locKind or not blend or blend <= 0.01 then
        return r, g, b
    end
    local t = ns.Clamp(blend, 0.0, 1.0)
    local tr, tg, tb
    if locKind == "CAVE" then
        tr, tg, tb = 1.00, 0.68, 0.20 -- Warm Cave Amber (matches |cffffbe44 [Cave])
    elseif locKind == "DUNGEON" then
        tr, tg, tb = 0.71, 0.56, 1.00 -- Arcane Dungeon Purple (matches |cffb49bff [Dungeon])
    elseif locKind == "PVP" then
        tr, tg, tb = 1.00, 0.40, 0.40 -- PvP Crimson (matches |cffff6666 [PvP])
    elseif locKind == "INDOORS" then
        tr, tg, tb = 0.35, 0.82, 1.00 -- Indoor Exit Sky-Cyan (matches |cff4fd1ff Exit Outside)
    else
        return r, g, b
    end
    return r + (tr - r) * t, g + (tg - g) * t, b + (tb - b) * t
end

-- Lightweight dedicated GPS route overlay updater (runs on full map refresh AND smoothly at ~3 Hz while walking!)
local function RefreshWorldMapGPS(canvas, mapId, cScale)
    if not wmOverlay or not canvas or not mapId then
        HideWorldMapGPS()
        return
    end
    local cfg = ns.db and ns.db.map
    if not cfg or not cfg.enabled or not cfg.showWorldMap then
        HideWorldMapGPS()
        return
    end
    if not (ns.NavRouter and ns.NavRouter.GetWorldMapSegments)
        or (ns.db and ns.db.gps and (ns.db.gps.enabled == false or ns.db.gps.showWorldMapLine == false)) then
        HideWorldMapGPS()
        return
    end

    local w, h = canvas:GetWidth(), canvas:GetHeight()
    if not (w and h and w > 10 and h > 10) then
        HideWorldMapGPS()
        return
    end
    cScale = (type(cScale) == "number" and cScale > 0.1) and cScale or 1.0
    if ns.NavRouter.GetRouteRevision then
        wmLastRouteRev = ns.NavRouter.GetRouteRevision()
    end

    local gpsSegs, gpsMode, gpsStops = ns.NavRouter.GetWorldMapSegments(mapId)
    local lineAlpha = ns.Clamp((ns.db and ns.db.gps and ns.db.gps.lineAlpha) or 0.70, 0.20, 1.00)
    local gIdx = 0
    local gdIdx = 0
    if gpsSegs and #gpsSegs > 0 then
        -- Slightly wider thickness accounts for the smooth anti-aliased feathered edge in nav_line.tga
        local gpsThick = math.max(3.6, 5.2 / cScale)
        local bgThick = gpsThick + math.max(2.2, 3.0 / cScale)
        local bgAlpha = 0.62 * lineAlpha * lineAlpha
        for si = 1, #gpsSegs do
            if gIdx < 560 then
                local seg = gpsSegs[si]
                local gr, gg, gb, ga
                local segDanger = (seg.kind == "WALK") and (seg.danger or 0) or 0
                local isHazard = (segDanger >= 1)
                if isHazard then
                    if segDanger >= 2 then
                        gr, gg, gb, ga = 1.00, 0.22, 0.20, 0.98 -- Crimson Danger / Skull / Hostile Guard Hazard!
                    else
                        gr, gg, gb, ga = 1.00, 0.56, 0.14, 0.96 -- Construction-Amber Caution (Higher-Level Zone!)
                    end
                elseif seg.kind == "FLIGHT" then
                    gr, gg, gb, ga = 0.35, 0.85, 1.00, 0.94
                elseif seg.kind == "BOAT" then
                    gr, gg, gb, ga = 0.20, 0.74, 1.00, 0.94
                elseif seg.kind == "ZEPPELIN" then
                    gr, gg, gb, ga = 1.00, 0.56, 0.28, 0.95
                elseif seg.kind == "TRAM" or seg.kind == "PORTAL" then
                    gr, gg, gb, ga = 0.78, 0.52, 1.00, 0.95
                elseif seg.kind == "ESCORT" then
                    gr, gg, gb, ga = 1.00, 0.66, 0.16, 0.96 -- Warm Escort Gold-Orange (matches [Escort])
                elseif seg.kind == "GUIDE" then
                    gr, gg, gb, ga = 0.96, 0.42, 1.00, 0.98 -- Vivid Guide Magenta-Violet (climb / jump / custom trail)
                elseif gpsMode == "FAST" then
                    gr, gg, gb, ga = 1.00, 0.86, 0.20, 0.98
                    gr, gg, gb = BlendGpsLocationColor(gr, gg, gb, seg.locKind, seg.locBlend)
                else
                    gr, gg, gb, ga = 0.08, 0.98, 0.68, 0.98
                    gr, gg, gb = BlendGpsLocationColor(gr, gg, gb, seg.locKind, seg.locBlend)
                end
                local sx, sy = seg.x1 * w, -seg.y1 * h
                local ex, ey = seg.x2 * w, -seg.y2 * h
                -- Tiny 0.85px tangent extension closes hairline V-cracks cleanly at curved bends
                local sdx, sdy = ex - sx, ey - sy
                local slen = math.sqrt(sdx * sdx + sdy * sdy)
                if slen > 0.5 then
                    local ox, oy = (sdx / slen) * 0.85, (sdy / slen) * 0.85
                    sx, sy = sx - ox, sy - oy
                    ex, ey = ex + ox, ey + oy
                end
                gIdx = gIdx + 1
                local segThick = seg.isBranch and (gpsThick * 0.72) or (isHazard and (gpsThick * 1.12) or gpsThick)
                local segBgThick = seg.isBranch and (bgThick * 0.76) or (isHazard and (bgThick * 1.12) or bgThick)
                local segBgA = seg.isBranch and (bgAlpha * 0.45) or (isHazard and math.min(0.85, bgAlpha * 1.25) or bgAlpha)
                local segLineA = seg.isBranch and (ga * lineAlpha * 0.56) or (ga * lineAlpha)

                local bg = AcquireWMGpsBgLine(gIdx)
                if isHazard and segDanger >= 2 then
                    bg:SetVertexColor(0.16, 0.02, 0.02, segBgA)
                else
                    bg:SetVertexColor(0.03, 0.06, 0.09, segBgA)
                end
                bg:SetThickness(segBgThick)
                bg:SetStartPoint("TOPLEFT", canvas, sx, sy)
                bg:SetEndPoint("TOPLEFT", canvas, ex, ey)
                bg:Show()

                local line = AcquireWMGpsLine(gIdx)
                if isHazard then
                    if not line._isHazard then
                        line:SetTexture(TEX_NAV_HAZARD, "REPEAT", "CLAMP")
                        line._isHazard = true
                    end
                    line:SetTexCoord(0, math.max(1.0, slen / 14.0), 0, 1)
                else
                    if line._isHazard then
                        line:SetTexture(TEX_NAV_LINE)
                        line:SetTexCoord(0, 1, 0, 1)
                        line._isHazard = false
                    end
                end
                line:SetVertexColor(gr, gg, gb, segLineA)
                line:SetThickness(segThick)
                line:SetStartPoint("TOPLEFT", canvas, sx, sy)
                line:SetEndPoint("TOPLEFT", canvas, ex, ey)
                line:Show()
            end
        end
    end

    if gpsStops and #gpsStops > 0 then
        local invScale = 1.0 / math.pow(cScale, 0.72)
        local stopSz = math.max(7.5, 10.5 * invScale)
        local stopAlpha = ns.Clamp(lineAlpha + 0.14, 0.35, 1.00)
        for ti = 1, #gpsStops do
            if gdIdx < 24 then
                local st = gpsStops[ti]
                local sr, sg, sb = 0.35, 0.85, 1.00
                if st.kind == "ZEPPELIN" then
                    sr, sg, sb = 1.00, 0.56, 0.28
                elseif st.kind == "TRAM" or st.kind == "PORTAL" then
                    sr, sg, sb = 0.78, 0.52, 1.00
                elseif st.kind == "BOAT" then
                    sr, sg, sb = 0.20, 0.74, 1.00
                elseif st.kind == "ESCORT" then
                    sr, sg, sb = 1.00, 0.66, 0.16
                elseif st.kind == "GUIDE" then
                    sr, sg, sb = 0.96, 0.42, 1.00
                end
                gdIdx = gdIdx + 1
                local dot = AcquireWMGpsDot(gdIdx)
                dot._data = st
                dot:SetSize(stopSz, stopSz)
                dot.tex:SetVertexColor(sr, sg, sb, stopAlpha)
                dot:SetFrameLevel(wmOverlay:GetFrameLevel() + 14)
                dot:ClearAllPoints()
                dot:SetPoint("CENTER", canvas, "TOPLEFT", st.x * w, -st.y * h)
                dot:Show()
            end
        end
    end

    for i = gIdx + 1, #wmGpsBgLinePool do wmGpsBgLinePool[i]:Hide() end
    for i = gIdx + 1, #wmGpsLinePool do wmGpsLinePool[i]:Hide() end
    for i = gdIdx + 1, #wmGpsDotPool do wmGpsDotPool[i]:Hide() end
end

local function RefreshWorldMap()
    if not wmOverlay or not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local cScale = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1.0
    if cScale <= 0.1 then cScale = 1.0 end
    local cfg = ns.db and ns.db.map
    if not cfg or not cfg.enabled or not cfg.showWorldMap then
        wmDirty = false
        wmLastMapId = WorldMapFrame:GetMapID()
        wmLastScale = cScale
        HideAllWorldMapElements()
        return
    end

    ApplyBlizzardWorldMapPins()

    local canvas = WorldMapFrame:GetCanvas()
    local mapId = WorldMapFrame:GetMapID()
    if not canvas or not mapId or ns.IsSecret(mapId) or mapId <= 0 then
        wmDirty = false
        wmLastMapId = mapId
        wmLastScale = cScale
        HideAllWorldMapElements()
        return
    end

    local w, h = canvas:GetWidth(), canvas:GetHeight()
    if not (w and h and w > 10 and h > 10) then return end

    wmLastMapId = mapId
    wmLastScale = cScale
    wmDirty = false

    -- Re-apply Blizzard World Map quest pin suppression every refresh so recycled Blizzard pins stay hidden!
    ApplyBlizzardWorldMapPins()

    local feat = BuildMapFeatures(mapId)
    local iconScale = ns.ClampScale(cfg.iconScale or 1.0)
    local invScale = 1.0 / math.pow(cScale, 0.72)

    -- 1) Smooth Organic Drawn-Out Quest Area Clouds (hugs coastlines/camps/valleys, complements Blizzard native blobs!)
    local aIdx = 0
    if cfg.showAreas then
        for i = 1, #feat.areas do
            if aIdx < 160 then
                local ar = feat.areas[i]
                if ar.x and ar.y and ar.radiusNorm then
                    aIdx = aIdx + 1
                    local tex = AcquireWMArea(aIdx)
                    local dw = ns.Clamp(ar.radiusNorm * 2.0 * w, 26, 130)
                    local dh = ns.Clamp(ar.radiusNorm * 2.0 * h, 26, 130)
                    local alpha = ar.isParty and 0.40 or (ar.isPinned and 0.36 or 0.25)
                    tex:SetSize(dw, dh)
                    tex:SetVertexColor(ar.r or 0.30, ar.g or 0.85, ar.b or 1.0, alpha)
                    tex:ClearAllPoints()
                    tex:SetPoint("CENTER", canvas, "TOPLEFT", ar.x * w, -ar.y * h)
                    tex:Show()
                end
            end
        end
    end
    for i = aIdx + 1, #wmAreaPool do wmAreaPool[i]:Hide() end

    -- 1b) ALL Exact Mob & Object Spawn Dots from QuestieDB (Questie-grade precision!)
    local sIdx = 0
    if feat.spawns and #feat.spawns > 0 then
        local spSize = math.max(8, 10.5 * iconScale * invScale)
        for i = 1, #feat.spawns do
            if sIdx < 450 then
                local sp = feat.spawns[i]
                sIdx = sIdx + 1
                local btn = AcquireWMSpawn(sIdx)
                btn._data = sp
                local sz = sp.isPinned and (spSize * 1.18) or spSize
                btn:SetSize(sz, sz)
                btn.tex:SetTexture(sp.spawnType == "object" and TEX_SPAWN_OBJ or TEX_SPAWN)
                btn.tex:SetVertexColor(sp.r or 0.35, sp.g or 0.88, sp.b or 1.0, sp.isPinned and 1.0 or 0.92)
                btn:SetFrameLevel(wmOverlay:GetFrameLevel() + (sp.isPinned and 9 or 4))
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", canvas, "TOPLEFT", sp.x * w, -sp.y * h)
                btn:Show()
            end
        end
    end
    for i = sIdx + 1, #wmSpawnPool do wmSpawnPool[i]:Hide() end

    -- 2) Quest NPC Patrol Paths (Polylines + Waypoint Dots)
    local lIdx = 0
    local dIdx = 0
    if cfg.showPatrols then
        local thickness = math.max(1.4, 2.6 / cScale)
        local dotSize = math.max(3.5, 5.5 * invScale)
        for i = 1, #feat.patrols do
            local pat = feat.patrols[i]
            local pts = pat.points
            local r, g, b, a
            if pat.isPinned then
                r, g, b, a = 0.31, 0.92, 1.0, 0.92
            elseif pat.hostile then
                r, g, b, a = 1.0, 0.42, 0.36, 0.80
            elseif pat.kind == "TURNIN" then
                r, g, b, a = 0.0, 1.0, 0.59, 0.85
            else
                r, g, b, a = 1.0, 0.83, 0.28, 0.88
            end

            for p = 1, #pts - 1 do
                if lIdx < 360 then
                    lIdx = lIdx + 1
                    local line = AcquireWMLine(lIdx)
                    line:SetColorTexture(r, g, b, a)
                    line:SetThickness(thickness)
                    line:SetStartPoint("TOPLEFT", canvas, pts[p].x * w, -pts[p].y * h)
                    line:SetEndPoint("TOPLEFT", canvas, pts[p + 1].x * w, -pts[p + 1].y * h)
                    line:Show()
                end
            end

            -- Subtle waypoint dots every few points along the patrol route
            local step = math.max(1, math.floor(#pts / 8))
            for p = 1, #pts, step do
                if dIdx < 120 then
                    dIdx = dIdx + 1
                    local dot = AcquireWMDot(dIdx)
                    dot:SetSize(dotSize, dotSize)
                    dot:SetVertexColor(r, g, b, 0.95)
                    dot:ClearAllPoints()
                    dot:SetPoint("CENTER", canvas, "TOPLEFT", pts[p].x * w, -pts[p].y * h)
                    dot:Show()
                end
            end
        end
    end

    -- 2b) Active GPS Navigation Route Line (World Map — Roads, Flights, Boats, Zeppelins, Tram)
    RefreshWorldMapGPS(canvas, mapId, cScale)
    for i = lIdx + 1, #wmLinePool do wmLinePool[i]:Hide() end
    for i = dIdx + 1, #wmDotPool do wmDotPool[i]:Hide() end

    -- 3) Custom QuestPad Pins (Turn-Ins '?', Pickups '!', Zoomed-Out Continent/World Pins & Fallback Objectives)
    local pIdx = 0
    local pinSize = math.max(14, 21 * iconScale * invScale)
    for i = 1, #feat.pins do
        local pd = feat.pins[i]
        if not pd.minimapEdgeOnly then
            pIdx = pIdx + 1
            local btn = AcquireWMPin(pIdx)
            btn._data = pd
            local sz = pd.isPinned and (pinSize * 1.18) or pinSize
            btn:SetSize(sz, sz)
            btn.tex:SetTexture(GetPinTexture(pd.kind))
            if btn.badge then
                local bType = pd.loc and pd.loc.badgeType
                if bType == "DUNGEON" or bType == "PVP" or bType == "CAVE" then
                    local bSz = ns.Clamp(math.floor(sz * 0.54 + 0.5), 10, 15)
                    btn.badge:SetSize(bSz, bSz)
                    btn.badge:SetTexture(bType == "DUNGEON" and TEX_BADGE_DUNGEON or (bType == "PVP" and TEX_BADGE_PVP or TEX_BADGE_CAVE))
                    btn.badge:Show()
                else
                    btn.badge:Hide()
                end
            end
            if btn.floorFS then
                local fRel = (ns.NavRouter and ns.NavRouter.GetTargetFloorRelation and ns.QuestData and ns.QuestData.GetPlayerPosition)
                    and ns.NavRouter.GetTargetFloorRelation(ns.QuestData.GetPlayerPosition(), pd.uiMapId, pd.x, pd.y, pd.questId, pd.kind) or nil
                if fRel then
                    btn.floorFS:SetText((fRel.dir == "UP") and "|cff00ff96▲|r" or "|cffffb84d▼|r")
                    btn.floorFS:Show()
                else
                    btn.floorFS:Hide()
                end
            end
            if pd.isPinned then
                btn.halo:SetSize(sz * 1.48, sz * 1.48)
                btn.halo:Show()
                btn:SetFrameLevel(wmOverlay:GetFrameLevel() + 12)
            else
                btn.halo:Hide()
                btn:SetFrameLevel(wmOverlay:GetFrameLevel() + (pd.kind == "TURNIN" and 8 or (pd.kind == "OBJECTIVE" and 6 or 4)))
            end
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", canvas, "TOPLEFT", pd.x * w, -pd.y * h)
            btn:Show()
        end
    end
    for i = pIdx + 1, #wmPinPool do wmPinPool[i]:Hide() end

    -- 4) Auto-Pilot Zone Tour Loop & Optional POI Layers (Rares / Town Services / Gathering — off by default)
    local tLineIdx, tBadgeIdx, poiIdx = 0, 0, 0

    -- 4a) Numbered Auto-Pilot Tour Loop
    if ns.QuestTour and ns.QuestTour.GetWorldMapTour then
        local tourPts = ns.QuestTour.GetWorldMapTour(mapId)
        if type(tourPts) == "table" and #tourPts > 0 then
            local badgeSz = math.max(16, 20 * invScale)
            for ti = 1, #tourPts do
                local st = tourPts[ti]
                -- Draw preview connector line to next stop
                if ti < #tourPts then
                    local nxt = tourPts[ti + 1]
                    tLineIdx = tLineIdx + 1
                    local ln = wmExtraPools.tourLines[tLineIdx]
                    if not ln then
                        ln = wmOverlay:CreateLine(nil, "ARTWORK", nil, 3)
                        ln:SetTexture(TEX_NAV_LINE)
                        wmExtraPools.tourLines[tLineIdx] = ln
                    end
                    ln:SetThickness(math.max(2.0, 3.0 * invScale))
                    ln:SetVertexColor(1.0, 0.84, 0.25, 0.68)
                    ln:SetStartPoint("TOPLEFT", canvas, st.x * w, -st.y * h)
                    ln:SetEndPoint("TOPLEFT", canvas, nxt.x * w, -nxt.y * h)
                    ln:Show()
                end
                tBadgeIdx = tBadgeIdx + 1
                local b = wmExtraPools.tourBadges[tBadgeIdx]
                if not b then
                    b = CreateFrame("Button", nil, wmOverlay)
                    b:RegisterForClicks("LeftButtonUp")
                    b.bg = b:CreateTexture(nil, "BACKGROUND")
                    b.bg:SetAllPoints(b)
                    b.bg:SetTexture(TEX_DOT)
                    b.ring = b:CreateTexture(nil, "ARTWORK")
                    b.ring:SetPoint("CENTER", b, "CENTER", 0, 0)
                    b.ring:SetTexture(TEX_PINNED)
                    b.num = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    b.num:SetPoint("CENTER", b, "CENTER", 0, 0)
                    b:SetScript("OnClick", function(self)
                        local d = self._data
                        if d and d.questId and ns.QuestData and ns.QuestData.PinQuest then
                            ns.PlayClickSound(true)
                            ns.QuestData.PinQuest(d.questId)
                        end
                    end)
                    b:SetScript("OnEnter", function(self)
                        local d = self._data
                        if not d or not GameTooltip then return end
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:ClearLines()
                        GameTooltip:AddLine(string.format("|cff00ff96%s|r%s", ns.LF("Tour Stop #%d", d.stopNum or 1), d.isCurrent and " (Active)" or ""), 0, 1, 0.59)
                        GameTooltip:AddLine(d.title or "Quest Stop", 1, 1, 1)
                        if d.isPartyShared then
                            GameTooltip:AddLine("|cffb49bff" .. ns.L["Shared with Party"] .. "|r", 0.72, 0.58, 1.0)
                        end
                        if ns.IsGamepadActive() then
                            local pad = ns.GetPadIcons(18)
                            GameTooltip:AddLine(pad.A .. " |cff4fd1ff" .. ns.L["Pin This Tour Stop"] .. "|r", 0.31, 0.82, 1.0)
                        else
                            GameTooltip:AddLine("|cff4fd1ff" .. ns.L["Pin This Tour Stop"] .. "|r", 0.31, 0.82, 1.0)
                        end
                        GameTooltip:Show()
                    end)
                    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
                    wmExtraPools.tourBadges[tBadgeIdx] = b
                end
                b._data = st
                b:SetSize(badgeSz, badgeSz)
                b.ring:SetSize(badgeSz + 5, badgeSz + 5)
                if st.isCurrent then
                    b.bg:SetVertexColor(0.0, 0.65, 0.40, 0.96)
                    b.ring:SetVertexColor(0.0, 1.0, 0.59, 0.95)
                else
                    b.bg:SetVertexColor(0.14, 0.12, 0.04, 0.92)
                    b.ring:SetVertexColor(1.0, 0.82, 0.25, 0.85)
                end
                b.num:SetText("|cffffffff" .. tostring(st.stopNum or ti) .. "|r")
                b:SetFrameLevel(wmOverlay:GetFrameLevel() + 18)
                b:ClearAllPoints()
                b:SetPoint("CENTER", canvas, "TOPLEFT", st.x * w, -st.y * h)
                b:Show()
            end
        end
    end
    for i = tLineIdx + 1, #wmExtraPools.tourLines do wmExtraPools.tourLines[i]:Hide() end
    for i = tBadgeIdx + 1, #wmExtraPools.tourBadges do wmExtraPools.tourBadges[i]:Hide() end

    -- 4b) Optional Zero-Clutter Map POI Layers (Rares / Town Services / Gathering Nodes)
    local function EmitExtraPoi(x, y, sz, r, g, b, glyph, data)
        if poiIdx >= 200 then return end
        poiIdx = poiIdx + 1
        local btn = wmExtraPools.pois[poiIdx]
        if not btn then
            btn = CreateFrame("Button", nil, wmOverlay)
            btn:RegisterForClicks("LeftButtonUp")
            btn.bg = btn:CreateTexture(nil, "BACKGROUND")
            btn.bg:SetAllPoints(btn)
            btn.bg:SetTexture(TEX_DOT)
            btn.lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            btn.lbl:SetPoint("CENTER", btn, "CENTER", 0, 0)
            btn:SetScript("OnClick", function(self)
                local d = self._data
                if d and ns.QuestData and ns.QuestData.PinWaypoint and d.uiMapId and d.x and d.y then
                    ns.PlayClickSound(true)
                    ns.QuestData.PinWaypoint({
                        title = d.title or "POI",
                        subtext = d.sub or "",
                        uiMapId = d.uiMapId,
                        x = d.x,
                        y = d.y,
                        kind = "CUSTOM",
                        npcId = d.npcId,
                    })
                end
            end)
            btn:SetScript("OnEnter", function(self)
                local d = self._data
                if not d or not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(d.title or "POI", d.r or 1, d.g or 1, d.b or 1)
                if d.sub and d.sub ~= "" then
                    GameTooltip:AddLine(d.sub, 0.80, 0.88, 0.96)
                end
                if ns.IsGamepadActive() then
                    local pad = ns.GetPadIcons(18)
                    GameTooltip:AddLine(pad.A .. " |cff4fd1ffRoute GPS Here|r", 0.31, 0.82, 1.0)
                else
                    GameTooltip:AddLine("|cff4fd1ffClick to Route GPS Here|r", 0.31, 0.82, 1.0)
                end
                GameTooltip:Show()
                if d.isRare and d.npcId and d.npcId > 0 and ns.PreviewCard and ns.PreviewCard.ShowForSpawn then
                    ns.PreviewCard.ShowForSpawn(GameTooltip, {
                        npcId = d.npcId,
                        name = d.rawName or d.title,
                        levelText = d.levelText or "Rare",
                        badge = "RARE MOB",
                        badgeColor = { 0.86, 0.45, 1.0 },
                    })
                end
            end)
            btn:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
                if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
            end)
            wmExtraPools.pois[poiIdx] = btn
        end
        btn._data = data
        btn:SetSize(sz, sz)
        btn.bg:SetVertexColor(r, g, b, 0.92)
        btn.lbl:SetText(glyph or "")
        btn:SetFrameLevel(wmOverlay:GetFrameLevel() + 5)
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", canvas, "TOPLEFT", x * w, -y * h)
        btn:Show()
    end

    if ns.QuickFind and not IsZoomedOutMap(mapId) then
        if cfg.showRares and ns.QuickFind.GetZoneRares then
            local rares = ns.QuickFind.GetZoneRares(mapId)
            if type(rares) == "table" then
                local rSz = math.max(12, 15 * iconScale * invScale)
                for ri = 1, #rares do
                    local rm = rares[ri]
                    local lvTxt = (rm.maxLv and rm.maxLv > 0) and ("Lv " .. rm.maxLv .. (rm.rank == 2 and " Rare Elite" or " Rare")) or "Rare"
                    EmitExtraPoi(rm.x, rm.y, rSz, 0.56, 0.16, 0.78, "|cffffffff*|r", {
                        title = "|cffe28aff[Rare]|r " .. rm.name,
                        rawName = rm.name,
                        sub = lvTxt,
                        levelText = lvTxt,
                        uiMapId = mapId, x = rm.x, y = rm.y,
                        npcId = rm.npcId, isRare = true,
                        r = 0.88, g = 0.54, b = 1.0,
                    })
                end
            end
        end
        if cfg.showServices and ns.QuickFind.GetZoneServices then
            local svcs = ns.QuickFind.GetZoneServices(mapId)
            if type(svcs) == "table" then
                local sSz = math.max(12, 14 * iconScale * invScale)
                local SVC_STYLE = {
                    REPAIR  = { 0.85, 0.52, 0.12, "R", "Repair" },
                    INN     = { 0.08, 0.68, 0.42, "I", "Innkeeper" },
                    BANK    = { 0.88, 0.72, 0.12, "B", "Bank" },
                    AUCTION = { 0.90, 0.44, 0.14, "A", "Auction House" },
                    CLASS   = { 0.18, 0.58, 0.88, "T", "Class Trainer" },
                    FLIGHT  = { 0.20, 0.72, 0.90, "F", "Flight Master" },
                    MAILBOX = { 0.42, 0.68, 0.85, "M", "Mailbox" },
                }
                for si = 1, #svcs do
                    local sv = svcs[si]
                    local st = SVC_STYLE[sv.svcType] or SVC_STYLE.REPAIR
                    local e = sv.entry
                    if e and e.x and e.y then
                        EmitExtraPoi(e.x, e.y, sSz, st[1], st[2], st[3], "|cffffffff" .. st[4] .. "|r", {
                            title = e.name,
                            sub = (e.subName and e.subName ~= "" and e.subName) or st[5],
                            uiMapId = mapId, x = e.x, y = e.y,
                            npcId = e.npcId,
                            r = st[1], g = st[2], b = st[3],
                        })
                    end
                end
            end
        end
        if cfg.showGathering and ns.QuickFind.GetZoneGathering then
            local nodes = ns.QuickFind.GetZoneGathering(mapId)
            if type(nodes) == "table" then
                local gSz = math.max(8, 10 * iconScale * invScale)
                for gi = 1, #nodes do
                    local nd = nodes[gi]
                    local gr, gg, gb, gTag
                    if nd.gatherKind == "HERB" then
                        gr, gg, gb, gTag = 0.22, 0.88, 0.44, "Herb"
                    elseif nd.gatherKind == "ORE" then
                        gr, gg, gb, gTag = 0.96, 0.68, 0.20, "Mining Vein"
                    else
                        gr, gg, gb, gTag = 0.38, 0.88, 0.96, "Treasure Chest"
                    end
                    EmitExtraPoi(nd.x, nd.y, gSz, gr, gg, gb, "", {
                        title = nd.name,
                        sub = gTag,
                        uiMapId = mapId, x = nd.x, y = nd.y,
                        r = gr, g = gg, b = gb,
                    })
                end
            end
        end
    end
    for i = poiIdx + 1, #wmExtraPools.pois do wmExtraPools.pois[i]:Hide() end
end

local function InitWorldMapOverlay()
    if wmOverlay or not WorldMapFrame or type(WorldMapFrame.GetCanvas) ~= "function" then return end
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end

    local ov = CreateFrame("Frame", "QuestPadWorldMapOverlay", canvas)
    ov:SetAllPoints(canvas)
    ov:SetFrameLevel(2050)
    ov:EnableMouse(false)

    local blizzPinSweepElapsed = 0
    local wmGpsElapsed = 0
    local gamepadHoverBtn = nil
    local gamepadHoverPoll = 0
    local mapPinBtnArmed = true
    local mapZoneBtnArmed = true
    local padOverrideActive = false

    -- SecureHandlerStateTemplate automatically clears PAD1/PAD3 inside Blizzard's restricted environment
    -- the exact instant combat begins (ZERO taint and ZERO blocked action in combat!).
    -- Deferred if /reload occurs during combat lockdown so World/Minimap init never aborts.
    local mapPadOwner = nil
    local mapPadOwnerSecureReady = false
    local function EnsureMapPadOwner()
        if mapPadOwnerSecureReady then return mapPadOwner end
        if ns.InCombat() then return mapPadOwner end
        if not mapPadOwner then
            local okSec, secFrame = pcall(CreateFrame, "Frame", "QuestPadMapPadOwner", UIParent, "SecureHandlerStateTemplate")
            if okSec and secFrame then
                mapPadOwner = secFrame
            else
                mapPadOwner = CreateFrame("Frame", "QuestPadMapPadOwner", UIParent)
                return mapPadOwner
            end
        end
        if type(mapPadOwner.Execute) == "function" then
            local okAttr = pcall(mapPadOwner.SetAttribute, mapPadOwner, "_onstate-combat", [[
                if newstate == "combat" then
                    self:ClearBindings()
                end
            ]])
            local okDrv = (type(RegisterStateDriver) == "function")
                and pcall(RegisterStateDriver, mapPadOwner, "combat", "[combat] combat; peace") or false
            if okAttr and okDrv then
                mapPadOwnerSecureReady = true
            end
        end
        return mapPadOwner
    end
    EnsureMapPadOwner()

    local mapPadAcceptBtn = CreateFrame("Button", "QuestPadMapPadAcceptBtn", UIParent)
    mapPadAcceptBtn:RegisterForClicks("LeftButtonUp")
    mapPadAcceptBtn:SetScript("OnClick", function()
        if gamepadHoverBtn and gamepadHoverBtn:IsShown() then
            local onClick = gamepadHoverBtn:GetScript("OnClick")
            if onClick then pcall(onClick, gamepadHoverBtn, "LeftButton") end
        end
    end)
    local mapPadZoneBtn = CreateFrame("Button", "QuestPadMapPadZoneBtn", UIParent)
    mapPadZoneBtn:RegisterForClicks("LeftButtonUp")
    mapPadZoneBtn:SetScript("OnClick", function()
        if gamepadHoverBtn and gamepadHoverBtn:IsShown() then
            local onClick = gamepadHoverBtn:GetScript("OnClick")
            if onClick then pcall(onClick, gamepadHoverBtn, "RightButton") end
        end
    end)

    local pendingPadClear = false
    local function ClearMapPadOverride()
        if not padOverrideActive then return end
        if ns.InCombat() then
            -- SecureHandlerStateTemplate already cleared bindings in combat; sync flag when combat ends
            pendingPadClear = true
            padOverrideActive = false
            return
        end
        padOverrideActive = false
        pendingPadClear = false
        local owner = EnsureMapPadOwner()
        if not owner then return end
        if type(owner.Execute) == "function" then
            pcall(owner.Execute, owner, "self:ClearBindings()")
        elseif type(ClearOverrideBindings) == "function" then
            pcall(ClearOverrideBindings, owner)
        end
    end

    local function ApplyMapPadOverride(btn)
        if ns.InCombat() or not btn or not btn:IsShown() or not (WorldMapFrame and WorldMapFrame:IsShown()) then
            ClearMapPadOverride()
            return
        end
        -- Never hijack PAD1/PAD3 for tooltip-only buttons (e.g. GPS route dots) that have no OnClick handler
        if type(btn.GetScript) ~= "function" or not btn:GetScript("OnClick") then
            ClearMapPadOverride()
            return
        end
        local owner = EnsureMapPadOwner()
        if not owner then return end
        if not padOverrideActive then
            padOverrideActive = true
            local d = btn._data
            local wantZone = (d and d.isZoomedOut and d.questMapId) and true or false
            if type(owner.Execute) == "function" then
                local code = 'self:ClearBindings()\nself:SetBindingClick(true, "PAD1", "QuestPadMapPadAcceptBtn", "LeftButton")'
                if wantZone then
                    code = code .. '\nself:SetBindingClick(true, "PAD3", "QuestPadMapPadZoneBtn", "LeftButton")'
                end
                pcall(owner.Execute, owner, code)
            elseif type(SetOverrideBindingClick) == "function" then
                pcall(SetOverrideBindingClick, owner, true, "PAD1", "QuestPadMapPadAcceptBtn", "LeftButton")
                if wantZone then
                    pcall(SetOverrideBindingClick, owner, true, "PAD3", "QuestPadMapPadZoneBtn", "LeftButton")
                end
            end
        end
    end

    ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
        -- NEVER call ClearOverrideBindings here (combat lockdown is already active!);
        -- SecureHandlerStateTemplate handles clearing inside the secure environment.
        if padOverrideActive then
            padOverrideActive = false
            pendingPadClear = true
        end
    end)

    ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
        EnsureMapPadOwner()
        if pendingPadClear then
            pendingPadClear = false
            if mapPadOwner and type(mapPadOwner.Execute) == "function" then
                pcall(mapPadOwner.Execute, mapPadOwner, "self:ClearBindings()")
            elseif mapPadOwner and type(ClearOverrideBindings) == "function" then
                pcall(ClearOverrideBindings, mapPadOwner)
            end
        end
    end)

    local function ReleaseGamepadHover()
        ClearMapPadOverride()
        if not gamepadHoverBtn then return end
        local prev = gamepadHoverBtn
        gamepadHoverBtn = nil
        if GameTooltip and GameTooltip:IsShown() and type(GameTooltip.GetOwner) == "function" then
            local okO, own = pcall(GameTooltip.GetOwner, GameTooltip)
            if okO and own == prev then
                GameTooltip:Hide()
                if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
            end
        end
    end

    local function UpdateWorldMapGamepadHover(curScale)
        if not (ns.IsGamepadActive and ns.IsGamepadActive()) then
            ReleaseGamepadHover()
            return
        end
        if type(WorldMapFrame.GetNormalizedGamepadCursorPosition) ~= "function" then
            ReleaseGamepadHover()
            return
        end
        if type(WorldMapFrame.IsMapFocused) == "function" then
            local okF, focused = pcall(WorldMapFrame.IsMapFocused, WorldMapFrame)
            if okF and focused == false then
                ReleaseGamepadHover()
                return
            end
        end
        if SoftCursor and type(SoftCursor.IsShown) == "function" then
            local okS, shown = pcall(SoftCursor.IsShown, SoftCursor)
            if okS and shown == false then
                ReleaseGamepadHover()
                return
            end
        end

        if (_G["QuestPadDungeonMapFrame"] and _G["QuestPadDungeonMapFrame"]:IsShown())
            or (_G["QuestPadHubFrame"] and _G["QuestPadHubFrame"]:IsShown())
            or (GameMenuFrame and GameMenuFrame:IsShown()) then
            ReleaseGamepadHover()
            return
        end

        -- Never fight real mouse hover over a QuestPad pin (and release any active PAD1/PAD3 override!)
        for i = 1, #wmPinPool do
            local b = wmPinPool[i]
            if b and b:IsShown() and b:IsMouseOver() then
                ClearMapPadOverride()
                gamepadHoverBtn = nil
                return
            end
        end
        for i = 1, #wmSpawnPool do
            local b = wmSpawnPool[i]
            if b and b:IsShown() and b:IsMouseOver() then
                ClearMapPadOverride()
                gamepadHoverBtn = nil
                return
            end
        end
        for i = 1, #wmGpsDotPool do
            local b = wmGpsDotPool[i]
            if b and b:IsShown() and b:IsMouseOver() then
                ClearMapPadOverride()
                gamepadHoverBtn = nil
                return
            end
        end
        for i = 1, #wmExtraPools.tourBadges do
            local b = wmExtraPools.tourBadges[i]
            if b and b:IsShown() and b:IsMouseOver() then
                ClearMapPadOverride()
                gamepadHoverBtn = nil
                return
            end
        end
        for i = 1, #wmExtraPools.pois do
            local b = wmExtraPools.pois[i]
            if b and b:IsShown() and b:IsMouseOver() then
                ClearMapPadOverride()
                gamepadHoverBtn = nil
                return
            end
        end

        local okP, gx, gy = pcall(WorldMapFrame.GetNormalizedGamepadCursorPosition, WorldMapFrame)
        if not okP or type(gx) ~= "number" or type(gy) ~= "number" or ns.IsSecret(gx) or ns.IsSecret(gy) then
            ReleaseGamepadHover()
            return
        end
        if gx <= 0 or gx >= 1 or gy <= 0 or gy >= 1 then
            ReleaseGamepadHover()
            return
        end

        local w, h = canvas:GetWidth(), canvas:GetHeight()
        if not (w and h and w > 10 and h > 10) then return end
        local scale = (type(curScale) == "number" and curScale > 0.1) and curScale or 1.0

        -- If Blizzard's native Gamepad Crosshair tooltip is ALREADY showing a non-QuestPad pin (e.g. an active quest
        -- with X Toggle Focus / Square Toggle Details), keep Blizzard's tooltip in charge (PreviewCard enhances it
        -- with XP, Turn-In, Drops & 3D Preview!) instead of flip-flopping between two popups on slight joystick moves!
        local nativeMapTooltipActive = false
        if GameTooltip and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) and GameTooltip:IsShown() and type(GameTooltip.GetOwner) == "function" then
            local okO, own = pcall(GameTooltip.GetOwner, GameTooltip)
            if okO and type(own) == "table" and not ns.IsSecret(own)
                and not (own.IsForbidden and own:IsForbidden())
                and own ~= gamepadHoverBtn and not (own._data and own._data.questId) then
                nativeMapTooltipActive = true
            end
        end

        local bestBtn = nil
        local bestScore = 999999

        -- 1) Check QuestPad Quest Pins (!, ?, [O]) first with generous joystick hit radius
        for i = 1, #wmPinPool do
            local btn = wmPinPool[i]
            local d = btn and btn:IsShown() and btn._data
            if d and type(d.x) == "number" and type(d.y) == "number" then
                -- When Blizzard's native crosshair tooltip is active, only take over for QuestPad-only '!' pickups!
                if (not nativeMapTooltipActive) or d.kind == "PICKUP" then
                    local dx = (gx - d.x) * w * scale
                    local dy = (gy - d.y) * h * scale
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local hitR = math.max(17, (btn:GetWidth() or 20) * 0.80) + ((btn == gamepadHoverBtn) and 4 or 0)
                    if dist <= hitR and dist < bestScore then
                        bestScore = dist
                        bestBtn = btn
                    end
                end
            end
        end

        -- 2) If no main quest pin directly under crosshair, check Tour Stops, Optional POI pins & GPS Transit dots!
        if not bestBtn and not nativeMapTooltipActive then
            for i = 1, #wmExtraPools.tourBadges do
                local btn = wmExtraPools.tourBadges[i]
                local d = btn and btn:IsShown() and btn._data
                if d and type(d.x) == "number" and type(d.y) == "number" then
                    local dx = (gx - d.x) * w * scale
                    local dy = (gy - d.y) * h * scale
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local hitR = math.max(15, (btn:GetWidth() or 18) * 0.95) + ((btn == gamepadHoverBtn) and 3 or 0)
                    if dist <= hitR and dist < bestScore then
                        bestScore = dist
                        bestBtn = btn
                    end
                end
            end
            for i = 1, #wmExtraPools.pois do
                local btn = wmExtraPools.pois[i]
                local d = btn and btn:IsShown() and btn._data
                if d and type(d.x) == "number" and type(d.y) == "number" then
                    local dx = (gx - d.x) * w * scale
                    local dy = (gy - d.y) * h * scale
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local hitR = math.max(14, (btn:GetWidth() or 14) * 1.05) + ((btn == gamepadHoverBtn) and 3 or 0)
                    if dist <= hitR and dist < bestScore then
                        bestScore = dist
                        bestBtn = btn
                    end
                end
            end
            for i = 1, #wmGpsDotPool do
                local btn = wmGpsDotPool[i]
                local d = btn and btn:IsShown() and btn._data
                if d and type(d.x) == "number" and type(d.y) == "number" then
                    local dx = (gx - d.x) * w * scale
                    local dy = (gy - d.y) * h * scale
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local hitR = math.max(14, (btn:GetWidth() or 12) * 1.15) + ((btn == gamepadHoverBtn) and 3 or 0)
                    if dist <= hitR and dist < bestScore then
                        bestScore = dist
                        bestBtn = btn
                    end
                end
            end
        end

        -- 3) If still no pin under crosshair, check Mob/Loot/Object spawn dots!
        if not bestBtn and not nativeMapTooltipActive then
            for i = 1, #wmSpawnPool do
                local btn = wmSpawnPool[i]
                local d = btn and btn:IsShown() and btn._data
                if d and type(d.x) == "number" and type(d.y) == "number" then
                    local dx = (gx - d.x) * w * scale
                    local dy = (gy - d.y) * h * scale
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local hitR = math.max(11, (btn:GetWidth() or 11) * 0.95) + ((btn == gamepadHoverBtn) and 3 or 0)
                    if dist <= hitR and dist < bestScore then
                        bestScore = dist
                        bestBtn = btn
                    end
                end
            end
        end

        if bestBtn then
            if bestBtn ~= gamepadHoverBtn or not (GameTooltip and GameTooltip:IsShown()) then
                ClearMapPadOverride()
                gamepadHoverBtn = bestBtn
                local onEnter = bestBtn:GetScript("OnEnter")
                if onEnter then pcall(onEnter, bestBtn) end
            end
            ApplyMapPadOverride(bestBtn)
        else
            ReleaseGamepadHover()
        end
    end

    local blizzSweepLeft = 6
    local wmLastGpsX, wmLastGpsY = nil, nil
    ov:SetScript("OnUpdate", function(_, elapsed)
        if not WorldMapFrame or not WorldMapFrame:IsShown() then
            ReleaseGamepadHover()
            return
        end
        local curMap = WorldMapFrame:GetMapID()
        local curScale = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1.0
        if wmDirty or curMap ~= wmLastMapId or not wmLastScale or math.abs(curScale - wmLastScale) > 0.04 then
            RefreshWorldMap()
            blizzPinSweepElapsed = 0
            blizzSweepLeft = 6
            wmGpsElapsed = 0
            local pp = ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetPlayerPosition() or nil
            wmLastGpsX, wmLastGpsY = pp and pp.worldX, pp and pp.worldY
        else
            -- Sweep Blizzard's async QuestOffer/POI refreshes briefly after map open/change (stops after 1.5s!)
            if blizzSweepLeft > 0 then
                blizzPinSweepElapsed = blizzPinSweepElapsed + (elapsed or 0)
                if blizzPinSweepElapsed >= 0.25 then
                    blizzPinSweepElapsed = 0
                    blizzSweepLeft = blizzSweepLeft - 1
                    ApplyBlizzardWorldMapPins()
                end
            end
            -- Live World Map GPS route refresh ONLY when route changed OR player moved > 2.5 yd!
            wmGpsElapsed = wmGpsElapsed + (elapsed or 0)
            local curRev = (ns.NavRouter and ns.NavRouter.GetRouteRevision) and ns.NavRouter.GetRouteRevision() or -1
            if curRev ~= wmLastRouteRev then
                wmGpsElapsed = 0
                RefreshWorldMapGPS(WorldMapFrame:GetCanvas(), curMap, curScale)
            elseif wmGpsElapsed >= 0.35 then
                wmGpsElapsed = 0
                local pp = ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetPlayerPosition() or nil
                local px, py = pp and pp.worldX, pp and pp.worldY
                if not wmLastGpsX or not px or not py
                    or ((px - wmLastGpsX) * (px - wmLastGpsX) + (py - wmLastGpsY) * (py - wmLastGpsY)) >= 6.25 then
                    wmLastGpsX, wmLastGpsY = px, py
                    RefreshWorldMapGPS(WorldMapFrame:GetCanvas(), curMap, curScale)
                end
            end
        end

        -- Track controller joystick crosshair + R1/L1 shortcuts (~20 Hz — avoids 60-144 FPS C_GamePad allocations!)
        gamepadHoverPoll = gamepadHoverPoll + (elapsed or 0)
        if gamepadHoverPoll >= 0.05 then
            gamepadHoverPoll = 0
            UpdateWorldMapGamepadHover(curScale)

            -- Controller 1-tap Pin (R1/RB) & Open Zone / Clear Custom Pin (L1/LB):
            -- • Over a QuestPad pin: R1 pins that quest, L1 opens its zone map.
            -- • Over open map terrain: R1 drops a Custom GPS Map Pin at the joystick crosshair! L1 clears an active Custom Pin!
            local canMapPadPoll = (not ns.InCombat())
                and (ns.IsGamepadActive and ns.IsGamepadActive())
                and (ns.IsControllerButtonDown ~= nil)
                and not (_G["QuestPadDungeonMapFrame"] and _G["QuestPadDungeonMapFrame"]:IsShown())
                and not (_G["QuestPadHubFrame"] and _G["QuestPadHubFrame"]:IsShown())
                and not (GameMenuFrame and GameMenuFrame:IsShown())
            if canMapPadPoll and type(WorldMapFrame.IsMapFocused) == "function" then
                local okF, focused = pcall(WorldMapFrame.IsMapFocused, WorldMapFrame)
                if okF and focused == false then
                    canMapPadPoll = false
                end
            end

            if canMapPadPoll then
                -- R1 pins hovered QuestPad pin, OR toggles a Custom Map Pin at the crosshair (L1 is owned by Terrain Map!)
                local r1Down = ns.IsControllerButtonDown("PADRSHOULDER")
                if r1Down then
                    if mapPinBtnArmed then
                        mapPinBtnArmed = false
                        if gamepadHoverBtn and gamepadHoverBtn:IsShown() then
                            local onClick = gamepadHoverBtn:GetScript("OnClick")
                            if onClick then pcall(onClick, gamepadHoverBtn, "LeftButton") end
                        elseif type(WorldMapFrame.GetNormalizedGamepadCursorPosition) == "function"
                            and ns.QuestData and ns.QuestData.SetCustomMapPin and curMap and curMap > 0 then
                            local okG, gx, gy = pcall(WorldMapFrame.GetNormalizedGamepadCursorPosition, WorldMapFrame)
                            if okG and type(gx) == "number" and type(gy) == "number"
                                and not ns.IsSecret(gx) and not ns.IsSecret(gy)
                                and gx > 0.005 and gx < 0.995 and gy > 0.005 and gy < 0.995 then
                                local pwp = ns.QuestData.GetPinnedWaypoint and ns.QuestData.GetPinnedWaypoint() or nil
                                if pwp and pwp.kind == "CUSTOM" and pwp.uiMapId == curMap
                                    and math.abs((pwp.x or 0) - gx) < 0.04 and math.abs((pwp.y or 0) - gy) < 0.04 then
                                    ns.PlayClickSound(false)
                                    ns.QuestData.ClearPin()
                                    ns.Print("Custom Map Pin cleared — resuming quest navigation.")
                                else
                                    ns.QuestData.SetCustomMapPin(curMap, gx, gy, "Map Pin")
                                end
                            end
                        end
                    end
                else
                    mapPinBtnArmed = true
                end
                mapZoneBtnArmed = true
            else
                mapPinBtnArmed = true
                mapZoneBtnArmed = true
            end
        end
    end)

    if not wmHooked then
        wmHooked = true
        -- Strictly HookScript & hooksecurefunc (NEVER SetScript on Blizzard WorldMapFrame!)
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", function()
            wmDirty = true
            RefreshWorldMap()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.1, ApplyBlizzardWorldMapPins)
            end
        end)
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnHide", function()
            ReleaseGamepadHover()
        end)
        if type(hooksecurefunc) == "function" and type(WorldMapFrame.RefreshAllDataProviders) == "function" then
            pcall(hooksecurefunc, WorldMapFrame, "RefreshAllDataProviders", function()
                ApplyBlizzardWorldMapPins()
            end)
        end
        -- Zero-taint HookScript on ScrollContainer: Alt+Left-Click drops a Custom GPS Map Pin anywhere; Alt+Right-Click clears it!
        local sc = WorldMapFrame.ScrollContainer
        if sc and type(sc.HookScript) == "function" then
            pcall(sc.HookScript, sc, "OnMouseUp", function(self, button)
                if not (IsAltKeyDown and IsAltKeyDown()) then return end
                if button == "RightButton" then
                    if ns.QuestData and ns.QuestData.GetPinnedWaypoint then
                        local pwp = ns.QuestData.GetPinnedWaypoint()
                        if pwp and pwp.kind == "CUSTOM" then
                            ns.PlayClickSound(false)
                            ns.QuestData.ClearPin()
                            ns.Print("Custom Map Pin cleared — resuming quest navigation.")
                        end
                    end
                    return
                end
                if button == "LeftButton" and type(self.GetNormalizedCursorPosition) == "function" then
                    local mapId = WorldMapFrame and WorldMapFrame:GetMapID()
                    if mapId and not ns.IsSecret(mapId) and mapId > 0 then
                        local okP, cx, cy = pcall(self.GetNormalizedCursorPosition, self)
                        if okP and type(cx) == "number" and type(cy) == "number"
                            and not ns.IsSecret(cx) and not ns.IsSecret(cy)
                            and cx > 0.005 and cx < 0.995 and cy > 0.005 and cy < 0.995 then
                            if ns.QuestData and ns.QuestData.SetCustomMapPin then
                                ns.QuestData.SetCustomMapPin(mapId, cx, cy, "Map Pin")
                            end
                        end
                    end
                end
            end)
        end
    end

    wmOverlay = ov
end

--------------------------------------------------------------------------------
-- Minimap Circular-Masked Renderer (Icons + Areas + Patrol Paths)
--------------------------------------------------------------------------------
local mmMask = nil
local mmPinPool = {}
local mmSpawnPool = {}
local mmAreaPool = {}
local mmLinePool = {}
local mmGpsBgLinePool = {}
local mmGpsLinePool = {}
local mmElapsed = 0

local function ApplyMinimapMask(region)
    if mmMask and region and type(region.AddMaskTexture) == "function" then
        pcall(region.AddMaskTexture, region, mmMask)
    end
end

local function AcquireMMPin(idx)
    local btn = mmPinPool[idx]
    if btn then return btn end
    btn = CreateFrame("Button", nil, mmOverlay)
    btn:SetSize(16, 16)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- Subtle opaque dark disc backing so QuestPad's minimap icon cleanly masks any C++-baked blip beneath it
    local disc = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    disc:SetPoint("CENTER", btn, "CENTER", 0, 0)
    disc:SetSize(18, 18)
    disc:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    disc:SetVertexColor(0.03, 0.04, 0.07, 0.96)
    btn.disc = disc

    local halo = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    halo:SetPoint("CENTER", btn, "CENTER", 0, 0)
    halo:SetSize(22, 22)
    halo:SetTexture(TEX_PINNED)
    halo:SetVertexColor(0.31, 0.85, 1.0, 0.90)
    halo:Hide()
    btn.halo = halo

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    btn.tex = tex

    local badge = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -3)
    badge:SetSize(9, 9)
    badge:Hide()
    btn.badge = badge

    local floorFS = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    floorFS:SetPoint("BOTTOM", btn, "TOP", 0, -2)
    floorFS:Hide()
    btn.floorFS = floorFS

    btn:SetScript("OnClick", function(self, button)
        local d = self._data
        if not d then return end
        if d.kind == "CUSTOM" then
            if button == "RightButton" then
                ns.PlayClickSound(false)
                ns.QuestData.ClearPin()
                ns.Print("Custom Map Pin cleared — resuming quest navigation.")
            end
            return
        end
        ns.PlayClickSound(true)
        if d.kind == "PICKUP" or d.isWaypointPin or d.isParty or not d.questId then
            ns.QuestData.PinWaypoint({
                uiMapId = d.origMapId or d.questMapId or d.uiMapId,
                x = d.origX or d.x,
                y = d.origY or d.y,
                title = d.title,
                subtext = d.subtext,
                zoneName = d.zoneName,
                kind = d.kind,
                questId = d.questId,
                isParty = d.isParty and true or false,
            })
        else
            ns.QuestData.PinQuest(d.questId)
        end
        ns.Print("Compass pinned: |cff4fd1ff" .. ns.SafeString(d.title, "") .. "|r")
    end)

    btn:SetScript("OnEnter", function(self)
        local d = self._data
        if not GameTooltip or not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if d.kind == "CUSTOM" then
            GameTooltip:AddLine("|cff4fd1ff[MAP]|r " .. ns.SafeString(d.title, "Map Pin"), 0.31, 0.85, 1.0)
            if d.subtext and d.subtext ~= "" then
                GameTooltip:AddLine(d.subtext, 0.82, 0.88, 0.94, true)
            end
            if ns.IsGamepadActive and ns.IsGamepadActive() then
                local pad = ns.GetPadIcons(18)
                GameTooltip:AddLine(pad.LB .. " |cffff6666Clear Custom Map Pin|r", 1.0, 0.55, 0.45)
            else
                GameTooltip:AddLine("|cffff6666Right-Click:|r Clear Custom Map Pin", 1.0, 0.55, 0.45)
            end
            GameTooltip:Show()
            return
        end
        local prefix = d.kind == "PICKUP" and "|cffffd448[!]|r "
            or (d.kind == "TURNIN" and "|cff00ff96[?]|r " or "|cff4fd1ff[O]|r ")
        GameTooltip:AddLine(string.format("%s[%d] %s", prefix, d.level or 0, ns.SafeString(d.title, "")), 1, 1, 1)
        if d.subtext and d.subtext ~= "" then
            GameTooltip:AddLine(d.subtext, 0.82, 0.88, 0.94, true)
        end
        if d.isPatrolling then
            GameTooltip:AddLine("|cffffd448Patrolling NPC:|r Follow the marked patrol route on the map!", 1.0, 0.85, 0.35, true)
        end
        local mAvailTip = (d.kind == "PICKUP" or d.kind == "TURNIN") and ns.QuestData and ns.QuestData.GetNPCAvailabilityTip
            and ns.QuestData.GetNPCAvailabilityTip(d.questId, d.kind) or nil
        if mAvailTip then
            GameTooltip:AddLine("|cffffa834Heads up:|r " .. mAvailTip, 1.0, 0.72, 0.28, true)
        elseif d.questId and ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(d.questId) then
            if d.kind == "PICKUP" then
                GameTooltip:AddLine("|cffffa834Escort Quest:|r NPC may be away if another player is escorting them", 1.0, 0.72, 0.28, true)
            else
                GameTooltip:AddLine("|cffffa834Escort Quest|r", 1.0, 0.72, 0.28)
            end
        end
        if d.loc and ns.QuestData and ns.QuestData.FormatLocationTooltipLine then
            local locLine = ns.QuestData.FormatLocationTooltipLine(d.loc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if ns.NavRouter and ns.NavRouter.GetTargetFloorRelation and ns.QuestData and ns.QuestData.GetPlayerPosition then
            local fRel = ns.NavRouter.GetTargetFloorRelation(ns.QuestData.GetPlayerPosition(), d.uiMapId, d.x, d.y, d.questId, d.kind)
            if fRel then
                local fCol = (fRel.dir == "UP") and "|cff00ff96▲ Above you|r" or "|cffffb84d▼ Below you|r"
                GameTooltip:AddLine("|cff8899aaFloor:|r " .. fCol .. " — " .. (fRel.hint or fRel.short), 0.90, 0.96, 1.0, true)
            end
        end
        if ns.IsGamepadActive and ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            GameTooltip:AddLine(pad.A .. " |cff4fd1ffPin to Compass|r", 0.31, 0.82, 1.0)
        else
            GameTooltip:AddLine("|cff4fd1ffLeft-Click:|r Pin to Compass", 0.31, 0.82, 1.0)
        end
        GameTooltip:Show()
        if ns.PreviewCard and ns.PreviewCard.ShowForQuest and d.questId and d.questId > 0 then
            ns.PreviewCard.ShowForQuest(GameTooltip, d.questId, {
                isComplete = (d.kind == "TURNIN"),
                kindHint = d.kind,
            })
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    end)

    mmPinPool[idx] = btn
    return btn
end

local function AcquireMMArea(idx)
    local tex = mmAreaPool[idx]
    if tex then return tex end
    tex = mmOverlay:CreateTexture(nil, "BACKGROUND", nil, 1)
    tex:SetTexture(TEX_AREA_CLOUD)
    ApplyMinimapMask(tex)
    mmAreaPool[idx] = tex
    return tex
end

local function AcquireMMSpawn(idx)
    local tex = mmSpawnPool[idx]
    if tex then return tex end
    tex = mmOverlay:CreateTexture(nil, "ARTWORK", nil, 1)
    tex:SetTexture(TEX_SPAWN)
    ApplyMinimapMask(tex)
    mmSpawnPool[idx] = tex
    return tex
end

local function AcquireMMLine(idx)
    local line = mmLinePool[idx]
    if line then return line end
    line = mmOverlay:CreateLine(nil, "ARTWORK")
    ApplyMinimapMask(line)
    mmLinePool[idx] = line
    return line
end

local function AcquireMMGpsBgLine(idx)
    local line = mmGpsBgLinePool[idx]
    if line then return line end
    line = mmOverlay:CreateLine(nil, "ARTWORK", nil, 2)
    line:SetTexture(TEX_NAV_LINE)
    line:SetTexCoord(0, 1, 0, 1)
    mmGpsBgLinePool[idx] = line
    return line
end

local function AcquireMMGpsLine(idx)
    local line = mmGpsLinePool[idx]
    if line then return line end
    line = mmOverlay:CreateLine(nil, "ARTWORK", nil, 3)
    line:SetTexture(TEX_NAV_LINE)
    line:SetTexCoord(0, 1, 0, 1)
    mmGpsLinePool[idx] = line
    return line
end

local function HideAllMinimapElements()
    for i = 1, #mmPinPool do mmPinPool[i]:Hide() end
    for i = 1, #mmSpawnPool do mmSpawnPool[i]:Hide() end
    for i = 1, #mmAreaPool do mmAreaPool[i]:Hide() end
    for i = 1, #mmLinePool do mmLinePool[i]:Hide() end
    for i = 1, #mmGpsBgLinePool do mmGpsBgLinePool[i]:Hide() end
    for i = 1, #mmGpsLinePool do mmGpsLinePool[i]:Hide() end
end

-- Exact analytical segment-vs-circle clipper (WoW Line widgets do not respect MaskTexture!)
local function ClipSegmentToCircle(x1, y1, x2, y2, r)
    local r2 = r * r
    local d1 = x1 * x1 + y1 * y1
    local d2 = x2 * x2 + y2 * y2
    if d1 <= r2 and d2 <= r2 then
        return x1, y1, x2, y2
    end
    local dx = x2 - x1
    local dy = y2 - y1
    local a = dx * dx + dy * dy
    if a < 1e-6 then return nil end
    local b = 2 * (x1 * dx + y1 * dy)
    local c = d1 - r2
    local disc = b * b - 4 * a * c
    if disc < 0 then return nil end
    local sqrtD = math.sqrt(disc)
    local t1 = (-b - sqrtD) / (2 * a)
    local t2 = (-b + sqrtD) / (2 * a)
    if t2 < 0 or t1 > 1 then return nil end
    local s1 = math.max(0, t1)
    local s2 = math.min(1, t2)
    if s2 <= s1 then return nil end
    return x1 + dx * s1, y1 + dy * s1, x1 + dx * s2, y1 + dy * s2
end

local function ProjectToMinimap(playerPos, wx, wy, scaleX, scaleY, sinF, cosF)
    -- WoW world space: +X is North, +Y is West. Minimap UI: +x is East (Right), +y is North (Up).
    local dNorth = wx - playerPos.worldX
    local dEast  = playerPos.worldY - wy
    local rx = dEast * cosF - dNorth * sinF
    local ry = dEast * sinF + dNorth * cosF
    return rx * scaleX, ry * scaleY
end

-- Hoisted minimap GPS polyline renderer (zero per-tick closure allocations!)
local function DrawMMGpsPolyline(poly, styleKind, playerPos, scaleX, scaleY, sinF, cosF, clipR, baseR, baseG, baseB, baseA, bgAlpha, mgIdx)
    local isBranch = (styleKind == "BRANCH")
    local isEscort = (styleKind == "ESCORT")
    local isGuide  = (styleKind == "GUIDE")
    local thick = isBranch and 3.3 or (isEscort and 4.2 or 4.4)
    local bgThick = isBranch and 4.8 or 6.4
    local bA = isBranch and (bgAlpha * 0.45) or bgAlpha
    local lA = isBranch and (baseA * 0.56) or baseA
    for p = 1, #poly - 1 do
        if mgIdx < 400 then
            local p1, p2 = poly[p], poly[p + 1]
            local x1, y1 = ProjectToMinimap(playerPos, p1.x, p1.y, scaleX, scaleY, sinF, cosF)
            local x2, y2 = ProjectToMinimap(playerPos, p2.x, p2.y, scaleX, scaleY, sinF, cosF)
            local cx1, cy1, cx2, cy2 = ClipSegmentToCircle(x1, y1, x2, y2, clipR)
            if cx1 then
                local sdx, sdy = cx2 - cx1, cy2 - cy1
                local slen = math.sqrt(sdx * sdx + sdy * sdy)
                if slen >= 1.2 then
                    local ox, oy = (sdx / slen) * 0.85, (sdy / slen) * 0.85
                    if p > 1 then
                        cx1, cy1 = cx1 - ox, cy1 - oy
                    end
                    cx2, cy2 = cx2 + ox, cy2 + oy
                    local segDanger = (not isEscort and not isGuide) and math.max(p1.danger or 0, p2.danger or 0) or 0
                    local isHazard = (segDanger >= 1)
                    local gr, gg, gb
                    if isHazard then
                        if segDanger >= 2 then
                            gr, gg, gb = 1.00, 0.22, 0.20
                        else
                            gr, gg, gb = 1.00, 0.56, 0.14
                        end
                    elseif isEscort then
                        gr, gg, gb = 1.00, 0.66, 0.16
                    elseif isGuide then
                        gr, gg, gb = 0.96, 0.42, 1.00
                    else
                        local segLk = p2.locKind or p1.locKind
                        local segLb = ((p1.locBlend or 0.0) + (p2.locBlend or 0.0)) * 0.5
                        gr, gg, gb = BlendGpsLocationColor(baseR, baseG, baseB, segLk, segLb)
                    end
                    mgIdx = mgIdx + 1
                    local bg = AcquireMMGpsBgLine(mgIdx)
                    if isHazard and segDanger >= 2 then
                        bg:SetVertexColor(0.16, 0.02, 0.02, math.min(0.85, bA * 1.25))
                    else
                        bg:SetVertexColor(0.03, 0.06, 0.09, bA)
                    end
                    bg:SetThickness(isHazard and (bgThick * 1.10) or bgThick)
                    bg:SetStartPoint("CENTER", mmOverlay, cx1, cy1)
                    bg:SetEndPoint("CENTER", mmOverlay, cx2, cy2)
                    bg:Show()

                    local line = AcquireMMGpsLine(mgIdx)
                    if isHazard then
                        if not line._isHazard then
                            line:SetTexture(TEX_NAV_HAZARD, "REPEAT", "CLAMP")
                            line._isHazard = true
                        end
                        line:SetTexCoord(0, math.max(1.0, slen / 12.0), 0, 1)
                    else
                        if line._isHazard then
                            line:SetTexture(TEX_NAV_LINE)
                            line:SetTexCoord(0, 1, 0, 1)
                            line._isHazard = false
                        end
                    end
                    line:SetVertexColor(gr, gg, gb, lA)
                    line:SetThickness(isHazard and (thick * 1.12) or thick)
                    line:SetStartPoint("CENTER", mmOverlay, cx1, cy1)
                    line:SetEndPoint("CENTER", mmOverlay, cx2, cy2)
                    line:Show()
                end
            end
        end
    end
    return mgIdx
end

local mmLastX, mmLastY, mmLastFacing, mmLastRadius = nil, nil, nil, nil
local mmLastMapId, mmLastRouteRev, mmLastW, mmIdleTime = nil, -1, nil, 0
local mmForceRedraw = true

local function UpdateMinimap(elapsed)
    local dt = elapsed or 0
    mmElapsed = mmElapsed + dt
    if mmElapsed < 0.08 then return end
    mmIdleTime = mmIdleTime + mmElapsed
    mmElapsed = 0

    local cfg = ns.db and ns.db.map
    if not mmOverlay or not Minimap or not Minimap:IsVisible() or not cfg or not cfg.enabled or not cfg.showMinimap then
        mmForceRedraw = true
        HideAllMinimapElements()
        return
    end

    local playerPos = ns.QuestData and ns.QuestData.GetPlayerPosition() or nil
    if not playerPos or not playerPos.worldX or not playerPos.worldY or ns.QuestData.IsInInstanceMap() then
        mmForceRedraw = true
        HideAllMinimapElements()
        return
    end

    local halfW = (Minimap:GetWidth() or 140) * 0.5
    local halfH = (Minimap:GetHeight() or 140) * 0.5
    local radiusYds = nil
    if C_Minimap and type(C_Minimap.GetViewRadius) == "function" then
        local okR, vr = pcall(C_Minimap.GetViewRadius)
        if okR and type(vr) == "number" and not ns.IsSecret(vr) and vr > 5 then
            radiusYds = vr
        end
    end
    if not radiusYds then
        local zoom = (type(Minimap.GetZoom) == "function") and ns.SafeNumber(Minimap:GetZoom(), 0) or 0
        local isIndoor = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
        radiusYds = (isIndoor and MINIMAP_RADII_INDOOR[zoom]) or MINIMAP_RADII_OUTDOOR[zoom] or 166.67
    end

    local rotate = false
    if C_CVar and type(C_CVar.GetCVarBool) == "function" then
        local ok, v = pcall(C_CVar.GetCVarBool, "rotateMinimap")
        rotate = ok and v == true
    end
    local facing = 0
    if rotate and type(GetPlayerFacing) == "function" then
        local ok, f = pcall(GetPlayerFacing)
        if ok and type(f) == "number" and not ns.IsSecret(f) then
            facing = f
        end
    end

    -- Idle fast-skip: when standing still with unchanged map/zoom/route/facing, skip full minimap redraw!
    local curRouteRev = (ns.NavRouter and ns.NavRouter.GetRouteRevision) and ns.NavRouter.GetRouteRevision() or -1
    if not mmForceRedraw and mmIdleTime < 0.65
        and mmLastMapId == playerPos.uiMapId
        and mmLastRouteRev == curRouteRev
        and mmLastRadius == radiusYds
        and mmLastW == halfW
        and mmLastX and math.abs(playerPos.worldX - mmLastX) < 0.35
        and mmLastY and math.abs(playerPos.worldY - mmLastY) < 0.35
        and (not rotate or (mmLastFacing and math.abs(facing - mmLastFacing) < 0.012)) then
        return
    end
    mmForceRedraw = false
    mmIdleTime = 0
    mmLastX, mmLastY, mmLastFacing, mmLastRadius = playerPos.worldX, playerPos.worldY, facing, radiusYds
    mmLastMapId, mmLastRouteRev, mmLastW = playerPos.uiMapId, curRouteRev, halfW

    local scaleX = halfW / radiusYds
    local scaleY = halfH / radiusYds
    local sinF, cosF = math.sin(facing), math.cos(facing)

    local feat = BuildMapFeatures(playerPos.uiMapId)
    local iconScale = ns.ClampScale(cfg.iconScale or 1.0)
    local edgeLimit = math.min(halfW, halfH) * 0.90

    -- 1) Minimap Organic Drawn-Out Quest Area Clouds (circular-masked!)
    local aIdx = 0
    local cullDist = halfW * 1.95
    if cfg.showAreas then
        for i = 1, #feat.areas do
            local ar = feat.areas[i]
            if aIdx < 80 and ar.cont == playerPos.continentId and ar.wx and ar.wy then
                local mx, my = ProjectToMinimap(playerPos, ar.wx, ar.wy, scaleX, scaleY, sinF, cosF)
                local radPx = ns.Clamp((ar.radiusYds or 50) * scaleX, 18, halfW * 1.45)
                if math.abs(mx) <= (cullDist + radPx) and math.abs(my) <= (cullDist + radPx) then
                    aIdx = aIdx + 1
                    local tex = AcquireMMArea(aIdx)
                    local alpha = ar.isParty and 0.36 or (ar.isPinned and 0.34 or 0.24)
                    tex:SetSize(radPx * 2.0, radPx * 2.0)
                    tex:SetVertexColor(ar.r or 0.30, ar.g or 0.85, ar.b or 1.0, alpha)
                    tex:ClearAllPoints()
                    tex:SetPoint("CENTER", mmOverlay, "CENTER", mx, my)
                    tex:Show()
                end
            end
        end
    end
    for i = aIdx + 1, #mmAreaPool do mmAreaPool[i]:Hide() end

    -- 1b) Minimap Exact Mob & Object Spawn Dots from QuestieDB
    local sIdx = 0
    if feat.spawns and #feat.spawns > 0 then
        local spSz = math.max(7, 8.5 * iconScale)
        for i = 1, #feat.spawns do
            local sp = feat.spawns[i]
            if sIdx < 140 and sp.cont == playerPos.continentId and sp.wx and sp.wy then
                local mx, my = ProjectToMinimap(playerPos, sp.wx, sp.wy, scaleX, scaleY, sinF, cosF)
                if math.sqrt(mx * mx + my * my) <= (halfW * 0.94) then
                    sIdx = sIdx + 1
                    local tex = AcquireMMSpawn(sIdx)
                    local sz = sp.isPinned and (spSz * 1.15) or spSz
                    tex:SetSize(sz, sz)
                    tex:SetTexture(sp.spawnType == "object" and TEX_SPAWN_OBJ or TEX_SPAWN)
                    tex:SetVertexColor(sp.r or 0.35, sp.g or 0.88, sp.b or 1.0, sp.isPinned and 0.98 or 0.90)
                    tex:ClearAllPoints()
                    tex:SetPoint("CENTER", mmOverlay, "CENTER", mx, my)
                    tex:Show()
                end
            end
        end
    end
    for i = sIdx + 1, #mmSpawnPool do mmSpawnPool[i]:Hide() end

    -- 2) Minimap Quest NPC Patrol Paths (mathematically clipped to circular minimap rim!)
    local lIdx = 0
    if cfg.showPatrols then
        local clipR = math.min(halfW, halfH) * 0.94
        for i = 1, #feat.patrols do
            local pat = feat.patrols[i]
            local pts = pat.points
            local r, g, b, a
            if pat.isPinned then
                r, g, b, a = 0.31, 0.92, 1.0, 0.85
            elseif pat.hostile then
                r, g, b, a = 1.0, 0.42, 0.36, 0.75
            else
                r, g, b, a = 1.0, 0.83, 0.28, 0.75
            end
            for p = 1, #pts - 1 do
                local p1, p2 = pts[p], pts[p + 1]
                if lIdx < 120 and p1.cont == playerPos.continentId and p2.cont == playerPos.continentId and p1.wx and p2.wx then
                    local x1, y1 = ProjectToMinimap(playerPos, p1.wx, p1.wy, scaleX, scaleY, sinF, cosF)
                    local x2, y2 = ProjectToMinimap(playerPos, p2.wx, p2.wy, scaleX, scaleY, sinF, cosF)
                    local cx1, cy1, cx2, cy2 = ClipSegmentToCircle(x1, y1, x2, y2, clipR)
                    if cx1 then
                        lIdx = lIdx + 1
                        local line = AcquireMMLine(lIdx)
                        line:SetColorTexture(r, g, b, a)
                        line:SetThickness(1.8)
                        line:SetStartPoint("CENTER", mmOverlay, cx1, cy1)
                        line:SetEndPoint("CENTER", mmOverlay, cx2, cy2)
                        line:Show()
                    end
                end
            end
        end
    end

    for i = lIdx + 1, #mmLinePool do mmLinePool[i]:Hide() end

    -- 2b) Active Anti-Aliased GPS Navigation Ribbon on Minimap (mathematically clipped inside circular rim!)
    local mgIdx = 0
    if ns.NavRouter and ns.NavRouter.GetMinimapPolyline and (not (ns.db and ns.db.gps and ns.db.gps.showMinimapLine == false)) then
        local gpsPts, _, _, _, gpsMode, branchPolys = ns.NavRouter.GetMinimapPolyline(playerPos)
        if gpsPts and #gpsPts >= 2 then
            local clipR = math.min(halfW, halfH) * 0.94
            local lineAlpha = ns.Clamp((ns.db and ns.db.gps and ns.db.gps.lineAlpha) or 0.70, 0.20, 1.00)
            local bgAlpha = 0.54 * lineAlpha * lineAlpha
            local baseR, baseG, baseB, baseA
            if gpsMode == "FAST" then
                baseR, baseG, baseB, baseA = 1.00, 0.86, 0.20, 0.96 * lineAlpha
            else
                baseR, baseG, baseB, baseA = 0.08, 0.98, 0.68, 0.96 * lineAlpha
            end

            -- Draw softer alternate spawn-area branches, escort trails, and curated quest guides cleanly!
            if branchPolys then
                for bi = 1, #branchPolys do
                    local bp = branchPolys[bi]
                    if bp and bp.points then
                        mgIdx = DrawMMGpsPolyline(bp.points, bp.kind or "BRANCH", playerPos, scaleX, scaleY, sinF, cosF, clipR, baseR, baseG, baseB, baseA, bgAlpha, mgIdx)
                    end
                end
            end
            mgIdx = DrawMMGpsPolyline(gpsPts, "PRIMARY", playerPos, scaleX, scaleY, sinF, cosF, clipR, baseR, baseG, baseB, baseA, bgAlpha, mgIdx)
        end
    end
    for i = mgIdx + 1, #mmGpsBgLinePool do mmGpsBgLinePool[i]:Hide() end
    for i = mgIdx + 1, #mmGpsLinePool do mmGpsLinePool[i]:Hide() end

    -- 3) Minimap Pins (Pinned target clamps cleanly to circular rim when far; hides redundant 'O' once inside exact spawn cloud!)
    local pIdx = 0
    local pinSz = math.max(11, 14 * iconScale)
    for i = 1, #feat.pins do
        local pd = feat.pins[i]
        if pIdx < 40 and pd.cont == playerPos.continentId and pd.wx and pd.wy then
            local mx, my = ProjectToMinimap(playerPos, pd.wx, pd.wy, scaleX, scaleY, sinF, cosF)
            local distPx = math.sqrt(mx * mx + my * my)
            local show
            if pd.minimapEdgeOnly then
                show = pd.isPinned and (distPx > edgeLimit)
            else
                show = (distPx <= edgeLimit) or pd.isPinned
            end
            if show then
                if distPx > edgeLimit and distPx > 0.001 then
                    local k = edgeLimit / distPx
                    mx, my = mx * k, my * k
                end
                pIdx = pIdx + 1
                local btn = AcquireMMPin(pIdx)
                btn._data = pd
                local sz = pd.isPinned and (pinSz * 1.2) or pinSz
                btn:SetSize(sz, sz)
                if btn.disc then btn.disc:SetSize(sz + 4, sz + 4) end
                btn.tex:SetTexture(GetPinTexture(pd.kind))
                if btn.badge then
                    local bType = pd.loc and pd.loc.badgeType
                    if bType == "DUNGEON" or bType == "PVP" or bType == "CAVE" then
                        local bSz = ns.Clamp(math.floor(sz * 0.58 + 0.5), 8, 12)
                        btn.badge:SetSize(bSz, bSz)
                        btn.badge:SetTexture(bType == "DUNGEON" and TEX_BADGE_DUNGEON or (bType == "PVP" and TEX_BADGE_PVP or TEX_BADGE_CAVE))
                        btn.badge:Show()
                    else
                        btn.badge:Hide()
                    end
                end
                if btn.floorFS then
                    local fRel = (ns.NavRouter and ns.NavRouter.GetTargetFloorRelation)
                        and ns.NavRouter.GetTargetFloorRelation(playerPos, pd.uiMapId, pd.x, pd.y, pd.questId, pd.kind) or nil
                    if fRel then
                        btn.floorFS:SetText((fRel.dir == "UP") and "|cff00ff96▲|r" or "|cffffb84d▼|r")
                        btn.floorFS:Show()
                    else
                        btn.floorFS:Hide()
                    end
                end
                if pd.isPinned then
                    btn.halo:SetSize(sz * 1.5, sz * 1.5)
                    btn.halo:Show()
                    btn:SetFrameLevel(mmOverlay:GetFrameLevel() + 10)
                else
                    btn.halo:Hide()
                    btn:SetFrameLevel(mmOverlay:GetFrameLevel() + (pd.kind == "TURNIN" and 6 or 4))
                end
                -- Questie-style near-player fade: crisp 100% alpha at distance, smoothly fades near player arrow (< 22 yd)
                local distYds = (scaleX and scaleX > 0) and (distPx / scaleX) or 999
                if distYds < 22 and not btn:IsMouseOver() then
                    btn:SetAlpha(ns.Clamp(0.22 + (distYds / 22.0) * 0.78, 0.22, 1.0))
                else
                    btn:SetAlpha(1.0)
                end
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", mmOverlay, "CENTER", mx, my)
                btn:Show()
            end
        end
    end
    for i = pIdx + 1, #mmPinPool do mmPinPool[i]:Hide() end
end

local function InitMinimapOverlay()
    if mmOverlay or not Minimap then return end

    local ov = CreateFrame("Frame", "QuestPadMinimapOverlay", Minimap)
    ov:SetAllPoints(Minimap)
    ov:SetFrameLevel((Minimap.GetFrameLevel and Minimap:GetFrameLevel() or 5) + 8)
    ov:EnableMouse(false)

    mmMask = ov:CreateMaskTexture()
    mmMask:SetAllPoints(ov)
    local hasAtlas = C_Texture and type(C_Texture.GetAtlasInfo) == "function"
        and C_Texture.GetAtlasInfo("ui-hud-minimap-frame-generic-mask") ~= nil
    if hasAtlas then
        pcall(mmMask.SetAtlas, mmMask, "ui-hud-minimap-frame-generic-mask", false, nil, nil, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    else
        pcall(mmMask.SetTexture, mmMask, "Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    end

    ov:SetScript("OnUpdate", function(_, elapsed)
        UpdateMinimap(elapsed)
    end)

    mmOverlay = ov
end

--------------------------------------------------------------------------------
-- Public Refresh & Lifecycle
--------------------------------------------------------------------------------
function MapOverlay.RefreshAll()
    wmLastRouteRev = -1
    wmDirty = true
    mmForceRedraw = true
    if WorldMapFrame and WorldMapFrame:IsShown() then
        RefreshWorldMap()
    end
    mmElapsed = 10
end

function MapOverlay.GetPoolStats()
    return {
        wmPins = #wmPinPool,
        wmGpsLines = #wmGpsLinePool,
        mmPins = #mmPinPool,
        mmAreas = #mmAreaPool,
        mmSpawns = #mmSpawnPool,
        mmGpsLines = #mmGpsLinePool,
    }
end

function MapOverlay.ApplySettings()
    MapOverlay.InvalidateCache()
    MapOverlay.ApplyBlizzardIconReplacement()
    MapOverlay.RefreshAll()
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    InitWorldMapOverlay()
    InitMinimapOverlay()
    MapOverlay.ApplySettings()
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(2.5, function()
            MapOverlay.ApplySettings()
        end)
    end
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if pendingCVarApply then
        pendingCVarApply = false
        pendingMinimapApply = false
        MapOverlay.ApplyBlizzardIconReplacement()
    elseif pendingMinimapApply then
        pendingMinimapApply = false
        ApplyBlizzardMinimapIcons(false)
    end
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    MapOverlay.InvalidateCache()
    ApplyBlizzardMinimapIcons(false)
    wmDirty = true
    mmElapsed = 10
end)

ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    ApplyBlizzardMinimapIcons(true)
    mmElapsed = 10
end)

--------------------------------------------------------------------------------
-- Flight Master Map (TaxiFrame / FlightMapFrame) Recommended Flight Highlight
--------------------------------------------------------------------------------
local taxiMarker = nil
local taxiPulseT = 0

local function EnsureTaxiMarker(parentFrame)
    if not parentFrame then return nil end
    if not taxiMarker then
        local m = CreateFrame("Frame", "QuestPadTaxiHighlight", parentFrame)
        m:SetSize(44, 44)
        m:EnableMouse(false)

        local ring = m:CreateTexture(nil, "OVERLAY", nil, 6)
        ring:SetTexture(TEX_PINNED)
        ring:SetPoint("CENTER", m, "CENTER", 0, 0)
        ring:SetSize(36, 36)
        m.ring = ring

        local outer = m:CreateTexture(nil, "OVERLAY", nil, 5)
        outer:SetTexture(TEX_PINNED)
        outer:SetPoint("CENTER", m, "CENTER", 0, 0)
        outer:SetSize(46, 46)
        m.outer = outer

        local pill = CreateFrame("Frame", nil, m, "BackdropTemplate")
        pill:SetHeight(18)
        pill:EnableMouse(false)
        ns.ApplyBackdropStyle(pill, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.07, 0.11, 0.94, 0.08, 0.98, 0.68, 0.95)
        local lbl = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("CENTER", pill, "CENTER", 0, 0)
        pill.lbl = lbl
        m.pill = pill

        m:SetScript("OnUpdate", function(self, elapsed)
            taxiPulseT = taxiPulseT + (elapsed or 0) * 4.5
            local s = 0.5 + 0.5 * math.sin(taxiPulseT)
            local rSz = 32 + s * 6
            self.ring:SetSize(rSz, rSz)
            self.outer:SetSize(42 + s * 10, 42 + s * 10)
            self.outer:SetAlpha(0.55 - s * 0.30)
        end)
        m:Hide()
        taxiMarker = m
    end
    if taxiMarker:GetParent() ~= parentFrame then
        taxiMarker:SetParent(parentFrame)
    end
    taxiMarker:SetFrameStrata(parentFrame:GetFrameStrata() or "HIGH")
    taxiMarker:SetFrameLevel((parentFrame:GetFrameLevel() or 20) + 40)
    return taxiMarker
end

local function HideTaxiHighlight()
    if taxiMarker then taxiMarker:Hide() end
end

local function UpdateTaxiFlightHighlight()
    if not (ns.NavRouter and ns.NavRouter.GetRecommendedFlightDestination) then
        HideTaxiHighlight()
        return
    end
    local rec = ns.NavRouter.GetRecommendedFlightDestination()
    if not rec or not rec.normToName or rec.normToName == "" then
        HideTaxiHighlight()
        return
    end

    local isFast = (rec.mode == "FAST")
    local r, g, b = isFast and 1.00 or 0.08, isFast and 0.86 or 0.98, isFast and 0.20 or 0.68
    local hex = isFast and "|cffffd100" or "|cff00ff96"
    local pillText = string.format("%s%s|r |cffc8d6e5(%s)|r", hex, ns.L["GPS: Fly Here"], rec.etaText or "")
    local locTaxiInfo = (rec.toTaxi and ns.NavRouter.GetLocalizedTaxiInfo) and ns.NavRouter.GetLocalizedTaxiInfo(rec.toTaxi) or nil
    local locNormName = (locTaxiInfo and locTaxiInfo.norm and locTaxiInfo.norm ~= "") and locTaxiInfo.norm or nil

    local function PlaceMarker(parentFrame, anchorObj, offX, offY, flipBelow)
        local m = EnsureTaxiMarker(parentFrame)
        if not m then return end
        m:ClearAllPoints()
        if anchorObj then
            m:SetPoint("CENTER", anchorObj, "CENTER", offX or 0, offY or 0)
        else
            m:SetPoint("BOTTOMLEFT", parentFrame, "BOTTOMLEFT", offX or 0, offY or 0)
        end
        m.ring:SetVertexColor(r, g, b, 1.0)
        m.outer:SetVertexColor(r, g, b, 0.45)
        ns.ApplyBackdropStyle(m.pill, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.07, 0.11, 0.94, r, g, b, 0.95)
        m.pill.lbl:SetText(pillText)
        local textW = (m.pill.lbl.GetStringWidth and m.pill.lbl:GetStringWidth()) or 110
        m.pill:SetWidth(math.max(96, math.floor(textW + 14)))
        m.pill:ClearAllPoints()
        if flipBelow then
            m.pill:SetPoint("TOP", m, "BOTTOM", 0, 2)
        else
            m.pill:SetPoint("BOTTOM", m, "TOP", 0, -2)
        end
        m:Show()
    end

    -- 1) Classic / WoW: Forever TaxiFrame (TaxiButton1..N on TaxiRouteMap)
    local taxiFrame = _G["TaxiFrame"]
    if taxiFrame and taxiFrame:IsShown() and type(NumTaxiNodes) == "function" and type(TaxiNodeName) == "function" then
        local mapTex = _G["TaxiRouteMap"] or taxiFrame
        local okN, num = pcall(NumTaxiNodes)
        num = okN and ns.SafeNumber(num, 0) or 0
        for i = 1, num do
            local okT, nType = pcall(TaxiNodeGetType, i)
            local tStr = okT and ns.SafeString(nType, "NONE") or "NONE"
            if tStr == "REACHABLE" then
                local okName, rawName = pcall(TaxiNodeName, i)
                local nm = okName and ns.NavRouter.NormTaxiName(ns.SafeString(rawName, "")) or ""
                if nm ~= "" and (nm == rec.normToName or (locNormName and nm == locNormName)) then
                    local btn = _G["TaxiButton" .. i]
                    local flipBelow = false
                    if type(TaxiNodePosition) == "function" then
                        local okP, _, ny = pcall(TaxiNodePosition, i)
                        if okP and type(ny) == "number" and ny > 0.82 then flipBelow = true end
                    end
                    if btn and btn:IsShown() then
                        PlaceMarker(taxiFrame, btn, 0, 0, flipBelow)
                        return
                    elseif type(TaxiNodePosition) == "function" and mapTex then
                        local okP, nx, ny = pcall(TaxiNodePosition, i)
                        if okP and type(nx) == "number" and type(ny) == "number" then
                            local mw = mapTex:GetWidth() or 316
                            local mh = mapTex:GetHeight() or 352
                            PlaceMarker(taxiFrame, nil, nx * mw, ny * mh, ny > 0.82)
                            return
                        end
                    end
                end
            end
        end
    end

    -- 2) Modern FlightMapFrame fallback (if client uses FlightMapFrame)
    local fmf = _G["FlightMapFrame"]
    if fmf and fmf:IsShown() and type(fmf.EnumeratePinsByTemplate) == "function" then
        local canvas = (type(fmf.GetCanvas) == "function") and fmf:GetCanvas() or fmf
        local okE, iter, state, init = pcall(fmf.EnumeratePinsByTemplate, fmf, "FlightMap_FlightPointPinTemplate")
        if okE and type(iter) == "function" then
            local matchedPin = nil
            pcall(function()
                for pin in iter, state, init do
                    local nd = pin and pin.taxiNodeData
                    if type(nd) == "table" then
                        local nid = ns.SafeNumber(nd.nodeID, nil)
                        local nm = ns.NavRouter.NormTaxiName(ns.SafeString(nd.name, ""))
                        if (rec.toTaxi and nid == rec.toTaxi) or (nm ~= "" and nm == rec.normToName) then
                            matchedPin = pin
                            break
                        end
                    end
                end
            end)
            if matchedPin then
                PlaceMarker(canvas, matchedPin, 0, 0, false)
                return
            end
        end
    end

    HideTaxiHighlight()
end

ns.RegisterEvent("TAXIMAP_OPENED", function()
    UpdateTaxiFlightHighlight()
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.08, UpdateTaxiFlightHighlight)
    end
end)

ns.RegisterEvent("TAXIMAP_CLOSED", function()
    HideTaxiHighlight()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    MapOverlay.InvalidateCache()
    wmDirty = true
    mmElapsed = 10
end)
