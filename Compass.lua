local _, ns = ...

local Compass = {}
ns.Compass = Compass

local frame = nil
local arrowTex = nil
local titleFS = nil
local distFS = nil
local subFS = nil
local tagFS = nil
local accentBar = nil
local gpsFS = nil
local gpsEtaFS = nil
local gpsAltFS = nil
local gpsModeBtn = nil
local gpsModeTxt = nil

local currentAngle = 0
local hasAngle = false
local targetCheckElapsed = 0
local cachedTarget = nil
local cachedRoute = nil
local lastTargetQuestId = nil
local TWO_PI = math.pi * 2

-- Idle/change tracking: avoids polling GetCompassTarget/ComputeVector/SetRotation when standing still!
local forceNextCheck = true
local lastCheckX, lastCheckY, lastCheckMap, lastCheckIndoors, lastCheckRouteRev = nil, nil, nil, nil, -1
local lastArrowX, lastArrowY, lastArrowFacing = nil, nil, nil
local arrowSettled = false

local function NotifyCompassTargetChanged(target)
    local qid = (target and not target.isParty and target.questId) or nil
    if qid ~= lastTargetQuestId then
        lastTargetQuestId = qid
        ns.FireCallback("COMPASS_TARGET_CHANGED", qid)
    end
end

local function NormalizeAngle(a)
    while a > math.pi do a = a - TWO_PI end
    while a < -math.pi do a = a + TWO_PI end
    return a
end

local function SetArrowColor(r, g, b)
    if arrowTex then
        arrowTex:SetVertexColor(r, g, b, 1.0)
    end
    if accentBar then
        accentBar:SetColorTexture(r, g, b, 0.90)
    end
end

local function UpdateCompassDisplay(target, playerPos)
    if not frame then return end
    if not target then
        frame:Hide()
        return
    end

    if not frame:IsShown() then
        frame:Show()
    end

    -- Auto-clear custom Map Pins once the player arrives right on top of them (<= 15 yd) so quest nav resumes cleanly!
    if target.kind == "CUSTOM" and target.sameContinent and type(target.dist) == "number" and target.dist <= 15 then
        ns.PlayClickSound(true)
        ns.Print("|cff00ff96Arrived at " .. ns.SafeString(target.title, "Map Pin") .. "!|r Resuming quest navigation.")
        if ns.QuestData and ns.QuestData.ClearPin then
            ns.QuestData.ClearPin()
        end
        return
    end

    -- Tag & color palette by target kind / arrival (with live Auto-Pilot Zone Tour counter!)
    local isArrived = (type(target.dist) == "number" and target.dist <= 18)
    local tourState = (ns.QuestTour and ns.QuestTour.GetState) and ns.QuestTour.GetState() or nil
    local isTourStop = tourState and tourState.current and target.questId and tourState.current.questId == target.questId
    local tagStr
    if isTourStop then
        tagStr = string.format("|cff00ff96[TOUR %d/%d]|r", tourState.index or 1, tourState.total or 1)
        SetArrowColor(0.0, 1.0, 0.59)
    elseif target.kind == "CUSTOM" then
        tagStr = "|cff4fd1ff[MAP]|r"
        SetArrowColor(0.25, 0.90, 1.00)
    elseif target.kind == "TURNIN" then
        tagStr = target.isParty and "|cffb49bff[PTY ?]|r" or (target.isPinned and "|cff00ff96[PIN ?]|r" or "|cff00ff96[?]|r")
        SetArrowColor(0.0, 1.0, 0.59)
    elseif target.kind == "PICKUP" then
        tagStr = "|cffffd448[PIN !]|r"
        SetArrowColor(1.0, 0.83, 0.28)
    else
        if target.isParty then
            tagStr = "|cffb49bff[PTY]|r"
            SetArrowColor(isArrived and 0.0 or 0.70, isArrived and 1.0 or 0.55, isArrived and 0.59 or 1.0)
        else
            tagStr = target.isPinned and "|cff4fd1ff[PIN]|r" or "|cff8899aa[AUTO]|r"
            if isArrived then
                SetArrowColor(0.0, 1.0, 0.59)
            elseif target.sameContinent then
                SetArrowColor(0.31, 0.82, 1.0)
            else
                SetArrowColor(0.55, 0.62, 0.70)
            end
        end
    end

    tagFS:SetText(tagStr)
    titleFS:SetText(ns.SafeString(target.title, "Quest Target"))

    local playerIndoors = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
    local targetIsCave = (target.loc and target.loc.isCave) and true or false
    local targetIsDungeon = (target.loc and target.loc.isDungeon) and true or false
    local needEnterCave = targetIsCave and (not playerIndoors) and target.sameContinent and (target.dist or 999999) <= 90
    local needGoOutside = playerIndoors and (not targetIsCave) and (not targetIsDungeon) and target.sameContinent and (target.dist or 0) >= 40
    local floorRel = (ns.NavRouter and ns.NavRouter.GetTargetFloorRelation and playerPos)
        and ns.NavRouter.GetTargetFloorRelation(playerPos, target.uiMapId, target.x, target.y, target.questId, target.kind) or nil

    -- Live Multimodal GPS Turn-by-Turn Integration (Road / Gryphon / Boat / Zeppelin / Tram / Multi-Floor Stairs)
    cachedRoute = nil
    if (not isArrived or floorRel) and ns.NavRouter and ns.NavRouter.IsEnabled and ns.NavRouter.IsEnabled() then
        cachedRoute = ns.NavRouter.GetActiveRoute(playerPos, target)
    end

    if floorRel then
        local fArrow = (floorRel.dir == "UP") and "|cff00ff96▲|r " or "|cffffb84d▼|r "
        if isArrived then
            distFS:SetText((floorRel.dir == "UP") and "|cff00ff96▲ UP!|r" or "|cffffb84d▼ DN!|r")
        elseif not target.sameContinent then
            distFS:SetText("|cff8899aa" .. ns.L["Far"] .. "|r")
        else
            distFS:SetText(fArrow .. "|cffffffff" .. ns.FormatYards(target.dist) .. "|r")
        end
    elseif isArrived then
        if needEnterCave then
            distFS:SetText("|cffffbe44" .. ns.L["Below!"] .. "|r")
        else
            distFS:SetText("|cff00ff96" .. ns.L["Here!"] .. "|r")
        end
    elseif not target.sameContinent then
        distFS:SetText("|cff8899aa" .. ns.L["Far"] .. "|r")
    else
        distFS:SetText("|cffffffff" .. ns.FormatYards(target.dist) .. "|r")
    end

    local sub = ns.SafeString(target.subtext, "")
    if sub == "" and target.zoneName and target.zoneName ~= "" then
        sub = target.zoneName
    end
    if target.isEscort then
        local escTag = "|cffffa834[" .. ns.L["Escort"] .. "]|r"
        sub = (sub ~= "" and (escTag .. " " .. sub)) or escTag
    end
    if floorRel then
        local fTag = (floorRel.dir == "UP") and ("|cff00ff96▲ " .. ns.L["Upstairs"] .. "|r") or ("|cffffb84d▼ " .. ns.L["Lower Floor"] .. "|r")
        sub = (sub ~= "" and (fTag .. " • " .. sub)) or fTag
    elseif needEnterCave then
        sub = "|cffffbe44" .. ns.L["Enter Cave / Below"] .. "|r • " .. sub
    elseif needGoOutside then
        sub = "|cff4fd1ff" .. ns.L["Exit Outside"] .. "|r • " .. sub
    elseif isArrived and playerIndoors then
        sub = (sub ~= "" and (sub .. " • |cff8899aa" .. ns.L["Check above/below"] .. "|r")) or ("|cff8899aa" .. ns.L["Check above/below"] .. "|r")
    elseif target.loc and ns.QuestData and ns.QuestData.FormatLocationTag then
        local locTag = ns.QuestData.FormatLocationTag(target.loc)
        if locTag ~= "" then
            sub = (sub ~= "" and (locTag .. " " .. sub)) or locTag
        end
    end
    subFS:SetText(sub)

    if cachedRoute and cachedRoute.stepText and cachedRoute.stepText ~= "" and gpsFS and gpsModeBtn then
        local hasAlt = (cachedRoute.altSuggestion and cachedRoute.altSuggestion.shortText and cachedRoute.altSuggestion.shortText ~= "")
        local targetH = hasAlt and 86 or 72
        if frame:GetHeight() ~= targetH then
            frame:SetHeight(targetH)
        end
        gpsFS:SetText(cachedRoute.stepText)
        gpsFS:Show()
        if gpsEtaFS then
            if cachedRoute.etaText and cachedRoute.etaText ~= "" then
                gpsEtaFS:SetText("|cffd9f2ff" .. cachedRoute.etaText .. "|r")
                gpsEtaFS:Show()
            else
                gpsEtaFS:Hide()
            end
        end
        if gpsAltFS then
            if hasAlt then
                gpsAltFS:SetText(cachedRoute.altSuggestion.shortText)
                gpsAltFS:Show()
            else
                gpsAltFS:Hide()
            end
        end
        local isSafe = (cachedRoute.mode ~= "FAST")
        gpsModeTxt:SetText(isSafe and ("|cff00ff96" .. ns.L["Safe"] .. "|r") or ("|cffffd100" .. ns.L["Fast"] .. "|r"))
        gpsModeBtn:Show()
    else
        if frame:GetHeight() ~= 54 then
            frame:SetHeight(54)
        end
        if gpsFS then gpsFS:Hide() end
        if gpsEtaFS then gpsEtaFS:Hide() end
        if gpsAltFS then gpsAltFS:Hide() end
        if gpsModeBtn then gpsModeBtn:Hide() end
    end

    local hasSteer = (cachedRoute and cachedRoute.steerMap ~= nil and playerPos and cachedRoute.steerMap == playerPos.continentId)
    if (not target.sameContinent or target.bearing == nil) and not hasSteer then
        arrowTex:SetAlpha(0.35)
    else
        arrowTex:SetAlpha(1.0)
    end
end

local function OnCompassUpdate(self, elapsed)
    if not (ns.db and ns.db.compass and ns.db.compass.enabled) then
        self:Hide()
        return
    end

    targetCheckElapsed = targetCheckElapsed + (elapsed or 0)
    local playerPos = ns.QuestData and ns.QuestData.GetPlayerPosition() or nil

    -- Cleanly auto-hide inside dungeons/raids or whenever player map position is nil
    if not playerPos or (ns.db.compass.hideInInstances and ns.QuestData.IsInInstanceMap()) then
        cachedTarget = nil
        if self:IsShown() then
            self:Hide()
        end
        return
    end

    -- Refresh target & distance ~4.5x/sec ONLY when player moved, zone/indoors/route changed, or event dirtied it!
    if forceNextCheck or targetCheckElapsed >= 0.22 or not cachedTarget then
        targetCheckElapsed = 0
        local curIndoors = (type(IsIndoors) == "function") and ns.SafeBool(IsIndoors(), false) or false
        local curRouteRev = (ns.NavRouter and ns.NavRouter.GetRouteRevision) and ns.NavRouter.GetRouteRevision() or -1
        local px, py = playerPos.worldX, playerPos.worldY
        local moved = forceNextCheck
            or (not cachedTarget)
            or (lastCheckMap ~= playerPos.uiMapId)
            or (lastCheckIndoors ~= curIndoors)
            or (lastCheckRouteRev ~= curRouteRev)
            or (not lastCheckX) or (not px) or (not py)
            or ((px - lastCheckX) * (px - lastCheckX) + (py - lastCheckY) * (py - lastCheckY)) >= 2.25
        if moved then
            forceNextCheck = false
            arrowSettled = false
            lastCheckX, lastCheckY = px, py
            lastCheckMap, lastCheckIndoors, lastCheckRouteRev = playerPos.uiMapId, curIndoors, curRouteRev
            cachedTarget = ns.QuestData.GetCompassTarget(playerPos)
            NotifyCompassTargetChanged(cachedTarget)
            UpdateCompassDisplay(cachedTarget, playerPos)
        end
    end

    if not cachedTarget then
        return
    end

    -- Smooth arrow rotation: fast-skips ComputeVector & SetRotation when stationary & arrow already settled!
    if type(GetPlayerFacing) ~= "function" then
        return
    end
    local okF, facing = pcall(GetPlayerFacing)
    if not okF or type(facing) ~= "number" or ns.IsSecret(facing) then
        return
    end
    local px, py = playerPos.worldX, playerPos.worldY
    if arrowSettled and hasAngle
        and lastArrowFacing and math.abs(facing - lastArrowFacing) < 0.002
        and lastArrowX and px and py
        and math.abs(px - lastArrowX) < 0.25 and math.abs(py - lastArrowY) < 0.25 then
        return
    end

    local bearing, sameCont = nil, false
    if cachedRoute and cachedRoute.steerMap ~= nil and cachedRoute.steerX and cachedRoute.steerY
        and playerPos and playerPos.continentId == cachedRoute.steerMap
        and px and py then
        local dNorth = cachedRoute.steerX - px
        local dWest = cachedRoute.steerY - py
        if (dNorth * dNorth + dWest * dWest) > 9 then
            bearing = math.atan2(dWest, dNorth)
            sameCont = true
        end
    end
    if not sameCont then
        _, bearing, sameCont = ns.QuestData.ComputeVector(playerPos, cachedTarget.uiMapId, cachedTarget.x, cachedTarget.y)
    end
    if sameCont and type(bearing) == "number" then
        local rel = NormalizeAngle(bearing - facing)
        if not hasAngle then
            currentAngle = rel
            hasAngle = true
            arrowSettled = true
        else
            local diff = NormalizeAngle(rel - currentAngle)
            if math.abs(diff) < 0.002 then
                currentAngle = rel
                arrowSettled = true
            else
                local factor = math.min(1.0, (elapsed or 0.016) * 14.0)
                currentAngle = NormalizeAngle(currentAngle + diff * factor)
                arrowSettled = false
            end
        end
        lastArrowX, lastArrowY, lastArrowFacing = px, py, facing
        arrowTex:SetRotation(currentAngle)
    end
end

-- Separate lightweight driver frame so OnUpdate still detects leaving a dungeon even when compass frame is hidden!
local driverFrame = CreateFrame("Frame", "QuestPadCompassDriver")
local driverElapsed = 0

driverFrame:SetScript("OnUpdate", function(_, elapsed)
    if not frame or not (ns.db and ns.db.compass and ns.db.compass.enabled) then
        if frame and frame:IsShown() then frame:Hide() end
        return
    end
    if frame:IsShown() then
        OnCompassUpdate(frame, elapsed)
    else
        -- Poll very gently (0.5 Hz) while hidden; zone/quest events wake Compass immediately via ForceRefresh()
        driverElapsed = driverElapsed + (elapsed or 0)
        if driverElapsed >= 2.0 then
            driverElapsed = 0
            local playerPos = ns.QuestData and ns.QuestData.GetPlayerPosition() or nil
            if playerPos and not (ns.db.compass.hideInInstances and ns.QuestData.IsInInstanceMap()) then
                local target = ns.QuestData.GetCompassTarget(playerPos)
                if target then
                    cachedTarget = target
                    hasAngle = false
                    arrowSettled = false
                    forceNextCheck = false
                    lastCheckX, lastCheckY, lastCheckMap = playerPos.worldX, playerPos.worldY, playerPos.uiMapId
                    NotifyCompassTargetChanged(target)
                    UpdateCompassDisplay(target, playerPos)
                end
            end
        end
    end
end)

local function CreateCompassFrame()
    if frame then return frame end

    local f = CreateFrame("Frame", "QuestPadCompassFrame", UIParent, "BackdropTemplate")
    f:SetSize(324, 54)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetScript("OnDragStart", function(self)
        if ns.db and ns.db.compass and not ns.db.compass.locked then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if ns.db and ns.db.compass then
            ns.db.compass.point = ns.SafePoint(pt, "TOP")
            ns.db.compass.relPoint = ns.SafePoint(relPt, ns.db.compass.point)
            ns.db.compass.x = math.floor(ns.SafeNumber(x, 0) + 0.5)
            ns.db.compass.y = math.floor(ns.SafeNumber(y, -18) + 0.5)
        end
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            ns.PlayClickSound(true)
            if ns.Hub and ns.Hub.Toggle then
                ns.Hub.Toggle()
            end
        end
    end)
    f:SetScript("OnEnter", function(self)
        if not GameTooltip or not cachedTarget then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("QuestPad Compass", 0.31, 0.82, 1.0)
        GameTooltip:AddLine(ns.SafeString(cachedTarget.title, ""), 1, 1, 1, true)
        if cachedTarget.zoneName and cachedTarget.zoneName ~= "" then
            GameTooltip:AddLine(string.format("Zone: %s (%.1f, %.1f)",
                cachedTarget.zoneName, (cachedTarget.x or 0) * 100, (cachedTarget.y or 0) * 100), 0.75, 0.85, 0.95)
        end
        local cAvailTip = (cachedTarget.kind == "PICKUP" or cachedTarget.kind == "TURNIN") and ns.QuestData
            and ns.QuestData.GetNPCAvailabilityTip and ns.QuestData.GetNPCAvailabilityTip(cachedTarget.questId, cachedTarget.kind) or nil
        if cAvailTip then
            GameTooltip:AddLine("|cffffa834Heads up:|r " .. cAvailTip, 1.0, 0.72, 0.28, true)
        elseif cachedTarget.isEscort then
            if cachedTarget.kind == "PICKUP" then
                GameTooltip:AddLine("|cffffa834Escort Quest:|r NPC may be away if another player is escorting them", 1.0, 0.72, 0.28, true)
            else
                GameTooltip:AddLine("|cffffa834" .. ns.L["Escort Quest"] .. "|r", 1.0, 0.72, 0.28)
            end
        end
        if cachedTarget.loc and ns.QuestData and ns.QuestData.FormatLocationTooltipLine then
            local locLine = ns.QuestData.FormatLocationTooltipLine(cachedTarget.loc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if cachedRoute and cachedRoute.legs and #cachedRoute.legs > 0 then
            GameTooltip:AddLine(" ", 1, 1, 1)
            local mLbl = (cachedRoute.mode == "SAFE") and ("|cff00ff96" .. ns.L["Path: Safest / Common-Sense"] .. "|r") or ("|cffffd100" .. ns.L["Path: Shortest / Fastest"] .. "|r")
            local etaSuffix = (cachedRoute.etaText and cachedRoute.etaText ~= "") and ("  |cffffffffETA " .. cachedRoute.etaText .. "|r") or ""
            GameTooltip:AddLine("GPS Route (" .. mLbl .. ")" .. etaSuffix .. ":", 0.31, 0.85, 1.0)
            for li = 1, math.min(#cachedRoute.legs, 6) do
                local lg = cachedRoute.legs[li]
                local mark = (li == (cachedRoute.activeLegIdx or 1)) and "|cff00ff96> |r" or "  "
                local txt = ""
                if lg.kind == "WALK" then
                    txt = string.format("Walk / Road (%s)", ns.FormatYards(lg.yards or 0))
                elseif lg.kind == "FLIGHT" then
                    txt = string.format("Fly: %s -> %s", tostring(lg.fromName or "?"), tostring(lg.toName or "?"))
                elseif lg.kind == "BOAT" then
                    txt = string.format("Boat: %s -> %s", tostring(lg.fromName or "?"), tostring(lg.toName or "?"))
                elseif lg.kind == "ZEPPELIN" then
                    txt = string.format("Zeppelin: %s -> %s", tostring(lg.fromName or "?"), tostring(lg.toName or "?"))
                elseif lg.kind == "TRAM" then
                    txt = "Ride " .. tostring(lg.name or "Deeprun Tram")
                elseif lg.kind == "PORTAL" then
                    txt = "Take " .. tostring(lg.name or "Portal")
                elseif lg.kind == "TELEPORT" then
                    txt = "Cast " .. tostring(lg.name or "Teleport")
                end
                GameTooltip:AddLine(string.format("%s%d. %s", mark, li, txt), 0.88, 0.93, 1.0, true)
            end
            if cachedRoute.altSuggestion and cachedRoute.altSuggestion.tooltipText then
                GameTooltip:AddLine("Shortcut: " .. cachedRoute.altSuggestion.tooltipText, 1.0, 0.88, 0.45, true)
            end
            if cachedRoute.compare then
                local cmp = cachedRoute.compare
                GameTooltip:AddLine(" ", 1, 1, 1)
                GameTooltip:AddLine("|cff4fd1ff" .. ns.L["Route Comparison:"] .. "|r", 0.31, 0.82, 1.0)
                local costTxt = (cmp.estCopper and cmp.estCopper > 0) and (" (~" .. ns.FormatCopper(cmp.estCopper) .. ")") or " (|cff00ff96Free|r)"
                local actEta = (ns.NavRouter and ns.NavRouter.FormatETA and ns.NavRouter.FormatETA(cmp.activeSec)) or (cachedRoute.etaText or "")
                GameTooltip:AddLine(string.format("  |cff00ff96Active:|r %s — %s%s", cmp.activeKind or "Route", actEta, costTxt), 0.92, 0.96, 1.0)
                if cmp.hasFlight and type(cmp.walkOnlySec) == "number" and cmp.walkOnlySec > 0 then
                    local wEta = (ns.NavRouter and ns.NavRouter.FormatETA and ns.NavRouter.FormatETA(cmp.walkOnlySec)) or ""
                    if wEta ~= "" then
                        GameTooltip:AddLine(string.format("  |cff9fb4c8Walk Only:|r ~%s (|cff00ff96Free|r)", wEta), 0.76, 0.84, 0.92)
                    end
                end
            end
            if cachedRoute.maxDanger and cachedRoute.maxDanger >= 1 then
                if cachedRoute.maxDanger >= 2 then
                    local why = cachedRoute.hasHostileDanger and "hostile enemy guards" or ("Lv " .. tostring(cachedRoute.maxDangerLv or "?") .. "+ danger zone")
                    GameTooltip:AddLine("|cffff3838Hazard:|r Striped red path crosses " .. why .. " — stick to roads & avoid mobs!", 1.0, 0.35, 0.35, true)
                else
                    GameTooltip:AddLine("|cffff9428Caution:|r Striped orange path crosses Lv " .. tostring(cachedRoute.maxDangerLv or "?") .. "+ zone — watch for aggro.", 1.0, 0.62, 0.24, true)
                end
            end
            if cachedRoute.guideOverlay and cachedRoute.guideOverlay.steps then
                local gInf = cachedRoute.guideOverlay
                GameTooltip:AddLine(" ", 1, 1, 1)
                GameTooltip:AddLine("|cfff06cffQuest Guide (" .. tostring(gInf.chain or "Custom Path") .. "):|r", 0.94, 0.42, 1.0)
                for si = 1, #gInf.steps do
                    local st = gInf.steps[si]
                    local mk = (si == gInf.activeStep) and "|cff00ff96> |r" or ((si < gInf.activeStep) and "|cff667788v |r" or "  ")
                    GameTooltip:AddLine(string.format("%s%d. %s", mk, si, tostring(st.tip or "")), 0.92, 0.86, 1.0, true)
                end
            elseif cachedRoute.escortOverlay then
                GameTooltip:AddLine("|cffffaa33Escort Path:|r Orange trail marks " .. tostring(cachedRoute.escortOverlay.npcName or "Escort") .. "'s route.", 1.0, 0.72, 0.28, true)
            elseif cachedRoute.extraStepHint and cachedRoute.extraStepHint ~= "" then
                GameTooltip:AddLine("|cffd2a4ffSpecial Step:|r " .. tostring(cachedRoute.extraStepHint), 0.88, 0.82, 1.0, true)
            end
        end
        GameTooltip:AddLine(" ", 1, 1, 1)
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            local curBtns = ns.GetCursorClickIcons and ns.GetCursorClickIcons(18)
            local rIcon = (curBtns and curBtns.right) or pad.X
            GameTooltip:AddLine(rIcon .. " |cff00ff96Open QuestPad Hub (/qpad)|r", 0.85, 0.85, 0.85)
        else
            GameTooltip:AddLine("|cff4fd1ffLeft-Drag:|r Move Compass", 0.85, 0.85, 0.85)
            GameTooltip:AddLine("|cff00ff96Right-Click:|r Open QuestPad Hub (/qpad)", 0.85, 0.85, 0.85)
        end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- Left Accent Bar
    accentBar = f:CreateTexture(nil, "ARTWORK")
    accentBar:SetSize(3, 54)
    accentBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    accentBar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    accentBar:SetColorTexture(0.31, 0.82, 1.0, 0.9)

    -- Arrow Slot (anchored cleanly to top quest section so bottom GPS bar has crisp separation!)
    local arrowBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    arrowBg:SetSize(40, 40)
    arrowBg:SetPoint("TOPLEFT", f, "TOPLEFT", 9, -7)
    arrowBg:SetColorTexture(0.03, 0.04, 0.06, 0.75)

    arrowTex = f:CreateTexture(nil, "OVERLAY")
    arrowTex:SetSize(34, 34)
    arrowTex:SetPoint("CENTER", arrowBg, "CENTER", 0, 0)
    arrowTex:SetTexture("Interface\\AddOns\\QuestPad\\Icons\\compass_arrow.tga")

    -- Right-aligned distance badge (strictly bounded)
    distFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    distFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    distFS:SetWidth(52)
    distFS:SetJustifyH("RIGHT")
    ns.ClampFontString(distFS, true)

    -- Micro Tag ([PIN] / [AUTO] / [?]) — snug auto-width so there's no wasted gap before title!
    tagFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tagFS:SetPoint("TOPLEFT", arrowBg, "TOPRIGHT", 8, -1)
    tagFS:SetJustifyH("LEFT")
    ns.ClampFontString(tagFS, true)

    -- Quest Title (strictly clamped between tag and distance!)
    titleFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFS:SetPoint("LEFT", tagFS, "RIGHT", 5, 0)
    titleFS:SetPoint("RIGHT", distFS, "LEFT", -6, 0)
    titleFS:SetJustifyH("LEFT")
    ns.ClampFontString(titleFS, true)

    -- Objective Progress / Target Name (strictly clamped full right column!)
    subFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetPoint("TOPLEFT", tagFS, "BOTTOMLEFT", 0, -5)
    subFS:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    subFS:SetJustifyH("LEFT")
    subFS:SetTextColor(0.80, 0.86, 0.92, 1.0)
    ns.ClampFontString(subFS, true)

    -- 1-Click Safe / Fast GPS Mode Toggle Pill (anchored cleanly to Row 3 so optional Alt Shortcut fits below!)
    gpsModeBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    gpsModeBtn:SetSize(38, 15)
    gpsModeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -7, -52)
    ns.ApplyBackdropStyle(gpsModeBtn, ns.BACKDROP_CLASSIC_CARD, 0.08, 0.13, 0.20, 0.95, 0.30, 0.65, 0.85, 0.85)
    gpsModeTxt = gpsModeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gpsModeTxt:SetPoint("CENTER", 0, 0)
    gpsModeTxt:SetText("|cff00ff96" .. ns.L["Safe"] .. "|r")
    gpsModeBtn:SetScript("OnClick", function()
        if ns.NavRouter and ns.NavRouter.SetMode then
            ns.PlayClickSound(true)
            local nxt = (ns.NavRouter.GetMode() == "SAFE") and "FAST" or "SAFE"
            ns.NavRouter.SetMode(nxt)
            Compass.ForceRefresh()
        end
    end)
    gpsModeBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cff4fd1ffToggle GPS Mode|r", 1, 1, 1)
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            GameTooltip:AddLine(pad.A .. " Switch between |cff00ff96Safest / Common-Sense|r (roads, avoids high-level zones & enemy towns) and |cffffd100Shortest / Fastest|r.", 0.85, 0.92, 1.0, true)
        else
            GameTooltip:AddLine("Click to switch between |cff00ff96Safest / Common-Sense|r (roads, avoids high-level zones & enemy towns) and |cffffd100Shortest / Fastest|r.", 0.85, 0.92, 1.0, true)
        end
        GameTooltip:Show()
    end)
    gpsModeBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    gpsModeBtn:Hide()

    -- Live Estimated Time to Destination (ETA) Badge (sits neatly left of Safe/Fast pill)
    gpsEtaFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gpsEtaFS:SetPoint("RIGHT", gpsModeBtn, "LEFT", -6, 0)
    gpsEtaFS:SetWidth(48)
    gpsEtaFS:SetJustifyH("RIGHT")
    ns.ClampFontString(gpsEtaFS, true)
    gpsEtaFS:Hide()

    -- Turn-by-Turn GPS Instruction Strip (Row 3 of Compass — always party-safe universal route!)
    gpsFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gpsFS:SetPoint("TOPLEFT", f, "TOPLEFT", 9, -54)
    gpsFS:SetPoint("RIGHT", gpsEtaFS, "LEFT", -6, 0)
    gpsFS:SetJustifyH("LEFT")
    ns.ClampFontString(gpsFS, true)
    gpsFS:Hide()

    -- Optional Alternate Shortcut Suggestion Strip (Row 4 — Hearthstone / Astral Recall / Class Teleports / Party Portals)
    gpsAltFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gpsAltFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 9, 5)
    gpsAltFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 5)
    gpsAltFS:SetJustifyH("LEFT")
    ns.ClampFontString(gpsAltFS, true)
    gpsAltFS:Hide()

    f:Hide()
    frame = f
    return f
end

function Compass.ApplySettings()
    if not frame or not (ns.db and ns.db.compass) then return end
    local cfg = ns.db.compass
    local a = ns.ClampAlpha(cfg.alpha, 0.25)
    local bgA = (a >= 0.99) and 1.0 or math.max(0.90, a)
    ns.ApplyBackdropStyle(frame, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.06, 0.09, bgA, 0.31, 0.82, 1.0, 0.85)
    frame:SetAlpha(a)
    frame:SetScale(ns.ClampScale(cfg.scale))
    local pt = ns.SafePoint(cfg.point, "TOP")
    local relPt = ns.SafePoint(cfg.relPoint, pt)
    frame:ClearAllPoints()
    frame:SetPoint(pt, UIParent, relPt, ns.SafeNumber(cfg.x, 0), ns.SafeNumber(cfg.y, -18))

    if not cfg.enabled then
        frame:Hide()
    else
        Compass.ForceRefresh()
    end
end

function Compass.ForceRefresh()
    targetCheckElapsed = 10
    driverElapsed = 10
    forceNextCheck = true
    arrowSettled = false
    if not frame or not (ns.db and ns.db.compass and ns.db.compass.enabled) then return end
    local playerPos = ns.QuestData and ns.QuestData.GetPlayerPosition() or nil
    if not playerPos or (ns.db.compass.hideInInstances and ns.QuestData.IsInInstanceMap()) then
        cachedTarget = nil
        frame:Hide()
        return
    end
    forceNextCheck = false
    lastCheckX, lastCheckY, lastCheckMap = playerPos.worldX, playerPos.worldY, playerPos.uiMapId
    lastCheckRouteRev = (ns.NavRouter and ns.NavRouter.GetRouteRevision) and ns.NavRouter.GetRouteRevision() or -1
    cachedTarget = ns.QuestData.GetCompassTarget(playerPos)
    UpdateCompassDisplay(cachedTarget, playerPos)
end

ns.RegisterCallback("ZONE_CHANGED_NEW_AREA", function()
    Compass.ForceRefresh()
end)

ns.RegisterCallback("PLAYER_ENTERING_WORLD", function()
    Compass.ForceRefresh()
end)

ns.RegisterCallback("PLAYER_LOGIN", function()
    CreateCompassFrame()
    Compass.ApplySettings()
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    Compass.ForceRefresh()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    hasAngle = false
    Compass.ForceRefresh()
end)
