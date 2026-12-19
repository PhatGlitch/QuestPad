local _, ns = ...

local Tooltips = {}
ns.Tooltips = Tooltips

--------------------------------------------------------------------------------
-- Fast O(1) NPC -> Active / Pinned Party Quest Objective Index (Powered by QuestieDB)
--------------------------------------------------------------------------------
local npcObjIndex = {}
local indexBuiltAt = 0
local indexDirty = true

local function RebuildNPCObjectiveIndex()
    npcObjIndex = {}
    indexDirty = false
    indexBuiltAt = GetTime and GetTime() or 0

    if not (ns.QuestData and ns.QuestData.IsQuestieReady()) then return end
    local db = ns.QuestData.GetDB()
    if not db or type(db.GetQuest) ~= "function" then return end

    local function AddEntry(npcId, entry)
        if type(npcId) ~= "number" or npcId <= 0 then return end
        local list = npcObjIndex[npcId]
        if not list then
            list = {}
            npcObjIndex[npcId] = list
        end
        -- Avoid duplicate questId+itemId+text for the same NPC
        for i = 1, #list do
            local ex = list[i]
            if ex.questId == entry.questId and ex.itemId == entry.itemId and ex.text == entry.text and ex.isParty == entry.isParty then
                return
            end
        end
        table.insert(list, entry)
    end

    local function IndexQuestObjectives(questId, title, level, objectives, isParty, fallbackText)
        local okQ, qObj = pcall(db.GetQuest, questId)
        if not okQ or type(qObj) ~= "table" or type(qObj.ObjectiveData) ~= "table" then return end
        local sameCount = (type(objectives) == "table" and #objectives == #qObj.ObjectiveData)
        for idx = 1, #qObj.ObjectiveData do
            local skip = sameCount and objectives[idx] and objectives[idx].finished
            if not skip then
                local od = qObj.ObjectiveData[idx]
                if od then
                    local objText = (sameCount and objectives[idx] and objectives[idx].text) or od.Text or fallbackText or ""
                    if od.Type == "monster" and type(od.Id) == "number" then
                        AddEntry(od.Id, {
                            questId = questId,
                            title = title,
                            level = level,
                            text = objText ~= "" and objText or "Slay target",
                            kind = "slay",
                            isParty = isParty,
                        })
                    elseif od.Type == "killcredit" and type(od.IdList) == "table" then
                        for _, id in pairs(od.IdList) do
                            AddEntry(id, {
                                questId = questId,
                                title = title,
                                level = level,
                                text = objText ~= "" and objText or "Slay target",
                                kind = "slay",
                                isParty = isParty,
                            })
                        end
                    elseif od.Type == "item" and type(od.Id) == "number" then
                        local okI, item = pcall(db.GetItem, db, od.Id)
                        if okI and type(item) == "table" and type(item.Sources) == "table" then
                            local label = objText ~= "" and objText or ns.SafeString(item.name, "Quest Item")
                            for s = 1, #item.Sources do
                                local src = item.Sources[s]
                                if src and src.Type == "monster" and type(src.Id) == "number" then
                                    local rate = src.Vendor and 100 or ns.QuestData.GetItemDropRate(od.Id, src.Id)
                                    AddEntry(src.Id, {
                                        questId = questId,
                                        title = title,
                                        level = level,
                                        text = label,
                                        itemId = od.Id,
                                        dropRate = rate,
                                        isVendor = src.Vendor == true,
                                        kind = "loot",
                                        isParty = isParty,
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 1) Player's own active incomplete quests
    local active = ns.QuestData.GetActiveQuests(false) or {}
    local activeIds = {}
    for i = 1, #active do
        local q = active[i]
        activeIds[q.questId] = true
        if not q.isComplete then
            IndexQuestObjectives(q.questId, q.title, q.level, q.objectives, false, q.progressSummary)
        end
    end

    -- 2) Pinned Party Quest (if not in player's own log)
    local pwp = ns.QuestData.GetPinnedWaypoint()
    if pwp and pwp.isParty and pwp.questId and pwp.questId > 0 and not activeIds[pwp.questId] then
        local meta = ns.QuestData.GetQuestMetaFromDB(pwp.questId)
        local lv = (meta and meta.level) or 0
        IndexQuestObjectives(pwp.questId, pwp.title or (meta and meta.title) or "Party Quest", lv, nil, true, pwp.subtext)
    end
end

local function EnsureNPCIndex()
    local now = GetTime and GetTime() or 0
    if indexDirty or (now - indexBuiltAt) > 6.0 then
        RebuildNPCObjectiveIndex()
    end
end

--------------------------------------------------------------------------------
-- Tooltip Line Helper (Safely checks existing lines to prevent duplicates)
--------------------------------------------------------------------------------
local function TooltipAlreadyHas(tooltip, needle)
    if not tooltip or type(needle) ~= "string" or needle == "" then return false end
    local name = tooltip.GetName and tooltip:GetName()
    if not name or ns.IsSecret(name) then return false end
    local num = tooltip.NumLines and tooltip:NumLines() or 0
    if ns.IsSecret(num) or type(num) ~= "number" then return false end
    for i = 1, math.min(num, 35) do
        local fs = _G[name .. "TextLeft" .. i]
        if fs and type(fs.GetText) == "function" then
            local ok, txt = pcall(fs.GetText, fs)
            if ok and type(txt) == "string" and not ns.IsSecret(txt) then
                if string.find(txt, needle, 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function ExtractNpcIdFromGUID(guid)
    if type(guid) ~= "string" or ns.IsSecret(guid) or guid == "" then return nil end
    local kind, _, _, _, _, idStr = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" then
        return tonumber(idStr)
    end
    return nil
end

--------------------------------------------------------------------------------
-- 1) Live Unit (Mob / NPC) Tooltip Enhancer — Quest Progress + Exact Drop Rates
--------------------------------------------------------------------------------
local function AddMobKillXPLines(tooltip, unit)
    if not (ns.db and ns.db.map and (ns.db.map.showKillXP ~= false or ns.db.map.showWinOdds ~= false)) then return false end
    if not (ns.QuestData and ns.QuestData.EstimateMobKillXP) then return false end
    if type(unit) ~= "string" or ns.IsSecret(unit) or unit == "" then return false end
    if TooltipAlreadyHas(tooltip, "Est. Kill XP:") or TooltipAlreadyHas(tooltip, "Fight Odds:") then return false end

    -- Only show on living, attackable, non-player enemy NPCs (skip critters & friendly NPCs)
    if type(UnitIsPlayer) == "function" and ns.SafeBool(UnitIsPlayer(unit), false) then return false end
    if type(UnitIsDead) == "function" and ns.SafeBool(UnitIsDead(unit), false) then return false end
    if type(UnitCanAttack) == "function" and not ns.SafeBool(UnitCanAttack("player", unit), false) then return false end
    local cType = (type(UnitCreatureType) == "function") and ns.SafeString(UnitCreatureType(unit), "") or ""
    if cType == "Critter" or cType == "Non-combat Pet" then return false end

    local mobLv = (type(UnitLevel) == "function") and ns.SafeNumber(UnitLevel(unit), 0) or 0
    local isSkull = (mobLv == -1)
    if mobLv <= 0 and not isSkull then
        return false
    end

    local cls = (type(UnitClassification) == "function") and ns.SafeString(UnitClassification(unit), "normal") or "normal"
    if cls == "trivial" then return false end
    local isElite = (cls == "elite" or cls == "rareelite")

    local showXP = ns.db and ns.db.map and ns.db.map.showKillXP ~= false
    local est = (showXP and not isSkull) and ns.QuestData.EstimateMobKillXP(mobLv, isElite) or nil
    local addedAny = false
    local partyCount = (est and est.partyCount) or 1

    local hasTeammates = est and est.partyCount > 1 and est.teammates and #est.teammates > 0
    if est and (not est.isMaxLevel or hasTeammates) then
        if est.isMaxLevel then
            tooltip:AddLine("|cff8899aaEst. Kill XP:|r |cff7788990 XP (Max Level)|r")
        elseif est.isGray or est.xp <= 0 then
            local why = (est.partyCount > 1 and est.highestLevel) and string.format("Grey to Lv %d", est.highestLevel) or "Grey"
            tooltip:AddLine("|cff8899aaEst. Kill XP:|r |cff7788990 XP (" .. why .. ")|r")
        else
            local xpText
            if est.isRested and est.restedXP > est.xp then
                xpText = string.format("|cff4fd1ff~%d XP|r |cff8899aa(Base: ~%d, Rested)|r", est.restedXP, est.xp)
            else
                xpText = string.format("|cff00ff96~%d XP|r", est.xp)
            end

            local ctxTag = ""
            if est.inRaid then
                ctxTag = " |cffff8844(Raid 50%)|r"
            elseif est.partyCount > 1 then
                local bonusStr = (est.groupBonusPct and est.groupBonusPct > 0) and string.format(" +%d%%", est.groupBonusPct) or ""
                ctxTag = string.format(" |cffb49bff(Party %d%s)|r", est.partyCount, bonusStr)
            elseif est.isElite then
                ctxTag = " |cffffd448(Elite 2x)|r"
            end

            tooltip:AddLine("|cff8899aaEst. Kill XP:|r " .. xpText .. ctxTag)
        end

        -- ALWAYS show every nearby party member's estimated XP (including clear red 0 XP warnings if blocked by a higher-level teammate!)
        if hasTeammates then
            for i = 1, #est.teammates do
                local m = est.teammates[i]
                local mName = ns.Truncate(m.name, 16)
                if m.isMaxLevel then
                    tooltip:AddLine(string.format("  |cff778899• %s (Lv %d): Max Level|r", mName, m.level))
                elseif m.xp <= 0 then
                    if m.blockedByHighLevel and m.soloXP and m.soloXP > 0 then
                        tooltip:AddLine(string.format("  |cffff6655• %s (Lv %d): 0 XP!|r |cff8899aa(blocked by Lv %d — ~%d solo)|r",
                            mName, m.level, est.highestLevel or 0, m.soloXP))
                    else
                        tooltip:AddLine(string.format("  |cff778899• %s (Lv %d): 0 XP (Grey)|r", mName, m.level))
                    end
                else
                    tooltip:AddLine(string.format("  |cffb49bff• %s (Lv %d):|r |cff00ff96~%d XP|r", mName, m.level, m.xp))
                end
            end
        end
        addedAny = true
    end

    -- Estimated Raw Coin Drop (split evenly when in a party!)
    if showXP and not isSkull and ns.QuestData.EstimateMobCoin then
        local coin = ns.QuestData.EstimateMobCoin(mobLv, cType, cls, partyCount)
        if coin then
            if coin.dropsCoin then
                local rangeStr = ns.FormatCopper(coin.minCopper) .. " – " .. ns.FormatCopper(coin.maxCopper)
                local splitTag = (coin.partyCount > 1) and string.format(" |cffb49bff(split %d ways)|r", coin.partyCount) or ""
                tooltip:AddLine("|cff8899aaEst. Coin:|r ~" .. rangeStr .. splitTag)
            else
                tooltip:AddLine("|cff8899aaEst. Coin:|r |cff778899None (" .. (coin.creatureType ~= "" and coin.creatureType or "Loot only") .. ")|r")
            end
            addedAny = true
        end
    end

    -- Estimated Fight Win Odds (based on live level, HP%, Armor, Avoidance, Weapon/Spell DPS, Pet & Party!)
    if ns.db and ns.db.map and ns.db.map.showWinOdds ~= false and ns.QuestData and ns.QuestData.EstimateFightOdds then
        if not TooltipAlreadyHas(tooltip, "Fight Odds:") then
            local odds = ns.QuestData.EstimateFightOdds(unit)
            if odds then
                local noteStr = (odds.note and odds.note ~= "") and (" — " .. odds.note) or ""
                tooltip:AddLine(string.format("|cff8899aaFight Odds:|r %s~%d%% (%s%s)|r",
                    odds.colorHex, odds.pct, odds.label, noteStr))
                addedAny = true
            end
        end
    end

    return addedAny
end

local function OnUnitTooltip(tooltip, data)
    if not tooltip or (type(tooltip.IsForbidden) == "function" and tooltip:IsForbidden()) then return end

    local unit = nil
    if type(tooltip.GetUnit) == "function" then
        local okU, _, u = pcall(tooltip.GetUnit, tooltip)
        if okU and type(u) == "string" and not ns.IsSecret(u) then
            unit = u
        end
    end

    local addedHeader = false
    if unit then
        if AddMobKillXPLines(tooltip, unit) then
            addedHeader = true
        end
    end

    if not (ns.QuestData and ns.QuestData.IsQuestieReady()) then
        return
    end

    local guid = nil
    if type(data) == "table" and not ns.IsSecret(data) and data.guid and not ns.IsSecret(data.guid) then
        guid = data.guid
    end
    if not guid and unit and type(UnitGUID) == "function" then
        local okG, g = pcall(UnitGUID, unit)
        if okG and not ns.IsSecret(g) then guid = g end
    end
    local npcId = ExtractNpcIdFromGUID(guid)
    if not npcId or npcId <= 0 then
        return
    end

    EnsureNPCIndex()

    local entries = npcObjIndex[npcId]
    local db = ns.QuestData.GetDB()

    -- A) Active & Pinned Party Quest Objective Lines + Drop Rates!
    if type(entries) == "table" and #entries > 0 then
        local shownQuest = {}
        for i = 1, #entries do
            local e = entries[i]
            local qKey = tostring(e.questId) .. (e.isParty and ":p" or "")
            if not shownQuest[qKey] then
                shownQuest[qKey] = true
                -- Skip header if Questie/Blizzard already wrote the exact quest title,
                -- but STILL add our drop-rate breakdown cleanly below if missing!
                local alreadyHasTitle = TooltipAlreadyHas(tooltip, e.title)
                if not alreadyHasTitle then
                    local prefix = e.isParty and "|cffb49bff[Party]|r " or ""
                    local lvStr = (e.level and e.level > 0) and string.format("[%d] ", e.level) or ""
                    local _, xp = ns.QuestData.GetQuestXP(e.questId)
                    local xpTag = (xp and xp > 0) and (" |cff8899aa(+" .. ns.QuestData.FormatXP(xp) .. ")|r") or ""
                    tooltip:AddLine(prefix .. "|cff4fd1ff" .. lvStr .. e.title .. "|r" .. xpTag)
                end
            end

            if e.kind == "loot" then
                local rateStr = ""
                local rateTag = nil
                if e.isVendor then
                    rateStr = " |cff00ff96(Vendor)|r"
                    rateTag = "(Vendor)"
                elseif type(e.dropRate) == "number" then
                    rateStr = " (" .. ns.QuestData.FormatDropRate(e.dropRate) .. " drop)"
                    rateTag = "drop)"
                end
                -- Only skip if a line already shows BOTH this item text and its drop/vendor tag
                -- (or if there is no drop/vendor info and Blizzard/Questie already printed e.text).
                local alreadyShown = false
                if rateTag then
                    local tName = tooltip.GetName and tooltip:GetName()
                    local nLines = (type(tooltip.NumLines) == "function") and ns.SafeNumber(tooltip:NumLines(), 0) or 0
                    if type(tName) == "string" and not ns.IsSecret(tName) then
                        for li = 1, nLines do
                            local fs = _G[tName .. "TextLeft" .. li]
                            if fs and type(fs.GetText) == "function" then
                                local txt = ns.SafeString(fs:GetText(), "")
                                if txt ~= "" and string.find(txt, e.text, 1, true) and string.find(txt, rateTag, 1, true) then
                                    alreadyShown = true
                                    break
                                end
                            end
                        end
                    end
                else
                    alreadyShown = TooltipAlreadyHas(tooltip, e.text)
                end
                if not alreadyShown then
                    tooltip:AddLine("  |cffffffff- " .. e.text .. "|r" .. rateStr, 0.92, 0.95, 1.0)
                    addedHeader = true
                end
            elseif not TooltipAlreadyHas(tooltip, e.text) then
                tooltip:AddLine("  |cffffffff- " .. e.text .. "|r", 0.92, 0.95, 1.0)
                addedHeader = true
            end
        end
    end

    -- B) Friendly Quest Giver / Turn-In Summary from QuestieDB (if Questie isn't already showing it)
    if db and not ns.IsAddonLoaded("Questie") then
        local info = ns.QuestData.GetNPCInfo(npcId)
        if info and info.friendly then
            local function AddQuestSubDetails(qid, qKind)
                if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTooltipLine then
                    local loc = ns.QuestData.GetLocationContext({ questId = qid, kind = qKind, npcId = npcId })
                    local locLine = ns.QuestData.FormatLocationTooltipLine(loc)
                    if locLine then
                        tooltip:AddLine("  " .. locLine, 0.90, 0.90, 0.95, true)
                    end
                end
                if ns.QuestData and ns.QuestData.IsEscortQuest and ns.QuestData.IsEscortQuest(qid) then
                    tooltip:AddLine("  |cffffa834Escort Quest|r", 1.0, 0.72, 0.28)
                end
            end

            -- Ready Turn-Ins on this NPC
            if type(info.questEnds) == "table" then
                for _, qid in pairs(info.questEnds) do
                    local activeQ = ns.QuestData.GetQuestById(qid)
                    if activeQ and activeQ.isComplete and not TooltipAlreadyHas(tooltip, activeQ.title) then
                        local _, xp = ns.QuestData.GetQuestXP(qid)
                        local xpTag = (xp and xp > 0) and (" |cff8899aa(+" .. ns.QuestData.FormatXP(xp) .. ")|r") or ""
                        tooltip:AddLine(string.format("|cff00ff96[?] %s|r [%d] %s%s", ns.L["Turn in:"], activeQ.level or 0, activeQ.title, xpTag))
                        AddQuestSubDetails(qid, "TURNIN")
                        addedHeader = true
                    end
                end
            end
            -- Available '!' Quests started by this NPC
            if type(info.questStarts) == "table" and type(db.IsDoable) == "function" then
                local playerLv = ns.SafeNumber(UnitLevel("player"), 1)
                local shownAvail = 0
                for _, qid in pairs(info.questStarts) do
                    if shownAvail < 3 and not ns.QuestData.GetQuestById(qid) then
                        local okD, doable = pcall(db.IsDoable, qid)
                        if okD and doable == true then
                            local okRL, reqLv = pcall(db.QueryQuestSingle, qid, "requiredLevel")
                            local okQL, qLv = pcall(db.QueryQuestSingle, qid, "questLevel")
                            local okN, qName = pcall(db.QueryQuestSingle, qid, "name")
                            reqLv = (okRL and type(reqLv) == "number") and reqLv or 0
                            qLv = (okQL and type(qLv) == "number") and qLv or 0
                            local skipLow = ns.db and ns.db.map and ns.db.map.hideLowLevel
                                and ns.QuestData and ns.QuestData.IsLowLevelQuest and ns.QuestData.IsLowLevelQuest(qLv, playerLv)
                            if not skipLow and reqLv <= playerLv and type(qName) == "string" and qName ~= "" and not TooltipAlreadyHas(tooltip, qName) then
                                local _, xp = ns.QuestData.GetQuestXP(qid)
                                local xpTag = (xp and xp > 0) and (" |cff8899aa(+" .. ns.QuestData.FormatXP(xp) .. ")|r") or ""
                                tooltip:AddLine(string.format("|cffffd448[!] Quest:|r [%d] %s%s", qLv, qName, xpTag))
                                AddQuestSubDetails(qid, "PICKUP")
                                shownAvail = shownAvail + 1
                                addedHeader = true
                            end
                        end
                    end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- 2) Live Item Tooltip Enhancer — Drop Rates, Best Mobs & Quest Links!
--------------------------------------------------------------------------------
local function OnItemTooltip(tooltip, data)
    if not tooltip or (type(tooltip.IsForbidden) == "function" and tooltip:IsForbidden()) then return end
    if not (ns.QuestData and ns.QuestData.IsQuestieReady()) then return end

    local itemId = nil
    if type(data) == "table" and not ns.IsSecret(data) and type(data.id) == "number" and not ns.IsSecret(data.id) then
        itemId = data.id
    end
    if not itemId or itemId <= 0 then return end

    local db = ns.QuestData.GetDB()
    if not db or type(db.GetItem) ~= "function" then return end

    local okI, item = pcall(db.GetItem, db, itemId)
    if not okI or type(item) ~= "table" then return end

    local added = false

    -- 1) Starts a Quest?
    local startQuestId = ns.SafeNumber(item.startQuest, 0)
    if startQuestId == 0 and type(db.QueryItemSingle) == "function" then
        local okS, sq = pcall(db.QueryItemSingle, itemId, "startQuest")
        if okS and type(sq) == "number" then startQuestId = sq end
    end
    if startQuestId > 0 and type(db.QueryQuestSingle) == "function" then
        local okN, qName = pcall(db.QueryQuestSingle, startQuestId, "name")
        local okL, qLv = pcall(db.QueryQuestSingle, startQuestId, "questLevel")
        if okN and type(qName) == "string" and qName ~= "" and not TooltipAlreadyHas(tooltip, "Starts Quest:") then
            local _, xp = ns.QuestData.GetQuestXP(startQuestId)
            local xpTag = (xp and xp > 0) and (" |cff8899aa(+" .. ns.QuestData.FormatXP(xp) .. ")|r") or ""
            tooltip:AddLine(string.format("|cffffd448Starts Quest:|r [%d] %s%s", (okL and qLv) or 0, qName, xpTag))
            added = true
        end
    end

    -- 2) Related Quest(s) from QuestieDB
    local rel = item.relatedQuests
    if type(rel) ~= "table" and type(db.QueryItemSingle) == "function" then
        local okR, rTbl = pcall(db.QueryItemSingle, itemId, "relatedQuests")
        if okR and type(rTbl) == "table" then rel = rTbl end
    end
    if type(rel) == "table" and #rel > 0 and type(db.QueryQuestSingle) == "function" then
        local shownRel = 0
        for i = 1, #rel do
            if shownRel < 2 then
                local qid = rel[i]
                local okN, qName = pcall(db.QueryQuestSingle, qid, "name")
                local okL, qLv = pcall(db.QueryQuestSingle, qid, "questLevel")
                if okN and type(qName) == "string" and qName ~= "" and not TooltipAlreadyHas(tooltip, qName) then
                    local onQuest = ns.QuestData.GetQuestById(qid) ~= nil
                    local tag = onQuest and "|cff00ff96[Active Quest]|r " or "|cff4fd1ff[Quest]|r "
                    tooltip:AddLine(string.format("%s[%d] %s", tag, (okL and qLv) or 0, qName))
                    shownRel = shownRel + 1
                    added = true
                end
            end
        end
    end

    -- 3) Exact Drop Rates & Top Sources from QuestieDB DropTables!
    local topSources = ns.QuestData.GetItemTopDropSources(itemId, 4)
    if #topSources > 0 and not TooltipAlreadyHas(tooltip, "Drop Rates:") then
        local hasAnyRateOrQuest = (startQuestId > 0) or (type(rel) == "table" and #rel > 0)
        for i = 1, #topSources do
            if type(topSources[i].rate) == "number" then
                hasAnyRateOrQuest = true
                break
            end
        end
        if hasAnyRateOrQuest then
            tooltip:AddLine("|cff4fd1ff" .. ns.L["QuestPad Drop Rates:"] .. "|r", 0.31, 0.82, 1.0)
            for i = 1, #topSources do
                local src = topSources[i]
                local lvPart = (src.levelText and src.levelText ~= "") and (" |cff8899aa(" .. src.levelText .. (src.rankLabel ~= "" and (" " .. src.rankLabel) or "") .. ")|r") or ""
                if src.isVendor then
                    tooltip:AddLine("  |cffc5d0dc• " .. src.name .. "|r" .. lvPart .. " — |cff00ff96Vendor|r")
                elseif src.type == "object" then
                    tooltip:AddLine("  |cffc5d0dc• " .. src.name .. "|r |cff8899aa(Object)|r")
                elseif type(src.rate) == "number" then
                    tooltip:AddLine("  |cffc5d0dc• " .. src.name .. "|r" .. lvPart .. " — " .. ns.QuestData.FormatDropRate(src.rate))
                else
                    tooltip:AddLine("  |cffc5d0dc• " .. src.name .. "|r" .. lvPart)
                end
            end
            added = true
        end
    end

    -- TooltipDataProcessor automatically sizes & shows the tooltip after post-calls (calling tooltip:Show() here can taint LootFrame!)
end

--------------------------------------------------------------------------------
-- Registration (Forever 16001 TooltipDataProcessor — Zero Taint!)
--------------------------------------------------------------------------------
local hooked = false

local function InitTooltips()
    if hooked then return end
    if not (TooltipDataProcessor and type(TooltipDataProcessor.AddTooltipPostCall) == "function" and Enum and Enum.TooltipDataType) then
        return
    end
    hooked = true
    if Enum.TooltipDataType.Unit then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, OnUnitTooltip)
    end
    if Enum.TooltipDataType.Item then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, OnItemTooltip)
    end
end

--------------------------------------------------------------------------------
-- 3) Sleek Live Target Fight Odds Pill (Shows Instantly When Selecting a Mob!)
--------------------------------------------------------------------------------
local oddsPill = nil
local lastOddsTick = 0

local function EnsureOddsPill()
    if oddsPill then return oddsPill end
    local f = CreateFrame("Frame", "QuestPadTargetOddsPill", UIParent, "BackdropTemplate")
    f:SetSize(166, 20)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)

    local stripe = f:CreateTexture(nil, "ARTWORK")
    stripe:SetSize(3, 20)
    stripe:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    stripe:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    f.stripe = stripe

    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", f, "LEFT", 7, 0)
    fs:SetPoint("RIGHT", f, "RIGHT", -5, 0)
    fs:SetJustifyH("LEFT")
    ns.ClampFontString(fs, true)
    f.fs = fs

    f:Hide()
    oddsPill = f
    return f
end

function Tooltips.RefreshTargetOdds()
    if not (ns.db and ns.db.map and ns.db.map.showWinOdds ~= false) then
        if oddsPill then oddsPill:Hide() end
        return
    end
    if not (ns.QuestData and ns.QuestData.EstimateFightOdds) then
        if oddsPill then oddsPill:Hide() end
        return
    end

    local odds = ns.QuestData.EstimateFightOdds("target")
    if not odds then
        if oddsPill then oddsPill:Hide() end
        return
    end

    local f = EnsureOddsPill()
    local a = (ns.db.tracker and ns.db.tracker.alpha) or 0.90
    local bgA = (a >= 0.99) and 1.0 or math.max(0.88, a)
    ns.ApplyBackdropStyle(f, ns.BACKDROP_CLASSIC_CARD, 0.04, 0.05, 0.08, bgA, odds.r, odds.g, odds.b, 0.85)
    f:SetAlpha(a)
    f.stripe:SetColorTexture(odds.r, odds.g, odds.b, 0.95)

    local noteStr = (odds.note and odds.note ~= "") and (" |cff9aa8b8(" .. odds.note .. ")|r") or ""
    f.fs:SetText(string.format("|cff8899aaWin:|r %s~%d%% %s|r%s", odds.colorHex, odds.pct, odds.label, noteStr))

    -- Resize pill neatly to fit text
    local tw = (f.fs.GetStringWidth and f.fs:GetStringWidth()) or 140
    f:SetWidth(ns.Clamp(math.floor(tw + 18), 116, 220))

    -- Anchor cleanly below Blizzard's TargetFrame (zero taint — purely relative anchor!)
    f:ClearAllPoints()
    if TargetFrame and TargetFrame:IsShown() then
        f:SetPoint("TOPLEFT", TargetFrame, "BOTTOMLEFT", 6, 4)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -86)
    end
    f:Show()
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    InitTooltips()
    indexDirty = true
    Tooltips.RefreshTargetOdds()
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    indexDirty = true
end)

ns.RegisterCallback("PIN_CHANGED", function()
    indexDirty = true
end)

ns.RegisterEvent("PLAYER_TARGET_CHANGED", function()
    Tooltips.RefreshTargetOdds()
end)

ns.RegisterEvent("GROUP_ROSTER_UPDATE", function()
    Tooltips.RefreshTargetOdds()
end)

ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
    Tooltips.RefreshTargetOdds()
end)

ns.RegisterEvent("PLAYER_LEVEL_UP", function()
    Tooltips.RefreshTargetOdds()
end)

ns.RegisterEvent("UNIT_HEALTH", function(unit)
    if type(unit) ~= "string" or ns.IsSecret(unit) then return end
    if unit ~= "player" and unit ~= "target" and unit ~= "pet" then return end
    local now = GetTime and GetTime() or 0
    if (now - lastOddsTick) < 0.35 then return end
    lastOddsTick = now
    Tooltips.RefreshTargetOdds()
end)
