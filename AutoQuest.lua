local _, ns = ...

local AutoQuest = {}
ns.AutoQuest = AutoQuest

--------------------------------------------------------------------------------
-- Equipment Slot & Stat Scoring (Optional HumanTankEasyMode Integration)
--------------------------------------------------------------------------------
local EQUIP_LOC_SLOTS = {
    INVTYPE_HEAD           = { 1 },
    INVTYPE_NECK           = { 2 },
    INVTYPE_SHOULDER       = { 3 },
    INVTYPE_CHEST          = { 5 },
    INVTYPE_ROBE           = { 5 },
    INVTYPE_WAIST          = { 6 },
    INVTYPE_LEGS           = { 7 },
    INVTYPE_FEET           = { 8 },
    INVTYPE_WRIST          = { 9 },
    INVTYPE_HAND           = { 10 },
    INVTYPE_FINGER         = { 11, 12 },
    INVTYPE_TRINKET        = { 13, 14 },
    INVTYPE_CLOAK          = { 15 },
    INVTYPE_WEAPON         = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_SHIELD         = { 17 },
    INVTYPE_RANGED         = { 18 },
    INVTYPE_RANGEDRIGHT    = { 18 },
    INVTYPE_THROWN         = { 18 },
    INVTYPE_2HWEAPON       = { 16 },
    INVTYPE_WEAPONOFFHAND  = { 17 },
    INVTYPE_HOLDABLE       = { 17 },
}

-- Matches HumanTankEasyMode Balanced Tank preset weights (overridden by live HumanTankEasyModeDB if loaded!)
local DEFAULT_TANK_WEIGHTS = {
    STAMINA = 2.6,
    STRENGTH = 1.6,
    AGILITY = 1.4,
    ARMOR = 0.08,
    DEFENSE = 3.2,
    BLOCK_VALUE = 2.0,
    BLOCK_CHANCE = 9.0,
    DODGE = 11.0,
    PARRY = 11.5,
    HIT = 12.0,
    EXPERTISE = 13.0,
    CRIT = 5.5,
    ATTACK_POWER = 0.65,
    HASTE = 4.0,
    WEAPON_DPS = 3.5,
}

local PRESET_TANK_WEIGHTS = {
    BALANCED = DEFAULT_TANK_WEIGHTS,
    SURVIVAL = {
        STAMINA = 3.4, STRENGTH = 1.0, AGILITY = 1.8, ARMOR = 0.12, DEFENSE = 4.2,
        BLOCK_VALUE = 1.8, BLOCK_CHANCE = 11.0, DODGE = 13.5, PARRY = 14.0,
        HIT = 8.0, EXPERTISE = 8.5, CRIT = 3.0, ATTACK_POWER = 0.4, HASTE = 2.5, WEAPON_DPS = 2.0,
    },
    THREAT = {
        STAMINA = 1.8, STRENGTH = 2.4, AGILITY = 1.4, ARMOR = 0.04, DEFENSE = 1.8,
        BLOCK_VALUE = 2.8, BLOCK_CHANCE = 6.0, DODGE = 7.0, PARRY = 8.0,
        HIT = 16.0, EXPERTISE = 17.0, CRIT = 9.0, ATTACK_POWER = 1.0, HASTE = 7.0, WEAPON_DPS = 5.0,
    },
}

function AutoQuest.IsHumanTankIntegrationActive()
    if not (ns.db and ns.db.coexist and ns.db.coexist.integrateHumanTank) then
        return false
    end
    if ns.IsAddonLoaded("HumanTankEasyMode") then
        return true
    end
    return false
end

local function GetTankWeights()
    if AutoQuest.IsHumanTankIntegrationActive() and type(HumanTankEasyModeDB) == "table" and type(HumanTankEasyModeDB.loot) == "table" then
        local preset = HumanTankEasyModeDB.loot.preset or "BALANCED"
        if preset == "CUSTOM" and type(HumanTankEasyModeDB.loot.customWeights) == "table" then
            return HumanTankEasyModeDB.loot.customWeights, "HumanTank Custom"
        end
        if PRESET_TANK_WEIGHTS[preset] then
            return PRESET_TANK_WEIGHTS[preset], "HumanTank " .. preset
        end
    end
    return DEFAULT_TANK_WEIGHTS, "Tank"
end

local function ShouldUseTankScoring()
    if not (ns.db and ns.db.autoQuest and ns.db.autoQuest.tankPriority) then
        return false
    end
    if AutoQuest.IsHumanTankIntegrationActive() then
        return true
    end
    local _, classToken = UnitClass("player")
    return classToken == "WARRIOR"
end

local function ParseTooltipLine(text, stats)
    if type(text) ~= "string" or ns.IsSecret(text) or text == "" then return end
    local clean = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    clean = string.gsub(clean, "|r", "")
    local n

    n = tonumber(string.match(clean, "^%+(%d+)%s+Stamina"))
    if n then stats.STAMINA = (stats.STAMINA or 0) + n; return end
    n = tonumber(string.match(clean, "^%+(%d+)%s+Strength"))
    if n then stats.STRENGTH = (stats.STRENGTH or 0) + n; return end
    n = tonumber(string.match(clean, "^%+(%d+)%s+Agility"))
    if n then stats.AGILITY = (stats.AGILITY or 0) + n; return end
    n = tonumber(string.match(clean, "^(%d+)%s+Armor$")) or tonumber(string.match(clean, "^%+(%d+)%s+Armor"))
    if n then stats.ARMOR = (stats.ARMOR or 0) + n; return end
    n = tonumber(string.match(clean, "^(%d+)%s+Block$"))
    if n then stats.BLOCK_VALUE = (stats.BLOCK_VALUE or 0) + n; return end
    n = tonumber(string.match(clean, "%(([%d%.]+)%s+damage per second%)"))
    if n then stats.WEAPON_DPS = (stats.WEAPON_DPS or 0) + n; return end
    n = tonumber(string.match(clean, "Defense%s*%+(%d+)")) or tonumber(string.match(clean, "^%+(%d+)%s+Defense"))
    if n then stats.DEFENSE = (stats.DEFENSE or 0) + n; return end
    n = tonumber(string.match(clean, "block value of your shield by (%d+)")) or tonumber(string.match(clean, "^%+(%d+)%s+Block Value"))
    if n then stats.BLOCK_VALUE = (stats.BLOCK_VALUE or 0) + n; return end
    n = tonumber(string.match(clean, "chance to block.-by (%d+)%%"))
    if n then stats.BLOCK_CHANCE = (stats.BLOCK_CHANCE or 0) + n; return end
    n = tonumber(string.match(clean, "chance to dodge.-by (%d+)%%"))
    if n then stats.DODGE = (stats.DODGE or 0) + n; return end
    n = tonumber(string.match(clean, "chance to parry.-by (%d+)%%"))
    if n then stats.PARRY = (stats.PARRY or 0) + n; return end
    n = tonumber(string.match(clean, "chance to hit.-by (%d+)%%"))
    if n then stats.HIT = (stats.HIT or 0) + n; return end
    n = tonumber(string.match(clean, "expertise by ([%d%.]+)")) or tonumber(string.match(clean, "Expertise%s*%+([%d%.]+)"))
    if n then stats.EXPERTISE = (stats.EXPERTISE or 0) + n; return end
    n = tonumber(string.match(clean, "critical strike.-by (%d+)%%"))
    if n then stats.CRIT = (stats.CRIT or 0) + n; return end
    n = tonumber(string.match(clean, "%+(%d+)%s+Attack Power")) or tonumber(string.match(clean, "attack power by (%d+)"))
    if n then stats.ATTACK_POWER = (stats.ATTACK_POWER or 0) + n; return end
end

local function ScanStats(itemLink)
    local stats = {}
    if not itemLink or ns.IsSecret(itemLink) then return stats end
    if C_TooltipInfo and type(C_TooltipInfo.GetHyperlink) == "function" then
        local ok, data = pcall(C_TooltipInfo.GetHyperlink, itemLink)
        if ok and type(data) == "table" and not ns.IsSecret(data)
            and type(data.lines) == "table" and not ns.IsSecret(data.lines) then
            for i = 1, #data.lines do
                local line = data.lines[i]
                if type(line) == "table" and not ns.IsSecret(line) then
                    if line.leftText then ParseTooltipLine(line.leftText, stats) end
                    if line.rightText then ParseTooltipLine(line.rightText, stats) end
                end
            end
        end
    end
    return stats
end

local function ScoreItemLink(itemLink, tankMode)
    if not itemLink or ns.IsSecret(itemLink) then return nil end
    if not (C_Item and type(C_Item.GetItemInfo) == "function") then return nil end

    local name, _, quality, iLvl, _, itemType, itemSubType, _, equipLoc, _, sellPrice = C_Item.GetItemInfo(itemLink)
    if not name or ns.IsSecret(name) then return nil end

    sellPrice = ns.SafeNumber(sellPrice, 0)
    iLvl = ns.SafeNumber(iLvl, 0)
    quality = ns.SafeNumber(quality, 1)

    local slots = equipLoc and EQUIP_LOC_SLOTS[equipLoc] or nil
    if not slots then
        return {
            name = name,
            sellPrice = sellPrice,
            isEquippable = false,
            upgradeDiff = 0,
            score = 0,
        }
    end

    local score = 0
    if tankMode then
        local weights = GetTankWeights()
        local stats = ScanStats(itemLink)
        for k, v in pairs(stats) do
            score = score + ns.SafeNumber(v, 0) * ns.SafeNumber(weights[k], 0)
        end
        if itemType == "Armor" and (itemSubType == "Cloth" or itemSubType == "Leather") then
            score = score * 0.40
        end
        if equipLoc == "INVTYPE_2HWEAPON" then
            -- Tank prefers 1H + Shield over 2H when comparing gear upgrades
            score = score * 0.55
        end
    else
        score = iLvl * 2.0 + quality * 6.0
    end

    return {
        name = name,
        sellPrice = sellPrice,
        isEquippable = true,
        slots = slots,
        equipLoc = equipLoc,
        itemSubType = itemSubType,
        iLvl = iLvl,
        quality = quality,
        score = score,
    }
end

-- Public helper for Dungeon Atlas & Tooltips: evaluates whether an itemLink or itemId
-- is an upgrade over currently equipped gear (uses HumanTankEasyMode weights when active!).
function AutoQuest.EvaluateItemUpgrade(itemLinkOrId)
    if not itemLinkOrId or ns.IsSecret(itemLinkOrId) then return nil end
    local link = itemLinkOrId
    if type(itemLinkOrId) == "number" then
        if C_Item and type(C_Item.GetItemInfo) == "function" then
            local _, resolvedLink = C_Item.GetItemInfo(itemLinkOrId)
            link = (type(resolvedLink) == "string" and not ns.IsSecret(resolvedLink)) and resolvedLink or ("item:" .. itemLinkOrId)
        else
            link = "item:" .. itemLinkOrId
        end
    end
    local tankMode = ShouldUseTankScoring()
    local cand = ScoreItemLink(link, tankMode)
    if not cand then return nil end
    if not cand.isEquippable or not cand.slots then
        return {
            isEquippable = false,
            isUpgrade = false,
            isTank = tankMode,
            iLvl = cand.iLvl or 0,
            quality = cand.quality or 1,
        }
    end

    local weakestEq = nil
    for s = 1, #cand.slots do
        local eqLink = (type(GetInventoryItemLink) == "function") and GetInventoryItemLink("player", cand.slots[s]) or nil
        if not eqLink or ns.IsSecret(eqLink) then
            weakestEq = 0
            break
        else
            local eq = ScoreItemLink(eqLink, tankMode)
            local eqScore = (eq and eq.score) or 0
            if weakestEq == nil or eqScore < weakestEq then
                weakestEq = eqScore
            end
        end
    end
    weakestEq = weakestEq or 0
    local diff = (cand.score or 0) - weakestEq
    local isUpgrade = (diff > 1.5)
    local diffPct = (weakestEq > 0) and math.floor((diff / weakestEq) * 100 + 0.5) or 100
    local badge = nil
    if isUpgrade then
        badge = tankMode and "|cff4fd1ffTANK+|r" or "|cff00ff96+UP|r"
    end
    return {
        isEquippable = true,
        isUpgrade = isUpgrade,
        isTank = tankMode,
        diff = diff,
        diffPct = diffPct,
        badge = badge,
        iLvl = cand.iLvl or 0,
        quality = cand.quality or 1,
        equipLoc = cand.equipLoc,
        itemSubType = cand.itemSubType,
    }
end

local function EvaluateQuestRewardChoices()
    if type(GetNumQuestChoices) ~= "function" then return nil end
    local num = ns.SafeNumber(GetNumQuestChoices(), 0)
    if num <= 1 then return nil end

    local tankMode = ShouldUseTankScoring()
    local bestUpgradeIdx, bestUpgradeDiff, bestUpgradePct, bestUpgradeName = nil, 0, 0, nil
    local bestVendorIdx, bestVendorPrice, bestVendorName = nil, -1, nil

    for i = 1, num do
        local link = (type(GetQuestItemLink) == "function") and GetQuestItemLink("choice", i) or nil
        if link and not ns.IsSecret(link) then
            local cand = ScoreItemLink(link, tankMode)
            if cand then
                if cand.sellPrice > bestVendorPrice then
                    bestVendorPrice = cand.sellPrice
                    bestVendorIdx = i
                    bestVendorName = cand.name
                end

                if cand.isEquippable and cand.slots then
                    local weakestEq = nil
                    for s = 1, #cand.slots do
                        local eqLink = GetInventoryItemLink("player", cand.slots[s])
                        if not eqLink or ns.IsSecret(eqLink) then
                            weakestEq = 0
                            break
                        else
                            local eq = ScoreItemLink(eqLink, tankMode)
                            local eqScore = (eq and eq.score) or 0
                            if weakestEq == nil or eqScore < weakestEq then
                                weakestEq = eqScore
                            end
                        end
                    end
                    weakestEq = weakestEq or 0
                    local diff = cand.score - weakestEq
                    if diff > 1.5 and diff > bestUpgradeDiff then
                        bestUpgradeDiff = diff
                        bestUpgradePct = weakestEq > 0 and ((diff / weakestEq) * 100) or 100
                        bestUpgradeIdx = i
                        bestUpgradeName = cand.name
                    end
                end
            end
        end
    end

    if bestUpgradeIdx then
        local label = tankMode and (AutoQuest.IsHumanTankIntegrationActive() and "BEST TANK UPGRADE" or "TANK UPGRADE") or "BEST UPGRADE"
        return {
            index = bestUpgradeIdx,
            kind = "UPGRADE",
            badgeText = string.format("|cff00ff96%s (+%.0f%%)|r", label, bestUpgradePct),
            itemName = bestUpgradeName or ("Choice #" .. bestUpgradeIdx),
            tankIntegrated = tankMode and AutoQuest.IsHumanTankIntegrationActive(),
        }
    elseif bestVendorIdx and bestVendorPrice > 0 then
        return {
            index = bestVendorIdx,
            kind = "VENDOR",
            badgeText = "|cffffd448BEST VENDOR (" .. ns.FormatCopper(bestVendorPrice) .. ")|r",
            itemName = bestVendorName or ("Choice #" .. bestVendorIdx),
            tankIntegrated = false,
        }
    end
    return nil
end

--------------------------------------------------------------------------------
-- Smart Reward Highlight Badge & 1-Tap Controller Helper Bar
--------------------------------------------------------------------------------
local rewardBar = nil
local rewardGlow = nil
local currentRec = nil
local questFrameHooked = false

local function SetRewardGamepadCapture(enable)
    if not rewardBar then return end
    local allow = enable and rewardBar:IsShown() and (not ns.InCombat()) and ns.IsGamepadActive()
    ns.SetGamepadCapture(rewardBar, allow and true or false)
end

local function HideRewardHelpers()
    currentRec = nil
    if rewardBar then
        SetRewardGamepadCapture(false)
        rewardBar:Hide()
    end
    if rewardGlow then rewardGlow:Hide() end
end

local function EnsureRewardUI()
    if not rewardBar then
        local bar = CreateFrame("Frame", "QuestPadSmartRewardBar", UIParent, "BackdropTemplate")
        bar:SetSize(330, 56)
        bar:SetFrameStrata("DIALOG")
        ns.ApplyBackdropStyle(bar, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.07, 0.10, 0.96, 0.0, 1.0, 0.59, 0.95)

        local stripe = bar:CreateTexture(nil, "ARTWORK")
        stripe:SetSize(3, 56)
        stripe:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
        stripe:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
        stripe:SetColorTexture(0.0, 1.0, 0.59, 0.95)
        bar.stripe = stripe

        local pickBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        pickBtn:SetSize(116, 26)
        pickBtn:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
        pickBtn:SetText(ns.L["Pick & Finish"])
        ns.ClampButtonText(pickBtn, 6)
        pickBtn:SetScript("OnClick", function()
            if currentRec and currentRec.index and type(GetQuestReward) == "function" then
                ns.PlayClickSound(true)
                pcall(GetQuestReward, currentRec.index)
                HideRewardHelpers()
            end
        end)
        bar.pickBtn = pickBtn

        -- 1-Tap Controller Support: Square / X (PAD3) picks & completes the recommended reward!
        -- All other buttons propagate cleanly to Blizzard's QuestFrame!
        ns.AttachGamepadButtonHandler(bar, function(self, button)
            if ns.InCombat() then return end
            if not self:IsShown() or not currentRec or not currentRec.index then
                ns.SetGamepadCapture(self, false)
                if self.SetPropagateKeyboardInput and not ns.InCombat() then
                    pcall(self.SetPropagateKeyboardInput, self, true)
                end
                return
            end
            if button == "PAD3" and type(GetQuestReward) == "function" then
                if self.SetPropagateKeyboardInput and not ns.InCombat() then
                    pcall(self.SetPropagateKeyboardInput, self, false)
                end
                ns.PlayClickSound(true)
                pcall(GetQuestReward, currentRec.index)
                HideRewardHelpers()
            else
                if self.SetPropagateKeyboardInput and not ns.InCombat() then
                    pcall(self.SetPropagateKeyboardInput, self, true)
                end
            end
        end)
        bar:SetScript("OnHide", function()
            SetRewardGamepadCapture(false)
        end)

        local hdr = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hdr:SetPoint("TOPLEFT", bar, "TOPLEFT", 10, -8)
        hdr:SetPoint("RIGHT", pickBtn, "LEFT", -6, 0)
        hdr:SetJustifyH("LEFT")
        ns.ClampFontString(hdr, true)
        bar.hdr = hdr

        local sub = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sub:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -5)
        sub:SetPoint("RIGHT", pickBtn, "LEFT", -6, 0)
        sub:SetJustifyH("LEFT")
        ns.ClampFontString(sub, true)
        bar.sub = sub

        bar:Hide()
        rewardBar = bar
    end

    if not rewardGlow then
        local g = CreateFrame("Frame", "QuestPadRewardHighlight", UIParent, "BackdropTemplate")
        g:SetFrameStrata("DIALOG")
        g:SetBackdrop({
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
        })
        g:SetBackdropBorderColor(0.0, 1.0, 0.59, 1.0)
        local lbl = g:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lbl:SetPoint("BOTTOM", g, "TOP", 0, 2)
        lbl:SetWidth(150)
        lbl:SetJustifyH("CENTER")
        ns.ClampFontString(lbl, true)
        g.lbl = lbl
        g:Hide()
        rewardGlow = g
    end

    if QuestFrame and not questFrameHooked then
        questFrameHooked = true
        -- Strictly HookScript (NEVER SetScript on Blizzard frames!)
        pcall(QuestFrame.HookScript, QuestFrame, "OnHide", HideRewardHelpers)
    end
end

local rewardSessionSeq = 0

local function ShowRewardHighlight(expectedSeq)
    if expectedSeq and expectedSeq ~= rewardSessionSeq then return end
    if QuestFrameRewardPanel and type(QuestFrameRewardPanel.IsShown) == "function" and not QuestFrameRewardPanel:IsShown() then
        HideRewardHelpers()
        return
    end
    if not (ns.db and ns.db.autoQuest and ns.db.autoQuest.smartRewards) then
        HideRewardHelpers()
        return
    end
    local rec = EvaluateQuestRewardChoices()
    if not rec then
        HideRewardHelpers()
        return
    end

    EnsureRewardUI()
    currentRec = rec

    -- Position bar cleanly below QuestFrame
    if QuestFrame and QuestFrame:IsShown() then
        ns.ApplyBackdropStyle(rewardBar, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.07, 0.10, 0.96, 0.0, 1.0, 0.59, 0.95)
        rewardBar:ClearAllPoints()
        rewardBar:SetPoint("TOP", QuestFrame, "BOTTOM", 0, -6)
        local pad = ns.GetPadIcons(16)
        rewardBar.hdr:SetText(rec.badgeText)
        rewardBar.sub:SetText(string.format("%s |cffffffff%s|r", pad.X, ns.Truncate(rec.itemName, 25)))
        if ns.IsGamepadActive() then
            rewardBar.pickBtn:SetText(pad.X .. " Pick Best")
        else
            rewardBar.pickBtn:SetText(ns.L["Pick & Finish"])
        end
        if rec.kind == "UPGRADE" then
            rewardBar.stripe:SetColorTexture(0.0, 1.0, 0.59, 0.95)
        else
            rewardBar.stripe:SetColorTexture(1.0, 0.83, 0.28, 0.95)
        end
        rewardBar:Show()
        SetRewardGamepadCapture(true)

        -- Attach green/gold border ring directly over the recommended choice button!
        local btn = _G["QuestInfoRewardsFrameQuestInfoItem" .. tostring(rec.index)]
            or _G["QuestInfoItem" .. tostring(rec.index)]
        if btn and btn:IsShown() then
            rewardGlow:ClearAllPoints()
            rewardGlow:SetPoint("TOPLEFT", btn, "TOPLEFT", -3, 3)
            rewardGlow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -3)
            if rec.kind == "UPGRADE" then
                rewardGlow:SetBackdropBorderColor(0.0, 1.0, 0.59, 1.0)
                rewardGlow.lbl:SetText("|cff00ff96" .. ns.L["BEST"] .. "|r")
            else
                rewardGlow:SetBackdropBorderColor(1.0, 0.83, 0.28, 1.0)
                rewardGlow.lbl:SetText("|cffffd448" .. ns.L["MAX GOLD"] .. "|r")
            end
            rewardGlow:Show()
        else
            rewardGlow:Hide()
        end
    end
end

--------------------------------------------------------------------------------
-- Opt-In Auto-Accept & Auto-Turn-In Handlers
--------------------------------------------------------------------------------
local function IsPausedByModifier()
    if ns.db and ns.db.autoQuest and ns.db.autoQuest.skipShiftHold then
        if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
            return true
        end
    end
    return false
end

ns.RegisterEvent("GOSSIP_SHOW", function()
    if not (ns.db and ns.db.autoQuest) or IsPausedByModifier() then return end
    if not (ns.db.autoQuest.autoTurnIn or ns.db.autoQuest.autoAccept) then return end
    if not C_GossipInfo then return end

    if ns.db.autoQuest.autoTurnIn and type(C_GossipInfo.GetActiveQuests) == "function" and type(C_GossipInfo.SelectActiveQuest) == "function" then
        local active = C_GossipInfo.GetActiveQuests()
        if type(active) == "table" then
            for i = 1, #active do
                local q = active[i]
                if q and q.isComplete and q.questID and not ns.IsSecret(q.questID) then
                    pcall(C_GossipInfo.SelectActiveQuest, q.questID)
                    return
                end
            end
        end
    end

    if ns.db.autoQuest.autoAccept and type(C_GossipInfo.GetAvailableQuests) == "function" and type(C_GossipInfo.SelectAvailableQuest) == "function" then
        local avail = C_GossipInfo.GetAvailableQuests()
        if type(avail) == "table" then
            for i = 1, #avail do
                local q = avail[i]
                if q and not q.isIgnored and q.questID and not ns.IsSecret(q.questID) then
                    pcall(C_GossipInfo.SelectAvailableQuest, q.questID)
                    return
                end
            end
        end
    end
end)

ns.RegisterEvent("QUEST_GREETING", function()
    if not (ns.db and ns.db.autoQuest) or IsPausedByModifier() then return end

    if ns.db.autoQuest.autoTurnIn and type(GetNumActiveQuests) == "function" and type(SelectActiveQuest) == "function" then
        local numAct = ns.SafeNumber(GetNumActiveQuests(), 0)
        for i = 1, numAct do
            local _, isComplete = GetActiveTitle(i)
            if isComplete then
                pcall(SelectActiveQuest, i)
                return
            end
        end
    end

    if ns.db.autoQuest.autoAccept and type(GetNumAvailableQuests) == "function" and type(SelectAvailableQuest) == "function" then
        local numAvail = ns.SafeNumber(GetNumAvailableQuests(), 0)
        if numAvail >= 1 then
            pcall(SelectAvailableQuest, 1)
            return
        end
    end
end)

ns.RegisterEvent("QUEST_DETAIL", function()
    rewardSessionSeq = rewardSessionSeq + 1
    HideRewardHelpers()
    if not (ns.db and ns.db.autoQuest and ns.db.autoQuest.autoAccept) or IsPausedByModifier() then return end
    if type(AcceptQuest) == "function" then
        pcall(AcceptQuest)
    end
end)

ns.RegisterEvent("QUEST_PROGRESS", function()
    rewardSessionSeq = rewardSessionSeq + 1
    HideRewardHelpers()
    if not (ns.db and ns.db.autoQuest and ns.db.autoQuest.autoTurnIn) or IsPausedByModifier() then return end
    if type(IsQuestCompletable) == "function" and IsQuestCompletable() and type(CompleteQuest) == "function" then
        pcall(CompleteQuest)
    end
end)

ns.RegisterEvent("QUEST_COMPLETE", function()
    rewardSessionSeq = rewardSessionSeq + 1
    local mySeq = rewardSessionSeq
    local numChoices = (type(GetNumQuestChoices) == "function") and ns.SafeNumber(GetNumQuestChoices(), 0) or 0

    if numChoices > 1 then
        -- Always pause for player selection & show Smart Reward Highlight!
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.08, function() ShowRewardHighlight(mySeq) end)
            C_Timer.After(0.45, function() ShowRewardHighlight(mySeq) end) -- Retry once item cache populates
        else
            ShowRewardHighlight(mySeq)
        end
        return
    end

    HideRewardHelpers()
    if not (ns.db and ns.db.autoQuest and ns.db.autoQuest.autoTurnIn) or IsPausedByModifier() then return end
    if type(GetQuestReward) == "function" then
        if numChoices == 1 then
            pcall(GetQuestReward, 1)
        else
            pcall(GetQuestReward)
        end
    end
end)

ns.RegisterEvent("QUEST_FINISHED", function()
    rewardSessionSeq = rewardSessionSeq + 1
    HideRewardHelpers()
end)
ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
    SetRewardGamepadCapture(false)
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if rewardBar and rewardBar:IsShown() and currentRec and currentRec.index then
        SetRewardGamepadCapture(true)
    end
end)
