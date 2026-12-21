local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

local frame = nil
local headerTitle = nil
local headerDiv = nil
local collapseBtn = nil
local hubBtn = nil
local tourBtn = nil
local tourBtnFS = nil
local tourBtnBg = nil
local scrollFrame = nil
local scrollChild = nil
local scrollHintFS = nil
local moreBtn = nil
local rows = {}
local hoverBorder = nil
local focusHighlight = nil
local expanded = false
local isFocused = false
local focusEnteredAt = 0
local focusIdx = 1
local visibleRowCount = 0
local lastTotalQuests = 0
local lastInInstance = nil
local instanceAutoCollapsed = false
local MAX_ROW_POOL = 45
local MAX_VIEWPORT_H = 310
local tickerElapsed = 0

local function GetTrackerShortcutLabel(iconSize)
    local sz = iconSize or 18
    if type(GetBindingKey) == "function" then
        local ok, k1, k2 = pcall(GetBindingKey, "QUESTPAD_FOCUS_TRACKER")
        if ok then
            local k = nil
            if ns.IsGamepadActive() then
                if ns.IsGamepadBindingKey(k1) then k = k1
                elseif ns.IsGamepadBindingKey(k2) then k = k2 end
            end
            k = k or (type(k1) == "string" and k1 ~= "" and k1) or (type(k2) == "string" and k2 ~= "" and k2)
            if k and ns.FormatKeybind then
                local fmt = ns.FormatKeybind(k, sz)
                if fmt then return fmt end
            end
        end
    end
    local pad = ns.GetPadIcons(sz)
    return pad.LB .. "+" .. pad.RB .. "+" .. pad.UP
end

local function CreateRow(parent, idx)
    local row = CreateFrame("Button", nil, parent)
    row:SetWidth(256)
    row:SetHeight(38)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(row)
    hl:SetColorTexture(0.31, 0.82, 1.0, 0.12)

    local pinStripe = row:CreateTexture(nil, "ARTWORK")
    pinStripe:SetSize(2, 30)
    pinStripe:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
    pinStripe:SetColorTexture(0.31, 0.82, 1.0, 0.95)
    pinStripe:Hide()
    row.pinStripe = pinStripe

    local distFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    distFS:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
    distFS:SetWidth(48)
    distFS:SetJustifyH("RIGHT")
    ns.ClampFontString(distFS, true)
    row.distFS = distFS

    local titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
    titleFS:SetPoint("RIGHT", distFS, "LEFT", -4, 0)
    titleFS:SetJustifyH("LEFT")
    ns.ClampFontString(titleFS, true)
    row.titleFS = titleFS

    local obj1 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    obj1:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -17)
    obj1:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    obj1:SetJustifyH("LEFT")
    obj1:SetTextColor(0.76, 0.82, 0.88, 1.0)
    ns.ClampFontString(obj1, true)
    row.obj1 = obj1

    local obj2 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    obj2:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -30)
    obj2:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    obj2:SetJustifyH("LEFT")
    obj2:SetTextColor(0.70, 0.76, 0.82, 1.0)
    ns.ClampFontString(obj2, true)
    row.obj2 = obj2

    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.PlayClickSound(true)
            if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
            return
        end
        if not self.questId then return end
        ns.PlayClickSound(true)
        if ns.QuestData.GetPinnedQuestId() == self.questId then
            ns.QuestData.ClearPin()
        else
            ns.QuestData.PinQuest(self.questId)
        end
    end)

    row:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if not GameTooltip or not self.questEntry then return end
        local q = self.questEntry
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local intel = (q.questId and ns.QuestData and ns.QuestData.GetQuestIntel) and ns.QuestData.GetQuestIntel(q.questId) or nil
        local xpTag = (intel and intel.xp and intel.xp > 0) and (" |cff00ff96(+" .. ns.QuestData.FormatXP(intel.xp) .. ")|r") or ""
        GameTooltip:AddLine(string.format("[%d] %s%s", q.level or 0, q.title, xpTag), 0.31, 0.82, 1.0)
        if q.zoneName and q.zoneName ~= "" then
            GameTooltip:AddLine(q.zoneName, 0.65, 0.72, 0.80)
        end
        if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTooltipLine then
            local qLoc = ns.QuestData.GetLocationContext({
                questId = q.questId,
                kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                uiMapId = q.target and q.target.uiMapId,
                x = q.target and q.target.x,
                y = q.target and q.target.y,
                extraText = q.progressSummary,
            }) or (intel and intel.loc)
            local locLine = ns.QuestData.FormatLocationTooltipLine(qLoc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if q.objectives and #q.objectives > 0 then
            for i = 1, #q.objectives do
                local o = q.objectives[i]
                local c = o.finished and "|cff00ff96" or "|cffffffff"
                GameTooltip:AddLine("  " .. c .. o.text .. "|r", 1, 1, 1, true)
            end
        elseif q.isComplete then
            local fin = (intel and intel.finisherName and intel.finisherName ~= "") and intel.finisherName or "Quest Giver"
            GameTooltip:AddLine("  |cff00ff96? " .. ns.L["Turn in:"] .. " " .. fin .. "|r", 0, 1, 0.6)
        end
        -- Show exact QuestieDB item drop rates & best mobs!
        if intel and not q.isComplete and intel.itemDrops and #intel.itemDrops > 0 then
            GameTooltip:AddLine(" ", 1, 1, 1)
            GameTooltip:AddLine("|cff4fd1ffBest Drop Sources (QuestieDB):|r", 0.31, 0.82, 1.0)
            for dIdx = 1, math.min(2, #intel.itemDrops) do
                local idr = intel.itemDrops[dIdx]
                local parts = {}
                for sIdx = 1, math.min(3, #idr.sources) do
                    local s = idr.sources[sIdx]
                    local rateStr = s.isVendor and "|cff00ff96Vendor|r"
                        or (type(s.rate) == "number" and ns.QuestData.FormatDropRate(s.rate) or "Object")
                    table.insert(parts, s.name .. " (" .. rateStr .. ")")
                end
                if #parts > 0 then
                    local iconTag = (ns.QuestData and ns.QuestData.GetItemIconTag and idr.itemId) and ns.QuestData.GetItemIconTag(idr.itemId, 14) or ""
                    GameTooltip:AddLine("  " .. iconTag .. "|cffffffff" .. idr.itemName .. ":|r " .. table.concat(parts, ", "), 0.84, 0.88, 0.94, true)
                end
            end
        end
        if intel then
            if intel.prevNames and #intel.prevNames > 0 then
                GameTooltip:AddLine("|cff8899aa" .. ns.L["Follows:"] .. "|r " .. table.concat(intel.prevNames, ", "), 0.78, 0.84, 0.90, true)
            end
            if intel.nextName and intel.nextName ~= "" then
                GameTooltip:AddLine("|cff8899aa" .. ns.L["Leads to:"] .. "|r " .. intel.nextName, 0.78, 0.84, 0.90, true)
            end
        end
        GameTooltip:AddLine(" ", 1, 1, 1)
        if ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            local L = ns.L
            GameTooltip:AddLine(pad.A .. " |cff4fd1ff" .. L["Pin / Unpin to Compass"] .. "|r", 0.85, 0.85, 0.85)
            if isFocused then
                GameTooltip:AddLine(pad.Y .. " |cff00ff96" .. L["Open QuestPad Hub"] .. "|r", 0.85, 0.85, 0.85)
                GameTooltip:AddLine(pad.X .. " |cffc8d6e5" .. L["Expand / Collapse"] .. "|r   " .. pad.B .. " |cff8899aa" .. L["Exit Focus"] .. "|r", 0.85, 0.85, 0.85)
            else
                local curBtns = ns.GetCursorClickIcons and ns.GetCursorClickIcons(18)
                if curBtns and curBtns.hasCursorRight then
                    GameTooltip:AddLine(curBtns.right .. " |cff00ff96" .. L["Open QuestPad Hub"] .. "|r", 0.85, 0.85, 0.85)
                else
                    GameTooltip:AddLine(pad.Y .. " |cff00ff96" .. L["Open QuestPad Hub"] .. "|r", 0.85, 0.85, 0.85)
                end
                GameTooltip:AddLine(GetTrackerShortcutLabel(18) .. " |cff8899aa" .. L["Focus"] .. "|r", 0.85, 0.85, 0.85)
            end
        else
            GameTooltip:AddLine("|cff4fd1ff" .. ns.L["Left-Click: Pin / Unpin to Compass"] .. "|r", 0.85, 0.85, 0.85)
            GameTooltip:AddLine("|cff00ff96" .. ns.L["Right-Click: Open QuestPad Hub"] .. "|r", 0.85, 0.85, 0.85)
        end
        GameTooltip:Show()
        if ns.PreviewCard and ns.PreviewCard.ShowForQuest and q.questId then
            ns.PreviewCard.ShowForQuest(GameTooltip, q.questId, { isComplete = q.isComplete })
        end
    end)
    row:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() then hoverBorder:Hide() end
    end)

    row:Hide()
    return row
end

local function CreateTrackerFrame()
    if frame then return frame end

    local f = CreateFrame("Frame", "QuestPadTrackerFrame", UIParent, "BackdropTemplate")
    f:SetSize(268, 60)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetScript("OnDragStart", function(self)
        if ns.db and ns.db.tracker and not ns.db.tracker.locked then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if ns.db and ns.db.tracker then
            ns.db.tracker.point = ns.SafePoint(pt, "TOPRIGHT")
            ns.db.tracker.relPoint = ns.SafePoint(relPt, ns.db.tracker.point)
            ns.db.tracker.x = math.floor(ns.SafeNumber(x, -14) + 0.5)
            ns.db.tracker.y = math.floor(ns.SafeNumber(y, -304) + 0.5)
        end
        if ns.PartyQuests and ns.PartyQuests.UpdatePosition then
            ns.PartyQuests.UpdatePosition()
        end
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            ns.PlayClickSound(true)
            if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
        end
    end)

    -- Header Bar
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -4)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -4)
    hdr:SetHeight(20)

    collapseBtn = CreateFrame("Button", nil, hdr)
    collapseBtn:SetSize(20, 18)
    collapseBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
    local colBg = collapseBtn:CreateTexture(nil, "BACKGROUND")
    colBg:SetAllPoints(collapseBtn)
    colBg:SetColorTexture(0.14, 0.18, 0.26, 0.88)
    local colFS = collapseBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    colFS:SetPoint("CENTER", collapseBtn, "CENTER", 0, 0)
    colFS:SetText("-")
    collapseBtn.fs = colFS
    collapseBtn:SetScript("OnClick", function()
        Tracker.ToggleCollapsed()
    end)
    collapseBtn:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if GameTooltip then
            local isMin = ns.db and ns.db.tracker and ns.db.tracker.collapsed
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(isMin and ns.L["Expand Tracker"] or ns.L["Minimize Tracker"], 0.31, 0.82, 1.0)
            if ns.IsGamepadActive() then
                local pad = ns.GetPadIcons(18)
                GameTooltip:AddLine(pad.RS .. " " .. ns.L["Minimize Tracker"] .. " (" .. ns.L["Focus"] .. ")", 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end
    end)
    collapseBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() and not isFocused then hoverBorder:Hide() end
    end)

    hubBtn = CreateFrame("Button", nil, hdr)
    hubBtn:SetSize(38, 18)
    hubBtn:SetPoint("RIGHT", collapseBtn, "LEFT", -4, 0)
    local hubBg = hubBtn:CreateTexture(nil, "BACKGROUND")
    hubBg:SetAllPoints(hubBtn)
    hubBg:SetColorTexture(0.14, 0.22, 0.30, 0.85)
    local hubFS = hubBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hubFS:SetPoint("LEFT", hubBtn, "LEFT", 2, 0)
    hubFS:SetPoint("RIGHT", hubBtn, "RIGHT", -2, 0)
    hubFS:SetJustifyH("CENTER")
    ns.ClampFontString(hubFS, true)
    hubFS:SetText("|cff4fd1ff" .. ns.L["Hub"] .. "|r")
    hubBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
    end)

    local padFocusBtn = CreateFrame("Button", nil, hdr)
    padFocusBtn:SetSize(34, 18)
    padFocusBtn:SetPoint("RIGHT", hubBtn, "LEFT", -4, 0)
    local pfBg = padFocusBtn:CreateTexture(nil, "BACKGROUND")
    pfBg:SetAllPoints(padFocusBtn)
    pfBg:SetColorTexture(0.10, 0.24, 0.20, 0.88)
    local pfFS = padFocusBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pfFS:SetPoint("LEFT", padFocusBtn, "LEFT", 2, 0)
    pfFS:SetPoint("RIGHT", padFocusBtn, "RIGHT", -2, 0)
    pfFS:SetJustifyH("CENTER")
    ns.ClampFontString(pfFS, true)
    pfFS:SetText("|cff00ff96" .. ns.L["Pad"] .. "|r")
    padFocusBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        -- If Blizzard's GamepadHudMode (Big Center Button) was used to click this, close it cleanly before entering D-Pad scroll focus!
        if GamepadHudMode and not ns.InCombat()
            and not (GamepadHudMode.IsForbidden and GamepadHudMode:IsForbidden())
            and not (GamepadHudMode.IsProtected and GamepadHudMode:IsProtected())
            and type(GamepadHudMode.IsShown) == "function" and GamepadHudMode:IsShown()
            and type(GamepadHudMode.Hide) == "function" then
            pcall(GamepadHudMode.Hide, GamepadHudMode)
        end
        Tracker.ToggleFocus()
    end)
    padFocusBtn:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine("Gamepad D-Pad Quest Focus", 0.0, 1.0, 0.59)
            if ns.IsGamepadActive() then
                local pad = ns.GetPadIcons(18)
                GameTooltip:AddLine(pad.A .. " or |cff00ff96" .. GetTrackerShortcutLabel(18) .. "|r to scroll & pin quests with D-Pad!", 0.85, 0.85, 0.85, true)
            else
                GameTooltip:AddLine("Click (or press |cff00ff96" .. GetTrackerShortcutLabel(18) .. "|r) to scroll & pin quests with D-Pad!", 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end
    end)
    padFocusBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() and not isFocused then hoverBorder:Hide() end
    end)

    tourBtn = CreateFrame("Button", nil, hdr)
    tourBtn:SetSize(34, 18)
    tourBtn:SetPoint("RIGHT", padFocusBtn, "LEFT", -4, 0)
    tourBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    tourBtnBg = tourBtn:CreateTexture(nil, "BACKGROUND")
    tourBtnBg:SetAllPoints(tourBtn)
    tourBtnBg:SetColorTexture(0.16, 0.14, 0.08, 0.88)
    tourBtnFS = tourBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tourBtnFS:SetPoint("LEFT", tourBtn, "LEFT", 2, 0)
    tourBtnFS:SetPoint("RIGHT", tourBtn, "RIGHT", -2, 0)
    tourBtnFS:SetJustifyH("CENTER")
    ns.ClampFontString(tourBtnFS, true)
    tourBtnFS:SetText("|cffffd100" .. ns.L["Tour"] .. "|r")
    tourBtn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            if ns.QuestTour and ns.QuestTour.IsActive and ns.QuestTour.IsActive() then
                ns.QuestTour.NextStop()
            elseif ns.QuestTour and ns.QuestTour.Start then
                ns.QuestTour.Start()
            end
        else
            if ns.QuestTour and ns.QuestTour.Toggle then
                ns.QuestTour.Toggle()
            end
        end
    end)
    tourBtn:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local st = (ns.QuestTour and ns.QuestTour.GetState) and ns.QuestTour.GetState() or nil
            if st then
                GameTooltip:AddLine(string.format("|cff00ff96Auto-Pilot Zone Tour (%d/%d)|r", st.index or 1, st.total or 1), 0, 1, 0.59)
                if ns.IsGamepadActive() then
                    local pad = ns.GetPadIcons(18)
                    GameTooltip:AddLine(pad.LT .. " Stop Zone Tour (in Focus)", 0.85, 0.90, 0.96)
                    GameTooltip:AddLine(pad.RT .. " Skip to Next Stop (in Focus)", 0.85, 0.90, 0.96)
                else
                    GameTooltip:AddLine("Left-Click: Stop Zone Tour", 0.85, 0.90, 0.96)
                    GameTooltip:AddLine("Right-Click: Skip to Next Stop", 0.85, 0.90, 0.96)
                end
            else
                GameTooltip:AddLine("|cffffd100Auto-Pilot Zone Tour|r", 1, 0.82, 0.25)
                GameTooltip:AddLine("Builds a zero-backtrack multi-quest route through your current zone and auto-advances as objectives finish!", 0.85, 0.90, 0.96, true)
                if ns.IsGamepadActive() then
                    local pad = ns.GetPadIcons(18)
                    GameTooltip:AddLine(pad.LT .. " |cff00ff96Start Zone Tour (in Tracker Focus)|r", 0.85, 0.95, 1.0)
                end
            end
            GameTooltip:Show()
        end
    end)
    tourBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() and not isFocused then hoverBorder:Hide() end
    end)

    headerTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    headerTitle:SetPoint("LEFT", hdr, "LEFT", 2, 0)
    headerTitle:SetPoint("RIGHT", tourBtn, "LEFT", -6, 0)
    headerTitle:SetJustifyH("LEFT")
    ns.ClampFontString(headerTitle, true)

    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -26)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -26)
    div:SetColorTexture(0.31, 0.82, 1.0, 0.30)
    headerDiv = div

    hoverBorder = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hoverBorder:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
    hoverBorder:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
    hoverBorder:SetBackdrop({
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    hoverBorder:SetBackdropBorderColor(0.31, 0.82, 1.0, 0.85)
    hoverBorder:Hide()

    -- Smooth ScrollFrame viewport (matching Party Quests box!)
    scrollFrame = CreateFrame("ScrollFrame", nil, f)
    scrollFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -28)
    scrollFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 24)

    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(256, 20)
    scrollFrame:SetScrollChild(scrollChild)

    scrollHintFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scrollHintFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 4, 4)
    scrollHintFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
    scrollHintFS:SetJustifyH("CENTER")
    scrollHintFS:SetTextColor(0.35, 0.78, 0.96, 0.90)
    ns.ClampFontString(scrollHintFS, true)
    scrollHintFS:Hide()

    -- Clickable "+N more quests..." / "[Show fewer quests]" toggle row inside scrollChild
    moreBtn = CreateFrame("Button", nil, scrollChild)
    moreBtn:SetSize(256, 20)
    local mHl = moreBtn:CreateTexture(nil, "HIGHLIGHT")
    mHl:SetAllPoints(moreBtn)
    mHl:SetColorTexture(0.31, 0.82, 1.0, 0.14)
    local mFS = moreBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mFS:SetPoint("LEFT", moreBtn, "LEFT", 6, 0)
    mFS:SetPoint("RIGHT", moreBtn, "RIGHT", -6, 0)
    mFS:SetJustifyH("LEFT")
    ns.ClampFontString(mFS, true)
    moreBtn.fs = mFS
    moreBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        expanded = not expanded
        if not expanded and scrollFrame then
            scrollFrame:SetVerticalScroll(0)
        end
        Tracker.Refresh()
    end)
    moreBtn:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(expanded and "Collapse Quest List" or "Show All Active Quests", 0.31, 0.82, 1.0)
            if ns.IsGamepadActive() then
                local pad = ns.GetPadIcons(18)
                GameTooltip:AddLine(pad.A .. " Toggle list   " .. pad.X .. " Expand / Collapse (in Focus)", 0.85, 0.85, 0.85, true)
            else
                GameTooltip:AddLine("Click to toggle, or scroll Mouse Wheel anywhere on this box!", 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end
    end)
    moreBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() then hoverBorder:Hide() end
    end)
    moreBtn:Hide()

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        local cfg = ns.db and ns.db.tracker
        local page = math.max(1, ns.SafeNumber(cfg and cfg.maxQuests, 6))
        -- If collapsed and user scrolls down while hovered, auto-expand so wheel immediately shows more!
        if not expanded and delta < 0 and lastTotalQuests > page then
            expanded = true
            Tracker.Refresh()
        end
        if not scrollFrame then return end
        local maxScroll = scrollFrame:GetVerticalScrollRange() or 0
        if maxScroll <= 0 then return end
        local cur = scrollFrame:GetVerticalScroll() or 0
        local nxt = ns.Clamp(cur - (delta * 34), 0, maxScroll)
        scrollFrame:SetVerticalScroll(nxt)
    end)
    f:SetScript("OnEnter", function()
        if hoverBorder then hoverBorder:Show() end
    end)
    f:SetScript("OnLeave", function(self)
        if hoverBorder and not self:IsMouseOver() then hoverBorder:Hide() end
    end)

    for i = 1, MAX_ROW_POOL do
        rows[i] = CreateRow(scrollChild, i)
    end

    -- Emerald-green gamepad row highlight bar (for HUD D-Pad Focus Mode!)
    focusHighlight = scrollChild:CreateTexture(nil, "BACKGROUND", nil, 3)
    focusHighlight:SetColorTexture(0.0, 1.0, 0.59, 0.24)
    focusHighlight:Hide()

    local function UpdateFocusVisuals()
        if not frame then return end
        if not isFocused or visibleRowCount <= 0 then
            if focusHighlight then focusHighlight:Hide() end
            if hoverBorder and not frame:IsMouseOver() then
                hoverBorder:SetBackdropBorderColor(0.31, 0.82, 1.0, 0.85)
                hoverBorder:Hide()
            end
            return
        end
        focusIdx = ns.Clamp(focusIdx, 1, visibleRowCount)
        local targetRow = rows[focusIdx]
        if not targetRow or not targetRow:IsShown() then
            if focusHighlight then focusHighlight:Hide() end
            return
        end

        if hoverBorder then
            hoverBorder:SetBackdropBorderColor(0.0, 1.0, 0.59, 1.0)
            hoverBorder:Show()
        end
        if focusHighlight then
            focusHighlight:ClearAllPoints()
            focusHighlight:SetAllPoints(targetRow)
            focusHighlight:Show()
        end

        -- Auto-scroll the ScrollFrame so the D-Pad selected quest stays in view!
        if scrollFrame and targetRow:GetTop() and targetRow:GetBottom() and scrollFrame:GetTop() and scrollFrame:GetBottom() then
            local sfTop, sfBot = scrollFrame:GetTop(), scrollFrame:GetBottom()
            local rTop, rBot = targetRow:GetTop(), targetRow:GetBottom()
            local cur = scrollFrame:GetVerticalScroll() or 0
            local maxS = scrollFrame:GetVerticalScrollRange() or 0
            if maxS > 0 then
                if rTop > sfTop - 2 then
                    scrollFrame:SetVerticalScroll(ns.Clamp(cur - (rTop - (sfTop - 4)), 0, maxS))
                elseif rBot < sfBot + 2 then
                    scrollFrame:SetVerticalScroll(ns.Clamp(cur + ((sfBot + 4) - rBot), 0, maxS))
                end
            end
        end

        -- Show live Quest Tooltip (XP, objectives & drop rates) beside the focused row!
        local onEnter = targetRow:GetScript("OnEnter")
        if onEnter then pcall(onEnter, targetRow) end
    end

    f._updateFocusVisuals = UpdateFocusVisuals

    ns.AttachGamepadButtonHandler(f, function(self, button)
        if ns.InCombat() then return end
        if not isFocused or not self:IsShown() then
            ns.SetGamepadCapture(self, false)
            if self.SetPropagateKeyboardInput and not ns.InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, true)
            end
            return
        end
        -- Ignore chord buttons (L1/R1/Up) during the first 0.22s right after entering focus!
        if ((GetTime and GetTime() or 0) - focusEnteredAt) < 0.22 then
            if self.SetPropagateKeyboardInput and not ns.InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, false)
            end
            return
        end
        local handled = true
        if button == "PADDUP" then
            if focusIdx > 1 then
                focusIdx = focusIdx - 1
            else
                focusIdx = math.max(1, visibleRowCount)
            end
            ns.PlayClickSound(true)
            UpdateFocusVisuals()
        elseif button == "PADDDOWN" then
            -- Auto-expand if user pushes Down past the collapsed page so ALL quests are scrollable!
            if not expanded and focusIdx >= visibleRowCount and lastTotalQuests > visibleRowCount then
                expanded = true
                Tracker.Refresh()
            end
            if focusIdx < visibleRowCount then
                focusIdx = focusIdx + 1
            else
                focusIdx = 1
            end
            ns.PlayClickSound(true)
            UpdateFocusVisuals()
        elseif button == "PAD1" then
            local targetRow = rows[focusIdx]
            if targetRow and targetRow:IsShown() then
                local onClick = targetRow:GetScript("OnClick")
                if onClick then onClick(targetRow, "LeftButton") end
                Tracker.Refresh()
                UpdateFocusVisuals()
            end
        elseif button == "PAD2" then
            ns.PlayClickSound(false)
            Tracker.SetFocus(false)
        elseif button == "PADLSHOULDER" or button == "PADRSHOULDER" or button == "PADDLEFT" or button == "PADDRIGHT" then
            if ns.PartyQuests and ns.PartyQuests.SetFocus and ns.PartyQuests.CanFocus and ns.PartyQuests.CanFocus() then
                ns.PlayClickSound(true)
                Tracker.SetFocus(false)
                ns.PartyQuests.SetFocus(true)
            end
        elseif button == "PAD3" then
            ns.PlayClickSound(true)
            expanded = not expanded
            if not expanded and scrollFrame then scrollFrame:SetVerticalScroll(0) end
            Tracker.Refresh()
            UpdateFocusVisuals()
        elseif button == "PAD4" then
            ns.PlayClickSound(true)
            Tracker.SetFocus(false)
            if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
        elseif button == "PADLTRIGGER" then
            if ns.QuestTour and ns.QuestTour.Toggle then
                ns.QuestTour.Toggle()
                Tracker.Refresh()
            end
        elseif button == "PADRTRIGGER" then
            if ns.QuestTour and ns.QuestTour.IsActive and ns.QuestTour.IsActive() then
                ns.QuestTour.NextStop()
                Tracker.Refresh()
            elseif ns.QuestTour and ns.QuestTour.Start then
                ns.QuestTour.Start()
                Tracker.Refresh()
            end
        elseif button == "PADRSTICK" then
            Tracker.ToggleCollapsed()
        else
            handled = false
        end
        if self.SetPropagateKeyboardInput and not ns.InCombat() then
            pcall(self.SetPropagateKeyboardInput, self, not handled)
        end
    end)

    f:SetScript("OnHide", function()
        if isFocused then Tracker.SetFocus(false) end
    end)

    -- Passive zero-setup L1 + R1 + D-Pad Up chord watcher + GamepadHudMode (Big Center Button) integration!
    local chordArmed = true
    local hudModeHooked = false

    local function TryRegisterNativeHudFocus()
        if ns.InCombat() then return end
        if GamepadHudMode and not hudModeHooked
            and not (GamepadHudMode.IsForbidden and GamepadHudMode:IsForbidden()) then
            hudModeHooked = true
            -- Strictly HookScript (NEVER SetScript on Blizzard frames!)
            pcall(GamepadHudMode.HookScript, GamepadHudMode, "OnShow", function()
                if hoverBorder and frame and frame:IsShown() then
                    hoverBorder:SetBackdropBorderColor(0.0, 1.0, 0.59, 0.90)
                    hoverBorder:Show()
                end
            end)
            pcall(GamepadHudMode.HookScript, GamepadHudMode, "OnHide", function()
                if hoverBorder and frame and not frame:IsMouseOver() and not isFocused then
                    hoverBorder:SetBackdropBorderColor(0.31, 0.82, 1.0, 0.85)
                    hoverBorder:Hide()
                end
            end)
            -- Attempt safe native registration if Forever exposes a public registration method
            if not (GamepadHudMode.IsProtected and GamepadHudMode:IsProtected()) then
                for _, methodName in ipairs({ "RegisterFrame", "AddFrame", "AddHudFrame", "RegisterHUDFrame" }) do
                    if type(GamepadHudMode[methodName]) == "function" then
                        pcall(GamepadHudMode[methodName], GamepadHudMode, frame)
                        break
                    end
                end
            end
        end
    end

    local smartNavElapsed = 0
    local lastTickX, lastTickY, lastTickMap = nil, nil, nil
    f:SetScript("OnUpdate", function(_, elapsed)
        local dt = elapsed or 0
        tickerElapsed = tickerElapsed + dt
        if tickerElapsed >= 1.2 then
            tickerElapsed = 0
            if not hudModeHooked then
                TryRegisterNativeHudFocus()
            end
            -- Only rebuild distance text when the player actually moved (> 3 yd) or changed map;
            -- skip completely when tracker is minimized (0 wasted CPU in dungeons!).
            if not (ns.db and ns.db.tracker and ns.db.tracker.collapsed) then
                local pp = ns.QuestData and ns.QuestData.GetPlayerPosition and ns.QuestData.GetPlayerPosition() or nil
                local px, py, pm = pp and pp.worldX, pp and pp.worldY, pp and pp.uiMapId
                if pm ~= lastTickMap or not lastTickX or not px or not py
                    or ((px - lastTickX) * (px - lastTickX) + (py - lastTickY) * (py - lastTickY)) >= 9.0 then
                    lastTickX, lastTickY, lastTickMap = px, py, pm
                    Tracker.Refresh()
                end
            end
        end

        -- Auto-scroll if Blizzard's native SmartNavigation cursor lands on a tracker row (16 Hz, gamepad-only!)
        if not isFocused and ns.IsGamepadActive() and SmartNavigation and type(SmartNavigation.GetCurrentButton) == "function" and scrollFrame then
            smartNavElapsed = smartNavElapsed + dt
            if smartNavElapsed >= 0.06 then
                smartNavElapsed = 0
                local okS, curBtn = pcall(SmartNavigation.GetCurrentButton, SmartNavigation)
                if okS and type(curBtn) == "table" and not ns.IsSecret(curBtn)
                    and not (curBtn.IsForbidden and curBtn:IsForbidden())
                    and type(curBtn.GetParent) == "function" and curBtn:GetParent() == scrollChild then
                    if curBtn:GetTop() and curBtn:GetBottom() and scrollFrame:GetTop() and scrollFrame:GetBottom() then
                        local sfTop, sfBot = scrollFrame:GetTop(), scrollFrame:GetBottom()
                        local rTop, rBot = curBtn:GetTop(), curBtn:GetBottom()
                        local cur = scrollFrame:GetVerticalScroll() or 0
                        local maxS = scrollFrame:GetVerticalScrollRange() or 0
                        if maxS > 0 then
                            if rTop > sfTop - 2 then
                                scrollFrame:SetVerticalScroll(ns.Clamp(cur - (rTop - (sfTop - 4)), 0, maxS))
                            elseif rBot < sfBot + 2 then
                                scrollFrame:SetVerticalScroll(ns.Clamp(cur + ((sfBot + 4) - rBot), 0, maxS))
                            end
                        end
                    end
                end
            end
        end

        -- Zero-setup physical chord: L1 + R1 + D-Pad Up focuses the Quest Tracker directly!
        if not ns.InCombat() and ns.IsGamepadActive() and ns.IsControllerButtonDown then
            local otherOpen = (WorldMapFrame and WorldMapFrame:IsShown())
                or (GameMenuFrame and GameMenuFrame:IsShown())
                or (_G["QuestPadHubFrame"] and _G["QuestPadHubFrame"]:IsShown())
                or (_G["QuestPadDungeonMapFrame"] and _G["QuestPadDungeonMapFrame"]:IsShown())
            if not otherOpen then
                local l1 = ns.IsControllerButtonDown("PADLSHOULDER")
                local r1 = ns.IsControllerButtonDown("PADRSHOULDER")
                local up = ns.IsControllerButtonDown("PADDUP")
                -- Also allow L1 + R1 + Up to cleanly leave GamepadHudMode and enter Tracker Focus!
                if l1 and r1 and up then
                    if chordArmed then
                        chordArmed = false
                        if GamepadHudMode and not ns.InCombat()
                            and not (GamepadHudMode.IsForbidden and GamepadHudMode:IsForbidden())
                            and not (GamepadHudMode.IsProtected and GamepadHudMode:IsProtected())
                            and type(GamepadHudMode.IsShown) == "function" and GamepadHudMode:IsShown()
                            and type(GamepadHudMode.Hide) == "function" then
                            pcall(GamepadHudMode.Hide, GamepadHudMode)
                        end
                        Tracker.ToggleFocus()
                    end
                else
                    chordArmed = true
                end
            end
        end
    end)

    f:Hide()
    frame = f
    return f
end

function Tracker.GetFrame()
    return frame
end

function Tracker.IsFocused()
    return isFocused and true or false
end

function Tracker.ToggleCollapsed(forceState)
    if not (ns.db and ns.db.tracker) then return end
    local nextState
    if forceState ~= nil then
        nextState = forceState and true or false
    else
        nextState = not ns.db.tracker.collapsed
    end
    ns.db.tracker.collapsed = nextState
    instanceAutoCollapsed = false
    ns.PlayClickSound(not nextState)
    if nextState and isFocused then
        Tracker.SetFocus(false)
        return
    end
    Tracker.Refresh()
end

function Tracker.SyncInstanceCollapse(fromSetting)
    if not (ns.db and ns.db.tracker) then return end
    local inInst = (ns.QuestData and ns.QuestData.IsInInstanceMap) and ns.QuestData.IsInInstanceMap() or false
    if ns.db.tracker.autoCollapseInInstances then
        if inInst and (lastInInstance ~= true or fromSetting) then
            if not ns.db.tracker.collapsed then
                ns.db.tracker.collapsed = true
                instanceAutoCollapsed = true
                if isFocused then
                    Tracker.SetFocus(false)
                end
            end
        elseif (not inInst) and instanceAutoCollapsed then
            ns.db.tracker.collapsed = false
            instanceAutoCollapsed = false
        end
    else
        if instanceAutoCollapsed then
            ns.db.tracker.collapsed = false
            instanceAutoCollapsed = false
        end
    end
    lastInInstance = inInst
    Tracker.Refresh()
end

function Tracker.SetFocus(active)
    if active and (ns.InCombat() or not frame or not frame:IsShown()) then
        active = false
    end
    if active and ns.db and ns.db.tracker and ns.db.tracker.collapsed then
        ns.db.tracker.collapsed = false
        instanceAutoCollapsed = false
    end
    isFocused = active and true or false
    if isFocused and ns.PartyQuests and ns.PartyQuests.IsFocused and ns.PartyQuests.IsFocused() then
        ns.PartyQuests.SetFocus(false)
    end
    if frame then
        ns.SetGamepadCapture(frame, isFocused)
    end
    if isFocused then
        focusEnteredAt = GetTime and GetTime() or 0
        if focusIdx < 1 then focusIdx = 1 end
        ns.PlayClickSound(true)
    else
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
    end
    Tracker.Refresh()
    if frame and frame._updateFocusVisuals then
        frame._updateFocusVisuals()
    end
end

function Tracker.ToggleFocus()
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before focusing the Quest Tracker.|r")
        return
    end
    if isFocused then
        Tracker.SetFocus(false)
    else
        Tracker.SetFocus(true)
    end
end

function Tracker.Refresh()
    if not frame or not (ns.db and ns.db.tracker) then return end
    if tourBtnFS and tourBtnBg then
        local tState = (ns.QuestTour and ns.QuestTour.GetState) and ns.QuestTour.GetState() or nil
        if tState then
            tourBtnFS:SetText(string.format("|cff00ff96%d/%d|r", tState.index or 1, tState.total or 1))
            tourBtnBg:SetColorTexture(0.06, 0.28, 0.18, 0.94)
        else
            tourBtnFS:SetText("|cffffd100" .. ns.L["Tour"] .. "|r")
            tourBtnBg:SetColorTexture(0.16, 0.14, 0.08, 0.88)
        end
    end
    local cfg = ns.db.tracker
    if not cfg.enabled then
        frame:Hide()
        if ns.PartyQuests and ns.PartyQuests.UpdatePosition then ns.PartyQuests.UpdatePosition() end
        return
    end

    local quests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    local total = #quests
    if total == 0 then
        frame:Hide()
        if ns.PartyQuests and ns.PartyQuests.UpdatePosition then ns.PartyQuests.UpdatePosition() end
        return
    end

    if collapseBtn and collapseBtn.fs then
        collapseBtn.fs:SetText(cfg.collapsed and "+" or "-")
    end

    if cfg.collapsed then
        headerTitle:SetText(string.format("|cff4fd1ffQuestPad|r |cff8899aa(%d)|r", total))
        if headerDiv then headerDiv:Hide() end
        if scrollFrame then scrollFrame:Hide() end
        if scrollHintFS then scrollHintFS:Hide() end
        if focusHighlight then focusHighlight:Hide() end
        frame:SetHeight(28)
        frame:Show()
        if ns.PartyQuests and ns.PartyQuests.UpdatePosition then
            ns.PartyQuests.UpdatePosition()
        end
        return
    end

    if headerDiv then headerDiv:Show() end
    if scrollFrame then scrollFrame:Show() end

    -- Build display order: pinned quest first (if any), then closest quests
    local pinnedId = ns.QuestData.GetPinnedQuestId()
    local ordered = {}
    if pinnedId then
        for i = 1, total do
            if quests[i].questId == pinnedId then
                table.insert(ordered, quests[i])
                break
            end
        end
    end
    for i = 1, total do
        if quests[i].questId ~= pinnedId then
            table.insert(ordered, quests[i])
        end
    end

    lastTotalQuests = #ordered
    local pageSize = math.max(1, ns.SafeNumber(cfg.maxQuests, 6))
    if #ordered <= pageSize then
        expanded = false
    end
    local limit = expanded and math.min(MAX_ROW_POOL, #ordered) or math.min(pageSize, #ordered)
    visibleRowCount = limit

    headerTitle:SetText(string.format("|cff4fd1ffQuestPad|r |cff8899aa(%d)|r", total))

    local yOff = -2
    for i = 1, MAX_ROW_POOL do
        local row = rows[i]
        if i <= limit then
            local q = ordered[i]
            local isPinned = (q.questId == pinnedId)
            row.questId = q.questId
            row.questEntry = q

            local colorPrefix
            if q.isFailed then
                colorPrefix = "|cffff5555"
            elseif q.isComplete then
                colorPrefix = "|cff00ff96"
            elseif isPinned then
                colorPrefix = "|cff4fd1ff"
            else
                colorPrefix = "|cfff0f4f8"
            end

            local pinTag = isPinned and "|cff4fd1ff*|r " or ""
            local locSuffix = ""
            if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTag then
                local qLoc = ns.QuestData.GetLocationContext({
                    questId = q.questId,
                    kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                    uiMapId = q.target and q.target.uiMapId,
                    x = q.target and q.target.x,
                    y = q.target and q.target.y,
                })
                local tStr = ns.QuestData.FormatLocationTag(qLoc)
                if tStr ~= "" then locSuffix = " " .. tStr end
            end
            if ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(q.questId) then
                locSuffix = locSuffix .. " |cffffa834[Escort]|r"
            end
            row.titleFS:SetText(string.format("%s%s[%d] %s|r%s", pinTag, colorPrefix, q.level or 0, q.title, locSuffix))

            if cfg.showDistance then
                if q.isComplete then
                    if q.dist and q.dist < 900000 then
                        row.distFS:SetText("|cff00ff96" .. ns.FormatYards(q.dist) .. "|r")
                    else
                        row.distFS:SetText("|cff00ff96Turn In|r")
                    end
                else
                    row.distFS:SetText("|cff99aabb" .. ns.FormatYards(q.dist) .. "|r")
                end
            else
                row.distFS:SetText("")
            end

            local rowH = 20
            if cfg.showObjectives then
                if q.isComplete then
                    local fin = (q.target and q.target.targetName) or "Quest Giver"
                    row.obj1:SetText("|cff00ff96? " .. ns.L["Turn in:"] .. " " .. ns.Truncate(fin, 28) .. "|r")
                    row.obj1:Show()
                    row.obj2:Hide()
                    rowH = 32
                else
                    local shownLines = {}
                    for k = 1, #q.objectives do
                        local o = q.objectives[k]
                        if not o.finished and #shownLines < 2 then
                            table.insert(shownLines, "- " .. o.text)
                        end
                    end
                    if #shownLines == 0 then
                        row.obj1:SetText("- " .. ns.Truncate(q.progressSummary, 34))
                        row.obj1:Show()
                        row.obj2:Hide()
                        rowH = 32
                    elseif #shownLines == 1 then
                        row.obj1:SetText(shownLines[1])
                        row.obj1:Show()
                        row.obj2:Hide()
                        rowH = 32
                    else
                        row.obj1:SetText(shownLines[1])
                        row.obj2:SetText(shownLines[2])
                        row.obj1:Show()
                        row.obj2:Show()
                        rowH = 44
                    end
                end
            else
                row.obj1:Hide()
                row.obj2:Hide()
                rowH = 20
            end

            if isPinned then
                row.pinStripe:SetHeight(rowH - 6)
                row.pinStripe:SetColorTexture(0.31, 0.82, 1.0, 0.95)
                row.pinStripe:Show()
            elseif q.isComplete then
                row.pinStripe:SetHeight(rowH - 6)
                row.pinStripe:SetColorTexture(0.0, 1.0, 0.59, 0.85)
                row.pinStripe:Show()
            else
                row.pinStripe:Hide()
            end

            row:SetHeight(rowH)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, yOff)
            row:Show()
            yOff = yOff - rowH - 2
        else
            row.questId = nil
            row.questEntry = nil
            row:Hide()
        end
    end

    -- "+N more quests..." / "[Show fewer quests]" toggle row
    local hiddenCount = #ordered - limit
    if hiddenCount > 0 then
        moreBtn.fs:SetText(string.format("|cff4fd1ff+%d more quests...|r", hiddenCount))
        moreBtn:ClearAllPoints()
        moreBtn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, yOff)
        moreBtn:Show()
        yOff = yOff - 22
    elseif expanded and #ordered > pageSize then
        moreBtn.fs:SetText("|cff4fd1ff" .. ns.L["[Show fewer quests]"] .. "|r")
        moreBtn:ClearAllPoints()
        moreBtn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, yOff)
        moreBtn:Show()
        yOff = yOff - 22
    else
        moreBtn:Hide()
    end

    local contentH = math.max(20, math.abs(yOff) + 2)
    scrollChild:SetHeight(contentH)

    local showPadHint = ns.IsGamepadActive()
    local needsScroll = (contentH > MAX_VIEWPORT_H) or (hiddenCount > 0)
    local viewH = math.min(contentH, MAX_VIEWPORT_H)
    local footerH = (isFocused or showPadHint) and 24 or (needsScroll and 18 or 6)

    scrollFrame:ClearAllPoints()
    scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -28)
    scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, footerH)

    if isFocused then
        local pad = ns.GetPadIcons(16)
        local L = ns.L
        local tAct = ns.QuestTour and ns.QuestTour.IsActive and ns.QuestTour.IsActive()
        scrollHintFS:SetText(string.format("%s%s %s %s %s %s %s %s %s",
            pad.UP, pad.DOWN, L["Move"], pad.A, L["Pin"], pad.LT, tAct and L["Exit"] or L["Tour"], pad.B, L["Exit"]))
        scrollHintFS:Show()
    elseif showPadHint then
        local sc = GetTrackerShortcutLabel(18)
        scrollHintFS:SetText(string.format("|cff00ff96%s|r %s", sc, ns.L["Focus"]))
        scrollHintFS:Show()
    elseif needsScroll then
        scrollHintFS:SetText(ns.L["Scroll Mouse Wheel for more"])
        scrollHintFS:Show()
    else
        scrollHintFS:Hide()
    end

    if scrollFrame.GetVerticalScrollRange then
        local maxS = math.max(0, contentH - viewH)
        local curS = scrollFrame:GetVerticalScroll() or 0
        if curS > maxS then
            scrollFrame:SetVerticalScroll(maxS)
        end
    end

    frame:SetHeight(28 + viewH + footerH)
    frame:Show()
    if isFocused and frame._updateFocusVisuals then
        frame._updateFocusVisuals()
    end
    if ns.PartyQuests and ns.PartyQuests.UpdatePosition then
        ns.PartyQuests.UpdatePosition()
    end
end

function Tracker.ApplySettings()
    if not frame or not (ns.db and ns.db.tracker) then return end
    local cfg = ns.db.tracker
    local a = ns.ClampAlpha(cfg.alpha, 0.25)
    local bgA = (a >= 0.99) and 1.0 or math.max(0.84, a)
    ns.ApplyBackdropStyle(frame, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.06, 0.09, bgA, 0.31, 0.82, 1.0, 0.80)
    frame:SetAlpha(a)
    frame:SetScale(ns.ClampScale(cfg.scale))
    local pt = ns.SafePoint(cfg.point, "TOPRIGHT")
    local relPt = ns.SafePoint(cfg.relPoint, pt)
    frame:ClearAllPoints()
    frame:SetPoint(pt, UIParent, relPt, ns.SafeNumber(cfg.x, -14), ns.SafeNumber(cfg.y, -304))
    Tracker.Refresh()
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    CreateTrackerFrame()
    Tracker.ApplySettings()
    Tracker.SyncInstanceCollapse()
end)

ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    Tracker.SyncInstanceCollapse()
end)

ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
    Tracker.SyncInstanceCollapse()
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    Tracker.Refresh()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    Tracker.Refresh()
end)

ns.RegisterCallback("TOUR_UPDATED", function()
    Tracker.Refresh()
end)

ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
    if isFocused then
        Tracker.SetFocus(false)
    end
end)

ns.RegisterEvent("UPDATE_BINDINGS", function()
    Tracker.Refresh()
end)

ns.RegisterCallback("GAMEPAD_STATE_CHANGED", function()
    Tracker.Refresh()
end)
