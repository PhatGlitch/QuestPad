local _, ns = ...

local PreviewCard = {}
ns.PreviewCard = PreviewCard

local tooltipCard = nil
local tooltipHooked = false
local stickyOwner = nil -- e.g. QuestMapFrame.DetailsFrame while viewing details on main map
local DEFAULT_OBJECT_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local DEFAULT_QUEST_ICON = "Interface\\AddOns\\QuestPad\\Icons\\map_available.tga"

local function Is3DEnabled()
    return not (ns.db and ns.db.style and ns.db.style.show3DPreview == false)
end

--------------------------------------------------------------------------------
-- Reusable Live Rotating 3D PlayerModel Stage (with Safe Fallback Icon)
--------------------------------------------------------------------------------
local function CreateModelStage(parent, width, height)
    local stage = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    stage:SetSize(width, height)
    ns.ApplyBackdropStyle(stage, ns.BACKDROP_CLASSIC_CARD, 0.03, 0.04, 0.07, 0.95, 0.25, 0.40, 0.55, 0.65)

    -- Subtle radial/vertical vignette feel behind 3D model
    local bgGrad = stage:CreateTexture(nil, "BACKGROUND", nil, 1)
    bgGrad:SetAllPoints(stage)
    bgGrad:SetColorTexture(0.06, 0.09, 0.14, 0.55)

    local okM, model = pcall(CreateFrame, "PlayerModel", nil, stage)
    if not okM then
        model = nil
    end
    if model then
        model:SetPoint("TOPLEFT", stage, "TOPLEFT", 2, -2)
        model:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -2, 2)
        model:Hide()
    end

    local iconHolder = CreateFrame("Frame", nil, stage)
    iconHolder:SetSize(math.min(48, width - 16), math.min(48, height - 16))
    iconHolder:SetPoint("CENTER", stage, "CENTER", 0, 0)
    local iconTex = iconHolder:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints(iconHolder)
    iconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    iconHolder:Hide()

    stage.model = model
    stage.iconHolder = iconHolder
    stage.iconTex = iconTex
    stage._npcId = nil
    stage._facing = 0.32
    stage._probeTime = 0
    stage._verified = false
    stage._fallbackIcon = DEFAULT_QUEST_ICON

    stage:SetScript("OnUpdate", function(self, elapsed)
        if not self:IsShown() or not self.model or not self._npcId then return end
        local dt = elapsed or 0.016

        -- Gentle turntable rotation
        self._facing = (self._facing or 0.32) + dt * 0.42
        if self._facing > 6.283185 then
            self._facing = self._facing - 6.283185
        end
        if type(self.model.SetFacing) == "function" then
            pcall(self.model.SetFacing, self.model, self._facing)
        end

        -- Verify model loaded (reject Blizzard invisible placeholder 130737)
        if not self._verified then
            self._probeTime = (self._probeTime or 0) + dt
            local fid = nil
            if type(self.model.GetModelFileID) == "function" then
                local okF, raw = pcall(self.model.GetModelFileID, self.model)
                if okF and type(raw) == "number" and not ns.IsSecret(raw) then
                    fid = raw
                end
            end
            if fid and fid > 0 and fid ~= 130737 then
                self._verified = true
                self.iconHolder:Hide()
                self.model:Show()
            elseif fid == 130737 or self._probeTime >= 1.35 then
                -- Invisible/missing 3D creature model -> cleanly display crisp 2D fallback icon
                self._verified = true
                self._npcId = nil
                if type(self.model.ClearModel) == "function" then
                    pcall(self.model.ClearModel, self.model)
                end
                self.model:Hide()
                self.iconTex:SetTexture(self._fallbackIcon or DEFAULT_QUEST_ICON)
                self.iconHolder:Show()
            end
        end
    end)

    function stage:ShowNpc(npcId, fallbackIcon)
        self._fallbackIcon = fallbackIcon or DEFAULT_QUEST_ICON
        if not npcId or type(npcId) ~= "number" or npcId <= 0 or not self.model then
            self:ShowIcon(self._fallbackIcon)
            return
        end
        if self._npcId == npcId and self.model:IsShown() then
            return
        end
        self._npcId = npcId
        self._facing = 0.32
        self._probeTime = 0
        self._verified = false

        self.iconTex:SetTexture(self._fallbackIcon)
        self.iconHolder:Show()
        self.model:Show()
        pcall(self.model.ClearModel, self.model)
        local okSet, accepted = pcall(self.model.SetCreature, self.model, npcId)
        if not okSet or accepted == false then
            self:ShowIcon(self._fallbackIcon)
            return
        end
        if type(self.model.SetPortraitZoom) == "function" then
            pcall(self.model.SetPortraitZoom, self.model, 0.16)
        end
        if type(self.model.SetCamDistanceScale) == "function" then
            pcall(self.model.SetCamDistanceScale, self.model, 1.15)
        end
        if type(self.model.SetPosition) == "function" then
            pcall(self.model.SetPosition, self.model, 0, 0, -0.05)
        end
        if type(self.model.SetFacing) == "function" then
            pcall(self.model.SetFacing, self.model, self._facing)
        end
    end

    function stage:ShowIcon(tex)
        self._npcId = nil
        self._verified = true
        if self.model then
            pcall(self.model.ClearModel, self.model)
            self.model:Hide()
        end
        self.iconTex:SetTexture(tex or DEFAULT_QUEST_ICON)
        self.iconHolder:Show()
    end

    function stage:Clear()
        self._npcId = nil
        self._verified = false
        if self.model then
            pcall(self.model.ClearModel, self.model)
            self.model:Hide()
        end
        self.iconHolder:Hide()
    end

    return stage
end

--------------------------------------------------------------------------------
-- 1) Floating Tooltip Companion 3D Card (Tracker, Party Quests, World Map, Hub)
--------------------------------------------------------------------------------
-- Forward-declare file-local layout helpers so they NEVER leak into _G
local SafeFrameRect, RectsOverlap, GetOpenBlizzMenuFrame, DockCardToTooltip
local SafeFrameRect, RectsOverlap, GetOpenBlizzMenuFrame, DockCardToTooltip

local function EnsureTooltipCard()
    if tooltipCard then return tooltipCard end

    local f = CreateFrame("Frame", "QuestPadPreviewCard", UIParent, "BackdropTemplate")
    f:SetSize(146, 174)
    f:SetFrameStrata("TOOLTIP")
    f:SetClampedToScreen(true)

    local stripe = f:CreateTexture(nil, "ARTWORK")
    stripe:SetHeight(2)
    stripe:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    stripe:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    stripe:SetColorTexture(0.31, 0.82, 1.0, 0.95)
    f.stripe = stripe

    local roleFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    roleFS:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6)
    roleFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -6)
    roleFS:SetJustifyH("CENTER")
    ns.ClampFontString(roleFS, true)
    f.roleFS = roleFS

    local stage = CreateModelStage(f, 130, 108)
    stage:SetPoint("TOP", f, "TOP", 0, -21)
    f.stage = stage

    local nameFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameFS:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 0, -5)
    nameFS:SetPoint("TOPRIGHT", stage, "BOTTOMRIGHT", 0, -5)
    nameFS:SetJustifyH("CENTER")
    ns.ClampFontString(nameFS, true)
    f.nameFS = nameFS

    local subFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetPoint("TOPLEFT", nameFS, "BOTTOMLEFT", 0, -2)
    subFS:SetPoint("TOPRIGHT", nameFS, "BOTTOMRIGHT", 0, -2)
    subFS:SetJustifyH("CENTER")
    subFS:SetTextColor(0.65, 0.74, 0.84, 1.0)
    ns.ClampFontString(subFS, true)
    f.subFS = subFS

    -- Bottom Item Icon Strip (up to 4 quest item icons)
    f.itemSlots = {}
    for i = 1, 4 do
        local slot = CreateFrame("Frame", nil, f, "BackdropTemplate")
        slot:SetSize(24, 24)
        ns.ApplyBackdropStyle(slot, ns.BACKDROP_CLASSIC_CARD, 0.08, 0.10, 0.14, 0.95, 0.95, 0.80, 0.30, 0.75)
        local tex = slot:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", slot, "TOPLEFT", 2, -2)
        tex:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, 2)
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        slot.tex = tex
        slot:Hide()
        f.itemSlots[i] = slot
    end

    f:Hide()
    tooltipCard = f

    -- Forward-declared local helpers (assigned below; kept strictly file-local to avoid _G pollution)
    -- See definitions immediately after EnsureTooltipCard()
    -- Live WorldMap overlap guard (zero idle CPU — only runs while PreviewCard AND WorldMapFrame are shown!)
    local guardElapsed = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
        guardElapsed = guardElapsed + (elapsed or 0.016)
        if guardElapsed < 0.06 then return end
        guardElapsed = 0

        local cL, cR, cB, cT = SafeFrameRect(self)
        if not cL then return end

        -- 1) If GameTooltip is shown and overlaps PreviewCard (e.g. SelectQuestButton fired 1 frame before GameTooltip:Show or tooltip grew taller), re-dock beside GameTooltip!
        if GameTooltip and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) and GameTooltip:IsShown() then
            local tL, tR, tB, tT = SafeFrameRect(GameTooltip)
            if tL and RectsOverlap(cL, cR, cB, cT, tL, tR, tB, tT, 2) then
                DockCardToTooltip(self, GameTooltip, { dockSide = "MAP_TOOLTIP" })
                return
            end
        end

        -- 2) If a Blizzard Context Menu (e.g. More -> Track Quest / Share / Abandon) opens and overlaps PreviewCard, re-dock clear of it!
        local openMenu = GetOpenBlizzMenuFrame()
        if openMenu then
            local mL, mR, mB, mT = SafeFrameRect(openMenu)
            if mL and RectsOverlap(cL, cR, cB, cT, mL, mR, mB, mT, 4) then
                DockCardToTooltip(self, self._lastAnchor or WorldMapFrame, self._lastDockOpts or { dockSide = "MAP_SIDEBAR" })
            end
        end
    end)

    -- Strictly HookScript on GameTooltip (NEVER SetScript!) so card auto-hides with tooltip
    if GameTooltip and not tooltipHooked then
        tooltipHooked = true
        pcall(GameTooltip.HookScript, GameTooltip, "OnHide", function()
            if tooltipCard and tooltipCard:IsShown() and not stickyOwner then
                tooltipCard:Hide()
                tooltipCard.stage:Clear()
            end
        end)
    end

    return f
end

SafeFrameRect = function(f)
    if not f or type(f.IsShown) ~= "function" then return nil end
    local okS, shown = pcall(f.IsShown, f)
    if not okS or not shown then return nil end
    local okL, l = pcall(f.GetLeft, f)
    local okR, r = pcall(f.GetRight, f)
    local okB, b = pcall(f.GetBottom, f)
    local okT, t = pcall(f.GetTop, f)
    if not (okL and okR and okB and okT) then return nil end
    if ns.IsSecret(l) or ns.IsSecret(r) or ns.IsSecret(b) or ns.IsSecret(t) then return nil end
    if type(l) ~= "number" or type(r) ~= "number" or type(b) ~= "number" or type(t) ~= "number" then return nil end
    if r <= l or t <= b then return nil end
    return l, r, b, t
end

RectsOverlap = function(l1, r1, b1, t1, l2, r2, b2, t2, pad)
    local p = pad or 2
    return (l1 < (r2 + p)) and ((r1 + p) > l2) and (b1 < (t2 + p)) and ((t1 + p) > b2)
end

GetOpenBlizzMenuFrame = function()
    if Menu and type(Menu.GetManager) == "function" then
        local okM, mgr = pcall(Menu.GetManager)
        if okM and mgr and type(mgr.GetOpenMenu) == "function" then
            local okO, openMenu = pcall(mgr.GetOpenMenu, mgr)
            if okO and openMenu and not ns.IsSecret(openMenu)
                and not (openMenu.IsForbidden and openMenu:IsForbidden())
                and type(openMenu.IsShown) == "function" and openMenu:IsShown() then
                return openMenu
            end
        end
    end
    local dd = _G["DropDownList1"]
    if dd and not ns.IsSecret(dd) and not (dd.IsForbidden and dd:IsForbidden())
        and type(dd.IsShown) == "function" and dd:IsShown() then
        return dd
    end
    return nil
end

DockCardToTooltip = function(card, anchorTooltip, opts)
    opts = opts or {}
    local tt = anchorTooltip or GameTooltip
    card._lastAnchor = tt
    card._lastDockOpts = opts
    card:ClearAllPoints()

    local uiRight = (UIParent and UIParent.GetRight and ns.SafeNumber(UIParent:GetRight(), 1200)) or 1200
    local uiTop = (UIParent and UIParent.GetTop and ns.SafeNumber(UIParent:GetTop(), 900)) or 900
    local cardW = ns.SafeNumber(card:GetWidth(), 146)
    local cardH = ns.SafeNumber(card:GetHeight(), 180)

    -- Collect active Blizzard context menu rect (e.g. WorldMap Quest More menu: Track / Share / Abandon)
    local openMenu = GetOpenBlizzMenuFrame()
    local ml, mr, mb, mt = SafeFrameRect(openMenu)

    if tt and not (tt.IsForbidden and tt:IsForbidden()) and type(tt.IsShown) == "function" and tt:IsShown() then
        local ttLeft, ttRight, ttBottom, ttTop = SafeFrameRect(tt)
        ttLeft = ttLeft or 0
        ttRight = ttRight or 0
        ttBottom = ttBottom or 0
        ttTop = ttTop or 0

        if opts.dockSide == "MAP_SIDEBAR" then
            -- Beside Blizzard's World Map Quest Details sidebar:
            -- Dock at BOTTOMRIGHT of WorldMapFrame so Blizzard's top-right More context menu
            -- (Track Quest / Share / Abandon) and top Compass are NEVER overlapped!
            local wmL, wmR, wmB, wmT = SafeFrameRect(WorldMapFrame)
            if wmR then
                local rightOk = (uiRight - wmR) >= (cardW + 10)
                if rightOk then
                    local cL, cR = wmR + 8, wmR + 8 + cardW
                    local cB, cT = wmB + 16, wmB + 16 + cardH
                    if ml and RectsOverlap(cL, cR, cB, cT, ml, mr, mb, mt, 4) then
                        -- Anchor via UIParent coordinates (never anchor directly to Blizzard's pooled menu frame)
                        if (uiRight - mr) >= (cardW + 10) then
                            card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", mr + 6, mb)
                        elseif (wmT - mt) >= (cardH + 10) then
                            card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", ml, mt + 6)
                        else
                            card:SetPoint("TOPRIGHT", WorldMapFrame, "TOPLEFT", -8, -36)
                        end
                    else
                        card:SetPoint("BOTTOMLEFT", WorldMapFrame, "BOTTOMRIGHT", 8, 16)
                    end
                elseif wmL and wmL >= (cardW + 10) then
                    card:SetPoint("BOTTOMRIGHT", WorldMapFrame, "BOTTOMLEFT", -8, 16)
                else
                    card:SetPoint("BOTTOMLEFT", WorldMapFrame, "BOTTOMRIGHT", 8, 16)
                end
            elseif ttLeft >= (cardW + 12) then
                card:SetPoint("BOTTOMRIGHT", tt, "BOTTOMLEFT", -8, 16)
            else
                card:SetPoint("BOTTOMLEFT", tt, "BOTTOMRIGHT", 8, 16)
            end
        elseif opts.dockSide == "MAP_TOOLTIP" then
            -- Beside a World Map / Quest Log hover tooltip:
            -- Pick the first placement around the tooltip that stays on-screen AND does not overlap
            -- the tooltip, WorldMapFrame (when tooltip is outside it), or any open Blizzard menu!
            local wmL, wmR, wmB, wmT = SafeFrameRect(WorldMapFrame)
            local ttOutsideMapRight = (wmR ~= nil) and (ttLeft >= (wmR - 8))
            local candidates = {
                -- 1) Right of tooltip
                { pt = "TOPLEFT",     rel = "TOPRIGHT",    ox = 6,  oy = 0,  l = ttRight + 6,         r = ttRight + 6 + cardW, b = ttTop - cardH,       t = ttTop },
                -- 2) Below tooltip (cleanly under Quest Log tooltip, never colliding with WorldMap or top Compass!)
                { pt = "TOPLEFT",     rel = "BOTTOMLEFT",  ox = 0,  oy = -6, l = ttLeft,              r = ttLeft + cardW,      b = ttBottom - 6 - cardH, t = ttBottom - 6 },
                -- 3) Above tooltip
                { pt = "BOTTOMLEFT",  rel = "TOPLEFT",     ox = 0,  oy = 6,  l = ttLeft,              r = ttLeft + cardW,      b = ttTop + 6,           t = ttTop + 6 + cardH },
                -- 4) Left of tooltip (skip if it would cover WorldMap Quest Log unless no other spot fits)
                { pt = "TOPRIGHT",    rel = "TOPLEFT",     ox = -6, oy = 0,  l = ttLeft - 6 - cardW,  r = ttLeft - 6,          b = ttTop - cardH,       t = ttTop, avoidMap = ttOutsideMapRight },
            }
            local chosen = nil
            for i = 1, #candidates do
                local c = candidates[i]
                local inScreen = (c.l >= 4) and (c.r <= (uiRight - 4)) and (c.b >= 4) and (c.t <= (uiTop - 4))
                local hitsMenu = ml and RectsOverlap(c.l, c.r, c.b, c.t, ml, mr, mb, mt, 4)
                local hitsMap = c.avoidMap and wmL and RectsOverlap(c.l, c.r, c.b, c.t, wmL, wmR, wmB, wmT, 2)
                if inScreen and not hitsMenu and not hitsMap then
                    chosen = c
                    break
                end
            end
            if not chosen then
                -- Relax map-avoidance / tight top/bottom margin, still avoiding tooltip itself!
                for i = 1, #candidates do
                    local c = candidates[i]
                    local inScreen = (c.l >= 2) and (c.r <= (uiRight - 2)) and (c.b >= 2) and (c.t <= (uiTop - 2))
                    if inScreen then
                        chosen = c
                        break
                    end
                end
            end
            chosen = chosen or candidates[2]
            card:SetPoint(chosen.pt, tt, chosen.rel, chosen.ox, chosen.oy)
        elseif ttLeft >= (cardW + 12) then
            card:SetPoint("TOPRIGHT", tt, "TOPLEFT", -4, 0)
        elseif (uiRight - ttRight) >= (cardW + 10) then
            card:SetPoint("TOPLEFT", tt, "TOPRIGHT", 4, 0)
        else
            card:SetPoint("TOPRIGHT", tt, "TOPLEFT", -4, 0)
        end
    else
        card:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function PopulateTooltipCard(card, role, roleColor, nameText, subText, npcId, fallbackIcon, items)
    local r = (roleColor and roleColor[1]) or 0.31
    local g = (roleColor and roleColor[2]) or 0.82
    local b = (roleColor and roleColor[3]) or 1.0

    local a = (ns.db and ns.db.tracker and ns.db.tracker.alpha) or 0.92
    local bgA = (a >= 0.99) and 1.0 or math.max(0.92, a)
    ns.ApplyBackdropStyle(card, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.05, 0.08, bgA, r, g, b, 0.85)
    card.stripe:SetColorTexture(r, g, b, 0.95)
    card.roleFS:SetTextColor(r, g, b, 1.0)
    card.roleFS:SetText(ns.L[role or "QUEST PREVIEW"])
    card.nameFS:SetText(ns.SafeString(nameText, ""))
    card.subFS:SetText(ns.SafeString(subText, ""))

    if npcId and npcId > 0 then
        card.stage:ShowNpc(npcId, fallbackIcon)
    else
        card.stage:ShowIcon(fallbackIcon)
    end

    local numItems = (type(items) == "table") and math.min(4, #items) or 0
    for i = 1, 4 do
        card.itemSlots[i]:Hide()
    end
    if numItems > 0 then
        local totalW = numItems * 24 + (numItems - 1) * 5
        local startX = -totalW * 0.5 + 12
        for i = 1, numItems do
            local slot = card.itemSlots[i]
            slot:ClearAllPoints()
            slot:SetPoint("BOTTOM", card, "BOTTOM", startX + (i - 1) * 29, 8)
            slot.tex:SetTexture(items[i].icon or 134400)
            slot:Show()
        end
        card:SetHeight(196)
    else
        card:SetHeight(168)
    end
end

function PreviewCard.ShowForQuest(anchorTooltip, questId, opts)
    if not Is3DEnabled() then return end
    if type(questId) ~= "number" or questId <= 0 then return end
    if not (ns.QuestData and ns.QuestData.GetQuestVisuals) then return end

    opts = opts or {}
    local vis = ns.QuestData.GetQuestVisuals(questId, opts.isComplete, opts.kindHint)
    if not vis then return end

    local npc = vis.primaryNpc
    local firstItem = vis.items and vis.items[1]
    local obj = vis.object
    if not npc and not firstItem and not obj then return end

    local card = EnsureTooltipCard()
    if npc then
        local sub = npc.levelText or ""
        if npc.rankLabel and npc.rankLabel ~= "" then
            sub = (sub ~= "" and (sub .. " " .. npc.rankLabel)) or npc.rankLabel
        end
        if sub == "" then
            sub = (opts.kindHint == "PICKUP") and "Accept Quest"
                or (opts.isComplete and "Ready to Turn In" or "Quest Target")
        end
        local fb = (firstItem and firstItem.icon) or (opts.kindHint == "PICKUP" and "Interface\\AddOns\\QuestPad\\Icons\\map_available.tga")
            or (opts.isComplete and "Interface\\AddOns\\QuestPad\\Icons\\map_turnin.tga")
            or "Interface\\AddOns\\QuestPad\\Icons\\map_objective.tga"
        stickyOwner = opts.stickyOwner or nil
        card:Show()
        PopulateTooltipCard(card, npc.role, npc.roleColor, npc.name, sub, npc.npcId, fb, vis.items)
        DockCardToTooltip(card, anchorTooltip, opts)
        return
    elseif firstItem then
        stickyOwner = opts.stickyOwner or nil
        card:Show()
        PopulateTooltipCard(card, firstItem.role or "QUEST ITEM", { 1.0, 0.83, 0.28 }, firstItem.name, "Quest Item", nil, firstItem.icon, vis.items)
        DockCardToTooltip(card, anchorTooltip, opts)
        return
    elseif obj then
        stickyOwner = opts.stickyOwner or nil
        card:Show()
        PopulateTooltipCard(card, obj.role or "OBJECT", { 1.0, 0.83, 0.28 }, obj.name, "World Object", nil, DEFAULT_OBJECT_ICON, vis.items)
        DockCardToTooltip(card, anchorTooltip, opts)
        return
    end

    stickyOwner = opts.stickyOwner or nil
    card:Show()
    DockCardToTooltip(card, anchorTooltip, opts)
end

function PreviewCard.ShowForSpawn(anchorTooltip, spawnData)
    if not Is3DEnabled() or type(spawnData) ~= "table" then return end
    local card = EnsureTooltipCard()
    stickyOwner = nil

    local items = {}
    if type(spawnData.itemId) == "number" and spawnData.itemId > 0 and ns.QuestData and ns.QuestData.GetItemIcon then
        local tex = ns.QuestData.GetItemIcon(spawnData.itemId)
        if tex then
            table.insert(items, { itemId = spawnData.itemId, icon = tex })
        end
    end

    local isObj = (spawnData.spawnType == "object")
    local role = spawnData.badge
        or (isObj and "QUEST OBJECT" or (spawnData.isVendor and "VENDOR" or (spawnData.spawnType == "loot" and "DROPS ITEM" or "TARGET MOB")))
    local col = (type(spawnData.badgeColor) == "table" and spawnData.badgeColor)
        or (isObj and { 1.0, 0.83, 0.28 }
        or (spawnData.isVendor and { 0.0, 1.0, 0.59 }
        or (spawnData.spawnType == "loot" and { 0.31, 0.82, 1.0 } or { 1.0, 0.45, 0.36 })))

    local sub = spawnData.levelText or ""
    if spawnData.rankLabel and spawnData.rankLabel ~= "" then
        sub = (sub ~= "" and (sub .. " " .. spawnData.rankLabel)) or spawnData.rankLabel
    end
    if sub == "" and isObj then sub = ns.L["Interactive Object"] end

    local displayName = spawnData.npcName or spawnData.name or "Quest Target"
    local npcId = (not isObj and type(spawnData.npcId) == "number" and spawnData.npcId > 0) and spawnData.npcId or nil
    local fb = (items[1] and items[1].icon) or (isObj and DEFAULT_OBJECT_ICON or "Interface\\AddOns\\QuestPad\\Icons\\map_objective.tga")
    card:Show()
    PopulateTooltipCard(card, role, col, displayName, sub, npcId, fb, items)
    DockCardToTooltip(card, anchorTooltip, { dockSide = "MAP_TOOLTIP" })
end

function PreviewCard.Hide(force)
    if stickyOwner and not force and type(stickyOwner.IsShown) == "function" and stickyOwner:IsShown() then
        return
    end
    stickyOwner = nil
    if tooltipCard and tooltipCard:IsShown() then
        tooltipCard:Hide()
        tooltipCard.stage:Clear()
    end
end

--------------------------------------------------------------------------------
-- 1b) Main World Map Quest List & Details Integration (100% Zero-Taint Post-Hooks)
--------------------------------------------------------------------------------
local hookedMapGlobals = false
local hookedTitleMixin = false
local hookedDetailsFrame = false
local hookedQuestMap = false
local hookedWorldMap = false
local hookedMapTooltip = false
local hookedSelectQuest = false
local mapDetailQuestId = nil

local function IsQuestCompleteSafe(qid)
    if type(qid) ~= "number" or qid <= 0 then return false end
    if ns.QuestData and ns.QuestData.GetQuestById then
        local q = ns.QuestData.GetQuestById(qid)
        if q then return q.isComplete and true or false end
    end
    if C_QuestLog and type(C_QuestLog.IsComplete) == "function" then
        local ok, done = pcall(C_QuestLog.IsComplete, qid)
        if ok and not ns.IsSecret(done) then return done == true end
    end
    return false
end

local function ExtractQuestIdFromFrame(f)
    if type(f) ~= "table" then return 0 end
    local qid = ns.SafeNumber(f.questID or f.questId, 0)
    if qid > 0 then return qid end
    if type(f.GetQuestID) == "function" then
        local ok, got = pcall(f.GetQuestID, f)
        if ok then qid = ns.SafeNumber(got, 0) end
        if qid > 0 then return qid end
    end
    if type(f.info) == "table" then
        qid = ns.SafeNumber(f.info.questID or f.info.questId, 0)
        if qid > 0 then return qid end
    end
    return 0
end

local function IsDescendantOf(frame, ancestor)
    if type(frame) ~= "table" or type(ancestor) ~= "table" then return false end
    local cur = frame
    for _ = 1, 12 do
        if cur == ancestor then return true end
        if type(cur.GetParent) ~= "function" then break end
        local ok, p = pcall(cur.GetParent, cur)
        if not ok or not p or ns.IsSecret(p) then break end
        cur = p
    end
    return false
end

local function TooltipHasText(tooltip, needle)
    if not tooltip or type(needle) ~= "string" then return false end
    local tName = tooltip.GetName and tooltip:GetName()
    if not tName or ns.IsSecret(tName) then return false end
    local num = tooltip.NumLines and tooltip:NumLines() or 0
    if ns.IsSecret(num) or type(num) ~= "number" then return false end
    for i = 1, math.min(num, 24) do
        local fs = _G[tName .. "TextLeft" .. i]
        if fs and type(fs.GetText) == "function" then
            local ok, txt = pcall(fs.GetText, fs)
            if ok and type(txt) == "string" and not ns.IsSecret(txt) and string.find(txt, needle, 1, true) then
                return true
            end
        end
    end
    return false
end

local function ResolveQuestFromMapTooltip(tooltip)
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) or not tooltip:IsShown() then return nil, false, nil end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return nil, false, nil end
    local okO, owner = pcall(tooltip.GetOwner, tooltip)
    if not okO or type(owner) ~= "table" or ns.IsSecret(owner) or (owner.IsForbidden and owner:IsForbidden()) then
        return nil, false, nil
    end

    -- Skip QuestPad's own map pins (they already render full QuestPad tooltip + 3D preview!)
    if owner._data and owner._data.questId then return nil, false, nil end
    if not IsDescendantOf(owner, WorldMapFrame) then return nil, false, nil end

    -- 1) Direct questID on Blizzard map pin / sidebar button
    local qid = ExtractQuestIdFromFrame(owner)

    -- 2) Fallback: parse Line 1 title (e.g. "[20] A Lost Master") when Blizzard crosshair hits QuestPOIFrame/QuestBlob
    if qid <= 0 then
        local tName = tooltip.GetName and tooltip:GetName()
        local fs1 = (tName and not ns.IsSecret(tName)) and _G[tName .. "TextLeft1"] or nil
        if fs1 and type(fs1.GetText) == "function" then
            local okT, raw = pcall(fs1.GetText, fs1)
            if okT and type(raw) == "string" and not ns.IsSecret(raw) and raw ~= "" then
                local clean = raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                clean = clean:gsub("^%s*%[[^%]]+%]%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
                if clean ~= "" and ns.QuestData then
                    -- Check active quests first (exact match)
                    local active = ns.QuestData.GetActiveQuests(false)
                    for i = 1, #active do
                        if active[i].title == clean then
                            qid = active[i].questId
                            break
                        end
                    end
                    -- Fallback to QuestieDB title lookup (covers available '!' quests too!)
                    if qid <= 0 and ns.QuestData.FindQuestIdByTitle then
                        local foundId = ns.QuestData.FindQuestIdByTitle(clean)
                        if type(foundId) == "number" and foundId > 0 then
                            qid = foundId
                        end
                    end
                end
            end
        end
    end

    if qid <= 0 then return nil, false, nil end
    local isActive = (ns.QuestData and ns.QuestData.GetQuestById and ns.QuestData.GetQuestById(qid) ~= nil)
    local isComp = isActive and IsQuestCompleteSafe(qid) or false
    local kindHint = (not isActive) and "PICKUP" or (isComp and "TURNIN" or "OBJECTIVE")
    return qid, isComp, kindHint
end

local inEnhanceTooltip = false
local function EnhanceNativeMapQuestTooltipBody(tooltip, qid, isComp, kindHint)
    -- 1) Append QuestPad's XP, Turn-In/Giver & Drop Rates onto Blizzard's crosshair/pin tooltip (keeping controller X/Square prompts intact!)
    local alreadyEnhanced = TooltipHasText(tooltip, "QuestPad:")
        or TooltipHasText(tooltip, "Turn in:")
        or TooltipHasText(tooltip, "Quest Giver:")
        or TooltipHasText(tooltip, "Drops:")
        or TooltipHasText(tooltip, "Heads up:")
        or TooltipHasText(tooltip, "Escort Quest")
        or TooltipHasText(tooltip, "Follows:")
        or TooltipHasText(tooltip, ns.L["Follows:"])
        or TooltipHasText(tooltip, "Leads to:")
        or TooltipHasText(tooltip, ns.L["Leads to:"])
        or TooltipHasText(tooltip, "Location:")
    if ns.QuestData and not alreadyEnhanced then
        local intel = ns.QuestData.GetQuestIntel and ns.QuestData.GetQuestIntel(qid) or nil
        if intel then
            local addedHeader = false
            local function EnsureSpacer()
                if not addedHeader then
                    addedHeader = true
                    tooltip:AddLine(" ", 1, 1, 1)
                end
            end
            if intel.xp and intel.xp > 0 then
                EnsureSpacer()
                tooltip:AddLine("|cff4fd1ffQuestPad:|r |cff00ff96+" .. ns.QuestData.FormatXP(intel.xp) .. "|r", 0.31, 0.82, 1.0)
            end
            if kindHint == "PICKUP" and intel.starterName and intel.starterName ~= "" then
                EnsureSpacer()
                tooltip:AddLine("|cffffd448Quest Giver:|r |cffffffff" .. intel.starterName .. "|r", 1.0, 0.85, 0.35)
            elseif isComp and intel.finisherName and intel.finisherName ~= "" then
                EnsureSpacer()
                tooltip:AddLine("|cff00ff96Turn in:|r |cffffffff" .. intel.finisherName .. "|r", 0.85, 0.96, 0.90)
            elseif not isComp and intel.itemDrops and #intel.itemDrops > 0 then
                local idr = intel.itemDrops[1]
                local parts = {}
                for sIdx = 1, math.min(2, #idr.sources) do
                    local s = idr.sources[sIdx]
                    local rStr = s.isVendor and "|cff00ff96Vendor|r" or (type(s.rate) == "number" and ns.QuestData.FormatDropRate(s.rate) or "Object")
                    table.insert(parts, s.name .. " (" .. rStr .. ")")
                end
                if #parts > 0 then
                    EnsureSpacer()
                    local iconTag = ns.QuestData.GetItemIconTag and ns.QuestData.GetItemIconTag(idr.itemId, 14) or ""
                    tooltip:AddLine(iconTag .. "|cff4fd1ffDrops:|r " .. table.concat(parts, ", "), 0.84, 0.90, 0.96, true)
                end
            end
            local availTip = (kindHint == "PICKUP" or kindHint == "TURNIN") and ns.QuestData and ns.QuestData.GetNPCAvailabilityTip
                and ns.QuestData.GetNPCAvailabilityTip(qid, kindHint) or nil
            if availTip then
                EnsureSpacer()
                tooltip:AddLine("|cffffa834Heads up:|r " .. availTip, 1.0, 0.72, 0.28, true)
            elseif intel.isEscort then
                EnsureSpacer()
                if kindHint == "PICKUP" then
                    tooltip:AddLine("|cffffa834Escort Quest:|r NPC may be away if another player is escorting them", 1.0, 0.72, 0.28, true)
                else
                    tooltip:AddLine("|cffffa834Escort Quest|r", 1.0, 0.72, 0.28)
                end
            end
            if intel.prevNames and #intel.prevNames > 0 then
                EnsureSpacer()
                tooltip:AddLine("|cff8899aa" .. ns.L["Follows:"] .. "|r " .. table.concat(intel.prevNames, ", "), 0.78, 0.84, 0.90, true)
            end
            if intel.nextName and intel.nextName ~= "" then
                EnsureSpacer()
                tooltip:AddLine("|cff8899aa" .. ns.L["Leads to:"] .. "|r " .. intel.nextName, 0.78, 0.84, 0.90, true)
            end
            if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTooltipLine then
                local mapId = (WorldMapFrame and type(WorldMapFrame.GetMapID) == "function") and ns.SafeNumber(WorldMapFrame:GetMapID(), 0) or 0
                local gx, gy = nil, nil
                if WorldMapFrame and type(WorldMapFrame.GetNormalizedGamepadCursorPosition) == "function" then
                    local okG, cx, cy = pcall(WorldMapFrame.GetNormalizedGamepadCursorPosition, WorldMapFrame)
                    if okG and type(cx) == "number" and type(cy) == "number" and not ns.IsSecret(cx) and not ns.IsSecret(cy) then
                        gx, gy = cx, cy
                    end
                end
                local loc = ns.QuestData.GetLocationContext({
                    questId = qid,
                    kind = kindHint,
                    uiMapId = mapId,
                    x = gx,
                    y = gy,
                }) or intel.loc
                local locLine = ns.QuestData.FormatLocationTooltipLine(loc)
                if locLine then
                    EnsureSpacer()
                    tooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
                end
            end
            if addedHeader and not ns.InCombat() and not (tooltip.IsForbidden and tooltip:IsForbidden()) then
                tooltip:Show()
            end
        end
    end

    -- 2) Show the exact same live rotating 3D Preview Card docked cleanly beside Blizzard's map tooltip (never overlapping!)
    if Is3DEnabled() then
        PreviewCard.ShowForQuest(tooltip, qid, {
            isComplete = isComp,
            kindHint = kindHint,
            dockSide = "MAP_TOOLTIP",
        })
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0, function()
                if tooltipCard and tooltipCard:IsShown() and tooltip
                    and not (tooltip.IsForbidden and tooltip:IsForbidden()) and tooltip:IsShown() then
                    DockCardToTooltip(tooltipCard, tooltip, { dockSide = "MAP_TOOLTIP" })
                end
            end)
        end
    end
end

local function EnhanceNativeMapQuestTooltip(tooltip)
    if inEnhanceTooltip or ns.InCombat() then return end
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    local okR, qid, isComp, kindHint = pcall(ResolveQuestFromMapTooltip, tooltip)
    if not okR or not qid then return end
    inEnhanceTooltip = true
    pcall(EnhanceNativeMapQuestTooltipBody, tooltip, qid, isComp, kindHint)
    inEnhanceTooltip = false
end

local function ShowMapDetailsPreview(qid)
    qid = ns.SafeNumber(qid, 0)
    if qid <= 0 or not Is3DEnabled() then return end
    mapDetailQuestId = qid
    local anchor = (WorldMapFrame and WorldMapFrame.QuestLog and WorldMapFrame.QuestLog:IsShown() and WorldMapFrame.QuestLog)
        or (QuestMapFrame and QuestMapFrame:IsShown() and QuestMapFrame)
        or (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame) or nil
    if not anchor then return end
    local isComp = IsQuestCompleteSafe(qid)
    PreviewCard.ShowForQuest(anchor, qid, {
        isComplete = isComp,
        kindHint = isComp and "TURNIN" or "OBJECTIVE",
        dockSide = "MAP_SIDEBAR",
        stickyOwner = (QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame:IsShown() and QuestMapFrame.DetailsFrame) or anchor,
    })
end

local function OnMapQuestRowEnter(btn)
    if not Is3DEnabled() or type(btn) ~= "table" then return end
    local qid = ExtractQuestIdFromFrame(btn)
    if qid <= 0 then return end
    local isComp = IsQuestCompleteSafe(qid)
    local useTooltip = (GameTooltip and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) and GameTooltip:IsShown())
    local anchor = useTooltip and GameTooltip
        or (WorldMapFrame and WorldMapFrame.QuestLog and WorldMapFrame.QuestLog:IsShown() and WorldMapFrame.QuestLog)
        or (QuestMapFrame and QuestMapFrame:IsShown() and QuestMapFrame)
        or WorldMapFrame
    if not anchor then return end
    PreviewCard.ShowForQuest(anchor, qid, {
        isComplete = isComp,
        kindHint = isComp and "TURNIN" or "OBJECTIVE",
        dockSide = useTooltip and "MAP_TOOLTIP" or "MAP_SIDEBAR",
    })
    -- Re-check 1 frame later in case Blizzard opens/resizes GameTooltip right after SelectQuestButton!
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, function()
            if tooltipCard and tooltipCard:IsShown() and GameTooltip
                and not (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) and GameTooltip:IsShown()
                and WorldMapFrame and WorldMapFrame:IsShown() then
                DockCardToTooltip(tooltipCard, GameTooltip, { dockSide = "MAP_TOOLTIP" })
            end
        end)
    end
end

local function OnMapQuestRowLeave()
    if mapDetailQuestId and QuestMapFrame and QuestMapFrame.DetailsFrame and QuestMapFrame.DetailsFrame:IsShown() then
        ShowMapDetailsPreview(mapDetailQuestId)
    else
        PreviewCard.Hide(true)
    end
end

function PreviewCard.InstallWorldMapQuestHooks()
    if type(hooksecurefunc) ~= "function" then return end

    -- Strictly hooksecurefunc / HookScript ONLY (NEVER SetScript on Blizzard map/quest frames!)
    if not hookedMapGlobals then
        local didAny = false
        if type(_G["QuestMapLogTitleButton_OnEnter"]) == "function" then
            pcall(hooksecurefunc, "QuestMapLogTitleButton_OnEnter", OnMapQuestRowEnter)
            didAny = true
        end
        if type(_G["QuestMapLogTitleButton_OnLeave"]) == "function" then
            pcall(hooksecurefunc, "QuestMapLogTitleButton_OnLeave", OnMapQuestRowLeave)
            didAny = true
        end
        if type(_G["QuestMapFrame_ShowQuestDetails"]) == "function" then
            pcall(hooksecurefunc, "QuestMapFrame_ShowQuestDetails", function(questID)
                ShowMapDetailsPreview(questID)
            end)
            didAny = true
        end
        if type(_G["QuestMapFrame_ReturnFromQuestDetails"]) == "function" then
            pcall(hooksecurefunc, "QuestMapFrame_ReturnFromQuestDetails", function()
                mapDetailQuestId = nil
                PreviewCard.Hide(true)
            end)
            didAny = true
        end
        if didAny then hookedMapGlobals = true end
    end
    -- Forever 16001 Gamepad World Map Quest Sidebar focus (yellow '>' cursor on right side of map!)
    if not hookedSelectQuest and WorldMapFrame and type(WorldMapFrame.SelectQuestButton) == "function" then
        hookedSelectQuest = true
        pcall(hooksecurefunc, WorldMapFrame, "SelectQuestButton", function(_, btn)
            if btn then
                OnMapQuestRowEnter(btn)
            else
                OnMapQuestRowLeave()
            end
        end)
    end
    if not hookedTitleMixin and type(QuestLogTitleMixin) == "table" then
        hookedTitleMixin = true
        if type(QuestLogTitleMixin.OnEnter) == "function" then
            pcall(hooksecurefunc, QuestLogTitleMixin, "OnEnter", OnMapQuestRowEnter)
        end
        if type(QuestLogTitleMixin.OnLeave) == "function" then
            pcall(hooksecurefunc, QuestLogTitleMixin, "OnLeave", OnMapQuestRowLeave)
        end
    end
    if not hookedDetailsFrame and QuestMapFrame and QuestMapFrame.DetailsFrame and type(QuestMapFrame.DetailsFrame.HookScript) == "function" then
        hookedDetailsFrame = true
        pcall(QuestMapFrame.DetailsFrame.HookScript, QuestMapFrame.DetailsFrame, "OnShow", function(self)
            local qid = ExtractQuestIdFromFrame(self)
            if qid > 0 then
                ShowMapDetailsPreview(qid)
            end
        end)
        pcall(QuestMapFrame.DetailsFrame.HookScript, QuestMapFrame.DetailsFrame, "OnHide", function()
            mapDetailQuestId = nil
            PreviewCard.Hide(true)
        end)
    end
    if not hookedQuestMap and QuestMapFrame and type(QuestMapFrame.HookScript) == "function" then
        hookedQuestMap = true
        pcall(QuestMapFrame.HookScript, QuestMapFrame, "OnHide", function()
            mapDetailQuestId = nil
            PreviewCard.Hide(true)
        end)
    end
    if not hookedWorldMap and WorldMapFrame and type(WorldMapFrame.HookScript) == "function" then
        hookedWorldMap = true
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnHide", function()
            mapDetailQuestId = nil
            PreviewCard.Hide(true)
        end)
        if WorldMapFrame.QuestLog and type(WorldMapFrame.QuestLog.HookScript) == "function" then
            pcall(WorldMapFrame.QuestLog.HookScript, WorldMapFrame.QuestLog, "OnHide", function()
                mapDetailQuestId = nil
                PreviewCard.Hide(true)
            end)
        end
    end
    -- Watch native GameTooltip & WorldMapTooltip synchronously on Show (ZERO flicker when Blizzard's crosshair redraws!)
    if not hookedMapTooltip then
        hookedMapTooltip = true
        local function WatchTooltip(tt)
            if not tt then return end
            if type(hooksecurefunc) == "function" and type(tt.Show) == "function" then
                pcall(hooksecurefunc, tt, "Show", function(self)
                    if not inEnhanceTooltip and not ns.InCombat() and WorldMapFrame and WorldMapFrame:IsShown() then
                        if self and not (self.IsForbidden and self:IsForbidden()) then
                            EnhanceNativeMapQuestTooltip(self)
                        end
                    end
                end)
            elseif type(tt.HookScript) == "function" then
                pcall(tt.HookScript, tt, "OnShow", function(self)
                    if not inEnhanceTooltip and not ns.InCombat() and WorldMapFrame and WorldMapFrame:IsShown() then
                        if self and not (self.IsForbidden and self:IsForbidden()) then
                            EnhanceNativeMapQuestTooltip(self)
                        end
                    end
                end)
            end
        end
        WatchTooltip(GameTooltip)
        if WorldMapTooltip and WorldMapTooltip ~= GameTooltip then
            WatchTooltip(WorldMapTooltip)
        end
    end
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    PreviewCard.InstallWorldMapQuestHooks()
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(1.5, function()
            PreviewCard.InstallWorldMapQuestHooks()
        end)
    end
end)

--------------------------------------------------------------------------------
-- 2) Embedded Live 3D Stage & Hoverable Item Icon Strip (for QuestPad Hub)
--------------------------------------------------------------------------------
function PreviewCard.CreateEmbeddedWidget(parent)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetSize(92, 92)
    ns.ApplyBackdropStyle(box, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.05, 0.08, 0.94, 0.31, 0.82, 1.0, 0.65)

    local roleFS = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    roleFS:SetPoint("TOPLEFT", box, "TOPLEFT", 2, -2)
    roleFS:SetPoint("TOPRIGHT", box, "TOPRIGHT", -2, -2)
    roleFS:SetJustifyH("CENTER")
    ns.ClampFontString(roleFS, true)
    box.roleFS = roleFS

    local stage = CreateModelStage(box, 84, 62)
    stage:SetPoint("TOP", box, "TOP", 0, -14)
    box.stage = stage

    local capFS = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    capFS:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 2, 2)
    capFS:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -2, 2)
    capFS:SetJustifyH("CENTER")
    ns.ClampFontString(capFS, true)
    box.capFS = capFS

    function box:SetQuest(questId, isComplete, kindHint)
        if not Is3DEnabled() or not questId or not (ns.QuestData and ns.QuestData.GetQuestVisuals) then
            self.stage:Clear()
            self:Hide()
            return false, nil
        end
        local vis = ns.QuestData.GetQuestVisuals(questId, isComplete, kindHint)
        if not vis then
            self.stage:Clear()
            self:Hide()
            return false, nil
        end
        local npc = vis.primaryNpc
        local firstItem = vis.items and vis.items[1]
        local obj = vis.object
        if not npc and not firstItem and not obj then
            self.stage:Clear()
            self:Hide()
            return false, vis
        end

        self:Show()
        if npc then
            local c = npc.roleColor or { 0.31, 0.82, 1.0 }
            self.roleFS:SetTextColor(c[1], c[2], c[3], 1.0)
            self.roleFS:SetText(npc.role)
            self.capFS:SetText(ns.Truncate(npc.name, 14))
            local fb = (firstItem and firstItem.icon) or "Interface\\AddOns\\QuestPad\\Icons\\map_objective.tga"
            self.stage:ShowNpc(npc.npcId, fb)
        elseif firstItem then
            self.roleFS:SetTextColor(1.0, 0.83, 0.28, 1.0)
            self.roleFS:SetText(firstItem.role or "ITEM")
            self.capFS:SetText(ns.Truncate(firstItem.name, 14))
            self.stage:ShowIcon(firstItem.icon)
        elseif obj then
            self.roleFS:SetTextColor(1.0, 0.83, 0.28, 1.0)
            self.roleFS:SetText(obj.role or "OBJECT")
            self.capFS:SetText(ns.Truncate(obj.name, 14))
            self.stage:ShowIcon(DEFAULT_OBJECT_ICON)
        end
        return true, vis
    end

    box:Hide()
    return box
end

function PreviewCard.CreateItemIconRow(parent, maxSlots)
    maxSlots = maxSlots or 4
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(maxSlots * 24, 22)
    row.slots = {}

    for i = 1, maxSlots do
        local btn = CreateFrame("Button", nil, row, "BackdropTemplate")
        btn:SetSize(20, 20)
        btn:SetPoint("LEFT", row, "LEFT", (i - 1) * 23, 0)
        ns.ApplyBackdropStyle(btn, ns.BACKDROP_CLASSIC_CARD, 0.08, 0.10, 0.14, 0.95, 1.0, 0.83, 0.28, 0.70)

        local tex = btn:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        btn.tex = tex

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(1, 1, 1, 0.22)

        btn:SetScript("OnEnter", function(self)
            if not GameTooltip or not self._itemId then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetItemByID(self._itemId)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        btn:Hide()
        row.slots[i] = btn
    end

    function row:SetItems(items)
        local n = (type(items) == "table") and math.min(#self.slots, #items) or 0
        for i = 1, #self.slots do
            local slot = self.slots[i]
            if i <= n then
                slot._itemId = items[i].itemId
                slot.tex:SetTexture(items[i].icon or 134400)
                slot:Show()
            else
                slot._itemId = nil
                slot:Hide()
            end
        end
        if n > 0 then self:Show() else self:Hide() end
    end

    row:Hide()
    return row
end
