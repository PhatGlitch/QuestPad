local _, ns = ...

local DungeonMap = {}
ns.DungeonMap = DungeonMap

--------------------------------------------------------------------------------
-- Constants & Visual Assets
--------------------------------------------------------------------------------
local ICON_BASE         = "Interface\\AddOns\\QuestPad\\Icons\\"
local TEX_BADGE_DUNGEON = ICON_BASE .. "map_badge_dungeon.tga"
local TEX_AVAIL         = ICON_BASE .. "map_available.tga"
local TEX_TURNIN        = ICON_BASE .. "map_turnin.tga"
local TEX_OBJ           = ICON_BASE .. "map_objective.tga"
local TEX_RING          = ICON_BASE .. "map_pinned.tga"
local TEX_SKULL         = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local TEX_DOT           = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local FRAME_W         = 964
local FRAME_H         = 566
local MAP_W           = 612   -- Exact 1002:668 (3:2) aspect ratio
local MAP_H           = 408
local COMPACT_FRAME_W = 476
local COMPACT_FRAME_H = 382
local COMPACT_MAP_W   = 456   -- Exact 3:2 aspect ratio for floating overlay HUD
local COMPACT_MAP_H   = 304
local SIDEBAR_W       = 318

local curMapW = MAP_W
local curMapH = MAP_H

local mainFrame = nil
local worldMapBtn = nil
local worldMapHooked = false
local r3Latched = false
local chordLatched = false
local currentDungeon = nil
local currentFloor = 1
local currentSnap = nil
local highlightBossIdx = nil
local highlightToken = 0
local RenderFloorPins

local function ScheduleClearBossHighlight(duration)
    highlightToken = highlightToken + 1
    local tok = highlightToken
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(duration or 3.0, function()
            if tok == highlightToken and highlightBossIdx ~= nil then
                highlightBossIdx = nil
                if mainFrame and mainFrame:IsShown() and mainFrame.mapFrame then
                    RenderFloorPins(mainFrame.mapFrame, currentSnap)
                end
            end
        end)
    end
end
local selectedRowIdx = 1
local sidebarMode = "QUESTS" -- "QUESTS" or "LOOT"
local lootBossFilterIdx = nil
local itemInfoRefreshPending = false
local sidebarRows = {}
local floorTabs = {}
local mapTiles = {}
local pieceTiles = {}
local pinPool = {}
local pinUsed = 0
local autoOpenedForMap = false
local lastAutoOpenedInst = 0

local function IsCompactOverlay()
    return (ns.db and ns.db.map and ns.db.map.dungeonMapCompact == true) and true or false
end

local function GetSavedAlpha()
    local a = (ns.db and ns.db.map and tonumber(ns.db.map.dungeonMapAlpha)) or 0.95
    return ns.Clamp(a, 0.25, 1.0)
end

local function ApplyDungeonMapAlpha()
    if not mainFrame then return end
    local a = GetSavedAlpha()
    mainFrame:SetAlpha(a)
    if mainFrame.alphaLbl then
        mainFrame.alphaLbl:SetText(string.format("%d%%", math.floor(a * 100 + 0.5)))
    end
end

local function RestoreSavedPosition(f)
    if not f then return end
    f:ClearAllPoints()
    local m = ns.db and ns.db.map
    if m and type(m.dungeonMapPoint) == "string" and type(m.dungeonMapX) == "number" and m.dungeonMapX == m.dungeonMapX
        and type(m.dungeonMapY) == "number" and m.dungeonMapY == m.dungeonMapY then
        local pt = ns.SafePoint(m.dungeonMapPoint, "CENTER")
        local relPt = ns.SafePoint(m.dungeonMapRelPoint, pt)
        f:SetPoint(pt, UIParent, relPt, ns.SafeNumber(m.dungeonMapX, 0), ns.SafeNumber(m.dungeonMapY, 12))
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 12)
    end
end

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local function IsAutoDungeonEnabled()
    return not (ns.db and ns.db.map and ns.db.map.autoDungeonMap == false)
end

local function PickBestDefaultDungeon()
    local DD = ns.DungeonData
    if not DD then return nil end

    -- 1) If physically inside a supported Classic / WoW: Forever dungeon/raid, always open that one!
    local cur = DD.GetCurrentInstanceDungeon()
    if cur then return cur end

    -- 2) If currently pinned Compass target belongs to a dungeon, open that dungeon!
    if ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetCompassTarget then
        local pPos = ns.QuestData.GetPlayerPosition()
        local target = pPos and ns.QuestData.GetCompassTarget(pPos) or nil
        if target and target.questId and target.questId > 0 then
            local d = DD.GetDungeonForQuest(target.questId)
            if d then return d end
        end
        -- 3) If standing right outside a dungeon entrance (e.g. Old Ironforge -> Hall of Thanes!), open that dungeon!
        if pPos and pPos.uiMapId and pPos.x and pPos.y then
            local list = DD.GetAll()
            local bestNear, bestD2 = nil, 0.015 -- ~12% map distance
            for i = 1, #list do
                local d = list[i]
                if d.entrance and d.entrance.uiMapId == pPos.uiMapId and d.entrance.x and d.entrance.y then
                    local dx = pPos.x - (d.entrance.x / 100.0)
                    local dy = pPos.y - (d.entrance.y / 100.0)
                    local d2 = dx * dx + dy * dy
                    if d2 < bestD2 then
                        bestD2 = d2
                        bestNear = d
                    end
                end
            end
            if bestNear then return bestNear end
        end
    end

    -- 4) If player has active quests in any dungeon, pick the one with the most active quests
    local list = DD.GetAll()
    local bestD, bestCount = nil, 0
    for i = 1, #list do
        local d = list[i]
        local snap = DD.BuildDungeonSnapshot(d, { skipAvailable = true })
        local cnt = #(snap.active or {}) + #(snap.turnins or {})
        if cnt > bestCount then
            bestCount = cnt
            bestD = d
        end
    end
    if bestD then return bestD end

    -- 3) Otherwise pick closest dungeon to player's level
    local lv = (type(UnitLevel) == "function") and ns.SafeNumber(UnitLevel("player"), 25) or 25
    local closestD, closestDist = list[1], 999
    for i = 1, #list do
        local d = list[i]
        local mid = ((d.minLv or 20) + (d.maxLv or 20)) * 0.5
        local dist = math.abs(mid - lv)
        if dist < closestDist then
            closestDist = dist
            closestD = d
        end
    end
    return closestD
end

local function SetDungeonAndFloor(dungeon, floorIdx, pulseBossIdx)
    if not dungeon then return end
    local changedDungeon = (not currentDungeon) or (currentDungeon.id ~= dungeon.id)
    currentDungeon = dungeon
    if changedDungeon then
        lootBossFilterIdx = nil
    end
    local maxF = #(dungeon.floors or {})
    if maxF < 1 then maxF = 1 end
    currentFloor = ns.Clamp(floorIdx or 1, 1, maxF)
    highlightBossIdx = pulseBossIdx
    if pulseBossIdx then ScheduleClearBossHighlight(3.0) else highlightToken = highlightToken + 1 end
    selectedRowIdx = 1
    DungeonMap.Refresh()
end

local QUALITY_COLORS = {
    [0] = "|cff9d9d9d",
    [1] = "|cffffffff",
    [2] = "|cff1eff00",
    [3] = "|cff0070dd",
    [4] = "|cffa335ee",
    [5] = "|cffff8000",
}

local function ColorItemName(name, quality)
    local hex = QUALITY_COLORS[quality or 1] or "|cffffffff"
    return hex .. (name or "Item") .. "|r"
end

--------------------------------------------------------------------------------
-- Tile Renderer (Blizzard 4x3 = 1024x768 cropped to 1002x668, OR native
-- Forever WMOMinimapTexture / ADT minimap FileDataID pieces!)
--------------------------------------------------------------------------------
local function RenderFloorTiles(mapCanvas, floorData)
    if not floorData then
        for i = 1, #mapTiles do mapTiles[i]:Hide() end
        for i = 1, #pieceTiles do pieceTiles[i]:Hide() end
        return
    end

    -- Mode A: Standard Blizzard 4x3 (12-tile) dungeon map artwork
    if type(floorData.tiles) == "table" and #floorData.tiles > 0 then
        for i = 1, #pieceTiles do pieceTiles[i]:Hide() end
        local sx = curMapW / 1002
        local sy = curMapH / 668
        local idx = 0
        for row = 1, 3 do
            local ph = (row < 3) and 256 or 156
            local tcV = ph / 256
            local yOff = (row - 1) * 256 * sy
            local drawH = ph * sy
            for col = 1, 4 do
                idx = idx + 1
                local pw = (col < 4) and 256 or 234
                local tcU = pw / 256
                local xOff = (col - 1) * 256 * sx
                local drawW = pw * sx

                local tex = mapTiles[idx]
                if not tex then
                    tex = mapCanvas:CreateTexture(nil, "ARTWORK", nil, 0)
                    mapTiles[idx] = tex
                end
                local fid = floorData.tiles[idx]
                if fid then
                    tex:SetTexture(fid)
                    tex:SetTexCoord(0, tcU, 0, tcV)
                    tex:ClearAllPoints()
                    tex:SetSize(drawW + 0.5, drawH + 0.5)
                    tex:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", xOff, -yOff)
                    tex:Show()
                else
                    tex:Hide()
                end
            end
        end
        return
    end

    -- Mode B: Native Blizzard WMOMinimapTexture / ADT Minimap FileDataID pieces (WoW: Forever dungeons!)
    for i = 1, #mapTiles do mapTiles[i]:Hide() end
    local pieces = floorData.pieces
    if type(pieces) == "table" and #pieces > 0 then
        for i = 1, #pieces do
            local p = pieces[i]
            local tex = pieceTiles[i]
            if not tex then
                tex = mapCanvas:CreateTexture(nil, "ARTWORK", nil, 0)
                pieceTiles[i] = tex
            end
            tex:SetTexture(p[1])
            if p[6] then
                -- Exact 90-degree clockwise WMO minimap orientation (yaw = 0)
                tex:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0)
            else
                tex:SetTexCoord(0, 1, 0, 1)
            end
            tex:ClearAllPoints()
            tex:SetSize((p[4] or 0.1) * curMapW + 0.6, (p[5] or 0.1) * curMapH + 0.6)
            tex:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", (p[2] or 0) * curMapW, -(p[3] or 0) * curMapH)
            tex:Show()
        end
        for i = #pieces + 1, #pieceTiles do
            pieceTiles[i]:Hide()
        end
    else
        for i = 1, #pieceTiles do pieceTiles[i]:Hide() end
    end
end

--------------------------------------------------------------------------------
-- Pin Pool & Tooltips (with Live 3D Boss/NPC PreviewCard!)
--------------------------------------------------------------------------------
local function HideAllPins()
    for i = 1, #pinPool do
        pinPool[i]:Hide()
    end
    pinUsed = 0
end

local function AcquirePin(mapCanvas)
    pinUsed = pinUsed + 1
    local p = pinPool[pinUsed]
    if not p then
        p = CreateFrame("Button", nil, mapCanvas)
        p:SetFrameLevel(mapCanvas:GetFrameLevel() + 12)
        p:RegisterForClicks("LeftButtonUp")

        p.glow = p:CreateTexture(nil, "BACKGROUND", nil, 0)
        p.glow:SetTexture(TEX_RING)
        p.glow:SetPoint("CENTER", p, "CENTER", 0, 0)

        p.bg = p:CreateTexture(nil, "BACKGROUND", nil, 1)
        p.bg:SetTexture(TEX_DOT)
        p.bg:SetPoint("CENTER", p, "CENTER", 0, 0)

        p.icon = p:CreateTexture(nil, "ARTWORK", nil, 1)
        p.icon:SetPoint("CENTER", p, "CENTER", 0, 0)

        p.qBadge = p:CreateTexture(nil, "OVERLAY", nil, 2)
        p.qBadge:SetTexture(TEX_OBJ)
        p.qBadge:SetSize(14, 14)
        p.qBadge:SetPoint("TOPRIGHT", p, "TOPRIGHT", 5, 5)
        p.qBadge:Hide()

        p.labelBg = p:CreateTexture(nil, "ARTWORK", nil, 0)
        p.labelBg:SetColorTexture(0.03, 0.05, 0.09, 0.82)
        p.label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        p.label:SetPoint("TOP", p, "BOTTOM", 0, -2)
        p.labelBg:SetPoint("TOPLEFT", p.label, "TOPLEFT", -4, 1)
        p.labelBg:SetPoint("BOTTOMRIGHT", p.label, "BOTTOMRIGHT", 4, -1)

        p:SetScript("OnEnter", function(self)
            local d = self._data
            if not d or not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            if d.kind == "BOSS" then
                local lvTxt = (d.level and d.level > 0) and ("  |cffffd100Lv " .. d.level .. "+|r") or ""
                GameTooltip:AddLine("|cffd2a4ff" .. (d.name or "Boss") .. "|r" .. lvTxt, 1, 1, 1)
            else
                GameTooltip:AddLine("|cff4fd1ff" .. (d.name or "Objective") .. "|r", 1, 1, 1)
            end

            if type(d.quests) == "table" and #d.quests > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff00ff96Active Quest Target:|r", 0, 1, 0.59)
                for qi = 1, #d.quests do
                    local q = d.quests[qi]
                    GameTooltip:AddLine("  |cffffd100[" .. (q.level or "?") .. "] " .. (q.title or "Quest") .. "|r", 1, 0.85, 0.25)
                    if q.objText and q.objText ~= q.title then
                        GameTooltip:AddLine("    • " .. q.objText, 0.86, 0.94, 1.0, true)
                    end
                end
            end

            if d.hint and d.hint ~= "" then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff88d4ffHint:|r " .. d.hint, 0.88, 0.92, 0.98, true)
            end

            -- Boss Loot Preview right inside the pin tooltip (works even in Compact Overlay mode!)
            if d.kind == "BOSS" and currentDungeon and d.bossRef and ns.DungeonData and ns.DungeonData.GetBossLoot then
                local drops = ns.DungeonData.GetBossLoot(currentDungeon, d.bossRef)
                if type(drops) == "table" and #drops > 0 then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(string.format("|cffffd100Notable Drops (%d):|r", #drops), 1, 0.82, 0.25)
                    local maxShow = math.min(#drops, 6)
                    for li = 1, maxShow do
                        local it = drops[li]
                        local pctStr = (type(it.dropPct) == "number" and it.dropPct > 0) and string.format(" |cff8899aa(%.0f%%)|r", it.dropPct) or ""
                        local upStr = it.upgradeBadge and (" " .. it.upgradeBadge) or ""
                        GameTooltip:AddLine("  " .. ColorItemName(ns.Truncate(it.name, 30), it.quality) .. pctStr .. upStr, 1, 1, 1)
                    end
                    if #drops > maxShow then
                        GameTooltip:AddLine(string.format("  |cff7f8fa6+%d more — click boss to view full loot|r", #drops - maxShow), 0.65, 0.72, 0.82)
                    end
                end
            end
            GameTooltip:Show()

            if ns.PreviewCard and ns.PreviewCard.ShowForSpawn and d.npcId and d.npcId > 0 then
                ns.PreviewCard.ShowForSpawn(GameTooltip, {
                    npcId = d.npcId,
                    name = d.name,
                    levelText = d.level and ("Lv " .. d.level .. " Boss") or "Dungeon Boss",
                    badge = (d.quests and #d.quests > 0) and "QUEST BOSS" or "DUNGEON BOSS",
                    badgeColor = (d.quests and #d.quests > 0) and { 0.25, 0.92, 1.0 } or { 0.78, 0.52, 1.0 },
                })
            end
        end)

        p:SetScript("OnClick", function(self)
            local d = self._data
            if d and d.kind == "BOSS" and d.bossIdx then
                ns.PlayClickSound(true)
                highlightBossIdx = d.bossIdx
                ScheduleClearBossHighlight(3.0)
                if not IsCompactOverlay() then
                    sidebarMode = "LOOT"
                    lootBossFilterIdx = d.bossIdx
                end
                DungeonMap.Refresh()
            end
        end)

        p:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
            if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        end)

        pinPool[pinUsed] = p
    end
    return p
end

RenderFloorPins = function(mapCanvas, snap)
    HideAllPins()
    if not snap or not snap.dungeon then return end
    local d = snap.dungeon

    -- 1) Boss Pins on this floor
    for bi = 1, #(d.bosses or {}) do
        local b = d.bosses[bi]
        if (b.floor or 1) == currentFloor then
            local qList = snap.bossQuests and snap.bossQuests[bi] or nil
            local hasQuest = (type(qList) == "table" and #qList > 0)
            local isHighlighted = (highlightBossIdx == bi)
            local pin = AcquirePin(mapCanvas)
            local sz = hasQuest and 26 or 21

            pin:SetSize(sz, sz)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", mapCanvas, "TOPLEFT", (b.x or 0.5) * curMapW, -(b.y or 0.5) * curMapH)

            pin.bg:SetSize(sz, sz)
            if hasQuest or isHighlighted then
                pin.bg:SetVertexColor(0.05, 0.14, 0.22, 0.95)
                pin.glow:SetSize(sz + 14, sz + 14)
                pin.glow:SetVertexColor(0.20, 0.92, 1.00, isHighlighted and 1.0 or 0.85)
                pin.glow:Show()
                pin.qBadge:Show()
            else
                pin.bg:SetVertexColor(0.11, 0.06, 0.18, 0.90)
                pin.glow:SetSize(sz + 6, sz + 6)
                pin.glow:SetVertexColor(0.76, 0.48, 1.00, 0.55)
                pin.glow:Show()
                pin.qBadge:Hide()
            end

            pin.icon:SetTexture(TEX_SKULL)
            pin.icon:SetSize(sz - 6, sz - 6)
            pin.icon:SetVertexColor(1, 1, 1, 1)

            local shortName = ns.Truncate(b.name, 22)
            pin.label:SetText(hasQuest and ("|cff4fd1ff" .. shortName .. "|r") or ("|cffe0d4ff" .. shortName .. "|r"))
            pin.label:Show()
            pin.labelBg:Show()

            pin._data = {
                kind = "BOSS",
                bossIdx = bi,
                bossRef = b,
                name = b.name,
                npcId = b.npcId,
                level = b.level,
                hint = b.hint,
                quests = qList,
            }
            pin:Show()
        end
    end

    -- 2) Curated Quest Objects / Escort / Special POIs on this floor
    for pi = 1, #(d.pois or {}) do
        local poi = d.pois[pi]
        if (poi.floor or 1) == currentFloor then
            local qList = snap.poiQuests and snap.poiQuests[pi] or nil
            local hasQuest = (type(qList) == "table" and #qList > 0)
            local pin = AcquirePin(mapCanvas)
            local sz = hasQuest and 24 or 18

            pin:SetSize(sz, sz)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", mapCanvas, "TOPLEFT", (poi.x or 0.5) * curMapW, -(poi.y or 0.5) * curMapH)

            pin.bg:SetSize(sz, sz)
            pin.bg:SetVertexColor(0.05, 0.08, 0.14, 0.92)
            if hasQuest then
                pin.glow:SetSize(sz + 12, sz + 12)
                pin.glow:SetVertexColor(1.0, 0.84, 0.25, 0.90)
                pin.glow:Show()
            else
                pin.glow:Hide()
            end

            if poi.kind == "QUEST" then
                pin.icon:SetTexture(TEX_AVAIL)
            else
                pin.icon:SetTexture(TEX_OBJ)
            end
            pin.icon:SetSize(sz - 4, sz - 4)
            pin.icon:SetVertexColor(1, 1, 1, 1)
            pin.qBadge:Hide()

            local shortName = ns.Truncate(poi.name, 24)
            pin.label:SetText(hasQuest and ("|cffffd100" .. shortName .. "|r") or ("|cff99b8cc" .. shortName .. "|r"))
            pin.label:Show()
            pin.labelBg:Show()

            pin._data = {
                kind = poi.kind or "OBJECT",
                name = poi.name,
                npcId = poi.npcId,
                hint = poi.hint,
                quests = qList,
            }
            pin:Show()
        end
    end
end

--------------------------------------------------------------------------------
-- Sidebar Builder (Active Quests, Ready Turn-ins, Missing Pickups & Boss Tips)
--------------------------------------------------------------------------------
local function BuildLootSidebarItems(snap)
    local items = {}
    if not snap or not snap.dungeon or not ns.DungeonData then return items end
    local d = snap.dungeon
    local filterBoss = (lootBossFilterIdx and d.bosses) and d.bosses[lootBossFilterIdx] or nil

    if filterBoss then
        items[#items + 1] = {
            kind = "LOOT_CLEAR_FILTER",
            title = "|cff4fd1ff< Show All Boss Loot (" .. d.short .. ")|r",
            sub = "|cff8899aaFiltered to: " .. (filterBoss.name or "Boss") .. "|r",
            badge = "All",
            badgeColor = { 0.31, 0.82, 1.0 },
        }
    end

    local loot = filterBoss and ns.DungeonData.GetBossLoot(d, filterBoss) or ns.DungeonData.GetDungeonLoot(d)
    local upCount = 0
    for i = 1, #loot do
        if loot[i].isUpgrade then upCount = upCount + 1 end
    end

    local hdrTxt = filterBoss
        and string.format("|cffffd100%s LOOT (%d)|r", string.upper(ns.Truncate(filterBoss.name or "BOSS", 18)), #loot)
        or string.format("|cffffd100BOSS LOOT (%d)%s|r", #loot, upCount > 0 and (" • |cff00ff96" .. upCount .. " UP|r") or "")
    items[#items + 1] = { isHeader = true, text = hdrTxt }

    if #loot == 0 then
        items[#items + 1] = { isInfo = true, text = "|cff7f8fa6No loot entries cached yet for this boss.|r" }
        items[#items + 1] = { isInfo = true, text = "|cff6c7c8eClick any Boss pin on the map to filter.|r" }
    else
        for i = 1, #loot do
            local it = loot[i]
            local metaParts = {}
            if it.bossName and it.bossName ~= "" and not filterBoss then
                metaParts[#metaParts + 1] = ns.Truncate(it.bossName, 18)
            end
            if it.slot and it.slot ~= "" then
                metaParts[#metaParts + 1] = it.slot
            end
            if it.subType and it.subType ~= "" and it.subType ~= it.slot then
                metaParts[#metaParts + 1] = it.subType
            end
            if type(it.dropPct) == "number" and it.dropPct > 0 then
                metaParts[#metaParts + 1] = string.format("%.0f%%", it.dropPct)
            end

            local badgeTxt = it.upgradeBadge
            local badgeCol = it.isTank and { 0.30, 0.85, 1.0 } or { 0.0, 1.0, 0.59 }
            if not badgeTxt then
                badgeTxt = (it.iLvl and it.iLvl > 0) and ("i" .. it.iLvl) or ""
                badgeCol = { 0.65, 0.74, 0.86 }
            end

            items[#items + 1] = {
                kind = "LOOT_ITEM",
                itemId = it.itemId,
                link = it.link,
                title = ColorItemName(ns.Truncate(it.name, 30), it.quality),
                sub = "|cff9fb4c8" .. ns.Truncate(table.concat(metaParts, " • "), 44) .. "|r",
                badge = badgeTxt,
                badgeColor = badgeCol,
                raw = it,
            }
        end
    end

    return items
end

local function BuildSidebarItems(snap)
    if sidebarMode == "LOOT" then
        return BuildLootSidebarItems(snap)
    end
    local items = {}
    if not snap or not snap.dungeon then return items end
    local d = snap.dungeon

    -- Section 1: Active Dungeon Quests
    items[#items + 1] = { isHeader = true, text = string.format("|cff4fd1ffACTIVE QUESTS (%d)|r", #snap.active) }
    if #snap.active == 0 then
        items[#items + 1] = { isInfo = true, text = "|cff7f8fa6No active quests in this dungeon.|r" }
    else
        for i = 1, #snap.active do
            local q = snap.active[i]
            local sub = ""
            if q.matchedBosses and #q.matchedBosses > 0 then
                sub = "|cffd2a4ffTarget: " .. table.concat(q.matchedBosses, ", ") .. "|r"
            elseif type(q.objectives) == "table" and q.objectives[1] and q.objectives[1].text then
                sub = "|cffb5c7d9" .. ns.Truncate(q.objectives[1].text, 44) .. "|r"
            else
                sub = "|cff8899aaInside " .. d.name .. "|r"
            end

            -- Find first matched floor & boss for click-to-jump
            local jumpFloor, jumpBoss = nil, nil
            for bi, qList in pairs(snap.bossQuests or {}) do
                for qi = 1, #qList do
                    if qList[qi].questId == q.questId then
                        jumpBoss = bi
                        jumpFloor = (d.bosses[bi] and d.bosses[bi].floor) or 1
                        break
                    end
                end
                if jumpFloor then break end
            end
            if not jumpFloor then
                for pi, qList in pairs(snap.poiQuests or {}) do
                    for qi = 1, #qList do
                        if qList[qi].questId == q.questId then
                            jumpFloor = (d.pois[pi] and d.pois[pi].floor) or 1
                            break
                        end
                    end
                    if jumpFloor then break end
                end
            end

            items[#items + 1] = {
                kind = "ACTIVE",
                questId = q.questId,
                title = string.format("|cffffd100[%d]|r %s", q.level or d.minLv, ns.Truncate(q.title, 30)),
                sub = sub,
                badge = jumpFloor and ("F" .. jumpFloor) or "Active",
                badgeColor = { 0.25, 0.88, 1.0 },
                jumpFloor = jumpFloor,
                jumpBoss = jumpBoss,
                raw = q,
            }
        end
    end

    -- Section 2: Ready Turn-Ins
    if #snap.turnins > 0 then
        items[#items + 1] = { isHeader = true, text = string.format("|cff00ff96READY TO TURN IN (%d)|r", #snap.turnins) }
        for i = 1, #snap.turnins do
            local q = snap.turnins[i]
            local ti = q.turnIn
            local sub = ti and ("Turn in: " .. ti.name .. (ti.zoneName and (" (" .. ti.zoneName .. ")") or "")) or "Ready to turn in"
            items[#items + 1] = {
                kind = "TURNIN",
                questId = q.questId,
                title = string.format("|cff00ff96[?]|r [%d] %s", q.level or d.minLv, ns.Truncate(q.title, 28)),
                sub = "|cff88eebb" .. ns.Truncate(sub, 44) .. "|r",
                badge = "Pin",
                badgeColor = { 0.0, 1.0, 0.59 },
                pinTarget = (ti and ti.uiMapId and ti.x and ti.y) and {
                    title = "[?] " .. q.title,
                    subtext = "Turn in: " .. ti.name .. (ti.zoneName and (" (" .. ti.zoneName .. ")") or ""),
                    uiMapId = ti.uiMapId, x = ns.Clamp(ti.x / 100.0, 0.0, 1.0), y = ns.Clamp(ti.y / 100.0, 0.0, 1.0),
                    kind = "TURNIN", questId = q.questId, npcId = ti.npcId,
                } or nil,
                raw = q,
            }
        end
    end

    -- Section 3: Available (!) Quests You Don't Have Yet
    items[#items + 1] = { isHeader = true, text = string.format("|cffffd100MISSING PICKUPS (%d)|r", #snap.available) }
    if #snap.available == 0 then
        items[#items + 1] = { isInfo = true, text = "|cff7f8fa6You have all available quests for this dungeon!|r" }
    else
        for i = 1, #snap.available do
            local q = snap.available[i]
            local st = q.starter
            local where = (st and st.zoneName) and (" (" .. st.zoneName .. ")") or (st and st.insideDungeon and " (Inside)" or "")
            local sub = (st and st.name) and ("Pickup: " .. st.name .. where) or "Dungeon Quest"
            local xpTxt = (q.xp and q.xp > 0 and ns.QuestData.FormatXP) and ("  |cffc59bff+" .. ns.QuestData.FormatXP(q.xp) .. "|r") or ""
            local lvColor = q.tooHigh and "|cffff6666" or "|cffffd100"
            items[#items + 1] = {
                kind = "AVAILABLE",
                questId = q.questId,
                title = string.format("|cffffd100[!]|r %s[%d]|r %s", lvColor, q.level or d.minLv, ns.Truncate(q.title, 27)),
                sub = "|cffcbd5e1" .. ns.Truncate(sub, 38) .. "|r" .. xpTxt,
                badge = (st and st.uiMapId) and "Pin" or "Inside",
                badgeColor = (st and st.uiMapId) and { 1.0, 0.82, 0.25 } or { 0.72, 0.58, 1.0 },
                pinTarget = (st and st.uiMapId and st.x and st.y) and {
                    title = "[!] " .. q.title,
                    subtext = "Pickup: " .. st.name .. where,
                    uiMapId = st.uiMapId, x = ns.Clamp(st.x / 100.0, 0.0, 1.0), y = ns.Clamp(st.y / 100.0, 0.0, 1.0),
                    kind = "PICKUP", questId = q.questId, npcId = st.npcId,
                } or nil,
                raw = q,
            }
        end
    end

    -- Section 4: Floor Bosses & Tactical Hints
    local floorBosses = {}
    for bi = 1, #(d.bosses or {}) do
        local b = d.bosses[bi]
        if (b.floor or 1) == currentFloor then
            floorBosses[#floorBosses + 1] = { idx = bi, boss = b }
        end
    end
    items[#items + 1] = { isHeader = true, text = string.format("|cffc89bffFLOOR BOSSES & HINTS (%d)|r", #floorBosses) }
    for i = 1, #floorBosses do
        local fb = floorBosses[i]
        local b = fb.boss
        local hasQ = snap.bossQuests and snap.bossQuests[fb.idx] and #snap.bossQuests[fb.idx] > 0
        items[#items + 1] = {
            kind = "BOSS",
            bossIdx = fb.idx,
            npcId = b.npcId,
            title = string.format("%s%s|r |cff8899aa(Lv %d)|r", hasQ and "|cff4fd1ff" or "|cffe2d4ff", ns.Truncate(b.name, 26), b.level or d.maxLv),
            sub = "|cff9fb4c8" .. ns.Truncate(b.hint or "", 46) .. "|r",
            badge = hasQ and "Quest" or "Boss",
            badgeColor = hasQ and { 0.25, 0.92, 1.0 } or { 0.75, 0.52, 1.0 },
            raw = b,
        }
    end

    return items
end

local function ActivateSidebarItem(item)
    if not item or item.isHeader or item.isInfo then return end
    ns.PlayClickSound(true)

    if item.pinTarget and ns.QuestData and ns.QuestData.PinWaypoint then
        ns.QuestData.PinWaypoint(item.pinTarget)
        ns.Print("Pinned to Compass: |cff4fd1ff" .. (item.pinTarget.title or "Dungeon Target") .. "|r")
        return
    end
    if item.kind == "ACTIVE" then
        if item.jumpFloor then
            SetDungeonAndFloor(currentDungeon, item.jumpFloor, item.jumpBoss)
        end
        if item.questId and ns.QuestData and ns.QuestData.PinQuest then
            ns.QuestData.PinQuest(item.questId)
        end
        return
    end
    if item.kind == "LOOT_CLEAR_FILTER" then
        lootBossFilterIdx = nil
        selectedRowIdx = 1
        DungeonMap.Refresh()
        return
    end
    if item.kind == "LOOT_ITEM" and item.link then
        if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() and type(ChatEdit_InsertLink) == "function" then
            pcall(ChatEdit_InsertLink, item.link)
        elseif type(DressUpItemLink) == "function" then
            pcall(DressUpItemLink, item.link)
        end
        return
    end
    if item.kind == "BOSS" and item.bossIdx then
        highlightBossIdx = item.bossIdx
        ScheduleClearBossHighlight(3.0)
        DungeonMap.Refresh()
    end
end

--------------------------------------------------------------------------------
-- Build Main Atlas Frame (Zero-Taint + Gamepad Support)
--------------------------------------------------------------------------------
local function EnsureMainFrame()
    if mainFrame then return mainFrame end

    local f = CreateFrame("Frame", "QuestPadDungeonMapFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    RestoreSavedPosition(f)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(100)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if ns.db and ns.db.map then
            ns.db.map.dungeonMapPoint = ns.SafePoint(pt, "CENTER")
            ns.db.map.dungeonMapRelPoint = ns.SafePoint(relPt, ns.db.map.dungeonMapPoint)
            ns.db.map.dungeonMapX = math.floor(ns.SafeNumber(x, 0) + 0.5)
            ns.db.map.dungeonMapY = math.floor(ns.SafeNumber(y, 12) + 0.5)
        end
    end)
    ns.ApplyBackdropStyle(f, ns.BACKDROP_CLASSIC_FRAME, 0.04, 0.06, 0.10, 0.96, 0.45, 0.35, 0.78, 0.90)
    f:Hide()

    if type(UISpecialFrames) == "table" then
        local found = false
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "QuestPadDungeonMapFrame" then found = true break end
        end
        if not found then
            table.insert(UISpecialFrames, "QuestPadDungeonMapFrame")
        end
    end

    -- Top Header Bar
    local hdr = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)
    hdr:SetHeight(40)
    ns.ApplyBackdropStyle(hdr, ns.BACKDROP_CLASSIC_CARD, 0.07, 0.09, 0.16, 0.95, 0.42, 0.34, 0.72, 0.85)
    f.hdr = hdr

    local badge = hdr:CreateTexture(nil, "ARTWORK")
    badge:SetTexture(TEX_BADGE_DUNGEON)
    badge:SetSize(22, 22)
    badge:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    f.badge = badge

    local prevBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    prevBtn:SetSize(24, 24)
    prevBtn:SetPoint("LEFT", badge, "RIGHT", 6, 0)
    ns.ApplyBackdropStyle(prevBtn, ns.BACKDROP_CLASSIC_CARD, 0.12, 0.15, 0.24, 0.95, 0.45, 0.55, 0.75, 0.8)
    local prevTxt = prevBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    prevTxt:SetPoint("CENTER", 0, 0)
    prevTxt:SetText("<")
    prevBtn:SetScript("OnClick", function()
        local list = ns.DungeonData and ns.DungeonData.GetAll() or {}
        if #list == 0 then return end
        local idx = (currentDungeon and currentDungeon.index or 1) - 1
        if idx < 1 then idx = #list end
        ns.PlayClickSound(true)
        SetDungeonAndFloor(list[idx], 1)
    end)
    f.prevBtn = prevBtn

    local titleFS = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleFS:SetPoint("LEFT", prevBtn, "RIGHT", 8, 5)
    titleFS:SetWidth(240)
    titleFS:SetJustifyH("LEFT")
    ns.ClampFontString(titleFS, true)
    titleFS:SetText(ns.L["Dungeon Atlas"])
    f.titleFS = titleFS

    local subFS = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetPoint("TOPLEFT", titleFS, "BOTTOMLEFT", 0, -1)
    subFS:SetTextColor(0.68, 0.78, 0.90)
    f.subFS = subFS

    local nextBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    nextBtn:SetSize(24, 24)
    nextBtn:SetPoint("LEFT", prevBtn, "RIGHT", 254, 0)
    ns.ApplyBackdropStyle(nextBtn, ns.BACKDROP_CLASSIC_CARD, 0.12, 0.15, 0.24, 0.95, 0.45, 0.55, 0.75, 0.8)
    local nextTxt = nextBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nextTxt:SetPoint("CENTER", 0, 0)
    nextTxt:SetText(">")
    nextBtn:SetScript("OnClick", function()
        local list = ns.DungeonData and ns.DungeonData.GetAll() or {}
        if #list == 0 then return end
        local idx = (currentDungeon and currentDungeon.index or 1) + 1
        if idx > #list then idx = 1 end
        ns.PlayClickSound(true)
        SetDungeonAndFloor(list[idx], 1)
    end)
    f.nextBtn = nextBtn

    local closeBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    closeBtn:SetSize(24, 24)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    ns.ApplyBackdropStyle(closeBtn, ns.BACKDROP_CLASSIC_CARD, 0.24, 0.08, 0.10, 0.95, 0.65, 0.25, 0.28, 0.9)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    closeTxt:SetPoint("CENTER", 0, 0)
    closeTxt:SetText("X")
    closeBtn:SetScript("OnClick", function() DungeonMap.Hide() end)
    f.closeBtn = closeBtn

    local pinEntBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    pinEntBtn:SetSize(96, 24)
    pinEntBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    ns.ApplyBackdropStyle(pinEntBtn, ns.BACKDROP_CLASSIC_CARD, 0.10, 0.22, 0.30, 0.95, 0.30, 0.78, 0.95, 0.9)
    local pinEntTxt = pinEntBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pinEntTxt:SetPoint("CENTER", 0, 0)
    pinEntTxt:SetText("|cff4fd1ff" .. ns.L["Pin Entrance"] .. "|r")
    pinEntBtn:SetScript("OnClick", function()
        if currentDungeon and currentDungeon.entrance and ns.QuestData and ns.QuestData.PinWaypoint then
            local ent = currentDungeon.entrance
            ns.PlayClickSound(true)
            ns.QuestData.PinWaypoint({
                title = currentDungeon.name .. " Entrance",
                subtext = currentDungeon.zone .. " (" .. currentDungeon.minLv .. "-" .. currentDungeon.maxLv .. ")",
                uiMapId = ent.uiMapId, x = ent.x / 100.0, y = ent.y / 100.0,
                kind = "OBJECTIVE",
            })
            ns.Print("Pinned Entrance to Compass: |cffd2a4ff" .. currentDungeon.name .. "|r (" .. currentDungeon.zone .. ")")
        end
    end)
    f.pinEntBtn = pinEntBtn

    local activeChipBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    activeChipBtn:SetSize(104, 24)
    activeChipBtn:SetPoint("RIGHT", pinEntBtn, "LEFT", -6, 0)
    ns.ApplyBackdropStyle(activeChipBtn, ns.BACKDROP_CLASSIC_CARD, 0.16, 0.11, 0.26, 0.95, 0.68, 0.45, 0.95, 0.9)
    local activeChipTxt = activeChipBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    activeChipTxt:SetPoint("CENTER", 0, 0)
    activeChipTxt:SetText(ns.L["My Quests"])
    activeChipBtn:SetScript("OnClick", function()
        local list = ns.DungeonData and ns.DungeonData.GetAll() or {}
        if #list == 0 then return end
        local curIdx = (currentDungeon and currentDungeon.index) or 0
        for step = 1, #list do
            local idx = ((curIdx + step - 1) % #list) + 1
            local cand = list[idx]
            local snap = ns.DungeonData.BuildDungeonSnapshot(cand, { skipAvailable = true })
            if (#snap.active + #snap.turnins) > 0 then
                ns.PlayClickSound(true)
                SetDungeonAndFloor(cand, 1)
                return
            end
        end
        ns.Print("No other dungeons currently have active quests in your log.")
    end)
    f.activeChipBtn = activeChipBtn
    f.activeChipTxt = activeChipTxt

    -- Live Opacity Stepper ([-] 95% [+]) + Compact Floating Overlay Toggle (works separate from World Map!)
    local alphaPlusBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    alphaPlusBtn:SetSize(20, 24)
    alphaPlusBtn:SetPoint("RIGHT", activeChipBtn, "LEFT", -6, 0)
    ns.ApplyBackdropStyle(alphaPlusBtn, ns.BACKDROP_CLASSIC_CARD, 0.10, 0.14, 0.22, 0.95, 0.35, 0.55, 0.78, 0.85)
    local alphaPlusTxt = alphaPlusBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alphaPlusTxt:SetPoint("CENTER", 0, 0)
    alphaPlusTxt:SetText("+")
    alphaPlusBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        DungeonMap.SetAlpha(GetSavedAlpha() + 0.10)
    end)
    f.alphaPlusBtn = alphaPlusBtn

    local alphaLbl = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alphaLbl:SetPoint("RIGHT", alphaPlusBtn, "LEFT", -2, 0)
    alphaLbl:SetWidth(34)
    alphaLbl:SetJustifyH("CENTER")
    alphaLbl:SetTextColor(0.75, 0.88, 1.0)
    alphaLbl:SetText("95%")
    f.alphaLbl = alphaLbl

    local alphaMinusBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    alphaMinusBtn:SetSize(20, 24)
    alphaMinusBtn:SetPoint("RIGHT", alphaLbl, "LEFT", -2, 0)
    ns.ApplyBackdropStyle(alphaMinusBtn, ns.BACKDROP_CLASSIC_CARD, 0.10, 0.14, 0.22, 0.95, 0.35, 0.55, 0.78, 0.85)
    local alphaMinusTxt = alphaMinusBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alphaMinusTxt:SetPoint("CENTER", 0, 0)
    alphaMinusTxt:SetText("-")
    alphaMinusBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        DungeonMap.SetAlpha(GetSavedAlpha() - 0.10)
    end)
    f.alphaMinusBtn = alphaMinusBtn

    local overlayBtn = CreateFrame("Button", nil, hdr, "BackdropTemplate")
    overlayBtn:SetSize(64, 24)
    overlayBtn:SetPoint("RIGHT", alphaMinusBtn, "LEFT", -6, 0)
    ns.ApplyBackdropStyle(overlayBtn, ns.BACKDROP_CLASSIC_CARD, 0.11, 0.19, 0.24, 0.95, 0.30, 0.78, 0.72, 0.90)
    local overlayTxt = overlayBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    overlayTxt:SetPoint("CENTER", 0, 0)
    overlayTxt:SetText("|cff00ff96" .. ns.L["Overlay"] .. "|r")
    overlayBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        DungeonMap.ToggleCompact()
    end)
    overlayBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cff00ff96Compact Floating Overlay Mode|r", 1, 1, 1)
        GameTooltip:AddLine("Shrinks to a standalone transparent map you can keep open while moving and fighting in a dungeon.", 0.85, 0.92, 1.0, true)
        GameTooltip:Show()
    end)
    overlayBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.overlayBtn = overlayBtn
    f.overlayTxt = overlayTxt

    -- Floor Tab Strip (above the map canvas)
    local tabBar = CreateFrame("Frame", nil, f)
    tabBar:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -6)
    tabBar:SetSize(MAP_W, 24)
    f.tabBar = tabBar

    -- Left Map Canvas (exact 612 x 408 = 1002:668 aspect ratio)
    local mapFrame = CreateFrame("Frame", nil, f, "BackdropTemplate")
    mapFrame:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -4)
    mapFrame:SetSize(MAP_W, MAP_H)
    ns.ApplyBackdropStyle(mapFrame, ns.BACKDROP_CLASSIC_CARD, 0.02, 0.03, 0.05, 1.0, 0.35, 0.45, 0.65, 0.85)
    mapFrame:SetClipsChildren(true)
    f.mapFrame = mapFrame

    -- Tactical Summary Banner below Map
    local hintBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hintBox:SetPoint("TOPLEFT", mapFrame, "BOTTOMLEFT", 0, -6)
    hintBox:SetPoint("TOPRIGHT", mapFrame, "BOTTOMRIGHT", 0, -6)
    hintBox:SetHeight(52)
    ns.ApplyBackdropStyle(hintBox, ns.BACKDROP_CLASSIC_CARD, 0.06, 0.09, 0.14, 0.95, 0.32, 0.50, 0.72, 0.80)
    local hintFS = hintBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hintFS:SetPoint("TOPLEFT", hintBox, "TOPLEFT", 10, -7)
    hintFS:SetPoint("BOTTOMRIGHT", hintBox, "BOTTOMRIGHT", -10, 6)
    hintFS:SetJustifyH("LEFT")
    hintFS:SetJustifyV("TOP")
    hintFS:SetWordWrap(true)
    f.hintBox = hintBox
    f.hintFS = hintFS

    -- Right Quests & Boss Loot Sidebar (Scrollable with Mode Toggle Tabs)
    local sideFrame = CreateFrame("Frame", nil, f, "BackdropTemplate")
    sideFrame:SetPoint("TOPLEFT", tabBar, "TOPRIGHT", 10, 0)
    sideFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 12)
    ns.ApplyBackdropStyle(sideFrame, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.07, 0.12, 0.95, 0.35, 0.45, 0.65, 0.80)
    f.sideFrame = sideFrame

    local sideQuestTab = CreateFrame("Button", nil, sideFrame, "BackdropTemplate")
    sideQuestTab:SetSize(148, 22)
    sideQuestTab:SetPoint("TOPLEFT", sideFrame, "TOPLEFT", 6, -6)
    local sideQuestTxt = sideQuestTab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sideQuestTxt:SetPoint("CENTER", 0, 0)
    sideQuestTxt:SetText(ns.L["Quests & Bosses"])
    sideQuestTab:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        sidebarMode = "QUESTS"
        selectedRowIdx = 1
        DungeonMap.Refresh()
    end)
    f.sideQuestTab = sideQuestTab
    f.sideQuestTxt = sideQuestTxt

    local sideLootTab = CreateFrame("Button", nil, sideFrame, "BackdropTemplate")
    sideLootTab:SetSize(148, 22)
    sideLootTab:SetPoint("LEFT", sideQuestTab, "RIGHT", 4, 0)
    local sideLootTxt = sideLootTab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sideLootTxt:SetPoint("CENTER", 0, 0)
    sideLootTxt:SetText("|cffffd100" .. ns.L["Boss Loot"] .. "|r")
    sideLootTab:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        sidebarMode = "LOOT"
        selectedRowIdx = 1
        DungeonMap.Refresh()
    end)
    f.sideLootTab = sideLootTab
    f.sideLootTxt = sideLootTxt

    local scroll = CreateFrame("ScrollFrame", "QuestPadDungeonSidebarScroll", sideFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", sideFrame, "TOPLEFT", 6, -32)
    scroll:SetPoint("BOTTOMRIGHT", sideFrame, "BOTTOMRIGHT", -24, 28)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(SIDEBAR_W - 34, 400)
    scroll:SetScrollChild(content)
    f.scroll = scroll
    f.content = content

    local padFooter = sideFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    padFooter:SetPoint("BOTTOMLEFT", sideFrame, "BOTTOMLEFT", 6, 5)
    padFooter:SetPoint("BOTTOMRIGHT", sideFrame, "BOTTOMRIGHT", -6, 5)
    padFooter:SetJustifyH("CENTER")
    padFooter:SetTextColor(0.62, 0.75, 0.88)
    f.padFooter = padFooter

    -- Highlight clearing uses one-shot C_Timer.After (zero idle OnUpdate on DungeonMapFrame!)

    -- Zero-Taint Gamepad Navigation (safe deferred attachment if opened during combat!)
    ns.AttachGamepadButtonHandler(f, function(self, btn)
        if ns.InCombat() then return end
        if not self:IsShown() then
            ns.SetGamepadCapture(self, false)
            if self.SetPropagateKeyboardInput and not ns.InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, true)
            end
            return
        end
        local list = ns.DungeonData and ns.DungeonData.GetAll() or {}
        local handled = true
        if btn == "PAD2" or btn == "PADRSTICK" then
            if btn == "PADRSTICK" then
                r3Latched = true
                chordLatched = true
            end
            ns.PlayClickSound(false)
            DungeonMap.Hide()
        elseif btn == "PADLTRIGGER" or btn == "PADDLEFT" then
            if #list > 0 then
                local idx = (currentDungeon and currentDungeon.index or 1) - 1
                if idx < 1 then idx = #list end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(list[idx], 1)
            end
        elseif btn == "PADRTRIGGER" or btn == "PADDRIGHT" then
            if #list > 0 then
                local idx = (currentDungeon and currentDungeon.index or 1) + 1
                if idx > #list then idx = 1 end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(list[idx], 1)
            end
        elseif btn == "PADLSHOULDER" then
            if currentDungeon and #(currentDungeon.floors or {}) > 1 then
                local nf = currentFloor - 1
                if nf < 1 then nf = #currentDungeon.floors end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(currentDungeon, nf)
            elseif #list > 0 then
                local idx = (currentDungeon and currentDungeon.index or 1) - 1
                if idx < 1 then idx = #list end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(list[idx], 1)
            end
        elseif btn == "PADRSHOULDER" then
            if currentDungeon and #(currentDungeon.floors or {}) > 1 then
                local nf = currentFloor + 1
                if nf > #currentDungeon.floors then nf = 1 end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(currentDungeon, nf)
            elseif #list > 0 then
                local idx = (currentDungeon and currentDungeon.index or 1) + 1
                if idx > #list then idx = 1 end
                ns.PlayClickSound(true)
                SetDungeonAndFloor(list[idx], 1)
            end
        elseif btn == "PADDUP" or btn == "PADDDOWN" then
            local delta = (btn == "PADDUP") and -1 or 1
            local count = #sidebarRows
            if count > 0 then
                for _ = 1, count do
                    selectedRowIdx = selectedRowIdx + delta
                    if selectedRowIdx < 1 then selectedRowIdx = count end
                    if selectedRowIdx > count then selectedRowIdx = 1 end
                    local r = sidebarRows[selectedRowIdx]
                    if r and r:IsShown() and r._item and not r._item.isHeader and not r._item.isInfo then
                        break
                    end
                end
                DungeonMap.UpdateRowSelection(true)
            end
        elseif btn == "PAD1" then
            local r = sidebarRows[selectedRowIdx]
            if r and r:IsShown() and r._item then
                ActivateSidebarItem(r._item)
            end
        elseif btn == "PAD3" then
            if f.pinEntBtn and f.pinEntBtn:GetScript("OnClick") then
                f.pinEntBtn:GetScript("OnClick")(f.pinEntBtn)
            end
        elseif btn == "PAD4" then
            -- Y / Triangle toggles between Quests & Boss Loot sidebar tabs
            ns.PlayClickSound(true)
            sidebarMode = (sidebarMode == "LOOT") and "QUESTS" or "LOOT"
            selectedRowIdx = 1
            DungeonMap.Refresh()
        elseif btn == "PADLSTICK" then
            -- L3 cycles quick opacity presets (100% -> 80% -> 60% -> 40% -> 100%)
            local cur = GetSavedAlpha()
            local nextA = (cur > 0.88 and 0.80) or (cur > 0.68 and 0.60) or (cur > 0.48 and 0.40) or 1.00
            ns.PlayClickSound(true)
            DungeonMap.SetAlpha(nextA)
        else
            handled = false
        end
        if self.SetPropagateKeyboardInput and not ns.InCombat() then
            pcall(self.SetPropagateKeyboardInput, self, not handled)
        end
    end)

    f:SetScript("OnShow", function(self)
        ApplyDungeonMapAlpha()
        -- In Compact Floating Overlay mode, leave gamepad buttons free so player can walk & fight normally!
        ns.SetGamepadCapture(self, (not IsCompactOverlay()) and ns.IsGamepadActive() and not ns.InCombat())
    end)
    f:SetScript("OnHide", function(self)
        ns.SetGamepadCapture(self, false)
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    end)

    mainFrame = f
    return mainFrame
end

--------------------------------------------------------------------------------
-- Render UI State
--------------------------------------------------------------------------------
function DungeonMap.UpdateRowSelection(fromGamepad)
    local selRow = nil
    for i = 1, #sidebarRows do
        local r = sidebarRows[i]
        if r and r:IsShown() and r._item and not r._item.isHeader and not r._item.isInfo then
            if i == selectedRowIdx then
                selRow = r
                ns.ApplyBackdropStyle(r, ns.BACKDROP_CLASSIC_CARD, 0.14, 0.24, 0.36, 0.96, 0.30, 0.85, 1.0, 0.95)
            else
                ns.ApplyBackdropStyle(r, ns.BACKDROP_CLASSIC_CARD, 0.08, 0.11, 0.17, 0.85, 0.22, 0.30, 0.44, 0.65)
            end
        end
    end
    -- Auto-scroll the sidebar & fire live hover tooltip (Boss Loot item stats/comparison + 3D preview!) on D-Pad move
    if fromGamepad and selRow and mainFrame and mainFrame:IsShown() then
        local sf = mainFrame.scroll
        if sf and selRow:GetTop() and selRow:GetBottom() and sf:GetTop() and sf:GetBottom() then
            local sfTop, sfBot = sf:GetTop(), sf:GetBottom()
            local rTop, rBot = selRow:GetTop(), selRow:GetBottom()
            local cur = sf:GetVerticalScroll() or 0
            local maxS = (type(sf.GetVerticalScrollRange) == "function" and sf:GetVerticalScrollRange()) or 0
            if maxS > 0 then
                if rTop > sfTop - 2 then
                    sf:SetVerticalScroll(ns.Clamp(cur - (rTop - (sfTop - 6)), 0, maxS))
                elseif rBot < sfBot + 2 then
                    sf:SetVerticalScroll(ns.Clamp(cur + ((sfBot + 6) - rBot), 0, maxS))
                end
            end
        end
        local onEnter = selRow:GetScript("OnEnter")
        if onEnter then pcall(onEnter, selRow) end
    end
end

local function RebuildFloorTabs(f, snap)
    local d = snap and snap.dungeon
    local floors = (d and d.floors) or {}
    for i = 1, #floorTabs do floorTabs[i]:Hide() end

    local count = #floors
    if count <= 0 then return end
    local tabW = math.min(180, math.floor((curMapW - (count - 1) * 4) / count))
    for i = 1, count do
        local tab = floorTabs[i]
        if not tab then
            tab = CreateFrame("Button", nil, f.tabBar, "BackdropTemplate")
            tab:SetHeight(22)
            tab.txt = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            tab.txt:SetPoint("CENTER", 0, 0)
            tab:SetScript("OnClick", function(self)
                ns.PlayClickSound(true)
                SetDungeonAndFloor(currentDungeon, self._floorIdx or 1)
            end)
            floorTabs[i] = tab
        end
        tab._floorIdx = i
        tab:SetWidth(tabW)
        tab:ClearAllPoints()
        if i == 1 then
            tab:SetPoint("LEFT", f.tabBar, "LEFT", 0, 0)
        else
            tab:SetPoint("LEFT", floorTabs[i - 1], "RIGHT", 4, 0)
        end

        local flName = floors[i].name or ("Floor " .. i)
        local qCnt = snap.floorCounts and snap.floorCounts[i] or 0
        local maxChars = math.max(10, math.floor(tabW / 7) - (qCnt > 0 and 4 or 0))
        local label = ns.Truncate(flName, maxChars)
        if qCnt > 0 then
            label = label .. " |cff4fd1ff[" .. qCnt .. "]|r"
        end
        tab.txt:SetText(label)

        if i == currentFloor then
            ns.ApplyBackdropStyle(tab, ns.BACKDROP_CLASSIC_CARD, 0.16, 0.24, 0.38, 0.98, 0.35, 0.85, 1.0, 0.95)
            tab.txt:SetTextColor(1, 1, 1)
        else
            ns.ApplyBackdropStyle(tab, ns.BACKDROP_CLASSIC_CARD, 0.07, 0.09, 0.15, 0.90, 0.28, 0.34, 0.50, 0.70)
            tab.txt:SetTextColor(0.74, 0.82, 0.92)
        end

        tab:Show()
    end
end

local function RebuildSidebar(f, snap)
    if f.sideQuestTab and f.sideLootTab then
        if sidebarMode == "LOOT" then
            ns.ApplyBackdropStyle(f.sideQuestTab, ns.BACKDROP_CLASSIC_CARD, 0.07, 0.09, 0.15, 0.90, 0.26, 0.34, 0.48, 0.70)
            ns.ApplyBackdropStyle(f.sideLootTab, ns.BACKDROP_CLASSIC_CARD, 0.22, 0.16, 0.06, 0.98, 0.95, 0.78, 0.25, 0.95)
        else
            ns.ApplyBackdropStyle(f.sideQuestTab, ns.BACKDROP_CLASSIC_CARD, 0.12, 0.22, 0.34, 0.98, 0.31, 0.82, 1.0, 0.95)
            ns.ApplyBackdropStyle(f.sideLootTab, ns.BACKDROP_CLASSIC_CARD, 0.07, 0.09, 0.15, 0.90, 0.26, 0.34, 0.48, 0.70)
        end
    end
    local items = BuildSidebarItems(snap)
    for i = 1, #sidebarRows do
        sidebarRows[i]._item = nil
        sidebarRows[i]:Hide()
    end

    local y = 0
    local rowW = SIDEBAR_W - 36
    local firstSelectable = nil

    for i = 1, #items do
        local item = items[i]
        local row = sidebarRows[i]
        if not row then
            row = CreateFrame("Button", nil, f.content, "BackdropTemplate")
            row:RegisterForClicks("LeftButtonUp")
            row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -5)
            row.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -52, -5)
            row.title:SetJustifyH("LEFT")

            row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
            row.sub:SetPoint("TOPRIGHT", row, "TOPRIGHT", -7, -20)
            row.sub:SetJustifyH("LEFT")

            row.badge = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.badge:SetPoint("TOPRIGHT", row, "TOPRIGHT", -7, -5)
            row.badge:SetJustifyH("RIGHT")

            row:SetScript("OnClick", function(self)
                selectedRowIdx = self._idx or selectedRowIdx
                DungeonMap.UpdateRowSelection()
                ActivateSidebarItem(self._item)
            end)

            row:SetScript("OnEnter", function(self)
                local it = self._item
                if not it or it.isHeader or it.isInfo or not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:ClearLines()
                if it.kind == "LOOT_ITEM" and it.itemId then
                    pcall(GameTooltip.SetHyperlink, GameTooltip, it.link or ("item:" .. it.itemId))
                    local raw = it.raw
                    if raw then
                        if raw.bossName and raw.bossName ~= "" then
                            local pct = (type(raw.dropPct) == "number" and raw.dropPct > 0) and string.format(" (%.1f%%)", raw.dropPct) or ""
                            GameTooltip:AddLine(" ")
                            GameTooltip:AddLine("|cffd2a4ff" .. ns.L["Drops from:"] .. "|r " .. raw.bossName .. pct, 0.90, 0.86, 1.0)
                        end
                        if raw.isUpgrade then
                            local upTxt = raw.isTank
                                and string.format("|cff4fd1ffTank Upgrade (+%d%%)|r", raw.upgradePct or 0)
                                or string.format("|cff00ff96Equipped Upgrade (+%d%%)|r", raw.upgradePct or 0)
                            GameTooltip:AddLine(upTxt, 0.0, 1.0, 0.59)
                        end
                    end
                    GameTooltip:Show()
                    if type(GameTooltip_ShowCompareItem) == "function" then
                        pcall(GameTooltip_ShowCompareItem, GameTooltip)
                    end
                elseif it.kind == "BOSS" and it.raw then
                    GameTooltip:AddLine("|cffd2a4ff" .. (it.raw.name or "Boss") .. "|r", 1, 1, 1)
                    if it.raw.hint then
                        GameTooltip:AddLine(it.raw.hint, 0.88, 0.94, 1.0, true)
                    end
                    if ns.IsGamepadActive() then
                        local pad = ns.GetPadIcons(18)
                        GameTooltip:AddLine(pad.A .. " |cff4fd1ffHighlight on map|r", 0.30, 0.82, 1.0)
                    else
                        GameTooltip:AddLine(ns.L["Click to highlight on map"], 0.30, 0.82, 1.0)
                    end
                    GameTooltip:Show()
                    if ns.PreviewCard and ns.PreviewCard.ShowForSpawn and type(it.npcId) == "number" and it.npcId > 0 then
                        ns.PreviewCard.ShowForSpawn(GameTooltip, {
                            npcId = it.npcId,
                            name = it.raw.name,
                            levelText = it.raw.level and ("Lv " .. it.raw.level .. " Boss") or "Boss",
                            badge = "DUNGEON BOSS",
                            badgeColor = { 0.78, 0.52, 1.0 },
                        })
                    end
                elseif it.questId then
                    local q = it.raw
                    GameTooltip:AddLine(it.title or "Quest", 1, 0.85, 0.25)
                    if q and type(q.objectives) == "table" then
                        for oi = 1, #q.objectives do
                            local o = q.objectives[oi]
                            if o and o.text then
                                GameTooltip:AddLine((o.finished and "|cff00ff96[Done] " or "  • ") .. o.text, 0.9, 0.95, 1.0, true)
                            end
                        end
                    end
                    if it.pinTarget then
                        GameTooltip:AddLine(" ")
                        if ns.IsGamepadActive() then
                            local pad = ns.GetPadIcons(18)
                            GameTooltip:AddLine(pad.A .. " |cff4fd1ffPin to Compass|r", 0.3, 0.85, 1.0)
                        else
                            GameTooltip:AddLine("|cff4fd1ff" .. ns.L["Click to Pin to Compass"] .. "|r", 0.3, 0.85, 1.0)
                        end
                    elseif it.jumpFloor then
                        GameTooltip:AddLine(" ")
                        if ns.IsGamepadActive() then
                            local pad = ns.GetPadIcons(18)
                            GameTooltip:AddLine(pad.A .. " |cff4fd1ffJump to Floor & Pin Quest|r", 0.3, 0.85, 1.0)
                        else
                            GameTooltip:AddLine("|cff4fd1ff" .. ns.L["Click to Jump to Floor & Pin Quest"] .. "|r", 0.3, 0.85, 1.0)
                        end
                    end
                    GameTooltip:Show()
                    if ns.PreviewCard and ns.PreviewCard.ShowForQuest then
                        ns.PreviewCard.ShowForQuest(GameTooltip, it.questId, {
                            isComplete = (it.kind == "TURNIN"),
                            kindHint = (it.kind == "AVAILABLE") and "PICKUP" or ((it.kind == "TURNIN") and "TURNIN" or "OBJECTIVE"),
                        })
                    end
                end
            end)

            row:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
                if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
            end)

            sidebarRows[i] = row
        end

        row._idx = i
        row._item = item
        row:SetWidth(rowW)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -y)

        if item.isHeader then
            row:SetHeight(20)
            row:EnableMouse(false)
            ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.06, 0.10, 0.0, 0, 0, 0, 0)
            row.title:SetText(item.text)
            row.sub:SetText("")
            row.badge:SetText("")
            y = y + 22
        elseif item.isInfo then
            row:SetHeight(20)
            row:EnableMouse(false)
            ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.06, 0.10, 0.0, 0, 0, 0, 0)
            row.title:SetText(item.text)
            row.sub:SetText("")
            row.badge:SetText("")
            y = y + 22
        else
            if not firstSelectable then firstSelectable = i end
            row:SetHeight(38)
            row:EnableMouse(true)
            row.title:SetText(item.title or "")
            row.sub:SetText(item.sub or "")
            row.badge:SetText(item.badge or "")
            if item.badgeColor then
                row.badge:SetTextColor(item.badgeColor[1], item.badgeColor[2], item.badgeColor[3])
            end
            y = y + 41
        end
        row:Show()
    end

    f.content:SetHeight(math.max(y + 10, 380))
    if firstSelectable and (not sidebarRows[selectedRowIdx] or not sidebarRows[selectedRowIdx]:IsShown()
        or not sidebarRows[selectedRowIdx]._item
        or sidebarRows[selectedRowIdx]._item.isHeader or sidebarRows[selectedRowIdx]._item.isInfo) then
        selectedRowIdx = firstSelectable
    end
    DungeonMap.UpdateRowSelection()
end

function DungeonMap.SetAlpha(alpha)
    local a = ns.Clamp(tonumber(alpha) or 0.95, 0.25, 1.0)
    if ns.db and ns.db.map then
        ns.db.map.dungeonMapAlpha = a
    end
    ApplyDungeonMapAlpha()
    if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
end

function DungeonMap.ApplyLayoutMode()
    if not mainFrame then return end
    local f = mainFrame
    local compact = IsCompactOverlay()
    if compact then
        curMapW = COMPACT_MAP_W
        curMapH = COMPACT_MAP_H
        f:SetSize(COMPACT_FRAME_W, COMPACT_FRAME_H)
        f:SetFrameStrata("MEDIUM")
        f:SetFrameLevel(40)
        f.hdr:SetHeight(34)
        f.badge:SetSize(18, 18)
        f.prevBtn:SetSize(22, 22)
        f.nextBtn:SetSize(22, 22)
        f.nextBtn:ClearAllPoints()
        f.nextBtn:SetPoint("LEFT", f.prevBtn, "RIGHT", 162, 0)
        f.titleFS:ClearAllPoints()
        f.titleFS:SetPoint("LEFT", f.prevBtn, "RIGHT", 6, 0)
        f.titleFS:SetWidth(152)
        f.subFS:Hide()
        f.pinEntBtn:Hide()
        f.activeChipBtn:Hide()
        f.closeBtn:SetSize(22, 22)
        f.alphaPlusBtn:ClearAllPoints()
        f.alphaPlusBtn:SetSize(20, 22)
        f.alphaPlusBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -4, 0)
        f.alphaLbl:SetWidth(32)
        f.alphaMinusBtn:SetSize(20, 22)
        f.overlayBtn:SetSize(48, 22)
        f.overlayTxt:SetText("|cff4fd1ffFull|r")
        f.tabBar:SetSize(curMapW, 22)
        f.mapFrame:SetSize(curMapW, curMapH)
        f.hintBox:Hide()
        f.sideFrame:Hide()
        ns.SetGamepadCapture(f, false)
    else
        curMapW = MAP_W
        curMapH = MAP_H
        f:SetSize(FRAME_W, FRAME_H)
        f:SetFrameStrata("DIALOG")
        f:SetFrameLevel(100)
        f.hdr:SetHeight(40)
        f.badge:SetSize(22, 22)
        f.prevBtn:SetSize(24, 24)
        f.nextBtn:SetSize(24, 24)
        f.nextBtn:ClearAllPoints()
        f.nextBtn:SetPoint("LEFT", f.prevBtn, "RIGHT", 254, 0)
        f.titleFS:ClearAllPoints()
        f.titleFS:SetPoint("LEFT", f.prevBtn, "RIGHT", 8, 5)
        f.titleFS:SetWidth(240)
        f.subFS:Show()
        f.pinEntBtn:Show()
        f.activeChipBtn:Show()
        f.closeBtn:SetSize(24, 24)
        f.alphaPlusBtn:ClearAllPoints()
        f.alphaPlusBtn:SetSize(20, 24)
        f.alphaPlusBtn:SetPoint("RIGHT", f.activeChipBtn, "LEFT", -6, 0)
        f.alphaLbl:SetWidth(34)
        f.alphaMinusBtn:SetSize(20, 24)
        f.overlayBtn:SetSize(64, 24)
        f.overlayTxt:SetText("|cff00ff96" .. ns.L["Overlay"] .. "|r")
        f.tabBar:SetSize(curMapW, 24)
        f.mapFrame:SetSize(curMapW, curMapH)
        f.hintBox:Show()
        f.sideFrame:Show()
        if f:IsShown() then
            ns.SetGamepadCapture(f, ns.IsGamepadActive() and not ns.InCombat())
        end
    end
    ApplyDungeonMapAlpha()
    if f:IsShown() then
        DungeonMap.Refresh()
    end
end

function DungeonMap.ToggleCompact()
    if not (ns.db and ns.db.map) then return end
    ns.db.map.dungeonMapCompact = not (ns.db.map.dungeonMapCompact == true)
    if not mainFrame then
        DungeonMap.Open()
    else
        DungeonMap.ApplyLayoutMode()
    end
    if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
end

function DungeonMap.ResetPosition()
    if mainFrame then
        RestoreSavedPosition(mainFrame)
    end
end

function DungeonMap.Refresh()
    local f = EnsureMainFrame()
    ApplyDungeonMapAlpha()
    if not currentDungeon then
        currentDungeon = PickBestDefaultDungeon()
    end
    if not currentDungeon then return end

    currentSnap = ns.DungeonData.BuildDungeonSnapshot(currentDungeon)
    local d = currentDungeon
    local floors = d.floors or {}
    if currentFloor > #floors then currentFloor = 1 end

    local typeTag = d.isRaid and "|cffff8844[Raid]|r" or "|cffd2a4ff[Dungeon]|r"
    if IsCompactOverlay() then
        f.titleFS:SetText(ns.Truncate(d.name, 22))
    else
        f.titleFS:SetText(string.format("%s %s", typeTag, d.name))
    end
    f.subFS:SetText(string.format("Levels %d–%d  •  %s  •  %d Active  •  %d Missing Pickups",
        d.minLv or 1, d.maxLv or 60, d.zone or "Azeroth",
        #(currentSnap.active or {}) + #(currentSnap.turnins or {}),
        #(currentSnap.available or {})))

    f.hintFS:SetText("|cff4fd1ffDungeon Tip:|r " .. (d.summary or "Explore boss pins and click missing quests on the right to pin their pickup NPC to your Compass."))

    if ns.IsGamepadActive() then
        local pad = ns.GetPadIcons(16)
        local tabLbl = (sidebarMode == "LOOT") and "Quests" or "Loot"
        f.padFooter:SetText(string.format("%s/%s Map %s/%s Floor %s %s %s Alpha %s Pin",
            pad.LT or "L2", pad.RT or "R2", pad.LB or "L1", pad.RB or "R1", pad.Y or "Y", tabLbl, pad.LS or "L3", pad.A or "X"))
    else
        f.padFooter:SetText("Click Boss for Loot • Hover pins for 3D Preview • Overlay for HUD")
    end

    RebuildFloorTabs(f, currentSnap)
    RenderFloorTiles(f.mapFrame, floors[currentFloor])
    RenderFloorPins(f.mapFrame, currentSnap)
    if not IsCompactOverlay() then
        RebuildSidebar(f, currentSnap)
    end
end

--------------------------------------------------------------------------------
-- Public Show / Hide / Toggle
--------------------------------------------------------------------------------
function DungeonMap.Open(queryOrDungeon)
    local target = nil
    if type(queryOrDungeon) == "table" and queryOrDungeon.id then
        target = queryOrDungeon
    elseif type(queryOrDungeon) == "number" and ns.DungeonData then
        target = ns.DungeonData.GetByInstanceId(queryOrDungeon)
            or ns.DungeonData.GetDungeonForQuest(queryOrDungeon)
    elseif type(queryOrDungeon) == "string" and queryOrDungeon ~= "" and ns.DungeonData then
        target = ns.DungeonData.FindByName(queryOrDungeon)
    end
    if not target then
        target = PickBestDefaultDungeon()
    end
    if not target then
        ns.Print("No Classic dungeon data available.")
        return
    end
    local f = EnsureMainFrame()
    currentDungeon = target
    currentFloor = 1
    selectedRowIdx = 1
    highlightBossIdx = nil
    DungeonMap.ApplyLayoutMode()
    f:Show()
    DungeonMap.Refresh()
end

function DungeonMap.OpenForQuest(questId)
    if not ns.DungeonData then return false end
    local d = ns.DungeonData.GetDungeonForQuest(questId)
    if not d then return false end
    DungeonMap.Open(d)
    return true
end

function DungeonMap.Hide()
    if mainFrame and mainFrame:IsShown() then
        mainFrame:Hide()
    end
end

function DungeonMap.Toggle(query)
    if mainFrame and mainFrame:IsShown() and (not query or query == "") then
        DungeonMap.Hide()
    else
        DungeonMap.Open(query)
    end
end

function DungeonMap.IsShown()
    return (mainFrame and mainFrame:IsShown()) and true or false
end

function DungeonMap.IsEmbeddedActive()
    return false
end

--------------------------------------------------------------------------------
-- WorldMapFrame Quick Button & Auto-Open Inside Classic Dungeons (Zero Taint)
--------------------------------------------------------------------------------
local function ResolveContextDungeonForWorldMap()
    if not ns.DungeonData then return nil end
    -- 1) Currently inside a Classic dungeon
    local cur = ns.DungeonData.GetCurrentInstanceDungeon()
    if cur then return cur end
    -- 2) Currently viewing Quest Details for a dungeon quest on WorldMapFrame
    if QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame:IsShown() then
        local qid = ns.SafeNumber(QuestMapFrame.DetailsFrame.questID or QuestMapFrame.DetailsFrame.questId, 0)
        if qid > 0 then
            local d = ns.DungeonData.GetDungeonForQuest(qid)
            if d then return d end
        end
    end
    -- 3) Currently hovered/selected quest in WorldMap Quest Log (SmartNavigation / GameTooltip owner)
    if GameTooltip and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden())
        and GameTooltip:IsShown() and type(GameTooltip.GetOwner) == "function" then
        local okO, owner = pcall(GameTooltip.GetOwner, GameTooltip)
        if okO and type(owner) == "table" and not ns.IsSecret(owner)
            and not (owner.IsForbidden and owner:IsForbidden()) then
            local qid = ns.SafeNumber(owner.questID or owner.questId, 0)
            if qid <= 0 and type(owner.GetQuestID) == "function" then
                local okQ, got = pcall(owner.GetQuestID, owner)
                if okQ then qid = ns.SafeNumber(got, 0) end
            end
            if qid > 0 then
                local d = ns.DungeonData.GetDungeonForQuest(qid)
                if d then return d end
            end
        end
    end
    return nil
end

local function UpdateWorldMapButtonLabel()
    if not worldMapBtn or not worldMapBtn._lbl then return end
    if ns.IsGamepadActive() then
        local pad = ns.GetPadIcons(16)
        worldMapBtn:SetWidth(134)
        worldMapBtn._lbl:SetText(string.format("%s |cffd2a4ff%s|r", pad.RS or "R3", ns.L["Dungeon Map"]))
    else
        worldMapBtn:SetWidth(118)
        worldMapBtn._lbl:SetText("|cffd2a4ff" .. ns.L["Dungeon Map"] .. "|r")
    end
end

local function EnsureWorldMapButton()
    if worldMapBtn or not WorldMapFrame then return end
    local btn = CreateFrame("Button", "QuestPadWorldMapDungeonBtn", WorldMapFrame, "BackdropTemplate")
    btn:SetSize(134, 22)
    btn:SetPoint("TOPRIGHT", WorldMapFrame, "TOPRIGHT", -66, -3)
    btn:SetFrameStrata("HIGH")
    btn:SetFrameLevel(2060)
    ns.ApplyBackdropStyle(btn, ns.BACKDROP_CLASSIC_CARD, 0.14, 0.08, 0.24, 0.94, 0.70, 0.45, 0.98, 0.95)

    local ic = btn:CreateTexture(nil, "ARTWORK")
    ic:SetTexture(TEX_BADGE_DUNGEON)
    ic:SetSize(14, 14)
    ic:SetPoint("LEFT", btn, "LEFT", 6, 0)

    local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", ic, "RIGHT", 4, 0)
    lbl:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    lbl:SetJustifyH("LEFT")
    ns.ClampFontString(lbl, true)
    btn._lbl = lbl

    btn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if mainFrame and mainFrame:IsShown() then
            DungeonMap.Hide()
        else
            DungeonMap.Open(ResolveContextDungeonForWorldMap())
        end
    end)
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cffd2a4ffQuestPad Standalone Dungeon Map|r", 1, 1, 1)
        GameTooltip:AddLine("Opens a separate, movable dungeon floor map with opacity control, compact HUD overlay mode, auto-dungeon detection, and boss/quest pins.", 0.85, 0.92, 1.0, true)
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            GameTooltip:AddLine(" ", 1, 1, 1)
            GameTooltip:AddLine(pad.RS .. " |cff00ff96Open Dungeon Map (from World Map)|r", 0.85, 0.95, 1.0)
            GameTooltip:AddLine(pad.LB .. "+" .. pad.RB .. "+" .. pad.RS .. " |cff4fd1ffToggle Standalone Anytime|r", 0.85, 0.95, 1.0)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- Zero-taint R3 / RS watcher while WorldMapFrame is open (throttled to ~20 Hz to avoid per-frame C_GamePad allocs)
    local r3PollElapsed = 0
    btn:SetScript("OnUpdate", function(_, elapsed)
        r3PollElapsed = r3PollElapsed + (elapsed or 0)
        if r3PollElapsed < 0.05 then return end
        r3PollElapsed = 0
        if ns.InCombat() or not ns.IsGamepadActive() or not ns.IsControllerButtonDown then
            r3Latched = false
            return
        end
        if mainFrame and mainFrame:IsShown() and not IsCompactOverlay() then
            -- Full DungeonMap captures its own R3/B close when open
            r3Latched = ns.IsControllerButtonDown("PADRSTICK")
            return
        end
        local down = ns.IsControllerButtonDown("PADRSTICK")
        if down then
            if not r3Latched then
                r3Latched = true
                if mainFrame and mainFrame:IsShown() then
                    ns.PlayClickSound(false)
                    DungeonMap.Hide()
                else
                    ns.PlayClickSound(true)
                    DungeonMap.Open(ResolveContextDungeonForWorldMap())
                end
            end
        else
            r3Latched = false
        end
    end)

    worldMapBtn = btn
    UpdateWorldMapButtonLabel()
end

local function SyncCurrentInstanceDungeon(allowAutoOpen)
    if not ns.DungeonData then return end
    local cur = ns.DungeonData.GetCurrentInstanceDungeon()
    if cur then
        if mainFrame and mainFrame:IsShown() then
            if not currentDungeon or currentDungeon.id ~= cur.id then
                SetDungeonAndFloor(cur, 1)
            end
        elseif allowAutoOpen and IsAutoDungeonEnabled() and lastAutoOpenedInst ~= cur.id then
            lastAutoOpenedInst = cur.id
            autoOpenedForMap = false
            DungeonMap.Open(cur)
        end
    else
        lastAutoOpenedInst = 0
    end
end

-- Zero-taint standalone L1 + R1 + R3 controller chord watcher (opens/closes Dungeon Map
-- completely separate from the main World Map window from anywhere in the game!)
local chordWatcher = nil
local function EnsureStandaloneChordWatcher()
    if chordWatcher then return end
    local w = CreateFrame("Frame", "QuestPadDungeonChordWatcher", UIParent)
    local elapsedAcc = 0
    w:SetScript("OnUpdate", function(_, elapsed)
        elapsedAcc = elapsedAcc + (elapsed or 0)
        if elapsedAcc < 0.05 then return end
        elapsedAcc = 0
        if ns.InCombat() or not ns.IsGamepadActive() or not ns.IsControllerButtonDown then
            chordLatched = false
            return
        end
        if WorldMapFrame and WorldMapFrame:IsShown() then
            chordLatched = false
            return
        end
        local l1 = ns.IsControllerButtonDown("PADLSHOULDER")
        local r1 = ns.IsControllerButtonDown("PADRSHOULDER")
        local r3 = ns.IsControllerButtonDown("PADRSTICK")
        if l1 and r1 and r3 then
            if not chordLatched then
                chordLatched = true
                ns.PlayClickSound(true)
                autoOpenedForMap = false
                DungeonMap.Toggle()
            end
        else
            chordLatched = false
        end
    end)
    -- Completely pause OnUpdate (0 CPU!) on Mouse & Keyboard; wake automatically on GAMEPAD_STATE_CHANGED
    local function SyncChordWatcherActive()
        if ns.IsGamepadActive and ns.IsGamepadActive() then
            w:Show()
        else
            chordLatched = false
            w:Hide()
        end
    end
    SyncChordWatcherActive()
    ns.RegisterCallback("GAMEPAD_STATE_CHANGED", SyncChordWatcherActive)
    chordWatcher = w
end

function DungeonMap.Initialize()
    if worldMapHooked then return end
    worldMapHooked = true

    EnsureStandaloneChordWatcher()

    if WorldMapFrame then
        EnsureWorldMapButton()
        WorldMapFrame:HookScript("OnShow", function()
            EnsureWorldMapButton()
            UpdateWorldMapButtonLabel()
            if IsAutoDungeonEnabled() and ns.DungeonData then
                local cur = ns.DungeonData.GetCurrentInstanceDungeon()
                if cur and not (mainFrame and mainFrame:IsShown()) then
                    autoOpenedForMap = true
                    DungeonMap.Open(cur)
                end
            end
        end)
        WorldMapFrame:HookScript("OnHide", function()
            -- Keep Dungeon Map open when in Compact Floating Overlay mode or opened standalone!
            if autoOpenedForMap and not IsCompactOverlay() then
                autoOpenedForMap = false
                DungeonMap.Hide()
            else
                autoOpenedForMap = false
            end
        end)
    end

    ns.RegisterCallback("QUESTDATA_UPDATED", function()
        if mainFrame and mainFrame:IsShown() then
            DungeonMap.Refresh()
        end
    end)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        if mainFrame and mainFrame:IsShown() and sidebarMode == "LOOT" and not itemInfoRefreshPending then
            itemInfoRefreshPending = true
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.25, function()
                    itemInfoRefreshPending = false
                    if mainFrame and mainFrame:IsShown() and sidebarMode == "LOOT" then
                        DungeonMap.Refresh()
                    end
                end)
            else
                itemInfoRefreshPending = false
            end
        end
    end)
    local function SyncDungeonGamepadCapture()
        UpdateWorldMapButtonLabel()
        if mainFrame and mainFrame:IsShown() then
            ns.SetGamepadCapture(mainFrame, (not IsCompactOverlay()) and ns.IsGamepadActive() and not ns.InCombat())
        end
    end
    ns.RegisterCallback("PLAYER_REGEN_ENABLED", SyncDungeonGamepadCapture)
    ns.RegisterCallback("GAMEPAD_STATE_CHANGED", SyncDungeonGamepadCapture)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        SyncCurrentInstanceDungeon(true)
    end)
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(0.6, function()
            SyncCurrentInstanceDungeon(true)
        end)
    end)
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    DungeonMap.Initialize()
end)
