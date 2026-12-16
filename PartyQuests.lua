local _, ns = ...

local PartyQuests = {}
ns.PartyQuests = PartyQuests

local PREFIX = "QuestPad"
local frame = nil
local headerTitle = nil
local collapseBtn = nil
local snapBtn = nil
local rows = {}
local MAX_ROW_POOL = 90
local MAX_BOX_HEIGHT = 280
local scrollFrame = nil
local scrollChild = nil
local scrollHintFS = nil
local hoverBorder = nil
local expandedMembers = {} -- [memberName] = true when user clicked "+X more..."
local tickerElapsed = 0

-- 1) Addon-synced quests from other QuestPad users: [shortName] = { [questId] = { done, total, isComplete } }
local syncedByPlayer = {}
-- 2) Native Forever party progress discovered via C_TooltipInfo.GetQuestPartyProgress & Unit Tooltips:
--    nativeByGuid[memberGuid][questKey] = { questId, title, complete, objectives = { { text, fulfilled, required } }, updatedAt }
local nativeByGuid = {}

local lastBroadcastAt = 0
local lastReqSentAt = 0
local lastZoneProbeAt = 0
local tooltipHooked = false

local QuestieComms = nil
local QuestieDB = nil
local ZoneDB = nil
local zoneQuestCache = {}

local function BindQuestiePartyModules()
    if ns.QuestData and ns.QuestData.GetDB and ns.QuestData.GetZoneDB then
        QuestieDB = QuestieDB or ns.QuestData.GetDB()
        ZoneDB = ZoneDB or ns.QuestData.GetZoneDB()
    end
    if not QuestieComms and ns.IsAddonLoaded("Questie") and type(QuestieLoader) == "table" and type(QuestieLoader.ImportModule) == "function" then
        local ok, m = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieComms")
        if ok and type(m) == "table" then QuestieComms = m end
    end
end

local function StripRealm(sender)
    sender = ns.SafeString(sender, "")
    if sender == "" then return "" end
    local dash = string.find(sender, "-", 1, true)
    if dash then
        return string.sub(sender, 1, dash - 1)
    end
    return sender
end

local function GetPartyDisplayName(unit)
    if type(GetUnitName) == "function" then
        local ok, n = pcall(GetUnitName, unit, false)
        if ok and type(n) == "string" and not ns.IsSecret(n) and n ~= "" then
            return n
        end
    end
    local n = UnitName(unit)
    return ns.SafeString(n, "")
end

local function GetClassColorHex(unit)
    local _, classToken = UnitClass(unit)
    classToken = ns.SafeString(classToken, "")
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        return string.format("|cff%02x%02x%02x",
            math.floor((c.r or 1) * 255 + 0.5),
            math.floor((c.g or 1) * 255 + 0.5),
            math.floor((c.b or 1) * 255 + 0.5))
    end
    return "|cffcfd8e3"
end

local function ResolveQuestTitle(questId, fallbackTitle)
    if type(fallbackTitle) == "string" and fallbackTitle ~= "" then
        return fallbackTitle
    end
    if not questId or questId == 0 then return "Quest" end
    local mine = ns.QuestData and ns.QuestData.GetQuestById(questId)
    if mine and mine.title and mine.title ~= "" then
        return mine.title
    end
    if C_QuestLog and type(C_QuestLog.GetTitleForQuestID) == "function" then
        local ok, t = pcall(C_QuestLog.GetTitleForQuestID, questId)
        if ok and type(t) == "string" and not ns.IsSecret(t) and t ~= "" then
            return t
        end
    end
    if QuestieDB and type(QuestieDB.QueryQuestSingle) == "function" then
        local ok, t = pcall(QuestieDB.QueryQuestSingle, questId, "name")
        if ok and type(t) == "string" and t ~= "" then
            return t
        end
    end
    return "Quest #" .. tostring(questId)
end

local function IsPublicTable(val)
    if type(val) ~= "table" or ns.IsSecret(val) then return false end
    if type(issecrettable) == "function" and issecrettable(val) then return false end
    return true
end

local function FindPartyUnitByGuidOrName(guid, displayName)
    local playerGuid = UnitGUID("player")
    if guid and not ns.IsSecret(guid) and playerGuid and not ns.IsSecret(playerGuid) and guid == playerGuid then
        return nil, nil
    end
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local uGuid = UnitGUID(unit)
            if guid and not ns.IsSecret(guid) and uGuid and not ns.IsSecret(uGuid) and uGuid == guid then
                return unit, uGuid
            end
            if displayName and displayName ~= "" then
                local uName = GetPartyDisplayName(unit)
                if uName == displayName or StripRealm(uName) == StripRealm(displayName) then
                    return unit, (not ns.IsSecret(uGuid)) and uGuid or ("name:" .. uName)
                end
            end
        end
    end
    return nil, nil
end

local function CleanObjectiveText(raw)
    raw = ns.SafeString(raw, "")
    raw = string.gsub(raw, "^%s*%-%s*", "")
    raw = string.gsub(raw, "^%s+", "")
    raw = string.gsub(raw, "%s+$", "")
    return raw
end

-- Formats an objective line cleanly like "4/5 Claws" or "0/3 Thresher Eye" without duplicate numbers
local function FormatObjectiveLine(text, fulfilled, required)
    local clean = CleanObjectiveText(text)
    if type(fulfilled) == "number" and type(required) == "number" and required > 0 then
        -- Strip any existing "0/3" or ": 0/3" so we produce a crisp unified "4/5 Claws" format
        local label = clean
        label = string.gsub(label, "^%d+%s*/%s*%d+%s*", "")
        label = string.gsub(label, "%s*:%s*%d+%s*/%s*%d+%s*$", "")
        label = string.gsub(label, "%s+%d+%s*/%s*%d+%s*$", "")
        label = string.gsub(label, "^%s+", "")
        label = string.gsub(label, "%s+$", "")
        if label ~= "" then
            return string.format("%d/%d %s", fulfilled, required, label)
        end
        return string.format("%d/%d", fulfilled, required)
    end
    -- Already has a counter inside the string (e.g. "Thresher Eye: 0/3" -> normalize to "0/3 Thresher Eye")
    local namePart, c1, c2 = string.match(clean, "^(.-)%s*:%s*(%d+)%s*/%s*(%d+)$")
    if namePart and namePart ~= "" and c1 and c2 then
        return string.format("%s/%s %s", c1, c2, namePart)
    end
    return clean
end

local function ResolveObjectiveEntityName(questId, objIdx, objType, objId)
    -- 1) Try Blizzard C_QuestLog objective wording first
    if questId and questId > 0 and C_QuestLog and type(C_QuestLog.GetQuestObjectives) == "function" then
        local ok, blizzObjs = pcall(C_QuestLog.GetQuestObjectives, questId)
        if ok and type(blizzObjs) == "table" and blizzObjs[objIdx] and not ns.IsSecret(blizzObjs[objIdx]) then
            local t = ns.SafeString(blizzObjs[objIdx].text, "")
            if t ~= "" then return t end
        end
    end
    -- 2) Try QuestieDB entity name (item / monster / object)
    if QuestieDB then
        if (objType == "i" or objType == "item") and objId then
            local ok, it = pcall(QuestieDB.GetItem, QuestieDB, objId)
            if ok and it and type(it.name) == "string" and it.name ~= "" then return it.name end
            if type(objId) == "number" and objId > 0 and C_Item and type(C_Item.GetItemInfo) == "function" then
                local okI, n = pcall(C_Item.GetItemInfo, objId)
                if okI and type(n) == "string" and not ns.IsSecret(n) and n ~= "" then return n end
            end
        elseif (objType == "m" or objType == "monster") and objId then
            local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, objId)
            if ok and npc and type(npc.name) == "string" and npc.name ~= "" then return npc.name end
        elseif (objType == "o" or objType == "object") and objId and type(QuestieDB.QueryObjectSingle) == "function" then
            local ok, name = pcall(QuestieDB.QueryObjectSingle, objId, "name")
            if ok and type(name) == "string" and name ~= "" then return name end
        end
        if questId and questId > 0 and type(QuestieDB.GetQuest) == "function" then
            local ok, qObj = pcall(QuestieDB.GetQuest, questId)
            if ok and qObj and type(qObj.ObjectiveData) == "table" and qObj.ObjectiveData[objIdx] then
                local od = qObj.ObjectiveData[objIdx]
                if type(od.Text) == "string" and od.Text ~= "" then return od.Text end
            end
        end
    end
    return ""
end

local function FormatNativeProgress(entry)
    if not entry then return "Active", {} end
    if entry.complete then
        return "Ready", {}
    end
    local objs = entry.objectives
    local lines = {}
    local badge = nil
    local allDone = (type(objs) == "table" and #objs > 0)

    if type(objs) == "table" and #objs > 0 then
        for i = 1, #objs do
            local o = objs[i]
            local isDone = (type(o.fulfilled) == "number" and type(o.required) == "number" and o.required > 0 and o.fulfilled >= o.required)
            if not isDone then
                allDone = false
                if not badge then
                    if type(o.fulfilled) == "number" and type(o.required) == "number" and o.required > 0 then
                        badge = string.format("%d/%d", o.fulfilled, o.required)
                    else
                        local c1, c2 = string.match(o.text or "", "(%d+)%s*/%s*(%d+)")
                        badge = (c1 and c2) and (c1 .. "/" .. c2) or "Active"
                    end
                end
            end
            local formatted = FormatObjectiveLine(o.text, o.fulfilled, o.required)
            if formatted ~= "" then
                table.insert(lines, { text = formatted, done = isDone })
            end
        end
    end

    if allDone and #lines > 0 then
        return "Ready", lines
    end
    return badge or "On Quest", lines
end

--------------------------------------------------------------------------------
-- Source A: Native Forever C_TooltipInfo.GetQuestPartyProgress(questId, true)
--------------------------------------------------------------------------------
local function SaveNativeCache()
    if ns.charDb then
        ns.charDb.partyQuestsCache = nativeByGuid
    end
end

local function LoadNativeCache()
    if ns.charDb and type(ns.charDb.partyQuestsCache) == "table" then
        if type(IsInGroup) == "function" and IsInGroup() then
            nativeByGuid = ns.charDb.partyQuestsCache
            -- Purge any stale "Not on quest" entries from older sessions
            for mKey, qTable in pairs(nativeByGuid) do
                if type(qTable) == "table" then
                    for qKey, entry in pairs(qTable) do
                        local drop = false
                        if type(entry) ~= "table" or entry.notOnQuest then
                            drop = true
                        elseif type(entry.objectives) == "table" then
                            for i = 1, #entry.objectives do
                                local t = entry.objectives[i] and entry.objectives[i].text
                                if type(t) == "string" and string.find(string.lower(t), "not on quest", 1, true) then
                                    drop = true
                                    break
                                end
                            end
                        end
                        if drop then qTable[qKey] = nil end
                    end
                end
            end
        else
            ns.charDb.partyQuestsCache = {}
            nativeByGuid = {}
        end
    end
end

local function IsNotOnQuestText(txt)
    if type(txt) ~= "string" or txt == "" then return false end
    if QUEST_PROGRESS_TOOLTIP_NOT_ON_QUEST and txt == QUEST_PROGRESS_TOOLTIP_NOT_ON_QUEST then
        return true
    end
    local low = string.lower(txt)
    if low == "not on quest" or string.find(low, "not on quest", 1, true) ~= nil then
        return true
    end
    return false
end

local function ProbeQuestPartyProgress(questId, fallbackTitle)
    if not questId or questId <= 0 then return false end
    if not (C_TooltipInfo and type(C_TooltipInfo.GetQuestPartyProgress) == "function") then return false end
    local lineTypes = Enum and Enum.TooltipDataLineType
    if not lineTypes then return false end

    local ok, data = pcall(C_TooltipInfo.GetQuestPartyProgress, questId, true)
    if not ok or not IsPublicTable(data) then return false end
    if TooltipUtil and type(TooltipUtil.SurfaceArgs) == "function" then
        pcall(TooltipUtil.SurfaceArgs, data)
    end
    local lines = data.lines
    if not IsPublicTable(lines) then return false end

    local now = GetTime and GetTime() or 0
    local currentGuid = nil
    local foundAny = false
    local seenMembers = {}

    for i = 1, #lines do
        local line = lines[i]
        if IsPublicTable(line) then
            if TooltipUtil and type(TooltipUtil.SurfaceArgs) == "function" then
                pcall(TooltipUtil.SurfaceArgs, line)
            end
            local lt = line.type
            if not ns.IsSecret(lt) then
                if lt == lineTypes.QuestPlayer then
                    local pName = ns.SafeString(line.leftText, "")
                    local _, memberKey = FindPartyUnitByGuidOrName(line.guid, pName)
                    if memberKey then
                        currentGuid = memberKey
                        seenMembers[memberKey] = {
                            questId = questId,
                            title = ResolveQuestTitle(questId, fallbackTitle),
                            complete = false,
                            notOnQuest = false,
                            objectives = {},
                            updatedAt = now,
                        }
                    else
                        currentGuid = nil
                    end
                elseif lt == lineTypes.QuestObjective and currentGuid then
                    local draft = seenMembers[currentGuid]
                    if draft then
                        local txt = ns.SafeString(line.leftText, "")
                        local ful = (type(line.numFulfilled) == "number" and not ns.IsSecret(line.numFulfilled)) and line.numFulfilled or nil
                        local req = (type(line.numRequired) == "number" and not ns.IsSecret(line.numRequired)) and line.numRequired or nil
                        local comp = ns.SafeBool(line.completed, false)
                        if IsNotOnQuestText(txt) then
                            draft.notOnQuest = true
                        elseif QUEST_PROGRESS_TOOLTIP_QUEST_ON_QUEST and txt == QUEST_PROGRESS_TOOLTIP_QUEST_ON_QUEST then
                            -- Party member is on quest (no itemized counters returned)
                        elseif comp and not (ful and req and req > 0) then
                            draft.complete = true
                        elseif txt ~= "" then
                            table.insert(draft.objectives, {
                                text = txt,
                                fulfilled = ful,
                                required = req,
                            })
                        end
                    end
                end
            end
        end
    end

    -- Commit ONLY members who are ACTUALLY on this quest (and purge stale entries if they dropped/turned it in!)
    for memberKey, draft in pairs(seenMembers) do
        if draft.notOnQuest then
            if nativeByGuid[memberKey] then
                nativeByGuid[memberKey][questId] = nil
            end
        else
            nativeByGuid[memberKey] = nativeByGuid[memberKey] or {}
            nativeByGuid[memberKey][questId] = draft
            foundAny = true
        end
    end
    if foundAny then
        SaveNativeCache()
    end

    return foundAny
end

-- Probe all active quests + current zone's quests via Blizzard's native GetQuestPartyProgress!
local function ProbeZonePartyQuests(force)
    if not (type(IsInGroup) == "function" and IsInGroup()) then return end
    if not (C_TooltipInfo and type(C_TooltipInfo.GetQuestPartyProgress) == "function") then return end

    local now = GetTime and GetTime() or 0
    if not force and (now - lastZoneProbeAt) < 4.5 then return end
    lastZoneProbeAt = now

    local probed = {}

    -- 1) Probe every quest in player's own quest log
    local myQuests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    for i = 1, #myQuests do
        local qid = myQuests[i].questId
        if qid and not probed[qid] then
            probed[qid] = true
            ProbeQuestPartyProgress(qid, myQuests[i].title)
        end
    end

    -- 2) Re-probe any already-discovered party quests so their counts update live!
    -- Snapshot keys before calling ProbeQuestPartyProgress to avoid mutating nativeByGuid/qTable during pairs().
    local toProbe = {}
    for _, qTable in pairs(nativeByGuid) do
        if type(qTable) == "table" then
            for _, entry in pairs(qTable) do
                if type(entry) == "table" and type(entry.questId) == "number" and entry.questId > 0 and not probed[entry.questId] then
                    probed[entry.questId] = true
                    toProbe[#toProbe + 1] = { questId = entry.questId, title = entry.title }
                end
            end
        end
    end
    for i = 1, #toProbe do
        ProbeQuestPartyProgress(toProbe[i].questId, toProbe[i].title)
    end

    -- 3) Probe quests in the player's current zone from QuestieDB (discovers quests you DON'T have!)
    BindQuestiePartyModules()
    local pos = ns.QuestData and ns.QuestData.GetPlayerPosition() or nil
    if pos and pos.uiMapId and ns.QuestData and ns.QuestData.IsQuestieReady()
        and QuestieDB and ZoneDB and type(ZoneDB.GetAreaIdByUiMapId) == "function" then
        local okA, areaId = pcall(ZoneDB.GetAreaIdByUiMapId, ZoneDB, pos.uiMapId)
        if okA and type(areaId) == "number" and areaId > 0 then
            local zList = zoneQuestCache[areaId]
            if (not zList or #zList == 0) and type(QuestieDB.QuestPointers) == "table" and next(QuestieDB.QuestPointers) ~= nil then
                zList = {}
                local querySingle = QuestieDB.QueryQuestSingle
                local getParent = (type(ZoneDB.GetParentZoneId) == "function") and ZoneDB.GetParentZoneId or nil
                for qid in pairs(QuestieDB.QuestPointers) do
                    local okZ, zos = pcall(querySingle, qid, "zoneOrSort")
                    if okZ and type(zos) == "number" and zos > 0 then
                        local match = (zos == areaId)
                        if not match and getParent then
                            local okP, pZone = pcall(getParent, ZoneDB, zos)
                            if okP and pZone == areaId then match = true end
                        end
                        if match then
                            table.insert(zList, qid)
                        end
                    end
                end
                if #zList > 0 then
                    zoneQuestCache[areaId] = zList
                end
            end
            if type(zList) == "table" then
                for i = 1, #zList do
                    local qid = zList[i]
                    if not probed[qid] then
                        probed[qid] = true
                        ProbeQuestPartyProgress(qid)
                    end
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Source B: Live Unit Tooltip & Nearby Nameplate/Target Scanner (Forever 16001!)
-- Automatically discovers party quest lines from nearby enemies & targets (zero mouse hover required!)
--------------------------------------------------------------------------------
local function ProcessUnitTooltipData(data)
    if not (type(IsInGroup) == "function" and IsInGroup()) then return false end
    if not IsPublicTable(data) then return false end
    local lineTypes = Enum and Enum.TooltipDataLineType
    if not lineTypes then return false end

    local lines = data.lines
    if not IsPublicTable(lines) then return false end

    local now = GetTime and GetTime() or 0
    local curQuestId, curQuestTitle = nil, nil
    local curMemberKey = nil
    local updated = false

    for i = 1, #lines do
        local line = lines[i]
        if IsPublicTable(line) then
            local lt = line.type
            if not ns.IsSecret(lt) then
                if lt == lineTypes.QuestTitle then
                    local rawId = line.id or line.questID or line.questId
                    local id = (type(rawId) == "number" and not ns.IsSecret(rawId) and rawId > 0) and rawId or nil
                    local title = ns.SafeString(line.leftText, "")
                    if not id and title ~= "" and ns.QuestData and ns.QuestData.FindQuestIdByTitle then
                        id = ns.QuestData.FindQuestIdByTitle(title)
                    end
                    if id or title ~= "" then
                        curQuestId = id
                        curQuestTitle = title ~= "" and title or ResolveQuestTitle(id)
                        curMemberKey = nil
                    end
                elseif lt == lineTypes.QuestPlayer and (curQuestId or curQuestTitle) then
                    local pName = ns.SafeString(line.leftText, "")
                    local _, memberKey = FindPartyUnitByGuidOrName(line.guid, pName)
                    if memberKey then
                        curMemberKey = memberKey
                        local qKey = curQuestId or ("title:" .. curQuestTitle)
                        nativeByGuid[memberKey] = nativeByGuid[memberKey] or {}
                        -- If we previously stored this quest under "title:..." and now have numeric ID, migrate cleanly!
                        if curQuestId and curQuestTitle and nativeByGuid[memberKey]["title:" .. curQuestTitle] then
                            nativeByGuid[memberKey]["title:" .. curQuestTitle] = nil
                        end
                        local prevEntry = nativeByGuid[memberKey][qKey]
                        local seenPos = prevEntry and prevEntry.seenPos or nil
                        if not seenPos and ns.QuestData and ns.QuestData.GetPlayerPosition then
                            local p = ns.QuestData.GetPlayerPosition()
                            if p and p.uiMapId and p.x and p.y then
                                seenPos = { uiMapId = p.uiMapId, x = p.x, y = p.y, zoneName = p.mapName }
                            end
                        end
                        nativeByGuid[memberKey][qKey] = {
                            questId = curQuestId,
                            title = ResolveQuestTitle(curQuestId, curQuestTitle),
                            complete = false,
                            objectives = {},
                            seenPos = seenPos,
                            updatedAt = now,
                        }
                        updated = true
                    else
                        curMemberKey = nil
                    end
                elseif lt == lineTypes.QuestObjective and curMemberKey and (curQuestId or curQuestTitle) then
                    local qKey = curQuestId or ("title:" .. curQuestTitle)
                    local entry = nativeByGuid[curMemberKey] and nativeByGuid[curMemberKey][qKey]
                    if entry then
                        local txt = ns.SafeString(line.leftText, "")
                        local ful = (type(line.numFulfilled) == "number" and not ns.IsSecret(line.numFulfilled)) and line.numFulfilled or nil
                        local req = (type(line.numRequired) == "number" and not ns.IsSecret(line.numRequired)) and line.numRequired or nil
                        local comp = ns.SafeBool(line.completed, false)
                        if IsNotOnQuestText(txt) then
                            nativeByGuid[curMemberKey][qKey] = nil
                        elseif comp and not (ful and req and req > 0) then
                            entry.complete = true
                            updated = true
                        elseif txt ~= "" then
                            table.insert(entry.objectives, {
                                text = txt,
                                fulfilled = ful,
                                required = req,
                            })
                            updated = true
                        end
                    end
                end
            end
        end
    end

    if updated then
        SaveNativeCache()
    end
    return updated
end

local function ScanUnitForPartyQuests(unit)
    if not (unit and UnitExists(unit)) then return false end
    if not (C_TooltipInfo and type(C_TooltipInfo.GetUnit) == "function") then return false end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    if ok and data then
        return ProcessUnitTooltipData(data)
    end
    return false
end

local function ScanNearbyUnitsForPartyQuests()
    if not (type(IsInGroup) == "function" and IsInGroup()) then return end
    local changed = false
    if ScanUnitForPartyQuests("target") then changed = true end
    if ScanUnitForPartyQuests("mouseover") then changed = true end
    for i = 1, 15 do
        if ScanUnitForPartyQuests("nameplate" .. i) then
            changed = true
        end
    end
    if changed then
        PartyQuests.Refresh()
    end
end

local pendingTooltipRefresh = false
local function OnUnitTooltip(tooltip, data)
    if ns.InCombat() then return end
    if not tooltip or (type(tooltip.IsForbidden) == "function" and tooltip:IsForbidden()) then return end
    if ProcessUnitTooltipData(data) then
        if C_Timer and type(C_Timer.After) == "function" then
            if not pendingTooltipRefresh then
                pendingTooltipRefresh = true
                C_Timer.After(0, function()
                    pendingTooltipRefresh = false
                    PartyQuests.Refresh()
                end)
            end
        else
            PartyQuests.Refresh()
        end
    end
end

local function HookUnitTooltips()
    if tooltipHooked then return end
    if TooltipDataProcessor and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
        tooltipHooked = true
    end
end

--------------------------------------------------------------------------------
-- Source C: Lightweight QuestPad Party Addon Comms
--------------------------------------------------------------------------------
local function GetPartyAddonChannel()
    if type(IsInGroup) ~= "function" or not IsInGroup() then return nil end
    if type(IsInRaid) == "function" and IsInRaid() then return nil end
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    return "PARTY"
end

local lastQRecvAt = {}
local pendingSyncRefresh = false

local function GetNormalizedOwnRealm()
    if type(GetNormalizedRealmName) == "function" then
        local ok, r = pcall(GetNormalizedRealmName)
        if ok then
            r = ns.SafeString(r, "")
            if r ~= "" then return r end
        end
    end
    if type(GetRealmName) == "function" then
        local ok, r = pcall(GetRealmName)
        if ok then
            r = string.gsub(ns.SafeString(r, ""), "[%s%-']", "")
            if r ~= "" then return r end
        end
    end
    return ""
end

local function NormalizeUnitSyncKey(unit)
    local name, realm = "", ""
    if type(UnitFullName) == "function" then
        local ok, n, r = pcall(UnitFullName, unit)
        if ok then
            name = ns.SafeString(n, "")
            realm = ns.SafeString(r, "")
        end
    end
    if name == "" then
        local raw = (type(GetUnitName) == "function") and ns.SafeString(GetUnitName(unit, true), "") or GetPartyDisplayName(unit)
        raw = string.gsub(raw, "%s*%(%*%)$", "")
        local nPart, rPart = string.match(raw, "^([^%-]+)%-(.+)$")
        if nPart then
            name = nPart
            realm = string.gsub(rPart, "[%s%-']", "")
        else
            name = raw
        end
    end
    if name == "" then return "" end
    if realm == "" then
        realm = GetNormalizedOwnRealm()
    end
    if realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

local function IsSenderInParty(sender)
    sender = ns.SafeString(sender, "")
    if sender == "" then return false, "" end
    local shortSender = StripRealm(sender)
    if shortSender == "" then return false, "" end

    local selfKey = NormalizeUnitSyncKey("player")
    local selfShort = StripRealm(selfKey)
    if (selfKey ~= "" and sender == selfKey) or (sender == shortSender and shortSender == selfShort) then
        return false, ""
    end

    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local key = NormalizeUnitSyncKey(unit)
            if (key ~= "" and key == sender)
                or (sender == shortSender and key ~= "" and StripRealm(key) == shortSender) then
                return true, (key ~= "" and key or shortSender)
            end
        end
    end
    return false, ""
end

local function SendPartyQuestSync(force)
    if not (C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function") then return end
    local channel = GetPartyAddonChannel()
    if not channel then return end

    local now = GetTime and GetTime() or 0
    if not force and (now - lastBroadcastAt) < 4.0 then return end
    lastBroadcastAt = now

    local quests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    local parts = {}
    local curLen = 2 -- "Q|"
    for i = 1, #quests do
        local q = quests[i]
        local entry = string.format("%d:%d:%d:%d",
            q.questId, q.doneCount or 0, q.totalCount or 0, q.isComplete and 1 or 0)
        local addLen = (#parts > 0 and 1 or 0) + #entry
        if (curLen + addLen) > 250 then
            break
        end
        parts[#parts + 1] = entry
        curLen = curLen + addLen
    end
    local payload = "Q|" .. table.concat(parts, ",")
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, payload, channel)
end

local function HandleAddonMessage(prefix, msg, channel, sender)
    prefix = ns.SafeString(prefix, "")
    if prefix ~= PREFIX then return end
    channel = ns.SafeString(channel, "")
    if channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" then return end
    if type(IsInGroup) ~= "function" or not IsInGroup() then return end
    if type(IsInRaid) == "function" and IsInRaid() then return end

    local inParty, senderKey = IsSenderInParty(sender)
    if not inParty or senderKey == "" then return end

    msg = ns.SafeString(msg, "")
    if msg == "" or #msg > 255 then return end

    if msg == "REQ" then
        -- Enforce outbound cooldown (never force=true) to prevent REQ-flood amplification
        SendPartyQuestSync(false)
        return
    end

    if string.sub(msg, 1, 2) == "Q|" then
        local now = GetTime and GetTime() or 0
        if (now - (lastQRecvAt[senderKey] or 0)) < 1.5 then
            return
        end
        lastQRecvAt[senderKey] = now

        local qdb = ns.QuestData and ns.QuestData.GetDB and ns.QuestData.GetDB() or nil
        local qPtrs = qdb and type(qdb.QuestPointers) == "table" and qdb.QuestPointers or nil
        local body = string.sub(msg, 3)
        local map = {}
        local count = 0
        for qidStr, doneStr, totStr, compStr in string.gmatch(body, "(%d+):(%d+):(%d+):(%d+)") do
            local qid = (#qidStr <= 7) and tonumber(qidStr) or nil
            if qid and qid > 0 and qid <= 1000000 then
                local knownInDB = (not qPtrs) or (qPtrs[qid] ~= nil)
                    or (C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" and ns.SafeBool(select(2, pcall(C_QuestLog.IsOnQuest, qid)), false))
                if knownInDB then
                    count = count + 1
                    if count > 40 then break end
                    local doneN = (#doneStr <= 5) and tonumber(doneStr) or 0
                    local totN = (#totStr <= 5) and tonumber(totStr) or 0
                    map[qid] = {
                        questId = qid,
                        done = ns.Clamp(math.floor(doneN or 0), 0, 9999),
                        total = ns.Clamp(math.floor(totN or 0), 0, 9999),
                        isComplete = (compStr == "1"),
                    }
                end
            end
        end
        syncedByPlayer[senderKey] = map
        if C_Timer and type(C_Timer.After) == "function" then
            if not pendingSyncRefresh then
                pendingSyncRefresh = true
                C_Timer.After(0.15, function()
                    pendingSyncRefresh = false
                    PartyQuests.Refresh()
                end)
            end
        else
            PartyQuests.Refresh()
        end
    end
end

--------------------------------------------------------------------------------
-- Aggregate All 4 Party Quest Sources
--------------------------------------------------------------------------------
local function BuildPartyQuestSnapshot()
    if not (type(IsInGroup) == "function" and IsInGroup()) then
        return {}
    end
    BindQuestiePartyModules()

    local myQuests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    local myById = {}
    for i = 1, #myQuests do
        myById[myQuests[i].questId] = myQuests[i]
    end

    local members = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local displayName = GetPartyDisplayName(unit)
            if displayName ~= "" then
                local uGuid = UnitGUID(unit)
                local memberKey = (uGuid and not ns.IsSecret(uGuid)) and uGuid or ("name:" .. displayName)
                local syncKey = NormalizeUnitSyncKey(unit)
                local short = StripRealm(displayName)
                local online = (type(UnitIsConnected) ~= "function") or ns.SafeBool(UnitIsConnected(unit), true)
                local lv = ns.SafeNumber(UnitLevel(unit), 0)
                local classHex = GetClassColorHex(unit)
                local questMap = {}

                -- Source 1: Native Forever C_TooltipInfo & Live Enemy Tooltip Capture (works with ZERO addons!)
                local natTable = nativeByGuid[memberKey] or nativeByGuid["name:" .. displayName]
                if type(natTable) == "table" then
                    for qKey, entry in pairs(natTable) do
                        local badge, objLines = FormatNativeProgress(entry)
                        local qid = entry.questId
                        questMap[qKey] = {
                            questId = qid,
                            title = entry.title or ResolveQuestTitle(qid),
                            isShared = (qid and myById[qid] ~= nil) or false,
                            isComplete = (entry.complete or badge == "Ready") and true or false,
                            progressText = badge,
                            objectiveLines = objLines,
                            objectives = entry.objectives,
                            seenPos = entry.seenPos,
                            source = "Blizzard",
                        }
                    end
                end

                -- Source 2: QuestieComms.remoteQuestLogs (resolves exact item/mob names like "4/5 Claws"!)
                if QuestieComms and type(QuestieComms.remoteQuestLogs) == "table" then
                    local fullWithRealm = (type(GetUnitName) == "function") and ns.SafeString(GetUnitName(unit, true), "") or displayName
                    for qid, playerTable in pairs(QuestieComms.remoteQuestLogs) do
                        if type(playerTable) == "table" and not questMap[qid] then
                            local objData = playerTable[fullWithRealm] or playerTable[displayName] or playerTable[short]
                            if type(objData) == "table" then
                                local done, total = 0, 0
                                local allFin = true
                                local objSummary = nil
                                local objLines = {}
                                local rawObjs = {}
                                for objIdx, o in pairs(objData) do
                                    if type(o) == "table" then
                                        local ful = ns.SafeNumber(o.fulfilled, 0)
                                        local req = ns.SafeNumber(o.required, 1)
                                        local isDone = (req > 0 and ful >= req)
                                        total = total + 1
                                        if isDone then
                                            done = done + 1
                                        else
                                            allFin = false
                                            if not objSummary then
                                                objSummary = string.format("%d/%d", ful, req)
                                            end
                                        end
                                        local label = ResolveObjectiveEntityName(qid, objIdx, o.type, o.id)
                                        local formatted = FormatObjectiveLine(label, ful, req)
                                        if formatted ~= "" then
                                            table.insert(objLines, { text = formatted, done = isDone })
                                            table.insert(rawObjs, { text = formatted, fulfilled = ful, required = req })
                                        end
                                    end
                                end
                                questMap[qid] = {
                                    questId = qid,
                                    title = ResolveQuestTitle(qid),
                                    isShared = myById[qid] ~= nil,
                                    isComplete = (total > 0 and allFin),
                                    progressText = (total > 0 and allFin) and "Ready"
                                        or (objSummary or (total > 0 and string.format("%d/%d", done, total) or "Active")),
                                    objectiveLines = objLines,
                                    objectives = rawObjs,
                                    source = "Questie",
                                }
                            end
                        end
                    end
                end

                -- Source 3: QuestPad Addon Sync
                local qpMap = (syncKey ~= "" and syncedByPlayer[syncKey]) or syncedByPlayer[short] or syncedByPlayer[displayName]
                if type(qpMap) == "table" then
                    for qid, info in pairs(qpMap) do
                        if not questMap[qid] then
                            questMap[qid] = {
                                questId = qid,
                                title = ResolveQuestTitle(qid),
                                isShared = myById[qid] ~= nil,
                                isComplete = info.isComplete,
                                progressText = info.isComplete and "Ready"
                                    or (info.total > 0 and string.format("%d/%d", info.done, info.total) or "Active"),
                                source = "QuestPad",
                            }
                        end
                    end
                end

                -- Source 4: Blizzard Native C_QuestLog.IsUnitOnQuest fallback
                if C_QuestLog and type(C_QuestLog.IsUnitOnQuest) == "function" then
                    for k = 1, #myQuests do
                        local mq = myQuests[k]
                        if not questMap[mq.questId] then
                            local okOn, onQuest = pcall(C_QuestLog.IsUnitOnQuest, unit, mq.questId)
                            if okOn and not ns.IsSecret(onQuest) and onQuest == true then
                                local fallbackLines = {}
                                if type(mq.objectives) == "table" then
                                    for oIdx = 1, math.min(2, #mq.objectives) do
                                        local mo = mq.objectives[oIdx]
                                        if mo and mo.text and mo.text ~= "" then
                                            local label = CleanObjectiveText(mo.text)
                                            label = string.gsub(label, "^%d+%s*/%s*%d+%s*", "")
                                            label = string.gsub(label, "%s*:%s*%d+%s*/%s*%d+%s*$", "")
                                            if label ~= "" then
                                                local needStr = (mo.numRequired and mo.numRequired > 0)
                                                    and string.format("Needs: %s (%d)", label, mo.numRequired)
                                                    or ("Needs: " .. label)
                                                table.insert(fallbackLines, { text = needStr, done = false })
                                            end
                                        end
                                    end
                                end
                                questMap[mq.questId] = {
                                    questId = mq.questId,
                                    title = mq.title,
                                    isShared = true,
                                    isComplete = false,
                                    progressText = "On Quest",
                                    objectiveLines = fallbackLines,
                                    source = "Blizzard",
                                }
                            end
                        end
                    end
                end

                local qList = {}
                for _, qEntry in pairs(questMap) do
                    -- Resolve questId by title if captured from tooltip without numeric ID (e.g. "Buzzbox 323" -> 1002!)
                    local qid = qEntry.questId
                    if (not qid or qid <= 0) and qEntry.title and ns.QuestData and ns.QuestData.FindQuestIdByTitle then
                        qid = ns.QuestData.FindQuestIdByTitle(qEntry.title)
                        if qid then
                            qEntry.questId = qid
                        end
                    end
                    -- Enrich EVERY party quest with Level, Live Distance (yards), Turn-In NPC & Zone via QuestData/QuestieDB!
                    if qid and qid > 0 and ns.QuestData then
                        local meta = ns.QuestData.GetQuestMetaFromDB(qid)
                        if meta then
                            if (not qEntry.level or qEntry.level == 0) and meta.level then
                                qEntry.level = meta.level
                            end
                            if meta.description and meta.description ~= "" then
                                qEntry.description = meta.description
                            end
                            if meta.zoneName and meta.zoneName ~= "" then
                                qEntry.zoneName = meta.zoneName
                            end
                        end
                        local target = ns.QuestData.ResolveQuestLocation(qid, qEntry.isComplete, nil)
                        if target then
                            qEntry.target = target
                            qEntry.dist = target.dist or 999999
                            if target.zoneName and target.zoneName ~= "" then
                                qEntry.zoneName = target.zoneName
                            end
                            qEntry.finisherName = target.targetName
                        else
                            qEntry.dist = 999999
                        end
                    else
                        qEntry.dist = 999999
                    end
                    table.insert(qList, qEntry)
                end
                table.sort(qList, function(a, b)
                    if a.dist ~= b.dist then return a.dist < b.dist end
                    if a.isShared ~= b.isShared then return a.isShared end
                    if a.isComplete ~= b.isComplete then return a.isComplete end
                    return a.title < b.title
                end)

                table.insert(members, {
                    unit = unit,
                    name = displayName,
                    level = lv,
                    classHex = classHex,
                    online = online,
                    quests = qList,
                })
            end
        end
    end

    return members
end

function PartyQuests.GetMembers()
    return BuildPartyQuestSnapshot()
end

function PartyQuests.ForceRescan()
    ScanNearbyUnitsForPartyQuests()
    ProbeZonePartyQuests(true)
    PartyQuests.Refresh()
end

function PartyQuests.PinQuestEntry(q, memberName)
    if not q then return false end
    if q.questId and ns.QuestData.GetQuestById(q.questId) then
        if ns.QuestData.GetPinnedQuestId() == q.questId then
            ns.QuestData.ClearPin()
            ns.Print("Unpinned quest from Compass & Map.")
        else
            ns.QuestData.PinQuest(q.questId)
            ns.Print("Pinned shared quest to Compass & Map: |cff4fd1ff" .. ns.SafeString(q.title, "") .. "|r")
        end
        return true
    end

    local curWp = ns.QuestData.GetPinnedWaypoint()
    if curWp and curWp.isParty and ((q.questId and curWp.questId == q.questId) or (curWp.title and q.title and string.find(curWp.title, q.title, 1, true))) then
        ns.QuestData.ClearPin()
        ns.Print("Unpinned party quest from Compass & Map.")
        return true
    end

    if (not q.questId or q.questId <= 0) and q.title and ns.QuestData.FindQuestIdByTitle then
        q.questId = ns.QuestData.FindQuestIdByTitle(q.title)
    end
    local target = q.target
    if (not target or not target.uiMapId) and q.questId and q.questId > 0 then
        target = ns.QuestData.ResolveQuestLocation(q.questId, q.isComplete, nil)
        q.target = target
    end

    if target and target.uiMapId and target.x and target.y then
        ns.QuestData.PinWaypoint({
            uiMapId = target.uiMapId,
            x = target.x,
            y = target.y,
            title = (memberName and (memberName .. ": ") or "") .. ns.SafeString(q.title, "Party Quest"),
            subtext = q.isComplete
                and ("Turn in: " .. ns.SafeString(q.finisherName or target.targetName, "Quest Giver"))
                or ((q.objectiveLines and q.objectiveLines[1] and q.objectiveLines[1].text) or "Party Objective"),
            kind = q.isComplete and "TURNIN" or "OBJECTIVE",
            questId = q.questId,
            zoneName = q.zoneName or target.zoneName,
            isParty = true,
        })
        ns.Print("Pinned party quest to Compass, Map & Minimap: |cffb49bff" .. ns.SafeString(q.title, "") .. "|r")
        return true
    elseif q.seenPos and q.seenPos.uiMapId and q.seenPos.x and q.seenPos.y then
        ns.QuestData.PinWaypoint({
            uiMapId = q.seenPos.uiMapId,
            x = q.seenPos.x,
            y = q.seenPos.y,
            title = (memberName and (memberName .. ": ") or "") .. ns.SafeString(q.title, "Party Quest"),
            subtext = (q.objectiveLines and q.objectiveLines[1] and q.objectiveLines[1].text) or "Mob Sighting",
            kind = "OBJECTIVE",
            questId = q.questId,
            zoneName = q.seenPos.zoneName,
            isParty = true,
        })
        ns.Print("Pinned last seen mob area for |cffb49bff" .. ns.SafeString(q.title, "") .. "|r!")
        return true
    elseif memberName and C_Map and type(C_Map.GetBestMapForUnit) == "function" and type(C_Map.GetPlayerMapPosition) == "function" then
        local memberUnit = nil
        local wantClean = string.lower(StripRealm(string.gsub(tostring(memberName), "%s*%(%*%)$", "")))
        local wantFull = string.lower(string.gsub(tostring(memberName), "%s*%(%*%)$", ""))
        for i = 1, 4 do
            local u = "party" .. i
            if type(UnitExists) == "function" and UnitExists(u) then
                local disp = string.lower(string.gsub(GetPartyDisplayName(u), "%s*%(%*%)$", ""))
                local syncK = string.lower(NormalizeUnitSyncKey(u))
                local shortU = string.lower(StripRealm(disp))
                if (wantFull ~= "" and (disp == wantFull or syncK == wantFull))
                    or (wantClean ~= "" and shortU == wantClean) then
                    memberUnit = u
                    break
                end
            end
        end
        if memberUnit then
            local okM, uMap = pcall(C_Map.GetBestMapForUnit, memberUnit)
            uMap = okM and ns.SafeNumber(uMap, nil) or nil
            if uMap and uMap > 0 then
                local okP, pos = pcall(C_Map.GetPlayerMapPosition, uMap, memberUnit)
                if okP and pos and not ns.IsSecret(pos) then
                    local ux, uy
                    if type(pos.GetXY) == "function" then
                        ux, uy = pos:GetXY()
                    else
                        ux, uy = pos.x, pos.y
                    end
                    ux = ns.SafeNumber(ux, nil); uy = ns.SafeNumber(uy, nil)
                    if ux and uy and ux > 0 and uy > 0 then
                        ns.QuestData.PinWaypoint({
                            uiMapId = uMap,
                            x = ux,
                            y = uy,
                            title = (memberName and (memberName .. ": ") or "") .. ns.SafeString(q.title, "Party Quest"),
                            subtext = "Party member's current location",
                            kind = "OBJECTIVE",
                            questId = q.questId,
                            zoneName = q.zoneName,
                            isParty = true,
                        })
                        ns.Print("Pinned party member |cffb49bff" .. tostring(memberName or "ally") .. "'s|r current location for GPS navigation!")
                        return true
                    end
                end
            end
        end
    end

    if not (ns.QuestData and ns.QuestData.IsQuestieReady()) then
        ns.Print("|cffffcc00QuestieDB is currently disabled!|r Use |cff00ff96Enable QuestieDB|r in Settings or type |cff00ff96/qpad enabledb|r.")
    else
        ns.Print("|cffffcc00No spawn coordinates found in DB for " .. ns.SafeString(q.title, "this quest") .. ".|r")
    end
    return false
end

--------------------------------------------------------------------------------
-- Separate Borderless Floating Party Quests HUD Frame
--------------------------------------------------------------------------------
local function CreateRow(parent)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetWidth(256)
    btn:SetHeight(18)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(0.31, 0.82, 1.0, 0.12)

    local stripe = btn:CreateTexture(nil, "ARTWORK")
    stripe:SetSize(2, 14)
    stripe:SetPoint("LEFT", btn, "LEFT", 2, 0)
    stripe:Hide()
    btn.stripe = stripe

    local rightFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rightFS:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    rightFS:SetWidth(58)
    rightFS:SetJustifyH("RIGHT")
    ns.ClampFontString(rightFS, true)
    btn.rightFS = rightFS

    local leftFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    leftFS:SetPoint("LEFT", btn, "LEFT", 7, 0)
    leftFS:SetPoint("RIGHT", rightFS, "LEFT", -4, 0)
    leftFS:SetJustifyH("LEFT")
    ns.ClampFontString(leftFS, true)
    btn.leftFS = leftFS

    btn:SetScript("OnClick", function(self, button)
        if self.toggleMember then
            ns.PlayClickSound(true)
            expandedMembers[self.toggleMember] = not expandedMembers[self.toggleMember]
            PartyQuests.Refresh()
            return
        end
        local q = self.questEntry
        if not q then return end
        ns.PlayClickSound(true)
        if button == "RightButton" then
            if q.questId then
                ns.QuestData.ShareQuest(q.questId)
            end
            return
        end
        -- Left-Click: Pin/Unpin to Compass + World Map + Minimap! Works for BOTH shared quests AND party-only quests!
        if q.questId and ns.QuestData.GetQuestById(q.questId) then
            if ns.QuestData.GetPinnedQuestId() == q.questId then
                ns.QuestData.ClearPin()
                ns.Print("Unpinned quest from Compass & Map.")
            else
                ns.QuestData.PinQuest(q.questId)
                ns.Print("Pinned shared quest to Compass & Map: |cff4fd1ff" .. ns.SafeString(q.title, "") .. "|r")
            end
            return
        end

        -- Party-only quest: toggle off if already pinned
        local curWp = ns.QuestData.GetPinnedWaypoint()
        local hasTitleMatch = (type(q.title) == "string" and q.title ~= "" and type(curWp and curWp.title) == "string" and string.find(curWp.title, q.title, 1, true))
        if curWp and curWp.isParty and ((q.questId and curWp.questId == q.questId) or hasTitleMatch) then
            ns.QuestData.ClearPin()
            ns.Print("Unpinned party quest from Compass & Map.")
            return
        end

        -- Resolve questId by title + coordinates live on click if not yet cached!
        if (not q.questId or q.questId <= 0) and q.title and ns.QuestData.FindQuestIdByTitle then
            q.questId = ns.QuestData.FindQuestIdByTitle(q.title)
        end
        local target = q.target
        if (not target or not target.uiMapId) and q.questId and q.questId > 0 then
            target = ns.QuestData.ResolveQuestLocation(q.questId, q.isComplete, nil)
            q.target = target
        end

        if target and target.uiMapId and target.x and target.y then
            ns.QuestData.PinWaypoint({
                uiMapId = target.uiMapId,
                x = target.x,
                y = target.y,
                title = (self.memberName and (self.memberName .. ": ") or "") .. ns.SafeString(q.title, "Party Quest"),
                subtext = q.isComplete
                    and ("Turn in: " .. ns.SafeString(q.finisherName or target.targetName, "Quest Giver"))
                    or ((q.objectiveLines and q.objectiveLines[1] and q.objectiveLines[1].text) or "Party Objective"),
                kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                questId = q.questId,
                zoneName = q.zoneName or target.zoneName,
                isParty = true,
            })
            ns.Print("Pinned party quest to Compass, Map & Minimap: |cffb49bff" .. ns.SafeString(q.title, "") .. "|r")
        elseif q.seenPos and q.seenPos.uiMapId and q.seenPos.x and q.seenPos.y then
            ns.QuestData.PinWaypoint({
                uiMapId = q.seenPos.uiMapId,
                x = q.seenPos.x,
                y = q.seenPos.y,
                title = (self.memberName and (self.memberName .. ": ") or "") .. ns.SafeString(q.title, "Party Quest"),
                subtext = (q.objectiveLines and q.objectiveLines[1] and q.objectiveLines[1].text) or "Mob Sighting",
                kind = "OBJECTIVE",
                questId = q.questId,
                zoneName = q.seenPos.zoneName,
                isParty = true,
            })
            ns.Print("Pinned last seen mob area for |cffb49bff" .. ns.SafeString(q.title, "") .. "|r! (Type |cff4fd1ff/qpad enabledb|r to enable QuestieDB for ALL exact mob spawns & borders!)")
        else
            if not (ns.QuestData and ns.QuestData.IsQuestieReady()) then
                ns.Print("|cffffcc00QuestieDB is currently disabled!|r Type |cff00ff96/qpad enabledb|r to enable the QuestieDB spawn database (keeps Questie off) and reload.")
            else
                ns.Print("|cffffcc00No spawn coordinates found in DB for " .. ns.SafeString(q.title, "this quest") .. ".|r")
            end
        end
    end)

    btn:SetScript("OnEnter", function(self)
        if hoverBorder then hoverBorder:Show() end
        if self.toggleMember then
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:AddLine(expandedMembers[self.toggleMember] and "Collapse Party Quest List" or "Show All Quests for " .. self.toggleMember, 0.70, 0.60, 1.0)
                if ns.IsGamepadActive() then
                    local pad = ns.GetPadIcons(18)
                    GameTooltip:AddLine(pad.A .. " Toggle list   " .. pad.UP .. pad.DOWN .. " Scroll (in Focus)", 0.85, 0.85, 0.85, true)
                else
                    GameTooltip:AddLine("Click to toggle, or use Mouse Wheel anywhere on this box to scroll!", 0.85, 0.85, 0.85, true)
                end
                GameTooltip:Show()
            end
            return
        end
        local q = self.questEntry
        if not GameTooltip or not q then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local lvPrefix = (q.level and q.level > 0) and string.format("[%d] ", q.level) or ""
        local intel = (q.questId and q.questId > 0 and ns.QuestData and ns.QuestData.GetQuestIntel) and ns.QuestData.GetQuestIntel(q.questId) or nil
        local xpTag = (intel and intel.xp and intel.xp > 0) and (" |cff00ff96(+" .. ns.QuestData.FormatXP(intel.xp) .. ")|r") or ""
        GameTooltip:AddLine(lvPrefix .. ns.SafeString(q.title, "Quest") .. xpTag, 0.31, 0.82, 1.0)
        if q.zoneName and q.zoneName ~= "" then
            local distNote = (q.dist and q.dist < 900000) and ("  (" .. ns.FormatYards(q.dist) .. ")") or ""
            GameTooltip:AddLine(q.zoneName .. distNote, 0.65, 0.72, 0.80)
        end
        if ns.QuestData and ns.QuestData.GetLocationContext and ns.QuestData.FormatLocationTooltipLine then
            local pLoc = ns.QuestData.GetLocationContext({
                questId = q.questId,
                kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                uiMapId = q.target and q.target.uiMapId,
                x = q.target and q.target.x,
                y = q.target and q.target.y,
            }) or (intel and intel.loc)
            local locLine = ns.QuestData.FormatLocationTooltipLine(pLoc)
            if locLine then
                GameTooltip:AddLine(locLine, 0.90, 0.90, 0.95, true)
            end
        end
        if self.memberName then
            GameTooltip:AddLine("Party Member: |cffffffff" .. self.memberName .. "|r  (" .. ns.SafeString(q.progressText, "") .. ")", 0.85, 0.85, 0.95)
        end
        if q.isComplete then
            local fin = (q.finisherName and q.finisherName ~= "" and q.finisherName) or (intel and intel.finisherName) or "Quest Giver"
            GameTooltip:AddLine("  |cff00ff96? Ready to Turn In: " .. ns.SafeString(fin, "Quest Giver") .. "|r", 0, 1, 0.6)
        elseif type(q.objectiveLines) == "table" and #q.objectiveLines > 0 then
            for i = 1, #q.objectiveLines do
                local ol = q.objectiveLines[i]
                local c = ol.done and "|cff00ff96" or "|cffffffff"
                GameTooltip:AddLine("  " .. c .. "- " .. ol.text .. "|r", 1, 1, 1, true)
            end
        end
        -- Show exact QuestieDB drop rates for party member's quest items too!
        if intel and not q.isComplete and intel.itemDrops and #intel.itemDrops > 0 then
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
        if q.description and q.description ~= "" then
            GameTooltip:AddLine(" ", 1, 1, 1)
            GameTooltip:AddLine(ns.Truncate(q.description, 180), 0.78, 0.82, 0.88, true)
        end
        GameTooltip:AddLine(" ", 1, 1, 1)
        local isPad = ns.IsGamepadActive()
        local pad = isPad and ns.GetPadIcons(18) or nil
        if q.questId and ns.QuestData.GetQuestById(q.questId) then
            GameTooltip:AddLine("|cff00ff96Shared Quest — You also have this!|r", 0, 1, 0.6)
            if isPad then
                GameTooltip:AddLine(pad.A .. " |cff4fd1ffPin / Unpin to Compass|r", 0.85, 0.85, 0.85)
                if PartyQuests.IsFocused() then
                    GameTooltip:AddLine(pad.X .. " |cffffd448Share with Party|r   " .. pad.Y .. " |cff00ff96Party Hub|r", 0.85, 0.85, 0.85)
                else
                    local curBtns = ns.GetCursorClickIcons and ns.GetCursorClickIcons(18)
                    local shareIcon = (curBtns and curBtns.hasCursorRight and curBtns.right) or pad.X
                    GameTooltip:AddLine(shareIcon .. " |cffffd448Share with Party|r", 0.85, 0.85, 0.85)
                end
            else
                GameTooltip:AddLine("|cff4fd1ffLeft-Click:|r Pin / Unpin to Compass", 0.85, 0.85, 0.85)
                GameTooltip:AddLine("|cffffd448Right-Click:|r Share with Party", 0.85, 0.85, 0.85)
            end
        elseif q.target and q.target.uiMapId then
            if isPad then
                GameTooltip:AddLine(pad.A .. " |cff4fd1ffPin Party Member's Quest to Compass|r", 0.85, 0.85, 0.85)
            else
                GameTooltip:AddLine("|cff4fd1ffLeft-Click:|r Pin Party Member's Quest to Compass", 0.85, 0.85, 0.85)
            end
        else
            GameTooltip:AddLine("|cff8899aaNot in your quest log|r", 0.7, 0.75, 0.8)
        end
        GameTooltip:Show()
        if ns.PreviewCard and ns.PreviewCard.ShowForQuest and q.questId and q.questId > 0 then
            ns.PreviewCard.ShowForQuest(GameTooltip, q.questId, { isComplete = q.isComplete })
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        if hoverBorder and frame and not frame:IsMouseOver() then
            hoverBorder:Hide()
        end
    end)

    btn:Hide()
    return btn
end

local function CreatePartyFrame()
    if frame then return frame end

    local f = CreateFrame("Frame", "QuestPadPartyQuestsFrame", UIParent, "BackdropTemplate")
    f:SetSize(268, 60)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetScript("OnDragStart", function(self)
        if ns.db and ns.db.party and not ns.db.party.locked then
            -- Detach from tracker anchor when user drags it manually
            if ns.db.party.snapUnderTracker then
                ns.db.party.snapUnderTracker = false
            end
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not (ns.db and ns.db.party) then return end

        -- Magnetic Snap: if dropped close below QuestPadTrackerFrame, auto-snap cleanly underneath it!
        local trackerFrame = ns.Tracker and ns.Tracker.GetFrame and ns.Tracker.GetFrame() or _G["QuestPadTrackerFrame"]
        if trackerFrame and trackerFrame:IsShown() then
            local tLeft, tBot, tRight = trackerFrame:GetLeft(), trackerFrame:GetBottom(), trackerFrame:GetRight()
            local pLeft, pTop, pRight = self:GetLeft(), self:GetTop(), self:GetRight()
            if tLeft and tBot and tRight and pLeft and pTop and pRight then
                local tCx = (tLeft + tRight) * 0.5
                local pCx = (pLeft + pRight) * 0.5
                if math.abs(pCx - tCx) <= 75 and math.abs(pTop - tBot) <= 55 then
                    ns.db.party.snapUnderTracker = true
                    PartyQuests.UpdatePosition()
                    if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
                    ns.Print("Party Quests snapped cleanly under your Quest Tracker!")
                    return
                end
            end
        end

        local pt, _, relPt, x, y = self:GetPoint()
        ns.db.party.point = ns.SafePoint(pt, "TOPLEFT")
        ns.db.party.relPoint = ns.SafePoint(relPt, ns.db.party.point)
        ns.db.party.x = math.floor(ns.SafeNumber(x, 0) + 0.5)
        ns.db.party.y = math.floor(ns.SafeNumber(y, 0) + 0.5)
        if snapBtn then snapBtn.UpdateLabel() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            ns.PlayClickSound(true)
            if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(2) end
        end
    end)

    local stripe = f:CreateTexture(nil, "ARTWORK")
    stripe:SetSize(2, 60)
    stripe:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    stripe:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    stripe:SetColorTexture(0.62, 0.48, 1.0, 0.90)

    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -4)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -4)
    hdr:SetHeight(20)

    collapseBtn = CreateFrame("Button", nil, hdr)
    collapseBtn:SetSize(20, 18)
    collapseBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
    local cBg = collapseBtn:CreateTexture(nil, "BACKGROUND")
    cBg:SetAllPoints(collapseBtn)
    cBg:SetColorTexture(0.16, 0.14, 0.28, 0.88)
    local cFS = collapseBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cFS:SetPoint("CENTER", collapseBtn, "CENTER", 0, 0)
    cFS:SetText("-")
    collapseBtn.fs = cFS
    collapseBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.db and ns.db.party then
            ns.db.party.collapsed = not ns.db.party.collapsed
            PartyQuests.Refresh()
        end
    end)

    -- Quick 1-click Snap/Free button right in the header!
    snapBtn = CreateFrame("Button", nil, hdr)
    snapBtn:SetSize(42, 18)
    snapBtn:SetPoint("RIGHT", collapseBtn, "LEFT", -4, 0)
    local sBg = snapBtn:CreateTexture(nil, "BACKGROUND")
    sBg:SetAllPoints(snapBtn)
    sBg:SetColorTexture(0.16, 0.14, 0.28, 0.88)
    local sFS = snapBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sFS:SetPoint("LEFT", snapBtn, "LEFT", 2, 0)
    sFS:SetPoint("RIGHT", snapBtn, "RIGHT", -2, 0)
    sFS:SetJustifyH("CENTER")
    ns.ClampFontString(sFS, true)
    snapBtn.fs = sFS
    snapBtn.UpdateLabel = function()
        local snapped = ns.db and ns.db.party and ns.db.party.snapUnderTracker
        sFS:SetText(snapped and "|cff00ff96Snap|r" or "|cff8899aaFree|r")
    end
    snapBtn:SetScript("OnClick", function()
        ns.PlayClickSound(true)
        if ns.db and ns.db.party then
            ns.db.party.snapUnderTracker = not ns.db.party.snapUnderTracker
            PartyQuests.UpdatePosition()
            if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        end
    end)
    snapBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local snapped = ns.db and ns.db.party and ns.db.party.snapUnderTracker
        GameTooltip:AddLine(snapped and "Snapped Under Quest Tracker" or "Free-Floating Position", 0.70, 0.60, 1.0)
        GameTooltip:AddLine("Click to toggle docking underneath QuestPad's Tracker (or drag near it to snap).", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    snapBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    headerTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    headerTitle:SetPoint("LEFT", hdr, "LEFT", 0, 0)
    headerTitle:SetPoint("RIGHT", snapBtn, "LEFT", -6, 0)
    headerTitle:SetJustifyH("LEFT")
    ns.ClampFontString(headerTitle, true)

    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -26)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -26)
    div:SetColorTexture(0.62, 0.48, 1.0, 0.35)
    f.div = div

    -- Subtle hover highlight ring so user knows the box is focused & ready to scroll
    hoverBorder = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hoverBorder:SetPoint("TOPLEFT", f, "TOPLEFT", -1, 1)
    hoverBorder:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
    hoverBorder:SetBackdrop({
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    hoverBorder:SetBackdropBorderColor(0.62, 0.48, 1.0, 0.85)
    hoverBorder:Hide()

    -- Scrollable content viewport for smooth mouse-wheel scrolling!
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
    scrollHintFS:SetTextColor(0.62, 0.54, 0.90, 0.90)
    ns.ClampFontString(scrollHintFS, true)
    scrollHintFS:Hide()

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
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
        rows[i] = CreateRow(scrollChild)
    end

    -- Gamepad HUD Focus Mode for Party Quests box (L1/R1 switches cleanly between Tracker & Party Quests!)
    local pqFocusHighlight = scrollChild:CreateTexture(nil, "BACKGROUND", nil, 3)
    pqFocusHighlight:SetColorTexture(0.76, 0.52, 1.0, 0.28)
    pqFocusHighlight:Hide()

    local pqFocused = false
    local pqFocusIdx = 1
    local pqSelectable = {}

    local function RebuildSelectableRows()
        pqSelectable = {}
        local seenQ = {}
        for i = 1, MAX_ROW_POOL do
            local r = rows[i]
            if r and r:IsShown() then
                if r.toggleMember then
                    table.insert(pqSelectable, r)
                elseif r.questEntry then
                    local key = tostring(r.memberName or "") .. ":" .. tostring(r.questEntry.questId or r.questEntry.title)
                    if not seenQ[key] then
                        seenQ[key] = true
                        table.insert(pqSelectable, r)
                    end
                end
            end
        end
    end

    local function UpdatePQFocusVisuals()
        RebuildSelectableRows()
        if not pqFocused then
            pqFocusHighlight:Hide()
            if hoverBorder and frame and not frame:IsMouseOver() then
                hoverBorder:SetBackdropBorderColor(0.62, 0.48, 1.0, 0.85)
                hoverBorder:Hide()
            end
            return
        end
        if hoverBorder then
            hoverBorder:SetBackdropBorderColor(0.0, 1.0, 0.59, 1.0)
            hoverBorder:Show()
        end
        if #pqSelectable == 0 then
            pqFocusHighlight:Hide()
            return
        end
        pqFocusIdx = ns.Clamp(pqFocusIdx, 1, #pqSelectable)
        local targetRow = pqSelectable[pqFocusIdx]
        pqFocusHighlight:ClearAllPoints()
        pqFocusHighlight:SetAllPoints(targetRow)
        pqFocusHighlight:Show()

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

        local onEnter = targetRow:GetScript("OnEnter")
        if onEnter then pcall(onEnter, targetRow) end
    end

    f._updateFocusVisuals = UpdatePQFocusVisuals
    f._isFocused = function() return pqFocused end
    f._canFocus = function()
        if not frame or not frame:IsShown() then return false end
        if ns.db and ns.db.party and ns.db.party.collapsed then return false end
        RebuildSelectableRows()
        return true
    end
    f._hasSelectable = function()
        RebuildSelectableRows()
        return #pqSelectable > 0
    end
    local pqFocusedAt = 0
    f._setFocus = function(active)
        if active and (ns.InCombat() or not f._canFocus()) then active = false end
        pqFocused = active and true or false
        if pqFocused and ns.Tracker and ns.Tracker.IsFocused and ns.Tracker.IsFocused() then
            ns.Tracker.SetFocus(false)
        end
        ns.SetGamepadCapture(frame, pqFocused)
        if pqFocused then
            pqFocusedAt = GetTime and GetTime() or 0
            pqFocusIdx = ns.Clamp(pqFocusIdx, 1, math.max(1, #pqSelectable))
            ns.PlayClickSound(true)
        else
            if GameTooltip then GameTooltip:Hide() end
            if ns.PreviewCard and ns.PreviewCard.Hide then ns.PreviewCard.Hide() end
        end
        PartyQuests.Refresh()
        UpdatePQFocusVisuals()
    end

    ns.AttachGamepadButtonHandler(f, function(self, button)
        if ns.InCombat() then return end
        if not pqFocused or not self:IsShown() then
            ns.SetGamepadCapture(self, false)
            if self.SetPropagateKeyboardInput and not ns.InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, true)
            end
            return
        end
        -- Ignore opening chord buttons (L1/R1/Cross) for 0.22s so entering focus doesn't accidentally pin row 1!
        if ((GetTime and GetTime() or 0) - pqFocusedAt) < 0.22 then
            if self.SetPropagateKeyboardInput and not ns.InCombat() then
                pcall(self.SetPropagateKeyboardInput, self, false)
            end
            return
        end
        RebuildSelectableRows()
        local handled = true
        if button == "PADDUP" then
            if #pqSelectable > 0 then
                pqFocusIdx = (pqFocusIdx > 1) and (pqFocusIdx - 1) or #pqSelectable
                ns.PlayClickSound(true)
                UpdatePQFocusVisuals()
            end
        elseif button == "PADDDOWN" then
            if #pqSelectable > 0 then
                pqFocusIdx = (pqFocusIdx < #pqSelectable) and (pqFocusIdx + 1) or 1
                ns.PlayClickSound(true)
                UpdatePQFocusVisuals()
            end
        elseif button == "PAD1" then
            local targetRow = pqSelectable[pqFocusIdx]
            if targetRow then
                local onClick = targetRow:GetScript("OnClick")
                if onClick then onClick(targetRow, "LeftButton") end
                PartyQuests.Refresh()
                UpdatePQFocusVisuals()
            end
        elseif button == "PAD2" then
            ns.PlayClickSound(false)
            f._setFocus(false)
        elseif button == "PADLSHOULDER" or button == "PADRSHOULDER" or button == "PADDLEFT" or button == "PADDRIGHT" then
            if ns.Tracker and ns.Tracker.SetFocus then
                ns.PlayClickSound(true)
                f._setFocus(false)
                ns.Tracker.SetFocus(true)
            end
        elseif button == "PAD3" then
            local targetRow = pqSelectable[pqFocusIdx]
            if targetRow then
                local onClick = targetRow:GetScript("OnClick")
                if onClick then onClick(targetRow, "RightButton") end
            end
        elseif button == "PAD4" then
            ns.PlayClickSound(true)
            f._setFocus(false)
            if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(2) end
        else
            handled = false
        end
        if self.SetPropagateKeyboardInput and not ns.InCombat() then
            pcall(self.SetPropagateKeyboardInput, self, not handled)
        end
    end)

    f:SetScript("OnHide", function()
        if pqFocused then f._setFocus(false) end
    end)

    local padPollElapsed = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        local dt = elapsed or 0
        tickerElapsed = tickerElapsed + dt
        if tickerElapsed >= 2.5 then
            tickerElapsed = 0
            ScanNearbyUnitsForPartyQuests()
            ProbeZonePartyQuests(false)
            PartyQuests.Refresh()
        end

        -- Throttle SmartNavigation auto-scroll + physical chord check to 16 Hz (gamepad-only — zero M&K overhead!)
        if not ns.IsGamepadActive() then return end
        padPollElapsed = padPollElapsed + dt
        if padPollElapsed < 0.06 then return end
        padPollElapsed = 0

        -- Auto-scroll if Blizzard's native SmartNavigation cursor lands on a Party Quests row!
        if not pqFocused and SmartNavigation and type(SmartNavigation.GetCurrentButton) == "function" and scrollFrame then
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

        -- Zero-setup physical chord fallback: L1 + R1 + Cross/A (PAD1) focuses Party Quests (skipped if QPAD_PARTY is mapped on ShortcutsBar!)
        if not ns.InCombat() and ns.IsControllerButtonDown
            and not (ns.QuestItemHelper and ns.QuestItemHelper.IsPartyMacroOnShortcutsBar and ns.QuestItemHelper.IsPartyMacroOnShortcutsBar()) then
            local otherOpen = (WorldMapFrame and WorldMapFrame:IsShown())
                or (GameMenuFrame and GameMenuFrame:IsShown())
                or (_G["QuestPadHubFrame"] and _G["QuestPadHubFrame"]:IsShown())
                or (_G["QuestPadDungeonMapFrame"] and _G["QuestPadDungeonMapFrame"]:IsShown())
            if not otherOpen then
                local l1 = ns.IsControllerButtonDown("PADLSHOULDER")
                local r1 = ns.IsControllerButtonDown("PADRSHOULDER")
                local xBtn = ns.IsControllerButtonDown("PAD1")
                if l1 and r1 and xBtn then
                    if not f._partyChordLocked then
                        f._partyChordLocked = true
                        if GamepadHudMode and not ns.InCombat()
                            and not (GamepadHudMode.IsForbidden and GamepadHudMode:IsForbidden())
                            and not (GamepadHudMode.IsProtected and GamepadHudMode:IsProtected())
                            and type(GamepadHudMode.IsShown) == "function" and GamepadHudMode:IsShown()
                            and type(GamepadHudMode.Hide) == "function" then
                            pcall(GamepadHudMode.Hide, GamepadHudMode)
                        end
                        PartyQuests.ToggleFocus(true)
                    end
                else
                    f._partyChordLocked = false
                end
            end
        end
    end)

    f:Hide()
    frame = f
    return f
end

local function GetPartyShortcutLabel(iconSize)
    local sz = iconSize or 18
    if type(GetBindingKey) == "function" then
        local ok, k1, k2 = pcall(GetBindingKey, "QUESTPAD_FOCUS_PARTY")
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
    return pad.LB .. "+" .. pad.RB .. "+" .. pad.A
end

function PartyQuests.CanFocus()
    return frame and frame._canFocus and frame._canFocus() or false
end

function PartyQuests.IsFocused()
    return frame and frame._isFocused and frame._isFocused() or false
end

function PartyQuests.SetFocus(active)
    if frame and frame._setFocus then
        frame._setFocus(active)
    end
end

function PartyQuests.ToggleFocus(fromShortcut)
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before focusing Party Quests.|r")
        return
    end
    if PartyQuests.IsFocused() then
        PartyQuests.SetFocus(false)
        return
    end
    if ns.db and ns.db.party and ns.db.party.collapsed then
        ns.db.party.collapsed = false
    end
    ScanNearbyUnitsForPartyQuests()
    ProbeZonePartyQuests(true)
    PartyQuests.Refresh()
    if PartyQuests.CanFocus() then
        PartyQuests.SetFocus(true)
    elseif fromShortcut then
        ns.Print("|cffb49bffParty Quests:|r Join a party to focus teammates' quests.")
    elseif ns.Tracker and ns.Tracker.IsFocused and ns.Tracker.IsFocused() then
        ns.Tracker.SetFocus(false)
    end
end

function PartyQuests.Refresh()
    if not frame or not (ns.db and ns.db.party) then return end
    local cfg = ns.db.party
    if not cfg.enabled then
        frame:Hide()
        return
    end

    local members = BuildPartyQuestSnapshot()
    if #members == 0 then
        frame:Hide()
        return
    end

    headerTitle:SetText(string.format("|cffb49bffParty Quests|r |cff8899aa(%d in group)|r", #members))
    collapseBtn.fs:SetText(cfg.collapsed and "+" or "-")

    if cfg.collapsed then
        frame.div:Hide()
        if scrollFrame then scrollFrame:Hide() end
        if scrollHintFS then scrollHintFS:Hide() end
        frame:SetHeight(28)
        frame:Show()
        return
    end

    frame.div:Show()
    if scrollFrame then scrollFrame:Show() end
    local rowIdx = 0
    local yOff = -2
    local maxPerMember = math.max(1, ns.SafeNumber(cfg.maxPerMember, 4))

    local pinnedId = ns.QuestData and ns.QuestData.GetPinnedQuestId() or nil
    local pinnedWp = ns.QuestData and ns.QuestData.GetPinnedWaypoint() or nil

    local function PushRow(leftText, rightText, questEntry, memberName, isHeader, stripeColor, toggleMember)
        if rowIdx >= MAX_ROW_POOL then return end
        rowIdx = rowIdx + 1
        local r = rows[rowIdx]
        r.questEntry = questEntry
        r.memberName = memberName
        r.toggleMember = toggleMember
        r.leftFS:SetText(leftText)
        r.rightFS:SetText(rightText or "")
        local h = isHeader and 19 or 16
        r:SetHeight(h)
        if stripeColor then
            r.stripe:SetHeight(h - 2)
            r.stripe:SetColorTexture(stripeColor[1], stripeColor[2], stripeColor[3], stripeColor[4] or 0.9)
            r.stripe:Show()
        else
            r.stripe:Hide()
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, yOff)
        r:Show()
        yOff = yOff - (isHeader and 20 or 16)
    end

    for m = 1, #members do
        local mem = members[m]
        local qCountNote = (#mem.quests > 0) and string.format(" (%d)", #mem.quests) or ""
        local statusTag = mem.online and (mem.level > 0 and ("Lv " .. mem.level) or "") or "|cffff5555Offline|r"
        PushRow(string.format("%s%s|r|cff8899aa%s|r", mem.classHex, mem.name, qCountNote), "|cff778899" .. statusTag .. "|r", nil, nil, true, nil, nil)

        if #mem.quests == 0 then
            PushRow("  |cff667788No synced quests yet|r", "", nil, nil, false, nil, nil)
        else
            local isExpanded = expandedMembers[mem.name] == true
            local limit = isExpanded and #mem.quests or math.min(maxPerMember, #mem.quests)
            for qIdx = 1, limit do
                local q = mem.quests[qIdx]
                local isPinned = (q.questId and pinnedId == q.questId)
                    or (pinnedWp and q.questId and pinnedWp.questId == q.questId)
                local qCol = q.isComplete and "|cff00ff96" or (isPinned and "|cff4fd1ff" or (q.isShared and "|cfff0f4f8" or "|cffd0dce8"))
                local lvStr = (q.level and q.level > 0) and string.format("[%d] ", q.level) or ""
                local prefix = isPinned and "|cff4fd1ff*|r " or (q.isShared and "|cffb49bff+|r " or "")

                local rightBadge
                if q.dist and q.dist < 900000 then
                    rightBadge = (q.isComplete and "|cff00ff96" or "|cff99aabb") .. ns.FormatYards(q.dist) .. "|r"
                elseif q.isComplete then
                    rightBadge = "|cff00ff96Turn In|r"
                else
                    rightBadge = "|cff88ccff" .. ns.SafeString(q.progressText, "") .. "|r"
                end

                local sCol = isPinned and { 0.31, 0.82, 1.0, 0.95 }
                    or (q.isComplete and { 0.0, 1.0, 0.59, 0.85 } or nil)

                PushRow(
                    string.format("%s%s%s%s|r", prefix, qCol, lvStr, q.title),
                    rightBadge,
                    q,
                    mem.name,
                    false,
                    sCol,
                    nil
                )

                if q.isComplete then
                    local fin = ns.SafeString(q.finisherName, "Quest Giver")
                    PushRow(
                        "   |cff00ff96? Turn in: " .. ns.Truncate(fin, 28) .. "|r",
                        "",
                        q,
                        mem.name,
                        false,
                        sCol,
                        nil
                    )
                elseif type(q.objectiveLines) == "table" and #q.objectiveLines > 0 then
                    local shownObj = 0
                    for oIdx = 1, #q.objectiveLines do
                        local ol = q.objectiveLines[oIdx]
                        if ol and ol.text and ol.text ~= "" and shownObj < 2 then
                            local oCol = ol.done and "|cff00ff96" or "|cff9eb4c8"
                            PushRow(
                                "   " .. oCol .. "- " .. ol.text .. "|r",
                                "",
                                q,
                                mem.name,
                                false,
                                sCol,
                                nil
                            )
                            shownObj = shownObj + 1
                        end
                    end
                elseif q.zoneName and q.zoneName ~= "" then
                    PushRow(
                        "   |cff7e8f9e- " .. ns.Truncate(q.zoneName, 28) .. "|r",
                        "",
                        q,
                        mem.name,
                        false,
                        sCol,
                        nil
                    )
                end
            end
            if #mem.quests > maxPerMember then
                if isExpanded then
                    PushRow("   |cffb49bff[Show fewer quests]|r", "", nil, nil, false, nil, mem.name)
                else
                    PushRow(string.format("   |cff4fd1ff+%d more... (Click to expand)|r", #mem.quests - limit), "", nil, nil, false, nil, mem.name)
                end
            end
        end
        yOff = yOff - 3
    end

    for i = rowIdx + 1, MAX_ROW_POOL do
        rows[i].questEntry = nil
        rows[i].memberName = nil
        rows[i].toggleMember = nil
        rows[i]:Hide()
    end

    local contentH = math.max(18, math.abs(yOff) + 4)
    scrollChild:SetHeight(contentH)

    local pqIsFoc = frame and frame._isFocused and frame._isFocused() or false
    local showPadHint = ns.IsGamepadActive()
    local footerPad = (pqIsFoc or showPadHint) and 52 or 44
    local needsScroll = contentH > (MAX_BOX_HEIGHT - footerPad)
    local frameH = math.min(MAX_BOX_HEIGHT, contentH + ((pqIsFoc or showPadHint) and 52 or (needsScroll and 46 or 34)))
    frame:SetHeight(frameH)

    if pqIsFoc then
        local pad = ns.GetPadIcons(16)
        local hasSel = frame and frame._hasSelectable and frame._hasSelectable() or false
        scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 24)
        if hasSel then
            scrollHintFS:SetText(string.format("%s%s Scroll  %s Pin  %s%s Quests  %s Exit", pad.UP, pad.DOWN, pad.A, pad.LB, pad.RB, pad.B))
        else
            scrollHintFS:SetText(string.format("%s%s Quests  %s Party Hub  %s Exit", pad.LB, pad.RB, pad.Y, pad.B))
        end
        scrollHintFS:Show()
    elseif showPadHint then
        local sc = GetPartyShortcutLabel(18)
        scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 24)
        if needsScroll then
            scrollHintFS:SetText(string.format("|cffb49bff%s|r Focus  |cff667788(more quests)|r", sc))
        else
            scrollHintFS:SetText(string.format("|cffb49bff%s|r Focus Party", sc))
        end
        scrollHintFS:Show()
    elseif needsScroll then
        scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 18)
        scrollHintFS:SetText("Scroll Mouse Wheel for more")
        scrollHintFS:Show()
    else
        scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
        scrollFrame:SetVerticalScroll(0)
        scrollHintFS:Hide()
    end

    frame:Show()
    if pqIsFoc and frame._updateFocusVisuals then
        frame._updateFocusVisuals()
    end
end

function PartyQuests.UpdatePosition()
    if not frame or not (ns.db and ns.db.party) then return end
    local cfg = ns.db.party
    frame:ClearAllPoints()
    if cfg.snapUnderTracker then
        local trackerFrame = (ns.Tracker and ns.Tracker.GetFrame and ns.Tracker.GetFrame()) or _G["QuestPadTrackerFrame"]
        local tScale = (ns.db.tracker and ns.db.tracker.scale) or 1.0
        frame:SetScale(ns.ClampScale(tScale))
        if trackerFrame and trackerFrame:IsShown() then
            frame:SetPoint("TOPLEFT", trackerFrame, "BOTTOMLEFT", 0, -6)
        else
            local tCfg = ns.db.tracker or {}
            local tPt = ns.SafePoint(tCfg.point, "TOPRIGHT")
            local tRel = ns.SafePoint(tCfg.relPoint, tPt)
            frame:SetPoint(tPt, UIParent, tRel, ns.SafeNumber(tCfg.x, -14), ns.SafeNumber(tCfg.y, -304))
        end
    else
        frame:SetScale(ns.ClampScale(cfg.scale))
        local pPt = ns.SafePoint(cfg.point, "TOPLEFT")
        local pRel = ns.SafePoint(cfg.relPoint, pPt)
        frame:SetPoint(pPt, UIParent, pRel, ns.SafeNumber(cfg.x, 16), ns.SafeNumber(cfg.y, -24))
    end
    if snapBtn and snapBtn.UpdateLabel then
        snapBtn.UpdateLabel()
    end
end

function PartyQuests.ApplySettings()
    if not frame or not (ns.db and ns.db.party) then return end
    local cfg = ns.db.party
    local a = ns.ClampAlpha(cfg.alpha, 0.25)
    local bgA = (a >= 0.99) and 1.0 or math.max(0.86, a)
    ns.ApplyBackdropStyle(frame, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.06, 0.10, bgA, 0.62, 0.48, 1.0, 0.80)
    frame:SetAlpha(a)
    PartyQuests.UpdatePosition()
    ProbeZonePartyQuests(true)
    PartyQuests.Refresh()
end

--------------------------------------------------------------------------------
-- Event Wiring
--------------------------------------------------------------------------------
ns.RegisterCallback("PLAYER_LOGIN", function()
    if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    LoadNativeCache()
    HookUnitTooltips()
    CreatePartyFrame()
    PartyQuests.ApplySettings()
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(2.0, function()
            SendPartyQuestSync(true)
            ScanNearbyUnitsForPartyQuests()
            ProbeZonePartyQuests(true)
            PartyQuests.Refresh()
        end)
        C_Timer.After(5.0, function()
            ScanNearbyUnitsForPartyQuests()
            ProbeZonePartyQuests(true)
            PartyQuests.Refresh()
        end)
    end
end)

ns.RegisterEvent("GROUP_ROSTER_UPDATE", function()
    if not (type(IsInGroup) == "function" and IsInGroup()) then
        syncedByPlayer = {}
        nativeByGuid = {}
        lastQRecvAt = {}
        expandedMembers = {}
        SaveNativeCache()
    else
        -- Prune departed party members from per-member caches
        local activeSyncKeys, activeMemberKeys = {}, {}
        for i = 1, 4 do
            local u = "party" .. i
            if UnitExists(u) then
                local sk = NormalizeUnitSyncKey(u)
                local disp = GetPartyDisplayName(u)
                local sh = StripRealm(disp)
                if sk ~= "" then activeSyncKeys[sk] = true end
                if disp ~= "" then activeSyncKeys[disp] = true; activeMemberKeys["name:" .. disp] = true end
                if sh ~= "" then activeSyncKeys[sh] = true end
                local ug = UnitGUID(u)
                if ug and not ns.IsSecret(ug) then activeMemberKeys[ug] = true end
            end
        end
        for k in pairs(syncedByPlayer) do
            if not activeSyncKeys[k] then syncedByPlayer[k] = nil end
        end
        for k in pairs(lastQRecvAt) do
            if not activeSyncKeys[k] then lastQRecvAt[k] = nil end
        end
        for k in pairs(nativeByGuid) do
            if not activeMemberKeys[k] then nativeByGuid[k] = nil end
        end
        for k in pairs(expandedMembers) do
            if not activeMemberKeys[k] and not activeSyncKeys[k] then expandedMembers[k] = nil end
        end

        SendPartyQuestSync(false)
        local channel = GetPartyAddonChannel()
        local now = GetTime and GetTime() or 0
        if channel and (now - lastReqSentAt) >= 3.0 and C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function" then
            lastReqSentAt = now
            pcall(C_ChatInfo.SendAddonMessage, PREFIX, "REQ", channel)
        end
        ScanNearbyUnitsForPartyQuests()
        ProbeZonePartyQuests(true)
    end
    PartyQuests.Refresh()
end)

ns.RegisterEvent("PLAYER_TARGET_CHANGED", function()
    if ScanUnitForPartyQuests("target") then
        PartyQuests.Refresh()
    end
end)

ns.RegisterEvent("UPDATE_MOUSEOVER_UNIT", function()
    if ScanUnitForPartyQuests("mouseover") then
        PartyQuests.Refresh()
    end
end)

ns.RegisterEvent("NAME_PLATE_UNIT_ADDED", function(unit)
    if type(unit) == "string" and not ns.IsSecret(unit) and ScanUnitForPartyQuests(unit) then
        PartyQuests.Refresh()
    end
end)

ns.RegisterEvent("UNIT_QUEST_LOG_CHANGED", function(unit)
    if type(unit) == "string" and not ns.IsSecret(unit) and string.sub(unit, 1, 5) == "party" then
        ScanNearbyUnitsForPartyQuests()
        ProbeZonePartyQuests(true)
        PartyQuests.Refresh()
    end
end)

ns.RegisterEvent("CHAT_MSG_ADDON", HandleAddonMessage)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    zoneQuestCache = {}
    SendPartyQuestSync(false)
    ScanNearbyUnitsForPartyQuests()
    ProbeZonePartyQuests(true)
    PartyQuests.Refresh()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    PartyQuests.Refresh()
end)

ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
    if PartyQuests.IsFocused() then
        PartyQuests.SetFocus(false)
    end
end)

ns.RegisterEvent("UPDATE_BINDINGS", function()
    PartyQuests.Refresh()
end)

ns.RegisterCallback("GAMEPAD_STATE_CHANGED", function()
    PartyQuests.Refresh()
end)
