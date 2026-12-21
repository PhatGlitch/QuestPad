local _, ns = ...

local Hub = {}
ns.Hub = Hub

local mainFrame = nil
local launcherBtn = nil
local focusRing = nil
local padLegendFS = nil
local headerStatusFS = nil

local tabButtons = {}
local tabPanels = {}
local tabFocusables = {}
local tabScrollFrames = {}
local styledFrames = {}

local activeTab = 1
local focusIndex = 0
local radarFilter = "ALL"
local selectedDetailQuestId = nil
local abandonConfirmQuestId = nil
local abandonConfirmUntil = 0

--------------------------------------------------------------------------------
-- Shared UI Builders (Strict Text Clamping for 65% UI Scale)
--------------------------------------------------------------------------------
local function TrackStyled(frame, borderedDef, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    table.insert(styledFrames, {
        frame = frame,
        def = borderedDef,
        bg = { bgR, bgG, bgB, bgA },
        br = { brR, brG, brB, brA },
    })
    ns.ApplyBackdropStyle(frame, borderedDef, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    return frame
end

local function RegisterFocusable(tabIdx, widget)
    tabFocusables[tabIdx] = tabFocusables[tabIdx] or {}
    table.insert(tabFocusables[tabIdx], widget)
    return widget
end

local function ResetDynamicFocusables(tabIdx, staticCount)
    local list = tabFocusables[tabIdx]
    if not list then return end
    while #list > staticCount do
        table.remove(list)
    end
end

local function CreateBtn(parent, tabIdx, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, height)
    btn:SetText((text and text ~= "") and ns.L[text] or "")
    ns.ClampButtonText(btn, 5)
    if tabIdx then
        RegisterFocusable(tabIdx, btn)
    end
    return btn
end

local function CreateCard(parent, width, height, titleText)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetSize(width, height)
    TrackStyled(card, ns.BACKDROP_CLASSIC_CARD, 0.09, 0.11, 0.15, 0.94, 0.31, 0.82, 1.0, 0.70)
    if titleText then
        local hdr = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
        hdr:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
        hdr:SetJustifyH("LEFT")
        ns.ClampFontString(hdr, true)
        hdr:SetText("|cff4fd1ff" .. ns.L[titleText] .. "|r")
        card.title = hdr
    end
    return card
end

local function CreateCheckbox(parent, tabIdx, label, maxWidth, getFn, setFn)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetWidth(maxWidth or 240)
    fs:SetJustifyH("LEFT")
    ns.ClampFontString(fs, true)
    fs:SetText(label and ns.L[label] or "")
    cb.label = fs
    cb.getFn = getFn
    cb.setFn = setFn
    cb:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        ns.PlayClickSound(checked)
        if self.setFn then self.setFn(checked) end
    end)
    cb.Refresh = function(self)
        if self.getFn then
            self:SetChecked(self.getFn() and true or false)
        end
    end
    if tabIdx then
        RegisterFocusable(tabIdx, cb)
    end
    return cb
end

local function CreateScrollArea(parent, width, height, tabIdx)
    local outer = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    outer:SetSize(width, height)
    TrackStyled(outer, ns.BACKDROP_CLASSIC_CARD, 0.06, 0.07, 0.10, 0.96, 0.25, 0.50, 0.65, 0.75)

    local sf = CreateFrame("ScrollFrame", nil, outer, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", outer, "TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", outer, "BOTTOMRIGHT", -28, 8)

    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(width - 42, 10)
    sf:SetScrollChild(content)

    outer.scrollFrame = sf
    outer.content = content
    if tabIdx then
        tabScrollFrames[tabIdx] = sf
    end
    return outer, content
end

-- Pooled UI helpers: Tabs 1-3 reuse persistent row/FontString pools (zero frame leaks!)

--------------------------------------------------------------------------------
-- Native Gamepad Navigation (Green Focus Ring + Auto-Scroll + Combat Release)
--------------------------------------------------------------------------------
local function ScrollFocusedIntoView(widget)
    local sf = tabScrollFrames[activeTab]
    if not sf or not widget then return end
    -- Strictly verify widget is a descendant of this ScrollFrame's scroll child
    local sc = (type(sf.GetScrollChild) == "function") and sf:GetScrollChild() or nil
    if not sc then return end
    local isInScroll = false
    local p = widget
    local depth = 0
    while p and depth < 12 do
        if p == sc then
            isInScroll = true
            break
        end
        p = (type(p.GetParent) == "function") and p:GetParent() or nil
        depth = depth + 1
    end
    if not isInScroll then return end

    local sfTop = sf:GetTop()
    local sfBot = sf:GetBottom()
    local wTop = widget:GetTop()
    local wBot = widget:GetBottom()
    if not (sfTop and sfBot and wTop and wBot) then return end

    local cur = sf:GetVerticalScroll() or 0
    local maxS = (type(sf.GetVerticalScrollRange) == "function" and sf:GetVerticalScrollRange()) or 0
    if maxS <= 0 then return end

    if wTop > sfTop - 4 then
        local delta = wTop - (sfTop - 8)
        sf:SetVerticalScroll(math.max(0, cur - delta))
    elseif wBot < sfBot + 4 then
        local delta = (sfBot + 8) - wBot
        sf:SetVerticalScroll(math.min(maxS, cur + delta))
    end
end

local activeQuestDetailUpdater = nil

local function UpdatePadLegend(allowCapture)
    if not padLegendFS then return end
    local pad = ns.GetPadIcons(18)
    local L = ns.L
    if mainFrame and mainFrame._dungHeaderTxt then
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(16)
            mainFrame._dungHeaderTxt:SetText(string.format("%s |cffd2a4ff%s|r", pad.RS or "R3", L["Dungeons"]))
        else
            mainFrame._dungHeaderTxt:SetText("|cffd2a4ff" .. L["Dungeons"] .. "|r")
        end
    end
    if allowCapture then
        local list = tabFocusables[activeTab]
        local w = list and list[focusIndex] or nil
        if w and w._isSlider then
            padLegendFS:SetText(string.format(
                "%s%s %s  |  %s%s +/-  |  %s%s %s  |  %s +10%%  |  %s %s",
                pad.LB, pad.RB, L["Tabs"], pad.LEFT, pad.RIGHT, pad.UP, pad.DOWN, L["Focus"], pad.A, pad.B, L["Close"]))
        else
            padLegendFS:SetText(string.format(
                "%s%s %s  |  %s%s %s  |  %s %s  |  %s %s  |  %s%s %s",
                pad.LB, pad.RB, L["Tabs"], pad.UP, pad.DOWN, L["Focus"], pad.A, L["Select"], pad.B, L["Close"], pad.X, pad.Y, L["Scroll"]))
        end
    else
        padLegendFS:SetText("|cff8899aaSlash: /qpad, /qpilot, /qp  |  Keybinds: Options -> AddOns -> QuestPad  |  Left-Drag to Move|r")
    end
end

local function UpdateFocusRing()
    if not focusRing then return end
    local list = tabFocusables[activeTab]
    if not list or #list == 0 then
        focusRing:Hide()
        return
    end
    if focusIndex < 1 or focusIndex > #list then
        focusIndex = ns.Clamp(focusIndex, 1, #list)
    end
    local target = list[focusIndex]
    local targetValid = target and target:IsShown() and ((not target.IsEnabled) or target:IsEnabled())
    if not targetValid then
        local foundIdx = nil
        for step = 1, #list do
            local idx = ((focusIndex + step - 1) % #list) + 1
            local w = list[idx]
            if w and w:IsShown() and ((not w.IsEnabled) or w:IsEnabled()) then
                foundIdx = idx
                break
            end
        end
        if not foundIdx then
            focusRing:Hide()
            return
        end
        focusIndex = foundIdx
        target = list[focusIndex]
    end
    ScrollFocusedIntoView(target)
    focusRing:SetParent(target)
    focusRing:ClearAllPoints()
    focusRing:SetPoint("TOPLEFT", target, "TOPLEFT", -3, 3)
    focusRing:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 3, -3)
    focusRing:SetFrameLevel((target.GetFrameLevel and target:GetFrameLevel() or 10) + 6)
    focusRing:Show()

    -- Live Quest Details / 3D NPC Preview when D-Padding across Tabs 1, 2, 3, or 5 (Quick Find)!
    if activeTab == 1 and target._previewQuestId and target._previewQuestId ~= selectedDetailQuestId then
        selectedDetailQuestId = target._previewQuestId
        if activeQuestDetailUpdater then
            activeQuestDetailUpdater()
        end
    elseif (activeTab == 2 or activeTab == 3) and target._previewQuestId and ns.PreviewCard and ns.PreviewCard.ShowForQuest then
        ns.PreviewCard.ShowForQuest(mainFrame, target._previewQuestId, {
            isComplete = target._previewIsComplete,
            kindHint = target._previewKind,
        })
    elseif activeTab == 5 and target._entry and type(target._entry.npcId) == "number" and target._entry.npcId > 0
        and ns.PreviewCard and ns.PreviewCard.ShowForSpawn then
        local e = target._entry
        ns.PreviewCard.ShowForSpawn(mainFrame, {
            npcId = e.npcId,
            name = e.name,
            levelText = e.subName or e.zoneName or "",
            badge = (e.kind == "RARE") and "RARE MOB" or "QUICK FIND",
            badgeColor = (e.kind == "RARE") and { 0.86, 0.45, 1.0 } or { 0.31, 0.82, 1.0 },
        })
    elseif ns.PreviewCard and ns.PreviewCard.Hide then
        ns.PreviewCard.Hide()
    end
    UpdatePadLegend(mainFrame and mainFrame:IsShown() and not ns.InCombat() and ns.db and ns.db.gamepad and ns.db.gamepad.enableGUINav and ns.IsGamepadActive())
end

local function MoveFocus(delta, playSound)
    local list = tabFocusables[activeTab]
    if not list or #list == 0 then return end
    local tries = 0
    local idx = focusIndex
    repeat
        idx = idx + delta
        if idx < 1 then idx = #list end
        if idx > #list then idx = 1 end
        tries = tries + 1
        local w = list[idx]
        local enabled = (not w.IsEnabled) or w:IsEnabled()
        if w and w:IsShown() and enabled then
            if playSound and idx ~= focusIndex then
                ns.PlayClickSound(true)
            end
            focusIndex = idx
            UpdateFocusRing()
            return
        end
    until tries >= #list
end

local function AdjustFocusedSlider(deltaStep)
    local list = tabFocusables[activeTab]
    if not list or focusIndex < 1 or focusIndex > #list then return false end
    local w = list[focusIndex]
    if not w or not w._isSlider or not w:IsShown() then return false end
    local cur = w:GetValue() or w._minVal or 0
    local step = w._padStep or 5
    local nxt = ns.Clamp(cur + (deltaStep * step), w._minVal or 0, w._maxVal or 100)
    -- Snap cleanly onto exact 100% / maxVal
    if deltaStep > 0 and (w._maxVal - nxt) < step and nxt < w._maxVal then
        nxt = w._maxVal
    end
    ns.PlayClickSound(true)
    w:SetValue(nxt)
    return true
end

local function ActivateFocusedWidget()
    local list = tabFocusables[activeTab]
    if not list or focusIndex < 1 or focusIndex > #list then return end
    local w = list[focusIndex]
    if not w or not w:IsShown() then return end
    if w.IsEnabled and not w:IsEnabled() then return end

    if w._isSlider then
        local cur = w:GetValue() or w._minVal or 0
        local maxV = w._maxVal or 100
        local minV = w._minVal or 0
        local nxt = (cur >= maxV) and minV or math.min(maxV, cur + 10)
        ns.PlayClickSound(true)
        w:SetValue(nxt)
        UpdateFocusRing()
        return
    end

    if w.GetChecked and w.SetChecked then
        w:SetChecked(not w:GetChecked())
    end
    local onClick = w.GetScript and w:GetScript("OnClick")
    if onClick then
        onClick(w, "LeftButton")
    end
    UpdateFocusRing()
end

local function ScrollActiveTab(deltaPx)
    local sf = tabScrollFrames[activeTab]
    if not sf or type(sf.GetVerticalScroll) ~= "function" or type(sf.SetVerticalScroll) ~= "function" then
        return
    end
    local cur = sf:GetVerticalScroll() or 0
    local maxScroll = (type(sf.GetVerticalScrollRange) == "function" and sf:GetVerticalScrollRange()) or 400
    sf:SetVerticalScroll(ns.Clamp(cur + deltaPx, 0, math.max(0, maxScroll)))
end

--------------------------------------------------------------------------------
-- Zero-Taint Secure Override Gamepad Bindings (Beats Blizzard SmartNavigation!)
--------------------------------------------------------------------------------
-- In WoW: Forever 1.60.1, Blizzard's native Gamepad SmartNavigation / Cursor
-- intercepts D-Pad & face buttons on UISpecialFrames DIALOG frames before
-- OnGamePadButtonDown fires (leaving only L1/R1 unintercepted). Using a
-- SecureHandlerStateTemplate priority override binding owner guarantees 100%
-- responsive D-Pad/Cross/Circle/Square/Triangle/L1/R1/L2/R2/R3 navigation
-- while securely clearing every binding automatically the instant combat starts!
local HUB_PAD_KEYS = {
    "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT",
    "PAD1", "PAD2", "PAD3", "PAD4",
    "PADLSHOULDER", "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER",
    "PADRSTICK",
}
local hubPadOwner = nil
local hubPadOwnerSecureReady = false
local hubPadBindingActive = false
local hubPadPendingClear = false
local hubPadProxiesCreated = false
local hubOpenedAt = 0

local function DispatchHubPadButton(button)
    if ns.InCombat() then return false end
    if not (mainFrame and mainFrame:IsShown()) then return false end
    if not (ns.db and ns.db.gamepad and ns.db.gamepad.enableGUINav) then return false end

    -- Brief opening debounce on PAD4 (Triangle/Y) so opening Hub from Tracker Focus never triggers a scroll
    if button == "PAD4" and ((GetTime and GetTime() or 0) - hubOpenedAt) < 0.18 then
        return true
    end

    if _G.QuestPadQuickFindSearchBox and type(_G.QuestPadQuickFindSearchBox.HasFocus) == "function"
        and _G.QuestPadQuickFindSearchBox:HasFocus() then
        if button == "PAD2" then
            _G.QuestPadQuickFindSearchBox:ClearFocus()
            return true
        end
        return false
    end

    local list = tabFocusables[activeTab]
    local focused = (list and focusIndex >= 1 and focusIndex <= #list) and list[focusIndex] or nil

    if button == "PADLSHOULDER" then
        local nxt = activeTab - 1
        if nxt < 1 then nxt = #tabPanels end
        ns.PlayClickSound(true)
        Hub.SelectTab(nxt)
    elseif button == "PADRSHOULDER" then
        local nxt = activeTab + 1
        if nxt > #tabPanels then nxt = 1 end
        ns.PlayClickSound(true)
        Hub.SelectTab(nxt)
    elseif button == "PADDLEFT" and focused and focused._isSlider then
        AdjustFocusedSlider(-1)
    elseif button == "PADDRIGHT" and focused and focused._isSlider then
        AdjustFocusedSlider(1)
    elseif button == "PADDUP" or button == "PADDLEFT" then
        MoveFocus(-1, true)
    elseif button == "PADDDOWN" or button == "PADDRIGHT" then
        MoveFocus(1, true)
    elseif button == "PAD1" then
        ActivateFocusedWidget()
    elseif button == "PAD2" then
        if abandonConfirmQuestId then
            abandonConfirmQuestId = nil
            Hub.RefreshActiveTab()
        else
            Hub.Toggle()
        end
    elseif button == "PAD3" or button == "PADLTRIGGER" then
        ScrollActiveTab(-90)
    elseif button == "PAD4" or button == "PADRTRIGGER" then
        ScrollActiveTab(90)
    elseif button == "PADRSTICK" then
        ns.PlayClickSound(true)
        if ns.DungeonMap and ns.DungeonMap.Toggle then
            ns.DungeonMap.Toggle()
        end
    else
        return false
    end
    return true
end

local function EnsureHubPadOwner()
    if not hubPadProxiesCreated then
        hubPadProxiesCreated = true
        for i = 1, #HUB_PAD_KEYS do
            local key = HUB_PAD_KEYS[i]
            local btn = CreateFrame("Button", "QuestPadHubPadKey_" .. key, UIParent)
            btn:SetSize(1, 1)
            btn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -100, 100)
            btn:RegisterForClicks("LeftButtonDown")
            btn:SetScript("OnClick", function()
                DispatchHubPadButton(key)
            end)
        end
    end
    if hubPadOwnerSecureReady then return hubPadOwner end
    if ns.InCombat() then return hubPadOwner end
    if not hubPadOwner then
        local okSec, secFrame = pcall(CreateFrame, "Frame", "QuestPadHubPadOwner", UIParent, "SecureHandlerStateTemplate")
        if okSec and secFrame then
            hubPadOwner = secFrame
        else
            hubPadOwner = CreateFrame("Frame", "QuestPadHubPadOwner", UIParent)
            return hubPadOwner
        end
    end
    if type(hubPadOwner.Execute) == "function" then
        local okAttr = pcall(hubPadOwner.SetAttribute, hubPadOwner, "_onstate-combat", [[
            if newstate == "combat" then
                self:ClearBindings()
            end
        ]])
        local okDrv = (type(RegisterStateDriver) == "function")
            and pcall(RegisterStateDriver, hubPadOwner, "combat", "[combat] combat; peace") or false
        if okAttr and okDrv then
            hubPadOwnerSecureReady = true
        end
    end
    return hubPadOwner
end

local function ClearHubPadBindings()
    if not hubPadBindingActive and not hubPadPendingClear then return end
    if ns.InCombat() then
        hubPadBindingActive = false
        hubPadPendingClear = true
        return
    end
    hubPadBindingActive = false
    hubPadPendingClear = false
    local owner = hubPadOwner
    if not owner then return end
    if type(owner.Execute) == "function" then
        pcall(owner.Execute, owner, "self:ClearBindings()")
    elseif type(ClearOverrideBindings) == "function" then
        pcall(ClearOverrideBindings, owner)
    end
end

local function ShouldCaptureHubPad()
    if not (mainFrame and mainFrame:IsShown()) then return false end
    if ns.InCombat() then return false end
    if not (ns.db and ns.db.gamepad and ns.db.gamepad.enableGUINav) then return false end
    if not ns.IsGamepadActive() then return false end
    if _G.QuestPadQuickFindSearchBox and type(_G.QuestPadQuickFindSearchBox.HasFocus) == "function"
        and _G.QuestPadQuickFindSearchBox:HasFocus() then
        return false
    end
    if _G.QuestPadDungeonMapFrame and _G.QuestPadDungeonMapFrame:IsShown()
        and not (ns.db and ns.db.map and ns.db.map.dungeonMapCompact) then
        return false
    end
    if GameMenuFrame and GameMenuFrame:IsShown() then return false end
    if StaticPopup1 and StaticPopup1:IsShown() then return false end
    return true
end

function Hub.UpdateGamepadCapture()
    if not mainFrame then return end
    local allow = ShouldCaptureHubPad()
    if not allow then
        ClearHubPadBindings()
        ns.SetGamepadCapture(mainFrame, false)
        UpdatePadLegend(false)
        return
    end

    local owner = EnsureHubPadOwner()
    local usedOverride = false
    if owner and not hubPadBindingActive then
        if type(owner.Execute) == "function" then
            local lines = { "self:ClearBindings()" }
            for i = 1, #HUB_PAD_KEYS do
                local k = HUB_PAD_KEYS[i]
                lines[#lines + 1] = string.format('self:SetBindingClick(true, "%s", "QuestPadHubPadKey_%s", "LeftButton")', k, k)
            end
            local okExec = pcall(owner.Execute, owner, table.concat(lines, "\n"))
            if okExec then
                hubPadBindingActive = true
                hubPadPendingClear = false
                usedOverride = true
            end
        elseif type(SetOverrideBindingClick) == "function" then
            for i = 1, #HUB_PAD_KEYS do
                local k = HUB_PAD_KEYS[i]
                pcall(SetOverrideBindingClick, owner, true, k, "QuestPadHubPadKey_" .. k, "LeftButton")
            end
            hubPadBindingActive = true
            hubPadPendingClear = false
            usedOverride = true
        end
    elseif hubPadBindingActive then
        usedOverride = true
    end

    -- Keep OnGamePadButtonDown disabled while priority override bindings handle input (prevents double-firing!)
    ns.SetGamepadCapture(mainFrame, not usedOverride)
    UpdatePadLegend(true)
end

local function HandleGamePadButton(self, button)
    if ns.InCombat() then return end
    if not self:IsShown() then
        ClearHubPadBindings()
        ns.SetGamepadCapture(self, false)
        if self.SetPropagateKeyboardInput and not ns.InCombat() then
            pcall(self.SetPropagateKeyboardInput, self, true)
        end
        return
    end
    if not (ns.db and ns.db.gamepad and ns.db.gamepad.enableGUINav) then
        ClearHubPadBindings()
        ns.SetGamepadCapture(self, false)
        if self.SetPropagateKeyboardInput and not ns.InCombat() then
            pcall(self.SetPropagateKeyboardInput, self, true)
        end
        return
    end
    local handled = DispatchHubPadButton(button)
    if self.SetPropagateKeyboardInput and not ns.InCombat() then
        pcall(self.SetPropagateKeyboardInput, self, not handled)
    end
end

--------------------------------------------------------------------------------
-- Tab 1: Active Quests (Distance-Sorted, Pin / Details / Share / Abandon)
--------------------------------------------------------------------------------
local function BuildActiveQuestsTab(panel)
    local topSummary = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    topSummary:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -8)
    topSummary:SetWidth(308)
    topSummary:SetJustifyH("LEFT")
    ns.ClampFontString(topSummary, true)

    local tourToggleBtn = CreateBtn(panel, 1, 118, 22, "|cffffd100" .. ns.L["Zone Tour"] .. "|r")
    tourToggleBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -206, -4)
    tourToggleBtn:SetScript("OnClick", function()
        if ns.QuestTour and ns.QuestTour.Toggle then
            ns.QuestTour.Toggle()
        end
        panel:Refresh()
    end)

    local clearPinBtn = CreateBtn(panel, 1, 96, 22, "Clear Pin")
    clearPinBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -104, -4)
    clearPinBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.QuestData.ClearPin()
        panel:Refresh()
    end)

    local refreshBtn = CreateBtn(panel, 1, 86, 22, "Refresh")
    refreshBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -4)
    refreshBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.QuestData.InvalidateCaches()
        panel:Refresh()
    end)

    panel._tourBtn = tourToggleBtn

    local staticCount = #(tabFocusables[1] or {})

    -- Scrollable Quest List
    local scrollOuter, content = CreateScrollArea(panel, 650, 282, 1)
    scrollOuter:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -32)

    -- Inline Quest Details Card with Live Rotating 3D Mob/NPC Preview & Item Icons!
    local detailCard = CreateCard(panel, 650, 104, "Quest Details")
    detailCard:SetPoint("TOPLEFT", scrollOuter, "BOTTOMLEFT", 0, -8)

    local detailPreview = (ns.PreviewCard and ns.PreviewCard.CreateEmbeddedWidget) and ns.PreviewCard.CreateEmbeddedWidget(detailCard) or nil
    if detailPreview then
        detailPreview:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 6, -6)
    end

    local detailItems = (ns.PreviewCard and ns.PreviewCard.CreateItemIconRow) and ns.PreviewCard.CreateItemIconRow(detailCard, 4) or nil
    if detailItems then
        detailItems:SetPoint("TOPRIGHT", detailCard, "TOPRIGHT", -8, -4)
    end

    local detailBody = detailCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailBody:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 10, -26)
    detailBody:SetPoint("BOTTOMRIGHT", detailCard, "BOTTOMRIGHT", -10, 6)
    detailBody:SetJustifyH("LEFT")
    detailBody:SetJustifyV("TOP")
    detailBody:SetSpacing(2)

    local emptyFS = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyFS:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -12)
    emptyFS:SetWidth(580)
    emptyFS:SetJustifyH("LEFT")
    emptyFS:SetText(ns.L["No active quests in your log. Switch to Nearby Radar to find quests nearby!"])
    emptyFS:Hide()

    local activeRowPool = {}
    local function AcquireActiveRow(idx)
        local row = activeRowPool[idx]
        if row then return row end

        row = CreateFrame("Frame", nil, content, "BackdropTemplate")
        row:SetSize(606, 56)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            local qid = self._qid
            if qid and qid ~= selectedDetailQuestId then
                selectedDetailQuestId = qid
                if activeQuestDetailUpdater then activeQuestDetailUpdater() end
            end
        end)

        local bar = row:CreateTexture(nil, "ARTWORK")
        bar:SetSize(3, 56)
        bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.bar = bar

        local rightMeta = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rightMeta:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
        rightMeta:SetWidth(148)
        rightMeta:SetJustifyH("RIGHT")
        ns.ClampFontString(rightMeta, true)
        row.rightMeta = rightMeta

        local titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        titleFS:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -6)
        titleFS:SetPoint("RIGHT", rightMeta, "LEFT", -6, 0)
        titleFS:SetJustifyH("LEFT")
        ns.ClampFontString(titleFS, true)
        row.titleFS = titleFS

        local objFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        objFS:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -23)
        objFS:SetWidth(308)
        objFS:SetJustifyH("LEFT")
        objFS:SetTextColor(0.78, 0.84, 0.90, 1.0)
        ns.ClampFontString(objFS, true)
        row.objFS = objFS

        local pinBtn = CreateBtn(row, nil, 64, 20, "Pin")
        pinBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -222, 6)
        pinBtn:SetScript("OnClick", function(self)
            local qid = self._previewQuestId
            if not qid then return end
            ns.PlayClickSound(true)
            if ns.QuestData.GetPinnedQuestId() == qid then
                ns.QuestData.ClearPin()
            else
                ns.QuestData.PinQuest(qid)
            end
            panel:Refresh()
        end)
        row.pinBtn = pinBtn

        local detBtn = CreateBtn(row, nil, 66, 20, "Details")
        detBtn:SetPoint("LEFT", pinBtn, "RIGHT", 4, 0)
        detBtn:SetScript("OnClick", function(self)
            local qid = self._previewQuestId
            if not qid then return end
            ns.PlayClickSound(true)
            selectedDetailQuestId = qid
            panel:Refresh()
        end)
        row.detBtn = detBtn

        local shareBtn = CreateBtn(row, nil, 60, 20, "Share")
        shareBtn:SetPoint("LEFT", detBtn, "RIGHT", 4, 0)
        shareBtn:SetScript("OnClick", function(self)
            local qid = self._previewQuestId
            if not qid then return end
            ns.PlayClickSound(true)
            ns.QuestData.ShareQuest(qid)
        end)
        row.shareBtn = shareBtn

        local abBtn = CreateBtn(row, nil, 76, 20, "Abandon")
        abBtn:SetPoint("LEFT", shareBtn, "RIGHT", 4, 0)
        abBtn:SetScript("OnClick", function(self)
            local qid = self._previewQuestId
            if not qid then return end
            ns.PlayClickSound(true)
            local now = GetTime and GetTime() or 0
            if abandonConfirmQuestId == qid and now <= (abandonConfirmUntil or 0) then
                abandonConfirmQuestId = nil
                abandonConfirmUntil = 0
                ns.QuestData.AbandonQuest(qid)
            else
                abandonConfirmQuestId = qid
                abandonConfirmUntil = now + 4.5
                panel:Refresh()
                if C_Timer and type(C_Timer.After) == "function" then
                    local expectedQid = qid
                    local expectedUntil = abandonConfirmUntil
                    C_Timer.After(4.6, function()
                        if abandonConfirmQuestId == expectedQid and abandonConfirmUntil == expectedUntil then
                            abandonConfirmQuestId = nil
                            abandonConfirmUntil = 0
                            if mainFrame and mainFrame:IsShown() and activeTab == 1 and panel and panel.Refresh then
                                panel:Refresh()
                            end
                        end
                    end)
                end
            end
        end)
        row.abBtn = abBtn

        activeRowPool[idx] = row
        return row
    end

    panel.Refresh = function()
        ResetDynamicFocusables(1, staticCount)
        if panel._tourBtn then
            local tState = (ns.QuestTour and ns.QuestTour.GetState) and ns.QuestTour.GetState() or nil
            if tState then
                panel._tourBtn:SetText(string.format("|cff00ff96Stop Tour %d/%d|r", tState.index or 1, tState.total or 1))
            else
                panel._tourBtn:SetText("|cffffd100" .. ns.L["Zone Tour"] .. "|r")
            end
        end

        local quests = ns.QuestData.GetActiveQuests(true)
        local pinnedId = ns.QuestData.GetPinnedQuestId()
        local pinnedWp = ns.QuestData.GetPinnedWaypoint()
        local pinStatus = pinnedId and "|cff4fd1ffPinned Quest|r"
            or (pinnedWp and "|cffffd448Pinned Radar Target|r" or "|cff00ff96Auto-Closest|r")

        topSummary:SetText(string.format("Active: |cffffffff%d|r  |  Compass: %s  |  DB: %s",
            #quests, pinStatus, ns.QuestData.GetDataSourceLabel()))

        if #quests == 0 then
            for i = 1, #activeRowPool do activeRowPool[i]:Hide() end
            emptyFS:Show()
            content:SetHeight(50)
            if detailPreview then detailPreview:Hide() end
            if detailItems then detailItems:Hide() end
            detailCard.title:ClearAllPoints()
            detailCard.title:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 10, -6)
            detailBody:ClearAllPoints()
            detailBody:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 10, -26)
            detailBody:SetPoint("BOTTOMRIGHT", detailCard, "BOTTOMRIGHT", -10, 6)
            detailCard.title:SetText("|cff4fd1ff" .. ns.L["Quest Details"] .. "|r")
            detailBody:SetText("|cff8899aa" .. ns.L["Select any active quest to inspect objectives and turn-in details."] .. "|r")
            return
        end
        emptyFS:Hide()

        if not selectedDetailQuestId or not ns.QuestData.GetQuestById(selectedDetailQuestId) then
            selectedDetailQuestId = pinnedId or quests[1].questId
        end

        local now = GetTime and GetTime() or 0
        if abandonConfirmQuestId and now > abandonConfirmUntil then
            abandonConfirmQuestId = nil
        end

        local y = 0
        for i = 1, #quests do
            local q = quests[i]
            local qid = q.questId
            local isPinned = (qid == pinnedId)

            local row = AcquireActiveRow(i)
            row._qid = qid
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
            ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.11, 0.13, 0.18, 0.92, 0.25, 0.45, 0.60, 0.70)

            if isPinned then
                row.bar:SetColorTexture(0.31, 0.82, 1.0, 1.0)
            elseif q.isComplete then
                row.bar:SetColorTexture(0.0, 1.0, 0.59, 0.95)
            elseif q.isFailed then
                row.bar:SetColorTexture(1.0, 0.35, 0.35, 0.95)
            else
                row.bar:SetColorTexture(0.45, 0.52, 0.62, 0.75)
            end

            local distStr = ns.FormatYards(q.dist)
            row.rightMeta:SetText(string.format("|cff8899aa%s|r  |cffffffff%s|r", ns.Truncate(q.zoneName, 14), distStr))

            local tColor = q.isComplete and "|cff00ff96" or (isPinned and "|cff4fd1ff" or "|cffffffff")
            local badge = isPinned and "|cff4fd1ff[PIN]|r " or (q.isComplete and "|cff00ff96[?]|r " or "")
            local locTag = ""
            if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTag then
                local qLoc = ns.QuestData.GetLocationContext({
                    questId = qid,
                    kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                    uiMapId = q.target and q.target.uiMapId,
                    x = q.target and q.target.x,
                    y = q.target and q.target.y,
                })
                local tStr = ns.QuestData.FormatLocationTag(qLoc)
                if tStr ~= "" then locTag = " " .. tStr end
            end
            row.titleFS:SetText(string.format("%s%s[%d] %s|r%s", badge, tColor, q.level or 0, q.title, locTag))
            row.objFS:SetText(q.progressSummary)

            row.pinBtn._previewQuestId = qid
            row.pinBtn:SetText(isPinned and "Unpin" or "Pin")
            RegisterFocusable(1, row.pinBtn)

            row.detBtn._previewQuestId = qid
            RegisterFocusable(1, row.detBtn)

            row.shareBtn._previewQuestId = qid
            if q.isPushable then row.shareBtn:Enable() else row.shareBtn:Disable() end
            RegisterFocusable(1, row.shareBtn)

            local isConfirming = (abandonConfirmQuestId == qid)
            row.abBtn._previewQuestId = qid
            row.abBtn:SetText(isConfirming and "|cffff5555Confirm?|r" or "Abandon")
            RegisterFocusable(1, row.abBtn)

            row:Show()
            y = y - 60
        end
        for i = #quests + 1, #activeRowPool do
            activeRowPool[i]:Hide()
        end

        content:SetHeight(math.max(20, math.abs(y)))

        -- Populate Inline Details Card + Live 3D Model & Item Icons (also updates live as you D-Pad or hover quests!)
        local function UpdateDetailCard()
            local det = ns.QuestData.GetQuestDetails(selectedDetailQuestId)
            local intel = (selectedDetailQuestId and ns.QuestData.GetQuestIntel) and ns.QuestData.GetQuestIntel(selectedDetailQuestId) or nil
            local showed3D, vis = false, nil
            if detailPreview then
                showed3D, vis = detailPreview:SetQuest(selectedDetailQuestId, det.isComplete, det.isComplete and "TURNIN" or "OBJECTIVE")
            end
            if detailItems then
                detailItems:SetItems(vis and vis.items or nil)
            end
            local leftOff = showed3D and 106 or 10
            local rightOff = (detailItems and detailItems:IsShown()) and -106 or -10
            detailCard.title:ClearAllPoints()
            detailCard.title:SetPoint("TOPLEFT", detailCard, "TOPLEFT", leftOff, -7)
            detailCard.title:SetPoint("RIGHT", detailCard, "RIGHT", rightOff, 0)
            detailBody:ClearAllPoints()
            detailBody:SetPoint("TOPLEFT", detailCard, "TOPLEFT", leftOff, -27)
            detailBody:SetPoint("BOTTOMRIGHT", detailCard, "BOTTOMRIGHT", -10, 6)

            local xpStr = (intel and intel.xp and intel.xp > 0) and ("  |cff00ff96+" .. ns.QuestData.FormatXP(intel.xp) .. "|r") or ""
            detailCard.title:SetText(string.format("|cff4fd1ff[%d] %s|r%s  |cff8899aa(%s)|r",
                det.level or 0, ns.Truncate(det.title, showed3D and 28 or 36), xpStr, ns.Truncate(det.zoneName, 14)))

            local lines = {}
            if ns.QuestData and ns.QuestData.FormatLocationTooltipLine then
                local dLoc = intel and intel.loc
                if not dLoc and selectedDetailQuestId and ns.QuestData.GetLocationContext then
                    dLoc = ns.QuestData.GetLocationContext({
                        questId = selectedDetailQuestId,
                        kind = det.isComplete and "TURNIN" or "OBJECTIVE",
                    })
                end
                local locLine = ns.QuestData.FormatLocationTooltipLine(dLoc)
                if locLine then
                    table.insert(lines, locLine)
                end
            end
            if det.objectives and #det.objectives > 0 then
                local parts = {}
                for k = 1, math.min(3, #det.objectives) do
                    local o = det.objectives[k]
                    table.insert(parts, (o.finished and "|cff00ff96" or "|cffffffff") .. o.text .. "|r")
                end
                table.insert(lines, table.concat(parts, "  |  "))
            elseif det.isComplete then
                local fin = (det.finisherName ~= "" and det.finisherName) or (intel and intel.finisherName) or "Quest Giver"
                table.insert(lines, "|cff00ff96Quest Complete — Return to " .. fin .. "|r")
            end
            if intel and not det.isComplete and intel.itemDrops and #intel.itemDrops > 0 then
                local idr = intel.itemDrops[1]
                local dParts = {}
                for sIdx = 1, math.min(3, #idr.sources) do
                    local s = idr.sources[sIdx]
                    local rStr = s.isVendor and "|cff00ff96Vendor|r" or (type(s.rate) == "number" and ns.QuestData.FormatDropRate(s.rate) or "Object")
                    table.insert(dParts, s.name .. " (" .. rStr .. ")")
                end
                if #dParts > 0 then
                    table.insert(lines, "|cff4fd1ffDrops:|r " .. table.concat(dParts, ", "))
                end
            elseif intel and intel.nextName and intel.nextName ~= "" then
                table.insert(lines, "|cff8899aaNext in chain:|r |cffffffff" .. intel.nextName .. "|r")
            end
            table.insert(lines, "|cffc5d0dc" .. ns.Truncate(det.description, 175) .. "|r")
            detailBody:SetText(table.concat(lines, "\n"))
        end
        activeQuestDetailUpdater = UpdateDetailCard
        UpdateDetailCard()
    end
end

--------------------------------------------------------------------------------
-- Tab 2: Party Quests (100% Controller-Navigable Group Quest List & Pinning!)
--------------------------------------------------------------------------------
local function BuildPartyTab(panel)
    local rescanBtn = CreateBtn(panel, 2, 112, 22, "Rescan Group")
    rescanBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -4)
    rescanBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.PartyQuests and ns.PartyQuests.ForceRescan then
            ns.PartyQuests.ForceRescan()
        end
        panel:Refresh()
    end)

    local hdrInfo = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hdrInfo:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -8)
    hdrInfo:SetPoint("RIGHT", rescanBtn, "LEFT", -8, 0)
    hdrInfo:SetJustifyH("LEFT")
    ns.ClampFontString(hdrInfo, true)

    local staticCount = #(tabFocusables[2] or {})
    local scrollOuter, content = CreateScrollArea(panel, 650, 394, 2)
    scrollOuter:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -32)

    local emptyFS = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyFS:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -14)
    emptyFS:SetWidth(580)
    emptyFS:SetJustifyH("LEFT")
    emptyFS:SetText("Join a party or raid to view your teammates' active quests, drop rates, and pin their objectives straight to your Compass & Map with your controller.")
    emptyFS:Hide()

    local memberHdrPool = {}
    local memberNonePool = {}
    local partyRowPool = {}

    local function AcquireMemberHdr(idx)
        local fs = memberHdrPool[idx]
        if not fs then
            fs = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetWidth(596)
            fs:SetJustifyH("LEFT")
            ns.ClampFontString(fs, true)
            memberHdrPool[idx] = fs
        end
        return fs
    end

    local function AcquireMemberNone(idx)
        local fs = memberNonePool[idx]
        if not fs then
            fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetWidth(580)
            fs:SetJustifyH("LEFT")
            fs:SetText("|cff778899" .. ns.L["No quests detected yet — target a nearby mob or press Rescan Group."] .. "|r")
            memberNonePool[idx] = fs
        end
        return fs
    end

    local function AcquirePartyRow(idx)
        local row = partyRowPool[idx]
        if row then return row end

        row = CreateFrame("Frame", nil, content, "BackdropTemplate")
        row:SetSize(606, 56)
        row:EnableMouse(true)

        local stripe = row:CreateTexture(nil, "ARTWORK")
        stripe:SetSize(3, 56)
        stripe:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.stripe = stripe

        local pinBtn = CreateBtn(row, nil, 74, 22, "Pin")
        pinBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        pinBtn:SetScript("OnClick", function()
            local q = row._quest
            if not q then return end
            ns.PlayClickSound(true)
            if ns.PartyQuests and ns.PartyQuests.PinQuestEntry then
                ns.PartyQuests.PinQuestEntry(q, row._memberName)
            end
            panel:Refresh()
        end)
        row.pinBtn = pinBtn

        local function ShowPartyRowPreview()
            local q = row._quest
            if q and q.questId and q.questId > 0 and ns.PreviewCard and ns.PreviewCard.ShowForQuest then
                ns.PreviewCard.ShowForQuest(mainFrame, q.questId, { isComplete = q.isComplete })
            end
        end
        local function HidePartyRowPreview()
            if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        end
        row:SetScript("OnEnter", ShowPartyRowPreview)
        row:SetScript("OnLeave", HidePartyRowPreview)
        pinBtn:HookScript("OnEnter", ShowPartyRowPreview)
        pinBtn:HookScript("OnLeave", HidePartyRowPreview)

        local metaFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        metaFS:SetPoint("TOPRIGHT", pinBtn, "TOPLEFT", -8, 10)
        metaFS:SetWidth(120)
        metaFS:SetJustifyH("RIGHT")
        ns.ClampFontString(metaFS, true)
        row.metaFS = metaFS

        local tFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        tFS:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -6)
        tFS:SetPoint("RIGHT", metaFS, "LEFT", -6, 0)
        tFS:SetJustifyH("LEFT")
        ns.ClampFontString(tFS, true)
        row.tFS = tFS

        local sub1 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sub1:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -23)
        sub1:SetPoint("RIGHT", pinBtn, "LEFT", -8, 0)
        sub1:SetJustifyH("LEFT")
        sub1:SetTextColor(0.80, 0.86, 0.92, 1.0)
        ns.ClampFontString(sub1, true)
        row.sub1 = sub1

        local sub2 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sub2:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -38)
        sub2:SetPoint("RIGHT", pinBtn, "LEFT", -8, 0)
        sub2:SetJustifyH("LEFT")
        sub2:SetTextColor(0.66, 0.74, 0.84, 1.0)
        ns.ClampFontString(sub2, true)
        row.sub2 = sub2

        partyRowPool[idx] = row
        return row
    end

    panel.Refresh = function()
        ResetDynamicFocusables(2, staticCount)

        local members = (ns.PartyQuests and ns.PartyQuests.GetMembers) and ns.PartyQuests.GetMembers() or {}
        if #members == 0 then
            for i = 1, #memberHdrPool do memberHdrPool[i]:Hide() end
            for i = 1, #memberNonePool do memberNonePool[i]:Hide() end
            for i = 1, #partyRowPool do partyRowPool[i]:Hide() end
            hdrInfo:SetText("|cff8899aa" .. ns.L["Not currently in a party or raid."] .. "|r")
            emptyFS:Show()
            content:SetHeight(64)
            return
        end
        emptyFS:Hide()

        hdrInfo:SetText(string.format("|cffb49bffGroup Members:|r %d  |cff8899aa(D-Pad + Select to Pin to Compass & Map)|r", #members))

        local pinnedId = ns.QuestData.GetPinnedQuestId()
        local pinnedWp = ns.QuestData.GetPinnedWaypoint()
        local y = 0
        local hdrIdx, noneIdx, rowIdx = 0, 0, 0

        for m = 1, #members do
            local mem = members[m]
            hdrIdx = hdrIdx + 1
            local mHdr = AcquireMemberHdr(hdrIdx)
            mHdr:ClearAllPoints()
            mHdr:SetPoint("TOPLEFT", content, "TOPLEFT", 4, y - 4)
            local hexPrefix = (type(mem.classHex) == "string" and mem.classHex ~= "")
                and (string.sub(mem.classHex, 1, 4) == "|cff" and mem.classHex or ("|cff" .. mem.classHex))
                or "|cffffffff"
            mHdr:SetText(string.format("%s%s|r  |cff8899aa(Lv %d — %d quests)|r",
                hexPrefix, mem.name, mem.level or 0, #mem.quests))
            mHdr:Show()
            y = y - 22

            if #mem.quests == 0 then
                noneIdx = noneIdx + 1
                local noneFS = AcquireMemberNone(noneIdx)
                noneFS:ClearAllPoints()
                noneFS:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y - 2)
                noneFS:Show()
                y = y - 22
            else
                for qi = 1, #mem.quests do
                    local q = mem.quests[qi]
                    local isPinned = (q.questId and pinnedId == q.questId)
                        or (pinnedWp and pinnedWp.isParty and ((q.questId and pinnedWp.questId == q.questId)
                            or (pinnedWp.title and q.title and string.find(pinnedWp.title, q.title, 1, true))))
                    local intel = (q.questId and q.questId > 0 and ns.QuestData.GetQuestIntel) and ns.QuestData.GetQuestIntel(q.questId) or nil

                    rowIdx = rowIdx + 1
                    local row = AcquirePartyRow(rowIdx)
                    row._quest = q
                    row._memberName = mem.name
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
                    ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.10, 0.10, 0.16, 0.94, 0.62, 0.48, 1.0, 0.70)

                    if isPinned then
                        row.stripe:SetColorTexture(0.76, 0.56, 1.0, 1.0)
                    elseif q.isComplete then
                        row.stripe:SetColorTexture(0.0, 1.0, 0.59, 0.95)
                    else
                        row.stripe:SetColorTexture(0.55, 0.44, 0.88, 0.85)
                    end

                    row.pinBtn._previewQuestId = q.questId
                    row.pinBtn._previewIsComplete = q.isComplete
                    row.pinBtn._previewKind = q.isComplete and "TURNIN" or "OBJECTIVE"
                    row.pinBtn:SetText(isPinned and "Unpin" or "Pin")
                    RegisterFocusable(2, row.pinBtn)

                    local xpPart = (intel and intel.xp and intel.xp > 0) and ("|cff00ff96+" .. ns.QuestData.FormatXP(intel.xp) .. "|r ") or ""
                    local distPart = (q.dist and q.dist < 900000) and ns.FormatYards(q.dist) or ns.SafeString(q.progressText, "")
                    row.metaFS:SetText(xpPart .. "|cffffffff" .. distPart .. "|r")

                    local lvStr = (q.level and q.level > 0) and string.format("[%d] ", q.level) or ""
                    local pinTag = isPinned and "|cffb49bff[PIN]|r " or ""
                    row.tFS:SetText(pinTag .. "|cffffffff" .. lvStr .. ns.SafeString(q.title, "Quest") .. "|r")

                    if q.isComplete then
                        row.sub1:SetText("|cff00ff96? Ready to Turn In: " .. ns.SafeString(q.finisherName or (intel and intel.finisherName), "Quest Giver") .. "|r")
                    elseif q.objectiveLines and q.objectiveLines[1] then
                        row.sub1:SetText("- " .. q.objectiveLines[1].text)
                    else
                        row.sub1:SetText(ns.SafeString(q.progressText, "Active"))
                    end

                    if intel and not q.isComplete and intel.itemDrops and #intel.itemDrops > 0 then
                        local idr = intel.itemDrops[1]
                        local dParts = {}
                        for sIdx = 1, math.min(2, #idr.sources) do
                            local s = idr.sources[sIdx]
                            local rStr = s.isVendor and "|cff00ff96Vendor|r" or (type(s.rate) == "number" and ns.QuestData.FormatDropRate(s.rate) or "Object")
                            table.insert(dParts, s.name .. " (" .. rStr .. ")")
                        end
                        row.sub2:SetText("|cff4fd1ffDrops:|r " .. table.concat(dParts, ", "))
                    else
                        row.sub2:SetText(q.zoneName and q.zoneName ~= "" and q.zoneName or (q.isShared and "|cff00ff96Shared with you|r" or "|cff8899aaParty member quest|r"))
                    end

                    row:Show()
                    y = y - 60
                end
            end
            y = y - 6
        end

        for i = hdrIdx + 1, #memberHdrPool do memberHdrPool[i]:Hide() end
        for i = noneIdx + 1, #memberNonePool do memberNonePool[i]:Hide() end
        for i = rowIdx + 1, #partyRowPool do partyRowPool[i]:Hide() end

        content:SetHeight(math.max(20, math.abs(y)))
    end
end

--------------------------------------------------------------------------------
-- Tab 3: Nearby Radar ('!' Pickups, Active Objectives, '?' Turn-Ins)
--------------------------------------------------------------------------------
local function BuildRadarTab(panel)
    local filterDefs = {
        { key = "ALL",       label = "All",        w = 62 },
        { key = "PICKUP",    label = "! Pickups",  w = 88 },
        { key = "OBJECTIVE", label = "Objectives", w = 92 },
        { key = "TURNIN",    label = "? Turn-Ins", w = 92 },
    }
    local filterBtns = {}

    local xOff = 12
    for i = 1, #filterDefs do
        local def = filterDefs[i]
        local b = CreateBtn(panel, 3, def.w, 22, def.label)
        b:SetPoint("TOPLEFT", panel, "TOPLEFT", xOff, -4)
        b:SetScript("OnClick", function()
            ns.PlayClickSound(true)
            radarFilter = def.key
            panel:Refresh()
        end)
        filterBtns[def.key] = b
        xOff = xOff + def.w + 6
    end

    local rescanBtn = CreateBtn(panel, 3, 86, 22, "Rescan")
    rescanBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -4)
    rescanBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.QuestData.InvalidateCaches()
        panel:Refresh()
    end)

    local infoFS = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    infoFS:SetPoint("LEFT", filterBtns["TURNIN"], "RIGHT", 10, 0)
    infoFS:SetPoint("RIGHT", rescanBtn, "LEFT", -8, 0)
    infoFS:SetJustifyH("LEFT")
    ns.ClampFontString(infoFS, true)

    local staticCount = #(tabFocusables[3] or {})

    local scrollOuter, content = CreateScrollArea(panel, 650, 394, 3)
    scrollOuter:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -32)

    local emptyFS = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyFS:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -12)
    emptyFS:SetWidth(580)
    emptyFS:SetJustifyH("LEFT")
    emptyFS:Hide()

    local radarRowPool = {}
    local function AcquireRadarRow(idx)
        local row = radarRowPool[idx]
        if row then return row end

        row = CreateFrame("Frame", nil, content, "BackdropTemplate")
        row:SetSize(606, 44)
        row:EnableMouse(true)

        local stripe = row:CreateTexture(nil, "ARTWORK")
        stripe:SetSize(3, 44)
        stripe:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.stripe = stripe

        local pinBtn = CreateBtn(row, nil, 74, 22, "Pin")
        pinBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        pinBtn:SetScript("OnClick", function()
            local it = row._item
            if not it then return end
            ns.PlayClickSound(true)
            if it.kind == "PICKUP" then
                ns.QuestData.PinWaypoint(it)
            else
                ns.QuestData.PinQuest(it.questId)
            end
            panel:Refresh()
        end)
        row.pinBtn = pinBtn

        local function ShowRadarRowPreview()
            local it = row._item
            if it and it.questId and it.questId > 0 and ns.PreviewCard and ns.PreviewCard.ShowForQuest then
                ns.PreviewCard.ShowForQuest(mainFrame, it.questId, {
                    isComplete = (it.kind == "TURNIN"),
                    kindHint = it.kind,
                })
            end
        end
        local function HideRadarRowPreview()
            if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        end
        row:SetScript("OnEnter", ShowRadarRowPreview)
        row:SetScript("OnLeave", HideRadarRowPreview)
        pinBtn:HookScript("OnEnter", ShowRadarRowPreview)
        pinBtn:HookScript("OnLeave", HideRadarRowPreview)

        local distFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        distFS:SetPoint("RIGHT", pinBtn, "LEFT", -8, 6)
        distFS:SetWidth(116)
        distFS:SetJustifyH("RIGHT")
        ns.ClampFontString(distFS, true)
        row.distFS = distFS

        local titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        titleFS:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -6)
        titleFS:SetPoint("RIGHT", distFS, "LEFT", -6, 0)
        titleFS:SetJustifyH("LEFT")
        ns.ClampFontString(titleFS, true)
        row.titleFS = titleFS

        local subFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        subFS:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -24)
        subFS:SetPoint("RIGHT", pinBtn, "LEFT", -8, 0)
        subFS:SetJustifyH("LEFT")
        subFS:SetTextColor(0.76, 0.82, 0.88, 1.0)
        ns.ClampFontString(subFS, true)
        row.subFS = subFS

        radarRowPool[idx] = row
        return row
    end

    panel.Refresh = function()
        ResetDynamicFocusables(3, staticCount)

        for key, btn in pairs(filterBtns) do
            if key == radarFilter then
                btn:Disable()
            else
                btn:Enable()
            end
        end

        local pos = ns.QuestData.GetPlayerPosition()
        local items = ns.QuestData.GetNearbyRadar(true, radarFilter)

        if not pos then
            infoFS:SetText("|cffffcc00" .. ns.L["Inside Instance (Map Pos N/A)"] .. "|r")
        else
            infoFS:SetText(string.format("|cff8899aa%s|r (%d)", ns.Truncate(pos.mapName, 18), #items))
        end

        if #items == 0 then
            for i = 1, #radarRowPool do radarRowPool[i]:Hide() end
            if not pos then
                emptyFS:SetText(ns.L["Nearby Radar is paused inside dungeons/raids where player coordinates are unavailable."])
            elseif not ns.QuestData.IsQuestieReady() then
                emptyFS:SetText("QuestieDB is not loaded or still initializing. Active quests will appear once coordinates are found.")
            else
                emptyFS:SetText(ns.L["No matching quests or objectives found in this zone. Try switching filter to All."])
            end
            emptyFS:Show()
            content:SetHeight(60)
            return
        end
        emptyFS:Hide()

        local pinnedQuestId = ns.QuestData.GetPinnedQuestId()
        local pinnedWp = ns.QuestData.GetPinnedWaypoint()

        local y = 0
        for i = 1, #items do
            local it = items[i]
            local isPinned = (it.kind ~= "PICKUP" and pinnedQuestId == it.questId)
                or (pinnedWp and pinnedWp.questId == it.questId and pinnedWp.kind == it.kind)

            local row = AcquireRadarRow(i)
            row._item = it
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
            ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.10, 0.12, 0.16, 0.92, 0.25, 0.45, 0.60, 0.70)

            local tagText
            if it.kind == "PICKUP" then
                row.stripe:SetColorTexture(1.0, 0.83, 0.28, 0.95)
                tagText = "|cffffd448[!]|r"
            elseif it.kind == "TURNIN" then
                row.stripe:SetColorTexture(0.0, 1.0, 0.59, 0.95)
                tagText = "|cff00ff96[?]|r"
            else
                row.stripe:SetColorTexture(0.31, 0.82, 1.0, 0.95)
                tagText = "|cff4fd1ff[O]|r"
            end

            row.pinBtn._previewQuestId = it.questId
            row.pinBtn._previewIsComplete = (it.kind == "TURNIN")
            row.pinBtn._previewKind = it.kind
            row.pinBtn:SetText(isPinned and "Pinned" or "Pin")
            RegisterFocusable(3, row.pinBtn)

            local xpMeta = (it.xp and it.xp > 0) and ("|cff00ff96+" .. ns.QuestData.FormatXP(it.xp) .. "|r  ") or ""
            row.distFS:SetText(xpMeta .. "|cffffffff" .. ns.FormatYards(it.dist) .. "|r")

            local rLocTag = ""
            if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTag then
                local rLoc = ns.QuestData.GetLocationContext({
                    questId = it.questId,
                    kind = it.kind,
                    uiMapId = it.uiMapId,
                    x = it.x,
                    y = it.y,
                    extraText = it.subtext,
                })
                local tStr = ns.QuestData.FormatLocationTag(rLoc)
                if tStr ~= "" then rLocTag = " " .. tStr end
            end
            if ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(it.questId) then
                rLocTag = rLocTag .. " |cffffa834[Escort]|r"
            end
            row.titleFS:SetText(string.format("%s [%d] %s%s", tagText, it.level or 0, it.title, rLocTag))
            row.subFS:SetText(string.format("%s  |cff778899(%s)|r", ns.SafeString(it.subtext, ""), ns.Truncate(it.zoneName, 16)))

            row:Show()
            y = y - 48
        end
        for i = #items + 1, #radarRowPool do
            radarRowPool[i]:Hide()
        end

        content:SetHeight(math.max(20, math.abs(y)))
    end
end

--------------------------------------------------------------------------------
-- Tab 3: Settings & Style (Gamepad, Opacity/Scale Steppers, Auto-Quest, Coexist)
--------------------------------------------------------------------------------
local function CreateStepperRow(parent, tabIdx, yOff, label, getLabelFn, onDec, onInc)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, yOff - 4)
    lbl:SetWidth(122)
    lbl:SetJustifyH("LEFT")
    ns.ClampFontString(lbl, true)
    lbl:SetText(label and ns.L[label] or "")

    local decBtn = CreateBtn(parent, tabIdx, 26, 20, "-")
    decBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", 136, yOff)
    decBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        onDec()
        Hub.RefreshAll()
    end)

    local valFS = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valFS:SetPoint("LEFT", decBtn, "RIGHT", 4, 0)
    valFS:SetWidth(58)
    valFS:SetJustifyH("CENTER")
    ns.ClampFontString(valFS, true)

    local incBtn = CreateBtn(parent, tabIdx, 26, 20, "+")
    incBtn:SetPoint("LEFT", valFS, "RIGHT", 4, 0)
    incBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        onInc()
        Hub.RefreshAll()
    end)

    return function()
        valFS:SetText(getLabelFn())
    end
end

local function CreateSliderRow(parent, tabIdx, yOff, label, minVal, maxVal, step, getValFn, setValFn, formatFn)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, yOff - 4)
    lbl:SetWidth(116)
    lbl:SetJustifyH("LEFT")
    ns.ClampFontString(lbl, true)
    lbl:SetText(label and ns.L[label] or "")

    local valFS = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valFS:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, yOff - 4)
    valFS:SetWidth(40)
    valFS:SetJustifyH("RIGHT")
    ns.ClampFontString(valFS, true)

    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation("HORIZONTAL")
    slider:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
    slider:SetPoint("RIGHT", valFS, "LEFT", -6, 0)
    slider:SetHeight(16)
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step or 1)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:EnableMouse(true)
    slider:EnableMouseWheel(true)

    local trackBg = slider:CreateTexture(nil, "BACKGROUND")
    trackBg:SetPoint("LEFT", slider, "LEFT", 0, 0)
    trackBg:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    trackBg:SetHeight(6)
    trackBg:SetColorTexture(0.14, 0.17, 0.24, 0.95)

    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", trackBg, "LEFT", 0, 0)
    fill:SetHeight(6)
    fill:SetWidth(1)
    fill:SetColorTexture(0.31, 0.82, 1.0, 0.90)

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 14)
    thumb:SetColorTexture(0.92, 0.97, 1.0, 1.0)
    slider:SetThumbTexture(thumb)

    local function UpdateVisuals(v)
        local span = math.max(1, maxVal - minVal)
        local pct = ns.Clamp((v - minVal) / span, 0, 1)
        local tw = slider:GetWidth() or 110
        if tw < 10 then tw = 110 end
        fill:SetWidth(math.max(1, pct * tw))
        valFS:SetText(formatFn and formatFn(v) or (tostring(math.floor(v + 0.5)) .. "%"))
    end

    local syncing = false
    slider:SetScript("OnValueChanged", function(self, value, userInput)
        local v = math.floor((value / (step or 1)) + 0.5) * (step or 1)
        v = ns.Clamp(v, minVal, maxVal)
        UpdateVisuals(v)
        if syncing then return end
        setValFn(v)
    end)

    slider:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetValue() or minVal
        local wheelStep = (step and step >= 5) and step or 5
        local nxt = ns.Clamp(cur + (delta > 0 and wheelStep or -wheelStep), minVal, maxVal)
        self:SetValue(nxt)
    end)

    slider:SetScript("OnSizeChanged", function(self)
        UpdateVisuals(self:GetValue() or minVal)
    end)

    -- 100% Gamepad D-Pad Focusable & Adjustable!
    slider._isSlider = true
    slider._minVal = minVal
    slider._maxVal = maxVal
    slider._padStep = (step and step >= 5) and step or 5
    if tabIdx then
        RegisterFocusable(tabIdx, slider)
    end

    return function()
        syncing = true
        local v = ns.Clamp(getValFn() or minVal, minVal, maxVal)
        slider:SetValue(v)
        UpdateVisuals(v)
        syncing = false
    end
end

local function BuildSettingsTab(panel)
    local scrollOuter, content = CreateScrollArea(panel, 650, 422, 4)
    scrollOuter:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -4)
    content:SetHeight(1324)

    local refreshers = {}
    local function AddRefresh(fn) table.insert(refreshers, fn) end

    -- Card 1 (Top-Left): Gamepad & Visual Style (+ Language Selector)
    local c1 = CreateCard(content, 298, 210, "Gamepad & Visual Style")
    c1:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -2)

    local modeBtn = CreateBtn(c1, 4, 134, 22, "")
    modeBtn:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -28)
    modeBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        local nxt = { AUTO = "ON", ON = "OFF", OFF = "AUTO" }
        ns.db.gamepad.mode = nxt[ns.db.gamepad.mode or "AUTO"] or "AUTO"
        ns.ApplyAllStyles()
        Hub.RefreshAll()
    end)
    AddRefresh(function()
        modeBtn:SetText(ns.LF("Pad: %s", ns.db.gamepad.mode or "AUTO"))
    end)

    local iconBtn = CreateBtn(c1, 4, 134, 22, "")
    iconBtn:SetPoint("TOPRIGHT", c1, "TOPRIGHT", -10, -28)
    iconBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.SetGamepadIconStyle(nil, true)
        Hub.RefreshAll()
    end)
    AddRefresh(function()
        local pad = ns.GetPadIcons(16)
        local isPS = (ns.db.gamepad.iconStyle ~= "XBOX")
        iconBtn:SetText((isPS and "PS " or "Xbox ") .. pad.A .. pad.B)
    end)

    local cbGuiNav = CreateCheckbox(c1, 4, "Enable Hub Gamepad Navigation", 244,
        function() return ns.db.gamepad.enableGUINav end,
        function(v) ns.db.gamepad.enableGUINav = v; Hub.UpdateGamepadCapture() end)
    cbGuiNav:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -58)
    AddRefresh(function() cbGuiNav:Refresh() end)

    local cbBorderless = CreateCheckbox(c1, 4, "Borderless Flat Dark UI", 244,
        function() return ns.IsBorderlessUI() end,
        function(v) ns.db.style.borderless = v; ns.ApplyAllStyles() end)
    cbBorderless:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -84)
    AddRefresh(function() cbBorderless:Refresh() end)

    local cbMinimap = CreateCheckbox(c1, 4, "Show Minimap Launcher Icon", 244,
        function() return ns.db.minimap.show end,
        function(v) ns.db.minimap.show = v; Hub.UpdateLauncher() end)
    cbMinimap:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -110)
    AddRefresh(function() cbMinimap:Refresh() end)

    local cb3DPreview = CreateCheckbox(c1, 4, "Show 3D Quest Mob/NPC Previews", 244,
        function() return ns.db.style.show3DPreview ~= false end,
        function(v)
            ns.db.style.show3DPreview = v
            if not v and ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
            Hub.RefreshAll()
        end)
    cb3DPreview:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -136)
    AddRefresh(function() cb3DPreview:Refresh() end)

    local langBtn = CreateBtn(c1, 4, 278, 22, "")
    langBtn:SetPoint("TOPLEFT", c1, "TOPLEFT", 10, -164)
    langBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        local list = ns.SUPPORTED_LOCALES or {}
        if #list == 0 then return end
        local cur = (ns.db and ns.db.locale) or "AUTO"
        local idx = 1
        for i = 1, #list do
            if list[i].code == cur then
                idx = i
                break
            end
        end
        local nextEntry = list[(idx % #list) + 1] or list[1]
        ns.db.locale = nextEntry.code
        if ns.ApplyLocale then ns.ApplyLocale(nextEntry.code) end
        if ns.RefreshBindingLabels then ns.RefreshBindingLabels() end
        ns.FireCallback("SETTINGS_CHANGED")
        Hub.RefreshAll()
        ns.Print(ns.LF("Language set to %s. Type /reload to refresh all labels.", "|cff00ff96" .. nextEntry.label .. "|r"))
    end)
    local langHint = c1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    langHint:SetPoint("TOPLEFT", langBtn, "BOTTOMLEFT", 2, -4)
    langHint:SetPoint("TOPRIGHT", langBtn, "BOTTOMRIGHT", -2, -4)
    langHint:SetJustifyH("LEFT")
    langHint:SetTextColor(0.58, 0.72, 0.85)
    ns.ClampFontString(langHint, true)
    AddRefresh(function()
        local cur = (ns.db and ns.db.locale) or "AUTO"
        local disp = ns.GetLocaleDisplayName and ns.GetLocaleDisplayName(cur) or cur
        langBtn:SetText(ns.LF("Language: %s", disp))
        langHint:SetText(ns.L["Reload UI to apply language to all tabs."])
    end)

    -- Card 2 (Top-Right): Opacity & Scale Sliders (smooth 25%-100%, full D-Pad L/R support!)
    local c2 = CreateCard(content, 298, 224, "Opacity & Scale")
    c2:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -2)

    AddRefresh(CreateSliderRow(c2, 4, -28, "Compass Opacity", 25, 100, 1,
        function() return math.floor((ns.db.compass.alpha or 0.92) * 100 + 0.5) end,
        function(v) ns.db.compass.alpha = ns.ClampAlpha(v / 100.0, 0.25); ns.ApplyAllStyles() end))

    AddRefresh(CreateSliderRow(c2, 4, -54, "Compass Scale", 70, 150, 5,
        function() return math.floor((ns.db.compass.scale or 1.0) * 100 + 0.5) end,
        function(v) ns.db.compass.scale = ns.ClampScale(v / 100.0); ns.ApplyAllStyles() end))

    AddRefresh(CreateSliderRow(c2, 4, -80, "Tracker Opacity", 25, 100, 1,
        function() return math.floor((ns.db.tracker.alpha or 0.88) * 100 + 0.5) end,
        function(v)
            local a = ns.ClampAlpha(v / 100.0, 0.25)
            ns.db.tracker.alpha = a
            if ns.db.party then ns.db.party.alpha = a end
            ns.ApplyAllStyles()
        end))

    AddRefresh(CreateSliderRow(c2, 4, -106, "Tracker Scale", 70, 150, 5,
        function() return math.floor((ns.db.tracker.scale or 1.0) * 100 + 0.5) end,
        function(v) ns.db.tracker.scale = ns.ClampScale(v / 100.0); ns.ApplyAllStyles() end))

    AddRefresh(CreateSliderRow(c2, 4, -132, "Quest Item Opacity", 25, 100, 1,
        function() return math.floor((ns.db.itemHelper.alpha or 0.92) * 100 + 0.5) end,
        function(v) ns.db.itemHelper.alpha = ns.ClampAlpha(v / 100.0, 0.25); ns.ApplyAllStyles() end))

    AddRefresh(CreateSliderRow(c2, 4, -158, "Hub Opacity", 35, 100, 1,
        function() return math.floor((ns.db.hub.alpha or 0.96) * 100 + 0.5) end,
        function(v) ns.db.hub.alpha = ns.ClampAlpha(v / 100.0, 0.35); ns.ApplyAllStyles() end))

    AddRefresh(CreateStepperRow(c2, 4, -184, "Tracker Max Quests",
        function() return tostring(ns.db.tracker.maxQuests or 6) end,
        function() ns.db.tracker.maxQuests = ns.Clamp((ns.db.tracker.maxQuests or 6) - 1, 2, 10); ns.Tracker.Refresh() end,
        function() ns.db.tracker.maxQuests = ns.Clamp((ns.db.tracker.maxQuests or 6) + 1, 2, 10); ns.Tracker.Refresh() end))

    -- Card 3 (Bottom-Left): Compass, Tracker, Party Box & Questie Coexistence
    local c3 = CreateCard(content, 298, 348, "Compass, Trackers & Party")
    c3:SetPoint("TOPLEFT", c1, "BOTTOMLEFT", 0, -8)

    local c3Boxes = {
        { "Show Floating Compass Arrow",
          function() return ns.db.compass.enabled end,
          function(v) ns.db.compass.enabled = v; ns.Compass.ApplySettings() end },
        { "Auto-Target Closest Objective",
          function() return ns.db.compass.autoTarget end,
          function(v) ns.db.compass.autoTarget = v; ns.Compass.ForceRefresh() end },
        { "Hide Compass Inside Instances",
          function() return ns.db.compass.hideInInstances end,
          function(v) ns.db.compass.hideInInstances = v; ns.Compass.ForceRefresh() end },
        { "Lock Compass Position",
          function() return ns.db.compass.locked end,
          function(v) ns.db.compass.locked = v end },
        { "Show QuestPad Quest Tracker",
          function() return ns.db.tracker.enabled end,
          function(v) ns.db.tracker.enabled = v; ns.Tracker.ApplySettings(); ns.QuestData.ApplyTrackerCoexistence() end },
        { "Auto-Minimize Tracker in Dungeons",
          function() return ns.db.tracker.autoCollapseInInstances == true end,
          function(v)
              ns.db.tracker.autoCollapseInInstances = v
              if ns.Tracker and ns.Tracker.SyncInstanceCollapse then ns.Tracker.SyncInstanceCollapse(true) end
          end },
        { "Lock Tracker Position",
          function() return ns.db.tracker.locked end,
          function(v) ns.db.tracker.locked = v end },
        { "Show Separate Party Quests Box",
          function() return ns.db.party.enabled end,
          function(v) ns.db.party.enabled = v; ns.PartyQuests.ApplySettings() end },
        { "Snap Party Box Under Tracker",
          function() return ns.db.party.snapUnderTracker end,
          function(v) ns.db.party.snapUnderTracker = v; ns.PartyQuests.UpdatePosition() end },
        { "Lock Party Quests Position",
          function() return ns.db.party.locked end,
          function(v) ns.db.party.locked = v end },
        { "Hide Questie Tracker (Keep Pins)",
          function() return ns.db.coexist.hideQuestieTracker end,
          function(v) ns.db.coexist.hideQuestieTracker = v; ns.QuestData.ApplyTrackerCoexistence() end },
        { "Hide Blizzard Quest Tracker",
          function() return ns.db.coexist.hideBlizzardTracker end,
          function(v) ns.db.coexist.hideBlizzardTracker = v; ns.QuestData.ApplyTrackerCoexistence() end },
    }
    for idx = 1, #c3Boxes do
        local def = c3Boxes[idx]
        local cb = CreateCheckbox(c3, 4, def[1], 244, def[2], def[3])
        cb:SetPoint("TOPLEFT", c3, "TOPLEFT", 10, -26 - (idx - 1) * 26)
        AddRefresh(function() cb:Refresh() end)
    end

    -- Card 4 (Bottom-Right): Auto-Quest, Smart Rewards & Quest Item Helper
    local c4 = CreateCard(content, 298, 266, "Auto-Quest, Rewards & Items")
    c4:SetPoint("TOPLEFT", c2, "BOTTOMLEFT", 0, -8)

    local htNote = ns.IsAddonLoaded("HumanTankEasyMode") and "HumanTank Tank Reward Priority" or "Tank Gear Reward Priority"
    local c4Boxes = {
        { "Auto-Accept NPC Quests",
          function() return ns.db.autoQuest.autoAccept end,
          function(v) ns.db.autoQuest.autoAccept = v end },
        { "Auto-Turn-In (Pause on Choices)",
          function() return ns.db.autoQuest.autoTurnIn end,
          function(v) ns.db.autoQuest.autoTurnIn = v end },
        { "Hold Shift to Pause Auto-Quest",
          function() return ns.db.autoQuest.skipShiftHold end,
          function(v) ns.db.autoQuest.skipShiftHold = v end },
        { "Smart Quest Reward Helper",
          function() return ns.db.autoQuest.smartRewards end,
          function(v) ns.db.autoQuest.smartRewards = v end },
        { htNote,
          function() return ns.db.autoQuest.tankPriority end,
          function(v) ns.db.autoQuest.tankPriority = v end },
        { "Out-of-Combat Quest Item Card",
          function() return ns.db.itemHelper.enabled end,
          function(v) ns.db.itemHelper.enabled = v; ns.QuestItemHelper.ApplySettings() end },
        { "Only Show for Active Quest",
          function() return ns.db.itemHelper.onlyActiveQuest ~= false end,
          function(v) ns.db.itemHelper.onlyActiveQuest = v; ns.QuestItemHelper.Refresh() end },
        { "Auto-Sync QPAD_ITEM Macro",
          function() return ns.db.itemHelper.syncMacro end,
          function(v) ns.db.itemHelper.syncMacro = v; ns.QuestItemHelper.Refresh() end },
    }
    for idx = 1, #c4Boxes do
        local def = c4Boxes[idx]
        local cb = CreateCheckbox(c4, 4, def[1], 244, def[2], def[3])
        cb:SetPoint("TOPLEFT", c4, "TOPLEFT", 10, -26 - (idx - 1) * 24)
        AddRefresh(function() cb:Refresh() end)
    end

    local macroBtn = CreateBtn(c4, 4, 132, 22, "Grab Item Macro")
    macroBtn:SetPoint("BOTTOMLEFT", c4, "BOTTOMLEFT", 10, 10)
    macroBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.QuestItemHelper.GrabMacro()
    end)

    local resetBtn = CreateBtn(c4, 4, 132, 22, "Reset Positions")
    resetBtn:SetPoint("BOTTOMRIGHT", c4, "BOTTOMRIGHT", -10, 10)
    resetBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        ns.ResetPositions()
    end)

    -- Card 5 (Full Width Bottom): World Map, Minimap, Fog Reveal & Dungeon Maps
    local c5 = CreateCard(content, 604, 304, "World Map, Minimap, Transparent Fog & Dungeon Maps")
    c5:SetPoint("TOPLEFT", c3, "BOTTOMLEFT", 0, -8)

    local mapLeftBoxes = {
        { "Enable World Map & Minimap Pins",
          function() return ns.db.map.enabled end,
          function(v) ns.db.map.enabled = v; ns.MapOverlay.ApplySettings() end },
        { "Replace Blizzard Quest Icons",
          function() return ns.db.map.replaceBlizzardIcons end,
          function(v) ns.db.map.replaceBlizzardIcons = v; ns.MapOverlay.ApplySettings() end },
        { "Show Available (!) Quest Pickups",
          function() return ns.db.map.showAvailable end,
          function(v) ns.db.map.showAvailable = v; ns.MapOverlay.ApplySettings() end },
        { "Hide Low-Level (!) Quests",
          function() return ns.db.map.hideLowLevel end,
          function(v)
              ns.db.map.hideLowLevel = v
              if ns.MapOverlay and ns.MapOverlay.SyncBlizzardLowLevelTracking then
                  ns.MapOverlay.SyncBlizzardLowLevelTracking(not v)
              end
              ns.QuestData.InvalidateCaches()
              ns.MapOverlay.ApplySettings()
          end },
        { "Show Objective Spawn Areas",
          function() return ns.db.map.showAreas end,
          function(v) ns.db.map.showAreas = v; ns.MapOverlay.ApplySettings() end },
        { "Show Est. Fight Win Odds",
          function() return ns.db.map.showWinOdds ~= false end,
          function(v)
              ns.db.map.showWinOdds = v
              if ns.Tooltips and ns.Tooltips.RefreshTargetOdds then ns.Tooltips.RefreshTargetOdds() end
          end },
        { "Transparent Unexplored Map Fog",
          function() return ns.db.map.revealFog ~= false end,
          function(v) ns.db.map.revealFog = v; if ns.MapReveal and ns.MapReveal.ApplySettings then ns.MapReveal.ApplySettings() end end },
        { "Auto-Open Dungeon Map in Instances",
          function() return ns.db.map.autoDungeonMap ~= false end,
          function(v) ns.db.map.autoDungeonMap = v end },
        { "Compact Floating Dungeon Overlay",
          function() return ns.db.map.dungeonMapCompact == true end,
          function(v)
              ns.db.map.dungeonMapCompact = v
              if ns.DungeonMap and ns.DungeonMap.ApplyLayoutMode then ns.DungeonMap.ApplyLayoutMode() end
          end },
        { "Movable Blizzard Windows (Mouse Drag)",
          function() return ns.db.style.movableBlizzFrames ~= false end,
          function(v)
              ns.db.style.movableBlizzFrames = v
              if ns.ApplyMovableBlizzFrames then ns.ApplyMovableBlizzFrames() end
          end },
    }
    for idx = 1, #mapLeftBoxes do
        local def = mapLeftBoxes[idx]
        local cb = CreateCheckbox(c5, 4, def[1], 256, def[2], def[3])
        cb:SetPoint("TOPLEFT", c5, "TOPLEFT", 10, -26 - (idx - 1) * 26)
        AddRefresh(function() cb:Refresh() end)
    end

    local mapRightBoxes = {
        { "Show on World Map",
          function() return ns.db.map.showWorldMap end,
          function(v) ns.db.map.showWorldMap = v; ns.MapOverlay.ApplySettings() end },
        { "Show on Minimap (Masked)",
          function() return ns.db.map.showMinimap end,
          function(v) ns.db.map.showMinimap = v; ns.MapOverlay.ApplySettings() end },
        { "Show Quest NPC Patrol Paths",
          function() return ns.db.map.showPatrols end,
          function(v) ns.db.map.showPatrols = v; ns.MapOverlay.ApplySettings() end },
        { "Show Est. Mob Kill XP (Solo/Party)",
          function() return ns.db.map.showKillXP ~= false end,
          function(v) ns.db.map.showKillXP = v end },
        { "Quest Loot Sparkles (Survives Presets)",
          function() return ns.db.style.lootSparkles ~= false end,
          function(v) ns.db.style.lootSparkles = v; if ns.ApplyLootSparkles then ns.ApplyLootSparkles(true) end end },
    }
    for idx = 1, #mapRightBoxes do
        local def = mapRightBoxes[idx]
        local cb = CreateCheckbox(c5, 4, def[1], 256, def[2], def[3])
        cb:SetPoint("TOPLEFT", c5, "TOPLEFT", 312, -26 - (idx - 1) * 24)
        AddRefresh(function() cb:Refresh() end)
    end

    -- Map Pin Scale & Fog Transparency Sliders inside Card 5 right column (full D-Pad L/R support!)
    local mapScaleHolder = CreateFrame("Frame", nil, c5)
    mapScaleHolder:SetSize(284, 24)
    mapScaleHolder:SetPoint("TOPLEFT", c5, "TOPLEFT", 304, -150)
    AddRefresh(CreateSliderRow(mapScaleHolder, 4, -2, "Map Pin Scale", 70, 150, 5,
        function() return math.floor((ns.db.map.iconScale or 1.0) * 100 + 0.5) end,
        function(v) ns.db.map.iconScale = ns.ClampScale(v / 100.0); ns.MapOverlay.ApplySettings() end))

    local fogAlphaHolder = CreateFrame("Frame", nil, c5)
    fogAlphaHolder:SetSize(284, 24)
    fogAlphaHolder:SetPoint("TOPLEFT", c5, "TOPLEFT", 304, -178)
    AddRefresh(CreateSliderRow(fogAlphaHolder, 4, -2, "Fog See-Through", 25, 100, 5,
        function() return math.floor((ns.db.map.fogRevealAlpha or 0.40) * 100 + 0.5) end,
        function(v)
            local wasEnabled = (ns.db.map.revealFog ~= false)
            ns.db.map.revealFog = true
            ns.db.map.fogRevealAlpha = ns.Clamp(v / 100.0, 0.25, 1.00)
            if ns.MapReveal and ns.MapReveal.ApplySettings then ns.MapReveal.ApplySettings() end
            if not wasEnabled and panel and panel.Refresh then panel:Refresh() end
        end))

    local dAlphaHolder = CreateFrame("Frame", nil, c5)
    dAlphaHolder:SetSize(284, 24)
    dAlphaHolder:SetPoint("TOPLEFT", c5, "TOPLEFT", 304, -206)
    AddRefresh(CreateSliderRow(dAlphaHolder, 4, -2, "Dungeon Map Opacity", 25, 100, 5,
        function() return math.floor((ns.db.map.dungeonMapAlpha or 0.95) * 100 + 0.5) end,
        function(v)
            if ns.DungeonMap and ns.DungeonMap.SetAlpha then
                ns.DungeonMap.SetAlpha(v / 100.0)
            else
                ns.db.map.dungeonMapAlpha = ns.Clamp(v / 100.0, 0.25, 1.00)
            end
        end))

    -- 1-Tap Controller Helpers: Dungeon Map, Hub Macro & Enable QuestieDB
    local dungeonMapBtn = CreateBtn(c5, 4, 280, 22, "|cffd2a4ffOpen Standalone Dungeon Map|r")
    dungeonMapBtn:SetPoint("TOPLEFT", c5, "TOPLEFT", 312, -236)
    dungeonMapBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.DungeonMap and ns.DungeonMap.Open then
            ns.DungeonMap.Open()
        end
    end)

    local hubMacroBtn = CreateBtn(c5, 4, 136, 22, "Grab Hub Macro")
    hubMacroBtn:SetPoint("TOPLEFT", c5, "TOPLEFT", 312, -266)
    hubMacroBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.QuestItemHelper and ns.QuestItemHelper.GrabHubMacro then
            ns.QuestItemHelper.GrabHubMacro()
        end
    end)

    local enableDbBtn = CreateBtn(c5, 4, 136, 22, "Enable QuestieDB")
    enableDbBtn:SetPoint("LEFT", hubMacroBtn, "RIGHT", 8, 0)
    enableDbBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.EnableQuestieDB then ns.EnableQuestieDB() end
    end)
    AddRefresh(function()
        if ns.QuestData and ns.QuestData.IsQuestieReady() then
            enableDbBtn:SetText("|cff00ff96QuestieDB Active|r")
            enableDbBtn:Disable()
        else
            enableDbBtn:SetText("Enable QuestieDB")
            enableDbBtn:Enable()
        end
    end)

    -- Card 6 (Full Width): GPS Turn-by-Turn Navigation (Roads, Gryphons, Boats, Zeppelins & Tram)
    local c6 = CreateCard(content, 604, 154, "GPS Navigation (Roads, Gryphons, Boats, Zeppelins & Tram)")
    c6:SetPoint("TOPLEFT", c5, "BOTTOMLEFT", 0, -8)

    local gpsLeftBoxes = {
        { "Enable GPS Road & Transit Routing",
          function() return not (ns.db.gps and ns.db.gps.enabled == false) end,
          function(v)
              ns.db.gps.enabled = v
              if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
              if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
              if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
          end },
        { "Draw GPS Route Line on Minimap",
          function() return not (ns.db.gps and ns.db.gps.showMinimapLine == false) end,
          function(v) ns.db.gps.showMinimapLine = v; if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end end },
        { "Draw GPS Route Line on World Map",
          function() return not (ns.db.gps and ns.db.gps.showWorldMapLine == false) end,
          function(v) ns.db.gps.showWorldMapLine = v; if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end end },
    }
    for idx = 1, #gpsLeftBoxes do
        local def = gpsLeftBoxes[idx]
        local cb = CreateCheckbox(c6, 4, def[1], 270, def[2], def[3])
        cb:SetPoint("TOPLEFT", c6, "TOPLEFT", 10, -26 - (idx - 1) * 28)
        AddRefresh(function() cb:Refresh() end)
    end

    local gpsAlphaHolder = CreateFrame("Frame", nil, c6)
    gpsAlphaHolder:SetSize(284, 24)
    gpsAlphaHolder:SetPoint("TOPLEFT", c6, "TOPLEFT", 2, -114)
    AddRefresh(CreateSliderRow(gpsAlphaHolder, 4, -2, "Nav Line Opacity", 20, 100, 5,
        function() return math.floor(((ns.db.gps and ns.db.gps.lineAlpha) or 0.70) * 100 + 0.5) end,
        function(v)
            if ns.db and ns.db.gps then
                ns.db.gps.lineAlpha = ns.Clamp(v / 100.0, 0.20, 1.00)
            end
            if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
        end))

    local gpsModeToggle = CreateBtn(c6, 4, 276, 24, "")
    gpsModeToggle:SetPoint("TOPLEFT", c6, "TOPLEFT", 312, -28)
    gpsModeToggle:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.NavRouter and ns.NavRouter.SetMode then
            local nxt = (ns.NavRouter.GetMode() == "SAFE") and "FAST" or "SAFE"
            ns.NavRouter.SetMode(nxt)
            if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
        end
    end)
    AddRefresh(function()
        local isSafe = not (ns.db.gps and ns.db.gps.mode == "FAST")
        gpsModeToggle:SetText(isSafe and ("|cff00ff96" .. ns.L["Path: Safest / Common-Sense"] .. "|r") or ("|cffffd100" .. ns.L["Path: Shortest / Fastest"] .. "|r"))
    end)

    local gpsKnownCb = CreateCheckbox(c6, 4, "Use Only Unlocked Flight Paths", 270,
        function() return not (ns.db.gps and ns.db.gps.onlyKnownFlights == false) end,
        function(v)
            ns.db.gps.onlyKnownFlights = v
            if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
            if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
        end)
    gpsKnownCb:SetPoint("TOPLEFT", c6, "TOPLEFT", 312, -56)
    AddRefresh(function() gpsKnownCb:Refresh() end)

    local gpsTpCb = CreateCheckbox(c6, 4, "Suggest Teleport & Hearth Shortcuts", 270,
        function() return not (ns.db.gps and ns.db.gps.useClassTeleports == false) end,
        function(v)
            ns.db.gps.useClassTeleports = v
            if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
            if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
        end)
    gpsTpCb:SetPoint("TOPLEFT", c6, "TOPLEFT", 312, -82)
    AddRefresh(function() gpsTpCb:Refresh() end)

    local gpsHintFS = c6:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gpsHintFS:SetPoint("TOPLEFT", c6, "TOPLEFT", 314, -110)
    gpsHintFS:SetWidth(274)
    gpsHintFS:SetJustifyH("LEFT")
    gpsHintFS:SetTextColor(0.66, 0.76, 0.88)
    AddRefresh(function()
        local cnt = (ns.NavRouter and ns.NavRouter.GetKnownFlightCount) and ns.NavRouter.GetKnownFlightCount() or 0
        local fac = (ns.NavRouter and ns.NavRouter.GetPlayerFaction) and ns.NavRouter.GetPlayerFaction() or nil
        local facTag = (fac == "Horde") and "|cffff5555Horde|r (Zeppelins + Neutral Boats)"
            or ((fac == "Alliance") and "|cff4fd1ffAlliance|r (Boats + Tram + Portals)" or "Detecting faction...")
        if cnt > 0 then
            gpsHintFS:SetText(string.format("%s\nSynced |cff00ff96%d|r unlocked Flight Masters.", facTag, cnt))
        else
            gpsHintFS:SetText(facTag .. "\nVisit any Flight Master once to auto-sync your flight paths.")
        end
    end)

    -- Card 7 (Full Width): Satellite Terrain Map & Optional World Map POI Layers
    local c7 = CreateCard(content, 604, 134, "Satellite Terrain Map & Optional Map Layers (Zero Clutter)")
    c7:SetPoint("TOPLEFT", c6, "BOTTOMLEFT", 0, -8)

    local terrainCb = CreateCheckbox(c7, 4, "Satellite Terrain Map (L1 on World Map)", 276,
        function() return ns.db.map.terrainMap ~= false end,
        function(v)
            ns.db.map.terrainMap = v
            if ns.MapTerrain and ns.MapTerrain.ApplySettings then ns.MapTerrain.ApplySettings() end
        end)
    terrainCb:SetPoint("TOPLEFT", c7, "TOPLEFT", 10, -28)
    AddRefresh(function() terrainCb:Refresh() end)

    local coordsCb = CreateCheckbox(c7, 4, "Show Player & Cursor Map Coordinates", 276,
        function() return ns.db.map.showCoords ~= false end,
        function(v)
            ns.db.map.showCoords = v
            if ns.MapTerrain and ns.MapTerrain.ApplySettings then ns.MapTerrain.ApplySettings() end
        end)
    coordsCb:SetPoint("TOPLEFT", c7, "TOPLEFT", 10, -56)
    AddRefresh(function() coordsCb:Refresh() end)

    local tAlphaHolder = CreateFrame("Frame", nil, c7)
    tAlphaHolder:SetSize(284, 24)
    tAlphaHolder:SetPoint("TOPLEFT", c7, "TOPLEFT", 2, -92)
    AddRefresh(CreateSliderRow(tAlphaHolder, 4, -2, "Terrain Opacity", 35, 100, 5,
        function() return math.floor(((ns.db.map and ns.db.map.terrainAlpha) or 0.90) * 100 + 0.5) end,
        function(v)
            ns.db.map.terrainMap = true
            ns.db.map.terrainAlpha = ns.Clamp(v / 100.0, 0.35, 1.00)
            if ns.MapTerrain and ns.MapTerrain.ApplySettings then ns.MapTerrain.ApplySettings() end
        end))

    local rareCb = CreateCheckbox(c7, 4, "Show Zone Rare Mobs on World Map", 272,
        function() return ns.db.map.showRares == true end,
        function(v) ns.db.map.showRares = v; if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end end)
    rareCb:SetPoint("TOPLEFT", c7, "TOPLEFT", 312, -28)
    AddRefresh(function() rareCb:Refresh() end)

    local svcCb = CreateCheckbox(c7, 4, "Show Town Services (Repair/Inn/Bank)", 272,
        function() return ns.db.map.showServices == true end,
        function(v) ns.db.map.showServices = v; if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end end)
    svcCb:SetPoint("TOPLEFT", c7, "TOPLEFT", 312, -56)
    AddRefresh(function() svcCb:Refresh() end)

    local gatherCb = CreateCheckbox(c7, 4, "Show Herbs, Ore Veins & Chests", 272,
        function() return ns.db.map.showGathering == true end,
        function(v) ns.db.map.showGathering = v; if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end end)
    gatherCb:SetPoint("TOPLEFT", c7, "TOPLEFT", 312, -84)
    AddRefresh(function() gatherCb:Refresh() end)

    panel.Refresh = function()
        for i = 1, #refreshers do
            refreshers[i]()
        end
    end
end

--------------------------------------------------------------------------------
-- Tab 5: Quick Find (Controller 1-Tap Service Presets + Universal Search)
--------------------------------------------------------------------------------
local quickFindQuery = ""
local quickFindPreset = "REPAIR"
local quickFindEditBox = nil

local function BuildQuickFindTab(panel)
    local hdrFS = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hdrFS:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -8)
    hdrFS:SetWidth(350)
    hdrFS:SetJustifyH("LEFT")
    ns.ClampFontString(hdrFS, true)
    hdrFS:SetText("|cff4fd1ff" .. ns.L["1-Tap Nearest Services"] .. "|r  |cff8899aa" .. ns.L["(or search any NPC, Quest, or Dungeon)"] .. "|r")

    local searchBox = CreateFrame("EditBox", "QuestPadQuickFindSearchBox", panel, "InputBoxTemplate")
    searchBox:SetSize(218, 22)
    searchBox:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -86, -4)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(48)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        quickFindQuery = self:GetText() or ""
        self:ClearFocus()
        panel:Refresh()
    end)
    searchBox:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            quickFindQuery = self:GetText() or ""
            panel:Refresh()
        end
    end)
    searchBox:SetScript("OnEditFocusGained", function()
        Hub.UpdateGamepadCapture()
    end)
    searchBox:SetScript("OnEditFocusLost", function()
        Hub.UpdateGamepadCapture()
    end)
    quickFindEditBox = searchBox

    local clearBtn = CreateBtn(panel, 5, 68, 22, "Clear")
    clearBtn:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
    clearBtn:SetScript("OnClick", function()
        ns.PlayClickSound(false)
        quickFindQuery = ""
        searchBox:SetText("")
        searchBox:ClearFocus()
        panel:Refresh()
    end)

    -- 3x3 Controller-Friendly 1-Tap Service Preset Grid
    local presets = (ns.QuickFind and ns.QuickFind.GetPresets) and ns.QuickFind.GetPresets() or {}
    local presetBtns = {}
    local cols = 3
    local btnW, btnH = 212, 24
    for i = 1, #presets do
        local def = presets[i]
        local col = (i - 1) % cols
        local rowIdx = math.floor((i - 1) / cols)
        local b = CreateBtn(panel, 5, btnW, btnH, (def.color or "|cff4fd1ff") .. def.label .. "|r")
        b:SetPoint("TOPLEFT", panel, "TOPLEFT", 12 + col * (btnW + 7), -34 - rowIdx * (btnH + 4))
        b:SetScript("OnClick", function()
            ns.PlayClickSound(true)
            quickFindQuery = ""
            searchBox:SetText("")
            searchBox:ClearFocus()
            quickFindPreset = def.key
            panel:Refresh()
        end)
        presetBtns[i] = { btn = b, key = def.key, label = def.label, color = def.color }
    end

    local staticCount = #(tabFocusables[5] or {})

    local scrollOuter, content = CreateScrollArea(panel, 650, 294, 5)
    scrollOuter:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -122)

    local emptyFS = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyFS:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -12)
    emptyFS:SetWidth(580)
    emptyFS:SetJustifyH("LEFT")
    emptyFS:Hide()

    local qfRowPool = {}
    local function AcquireQFRow(idx)
        local row = qfRowPool[idx]
        if row then return row end
        row = CreateFrame("Frame", nil, content, "BackdropTemplate")
        row:SetSize(606, 38)
        row:EnableMouse(true)

        local routeBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        routeBtn:SetSize(84, 22)
        routeBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        routeBtn:SetText("|cff00ff96Route|r")
        ns.ClampButtonText(routeBtn, 4)
        routeBtn:SetScript("OnClick", function(self)
            local e = self._entry
            if e and ns.QuickFind and ns.QuickFind.RouteToEntry then
                ns.PlayClickSound(true)
                ns.QuickFind.RouteToEntry(e)
            end
        end)
        row.routeBtn = routeBtn

        local distFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        distFS:SetPoint("RIGHT", routeBtn, "LEFT", -8, 0)
        distFS:SetWidth(68)
        distFS:SetJustifyH("RIGHT")
        ns.ClampFontString(distFS, true)
        row.distFS = distFS

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        nameFS:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -5)
        nameFS:SetPoint("RIGHT", distFS, "LEFT", -6, 0)
        nameFS:SetJustifyH("LEFT")
        ns.ClampFontString(nameFS, true)
        row.nameFS = nameFS

        local subFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        subFS:SetPoint("TOPLEFT", nameFS, "BOTTOMLEFT", 0, -2)
        subFS:SetPoint("RIGHT", distFS, "LEFT", -6, 0)
        subFS:SetJustifyH("LEFT")
        subFS:SetTextColor(0.72, 0.80, 0.90)
        ns.ClampFontString(subFS, true)
        row.subFS = subFS

        row:SetScript("OnEnter", function(self)
            local e = self._entry
            if e and type(e.npcId) == "number" and e.npcId > 0 and ns.PreviewCard and ns.PreviewCard.ShowForSpawn then
                ns.PreviewCard.ShowForSpawn(mainFrame, {
                    npcId = e.npcId,
                    name = e.name,
                    levelText = e.subName or e.zoneName or "",
                    badge = (e.kind == "RARE") and "RARE MOB" or "QUICK FIND",
                    badgeColor = (e.kind == "RARE") and { 0.86, 0.45, 1.0 } or { 0.31, 0.82, 1.0 },
                })
            end
        end)
        row:SetScript("OnLeave", function()
            if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        end)

        qfRowPool[idx] = row
        return row
    end

    panel.Refresh = function()
        ResetDynamicFocusables(5, staticCount)
        for i = 1, #qfRowPool do qfRowPool[i]:Hide() end

        local qTrim = ns.SafeString(quickFindQuery, ""):gsub("^%s+", ""):gsub("%s+$", "")
        local results = {}
        if #qTrim >= 2 and ns.QuickFind and ns.QuickFind.Search then
            hdrFS:SetText("|cff4fd1ffSearch:|r \"" .. ns.Truncate(qTrim, 26) .. "\"")
            results = ns.QuickFind.Search(qTrim, 30)
        elseif ns.QuickFind and ns.QuickFind.FindByPreset then
            local pLabel = quickFindPreset
            for pi = 1, #presetBtns do
                if presetBtns[pi].key == quickFindPreset then
                    pLabel = presetBtns[pi].label
                    break
                end
            end
            hdrFS:SetText("|cff00ff96Nearest " .. pLabel .. "|r  |cff8899aa(sorted closest-first)|r")
            results = ns.QuickFind.FindByPreset(quickFindPreset, 24)
        end

        if #results == 0 then
            emptyFS:SetText(#qTrim >= 2
                and ("No matches found for \"" .. qTrim .. "\". Try a shorter name or tap a service preset above.")
                or "No entries found yet. Make sure QuestieDB is enabled (/qpad enabledb).")
            emptyFS:Show()
            content:SetHeight(60)
            return
        end
        emptyFS:Hide()

        local y = -4
        for i = 1, #results do
            local r = results[i]
            local e = r.entry
            if e then
                local row = AcquireQFRow(i)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y)
                ns.ApplyBackdropStyle(row, ns.BACKDROP_CLASSIC_CARD, 0.08, 0.10, 0.14, 0.92, 0.25, 0.45, 0.62, 0.72)
                row._entry = e
                row.routeBtn._entry = e
                local kindColor = (e.kind == "RARE" and "|cffe28aff")
                    or (e.kind == "DUNGEON" and "|cffd2a4ff")
                    or (e.kind == "QUEST" and "|cffffd448")
                    or "|cffffffff"
                row.nameFS:SetText(kindColor .. (e.name or "Unknown") .. "|r")
                local sub = e.subName or ""
                if e.zoneName and e.zoneName ~= "" and not string.find(sub, e.zoneName, 1, true) then
                    sub = (sub ~= "" and (sub .. " • " .. e.zoneName)) or e.zoneName
                end
                row.subFS:SetText(sub)
                row.distFS:SetText((r.dist and r.dist < 900000) and ("|cff4fd1ff" .. ns.FormatYards(r.dist) .. "|r") or "|cff7f8fa6Far|r")
                RegisterFocusable(5, row.routeBtn)
                row:Show()
                y = y - 42
            end
        end
        content:SetHeight(math.max(60, math.abs(y) + 8))
    end
end

--------------------------------------------------------------------------------
-- Hub Main Window Lifecycle
--------------------------------------------------------------------------------
function Hub.SelectTab(idx)
    if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    activeTab = ns.Clamp(idx or 1, 1, #tabPanels)
    focusIndex = 0
    if ns.db and ns.db.hub then
        ns.db.hub.lastTab = activeTab
    end
    for i = 1, #tabPanels do
        if i == activeTab then
            tabPanels[i]:Show()
            if tabPanels[i].Refresh then tabPanels[i]:Refresh() end
            tabButtons[i]:Disable()
        else
            tabPanels[i]:Hide()
            tabButtons[i]:Enable()
        end
    end
    if ns.IsGamepadActive() then
        MoveFocus(1)
    elseif focusRing then
        focusRing:Hide()
    end
    Hub.UpdateGamepadCapture()
end

function Hub.ApplyAlpha()
    if not mainFrame or not (ns.db and ns.db.hub) then return end
    local a = ns.ClampAlpha(ns.db.hub.alpha, 0.35)
    local bgA = (a >= 0.99) and 1.0 or math.max(0.88, a)
    ns.ApplyBackdropStyle(mainFrame, ns.BACKDROP_CLASSIC_FRAME, 0.05, 0.06, 0.09, bgA, 0.31, 0.82, 1.0, 0.90)
    mainFrame:SetAlpha(a)
    mainFrame:SetScale(ns.ClampScale(ns.db.hub.scale))
end

function Hub.ApplyStyle()
    if mainFrame then
        local a = (ns.db and ns.db.hub) and ns.ClampAlpha(ns.db.hub.alpha, 0.35) or 0.96
        local bgA = (a >= 0.99) and 1.0 or math.max(0.88, a)
        ns.ApplyBackdropStyle(mainFrame, ns.BACKDROP_CLASSIC_FRAME, 0.05, 0.06, 0.09, bgA, 0.31, 0.82, 1.0, 0.90)
    end
    for i = 1, #styledFrames do
        local e = styledFrames[i]
        ns.ApplyBackdropStyle(e.frame, e.def, e.bg[1], e.bg[2], e.bg[3], e.bg[4], e.br[1], e.br[2], e.br[3], e.br[4])
    end
end

function Hub.ResetPosition()
    if not mainFrame or not (ns.db and ns.db.hub) then return end
    local hubPt = ns.SafePoint(ns.db.hub.point, "CENTER")
    local hubRel = ns.SafePoint(ns.db.hub.relPoint, hubPt)
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint(hubPt, UIParent, hubRel, ns.SafeNumber(ns.db.hub.x, 0), ns.SafeNumber(ns.db.hub.y, 0))
end

function Hub.RefreshActiveTab()
    if mainFrame and mainFrame:IsShown() and tabPanels[activeTab] and tabPanels[activeTab].Refresh then
        tabPanels[activeTab]:Refresh()
        if headerStatusFS then
            headerStatusFS:SetText(ns.QuestData.GetDataSourceLabel())
        end
        if ns.IsGamepadActive() then
            if focusIndex < 1 or focusIndex > #(tabFocusables[activeTab] or {}) then
                focusIndex = 0
                MoveFocus(1)
            else
                UpdateFocusRing()
            end
        end
    end
end

function Hub.RefreshAll()
    Hub.ApplyAlpha()
    Hub.ApplyStyle()
    Hub.RefreshActiveTab()
    Hub.UpdateGamepadCapture()
    Hub.UpdateLauncher()
end

local function CreateMainFrame()
    if mainFrame then return mainFrame end

    local f = CreateFrame("Frame", "QuestPadHubFrame", UIParent, "BackdropTemplate")
    f:SetSize(680, 520)
    local hubPt = ns.SafePoint(ns.db and ns.db.hub and ns.db.hub.point, "CENTER")
    local hubRel = ns.SafePoint(ns.db and ns.db.hub and ns.db.hub.relPoint, hubPt)
    f:SetPoint(hubPt, UIParent, hubRel, ns.SafeNumber(ns.db and ns.db.hub and ns.db.hub.x, 0), ns.SafeNumber(ns.db and ns.db.hub and ns.db.hub.y, 0))
    ns.ApplyBackdropStyle(f, ns.BACKDROP_CLASSIC_FRAME, 0.05, 0.06, 0.09, 0.96, 0.31, 0.82, 1.0, 0.90)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if ns.db and ns.db.hub then
            ns.db.hub.point = ns.SafePoint(pt, "CENTER")
            ns.db.hub.relPoint = ns.SafePoint(relPt, ns.db.hub.point)
            ns.db.hub.x = math.floor(ns.SafeNumber(x, 0) + 0.5)
            ns.db.hub.y = math.floor(ns.SafeNumber(y, 0) + 0.5)
        end
    end)

    ns.AttachGamepadButtonHandler(f, HandleGamePadButton)
    f:SetScript("OnShow", function()
        hubOpenedAt = GetTime and GetTime() or 0
        Hub.ApplyAlpha()
        Hub.ApplyStyle()
        Hub.UpdateGamepadCapture()
        if headerStatusFS then
            headerStatusFS:SetText(ns.QuestData.GetDataSourceLabel())
        end
    end)
    f:SetScript("OnHide", function(self)
        ClearHubPadBindings()
        ns.SetGamepadCapture(self, false)
        if focusRing then focusRing:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        abandonConfirmQuestId = nil
    end)
    local modalSyncAcc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        modalSyncAcc = modalSyncAcc + (elapsed or 0)
        if modalSyncAcc < 0.10 then return end
        modalSyncAcc = 0
        Hub.UpdateGamepadCapture()
    end)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "QuestPadHubFrame")
    end

    -- Emerald-Green Gamepad Focus Ring
    focusRing = CreateFrame("Frame", nil, f, "BackdropTemplate")
    focusRing:SetBackdrop({
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
    })
    focusRing:SetBackdropBorderColor(0.0, 1.0, 0.55, 1.0)
    focusRing:Hide()

    -- Header
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    icon:SetTexture("Interface\\AddOns\\QuestPad\\Icons\\compass_arrow.tga")
    icon:SetVertexColor(0.31, 0.82, 1.0, 1.0)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    local dungHeaderBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
    dungHeaderBtn:SetSize(106, 20)
    dungHeaderBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    ns.ApplyBackdropStyle(dungHeaderBtn, ns.BACKDROP_CLASSIC_CARD, 0.16, 0.09, 0.28, 0.95, 0.68, 0.45, 0.96, 0.90)
    local dungHeaderTxt = dungHeaderBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dungHeaderTxt:SetPoint("CENTER", 0, 0)
    dungHeaderTxt:SetText("|cffd2a4ffDungeons|r")
    f._dungHeaderBtn = dungHeaderBtn
    f._dungHeaderTxt = dungHeaderTxt
    dungHeaderBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.DungeonMap and ns.DungeonMap.Toggle then
            ns.DungeonMap.Toggle()
        end
    end)

    headerStatusFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerStatusFS:SetPoint("RIGHT", dungHeaderBtn, "LEFT", -8, 0)
    headerStatusFS:SetWidth(135)
    headerStatusFS:SetJustifyH("RIGHT")
    ns.ClampFontString(headerStatusFS, true)

    local titleFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleFS:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    titleFS:SetPoint("RIGHT", headerStatusFS, "LEFT", -8, 0)
    titleFS:SetJustifyH("LEFT")
    ns.ClampFontString(titleFS, true)
    titleFS:SetText(ns.displayName .. "  |cff8899aav" .. ns.version .. " — Gamepad Quest Companion|r")

    -- 5 Main Navigation Tabs (L1 / R1 Gamepad Switching!)
    local tabDefs = {
        { label = "Active Quests",    builder = BuildActiveQuestsTab },
        { label = "Party Quests",     builder = BuildPartyTab },
        { label = "Nearby Radar",     builder = BuildRadarTab },
        { label = "Settings & Style", builder = BuildSettingsTab },
        { label = "Quick Find",       builder = BuildQuickFindTab },
    }

    local tabW = 126
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local tb = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        tb:SetSize(tabW, 24)
        tb:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + (i - 1) * (tabW + 6), -38)
        tb:SetText(ns.L[def.label])
        ns.ClampButtonText(tb, 6)
        tb:SetScript("OnClick", function()
            ns.PlayClickSound(true)
            Hub.SelectTab(i)
        end)
        tabButtons[i] = tb

        local panel = CreateFrame("Frame", nil, f)
        panel:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -66)
        panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 28)
        panel:Hide()
        def.builder(panel)
        tabPanels[i] = panel
    end

    -- Bottom Controller Legend Strip
    padLegendFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    padLegendFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 5)
    padLegendFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 5)
    padLegendFS:SetJustifyH("CENTER")
    ns.ClampFontString(padLegendFS, true)

    mainFrame = f
    local startTab = (ns.db and ns.db.hub and ns.db.hub.lastTab) or 1
    Hub.SelectTab(startTab)
    return f
end

function Hub.Toggle()
    local f = CreateMainFrame()
    if f:IsShown() then
        f:Hide()
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_CLOSE then
            PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
        end
    else
        f:Show()
        Hub.SelectTab(activeTab)
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
        end
    end
end

function Hub.OpenToTab(idx)
    local f = CreateMainFrame()
    if not f:IsShown() then
        f:Show()
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
        end
    end
    Hub.SelectTab(idx or 1)
end

function Hub.OpenQuickFind(query)
    if type(query) == "string" then
        quickFindQuery = query
    end
    Hub.OpenToTab(5)
    if quickFindEditBox and type(query) == "string" then
        quickFindEditBox:SetText(query)
    end
    if tabPanels[5] and tabPanels[5].Refresh then
        tabPanels[5]:Refresh()
    end
end

-- SecureHandlerStateTemplate automatically releases Hub override bindings on combat entry!
ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
    hubPadBindingActive = false
    hubPadPendingClear = true
    UpdatePadLegend(false)
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if hubPadPendingClear then
        ClearHubPadBindings()
    end
    if mainFrame and mainFrame:IsShown() then
        Hub.UpdateGamepadCapture()
    end
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    Hub.RefreshActiveTab()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    Hub.RefreshActiveTab()
end)

ns.RegisterCallback("TOUR_UPDATED", function()
    Hub.RefreshActiveTab()
end)

-- Instant gamepad hot-plug / wake response!
local function OnGamepadStateChanged()
    if mainFrame and mainFrame:IsShown() then
        Hub.UpdateGamepadCapture()
        if ns.IsGamepadActive() and focusIndex < 1 then
            MoveFocus(1)
        end
    end
end
ns.RegisterCallback("GAME_PAD_ACTIVE_CHANGED", OnGamepadStateChanged)
ns.RegisterCallback("GAME_PAD_CONNECTED", OnGamepadStateChanged)
ns.RegisterCallback("GAME_PAD_DISCONNECTED", OnGamepadStateChanged)

--------------------------------------------------------------------------------
-- Minimap Launcher Button & Blizzard Settings Category
--------------------------------------------------------------------------------
local function UpdateMinimapPos()
    if not launcherBtn then return end
    if Minimap and type(Minimap.GetCenter) == "function" then
        local rad = math.rad((ns.db and ns.db.minimap and ns.db.minimap.angle) or 245)
        launcherBtn:ClearAllPoints()
        launcherBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * 80, math.sin(rad) * 80)
    else
        launcherBtn:ClearAllPoints()
        launcherBtn:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -190, -180)
    end
end

function Hub.UpdateLauncher()
    if not launcherBtn then return end
    if ns.db and ns.db.minimap and ns.db.minimap.show then
        launcherBtn:Show()
        UpdateMinimapPos()
    else
        launcherBtn:Hide()
    end
end

local function CreateLauncherButton()
    if launcherBtn then return end
    local parent = Minimap or UIParent
    local btn = CreateFrame("Button", "QuestPadMinimapButton", parent)
    btn:SetSize(32, 32)
    btn:SetFrameStrata("MEDIUM")
    if btn.SetHighlightTexture then
        btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    end

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", btn, "CENTER", 0, 1)
    bg:SetColorTexture(0.06, 0.08, 0.12, 0.92)

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetSize(18, 18)
    tex:SetPoint("CENTER", btn, "CENTER", 0, 1)
    tex:SetTexture("Interface\\AddOns\\QuestPad\\Icons\\compass_arrow.tga")
    tex:SetVertexColor(0.31, 0.82, 1.0, 1.0)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:RegisterForDrag("RightButton")
    btn:SetScript("OnDragStart", function(self)
        if Minimap and type(Minimap.GetCenter) == "function" and type(GetCursorPosition) == "function" then
            self:SetScript("OnUpdate", function()
                local mx, my = Minimap:GetCenter()
                local cx, cy = GetCursorPosition()
                local scale = (Minimap.GetEffectiveScale and Minimap:GetEffectiveScale()) or 1
                if mx and my and cx and cy then
                    ns.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
                    UpdateMinimapPos()
                end
            end)
        end
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(_, button)
        ns.PlayClickSound(true)
        if button == "RightButton" then
            Hub.OpenToTab(3)
        else
            Hub.Toggle()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("QuestPad v" .. ns.version, 0.31, 0.82, 1.0)
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            local curBtns = ns.GetCursorClickIcons and ns.GetCursorClickIcons(18)
            local rIcon = (curBtns and curBtns.right) or pad.X
            GameTooltip:AddLine(pad.A .. " |cff00ff96Open Quest Hub (/qpad)|r", 1, 1, 1)
            GameTooltip:AddLine(rIcon .. " |cffffd448Open Nearby Radar|r", 0.9, 0.9, 0.9)
        else
            GameTooltip:AddLine("|cff00ff96Left-Click:|r Open Quest Hub (/qpad)", 1, 1, 1)
            GameTooltip:AddLine("|cffffd448Right-Click:|r Open Nearby Radar", 0.9, 0.9, 0.9)
            GameTooltip:AddLine("|cffaaaaaaRight-Drag:|r Move around Minimap", 0.7, 0.7, 0.7)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    launcherBtn = btn
    Hub.UpdateLauncher()
end

local function RegisterSettingsPanel()
    if not (Settings and type(Settings.RegisterCanvasLayoutCategory) == "function") then
        return
    end
    local canvas = CreateFrame("Frame")
    canvas.name = "QuestPad"

    local title = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.displayName .. " v" .. ns.version)

    local desc = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetWidth(520)
    desc:SetJustifyH("LEFT")
    desc:SetText("Controller-first Gamepad Questing & Waypoint Companion for WoW: Forever (Interface 16001). Powered by QuestieDB with Blizzard C_QuestLog fallback, Floating Waypoint Compass, Borderless Tracker, Nearby Radar, Smart Reward Helper, and Out-of-Combat Quest Item Helper.")

    local openBtn = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
    openBtn:SetSize(240, 28)
    openBtn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -18)
    openBtn:SetText("Open QuestPad Hub (/qpad)")
    ns.ClampButtonText(openBtn, 6)
    openBtn:SetScript("OnClick", function()
        Hub.Toggle()
    end)

    local cat = Settings.RegisterCanvasLayoutCategory(canvas, "QuestPad")
    Settings.RegisterAddOnCategory(cat)
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    CreateLauncherButton()
    RegisterSettingsPanel()
end)
