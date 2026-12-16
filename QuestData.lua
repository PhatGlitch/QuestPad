local _, ns = ...

local QuestData = {}
ns.QuestData = QuestData

--------------------------------------------------------------------------------
-- Questie Live Bridge (via QuestieLoader:ImportModule("QuestieDB"))
--------------------------------------------------------------------------------
local QuestieDB = nil
local ZoneDB = nil
local usingStandaloneLibDB = false
local questieReady = false
local questieHooked = false

local activeQuestsCache = {}
local activeById = {}
local lastActiveScan = 0

local radarCache = {}
local lastRadarScan = 0
local lastRadarZoneId = nil

-- Lazy per-area index of Questie quest IDs so Nearby Radar never hitches
local starterAreaIndexBuilt = false
local starterAreaIndex = {} -- [areaId] = { qid1, qid2, ... }
local titleToQuestIds = nil

local function DecodeLuaTableString(val)
    if type(val) == "table" then return val end
    if type(val) ~= "string" or val == "" then return {} end
    local loader = loadstring or load
    if type(loader) ~= "function" then return {} end
    local fn = loader(val)
    if type(fn) ~= "function" then return {} end
    if type(setfenv) == "function" then
        pcall(setfenv, fn, {})
    end
    local ok, tbl = pcall(fn)
    return (ok and type(tbl) == "table") and tbl or {}
end

local function BuildStandaloneLibQuestieDBAdapter()
    if type(LibQuestieDB) ~= "table" or not LibQuestieDB.Quest or not LibQuestieDB.Npc then
        return nil, nil
    end

    local qCache, nCache, iCache, oCache = {}, {}, {}, {}
    local qCacheCount = 0
    local QCACHE_MAX = 2500

    local adapterDB = {
        QuestPointers = LibQuestieDB.Quest.GetAllIds(true),
        QueryQuestSingle = LibQuestieDB.Quest.Get,
        QueryNPCSingle = LibQuestieDB.Npc.Get,
        QueryItemSingle = LibQuestieDB.Item.Get,
        QueryObjectSingle = LibQuestieDB.Object.Get,
    }

    -- 53-bit-safe single-bit test (avoids 32-bit bit.band truncation on Forever's Skyborne bits 32/33!)
    local function HasSingleBit(mask, singleBit)
        if type(mask) ~= "number" or type(singleBit) ~= "number" or singleBit <= 0 then
            return false
        end
        return math.floor(mask / singleBit) % 2 == 1
    end

    local RACE_MASK_BY_ID = {
        [1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32, [7] = 64, [8] = 128,
        [9] = 256, [10] = 512, [11] = 1024, [22] = 2097152, [24] = 8388608,
        [25] = 16777216, [26] = 33554432, [95] = 4294967296, [96] = 8589934592,
    }
    local RACE_MASK_BY_FILE = {
        HUMAN = 1, ORC = 2, DWARF = 4, NIGHTELF = 8, SCOURGE = 16, UNDEAD = 16,
        TAUREN = 32, GNOME = 64, TROLL = 128, GOBLIN = 256, BLOODELF = 512,
        DRAENEI = 1024, WORGEN = 2097152, PANDAREN = 8388608,
        SKYBORNEALLIANCE = 4294967296, SKYBORNEHORDE = 8589934592,
    }
    local CLASS_MASK_BY_FILE = {
        WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16,
        DEATHKNIGHT = 32, SHAMAN = 64, MAGE = 128, WARLOCK = 256, MONK = 512, DRUID = 1024,
    }

    -- Lazily resolved player identity (NEVER frozen to nil/0 if called before PLAYER_LOGIN!)
    local cachedFaction, cachedFactionChar, cachedRaceMask, cachedClassMask = nil, nil, nil, nil
    local function GetPlayerIdentity()
        if not cachedFaction and type(UnitFactionGroup) == "function" then
            local okF, f = pcall(UnitFactionGroup, "player")
            if okF and type(f) == "string" and not ns.IsSecret(f) and (f == "Alliance" or f == "Horde") then
                cachedFaction = f
                cachedFactionChar = (f == "Horde") and "H" or "A"
                -- Clear any pre-login NPC/Item friendliness caches built before player faction was known
                nCache = {}
                iCache = {}
            end
        end
        if not cachedRaceMask and type(UnitRace) == "function" then
            local okR, _, raceFile, raceId = pcall(UnitRace, "player")
            if okR then
                raceId = ns.SafeNumber(raceId, 0)
                if raceId > 0 then
                    local enumMap = LibQuestieDB.Enum and LibQuestieDB.Enum.raceMaskById
                    cachedRaceMask = (type(enumMap) == "table" and enumMap[raceId]) or RACE_MASK_BY_ID[raceId]
                end
                if not cachedRaceMask and type(raceFile) == "string" and not ns.IsSecret(raceFile) and raceFile ~= "" then
                    local rf = string.upper(string.gsub(raceFile, "[%s_%-]", ""))
                    cachedRaceMask = RACE_MASK_BY_FILE[rf]
                end
            end
        end
        if not cachedClassMask and type(UnitClass) == "function" then
            local okC, _, classFile, classId = pcall(UnitClass, "player")
            if okC then
                classId = ns.SafeNumber(classId, 0)
                if classId > 0 then
                    cachedClassMask = 2 ^ (classId - 1)
                elseif type(classFile) == "string" and not ns.IsSecret(classFile) and classFile ~= "" then
                    cachedClassMask = CLASS_MASK_BY_FILE[string.upper(classFile)]
                end
            end
        end
        return cachedFaction or "Alliance", cachedFactionChar or "A", cachedRaceMask, cachedClassMask
    end

    -- Inactive / One-Time World Events & Seasonal Realms (never active as permanent Classic/Forever pickups)
    local ALWAYS_INACTIVE_SORTS = {
        [-365] = true,  -- Ahn'Qiraj War Effort
        [-367] = true,  -- AQ War Effort Commendation Signets
        [-368] = true,  -- Scourge Invasion
        [-241] = true,  -- Argent Tournament
        [-641] = true,  -- Nightmare Incursions (SoD)
        [-644] = true,  -- Blackrock Eruption (SoD)
        [-662] = true,  -- Titan Reforged Realm
        [-1000] = true, -- SpecialTemp
    }

    -- Recurring Holiday sorts -> lowercase match pattern against live C_Calendar holiday titles
    local HOLIDAY_SORT_KEYWORDS = {
        [-404] = "winter veil",
        [-402] = "harvest festival",
        [-378] = "children's week",
        [-376] = "love is in the air",
        [-375] = "pilgrim's bounty",
        [-374] = "noblegarden",
        [-370] = "brewfest",
        [-369] = "midsummer",
        [-366] = "lunar festival",
        [-364] = "darkmoon faire",
        [-41]  = "day of the dead",
        [-21]  = "hallow's end",
    }

    -- Children's Week quests tagged under sort -284 (SPECIAL)
    local CHILDRENS_WEEK_IDS = {
        [171] = true, [172] = true, [558] = true, [910] = true, [911] = true,
        [915] = true, [925] = true, [1468] = true, [1479] = true, [1558] = true,
        [1687] = true, [1800] = true, [4822] = true, [5502] = true,
    }

    -- General -22 (Seasonal) quest name -> holiday keyword mapping (so only the currently active holiday shows)
    local SEASONAL_NAME_KEYWORDS = {
        { pat = "winter",      kw = "winter veil" },
        { pat = "smokywood",   kw = "winter veil" },
        { pat = "metzen",      kw = "winter veil" },
        { pat = "greench",     kw = "winter veil" },
        { pat = "gingerbread", kw = "winter veil" },
        { pat = "feast",       kw = "winter veil" },
        { pat = "wickerman",   kw = "hallow's end" },
        { pat = "southshore",  kw = "hallow's end" },
        { pat = "hallow",      kw = "hallow's end" },
        { pat = "orphan",      kw = "hallow's end" },
        { pat = "candy",       kw = "hallow's end" },
        { pat = "fire",        kw = "midsummer" },
        { pat = "flame",       kw = "midsummer" },
        { pat = "bonfire",     kw = "midsummer" },
        { pat = "midsummer",   kw = "midsummer" },
        { pat = "torch",       kw = "midsummer" },
        { pat = "lunar",       kw = "lunar festival" },
        { pat = "elder",       kw = "lunar festival" },
        { pat = "omen",        kw = "lunar festival" },
        { pat = "love",        kw = "love is in the air" },
        { pat = "cologne",     kw = "love is in the air" },
        { pat = "perfume",     kw = "love is in the air" },
        { pat = "harvest",     kw = "harvest festival" },
        { pat = "brewfest",    kw = "brewfest" },
        { pat = "noblegarden", kw = "noblegarden" },
        { pat = "egg",         kw = "noblegarden" },
    }

    local activeHolidaysCache = nil
    local activeHolidaysCheckedAt = 0
    local function GetActiveHolidays()
        local now = (type(GetTime) == "function") and GetTime() or 0
        if activeHolidaysCache and (now - activeHolidaysCheckedAt) < 300 then
            return activeHolidaysCache
        end
        local found = {}
        if C_Calendar and type(C_Calendar.GetNumDayEvents) == "function" and type(C_Calendar.GetDayEvent) == "function"
            and C_DateAndTime and type(C_DateAndTime.GetCurrentCalendarTime) == "function" then
            local okT, cur = pcall(C_DateAndTime.GetCurrentCalendarTime)
            if okT and type(cur) == "table" and not ns.IsSecret(cur) and cur.monthDay then
                local monthDay = ns.SafeNumber(cur.monthDay, 0)
                if monthDay > 0 then
                    local okN, num = pcall(C_Calendar.GetNumDayEvents, 0, monthDay)
                    num = okN and ns.SafeNumber(num, 0) or 0
                    for i = 1, num do
                        local okE, ev = pcall(C_Calendar.GetDayEvent, 0, monthDay, i)
                        if okE and type(ev) == "table" and not ns.IsSecret(ev) then
                            local calType = ns.SafeString(ev.calendarType, "")
                            local title = string.lower(ns.SafeString(ev.title, ""))
                            if calType == "HOLIDAY" and title ~= "" then
                                for _, kw in pairs(HOLIDAY_SORT_KEYWORDS) do
                                    if string.find(title, kw, 1, true) then
                                        found[kw] = true
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        activeHolidaysCache = found
        activeHolidaysCheckedAt = now
        return found
    end

    -- Profession skill lookup cache (refreshed every 15s or on SKILL_LINES_CHANGED)
    local SKILL_NAME_TO_ID = {
        blacksmithing = 164, leatherworking = 165, alchemy = 171, tailoring = 197,
        engineering = 202, enchanting = 333, jewelcrafting = 755, inscription = 773,
        herbalism = 182, mining = 186, skinning = 393,
        ["first aid"] = 129, cooking = 185, fishing = 356, archaeology = 794, riding = 762,
    }
    local skillCache = nil
    local skillCacheAt = 0
    local skillApiWorked = false
    local function GetPlayerSkills()
        local now = (type(GetTime) == "function") and GetTime() or 0
        if skillCache and (now - skillCacheAt) < 15 then
            return skillCache, skillApiWorked
        end
        local skills = {}
        local worked = false
        if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
            local ok, p1, p2, p3, p4, p5 = pcall(GetProfessions)
            if ok then
                worked = true
                local slots = { p1, p2, p3, p4, p5 }
                for i = 1, 5 do
                    local idx = slots[i]
                    if type(idx) == "number" and idx > 0 then
                        local okI, name, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
                        if okI then
                            rank = ns.SafeNumber(rank, 0)
                            skillLine = ns.SafeNumber(skillLine, 0)
                            if skillLine > 0 then
                                skills[skillLine] = math.max(skills[skillLine] or 0, rank)
                            end
                            local low = string.lower(ns.SafeString(name, ""))
                            local mapped = SKILL_NAME_TO_ID[low]
                            if mapped then
                                skills[mapped] = math.max(skills[mapped] or 0, rank)
                            end
                        end
                    end
                end
            end
        end
        if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
            local okN, num = pcall(GetNumSkillLines)
            num = okN and ns.SafeNumber(num, 0) or 0
            if num > 0 then
                worked = true
                for i = 1, num do
                    local okS, sName, isHeader, _, sRank = pcall(GetSkillLineInfo, i)
                    if okS and not isHeader then
                        local low = string.lower(ns.SafeString(sName, ""))
                        local mapped = SKILL_NAME_TO_ID[low]
                        if mapped then
                            skills[mapped] = math.max(skills[mapped] or 0, ns.SafeNumber(sRank, 0))
                        end
                    end
                end
            end
        end
        -- Riding skill fallback via learned riding spells
        if not skills[762] and (type(IsPlayerSpell) == "function" or type(IsSpellKnown) == "function") then
            local fn = (type(IsPlayerSpell) == "function") and IsPlayerSpell or IsSpellKnown
            local ok150, has150 = pcall(fn, 33391)
            local ok75, has75 = pcall(fn, 33388)
            if ok150 and has150 then skills[762] = 150
            elseif ok75 and has75 then skills[762] = 75 end
        end
        skillCache = skills
        skillCacheAt = now
        skillApiWorked = worked
        return skills, worked
    end

    function adapterDB.InvalidateSkillCache()
        skillCache = nil
        skillCacheAt = 0
    end

    local function DoesPlayerKnowSpell(spellId)
        if type(spellId) ~= "number" or spellId <= 0 then return false end
        if type(IsPlayerSpell) == "function" then
            local ok, known = pcall(IsPlayerSpell, spellId)
            if ok and ns.SafeBool(known, false) then return true end
        end
        if type(IsSpellKnown) == "function" then
            local ok, known = pcall(IsSpellKnown, spellId)
            if ok and ns.SafeBool(known, false) then return true end
        end
        return false
    end

    local function GetFactionStandingSafe(factionId)
        if type(factionId) ~= "number" or factionId <= 0 then return nil end
        if C_Reputation and type(C_Reputation.GetFactionDataByID) == "function" then
            local ok, data = pcall(C_Reputation.GetFactionDataByID, factionId)
            if ok and type(data) == "table" and not ns.IsSecret(data) and type(data.currentStanding) == "number" and not ns.IsSecret(data.currentStanding) then
                return data.currentStanding
            end
        end
        if type(GetFactionInfoByID) == "function" then
            local ok, _, _, _, _, _, earnedValue = pcall(GetFactionInfoByID, factionId)
            if ok and type(earnedValue) == "number" and not ns.IsSecret(earnedValue) then
                return earnedValue
            end
        end
        return nil
    end

    local function IsQuestCompleted(qid)
        if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
            return ns.SafeBool(C_QuestLog.IsQuestFlaggedCompleted(qid), false)
        end
        return false
    end

    local function IsQuestActive(qid)
        if C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
            return ns.SafeBool(C_QuestLog.IsOnQuest(qid), false)
        end
        return false
    end

    function adapterDB.IsDoable(questId, opts)
        if not questId then return false end
        if IsQuestCompleted(questId) or IsQuestActive(questId) then
            return false
        end

        local _, pFactionChar, pRaceMask, pClassMask = GetPlayerIdentity()

        -- 0) Holiday / Seasonal / Inactive World-Event filter
        local zSort = LibQuestieDB.Quest.Get(questId, "zoneOrSort")
        if type(zSort) == "number" and zSort < 0 then
            if ALWAYS_INACTIVE_SORTS[zSort] then
                return false
            end
            local holKw = HOLIDAY_SORT_KEYWORDS[zSort]
            if holKw then
                local activeHol = GetActiveHolidays()
                if not activeHol[holKw] then
                    return false
                end
            elseif zSort == -22 then
                -- General Seasonal category: hide unless a matching holiday is currently active
                local activeHol = GetActiveHolidays()
                if next(activeHol) == nil then
                    return false
                end
                local qNameLow = string.lower(ns.SafeString(LibQuestieDB.Quest.Get(questId, "name"), ""))
                local matchedKw = nil
                for i = 1, #SEASONAL_NAME_KEYWORDS do
                    local rule = SEASONAL_NAME_KEYWORDS[i]
                    if string.find(qNameLow, rule.pat, 1, true) then
                        matchedKw = rule.kw
                        break
                    end
                end
                if not matchedKw or not activeHol[matchedKw] then
                    return false
                end
            end
        end
        if CHILDRENS_WEEK_IDS[questId] then
            local activeHol = GetActiveHolidays()
            if not activeHol["children's week"] then
                return false
            end
        end

        -- 1) Race & Faction check (53-bit-safe; fail-closed if playerRaceMask not ready!)
        local reqRaces = LibQuestieDB.Quest.Get(questId, "requiredRaces")
        if type(reqRaces) == "number" and reqRaces > 0 then
            if not pRaceMask or not HasSingleBit(reqRaces, pRaceMask) then
                return false
            end
        end

        -- 2) Class check (skip other classes' class-specific quests; fail-closed!)
        local reqClasses = LibQuestieDB.Quest.Get(questId, "requiredClasses")
        if type(reqClasses) == "number" and reqClasses > 0 then
            if not pClassMask or not HasSingleBit(reqClasses, pClassMask) then
                return false
            end
        end

        -- 3) Level requirement checks (both requiredLevel AND requiredMaxLevel!)
        local playerLv = ns.SafeNumber(UnitLevel("player"), 1)
        local ahead = (type(opts) == "table" and type(opts.allowAheadLevels) == "number") and opts.allowAheadLevels or 0
        local reqLv = LibQuestieDB.Quest.Get(questId, "requiredLevel")
        if type(reqLv) == "number" and reqLv > (playerLv + ahead) then
            return false
        end
        local reqMaxLv = LibQuestieDB.Quest.Get(questId, "requiredMaxLevel")
        if type(reqMaxLv) == "number" and reqMaxLv > 0 and playerLv > reqMaxLv then
            return false
        end

        -- 4) Grouped prerequisites (ALL quests in preQuestGroup must be completed!)
        local preGroup = LibQuestieDB.Quest.Get(questId, "preQuestGroup")
        if type(preGroup) == "table" and #preGroup > 0 then
            for i = 1, #preGroup do
                local pid = preGroup[i]
                if type(pid) == "number" and pid > 0 and not IsQuestCompleted(pid) then
                    return false
                end
            end
        end

        -- 5) Alternative single prerequisites (AT LEAST ONE quest in preQuestSingle must be completed!)
        local preSingle = LibQuestieDB.Quest.Get(questId, "preQuestSingle")
        if type(preSingle) == "table" and #preSingle > 0 then
            local anyDone = false
            for i = 1, #preSingle do
                local pid = preSingle[i]
                if type(pid) == "number" and pid > 0 and IsQuestCompleted(pid) then
                    anyDone = true
                    break
                end
            end
            if not anyDone then
                return false
            end
        end

        -- 6) Mutually exclusive quests (if any exclusive quest is completed or active, hide this one!)
        local excl = LibQuestieDB.Quest.Get(questId, "exclusiveTo")
        if type(excl) == "table" and #excl > 0 then
            for i = 1, #excl do
                local eid = excl[i]
                if type(eid) == "number" and eid > 0 and (IsQuestCompleted(eid) or IsQuestActive(eid)) then
                    return false
                end
            end
        end

        -- 7) Already past this step in the chain / breadcrumb target already active or done!
        local nextQ = LibQuestieDB.Quest.Get(questId, "nextQuestInChain")
        if type(nextQ) == "number" and nextQ > 0 and (IsQuestCompleted(nextQ) or IsQuestActive(nextQ)) then
            return false
        end
        local bcFor = LibQuestieDB.Quest.Get(questId, "breadcrumbForQuestId")
        if type(bcFor) == "number" and bcFor > 0 and (IsQuestCompleted(bcFor) or IsQuestActive(bcFor)) then
            return false
        end

        -- 8) Parent / Availability-window / Disabled-by quest state
        local parentQ = LibQuestieDB.Quest.Get(questId, "parentQuest")
        if type(parentQ) == "number" and parentQ > 0 and not IsQuestActive(parentQ) then
            return false
        end
        local availUntil = LibQuestieDB.Quest.Get(questId, "availableUntilCompleted")
        if type(availUntil) == "number" and availUntil > 0 and IsQuestCompleted(availUntil) then
            return false
        end
        local availStart = LibQuestieDB.Quest.Get(questId, "availableStartingWith")
        if type(availStart) == "number" and availStart > 0 and not (IsQuestActive(availStart) or IsQuestCompleted(availStart)) then
            return false
        end
        local disBy = LibQuestieDB.Quest.Get(questId, "disabledByQuest")
        if type(disBy) == "number" and disBy > 0 and IsQuestActive(disBy) then
            return false
        end

        -- 9) Profession skill, rank & specialization requirements
        local reqSkill = LibQuestieDB.Quest.Get(questId, "requiredSkill")
        if type(reqSkill) == "table" and type(reqSkill[1]) == "number" and reqSkill[1] > 0 then
            local skills, apiOk = GetPlayerSkills()
            if apiOk then
                local have = skills[reqSkill[1]]
                local need = (type(reqSkill[2]) == "number" and reqSkill[2] > 0) and reqSkill[2] or 1
                if not have or have < need then
                    return false
                end
            end
        end
        local reqRanks = LibQuestieDB.Quest.Get(questId, "requiredRanks")
        if type(reqRanks) == "table" and #reqRanks > 0 then
            local skills, apiOk = GetPlayerSkills()
            if apiOk then
                local anyRank = false
                for i = 1, #reqRanks do
                    local pair = reqRanks[i]
                    if type(pair) == "table" and type(pair[1]) == "number" then
                        local have = skills[pair[1]]
                        local need = (type(pair[2]) == "number" and pair[2] > 0) and pair[2] or 1
                        if have and have >= need then
                            anyRank = true
                            break
                        end
                    end
                end
                if not anyRank then
                    return false
                end
            end
        end
        local reqSpec = LibQuestieDB.Quest.Get(questId, "requiredSpecialization")
        if type(reqSpec) == "number" and reqSpec > 0 then
            if reqSpec < 1000 then
                -- Base profession ID stored as specialization
                local skills, apiOk = GetPlayerSkills()
                if apiOk and not skills[reqSpec] then
                    return false
                end
            elseif not DoesPlayerKnowSpell(reqSpec) then
                return false
            end
        end

        -- 10) Required spell (positive = must know, negative = must NOT know)
        local reqSpell = LibQuestieDB.Quest.Get(questId, "requiredSpell")
        if type(reqSpell) == "number" and reqSpell ~= 0 then
            if reqSpell > 0 and not DoesPlayerKnowSpell(reqSpell) then
                return false
            elseif reqSpell < 0 and DoesPlayerKnowSpell(-reqSpell) then
                return false
            end
        end

        -- 11) Reputation gating (requiredMinRep / requiredMaxRep)
        local minRep = LibQuestieDB.Quest.Get(questId, "requiredMinRep")
        if type(minRep) == "table" and type(minRep[1]) == "number" and minRep[1] > 0 then
            local standing = GetFactionStandingSafe(minRep[1])
            local need = (type(minRep[2]) == "number") and minRep[2] or 0
            if standing ~= nil and standing < need then
                return false
            end
        end
        local maxRep = LibQuestieDB.Quest.Get(questId, "requiredMaxRep")
        if type(maxRep) == "table" and type(maxRep[1]) == "number" and maxRep[1] > 0 then
            local standing = GetFactionStandingSafe(maxRep[1])
            local limit = (type(maxRep[2]) == "number") and maxRep[2] or 0
            if standing ~= nil and standing > limit then
                return false
            end
        end

        -- 12) Starter NPC faction check (skip opposing-faction-only NPC quests when requiredRaces wasn't set)
        local startedBy = LibQuestieDB.Quest.Get(questId, "startedBy")
        if type(startedBy) == "table" and type(startedBy[1]) == "table" and #startedBy[1] > 0
            and (type(startedBy[2]) ~= "table" or #startedBy[2] == 0) then
            local anyFriendly = false
            for i = 1, #startedBy[1] do
                local nid = startedBy[1][i]
                local ft = LibQuestieDB.Npc.Get(nid, "friendlyToFaction")
                if (not ft) or ft == "AH" or ft == pFactionChar then
                    anyFriendly = true
                    break
                end
            end
            if not anyFriendly then
                return false
            end
        end

        return true
    end

    function adapterDB.GetQuest(questId)
        if type(questId) ~= "number" or questId <= 0 or questId > 1000000 then return nil end
        if qCache[questId] ~= nil then
            return qCache[questId] or nil
        end
        local name = LibQuestieDB.Quest.Get(questId, "name")
        if not name then
            -- Do not permanently cache negative lookups (prevents memory DoS from arbitrary IDs)
            return nil
        end
        local startedBy = LibQuestieDB.Quest.Get(questId, "startedBy") or {}
        local finishedBy = LibQuestieDB.Quest.Get(questId, "finishedBy") or {}
        local rawObjs = LibQuestieDB.Quest.Get(questId, "objectives")
        local triggerEnd = LibQuestieDB.Quest.Get(questId, "triggerEnd")
        local extraObjs = LibQuestieDB.Quest.Get(questId, "extraObjectives")
        local objData = {}
        local spellItemId = nil

        if type(rawObjs) == "table" then
            if type(rawObjs[1]) == "table" then
                for _, o in pairs(rawObjs[1]) do
                    if o then table.insert(objData, { Type = "monster", Id = o[1], Text = o[2] }) end
                end
            end
            if type(rawObjs[2]) == "table" then
                for _, o in pairs(rawObjs[2]) do
                    if o then table.insert(objData, { Type = "object", Id = o[1], Text = o[2] }) end
                end
            end
            if type(rawObjs[3]) == "table" then
                for _, o in pairs(rawObjs[3]) do
                    if o then table.insert(objData, { Type = "item", Id = o[1], Text = o[2] }) end
                end
            end
            if type(rawObjs[5]) == "table" then
                for _, o in pairs(rawObjs[5]) do
                    if o then table.insert(objData, { Type = "killcredit", IdList = o[1], RootId = o[2], Text = o[3] }) end
                end
            end
            if type(rawObjs[6]) == "table" then
                for _, o in pairs(rawObjs[6]) do
                    if o then
                        spellItemId = o[3]
                        table.insert(objData, { Type = "spell", Id = o[1], Text = o[2], ItemSourceId = o[3] })
                    end
                end
            end
        end
        if type(triggerEnd) == "table" then
            table.insert(objData, { Type = "event", Text = triggerEnd[1], Coordinates = triggerEnd[2] })
        end
        if type(extraObjs) == "table" then
            for _, eo in pairs(extraObjs) do
                if type(eo) == "table" and type(eo[1]) == "table" then
                    -- Include hidden intermediate QuestieDB extraObjectives (use item at altar, trigger event, etc.)
                    table.insert(objData, { Type = "event", Text = eo[3] or "Special Step", Coordinates = eo[1], IsExtra = true })
                end
            end
        end

        local q = {
            Id = questId,
            name = name,
            level = LibQuestieDB.Quest.Get(questId, "questLevel") or 0,
            questLevel = LibQuestieDB.Quest.Get(questId, "questLevel") or 0,
            requiredLevel = LibQuestieDB.Quest.Get(questId, "requiredLevel") or 0,
            zoneOrSort = LibQuestieDB.Quest.Get(questId, "zoneOrSort") or 0,
            objectivesText = LibQuestieDB.Quest.Get(questId, "objectivesText"),
            sourceItemId = LibQuestieDB.Quest.Get(questId, "sourceItemId") or 0,
            requiredSourceItems = LibQuestieDB.Quest.Get(questId, "requiredSourceItems"),
            preQuestSingle = LibQuestieDB.Quest.Get(questId, "preQuestSingle"),
            preQuestGroup = LibQuestieDB.Quest.Get(questId, "preQuestGroup"),
            nextQuestInChain = LibQuestieDB.Quest.Get(questId, "nextQuestInChain") or 0,
            questFlags = LibQuestieDB.Quest.Get(questId, "questFlags") or 0,
            specialFlags = LibQuestieDB.Quest.Get(questId, "specialFlags") or 0,
            SpellItemId = spellItemId,
            Starts = { NPC = startedBy[1], GameObject = startedBy[2], Item = startedBy[3] },
            Finisher = { NPC = finishedBy[1], GameObject = finishedBy[2] },
            ExtraObjectives = extraObjs,
            ObjectiveData = objData,
            Objectives = {},
        }
        if qCacheCount >= QCACHE_MAX then
            qCache = {}
            qCacheCount = 0
        end
        qCacheCount = qCacheCount + 1
        qCache[questId] = q
        return q
    end

    function adapterDB:GetNPC(npcId)
        if not npcId then return nil end
        if nCache[npcId] ~= nil then return nCache[npcId] or nil end
        local name = LibQuestieDB.Npc.Get(npcId, "name")
        if not name then nCache[npcId] = false; return nil end
        local ft = LibQuestieDB.Npc.Get(npcId, "friendlyToFaction")
        local _, curFactionChar = GetPlayerIdentity()
        -- In LibQuestieDB, friendlyToFaction is "A", "H", "AH", or nil when hostile to both factions
        local friendly = (ft == "AH" or ft == curFactionChar)
        local npc = {
            id = npcId,
            name = name,
            minLevel = LibQuestieDB.Npc.Get(npcId, "minLevel") or 0,
            maxLevel = LibQuestieDB.Npc.Get(npcId, "maxLevel") or 0,
            rank = LibQuestieDB.Npc.Get(npcId, "rank") or 0,
            subName = LibQuestieDB.Npc.Get(npcId, "subName"),
            questStarts = LibQuestieDB.Npc.Get(npcId, "questStarts"),
            questEnds = LibQuestieDB.Npc.Get(npcId, "questEnds"),
            spawns = LibQuestieDB.Npc.Get(npcId, "spawns"),
            waypoints = LibQuestieDB.Npc.Get(npcId, "waypoints"),
            zoneID = LibQuestieDB.Npc.Get(npcId, "zoneID") or 0,
            friendly = friendly,
        }
        nCache[npcId] = npc
        return npc
    end

    function adapterDB:GetObject(objId)
        if not objId then return nil end
        if oCache[objId] ~= nil then return oCache[objId] or nil end
        local name = LibQuestieDB.Object.Get(objId, "name")
        if not name then oCache[objId] = false; return nil end
        local obj = {
            id = objId,
            name = name,
            questStarts = LibQuestieDB.Object.Get(objId, "questStarts"),
            questEnds = LibQuestieDB.Object.Get(objId, "questEnds"),
            spawns = LibQuestieDB.Object.Get(objId, "spawns"),
            zoneID = LibQuestieDB.Object.Get(objId, "zoneID") or 0,
        }
        oCache[objId] = obj
        return obj
    end

    function adapterDB:GetItem(itemId)
        if not itemId or itemId == 0 then return nil end
        if iCache[itemId] ~= nil then return iCache[itemId] or nil end
        local name = LibQuestieDB.Item.Get(itemId, "name")
        if not name then iCache[itemId] = false; return nil end
        local sources = {}
        local npcDrops = LibQuestieDB.Item.Get(itemId, "npcDrops")
        if type(npcDrops) == "table" then
            for _, id in pairs(npcDrops) do
                table.insert(sources, { Id = id, Type = "monster" })
            end
        end
        local vendors = LibQuestieDB.Item.Get(itemId, "vendors")
        if type(vendors) == "table" then
            local _, curFactionChar = GetPlayerIdentity()
            for _, id in pairs(vendors) do
                local ft = LibQuestieDB.Npc.Get(id, "friendlyToFaction")
                if ft == "AH" or ft == curFactionChar then
                    table.insert(sources, { Id = id, Type = "monster", Vendor = true })
                end
            end
        end
        local objDrops = LibQuestieDB.Item.Get(itemId, "objectDrops")
        if type(objDrops) == "table" then
            for _, id in pairs(objDrops) do
                table.insert(sources, { Id = id, Type = "object" })
            end
        end
        local item = {
            Id = itemId,
            name = name,
            Sources = sources,
            npcDrops = npcDrops,
            objectDrops = objDrops,
            vendors = vendors,
            startQuest = LibQuestieDB.Item.Get(itemId, "startQuest") or 0,
            relatedQuests = LibQuestieDB.Item.Get(itemId, "relatedQuests"),
        }
        iCache[itemId] = item
        return item
    end

    -- Build standalone ZoneDB from LibQuestieDB.Support.Get("ZoneDB")
    local zSupport = LibQuestieDB.Support and LibQuestieDB.Support.Get and LibQuestieDB.Support.Get("ZoneDB")
    local zPriv = type(zSupport) == "table" and zSupport.private or {}
    local areaToMap = DecodeLuaTableString(zPriv.areaIdToUiMapId)
    for k, v in pairs(DecodeLuaTableString(zPriv.areaIdToUiMapIdOverride)) do areaToMap[k] = v end
    local mapToArea = DecodeLuaTableString(zPriv.uiMapIdToAreaId)
    for k, v in pairs(DecodeLuaTableString(zPriv.uiMapIdToAreaIdOverride)) do mapToArea[k] = v end
    local subToParent = DecodeLuaTableString(zPriv.subZoneToParentZone)
    for k, v in pairs(DecodeLuaTableString(zPriv.subZoneToParentZoneOverride)) do subToParent[k] = v end
    local dungeons = type(zPriv.dungeons) == "table" and zPriv.dungeons or {}
    local altAreaToDungeon = {}
    for dId, dEntry in pairs(dungeons) do
        if type(dEntry) == "table" and type(dEntry[2]) == "table" then
            for _, altId in pairs(dEntry[2]) do
                if type(altId) == "number" then
                    altAreaToDungeon[altId] = dId
                end
            end
        end
    end

    local adapterZone = {}
    adapterZone._dungeons = dungeons
    adapterZone._altAreaToDungeon = altAreaToDungeon
    function adapterZone:GetDungeonInfo(areaId)
        if type(areaId) ~= "number" or areaId <= 0 then return nil end
        local dId = dungeons[areaId] and areaId or altAreaToDungeon[areaId]
        local d = dId and dungeons[dId] or nil
        if type(d) ~= "table" then return nil end
        return {
            areaId = dId,
            name = (type(d[1]) == "string" and d[1] ~= "") and d[1] or nil,
            parentArea = d[3],
            entrance = d[4],
        }
    end
    function adapterZone:IsDungeonZone(areaId)
        return self:GetDungeonInfo(areaId) ~= nil
    end
    function adapterZone:GetUiMapIdByAreaId(areaId)
        local m = areaToMap[areaId]
        return (type(m) == "number" and m > 0) and m or nil
    end
    function adapterZone:GetAreaIdByUiMapId(uiMapId)
        local a = mapToArea[uiMapId]
        if type(a) == "number" and a > 0 then return a end
        if C_Map and type(C_Map.GetMapInfo) == "function" and type(C_Map.GetAreaInfo) == "function" then
            local info = C_Map.GetMapInfo(uiMapId)
            if info and info.name then
                for aid in pairs(areaToMap) do
                    if C_Map.GetAreaInfo(aid) == info.name then
                        mapToArea[uiMapId] = aid
                        return aid
                    end
                end
            end
        end
        return nil
    end
    function adapterZone:GetParentZoneId(areaId)
        return subToParent[areaId]
    end
    function adapterZone:GetDungeonLocation(areaId)
        if type(areaId) ~= "number" or areaId <= 0 then return nil end
        local dId = dungeons[areaId] and areaId or altAreaToDungeon[areaId]
        local d = dId and dungeons[dId] or nil
        return d and d[4] or nil
    end

    return adapterDB, adapterZone
end

local function BindQuestieModules()
    if QuestieDB and ZoneDB then
        return true
    end
    -- Path 1: Full Questie addon
    if ns.IsAddonLoaded("Questie") and type(QuestieLoader) == "table" and type(QuestieLoader.ImportModule) == "function" then
        local ok1, db = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
        local ok2, zdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
        if ok1 and type(db) == "table" then QuestieDB = db end
        if ok2 and type(zdb) == "table" then ZoneDB = zdb end
        if QuestieDB and ZoneDB then
            usingStandaloneLibDB = false
            return true
        end
    end
    -- Path 2: Standalone QuestieDB addon (LibQuestieDB â€” works even when Questie itself is disabled!)
    if type(LibQuestieDB) == "table" and LibQuestieDB.Quest and LibQuestieDB.Npc then
        local okA, db, zdb = pcall(BuildStandaloneLibQuestieDBAdapter)
        if okA and db and zdb then
            QuestieDB = db
            ZoneDB = zdb
            usingStandaloneLibDB = true
            questieReady = true
            return true
        end
    end
    return QuestieDB ~= nil
end

function QuestData.GetDB()
    BindQuestieModules()
    return QuestieDB
end

function QuestData.GetZoneDB()
    BindQuestieModules()
    return ZoneDB
end

function QuestData.IsQuestieLoaded()
    return BindQuestieModules()
end

function QuestData.IsQuestieReady()
    if not BindQuestieModules() then
        return false
    end
    if usingStandaloneLibDB then
        return true
    end
    if questieReady then
        return true
    end
    if Questie and Questie.API and Questie.API.isReady then
        questieReady = true
        return true
    end
    if QuestieDB and type(QuestieDB.QuestPointers) == "table" and next(QuestieDB.QuestPointers) ~= nil then
        questieReady = true
        return true
    end
    return false
end

function QuestData.GetDataSourceLabel()
    if QuestData.IsQuestieReady() then
        return usingStandaloneLibDB and "|cff00ff96QuestieDB Direct|r" or "|cff00ff96QuestieDB Live|r"
    elseif ns.IsAddonLoaded("Questie") then
        return "|cffffcc00Questie Loading...|r"
    end
    return "|cffffcc00Blizzard Only (Type /qpad enabledb)|r"
end

local function HookQuestieReady()
    if questieHooked then return end
    if not ns.IsAddonLoaded("Questie") then return end
    questieHooked = true
    BindQuestieModules()
    if Questie and Questie.API and type(Questie.API.RegisterOnReady) == "function" then
        pcall(Questie.API.RegisterOnReady, function()
            questieReady = true
            BindQuestieModules()
            starterAreaIndexBuilt = false
            starterAreaIndex = {}
            titleToQuestIds = nil
            QuestData.InvalidateCaches()
            QuestData.ApplyTrackerCoexistence()
            ns.FireCallback("QUESTDATA_UPDATED")
        end)
    end
end

--------------------------------------------------------------------------------
-- Safe WoW: Forever 16001 Map Position, World Coordinates & Bearing Engine
--------------------------------------------------------------------------------
function QuestData.IsInInstanceMap()
    if type(IsInInstance) == "function" then
        local ok, inInst = pcall(IsInInstance)
        if ok and inInst then
            return true
        end
    end
    return false
end

-- Per-frame/tick player position cache (40 Hz) + permanent uiMapId->name cache.
-- Avoids allocating ~480 tables & Vector2D objects/sec when Compass, Minimap, and MapTerrain poll together.
local mapNameCache = {}
local playerPosSnap = {}
local playerPosCacheAt = -1
local playerPosCacheValid = false
local posCacheStats = { hits = 0, misses = 0 }

function QuestData.GetPositionCacheStats()
    return posCacheStats.hits, posCacheStats.misses
end

function QuestData.GetPlayerPosition()
    local now = (type(GetTime) == "function") and GetTime() or 0
    if playerPosCacheAt >= 0 and (now - playerPosCacheAt) < 0.025 then
        posCacheStats.hits = posCacheStats.hits + 1
        return playerPosCacheValid and playerPosSnap or nil
    end
    posCacheStats.misses = posCacheStats.misses + 1
    playerPosCacheAt = now

    if not (C_Map and type(C_Map.GetBestMapForUnit) == "function" and type(C_Map.GetPlayerMapPosition) == "function") then
        playerPosCacheValid = false
        return nil
    end
    local okMap, uiMapId = pcall(C_Map.GetBestMapForUnit, "player")
    if not okMap or not uiMapId or ns.IsSecret(uiMapId) or uiMapId <= 0 then
        playerPosCacheValid = false
        return nil
    end
    local okPos, pos = pcall(C_Map.GetPlayerMapPosition, uiMapId, "player")
    if not okPos or not pos or ns.IsSecret(pos) then
        playerPosCacheValid = false
        return nil
    end
    local px, py = pos:GetXY()
    if type(px) ~= "number" or type(py) ~= "number" or ns.IsSecret(px) or ns.IsSecret(py) then
        playerPosCacheValid = false
        return nil
    end
    if px == 0 and py == 0 then
        playerPosCacheValid = false
        return nil
    end

    local continentId, worldX, worldY = nil, nil, nil
    if type(C_Map.GetWorldPosFromMapPos) == "function" then
        local okW, cont, wPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, pos)
        if okW and cont and not ns.IsSecret(cont) and wPos and not ns.IsSecret(wPos) then
            local wx, wy = wPos.x, wPos.y
            if type(wx) == "number" and type(wy) == "number" and not ns.IsSecret(wx) and not ns.IsSecret(wy) then
                continentId = cont
                worldX = wx
                worldY = wy
            end
        end
    end

    local mapName = mapNameCache[uiMapId]
    if mapName == nil then
        mapName = ""
        if type(C_Map.GetMapInfo) == "function" then
            local okI, info = pcall(C_Map.GetMapInfo, uiMapId)
            if okI and info and not ns.IsSecret(info.name) then
                mapName = ns.SafeString(info.name, "")
            end
        end
        mapNameCache[uiMapId] = mapName
    end

    playerPosSnap.uiMapId = uiMapId
    playerPosSnap.x = px
    playerPosSnap.y = py
    playerPosSnap.continentId = continentId
    playerPosSnap.worldX = worldX
    playerPosSnap.worldY = worldY
    playerPosSnap.mapName = mapName
    playerPosCacheValid = true
    return playerPosSnap
end

-- Computes yard distance & CCW bearing from North (matches GetPlayerFacing())
function QuestData.ComputeVector(playerPos, targetUiMapId, tx, ty)
    if not playerPos or not targetUiMapId or type(tx) ~= "number" or type(ty) ~= "number" then
        return nil, nil, false
    end

    -- Best path: accurate continent-wide world coordinates
    if playerPos.continentId and playerPos.worldX and playerPos.worldY
        and C_Map and type(C_Map.GetWorldPosFromMapPos) == "function"
        and type(CreateVector2D) == "function" then
        local okW, tCont, tWorld = pcall(C_Map.GetWorldPosFromMapPos, targetUiMapId, CreateVector2D(tx, ty))
        if okW and tCont and not ns.IsSecret(tCont) and tWorld and not ns.IsSecret(tWorld) then
            if tCont == playerPos.continentId then
                local wx, wy = tWorld.x, tWorld.y
                if type(wx) == "number" and type(wy) == "number" and not ns.IsSecret(wx) and not ns.IsSecret(wy) then
                    -- WoW world space: +X is North, +Y is West
                    local dNorth = wx - playerPos.worldX
                    local dWest = wy - playerPos.worldY
                    local dist = math.sqrt(dNorth * dNorth + dWest * dWest)
                    local bearing = math.atan2(dWest, dNorth)
                    return dist, bearing, true
                end
            else
                return 999999, nil, false
            end
        end
    end

    -- Same-map fallback using C_Map.GetMapWorldSize
    if targetUiMapId == playerPos.uiMapId then
        local mapW, mapH = 2500, 1667
        if C_Map and type(C_Map.GetMapWorldSize) == "function" then
            local okS, w, h = pcall(C_Map.GetMapWorldSize, targetUiMapId)
            if okS and type(w) == "number" and type(h) == "number"
                and not ns.IsSecret(w) and not ns.IsSecret(h) and w > 0 and h > 0 then
                mapW, mapH = w, h
            end
        end
        local dx = (tx - playerPos.x) * mapW
        local dy = (playerPos.y - ty) * mapH
        local dist = math.sqrt(dx * dx + dy * dy)
        local bearing = math.atan2(-dx, dy)
        return dist, bearing, true
    end

    return 999999, nil, false
end

local function GetMapName(uiMapId)
    if not uiMapId or not (C_Map and type(C_Map.GetMapInfo) == "function") then
        return ""
    end
    local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
    if ok and info and info.name and not ns.IsSecret(info.name) then
        return info.name
    end
    return ""
end

local function AreaIdToUiMapId(areaId)
    if not areaId or not ZoneDB or type(ZoneDB.GetUiMapIdByAreaId) ~= "function" then
        return nil
    end
    local ok, uiMapId = pcall(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaId)
    if ok and type(uiMapId) == "number" and uiMapId > 0 then
        return uiMapId
    end
    return nil
end


local function UiMapIdToAreaId(uiMapId)
    if not uiMapId or not ZoneDB or type(ZoneDB.GetAreaIdByUiMapId) ~= "function" then
        return nil
    end
    local ok, areaId = pcall(ZoneDB.GetAreaIdByUiMapId, ZoneDB, uiMapId)
    if ok and type(areaId) == "number" and areaId > 0 then
        return areaId
    end
    return nil
end


--------------------------------------------------------------------------------
-- Spawn Table Closest-Coordinate Picker (QuestieDB spawns: {[areaId]={{x,y}}})
--------------------------------------------------------------------------------
local function PickBestSpawn(spawns, playerPos, currentBest, labelOverride)
    if type(spawns) ~= "table" then
        return currentBest
    end

    for areaId, coords in pairs(spawns) do
        if type(coords) == "table" then
            for i = 1, #coords do
                local pair = coords[i]
                if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number" then
                    local targetArea = areaId
                    local xPct, yPct = pair[1], pair[2]

                    -- Handle dungeon sentinel {-1, -1} by resolving dungeon entrance location
                    if (xPct < 0 or yPct < 0) and ZoneDB and type(ZoneDB.GetDungeonLocation) == "function" then
                        local okD, dLoc = pcall(ZoneDB.GetDungeonLocation, ZoneDB, areaId)
                        if okD and type(dLoc) == "table" and dLoc[1] then
                            targetArea = dLoc[1][1]
                            xPct = dLoc[1][2]
                            yPct = dLoc[1][3]
                        else
                            xPct = nil
                        end
                    end

                    if xPct and yPct and xPct >= 0 and yPct >= 0 then
                        local uiMapId = AreaIdToUiMapId(targetArea)
                        if uiMapId then
                            local nx = xPct / 100.0
                            local ny = yPct / 100.0
                            local dist, bearing, sameCont
                            if playerPos then
                                dist, bearing, sameCont = QuestData.ComputeVector(playerPos, uiMapId, nx, ny)
                            else
                                dist, bearing, sameCont = 500000, nil, false
                            end
                            dist = dist or 999999
                            if not currentBest or dist < currentBest.dist then
                                currentBest = {
                                    uiMapId = uiMapId,
                                    x = nx,
                                    y = ny,
                                    dist = dist,
                                    bearing = bearing,
                                    sameContinent = sameCont and true or false,
                                    targetName = labelOverride,
                                    zoneName = GetMapName(uiMapId),
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    return currentBest
end

local function PickBestFromNPCList(npcIds, playerPos, best, requireFriendly)
    if type(npcIds) ~= "table" or not QuestieDB then return best end
    for _, npcId in pairs(npcIds) do
        local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
        if ok and npc and npc.spawns then
            if (not requireFriendly) or npc.friendly ~= false then
                best = PickBestSpawn(npc.spawns, playerPos, best, ns.SafeString(npc.name, "NPC"))
            end
        end
    end
    return best
end

local function PickBestFromObjectList(objIds, playerPos, best)
    if type(objIds) ~= "table" or not QuestieDB then return best end
    for _, objId in pairs(objIds) do
        local ok, obj = pcall(QuestieDB.GetObject, QuestieDB, objId)
        if ok and obj and obj.spawns then
            best = PickBestSpawn(obj.spawns, playerPos, best, ns.SafeString(obj.name, "Object"))
        end
    end
    return best
end

local function PickBestFromItemId(itemId, playerPos, best)
    if not itemId or not QuestieDB then return best end
    local ok, item = pcall(QuestieDB.GetItem, QuestieDB, itemId)
    if not ok or not item then return best end
    if type(item.Sources) == "table" then
        for i = 1, #item.Sources do
            local src = item.Sources[i]
            if src and src.Id then
                if src.Type == "monster" then
                    best = PickBestFromNPCList({ src.Id }, playerPos, best, src.Vendor == true)
                elseif src.Type == "object" then
                    best = PickBestFromObjectList({ src.Id }, playerPos, best)
                end
            end
        end
    end
    return best
end

--------------------------------------------------------------------------------
-- Resolve Best Coordinate for an Active Quest (QuestieDB -> Blizzard Fallback)
--------------------------------------------------------------------------------
local function ResolveQuestTarget(questId, isComplete, objectives, playerPos)
    local best = nil
    local usedQuestie = false

    -- 1) Live QuestieDB path (NOTE: QuestieDB.GetQuest is a dot-call!)
    if QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function" then
        local okQ, q = pcall(QuestieDB.GetQuest, questId)
        if okQ and type(q) == "table" then
            usedQuestie = true
            if isComplete then
                if q.Finisher then
                    best = PickBestFromNPCList(q.Finisher.NPC, playerPos, best, true)
                    best = PickBestFromObjectList(q.Finisher.GameObject, playerPos, best)
                end
                if best then
                    best.kind = "TURNIN"
                end
            else
                -- Check Questie's populated runtime Objectives first (if present)
                local foundFromRuntime = false
                if type(q.Objectives) == "table" and next(q.Objectives) ~= nil then
                    for idx, obj in pairs(q.Objectives) do
                        local logObj = objectives and objectives[idx]
                        local finished = (logObj and logObj.finished) or (obj.Needed and obj.Collected and obj.Needed > 0 and obj.Collected >= obj.Needed)
                        if not finished and type(obj.spawnList) == "table" then
                            for _, sData in pairs(obj.spawnList) do
                                if sData and sData.Spawns then
                                    best = PickBestSpawn(sData.Spawns, playerPos, best, ns.SafeString(sData.Name or obj.Description, "Objective"))
                                    foundFromRuntime = true
                                end
                            end
                        end
                    end
                end

                -- Otherwise inspect QuestieDB's raw ObjectiveData directly
                if not best and type(q.ObjectiveData) == "table" then
                    local sameCount = (objectives and #objectives == #q.ObjectiveData)
                    for idx = 1, #q.ObjectiveData do
                        local skip = sameCount and objectives[idx] and objectives[idx].finished
                        if not skip then
                            local od = q.ObjectiveData[idx]
                            if od then
                                if od.Type == "monster" and od.Id then
                                    best = PickBestFromNPCList({ od.Id }, playerPos, best, false)
                                elseif od.Type == "object" and od.Id then
                                    best = PickBestFromObjectList({ od.Id }, playerPos, best)
                                elseif od.Type == "item" and od.Id then
                                    best = PickBestFromItemId(od.Id, playerPos, best)
                                elseif od.Type == "killcredit" and type(od.IdList) == "table" then
                                    best = PickBestFromNPCList(od.IdList, playerPos, best, false)
                                elseif od.Type == "event" and type(od.Coordinates) == "table" then
                                    best = PickBestSpawn(od.Coordinates, playerPos, best, ns.SafeString(od.Text, "Area"))
                                end
                            end
                        end
                    end
                end

                -- If quest has zero objectives (delivery/talk quest), point to Finisher!
                if not best and (not objectives or #objectives == 0) and q.Finisher then
                    best = PickBestFromNPCList(q.Finisher.NPC, playerPos, best, true)
                    best = PickBestFromObjectList(q.Finisher.GameObject, playerPos, best)
                end

                if best then
                    best.kind = isComplete and "TURNIN" or "OBJECTIVE"
                end
            end
        end
    end

    -- 2) Graceful Blizzard C_QuestLog Waypoint Fallback (new WoW: Forever quests or no Questie)
    if not best and C_QuestLog then
        local wpMap, wpX, wpY
        -- Check current zone POI coordinates via C_QuestLog.GetQuestsOnMap
        if playerPos and type(C_QuestLog.GetQuestsOnMap) == "function" then
            local okL, mapQuests = pcall(C_QuestLog.GetQuestsOnMap, playerPos.uiMapId)
            if okL and type(mapQuests) == "table" then
                for i = 1, #mapQuests do
                    local mq = mapQuests[i]
                    if mq and not ns.IsSecret(mq) and not ns.IsSecret(mq.questID) and mq.questID == questId
                        and type(mq.x) == "number" and type(mq.y) == "number"
                        and not ns.IsSecret(mq.x) and not ns.IsSecret(mq.y)
                        and (mq.x > 0 or mq.y > 0) then
                        wpMap, wpX, wpY = playerPos.uiMapId, mq.x, mq.y
                        break
                    end
                end
            end
        end
        if not wpMap and playerPos and type(C_QuestLog.GetNextWaypointForMap) == "function" then
            local okM, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questId, playerPos.uiMapId)
            if okM and type(x) == "number" and type(y) == "number" and not ns.IsSecret(x) and not ns.IsSecret(y) and (x > 0 or y > 0) then
                wpMap, wpX, wpY = playerPos.uiMapId, x, y
            end
        end
        if not wpMap and type(C_QuestLog.GetNextWaypoint) == "function" then
            local okW, mId, x, y = pcall(C_QuestLog.GetNextWaypoint, questId)
            if okW and type(mId) == "number" and not ns.IsSecret(mId) and mId > 0
                and type(x) == "number" and not ns.IsSecret(x)
                and type(y) == "number" and not ns.IsSecret(y) and (x > 0 or y > 0) then
                wpMap, wpX, wpY = mId, x, y
            end
        end
        if wpMap and wpX and wpY then
            local dist, bearing, sameCont = 500000, nil, false
            if playerPos then
                dist, bearing, sameCont = QuestData.ComputeVector(playerPos, wpMap, wpX, wpY)
            end
            local wpText = nil
            if type(C_QuestLog.GetNextWaypointText) == "function" then
                local okT, t = pcall(C_QuestLog.GetNextWaypointText, questId)
                if okT and type(t) == "string" and not ns.IsSecret(t) and t ~= "" then
                    wpText = t
                end
            end
            best = {
                uiMapId = wpMap,
                x = wpX,
                y = wpY,
                dist = dist or 999999,
                bearing = bearing,
                sameContinent = sameCont and true or false,
                targetName = wpText or (isComplete and "Turn In" or "Objective"),
                zoneName = GetMapName(wpMap),
                kind = isComplete and "TURNIN" or "OBJECTIVE",
            }
        end
    end

    return best, usedQuestie
end

function QuestData.ResolveQuestLocation(questId, isComplete, objectives)
    if not questId or questId <= 0 then return nil end
    local playerPos = QuestData.GetPlayerPosition()
    return ResolveQuestTarget(questId, isComplete, objectives, playerPos)
end

-- Fast lazy title -> questId resolver (prefers quests matching player's current zone!)
function QuestData.FindQuestIdByTitle(title, preferUiMapId)
    title = ns.SafeString(title, "")
    title = string.gsub(title, "^%s+", "")
    title = string.gsub(title, "%s+$", "")
    if title == "" then return nil end
    local key = string.lower(title)

    -- 1) Check player's own active quests first
    local myQuests = QuestData.GetActiveQuests(false)
    for i = 1, #myQuests do
        if string.lower(myQuests[i].title or "") == key then
            return myQuests[i].questId
        end
    end

    -- 2) Look up in QuestieDB by title (fast native IdsByName when using standalone QuestieDB, else lazy index!)
    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.QuestPointers) == "table") then
        return nil
    end
    local matches = nil
    if usingStandaloneLibDB and type(LibQuestieDB) == "table" and LibQuestieDB.Quest and type(LibQuestieDB.Quest.IdsByName) == "function" then
        local okIds, ids = pcall(LibQuestieDB.Quest.IdsByName, title)
        if okIds and type(ids) == "table" and #ids > 0 then
            matches = ids
        end
    end
    if not matches then
        if not titleToQuestIds then
            titleToQuestIds = {}
            local querySingle = QuestieDB.QueryQuestSingle
            for qid in pairs(QuestieDB.QuestPointers) do
                local okN, qName = pcall(querySingle, qid, "name")
                if okN and type(qName) == "string" and qName ~= "" then
                    local k = string.lower(qName)
                    local bucket = titleToQuestIds[k]
                    if not bucket then
                        titleToQuestIds[k] = { qid }
                    else
                        table.insert(bucket, qid)
                    end
                end
            end
        end
        matches = titleToQuestIds[key]
    end
    if not matches or #matches == 0 then
        return nil
    end
    if #matches == 1 then
        return matches[1]
    end

    -- Prefer a match in the player's current zone if multiple quests share the same title
    local playerPos = QuestData.GetPlayerPosition()
    local targetMap = preferUiMapId or (playerPos and playerPos.uiMapId)
    local targetArea = targetMap and UiMapIdToAreaId(targetMap) or nil
    if targetArea then
        local querySingle = QuestieDB.QueryQuestSingle
        for i = 1, #matches do
            local okZ, zos = pcall(querySingle, matches[i], "zoneOrSort")
            if okZ and zos == targetArea then
                return matches[i]
            end
        end
    end
    return matches[1]
end

function QuestData.GetQuestMetaFromDB(questId)
    if not questId or questId <= 0 then return nil end
    local mine = QuestData.GetQuestById(questId)
    if mine then
        return {
            title = mine.title,
            level = mine.level,
            zoneName = mine.zoneName,
            description = "",
        }
    end
    if QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function" then
        local ok, q = pcall(QuestieDB.GetQuest, questId)
        if ok and type(q) == "table" then
            local desc = ""
            if type(q.objectivesText) == "table" then
                desc = table.concat(q.objectivesText, " ")
            end
            return {
                title = ns.SafeString(q.name, "Quest #" .. tostring(questId)),
                level = ns.SafeNumber(q.level or q.questLevel, 0),
                zoneName = "",
                description = desc,
            }
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- QuestieDB Deep Intelligence: Item Drop Rates, Quest XP, NPC Ranks & Chains
--------------------------------------------------------------------------------
local dropTablesReady = false
local dropWowhead = nil
local dropPserver = nil
local dropCorrections = nil
local questXPTable = nil
local questIntelCache = {}

local function EnsureDropTables()
    if dropTablesReady then return true end
    -- Prefer Questie's own live DropDB if full Questie is loaded and initialized
    if ns.IsAddonLoaded("Questie") and type(QuestieLoader) == "table" and type(QuestieLoader.ImportModule) == "function" then
        local okD, ddb = pcall(QuestieLoader.ImportModule, QuestieLoader, "DropDB")
        if okD and type(ddb) == "table" and (ddb.tableWowhead or ddb.tablePserver or ddb.tableCorrections) then
            dropWowhead = ddb.tableWowhead
            dropPserver = ddb.tablePserver
            dropCorrections = ddb.tableCorrections
            dropTablesReady = true
            return true
        end
    end
    -- Standalone QuestieDB (LibQuestieDB.Support) lazy decode
    if type(LibQuestieDB) == "table" and LibQuestieDB.Support and type(LibQuestieDB.Support.Get) == "function" then
        local dropsSup = LibQuestieDB.Support.Get("QuestieClassicItemDrops")
        if type(dropsSup) == "table" then
            dropWowhead = DecodeLuaTableString(dropsSup.wowheadData)
            dropPserver = DecodeLuaTableString(dropsSup.cmangosData)
        end
        local corrSup = LibQuestieDB.Support.Get("QuestieItemDropCorrections")
        if type(corrSup) == "table" and type(corrSup.Era) == "table" then
            dropCorrections = corrSup.Era
        end
        dropTablesReady = (dropWowhead ~= nil or dropPserver ~= nil or dropCorrections ~= nil)
        return dropTablesReady
    end
    return false
end

local function EnsureQuestXPTable()
    if type(questXPTable) == "table" then return true end
    if type(LibQuestieDB) == "table" and LibQuestieDB.Support and type(LibQuestieDB.Support.Get) == "function" then
        local xpSup = LibQuestieDB.Support.Get("QuestXP")
        if type(xpSup) == "table" and type(xpSup.db) == "table" then
            questXPTable = xpSup.db
            return true
        end
    end
    if ns.IsAddonLoaded("Questie") and type(QuestieLoader) == "table" and type(QuestieLoader.ImportModule) == "function" then
        local okX, qxp = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestXP")
        if okX and type(qxp) == "table" and type(qxp.db) == "table" then
            questXPTable = qxp.db
            return true
        end
    end
    return false
end

-- Exact Questie precedence: Manual Correction > Pserver (cmangos) > Wowhead
-- Returns dropRatePct (number 0..100) and sourceLabel (string), or nil
function QuestData.GetItemDropRate(itemId, npcId)
    if type(itemId) ~= "number" or type(npcId) ~= "number" or itemId <= 0 or npcId <= 0 then
        return nil, nil
    end
    if not EnsureDropTables() then
        return nil, nil
    end

    if dropCorrections and dropCorrections[itemId] and dropCorrections[itemId][npcId] ~= nil then
        local cv = dropCorrections[itemId][npcId]
        if type(cv) == "number" then
            if cv >= 0 then
                return cv, "questie"
            elseif cv == -1 and dropWowhead and dropWowhead[itemId] and dropWowhead[itemId][npcId] then
                return dropWowhead[itemId][npcId], "wowhead"
            elseif cv == -2 and dropPserver and dropPserver[itemId] and dropPserver[itemId][npcId] then
                return dropPserver[itemId][npcId], "cmangos"
            end
        end
    end
    if dropPserver and dropPserver[itemId] and dropPserver[itemId][npcId] then
        return dropPserver[itemId][npcId], "cmangos"
    end
    if dropWowhead and dropWowhead[itemId] and dropWowhead[itemId][npcId] then
        return dropWowhead[itemId][npcId], "wowhead"
    end
    return nil, nil
end

function QuestData.FormatDropRate(rate, plain)
    if type(rate) ~= "number" then return "" end
    local r = ns.Clamp(rate, 0, 100)
    local txt
    if r >= 99.95 or math.abs(r - math.floor(r + 0.5)) < 0.05 then
        txt = string.format("%d%%", math.floor(r + 0.5))
    else
        txt = string.format("%.1f%%", r)
    end
    if plain then return txt end
    if r >= 60 then
        return "|cff00ff96" .. txt .. "|r"
    elseif r >= 25 then
        return "|cffffd448" .. txt .. "|r"
    end
    return "|cffff8844" .. txt .. "|r"
end

function QuestData.GetNPCInfo(npcId)
    if type(npcId) ~= "number" or npcId <= 0 or not QuestData.IsQuestieReady() or not QuestieDB then
        return nil
    end
    local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
    if not ok or type(npc) ~= "table" then return nil end

    local minLv = ns.SafeNumber(npc.minLevel, 0)
    local maxLv = ns.SafeNumber(npc.maxLevel, 0)
    local rank = ns.SafeNumber(npc.rank, 0)
    if minLv == 0 and type(QuestieDB.QueryNPCSingle) == "function" then
        local ok1, v1 = pcall(QuestieDB.QueryNPCSingle, npcId, "minLevel")
        local ok2, v2 = pcall(QuestieDB.QueryNPCSingle, npcId, "maxLevel")
        local ok3, v3 = pcall(QuestieDB.QueryNPCSingle, npcId, "rank")
        if ok1 and type(v1) == "number" then minLv = v1 end
        if ok2 and type(v2) == "number" then maxLv = v2 end
        if ok3 and type(v3) == "number" then rank = v3 end
    end

    local lvStr = ""
    if minLv > 0 and maxLv > minLv then
        lvStr = string.format("Lv %d-%d", minLv, maxLv)
    elseif minLv > 0 then
        lvStr = string.format("Lv %d", minLv)
    elseif maxLv > 0 then
        lvStr = string.format("Lv %d", maxLv)
    end

    local rankLabel = ""
    if rank == 1 then
        rankLabel = "Elite"
    elseif rank == 2 then
        rankLabel = "Rare Elite"
    elseif rank == 3 then
        rankLabel = "Boss"
    elseif rank == 4 then
        rankLabel = "Rare"
    end

    return {
        id = npcId,
        name = ns.SafeString(npc.name, "NPC"),
        minLevel = minLv,
        maxLevel = maxLv,
        levelText = lvStr,
        rank = rank,
        rankLabel = rankLabel,
        subName = ns.SafeString(npc.subName, ""),
        friendly = npc.friendly ~= false,
        questStarts = npc.questStarts,
        questEnds = npc.questEnds,
    }
end

-- Returns sorted top mob/object drop sources for an itemId (highest drop rate first!)
function QuestData.GetItemTopDropSources(itemId, maxSources)
    maxSources = maxSources or 4
    if type(itemId) ~= "number" or itemId <= 0 or not QuestData.IsQuestieReady() or not QuestieDB then
        return {}
    end
    local okI, item = pcall(QuestieDB.GetItem, QuestieDB, itemId)
    if not okI or type(item) ~= "table" then return {} end

    local list = {}
    local seen = {}
    local sources = item.Sources
    if type(sources) == "table" then
        for i = 1, #sources do
            local src = sources[i]
            if src and src.Id then
                local key = tostring(src.Type) .. ":" .. tostring(src.Id)
                if not seen[key] then
                    seen[key] = true
                    if src.Type == "monster" then
                        local info = QuestData.GetNPCInfo(src.Id)
                        local rate = QuestData.GetItemDropRate(itemId, src.Id)
                        if info then
                            table.insert(list, {
                                id = src.Id,
                                type = src.Vendor and "vendor" or "monster",
                                name = info.name,
                                levelText = info.levelText,
                                rankLabel = info.rankLabel,
                                rate = src.Vendor and 100 or rate,
                                isVendor = src.Vendor == true,
                            })
                        end
                    elseif src.Type == "object" then
                        local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, src.Id)
                        if okO and type(obj) == "table" then
                            table.insert(list, {
                                id = src.Id,
                                type = "object",
                                name = ns.SafeString(obj.name, "Object"),
                                levelText = "",
                                rankLabel = "",
                                rate = nil,
                                isVendor = false,
                            })
                        end
                    end
                end
            end
        end
    end

    table.sort(list, function(a, b)
        local ra = type(a.rate) == "number" and a.rate or -1
        local rb = type(b.rate) == "number" and b.rate or -1
        if ra ~= rb then return ra > rb end
        return (a.name or "") < (b.name or "")
    end)

    while #list > maxSources do
        table.remove(list)
    end
    return list
end

-- Exact Quest XP from QuestieDB QuestXP.db (scaled cleanly for player level on Classic/Forever!)
function QuestData.GetQuestXP(questId)
    if type(questId) ~= "number" or questId <= 0 then return 0, 0 end
    if not EnsureQuestXPTable() then return 0, 0 end
    local entry = questXPTable[questId]
    if type(entry) ~= "table" or type(entry[2]) ~= "number" or entry[2] <= 0 then
        return 0, 0
    end
    local qLv = entry[1] or 0
    local rawXP = entry[2]
    local playerLv = ns.SafeNumber(UnitLevel("player"), 1)
    if qLv <= 0 then
        return rawXP, rawXP
    end
    local diff = playerLv - qLv
    local mult = 1.0
    if diff >= 10 then
        mult = 0.1
    elseif diff == 9 then
        mult = 0.2
    elseif diff == 8 then
        mult = 0.4
    elseif diff == 7 then
        mult = 0.6
    elseif diff == 6 then
        mult = 0.8
    end
    local scaled = math.floor((rawXP * mult) / 5 + 0.5) * 5
    return rawXP, math.max(5, scaled)
end

function QuestData.FormatXP(xp)
    xp = ns.SafeNumber(xp, 0)
    if xp <= 0 then return "" end
    if xp >= 1000 then
        local k = math.floor(xp / 1000)
        local rem = xp % 1000
        return string.format("%d,%03d XP", k, rem)
    end
    return string.format("%d XP", xp)
end

-- Returns true when an available quest is grey/trivial (below WoW's green range / no meaningful XP)
function QuestData.IsLowLevelQuest(questLevel, playerLv)
    if type(questLevel) ~= "number" or questLevel <= 0 then
        -- Quest level -1 or 0 scales to player level (e.g. class/event quests) — never hide as low-level
        return false
    end
    playerLv = playerLv or ns.SafeNumber(UnitLevel("player"), 1)
    local greenRange = nil
    if type(GetQuestGreenRange) == "function" then
        local ok, gr = pcall(GetQuestGreenRange)
        if ok and type(gr) == "number" and not ns.IsSecret(gr) and gr > 0 then
            greenRange = gr
        end
    end
    if not greenRange then
        if playerLv <= 5 then
            greenRange = 4
        elseif playerLv <= 39 then
            greenRange = math.floor(playerLv / 10) + 5
        elseif playerLv <= 59 then
            greenRange = math.floor(playerLv / 5) + 1
        else
            greenRange = 11
        end
    end
    return questLevel < (playerLv - greenRange)
end

--------------------------------------------------------------------------------
-- Exact Classic / Forever Mob Kill XP Calculator (Solo, Elite, Rested & Party!)
--------------------------------------------------------------------------------
local function ClassicZeroDiff(cl)
    if cl <= 7 then return 5
    elseif cl <= 9 then return 6
    elseif cl <= 11 then return 7
    elseif cl <= 15 then return 8
    elseif cl <= 19 then return 9
    elseif cl <= 29 then return 11
    elseif cl <= 39 then return 12
    elseif cl <= 44 then return 13
    elseif cl <= 49 then return 14
    elseif cl <= 54 then return 15
    elseif cl <= 59 then return 16
    end
    return 17
end

local function ClassicGrayLevel(cl)
    if cl <= 5 then return 0
    elseif cl <= 39 then return cl - math.floor(cl / 10) - 5
    elseif cl <= 59 then return cl - math.floor(cl / 5) - 1
    end
    return cl - 9
end

local function ClassicSoloMobXP(charLv, mobLv, isElite)
    if type(charLv) ~= "number" or type(mobLv) ~= "number" or charLv <= 0 or mobLv <= 0 then
        return 0, true
    end
    local grayLv = ClassicGrayLevel(charLv)
    if mobLv <= grayLv then
        return 0, true
    end
    local baseXP = (charLv * 5) + 45
    local xp
    if mobLv > charLv then
        local diff = math.min(4, mobLv - charLv)
        xp = baseXP * (1.0 + 0.05 * diff)
    elseif mobLv == charLv then
        xp = baseXP
    else
        local zd = ClassicZeroDiff(charLv)
        xp = baseXP * (1.0 - ((charLv - mobLv) / zd))
    end
    if isElite then
        xp = xp * 2.0
    end
    return math.max(0, math.floor(xp + 0.5)), false
end

local GROUP_XP_MULT = { [1] = 1.0, [2] = 1.0, [3] = 1.166, [4] = 1.30, [5] = 1.40 }

function QuestData.EstimateMobKillXP(mobLevel, isElite)
    if type(mobLevel) ~= "number" or mobLevel <= 0 then return nil end
    local myLv = ns.SafeNumber(UnitLevel("player"), 1)
    local maxLv = (type(GetMaxPlayerLevel) == "function" and ns.SafeNumber(GetMaxPlayerLevel(), 60)) or 60
    local isMyMax = (myLv >= maxLv)

    local restedPool = (type(GetXPExhaustion) == "function") and ns.SafeNumber(GetXPExhaustion(), 0) or 0
    local isRested = (not isMyMax) and (restedPool > 0)
    local inRaid = (type(IsInRaid) == "function" and IsInRaid()) and true or false
    local inGroup = (type(IsInGroup) == "function" and IsInGroup()) and true or false

    if isMyMax and not inGroup then
        return { xp = 0, restedXP = 0, isMaxLevel = true, isGray = false, partyCount = 1, teammates = {} }
    end

    -- Gather eligible in-range (~100 yd XP radius), alive, connected party members (including player)
    local eligible = {
        { name = "You", level = myLv, isMe = true },
    }
    if inGroup and not inRaid then
        local nMembers = (type(GetNumSubgroupMembers) == "function") and ns.SafeNumber(GetNumSubgroupMembers(), 0) or 0
        local myPos = QuestData.GetPlayerPosition()
        for i = 1, math.min(4, nMembers) do
            local unit = "party" .. i
            local exists = (type(UnitExists) == "function") and ns.SafeBool(UnitExists(unit), false)
            local conn = (type(UnitIsConnected) == "function") and ns.SafeBool(UnitIsConnected(unit), false)
            local dead = (type(UnitIsDeadOrGhost) == "function") and ns.SafeBool(UnitIsDeadOrGhost(unit), false)
            if exists and conn and not dead then
                local nearby = false
                if type(UnitIsVisible) == "function" and ns.SafeBool(UnitIsVisible(unit), false) then
                    nearby = true
                elseif type(UnitInRange) == "function" then
                    local okR, inR = pcall(UnitInRange, unit)
                    if okR and not ns.IsSecret(inR) and inR == true then
                        nearby = true
                    end
                end
                -- Fallback ~100 yd check via map position if UnitIsVisible wasn't true yet
                if not nearby and myPos and myPos.uiMapId and C_Map and type(C_Map.GetPlayerMapPosition) == "function" then
                    local okP, mPos = pcall(C_Map.GetPlayerMapPosition, myPos.uiMapId, unit)
                    if okP and mPos and not ns.IsSecret(mPos) then
                        local mx, my = mPos:GetXY()
                        if type(mx) == "number" and not ns.IsSecret(mx)
                            and type(my) == "number" and not ns.IsSecret(my)
                            and (mx > 0 or my > 0) then
                            local dist = QuestData.ComputeVector(myPos, myPos.uiMapId, mx, my)
                            if dist and dist <= 105 then
                                nearby = true
                            end
                        end
                    end
                end
                if nearby then
                    local lv = ns.SafeNumber(UnitLevel(unit), 0)
                    if lv > 0 then
                        local uName = (type(GetUnitName) == "function") and ns.SafeString(GetUnitName(unit, false), "Party " .. i) or ("Party " .. i)
                        table.insert(eligible, { name = uName, level = lv, isMe = false })
                    end
                end
            end
        end
    end

    local partyCount = #eligible
    local highestLv = myLv
    local sumLv = 0
    for i = 1, partyCount do
        local lv = eligible[i].level
        if lv > highestLv then highestLv = lv end
        sumLv = sumLv + lv
    end

    local soloXP, soloGray = ClassicSoloMobXP(myLv, mobLevel, isElite)
    local xp, isGray, groupBonusPct = soloXP, soloGray, 0
    local teammates = {}

    if inRaid then
        -- Classic raid XP penalty (50% of solo/group base; 0 at max level)
        xp = isMyMax and 0 or math.floor((soloXP * 0.5) + 0.5)
    elseif partyCount > 1 and sumLv > 0 then
        local highestBase, highestGray = ClassicSoloMobXP(highestLv, mobLevel, isElite)
        local gMult = GROUP_XP_MULT[math.min(5, partyCount)] or 1.40
        groupBonusPct = math.floor(((gMult - 1.0) * 100) + 0.5)
        if highestGray or highestBase <= 0 then
            xp = 0
            isGray = true
            -- Still report every teammate so the player sees who gets 0 XP (and what they'd get solo!)
            for i = 1, partyCount do
                local m = eligible[i]
                if not m.isMe then
                    local mMax = (m.level >= maxLv)
                    local mSolo, mSoloGray = ClassicSoloMobXP(m.level, mobLevel, isElite)
                    table.insert(teammates, {
                        name = m.name,
                        level = m.level,
                        xp = 0,
                        soloXP = mMax and 0 or mSolo,
                        isGray = not mMax,
                        isMaxLevel = mMax,
                        blockedByHighLevel = (not mMax and not mSoloGray and mSolo > 0),
                    })
                end
            end
        else
            local groupPool = highestBase * gMult
            xp = isMyMax and 0 or math.floor((groupPool * (myLv / sumLv)) + 0.5)
            isGray = false
            for i = 1, partyCount do
                local m = eligible[i]
                if not m.isMe then
                    local mMax = (m.level >= maxLv)
                    local mXP = mMax and 0 or math.floor((groupPool * (m.level / sumLv)) + 0.5)
                    local mSolo = mMax and 0 or ClassicSoloMobXP(m.level, mobLevel, isElite)
                    table.insert(teammates, {
                        name = m.name,
                        level = m.level,
                        xp = mXP,
                        soloXP = mSolo,
                        isGray = (not mMax and mXP <= 0),
                        isMaxLevel = mMax,
                        blockedByHighLevel = false,
                    })
                end
            end
        end
    elseif isMyMax then
        xp = 0
    end

    local restedXP = xp
    if isRested and xp > 0 then
        local bonus = math.min(xp, restedPool)
        restedXP = xp + bonus
    end

    return {
        xp = xp,
        restedXP = restedXP,
        isRested = isRested,
        isMaxLevel = isMyMax,
        soloXP = isMyMax and 0 or soloXP,
        isGray = isGray,
        isElite = isElite and true or false,
        inRaid = inRaid,
        partyCount = partyCount,
        highestLevel = highestLv,
        groupBonusPct = groupBonusPct,
        teammates = teammates,
    }
end

-- Classic / Forever Estimated Coin Drop (Humanoid/Undead/Demon/Giant/Dragonkin drop coin; Beasts/Elementals generally don't)
local COIN_DROP_TYPES = {
    Humanoid = true,
    Undead = true,
    Demon = true,
    Giant = true,
    Dragonkin = true,
}

function QuestData.EstimateMobCoin(mobLevel, creatureType, classification, partyCount)
    if type(mobLevel) ~= "number" or mobLevel <= 0 then return nil end
    creatureType = ns.SafeString(creatureType, "")
    if creatureType ~= "" and not COIN_DROP_TYPES[creatureType] then
        return {
            dropsCoin = false,
            creatureType = creatureType,
            minCopper = 0,
            maxCopper = 0,
            partyCount = partyCount or 1,
        }
    end

    local minC, maxC
    if mobLevel <= 9 then
        minC = math.max(1, math.floor(mobLevel * 0.5))
        maxC = math.max(2, math.floor(mobLevel * 1.4))
    elseif mobLevel <= 19 then
        minC = math.floor(mobLevel * mobLevel * 0.14)
        maxC = math.floor(mobLevel * mobLevel * 0.32)
    elseif mobLevel <= 39 then
        minC = math.floor(mobLevel * mobLevel * 0.16)
        maxC = math.floor(mobLevel * mobLevel * 0.36)
    else
        minC = math.floor(mobLevel * mobLevel * 0.18)
        maxC = math.floor(mobLevel * mobLevel * 0.40)
    end

    local mult = 1.0
    if classification == "elite" or classification == "rareelite" then
        mult = 2.5
    elseif classification == "rare" then
        mult = 2.0
    elseif classification == "worldboss" then
        mult = 5.0
    end

    minC = math.max(1, math.floor(minC * mult + 0.5))
    maxC = math.max(minC + 1, math.floor(maxC * mult + 0.5))

    local split = math.max(1, tonumber(partyCount) or 1)
    local shareMin = math.max(1, math.floor((minC / split) + 0.5))
    local shareMax = math.max(shareMin, math.floor((maxC / split) + 0.5))

    return {
        dropsCoin = true,
        creatureType = creatureType,
        minCopper = shareMin,
        maxCopper = shareMax,
        totalMinCopper = minC,
        totalMaxCopper = maxC,
        partyCount = split,
    }
end

--------------------------------------------------------------------------------
-- Classic / Forever Fight Win Odds Estimator (Live Stats, HP%, Gear, Pet & Party!)
--------------------------------------------------------------------------------
local HEALER_CLASSES = {
    PRIEST = true,
    PALADIN = true,
    DRUID = true,
    SHAMAN = true,
}

local CASTER_CLASSES = {
    MAGE = true,
    WARLOCK = true,
    PRIEST = true,
    DRUID = true,
    SHAMAN = true,
}

local function MobHPBaseline(lv, cls)
    local base = 32 + 12 * lv + 0.85 * lv * lv
    if cls == "worldboss" then return base * 25.0
    elseif cls == "rareelite" then return base * 3.2
    elseif cls == "elite" then return base * 2.8
    elseif cls == "rare" then return base * 1.45
    end
    return base
end

local function MobRawDPSBaseline(lv, cls)
    local base = 2.8 + 0.72 * lv + 0.0165 * lv * lv
    if cls == "worldboss" then return base * 6.0
    elseif cls == "rareelite" then return base * 2.25
    elseif cls == "elite" then return base * 2.05
    elseif cls == "rare" then return base * 1.25
    end
    return base
end

local function LevelOffenseMult(attackerLv, defenderLv)
    local d = defenderLv - attackerLv
    if d <= 0 then
        return math.min(1.32, 1.0 + (-d) * 0.055)
    elseif d == 1 then
        return 0.94
    elseif d == 2 then
        return 0.86
    end
    return math.max(0.16, 0.82 - (d - 2) * 0.14)
end

local function LevelDefenseThreatMult(defenderLv, attackerLv)
    local d = attackerLv - defenderLv
    if d <= 0 then
        return math.max(0.32, 1.0 - (-d) * 0.08)
    elseif d == 1 then
        return 1.08
    elseif d == 2 then
        return 1.18
    end
    return 1.22 + (d - 2) * 0.18
end

function QuestData.EstimateFightOdds(unit)
    if type(unit) ~= "string" or ns.IsSecret(unit) or unit == "" then return nil end
    if type(UnitExists) == "function" and not ns.SafeBool(UnitExists(unit), false) then return nil end
    if type(UnitIsPlayer) == "function" and ns.SafeBool(UnitIsPlayer(unit), false) then return nil end
    if type(UnitIsDeadOrGhost) == "function" and ns.SafeBool(UnitIsDeadOrGhost(unit), false) then return nil end
    if type(UnitCanAttack) == "function" and not ns.SafeBool(UnitCanAttack("player", unit), false) then return nil end

    local cType = (type(UnitCreatureType) == "function") and ns.SafeString(UnitCreatureType(unit), "") or ""
    if cType == "Critter" or cType == "Non-combat Pet" then return nil end

    local myLv = math.max(1, ns.SafeNumber(UnitLevel("player"), 1))
    local rawMobLv = (type(UnitLevel) == "function") and ns.SafeNumber(UnitLevel(unit), 0) or 0
    local isSkull = (rawMobLv == -1)
    local mobLv = isSkull and (myLv + 10) or rawMobLv
    if mobLv <= 0 then return nil end

    local cls = (type(UnitClassification) == "function") and ns.SafeString(UnitClassification(unit), "normal") or "normal"
    if cls == "trivial" then return nil end

    -- 1) Mob effective remaining HP & raw DPS
    local mobBaseHP = MobHPBaseline(mobLv, cls)
    local mobHP = mobBaseHP
    if type(UnitHealth) == "function" and type(UnitHealthMax) == "function" then
        local okH, curH = pcall(UnitHealth, unit)
        local okM, maxH = pcall(UnitHealthMax, unit)
        if okH and okM and not ns.IsSecret(curH) and not ns.IsSecret(maxH) and type(curH) == "number" and type(maxH) == "number" and maxH > 0 then
            if maxH > 100 then
                mobHP = math.max(1, curH)
            else
                mobHP = math.max(1, mobBaseHP * (curH / maxH))
            end
        end
    end
    local mobRawDPS = MobRawDPSBaseline(mobLv, cls)

    -- 2) Player live HP, armor DR, melee avoidance, and effective DPS
    local myMaxHP = math.max(50, ns.SafeNumber((type(UnitHealthMax) == "function") and UnitHealthMax("player") or 0, 50 + myLv * 25))
    local myHP = ns.SafeNumber((type(UnitHealth) == "function") and UnitHealth("player") or myMaxHP, myMaxHP)
    if myHP <= 0 then myHP = 1 end
    local myHpPct = ns.Clamp(myHP / myMaxHP, 0.05, 1.0)

    local armor = 0
    if type(UnitArmor) == "function" then
        local okA, _, effArmor = pcall(UnitArmor, "player")
        if okA and type(effArmor) == "number" and not ns.IsSecret(effArmor) then
            armor = math.max(0, effArmor)
        end
    end
    local armorDR = ns.Clamp(armor / (armor + 400 + 85 * mobLv), 0, 0.75)

    local dodge, parry, block = 0, 0, 0
    if type(GetDodgeChance) == "function" then
        local okV, v = pcall(GetDodgeChance)
        if okV then dodge = ns.SafeNumber(v, 0) end
    end
    if type(GetParryChance) == "function" then
        local okV, v = pcall(GetParryChance)
        if okV then parry = ns.SafeNumber(v, 0) end
    end
    if type(GetBlockChance) == "function" then
        local okV, v = pcall(GetBlockChance)
        if okV then block = ns.SafeNumber(v, 0) end
    end
    local avoidance = ns.Clamp((dodge + parry + block * 0.40) / 100.0, 0, 0.65)

    local myClass = nil
    if type(UnitClass) == "function" then
        local okCl, _, cFile = pcall(UnitClass, "player")
        if okCl and type(cFile) == "string" and not ns.IsSecret(cFile) then myClass = cFile end
    end

    -- Player DPS from live weapon / ranged / spell stats (100% secret-value safe in combat!)
    local meleeDPS = 0
    if type(UnitAttackSpeed) == "function" and type(UnitDamage) == "function" then
        local okS, rawMhSpeed, rawOhSpeed = pcall(UnitAttackSpeed, "player")
        local okD, rawLo, rawHi, rawOffLo, rawOffHi = pcall(UnitDamage, "player")
        local mhSpeed = okS and ns.SafeNumber(rawMhSpeed, 0) or 0
        local ohSpeed = okS and ns.SafeNumber(rawOhSpeed, 0) or 0
        local lo = okD and ns.SafeNumber(rawLo, 0) or 0
        local hi = okD and ns.SafeNumber(rawHi, 0) or 0
        local offLo = okD and ns.SafeNumber(rawOffLo, 0) or 0
        local offHi = okD and ns.SafeNumber(rawOffHi, 0) or 0
        if mhSpeed > 0.3 and (lo > 0 or hi > 0) then
            local mh = ((lo + hi) * 0.5) / mhSpeed
            local oh = 0
            if ohSpeed > 0.3 and (offLo > 0 or offHi > 0) then
                oh = (((offLo + offHi) * 0.5) / ohSpeed) * 0.65
            end
            local crit = 5
            if type(GetCritChance) == "function" then
                local okCr, rawCr = pcall(GetCritChance)
                if okCr then crit = ns.SafeNumber(rawCr, 5) end
            end
            meleeDPS = (mh + oh) * (1.0 + math.max(0, crit) / 100.0) * 1.32
        end
    end

    local rangedDPS = 0
    if myClass == "HUNTER" and type(UnitRangedDamage) == "function" then
        local okR, rawRSpeed, rawRLo, rawRHi = pcall(UnitRangedDamage, "player")
        local rSpeed = okR and ns.SafeNumber(rawRSpeed, 0) or 0
        local rLo = okR and ns.SafeNumber(rawRLo, 0) or 0
        local rHi = okR and ns.SafeNumber(rawRHi, 0) or 0
        if rSpeed > 0.3 and (rLo > 0 or rHi > 0) then
            rangedDPS = (((rLo + rHi) * 0.5) / rSpeed) * 1.38
        end
    end

    local spellDPS = 0
    if myClass and CASTER_CLASSES[myClass] then
        local maxSP = 0
        if type(GetSpellBonusDamage) == "function" then
            for sch = 2, 7 do
                local okSP, rawSP = pcall(GetSpellBonusDamage, sch)
                local sp = okSP and ns.SafeNumber(rawSP, 0) or 0
                if sp > maxSP then
                    maxSP = sp
                end
            end
        end
        local manaScale = 1.0
        if type(UnitPower) == "function" and type(UnitPowerMax) == "function" then
            local okP, rawMp = pcall(UnitPower, "player", 0)
            local okPM, rawMpMax = pcall(UnitPowerMax, "player", 0)
            local mp = okP and ns.SafeNumber(rawMp, -1) or -1
            local mpMax = okPM and ns.SafeNumber(rawMpMax, 0) or 0
            if mp >= 0 and mpMax > 0 then
                local mPct = mp / mpMax
                if mPct < 0.25 then manaScale = 0.45 + mPct * 2.0 end
            end
        end
        spellDPS = (7.0 + 1.55 * myLv + 0.038 * myLv * myLv + maxSP * 0.45) * manaScale
    end

    local floorDPS = 4.5 + 1.15 * myLv + 0.028 * myLv * myLv
    local myDPS = math.max(meleeDPS, rangedDPS, spellDPS, floorDPS)

    -- Pet & Self-Heal sustain
    local effHP = myHP
    if type(UnitExists) == "function" and ns.SafeBool(UnitExists("pet"), false)
        and (type(UnitIsDeadOrGhost) ~= "function" or not ns.SafeBool(UnitIsDeadOrGhost("pet"), false)) then
        local petHP = ns.SafeNumber((type(UnitHealth) == "function") and UnitHealth("pet") or 0, 0)
        effHP = effHP + math.max(petHP * 0.85, myMaxHP * 0.55)
        myDPS = myDPS * 1.35
    end
    if myClass and HEALER_CLASSES[myClass] then
        local hasMana = true
        if type(UnitPower) == "function" and type(UnitPowerMax) == "function" then
            local okP, rawMp = pcall(UnitPower, "player", 0)
            local okPM, rawMpMax = pcall(UnitPowerMax, "player", 0)
            local mp = okP and ns.SafeNumber(rawMp, -1) or -1
            local mpMax = okPM and ns.SafeNumber(rawMpMax, 0) or 0
            if mp >= 0 and mpMax > 0 then
                hasMana = (mp / mpMax) >= 0.25
            end
        end
        if hasMana then
            effHP = effHP * 1.28
        end
    end

    local myEffDPS = myDPS * LevelOffenseMult(myLv, mobLv)
    local mobEffDPS = mobRawDPS * (1.0 - armorDR) * (1.0 - avoidance) * LevelDefenseThreatMult(myLv, mobLv)

    -- 3) Nearby alive Party Members contribution
    local groupDPS = myEffDPS
    local groupSurvSeconds = effHP / math.max(1.0, mobEffDPS)
    local partyCount = 1
    local inGroup = (type(IsInGroup) == "function" and IsInGroup()) and true or false
    local inRaid = (type(IsInRaid) == "function" and IsInRaid()) and true or false
    if inGroup and not inRaid then
        local nMembers = (type(GetNumSubgroupMembers) == "function") and ns.SafeNumber(GetNumSubgroupMembers(), 0) or 0
        for i = 1, math.min(4, nMembers) do
            local pu = "party" .. i
            local exists = (type(UnitExists) == "function") and ns.SafeBool(UnitExists(pu), false)
            local conn = (type(UnitIsConnected) == "function") and ns.SafeBool(UnitIsConnected(pu), false)
            local dead = (type(UnitIsDeadOrGhost) == "function") and ns.SafeBool(UnitIsDeadOrGhost(pu), false)
            local vis = (type(UnitIsVisible) == "function") and ns.SafeBool(UnitIsVisible(pu), false)
            if exists and conn and not dead and vis then
                local mLv = ns.SafeNumber(UnitLevel(pu), 0)
                if mLv > 0 then
                    partyCount = partyCount + 1
                    local mHpPct = 1.0
                    if type(UnitHealth) == "function" and type(UnitHealthMax) == "function" then
                        local okH, rawMh = pcall(UnitHealth, pu)
                        local okM, rawMm = pcall(UnitHealthMax, pu)
                        local mh = okH and ns.SafeNumber(rawMh, -1) or -1
                        local mm = okM and ns.SafeNumber(rawMm, 0) or 0
                        if mh >= 0 and mm > 0 then
                            mHpPct = ns.Clamp(mh / mm, 0.1, 1.0)
                        end
                    end
                    local mBaseDPS = (5.0 + 1.30 * mLv + 0.032 * mLv * mLv) * LevelOffenseMult(mLv, mobLv)
                    groupDPS = groupDPS + mBaseDPS

                    local mClass = nil
                    if type(UnitClass) == "function" then
                        local okCl, _, cf = pcall(UnitClass, pu)
                        if okCl and type(cf) == "string" and not ns.IsSecret(cf) then mClass = cf end
                    end
                    local mEstHP = (45 + 18 * mLv + 0.85 * mLv * mLv) * mHpPct
                    local mMobDPS = mobRawDPS * 0.72 * LevelDefenseThreatMult(mLv, mobLv)
                    local mSurv = mEstHP / math.max(1.0, mMobDPS)
                    if mClass and HEALER_CLASSES[mClass] then
                        groupSurvSeconds = groupSurvSeconds * 1.45 + mSurv
                    else
                        groupSurvSeconds = groupSurvSeconds + mSurv * 0.85
                    end
                end
            end
        end
    end

    -- 4) Compute Time-to-Kill ratio & calibrated Win Probability
    local ttkMob = mobHP / math.max(1.0, groupDPS)
    local ratio = groupSurvSeconds / math.max(0.5, ttkMob)
    local prob = 100.0 / (1.0 + math.exp(-2.1 * (ratio - 1.0)))
    if cls == "worldboss" and partyCount <= 5 then
        prob = math.min(prob, 4)
    elseif isSkull and partyCount == 1 then
        prob = math.min(prob, 8)
    end
    local pct = ns.Clamp(math.floor(prob + 0.5), 1, 99)

    local label, colorHex, r, g, b
    if pct >= 90 then
        label = (mobLv <= ClassicGrayLevel(myLv)) and "Trivial" or "Easy"
        colorHex, r, g, b = "|cff00ff96", 0.0, 1.0, 0.59
    elseif pct >= 72 then
        label, colorHex, r, g, b = "Favored", "|cff7dff7d", 0.49, 1.0, 0.49
    elseif pct >= 50 then
        label, colorHex, r, g, b = "Fair", "|cffffd448", 1.0, 0.83, 0.28
    elseif pct >= 28 then
        label, colorHex, r, g, b = "Risky", "|cffff8844", 1.0, 0.53, 0.27
    else
        label, colorHex, r, g, b = "Deadly", "|cffff4444", 1.0, 0.27, 0.27
    end

    -- Helpful short reason note
    local note = ""
    if myHpPct < 0.72 and pct < 90 then
        note = string.format("%d%% HP!", math.floor(myHpPct * 100 + 0.5))
    elseif partyCount > 1 then
        note = string.format("Party %d", partyCount)
    elseif cls == "worldboss" then
        note = "Boss!"
    elseif cls == "elite" or cls == "rareelite" then
        note = (mobLv > myLv) and string.format("Elite +%d", mobLv - myLv) or "Elite"
    elseif isSkull then
        note = "Skull ??"
    elseif (mobLv - myLv) >= 3 then
        note = string.format("+%d Lv", mobLv - myLv)
    end

    return {
        pct = pct,
        label = label,
        colorHex = colorHex,
        r = r, g = g, b = b,
        note = note,
        partyCount = partyCount,
        ratio = ratio,
        ttkMob = ttkMob,
        myHpPct = myHpPct,
    }
end

-- Comprehensive QuestieDB intel bundle for any questId (XP, chain prev/next, starter/finisher, item drop rates!)
function QuestData.GetQuestIntel(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    if questIntelCache[questId] then
        return questIntelCache[questId]
    end
    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function") then
        return nil
    end

    local okQ, q = pcall(QuestieDB.GetQuest, questId)
    if not okQ or type(q) ~= "table" then return nil end

    local _, scaledXP = QuestData.GetQuestXP(questId)
    local querySingle = QuestieDB.QueryQuestSingle

    -- Starter & Finisher NPC/Object names
    local starterName, finisherName = "", ""
    if q.Starts then
        if type(q.Starts.NPC) == "table" and q.Starts.NPC[1] then
            local info = QuestData.GetNPCInfo(q.Starts.NPC[1])
            if info then starterName = info.name end
        elseif type(q.Starts.GameObject) == "table" and q.Starts.GameObject[1] then
            local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, q.Starts.GameObject[1])
            if okO and obj then starterName = ns.SafeString(obj.name, "") end
        end
    end
    if q.Finisher then
        if type(q.Finisher.NPC) == "table" and q.Finisher.NPC[1] then
            local info = QuestData.GetNPCInfo(q.Finisher.NPC[1])
            if info then finisherName = info.name end
        elseif type(q.Finisher.GameObject) == "table" and q.Finisher.GameObject[1] then
            local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, q.Finisher.GameObject[1])
            if okO and obj then finisherName = ns.SafeString(obj.name, "") end
        end
    end

    -- Quest Chain: Prerequisite(s) & Next Quest in Chain
    local prevNames = {}
    local preList = q.preQuestSingle or q.preQuestGroup
    if not preList and type(querySingle) == "function" then
        local okP, p1 = pcall(querySingle, questId, "preQuestSingle")
        if okP and type(p1) == "table" and #p1 > 0 then
            preList = p1
        else
            local okG, p2 = pcall(querySingle, questId, "preQuestGroup")
            if okG and type(p2) == "table" and #p2 > 0 then preList = p2 end
        end
    end
    if type(preList) == "table" and type(querySingle) == "function" then
        for i = 1, math.min(2, #preList) do
            local pid = preList[i]
            if type(pid) == "number" and pid > 0 then
                local okN, pn = pcall(querySingle, pid, "name")
                if okN and type(pn) == "string" and pn ~= "" then
                    table.insert(prevNames, pn)
                end
            end
        end
    end

    local nextName = ""
    local nextId = q.nextQuestInChain
    if (not nextId or nextId == 0) and type(querySingle) == "function" then
        local okN, nid = pcall(querySingle, questId, "nextQuestInChain")
        if okN and type(nid) == "number" then nextId = nid end
    end
    if type(nextId) == "number" and nextId > 0 and type(querySingle) == "function" then
        local okN, nn = pcall(querySingle, nextId, "name")
        if okN and type(nn) == "string" then nextName = nn end
    end

    -- Item Objectives + Top Drop Sources & Exact Drop Rates!
    local itemDrops = {}
    if type(q.ObjectiveData) == "table" then
        for i = 1, #q.ObjectiveData do
            local od = q.ObjectiveData[i]
            if od and od.Type == "item" and type(od.Id) == "number" and od.Id > 0 then
                local itemName = ns.SafeString(od.Text, "")
                if itemName == "" and type(QuestieDB.QueryItemSingle) == "function" then
                    local okI, nm = pcall(QuestieDB.QueryItemSingle, od.Id, "name")
                    if okI and type(nm) == "string" then itemName = nm end
                end
                local topSources = QuestData.GetItemTopDropSources(od.Id, 3)
                if #topSources > 0 then
                    table.insert(itemDrops, {
                        itemId = od.Id,
                        itemName = itemName ~= "" and itemName or ("Item #" .. od.Id),
                        sources = topSources,
                    })
                end
            end
        end
    end

    local intel = {
        questId = questId,
        xp = scaledXP,
        starterName = starterName,
        finisherName = finisherName,
        prevNames = prevNames,
        nextName = nextName,
        itemDrops = itemDrops,
        isEscort = QuestData.IsEscortQuest and QuestData.IsEscortQuest(questId) or false,
        loc = QuestData.GetLocationContext and QuestData.GetLocationContext({ questId = questId, kind = "OBJECTIVE" }) or nil,
    }
    questIntelCache[questId] = intel
    return intel
end

--------------------------------------------------------------------------------
-- Escort Quest Detector (Flags + Quest Tag + Objective/Trigger Text!)
--------------------------------------------------------------------------------
local escortCache = {}

local ESCORT_TEXT_PATTERNS = {
    "%f[%a]escort%f[%A]",
    "%f[%a]escorted%f[%A]",
    "%f[%a]escorting%f[%A]",
    "%f[%a]escape%s+from%f[%A]",
    "%f[%a]safely%s+to%f[%A]",
    "%f[%a]safely%s+out%f[%A]",
    "%f[%a]protect%s+.+%s+while%f[%A]",
    "%f[%a]follow%s+.+%s+to%f[%A]",
    "%f[%a]lead%s+.+%s+to%f[%A]",
    "%f[%a]guide%s+.+%s+to%f[%A]",
    "%f[%a]accompany%f[%A]",
}

function QuestData.IsEscortQuest(questId)
    if type(questId) ~= "number" or questId <= 0 then return false end
    if escortCache[questId] ~= nil then
        return escortCache[questId]
    end

    local isEscort = false

    -- 1) Blizzard Quest Tag (84 = ESCORT)
    if C_QuestLog and type(C_QuestLog.GetQuestTagInfo) == "function" then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questId)
        if ok and type(info) == "table" and not ns.IsSecret(info) then
            local tid = ns.SafeNumber(info.tagID, 0)
            local tName = string.lower(ns.SafeString(info.tagName, ""))
            if tid == 84 or string.find(tName, "escort", 1, true) then
                isEscort = true
            end
        end
    end

    -- 2) QuestieDB questFlags (bit 2 = PARTY_ACCEPT, standard Classic escort flag!) + objectivesText / triggerEnd
    if not isEscort and QuestData.IsQuestieReady() and QuestieDB then
        local qFlags = 0
        local qObj = nil
        if type(QuestieDB.GetQuest) == "function" then
            local okQ, res = pcall(QuestieDB.GetQuest, questId)
            if okQ and type(res) == "table" then
                qObj = res
                qFlags = ns.SafeNumber(res.questFlags, 0)
            end
        end
        if qFlags == 0 and type(QuestieDB.QueryQuestSingle) == "function" then
            local okF, f = pcall(QuestieDB.QueryQuestSingle, questId, "questFlags")
            if okF then qFlags = ns.SafeNumber(f, 0) end
        end

        local hasPartyAccept = (bit and bit.band and bit.band(qFlags, 2) ~= 0)
            or ((math.floor(qFlags / 2) % 2) == 1)

        -- Check objective & trigger text
        local textMatch = false
        local function CheckEscortStr(s)
            if type(s) ~= "string" or ns.IsSecret(s) or s == "" then return false end
            local low = string.lower(s)
            for i = 1, #ESCORT_TEXT_PATTERNS do
                if string.find(low, ESCORT_TEXT_PATTERNS[i]) then
                    return true
                end
            end
            return false
        end

        if qObj then
            if type(qObj.objectivesText) == "table" then
                for i = 1, #qObj.objectivesText do
                    if CheckEscortStr(qObj.objectivesText[i]) then textMatch = true; break end
                end
            elseif type(qObj.objectivesText) == "string" then
                if CheckEscortStr(qObj.objectivesText) then textMatch = true end
            end
            if not textMatch and type(qObj.ObjectiveData) == "table" then
                for i = 1, #qObj.ObjectiveData do
                    local od = qObj.ObjectiveData[i]
                    if od and CheckEscortStr(od.Text) then textMatch = true; break end
                end
            end
            if not textMatch and hasPartyAccept then
                -- PARTY_ACCEPT + NPC starter + event/triggerEnd (or STAY_ALIVE bit 1) is the Classic escort signature
                local hasNpcStarter = qObj.Starts and type(qObj.Starts.NPC) == "table" and #qObj.Starts.NPC > 0
                local hasStayAlive = (bit and bit.band and bit.band(qFlags, 1) ~= 0) or ((qFlags % 2) == 1)
                local hasEventObj = false
                if type(qObj.ObjectiveData) == "table" then
                    for i = 1, #qObj.ObjectiveData do
                        if qObj.ObjectiveData[i] and qObj.ObjectiveData[i].Type == "event" then
                            hasEventObj = true
                            break
                        end
                    end
                end
                if hasNpcStarter and (hasEventObj or hasStayAlive) then
                    textMatch = true
                end
            end
        elseif hasPartyAccept then
            textMatch = true
        end

        if textMatch then
            isEscort = true
        end
    end

    escortCache[questId] = isEscort
    return isEscort
end

--------------------------------------------------------------------------------
-- Temporary / Event / Escort NPC Availability Tips (Prevents Missing-NPC Hunts!)
--------------------------------------------------------------------------------
local SCRIPTED_EVENT_NPCS = {
    [466]   = "Leaves Stormwind Gates during the Onyxia / Windsor event (returns in ~5-10 min)",      -- General Marcus Jonathan
    [1748]  = "Leaves Stormwind Keep during the Onyxia event (returns in ~5-10 min)",               -- Highlord Bolvar Fordragon
    [1749]  = "Vanishes during the Stormwind Onyxia event (returns in ~5-10 min)",                  -- Lady Katrana Prestor
    [9023]  = "Escort / Event NPC — may be out walking to Stormwind Keep (~5-10 min)",              -- Marshal Reginald Windsor
    [12580] = "Escort / Event NPC — may be away on the Stormwind Keep walk (~5-10 min)",            -- Reginald Windsor
    [4961]  = "Turns hostile during The Missing Diplomat event (respawns in ~3-5 min)",             -- Dashel Stonefist
    [4962]  = "Turns hostile / flees during The Missing Diplomat event (respawns in ~5 min)",       -- Tapoke "Slim" Jahn
    [4966]  = "Event NPC — may be fighting/despawned for another player (~5 min)",                  -- Private Hendel
    [7766]  = "Event NPC — walks away during The Attack! in Stormwind (~5 min)",                    -- Tyrion
    [1842]  = "Escort NPC — may be away on In Dreams with another player (~10 min)",                -- Highlord Taelan Fordring
    [4949]  = "May briefly leave during the Horde Onyxia / Rend turn-in event",                     -- Thrall
    [10182] = "Patrols a massive route across Desolace and Feralas (check patrol path!)",           -- Rexxar
    [349]   = "Escort NPC — may be away if another player is escorting him (~5-10 min)",            -- Corporal Keeshan
    [2917]  = "Escort NPC — may be away walking through Darkshore ruins (~5-10 min)",               -- Prospector Remtravel
    [3692]  = "Escort NPC (in Blackwood Den) — may be out escaping with another player (~5-10 min)",-- Volcor
    [11218] = "Escort NPC (sleeps on ground) — may be out walking to Ashenvale (~5-10 min)",        -- Kerlonian Evershade
    [467]   = "Escort NPC — may be out walking to Moonbrook with another player (~5-10 min)",       -- The Defias Traitor
    [3439]  = "Escort NPC — may be away with another player (~5-10 min)",                           -- Wizzlecrank's Shredder
    [5955]  = "Escort NPC — may be walking across Tanaris with another player (~5-10 min)",         -- Tooga
    [9999]  = "Escort NPC — may be away in Un'Goro with another player (~5-10 min)",                -- Ringo
    [9623]  = "Escort NPC — may be away in Un'Goro with another player (~5-10 min)",                -- A-Me 01
    [11856] = "Escort NPC — may be away in Stonetalon with another player (~5-10 min)",             -- Kaya Flathoof
    [3465]  = "Escort NPC — may be away in The Barrens with another player (~5-10 min)",            -- Gilthares Firebough
    [10427] = "Escort NPC — may be away in Thousand Needles with another player (~5-10 min)",       -- Pao'ka Swiftmountain
    [10646] = "Escort NPC — may be away in Thousand Needles with another player (~5-10 min)",       -- Lakota Windsong
    [7784]  = "Escort NPC (OOX chicken) — may be out on escort (~5-10 min)",                        -- OOX-17/TN
    [7806]  = "Escort NPC (OOX chicken) — may be out on escort (~5-10 min)",                        -- OOX-09/HL
    [7807]  = "Escort NPC (OOX chicken) — may be out on escort (~5-10 min)",                        -- OOX-22/FE
}

local npcAvailTipCache = {}

function QuestData.GetNPCAvailabilityTip(questId, kind, npcId)
    local qid = ns.SafeNumber(questId, 0)
    local nid = ns.SafeNumber(npcId, 0)
    local k = ns.SafeString(kind, "PICKUP")
    local cKey = string.format("%d:%s:%d", qid, k, nid)
    if npcAvailTipCache[cKey] ~= nil then
        return npcAvailTipCache[cKey] or nil
    end

    -- Resolve starter or finisher NPC ID from QuestieDB if not supplied
    if nid <= 0 and qid > 0 and QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function" then
        local okQ, qObj = pcall(QuestieDB.GetQuest, qid)
        if okQ and type(qObj) == "table" then
            if k == "PICKUP" and qObj.Starts and type(qObj.Starts.NPC) == "table" and qObj.Starts.NPC[1] then
                nid = ns.SafeNumber(qObj.Starts.NPC[1], 0)
            elseif k == "TURNIN" and qObj.Finisher and type(qObj.Finisher.NPC) == "table" and qObj.Finisher.NPC[1] then
                nid = ns.SafeNumber(qObj.Finisher.NPC[1], 0)
            end
        end
    end

    local tip = nil
    if nid > 0 and SCRIPTED_EVENT_NPCS[nid] then
        tip = SCRIPTED_EVENT_NPCS[nid]
    elseif nid > 0 and QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetNPC) == "function" then
        -- Auto-detect ANY NPC who starts an escort quest (so even turning in a prereq warns you!)
        local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, nid)
        if okN and type(npc) == "table" and type(npc.questStarts) == "table" then
            for _, sq in pairs(npc.questStarts) do
                if type(sq) == "number" and sq > 0 and QuestData.IsEscortQuest(sq) then
                    tip = "Escort NPC — may be away if another player is escorting them (~5-10 min)"
                    break
                end
            end
        end
    end

    npcAvailTipCache[cKey] = tip or false
    return tip
end

--------------------------------------------------------------------------------
-- Dungeon / Raid & Underground / Cave / Mine Location Context Detector
--------------------------------------------------------------------------------
local microMapCache = {}     -- [zoneUiMapId] = { { mapID, name, minX, maxX, minY, maxY, isCave }, ... }
local locationCtxCache = {}
local fullQuestieAltDungeon = nil

local CAVE_NAME_PATTERNS = {
    "%f[%a]caves?%f[%A]",
    "%f[%a]caverns?%f[%A]",
    "%f[%a]mines?%f[%A]",
    "%f[%a]barrows?%f[%A]",
    "%f[%a]crypts?%f[%A]",
    "%f[%a]tombs?%f[%A]",
    "%f[%a]tunnels?%f[%A]",
    "%f[%a]catacombs?%f[%A]",
    "%f[%a]underground%f[%A]",
    "%f[%a]subterranean%f[%A]",
    "%f[%a]cellars?%f[%A]",
    "%f[%a]sewers?%f[%A]",
    "%f[%a]burrows?%f[%A]",
    "%f[%a]grottos?%f[%A]",
    "%f[%a]grottoes%f[%A]",
    "%f[%a]underbelly%f[%A]",
    "%f[%a]hollow%f[%A]",
    "%f[%a]lair%f[%A]",
    "%f[%a]depths%f[%A]",
    "%f[%a]chasm%f[%A]",
    "%f[%a]barrow%s+den%f[%A]",
    "%f[%a]den%s+of%f[%A]",
    "%s+den%f[%A]",
}

local CAVE_TEXT_PATTERNS = {
    "%f[%a]inside%s+the%s+cave%f[%A]",
    "%f[%a]in%s+the%s+cave%f[%A]",
    "%f[%a]caves?%f[%A]",
    "%f[%a]caverns?%f[%A]",
    "%f[%a]inside%s+the%s+mine%f[%A]",
    "%f[%a]in%s+the%s+mine%f[%A]",
    "%f[%a]mines?%f[%A]",
    "%f[%a]barrow%s+den%f[%A]",
    "%f[%a]barrows?%f[%A]",
    "%f[%a]crypts?%f[%A]",
    "%f[%a]tombs?%f[%A]",
    "%f[%a]tunnels?%f[%A]",
    "%f[%a]catacombs?%f[%A]",
    "%f[%a]underground%f[%A]",
    "%f[%a]subterranean%f[%A]",
    "%f[%a]cellars?%f[%A]",
    "%f[%a]sewers?%f[%A]",
    "%f[%a]burrows?%f[%A]",
    "%f[%a]grottos?%f[%A]",
    "%f[%a]grottoes%f[%A]",
    "%f[%a]beneath%s+the%f[%A]",
}

local function MatchAnyPattern(str, patterns)
    if type(str) ~= "string" or ns.IsSecret(str) or str == "" then return false end
    local low = string.lower(str)
    -- Avoid false-positive "undercity" unless it explicitly says sewer/crypt/catacomb/cellar
    local cleaned = low:gsub("undercity", "")
    for i = 1, #patterns do
        if string.find(cleaned, patterns[i]) then
            return true
        end
    end
    return false
end

local function LookupDungeonByAreaId(areaId)
    if type(areaId) ~= "number" or areaId <= 0 or not ZoneDB then return nil end
    if type(ZoneDB.GetDungeonInfo) == "function" then
        local ok, info = pcall(ZoneDB.GetDungeonInfo, ZoneDB, areaId)
        if ok and type(info) == "table" then return info end
    end
    -- Full Questie ZoneDB fallback
    local priv = ZoneDB.private
    if type(priv) == "table" and type(priv.dungeons) == "table" then
        if not fullQuestieAltDungeon then
            fullQuestieAltDungeon = {}
            for dId, dEntry in pairs(priv.dungeons) do
                if type(dEntry) == "table" and type(dEntry[2]) == "table" then
                    for _, altId in pairs(dEntry[2]) do
                        if type(altId) == "number" then fullQuestieAltDungeon[altId] = dId end
                    end
                end
            end
        end
        local dId = priv.dungeons[areaId] and areaId or fullQuestieAltDungeon[areaId]
        local d = dId and priv.dungeons[dId] or nil
        if type(d) == "table" then
            return {
                areaId = dId,
                name = (type(d[1]) == "string" and d[1] ~= "") and d[1] or nil,
                parentArea = d[3],
                entrance = d[4],
            }
        end
    end
    if type(ZoneDB.IsDungeonZone) == "function" then
        local ok, isD = pcall(ZoneDB.IsDungeonZone, ZoneDB, areaId)
        if ok and isD == true then
            local aName = (C_Map and type(C_Map.GetAreaInfo) == "function") and ns.SafeString(C_Map.GetAreaInfo(areaId), "") or ""
            return { areaId = areaId, name = (aName ~= "" and aName or nil) }
        end
    end
    -- Fallback to QuestPad's complete Classic + WoW: Forever 30-instance DungeonData registry
    if ns.DungeonData and type(ns.DungeonData.GetByAreaId) == "function" then
        local dd = ns.DungeonData.GetByAreaId(areaId)
        if dd then
            return { areaId = areaId, name = dd.name }
        end
    end
    return nil
end

local function GetZoneMicroMaps(zoneUiMapId)
    if type(zoneUiMapId) ~= "number" or zoneUiMapId <= 0 then return nil end
    if microMapCache[zoneUiMapId] ~= nil then
        return microMapCache[zoneUiMapId]
    end
    local list = {}
    if C_Map and type(C_Map.GetMapChildrenInfo) == "function" and type(C_Map.GetMapRectOnMap) == "function" then
        local microType = (Enum and Enum.UIMapType and Enum.UIMapType.Micro) or 5
        local ok, children = pcall(C_Map.GetMapChildrenInfo, zoneUiMapId, microType, true)
        if ok and type(children) == "table" then
            for i = 1, #children do
                local ch = children[i]
                if ch and type(ch.mapID) == "number" and ch.mapID > 0 then
                    local okR, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, ch.mapID, zoneUiMapId)
                    if okR and type(minX) == "number" and type(maxX) == "number"
                        and type(minY) == "number" and type(maxY) == "number"
                        and maxX > minX and maxY > minY and (maxX - minX) < 0.85 then
                        local cname = ns.SafeString(ch.name, "")
                        table.insert(list, {
                            mapID = ch.mapID,
                            name = cname,
                            minX = minX, maxX = maxX,
                            minY = minY, maxY = maxY,
                            isCave = MatchAnyPattern(cname, CAVE_NAME_PATTERNS),
                        })
                    end
                end
            end
        end
    end
    microMapCache[zoneUiMapId] = list
    return list
end

local function MatchMicroMapAtCoord(uiMapId, x, y)
    if type(uiMapId) ~= "number" or uiMapId <= 0 or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    local list = GetZoneMicroMaps(uiMapId)
    if not list or #list == 0 then return nil end
    local pad = 0.008
    local best = nil
    local bestArea = 999999
    for i = 1, #list do
        local m = list[i]
        if m.isCave and x >= (m.minX - pad) and x <= (m.maxX + pad) and y >= (m.minY - pad) and y <= (m.maxY + pad) then
            local area = (m.maxX - m.minX) * (m.maxY - m.minY)
            if area < bestArea then
                bestArea = area
                best = m
            end
        end
    end
    return best
end

local function CheckAreaIdCaveName(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if C_Map and type(C_Map.GetAreaInfo) == "function" then
        local ok, aName = pcall(C_Map.GetAreaInfo, areaId)
        if ok and type(aName) == "string" and not ns.IsSecret(aName) and MatchAnyPattern(aName, CAVE_NAME_PATTERNS) then
            return aName
        end
    end
    return nil
end

-- Built-in Classic Small-Cave Atlas (for vanilla 1-room caves/dens/mines lacking Blizzard micro-maps!)
-- Format: [uiMapId] = { { x, y, r, name }, ... } (normalized 0..1 map coords)
local CLASSIC_SMALL_CAVES = {
    -- Darkshore (1439)
    [1439] = {
        { 0.449, 0.854, 0.022, "Blackwood Den" },
        { 0.550, 0.335, 0.025, "Cliffspring Cave" },
        { 0.506, 0.254, 0.020, "Mist's Edge Cave" },
    },
    -- Teldrassil (1438)
    [1438] = {
        { 0.570, 0.350, 0.025, "Shadowthread Cave" },
        { 0.442, 0.580, 0.026, "Ban'ethil Barrow Den" },
        { 0.545, 0.460, 0.022, "Fel Rock" },
    },
    -- Elwynn Forest (1429)
    [1429] = {
        { 0.505, 0.275, 0.028, "Echo Ridge Mine" },
        { 0.395, 0.822, 0.028, "Fargodeep Mine" },
        { 0.618, 0.540, 0.028, "Jasperlode Mine" },
    },
    -- Westfall (1436)
    [1436] = {
        { 0.440, 0.190, 0.025, "Jangolode Mine" },
        { 0.425, 0.718, 0.026, "Moonbrook Mine" },
    },
    -- Dun Morogh (1426)
    [1426] = {
        { 0.270, 0.800, 0.025, "Coldridge Valley Cave" },
        { 0.422, 0.540, 0.025, "The Grizzled Den" },
        { 0.245, 0.515, 0.026, "Frostmane Hold" },
        { 0.695, 0.555, 0.026, "Gol'Bolar Quarry Mine" },
    },
    -- Loch Modan (1432)
    [1432] = {
        { 0.355, 0.240, 0.025, "Silver Stream Mine" },
        { 0.345, 0.840, 0.024, "Stonesplinter Cave" },
        { 0.710, 0.240, 0.026, "Mo'grosh Stronghold Cave" },
    },
    -- Duskwood (1431)
    [1431] = {
        { 0.205, 0.440, 0.025, "Raven Hill Crypt" },
        { 0.240, 0.355, 0.025, "Dawning Wood Catacombs" },
        { 0.785, 0.355, 0.025, "Manor Mistmantle Cellar" },
        { 0.365, 0.820, 0.025, "Vul'Gol Ogre Mound" },
    },
    -- Redridge Mountains (1433)
    [1433] = {
        { 0.285, 0.145, 0.026, "Rethban Caverns" },
        { 0.720, 0.700, 0.024, "Render's Rock Cave" },
    },
    -- Wetlands (1437)
    [1437] = {
        { 0.625, 0.285, 0.026, "Thelgen Rock Cave" },
        { 0.460, 0.160, 0.024, "Angerfang Encampment Cave" },
    },
    -- Ashenvale (1440)
    [1440] = {
        { 0.755, 0.715, 0.025, "Warsong Lumber Cave" },
        { 0.530, 0.380, 0.024, "Greenpaw Den" },
    },
    -- Durotar (1411)
    [1411] = {
        { 0.435, 0.560, 0.026, "Burning Blade Coven" },
        { 0.545, 0.105, 0.026, "Skull Rock" },
    },
    -- Mulgore (1412)
    [1412] = {
        { 0.610, 0.475, 0.026, "Venture Co. Mine" },
        { 0.340, 0.625, 0.024, "Bael'dun Digsite Cave" },
    },
    -- The Barrens (1413)
    [1413] = {
        { 0.615, 0.045, 0.026, "Boulder Lode Mine" },
        { 0.465, 0.360, 0.028, "Wailing Caverns Exterior Cave" },
    },
    -- Tirisfal Glades (1420)
    [1420] = {
        { 0.315, 0.640, 0.026, "Night Web's Hollow" },
        { 0.525, 0.295, 0.026, "Agamand Family Crypt" },
    },
    -- Silverpine Forest (1421)
    [1421] = {
        { 0.565, 0.455, 0.026, "Deep Elem Mine" },
        { 0.365, 0.150, 0.025, "Skittering Dark Cave" },
    },
    -- Hillsbrad Foothills (1424)
    [1424] = {
        { 0.310, 0.580, 0.026, "Azurelode Mine" },
        { 0.460, 0.320, 0.025, "Yeti Cave" },
    },
    -- Stranglethorn Vale (1434)
    [1434] = {
        { 0.495, 0.075, 0.026, "Kurzen's Compound Cave" },
        { 0.420, 0.440, 0.026, "Venture Co. Mine" },
    },
    -- Feralas (1444)
    [1444] = {
        { 0.530, 0.560, 0.025, "Rage Scar Yeti Cave" },
        { 0.755, 0.620, 0.025, "Woodpaw Den" },
    },
    -- Winterspring (1452)
    [1452] = {
        { 0.680, 0.420, 0.026, "Ice Thistle Yeti Cave" },
        { 0.275, 0.350, 0.026, "Timbermaw Hold Tunnel" },
    },
}

local function MatchKnownOrDiscoveredCave(uiMapId, x, y)
    if type(uiMapId) ~= "number" or uiMapId <= 0 or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    -- 1) Built-in Classic Small-Cave Atlas
    local list = CLASSIC_SMALL_CAVES[uiMapId]
    if list then
        for i = 1, #list do
            local c = list[i]
            local dx = x - c[1]
            local dy = y - c[2]
            local r = c[3] or 0.024
            if (dx * dx + dy * dy) <= (r * r) then
                return c[4]
            end
        end
    end
    -- 2) Auto-Learned Caves discovered by the player (persisted across all characters in QuestPadDB!)
    local disc = ns.db and ns.db.discoveredCaves and ns.db.discoveredCaves[uiMapId]
    if type(disc) == "table" then
        for i = 1, #disc do
            local c = disc[i]
            if type(c) == "table" and type(c.x) == "number" and type(c.y) == "number" then
                local dx = x - c.x
                local dy = y - c.y
                local r = c.r or 0.024
                if (dx * dx + dy * dy) <= (r * r) then
                    return c.name or "Underground / Cave"
                end
            end
        end
    end
    return nil
end

function QuestData.RecordCurrentCaveIfIndoors()
    if not ns.db then return end
    if type(IsIndoors) ~= "function" or not ns.SafeBool(IsIndoors(), false) then return end
    if QuestData.IsInInstanceMap() then return end
    local subZone = (type(GetSubZoneText) == "function") and ns.SafeString(GetSubZoneText(), "") or ""
    if subZone == "" or not MatchAnyPattern(subZone, CAVE_NAME_PATTERNS) then return end
    local pos = QuestData.GetPlayerPosition()
    if not pos or not pos.uiMapId or not pos.x or not pos.y then return end

    -- Skip if already covered by built-in atlas or micro-map
    if MatchKnownOrDiscoveredCave(pos.uiMapId, pos.x, pos.y) then return end
    if MatchMicroMapAtCoord(pos.uiMapId, pos.x, pos.y) then return end

    ns.db.discoveredCaves = ns.db.discoveredCaves or {}
    local list = ns.db.discoveredCaves[pos.uiMapId]
    if type(list) ~= "table" then
        list = {}
        ns.db.discoveredCaves[pos.uiMapId] = list
    end
    table.insert(list, {
        x = math.floor(pos.x * 1000 + 0.5) / 1000,
        y = math.floor(pos.y * 1000 + 0.5) / 1000,
        r = 0.025,
        name = subZone,
    })
    locationCtxCache = {}
end

local function CheckQuestTagDungeon(questId)
    if type(questId) ~= "number" or questId <= 0 then return false, false end
    if C_QuestLog and type(C_QuestLog.GetQuestTagInfo) == "function" then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questId)
        if ok and type(info) == "table" and not ns.IsSecret(info) then
            local tid = ns.SafeNumber(info.tagID, 0)
            local tName = string.lower(ns.SafeString(info.tagName, ""))
            if tid == 62 or tid == 89 or tid == 90 or string.find(tName, "raid", 1, true) then
                return true, true
            end
            if tid == 81 or tid == 85 or string.find(tName, "dungeon", 1, true) then
                return true, false
            end
        end
    end
    return false, false
end

function QuestData.GetLocationContext(opts)
    if type(opts) ~= "table" then return nil end
    local qid = ns.SafeNumber(opts.questId, 0)
    local kind = ns.SafeString(opts.kind, "OBJECTIVE")
    local uiMapId = ns.SafeNumber(opts.uiMapId, 0)
    local x = (type(opts.x) == "number" and not ns.IsSecret(opts.x)) and opts.x or nil
    local y = (type(opts.y) == "number" and not ns.IsSecret(opts.y)) and opts.y or nil
    local areaId = ns.SafeNumber(opts.areaId, 0)
    local npcId = ns.SafeNumber(opts.npcId, 0)
    local objId = ns.SafeNumber(opts.objectId, 0)
    local extraText = ns.SafeString(opts.extraText, "")

    local rx = x and math.floor(x * 100 + 0.5) or -1
    local ry = y and math.floor(y * 100 + 0.5) or -1
    local cacheKey = string.format("%d:%s:%d:%d:%d:%d:%d:%d", qid, kind, uiMapId, rx, ry, areaId, npcId, objId)
    if extraText == "" and locationCtxCache[cacheKey] ~= nil then
        return locationCtxCache[cacheKey] or nil
    end

    local isDungeon, isRaid, dungeonName = false, false, nil
    local pinInsideDungeon = false
    local isCave, caveName = false, nil

    -- 1) Check explicit areaId / uiMapId for Dungeon
    if areaId > 0 then
        local dInfo = LookupDungeonByAreaId(areaId)
        if dInfo then
            isDungeon = true
            pinInsideDungeon = true
            dungeonName = dInfo.name
        end
    end
    if not pinInsideDungeon and uiMapId > 0 and C_Map and type(C_Map.GetMapInfo) == "function" then
        local okM, mInfo = pcall(C_Map.GetMapInfo, uiMapId)
        if okM and type(mInfo) == "table" then
            local dType = (Enum and Enum.UIMapType and Enum.UIMapType.Dungeon) or 4
            if mInfo.mapType == dType then
                isDungeon = true
                pinInsideDungeon = true
                dungeonName = dungeonName or ns.SafeString(mInfo.name, nil)
            end
        end
    end

    -- 2) Check NPC / Object spawn zoneID & spawns for Dungeon or Cave subzone
    local qObj = nil
    if qid > 0 and QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function" then
        local okQ, res = pcall(QuestieDB.GetQuest, qid)
        if okQ and type(res) == "table" then qObj = res end
    end

    local function InspectEntity(ent)
        if type(ent) ~= "table" then return end
        local zId = ns.SafeNumber(ent.zoneID, 0)
        local foundDungeonName = nil
        local hasDungeonSpawn = false
        local hasOpenWorldSpawn = false

        if type(ent.spawns) == "table" then
            for sAreaId in pairs(ent.spawns) do
                if type(sAreaId) == "number" and sAreaId > 0 then
                    local dInfo = LookupDungeonByAreaId(sAreaId)
                    if dInfo then
                        hasDungeonSpawn = true
                        foundDungeonName = foundDungeonName or dInfo.name
                    else
                        hasOpenWorldSpawn = true
                        if not isCave then
                            local cn = CheckAreaIdCaveName(sAreaId)
                            if cn then isCave = true; caveName = cn end
                        end
                    end
                end
            end
        end

        if hasDungeonSpawn and not hasOpenWorldSpawn then
            isDungeon = true
            pinInsideDungeon = true
            dungeonName = dungeonName or foundDungeonName
        elseif not hasOpenWorldSpawn and zId > 0 then
            local dInfo = LookupDungeonByAreaId(zId)
            if dInfo then
                isDungeon = true
                pinInsideDungeon = true
                dungeonName = dungeonName or dInfo.name
            elseif not isCave then
                local cn = CheckAreaIdCaveName(zId)
                if cn then isCave = true; caveName = cn end
            end
        end
    end

    if npcId > 0 and QuestieDB and type(QuestieDB.GetNPC) == "function" then
        local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
        if okN and npc then InspectEntity(npc) end
    end
    if objId > 0 and QuestieDB and type(QuestieDB.GetObject) == "function" then
        local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, objId)
        if okO and obj then InspectEntity(obj) end
    end

    -- 3) Check Quest-level Dungeon tag & zoneOrSort
    local questIsDungeon = false
    if qid > 0 then
        local tagD, tagR = CheckQuestTagDungeon(qid)
        if tagD then
            questIsDungeon = true
            isRaid = tagR
        end
        local zos = qObj and ns.SafeNumber(qObj.zoneOrSort, 0) or 0
        if zos <= 0 and QuestieDB and type(QuestieDB.QueryQuestSingle) == "function" then
            local okZ, z = pcall(QuestieDB.QueryQuestSingle, qid, "zoneOrSort")
            if okZ then zos = ns.SafeNumber(z, 0) end
        end
        if zos > 0 then
            local dInfo = LookupDungeonByAreaId(zos)
            if dInfo then
                questIsDungeon = true
                dungeonName = dungeonName or dInfo.name
            elseif not isCave and (kind == "OBJECTIVE" or kind == "SPAWN") then
                local cn = CheckAreaIdCaveName(zos)
                if cn then isCave = true; caveName = cn end
            end
        end

        -- For PICKUP/TURNIN, inspect starter/finisher NPCs/Objects if npcId wasn't explicitly passed
        if qObj and npcId <= 0 and objId <= 0 then
            if kind == "PICKUP" and qObj.Starts then
                if type(qObj.Starts.NPC) == "table" and qObj.Starts.NPC[1] and type(QuestieDB.GetNPC) == "function" then
                    local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, qObj.Starts.NPC[1])
                    if okN and npc then InspectEntity(npc) end
                elseif type(qObj.Starts.GameObject) == "table" and qObj.Starts.GameObject[1] and type(QuestieDB.GetObject) == "function" then
                    local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, qObj.Starts.GameObject[1])
                    if okO and obj then InspectEntity(obj) end
                end
            elseif kind == "TURNIN" and qObj.Finisher then
                if type(qObj.Finisher.NPC) == "table" and qObj.Finisher.NPC[1] and type(QuestieDB.GetNPC) == "function" then
                    local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, qObj.Finisher.NPC[1])
                    if okN and npc then InspectEntity(npc) end
                elseif type(qObj.Finisher.GameObject) == "table" and qObj.Finisher.GameObject[1] and type(QuestieDB.GetObject) == "function" then
                    local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, qObj.Finisher.GameObject[1])
                    if okO and obj then InspectEntity(obj) end
                end
            elseif kind == "OBJECTIVE" and type(qObj.ObjectiveData) == "table" then
                for i = 1, math.min(4, #qObj.ObjectiveData) do
                    local od = qObj.ObjectiveData[i]
                    if od then
                        if od.Type == "monster" and type(od.Id) == "number" and type(QuestieDB.GetNPC) == "function" then
                            local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, od.Id)
                            if okN and npc then InspectEntity(npc) end
                        elseif od.Type == "object" and type(od.Id) == "number" and type(QuestieDB.GetObject) == "function" then
                            local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, od.Id)
                            if okO and obj then InspectEntity(obj) end
                        elseif od.Type == "item" and type(od.Id) == "number" and type(QuestieDB.GetItem) == "function" then
                            -- Only infer Dungeon from an item objective if ALL sources are strictly inside a dungeon
                            -- (prevents trade goods like Bronze Tube from falsely tagging open-world quests as Dungeon!)
                            local okI, it = pcall(QuestieDB.GetItem, QuestieDB, od.Id)
                            if okI and it and type(it.Sources) == "table" and #it.Sources > 0 and #it.Sources <= 8 then
                                local allDungeon = true
                                local anyDungeon = false
                                local dNameFound = nil
                                for sIdx = 1, #it.Sources do
                                    local s = it.Sources[sIdx]
                                    if s and s.Vendor then
                                        allDungeon = false
                                        break
                                    end
                                    local ent = nil
                                    if s and s.Type == "monster" and type(s.Id) == "number" and type(QuestieDB.GetNPC) == "function" then
                                        local okN, n = pcall(QuestieDB.GetNPC, QuestieDB, s.Id)
                                        if okN then ent = n end
                                    elseif s and s.Type == "object" and type(s.Id) == "number" and type(QuestieDB.GetObject) == "function" then
                                        local okO, o = pcall(QuestieDB.GetObject, QuestieDB, s.Id)
                                        if okO then ent = o end
                                    end
                                    if type(ent) == "table" and type(ent.spawns) == "table" then
                                        local srcD, srcOpen = false, false
                                        for sAreaId in pairs(ent.spawns) do
                                            local di = LookupDungeonByAreaId(sAreaId)
                                            if di then
                                                srcD = true
                                                dNameFound = dNameFound or di.name
                                            else
                                                srcOpen = true
                                            end
                                        end
                                        if srcD and not srcOpen then
                                            anyDungeon = true
                                        else
                                            allDungeon = false
                                            break
                                        end
                                    else
                                        allDungeon = false
                                        break
                                    end
                                end
                                if allDungeon and anyDungeon then
                                    isDungeon = true
                                    pinInsideDungeon = true
                                    dungeonName = dungeonName or dNameFound
                                end
                            end
                        end
                    end
                    if pinInsideDungeon then break end
                end
            end
        end
    end

    if questIsDungeon then
        isDungeon = true
        if kind == "OBJECTIVE" or kind == "SPAWN" then
            pinInsideDungeon = true
        end
    end

    -- 4) If not a dungeon, check Signal 1 (Blizzard Cave Micro-Map footprint) + Signal 2 (areaId) + Signal 3 (Quest Text)
    if not isDungeon then
        if not isCave and areaId > 0 then
            local cn = CheckAreaIdCaveName(areaId)
            if cn then isCave = true; caveName = cn end
        end
        if uiMapId > 0 and x and y then
            local mm = MatchMicroMapAtCoord(uiMapId, x, y)
            if mm then
                isCave = true
                if mm.name and mm.name ~= "" then
                    caveName = mm.name
                end
            else
                local knownCave = MatchKnownOrDiscoveredCave(uiMapId, x, y)
                if knownCave then
                    isCave = true
                    caveName = knownCave
                end
            end
        end
        -- Signal 3: Objective / quest description text clues (for OBJECTIVES & SPAWNS only so outdoor town givers aren't flagged!)
        if not isCave and (kind == "OBJECTIVE" or kind == "SPAWN") then
            if extraText ~= "" and MatchAnyPattern(extraText, CAVE_TEXT_PATTERNS) then
                isCave = true
            elseif qObj then
                if type(qObj.objectivesText) == "table" then
                    for i = 1, #qObj.objectivesText do
                        if MatchAnyPattern(qObj.objectivesText[i], CAVE_TEXT_PATTERNS) then
                            isCave = true
                            break
                        end
                    end
                elseif type(qObj.objectivesText) == "string" and MatchAnyPattern(qObj.objectivesText, CAVE_TEXT_PATTERNS) then
                    isCave = true
                end
                if not isCave and type(qObj.ObjectiveData) == "table" then
                    for i = 1, #qObj.ObjectiveData do
                        if MatchAnyPattern(qObj.ObjectiveData[i] and qObj.ObjectiveData[i].Text, CAVE_TEXT_PATTERNS) then
                            isCave = true
                            break
                        end
                    end
                end
            end
        end
    end

    local isBattleground = false
    if dungeonName then
        local dnLow = string.lower(dungeonName)
        if string.find(dnLow, "warsong gulch", 1, true)
            or string.find(dnLow, "arathi basin", 1, true)
            or string.find(dnLow, "alterac valley", 1, true)
            or string.find(dnLow, "eye of the storm", 1, true)
            or string.find(dnLow, "strand of the ancients", 1, true)
            or string.find(dnLow, "isle of conquest", 1, true)
            or string.find(dnLow, "battleground", 1, true) then
            isBattleground = true
        end
    end
    if not isBattleground and qObj and ns.SafeNumber(qObj.zoneOrSort, 0) == -25 then
        isBattleground = true
        isDungeon = true
    end

    local result = nil
    if isDungeon then
        local dLabel
        local shortTag
        local k
        local colHex = "|cffb49bff"
        if isBattleground then
            k = "PVP"
            shortTag = "PvP"
            colHex = "|cffff6666"
            dLabel = dungeonName and ("Battleground — " .. dungeonName) or "PvP Battleground"
        elseif isRaid then
            k = "RAID"
            shortTag = "Raid"
            dLabel = dungeonName and ("Raid — " .. dungeonName) or "Raid Instance"
        elseif pinInsideDungeon then
            k = "DUNGEON"
            shortTag = "Dungeon"
            dLabel = dungeonName and ("Dungeon — " .. dungeonName) or "Inside Dungeon"
        else
            k = "DUNGEON_QUEST"
            shortTag = "Dungeon Quest"
            dLabel = dungeonName and ("Dungeon Quest — " .. dungeonName) or "Dungeon Quest"
        end
        result = {
            kind = k,
            isDungeon = not isBattleground,
            isBattleground = isBattleground,
            isRaid = isRaid,
            isCave = false,
            pinInsideDungeon = pinInsideDungeon,
            dungeonName = dungeonName,
            label = dLabel,
            shortTag = shortTag,
            badgeType = isBattleground and "PVP" or "DUNGEON",
            colorHex = colHex,
        }
    elseif isCave then
        result = {
            kind = "CAVE",
            isDungeon = false,
            isRaid = false,
            isCave = true,
            caveName = caveName,
            label = (caveName and caveName ~= "") and ("Underground / Cave — " .. caveName) or "Underground / Cave",
            shortTag = "Cave",
            badgeType = "CAVE",
            colorHex = "|cffffbe44",
        }
    end

    if extraText == "" then
        locationCtxCache[cacheKey] = result or false
    end
    return result
end

function QuestData.CheckPointCave(uiMapId, x, y)
    if type(uiMapId) ~= "number" or uiMapId <= 0 or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    local mm = MatchMicroMapAtCoord(uiMapId, x, y)
    if mm then
        return (mm.name and mm.name ~= "") and mm.name or "Cave"
    end
    return MatchKnownOrDiscoveredCave(uiMapId, x, y)
end

function QuestData.FormatLocationTooltipLine(loc)
    if type(loc) ~= "table" or not loc.label then return nil end
    return "|cff8899aaLocation:|r " .. (loc.colorHex or "|cffffffff") .. loc.label .. "|r"
end

function QuestData.FormatLocationTag(loc)
    if type(loc) ~= "table" or not loc.shortTag then return "" end
    local tag = loc.shortTag
    if tag == "Dungeon Quest" then tag = "Dungeon" end
    return (loc.colorHex or "|cffffffff") .. "[" .. tag .. "]|r"
end

--------------------------------------------------------------------------------
-- Quest 3D Model & Item Icon Resolver (Mob, Item, Quest Giver & Turn-In NPCs!)
--------------------------------------------------------------------------------
local questVisualsCache = {}

function QuestData.GetItemIcon(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then return nil end
    if C_Item and type(C_Item.GetItemIconByID) == "function" then
        local ok, tex = pcall(C_Item.GetItemIconByID, itemId)
        if ok and tex and not ns.IsSecret(tex) then
            return tex
        end
    end
    if type(GetItemInfoInstant) == "function" then
        local ok, _, _, _, _, tex = pcall(GetItemInfoInstant, itemId)
        if ok and tex and not ns.IsSecret(tex) then
            return tex
        end
    end
    return nil
end

function QuestData.GetItemIconTag(itemId, size)
    local tex = QuestData.GetItemIcon(itemId)
    if not tex then return "" end
    local sz = size or 14
    return string.format("|T%s:%d:%d:0:0:64:64:4:60:4:60|t ", tostring(tex), sz, sz)
end

local function BuildNpcVisualEntry(npcId, role, roleColor)
    if type(npcId) ~= "number" or npcId <= 0 then return nil end
    local info = QuestData.GetNPCInfo(npcId)
    if not info then return nil end
    return {
        npcId = npcId,
        name = info.name or ("NPC #" .. npcId),
        role = role,
        roleColor = roleColor or { 0.31, 0.82, 1.0 },
        levelText = info.levelText or "",
        rankLabel = info.rankLabel or "",
        friendly = info.friendly,
    }
end

function QuestData.GetQuestVisuals(questId, isComplete, kindHint)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    local key = tostring(questId) .. ":" .. (isComplete and "1" or "0") .. ":" .. tostring(kindHint or "")
    if questVisualsCache[key] ~= nil then
        return questVisualsCache[key] or nil
    end

    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function") then
        return nil
    end
    local okQ, q = pcall(QuestieDB.GetQuest, questId)
    if not okQ or type(q) ~= "table" then
        questVisualsCache[key] = false
        return nil
    end

    local intel = QuestData.GetQuestIntel(questId)
    local starterNpc = nil
    if q.Starts and type(q.Starts.NPC) == "table" and q.Starts.NPC[1] then
        starterNpc = BuildNpcVisualEntry(q.Starts.NPC[1], "QUEST GIVER", { 1.0, 0.83, 0.28 })
    end
    local finisherNpc = nil
    if q.Finisher and type(q.Finisher.NPC) == "table" and q.Finisher.NPC[1] then
        finisherNpc = BuildNpcVisualEntry(q.Finisher.NPC[1], "TURN-IN NPC", { 0.0, 1.0, 0.59 })
    end

    -- Gather target mobs, items, and world objects from ObjectiveData
    local targetMob = nil
    local items = {}
    local seenItems = {}
    local function AddItem(itemId, fallbackName, role)
        if type(itemId) ~= "number" or itemId <= 0 or seenItems[itemId] or #items >= 5 then return end
        seenItems[itemId] = true
        local icon = QuestData.GetItemIcon(itemId) or 134400
        local nm = ns.SafeString(fallbackName, "")
        if nm == "" and type(QuestieDB.QueryItemSingle) == "function" then
            local okI, qn = pcall(QuestieDB.QueryItemSingle, itemId, "name")
            if okI and type(qn) == "string" and qn ~= "" then nm = qn end
        end
        if nm == "" and C_Item and type(C_Item.GetItemInfo) == "function" then
            local okC, cn = pcall(C_Item.GetItemInfo, itemId)
            if okC and type(cn) == "string" and not ns.IsSecret(cn) then nm = cn end
        end
        table.insert(items, {
            itemId = itemId,
            name = nm ~= "" and nm or ("Item #" .. itemId),
            icon = icon,
            role = role or "QUEST ITEM",
        })
    end

    local firstObj = nil
    if type(q.ObjectiveData) == "table" then
        for i = 1, #q.ObjectiveData do
            local od = q.ObjectiveData[i]
            if od then
                if od.Type == "monster" and type(od.Id) == "number" and not targetMob then
                    targetMob = BuildNpcVisualEntry(od.Id, "TARGET MOB", { 1.0, 0.45, 0.36 })
                elseif od.Type == "killcredit" and not targetMob then
                    local cid = (type(od.RootId) == "number" and od.RootId > 0) and od.RootId
                        or (type(od.IdList) == "table" and od.IdList[1]) or nil
                    if cid then
                        targetMob = BuildNpcVisualEntry(cid, "TARGET MOB", { 1.0, 0.45, 0.36 })
                    end
                elseif od.Type == "item" and type(od.Id) == "number" then
                    AddItem(od.Id, od.Text, "LOOT ITEM")
                elseif od.Type == "object" and type(od.Id) == "number" and not firstObj then
                    local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, od.Id)
                    firstObj = {
                        objId = od.Id,
                        name = (okO and obj and ns.SafeString(obj.name, "")) or ns.SafeString(od.Text, "Quest Object"),
                        role = "OBJECT",
                    }
                end
                if od.ItemSourceId then
                    AddItem(od.ItemSourceId, "", "USE ITEM")
                end
            end
        end
    end

    -- Also include usable quest items & quest-starter items
    if q.SpellItemId then AddItem(q.SpellItemId, "", "USE ITEM") end
    if type(q.sourceItemId) == "number" and q.sourceItemId > 0 then
        AddItem(q.sourceItemId, "", "QUEST ITEM")
    end
    if type(q.requiredSourceItems) == "table" then
        for _, id in pairs(q.requiredSourceItems) do
            AddItem(id, "", "QUEST ITEM")
        end
    end
    if q.Starts and type(q.Starts.Item) == "table" and q.Starts.Item[1] then
        AddItem(q.Starts.Item[1], "", "STARTS QUEST")
    end

    -- Fallback object from Starts/Finisher GameObject if needed
    if not firstObj then
        local objId = nil
        local objRole = "OBJECT"
        if kindHint == "PICKUP" and q.Starts and type(q.Starts.GameObject) == "table" and q.Starts.GameObject[1] then
            objId = q.Starts.GameObject[1]
            objRole = "QUEST OBJECT"
        elseif (isComplete or kindHint == "TURNIN") and q.Finisher and type(q.Finisher.GameObject) == "table" and q.Finisher.GameObject[1] then
            objId = q.Finisher.GameObject[1]
            objRole = "TURN-IN OBJECT"
        end
        if objId then
            local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, objId)
            firstObj = {
                objId = objId,
                name = (okO and obj and ns.SafeString(obj.name, "")) or "Quest Object",
                role = objRole,
            }
        end
    end

    -- Top drop mob for item-collection quests when there's no direct slay objective
    local dropMob = nil
    if intel and intel.itemDrops and #intel.itemDrops > 0 then
        for d = 1, #intel.itemDrops do
            local srcs = intel.itemDrops[d].sources
            if type(srcs) == "table" then
                for s = 1, #srcs do
                    local src = srcs[s]
                    if src and (src.type == "monster" or src.type == "vendor") and type(src.id) == "number" then
                        local isVend = (src.isVendor or src.type == "vendor") and true or false
                        local roleStr = isVend and "VENDOR" or "DROPS ITEM"
                        local col = isVend and { 0.0, 1.0, 0.59 } or { 0.31, 0.82, 1.0 }
                        dropMob = BuildNpcVisualEntry(src.id, roleStr, col)
                        if dropMob then break end
                    end
                end
            end
            if dropMob then break end
        end
    end

    -- Pick the most contextually useful primary 3D NPC/Mob
    local primaryNpc = nil
    if kindHint == "PICKUP" then
        primaryNpc = starterNpc or finisherNpc or targetMob or dropMob
    elseif isComplete or kindHint == "TURNIN" then
        primaryNpc = finisherNpc or starterNpc or targetMob or dropMob
    else
        primaryNpc = targetMob or dropMob or finisherNpc or starterNpc
    end

    local vis = {
        questId = questId,
        primaryNpc = primaryNpc,
        starterNpc = starterNpc,
        finisherNpc = finisherNpc,
        targetMob = targetMob,
        dropMob = dropMob,
        items = items,
        object = firstObj,
    }
    questVisualsCache[key] = vis
    return vis
end

--------------------------------------------------------------------------------
-- Active Quests Snapshot (Distance-Sorted, Always Safe via C_QuestLog)
--------------------------------------------------------------------------------
function QuestData.InvalidateCaches()
    lastActiveScan = 0
    lastRadarScan = 0
    questIntelCache = {}
    questVisualsCache = {}
    locationCtxCache = {}
end

function QuestData.GetActiveQuests(forceRefresh)
    local now = GetTime and GetTime() or 0
    if not forceRefresh and (now - lastActiveScan) < 0.75 and #activeQuestsCache > 0 then
        return activeQuestsCache
    end

    local list = {}
    local byId = {}
    if not (C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == "function" and type(C_QuestLog.GetInfo) == "function") then
        activeQuestsCache = list
        activeById = byId
        lastActiveScan = now
        return list
    end

    local playerPos = QuestData.GetPlayerPosition()
    local numEntries = ns.SafeNumber(C_QuestLog.GetNumQuestLogEntries(), 0)
    local currentHeader = ""

    for i = 1, numEntries do
        local info = C_QuestLog.GetInfo(i)
        if info and not ns.IsSecret(info) then
            if info.isHeader then
                currentHeader = ns.SafeString(info.title, "")
            elseif not info.isHidden and info.questID and not ns.IsSecret(info.questID) and info.questID > 0 then
                local qid = info.questID
                local title = ns.SafeString(info.title, "Quest #" .. tostring(qid))
                local level = ns.SafeNumber(info.level, 1)
                local isComplete = false
                if type(C_QuestLog.IsComplete) == "function" then
                    isComplete = ns.SafeBool(C_QuestLog.IsComplete(qid), false)
                end
                local isFailed = false
                if type(C_QuestLog.IsFailed) == "function" then
                    isFailed = ns.SafeBool(C_QuestLog.IsFailed(qid), false)
                end

                local objectives = {}
                local doneCount, totalCount = 0, 0
                local rawObjs = (type(C_QuestLog.GetQuestObjectives) == "function") and C_QuestLog.GetQuestObjectives(qid) or nil
                if type(rawObjs) == "table" then
                    for oIdx = 1, #rawObjs do
                        local o = rawObjs[oIdx]
                        if o and not ns.IsSecret(o) then
                            local txt = ns.SafeString(o.text, "")
                            if txt ~= "" then
                                local fin = ns.SafeBool(o.finished, false)
                                local ful = ns.SafeNumber(o.numFulfilled, 0)
                                local req = ns.SafeNumber(o.numRequired, 1)
                                totalCount = totalCount + 1
                                if fin then doneCount = doneCount + 1 end
                                table.insert(objectives, {
                                    text = txt,
                                    finished = fin,
                                    numFulfilled = ful,
                                    numRequired = req,
                                    type = ns.SafeString(o.type, ""),
                                })
                            end
                        end
                    end
                end
                if totalCount > 0 and doneCount == totalCount and not isFailed then
                    isComplete = true
                end

                local target, usedQuestie = ResolveQuestTarget(qid, isComplete, objectives, playerPos)
                local dist = (target and target.dist) or 999999
                local progressSummary
                if isFailed then
                    progressSummary = "|cffff5555Failed|r"
                elseif isComplete then
                    local finName = (target and target.targetName) or "Quest Giver"
                    progressSummary = "|cff00ff96Ready to Turn In|r (" .. ns.Truncate(finName, 22) .. ")"
                elseif totalCount > 0 then
                    -- Pick first unfinished objective text
                    local firstLine = objectives[1].text
                    for k = 1, #objectives do
                        if not objectives[k].finished then
                            firstLine = objectives[k].text
                            break
                        end
                    end
                    progressSummary = firstLine
                else
                    progressSummary = "Complete objective"
                end

                local pushable = false
                if type(C_QuestLog.IsPushableQuest) == "function" then
                    pushable = ns.SafeBool(C_QuestLog.IsPushableQuest(qid), false)
                end

                local entry = {
                    questId = qid,
                    logIndex = i,
                    title = title,
                    level = level,
                    header = currentHeader,
                    isComplete = isComplete,
                    isFailed = isFailed,
                    objectives = objectives,
                    doneCount = doneCount,
                    totalCount = totalCount,
                    progressSummary = progressSummary,
                    target = target,
                    dist = dist,
                    zoneName = (target and target.zoneName and target.zoneName ~= "" and target.zoneName) or currentHeader,
                    usedQuestie = usedQuestie,
                    isPushable = pushable,
                }
                table.insert(list, entry)
                byId[qid] = entry
            end
        end
    end

    -- Sort closest first; pinned quest stays highlighted in UI, closest objective/turn-in first
    table.sort(list, function(a, b)
        if a.dist ~= b.dist then
            return a.dist < b.dist
        end
        if a.isComplete ~= b.isComplete then
            return a.isComplete
        end
        return a.title < b.title
    end)

    activeQuestsCache = list
    activeById = byId
    lastActiveScan = now

    -- Auto-clear pinned quest if it left the quest log
    if ns.charDb and ns.charDb.pinnedQuestId and not byId[ns.charDb.pinnedQuestId] then
        ns.charDb.pinnedQuestId = nil
    end

    return list
end

function QuestData.GetQuestById(questId)
    if not questId then return nil end
    if lastActiveScan == 0 then
        QuestData.GetActiveQuests(true)
    end
    return activeById[questId]
end

--------------------------------------------------------------------------------
-- Pinning & Live Compass Target Selection
--------------------------------------------------------------------------------
local suppressSuperTrackSync = false

function QuestData.PinQuest(questId)
    if not ns.charDb then return end
    ns.charDb.pinnedQuestId = questId
    ns.charDb.pinnedWaypoint = nil
    if questId and not ns.InCombat() and C_SuperTrack and type(C_SuperTrack.SetSuperTrackedQuestID) == "function" then
        suppressSuperTrackSync = true
        pcall(C_SuperTrack.SetSuperTrackedQuestID, questId)
        suppressSuperTrackSync = false
    end
    ns.FireCallback("PIN_CHANGED")
end

local suppressUserWpSync = false

function QuestData.PinWaypoint(wp)
    if not ns.charDb or type(wp) ~= "table" then return end
    ns.charDb.pinnedQuestId = nil
    ns.charDb.pinnedWaypoint = {
        uiMapId = wp.uiMapId,
        x = wp.x,
        y = wp.y,
        title = wp.title,
        subtext = wp.subtext,
        kind = wp.kind or "PICKUP",
        questId = wp.questId,
        zoneName = wp.zoneName,
        isParty = wp.isParty and true or false,
    }
    ns.FireCallback("PIN_CHANGED")
end

-- Place a custom user GPS map marker anywhere on a zone or continent map!
function QuestData.SetCustomMapPin(uiMapId, x, y, label, fromBlizzEvent)
    if not uiMapId or type(x) ~= "number" or type(y) ~= "number" then return false end
    local nx, ny = x, y
    if nx > 1.0 or ny > 1.0 then
        nx = nx / 100.0
        ny = ny / 100.0
    end
    nx = ns.Clamp(nx, 0.005, 0.995)
    ny = ns.Clamp(ny, 0.005, 0.995)

    -- If dropped on a zoomed-out Continent map (1415/1414), auto-resolve the exact child zone under the cursor!
    if C_Map and type(C_Map.GetMapInfoAtPosition) == "function" and type(C_Map.GetMapRectOnMap) == "function" then
        local okI, mInfo = pcall(C_Map.GetMapInfo, uiMapId)
        local mt = okI and mInfo and mInfo.mapType
        local contType = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
        if mt == contType then
            local okC, child = pcall(C_Map.GetMapInfoAtPosition, uiMapId, nx, ny)
            if okC and child and child.mapID and child.mapID ~= uiMapId then
                local okR, a1, a2, b1, b2 = pcall(C_Map.GetMapRectOnMap, child.mapID, uiMapId)
                if okR and type(a1) == "number" and not ns.IsSecret(a1)
                    and type(a2) == "number" and not ns.IsSecret(a2)
                    and type(b1) == "number" and not ns.IsSecret(b1)
                    and type(b2) == "number" and not ns.IsSecret(b2)
                    and (a2 > a1) and (b2 > b1) then
                    uiMapId = child.mapID
                    nx = ns.Clamp((nx - a1) / (a2 - a1), 0.005, 0.995)
                    ny = ns.Clamp((ny - b1) / (b2 - b1), 0.005, 0.995)
                end
            end
        end
    end

    local zName = GetMapName(uiMapId)
    local title = (type(label) == "string" and label ~= "") and label or "Custom Map Pin"
    local sub = string.format("%s (%.1f, %.1f)", zName ~= "" and zName or "Map", nx * 100, ny * 100)

    QuestData.PinWaypoint({
        uiMapId = uiMapId,
        x = nx,
        y = ny,
        title = title,
        subtext = sub,
        kind = "CUSTOM",
        zoneName = zName,
    })

    -- Mirror cleanly to Blizzard's native User Waypoint if supported on this map
    if not fromBlizzEvent and C_Map and type(C_Map.SetUserWaypoint) == "function"
        and UiMapPoint and type(UiMapPoint.CreateFromCoordinates) == "function" then
        local canSet = true
        if type(C_Map.CanSetUserWaypointOnMap) == "function" then
            local okCan, res = pcall(C_Map.CanSetUserWaypointOnMap, uiMapId)
            canSet = okCan and ns.SafeBool(res, false)
        end
        if canSet then
            suppressUserWpSync = true
            pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(uiMapId, nx, ny))
            if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
            suppressUserWpSync = false
        end
    end

    ns.PlayClickSound(true)
    ns.Print(string.format("GPS Map Pin set: |cff4fd1ff%s|r — %s", title, sub))
    return true
end

function QuestData.ClearPin()
    if not ns.charDb then return end
    local wasCustom = ns.charDb.pinnedWaypoint and ns.charDb.pinnedWaypoint.kind == "CUSTOM"
    ns.charDb.pinnedQuestId = nil
    ns.charDb.pinnedWaypoint = nil
    if wasCustom and C_Map and type(C_Map.ClearUserWaypoint) == "function" and type(C_Map.HasUserWaypoint) == "function" then
        local okH, hasWp = pcall(C_Map.HasUserWaypoint)
        if okH and ns.SafeBool(hasWp, false) then
            suppressUserWpSync = true
            pcall(C_Map.ClearUserWaypoint)
            suppressUserWpSync = false
        end
    end
    ns.FireCallback("PIN_CHANGED")
end

-- Automatically follow Blizzard's native World Map Pins (Ctrl + Left-Click or Map Pin button!)
ns.RegisterEvent("USER_WAYPOINT_UPDATED", function()
    if suppressUserWpSync then return end
    if not (C_Map and type(C_Map.HasUserWaypoint) == "function" and type(C_Map.GetUserWaypoint) == "function") then
        return
    end
    local okH, hasWp = pcall(C_Map.HasUserWaypoint)
    if okH and ns.SafeBool(hasWp, false) then
        local okP, pt = pcall(C_Map.GetUserWaypoint)
        if okP and type(pt) == "table" and pt.uiMapID and pt.position then
            local px, py
            if type(pt.position.GetXY) == "function" then
                px, py = pt.position:GetXY()
            else
                px, py = pt.position.x, pt.position.y
            end
            px = ns.SafeNumber(px, nil)
            py = ns.SafeNumber(py, nil)
            if px and py then
                QuestData.SetCustomMapPin(pt.uiMapID, px, py, "Map Pin", true)
            end
        end
    elseif ns.charDb and ns.charDb.pinnedWaypoint and ns.charDb.pinnedWaypoint.kind == "CUSTOM" then
        ns.charDb.pinnedWaypoint = nil
        ns.FireCallback("PIN_CHANGED")
    end
end)

-- Controller-friendly 1-button Cycle Pinned Quest (cycles through closest active quests!)
function QuestData.CyclePinnedQuest()
    local quests = QuestData.GetActiveQuests(false)
    if #quests == 0 then
        ns.Print("|cffffcc00No active quests to pin.|r")
        return nil
    end
    local curId = QuestData.GetPinnedQuestId()
    local nextIdx = 1
    if curId then
        for i = 1, #quests do
            if quests[i].questId == curId then
                nextIdx = (i % #quests) + 1
                break
            end
        end
    end
    local target = quests[nextIdx]
    if target then
        QuestData.PinQuest(target.questId)
        ns.Print(string.format("Pinned [%d] |cff4fd1ff%s|r (%s)", target.level or 0, target.title, ns.FormatYards(target.dist)))
        return target.questId
    end
    return nil
end

function QuestData.GetPinnedQuestId()
    return ns.charDb and ns.charDb.pinnedQuestId or nil
end

-- Gather up to `maxAreas` distinct alternate objective spawn clusters for multi-area quests
-- (e.g. kill/collect mobs that spawn in 2-3 separate camps or mines!) so GPS can draw branch paths.
function QuestData.GetAlternateObjectiveAreas(questId, primaryCont, primaryWx, primaryWy, playerWx, playerWy, maxAreas)
    maxAreas = maxAreas or 2
    if not questId or questId <= 0 or (primaryCont ~= 0 and primaryCont ~= 1) then return nil end
    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function") then return nil end
    if not (ns.NavRouter and ns.NavRouter.MapPosToWorld) then return nil end

    local q = activeById[questId]
    if q and q.isComplete then return nil end
    local okQ, qObj = pcall(QuestieDB.GetQuest, questId)
    if not okQ or type(qObj) ~= "table" or type(qObj.ObjectiveData) ~= "table" then return nil end

    local rawPts = {}
    local function PushSpawns(spawns)
        if type(spawns) ~= "table" then return end
        for areaId, coords in pairs(spawns) do
            if type(coords) == "table" then
                local uMap = AreaIdToUiMapId(areaId)
                if uMap and uMap > 0 then
                    -- Sample up to 24 points per zone/entity for speed while preserving full spread
                    local step = math.max(1, math.floor(#coords / 24))
                    for k = 1, #coords, step do
                        local pair = coords[k]
                        if type(pair) == "table" and pair[1] and pair[2] and pair[1] >= 0 and pair[2] >= 0 then
                            local mx, my = pair[1] / 100.0, pair[2] / 100.0
                            local c, wx, wy = ns.NavRouter.MapPosToWorld(uMap, mx, my)
                            if c == primaryCont and wx and wy then
                                rawPts[#rawPts + 1] = { map = c, x = wx, y = wy, uiMapId = uMap, mx = mx, my = my }
                            end
                        end
                    end
                end
            end
        end
    end

    local function PushNpcIds(idList)
        if type(idList) ~= "table" or type(QuestieDB.GetNPC) ~= "function" then return end
        for i = 1, #idList do
            local id = idList[i]
            if type(id) == "number" and id > 0 then
                local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, id)
                if okN and npc and npc.spawns then PushSpawns(npc.spawns) end
            end
        end
    end

    local function PushObjIds(idList)
        if type(idList) ~= "table" or type(QuestieDB.GetObject) ~= "function" then return end
        for i = 1, #idList do
            local id = idList[i]
            if type(id) == "number" and id > 0 then
                local okO, obj = pcall(QuestieDB.GetObject, QuestieDB, id)
                if okO and obj and obj.spawns then PushSpawns(obj.spawns) end
            end
        end
    end

    local sameCount = (q and q.objectives and #q.objectives == #qObj.ObjectiveData)
    for idx = 1, #qObj.ObjectiveData do
        local skip = sameCount and q.objectives[idx] and q.objectives[idx].finished
        if not skip then
            local od = qObj.ObjectiveData[idx]
            if od then
                if od.Type == "monster" and od.Id then
                    PushNpcIds({ od.Id })
                elseif od.Type == "object" and od.Id then
                    PushObjIds({ od.Id })
                elseif od.Type == "killcredit" and type(od.IdList) == "table" then
                    PushNpcIds(od.IdList)
                elseif od.Type == "item" and od.Id and type(QuestieDB.GetItem) == "function" then
                    local okI, item = pcall(QuestieDB.GetItem, QuestieDB, od.Id)
                    if okI and item and type(item.Sources) == "table" then
                        for s = 1, #item.Sources do
                            local src = item.Sources[s]
                            if src and src.Id then
                                if src.Type == "monster" then PushNpcIds({ src.Id })
                                elseif src.Type == "object" then PushObjIds({ src.Id }) end
                            end
                        end
                    end
                elseif od.Type == "event" and type(od.Coordinates) == "table" then
                    PushSpawns(od.Coordinates)
                end
            end
        end
    end

    if #rawPts < 2 then return nil end

    -- Cluster spawn points in world space (~220 yd radius) so separate camps/mines form distinct areas
    local clusters = {}
    local r2 = 220 * 220
    for i = 1, #rawPts do
        local p = rawPts[i]
        local assigned = nil
        for ci = 1, #clusters do
            local cl = clusters[ci]
            local dx = p.x - cl.cx
            local dy = p.y - cl.cy
            if (dx * dx + dy * dy) <= r2 then
                assigned = cl
                break
            end
        end
        if assigned then
            local n = #assigned.pts + 1
            assigned.pts[n] = p
            assigned.sumX = assigned.sumX + p.x
            assigned.sumY = assigned.sumY + p.y
            assigned.cx = assigned.sumX / n
            assigned.cy = assigned.sumY / n
        else
            clusters[#clusters + 1] = { cx = p.x, cy = p.y, sumX = p.x, sumY = p.y, pts = { p } }
        end
    end

    if #clusters <= 1 then return nil end

    -- Keep distinct clusters well separated from the primary target (>= 195 yd) and snap to a real spawn inside each cluster
    local alts = {}
    local minPrimarySep2 = 195 * 195
    for ci = 1, #clusters do
        local cl = clusters[ci]
        -- Snap to real spawn nearest cluster center
        local bestP = cl.pts[1]
        local bestD2 = 1e18
        for k = 1, #cl.pts do
            local pt = cl.pts[k]
            local d2 = (pt.x - cl.cx) ^ 2 + (pt.y - cl.cy) ^ 2
            if d2 < bestD2 then
                bestD2 = d2
                bestP = pt
            end
        end
        local sep2 = (bestP.x - primaryWx) ^ 2 + (bestP.y - primaryWy) ^ 2
        if sep2 >= minPrimarySep2 then
            local dPlayer = (playerWx and playerWy) and math.sqrt((bestP.x - playerWx) ^ 2 + (bestP.y - playerWy) ^ 2) or 0
            local locKind = (QuestData.CheckPointCave and QuestData.CheckPointCave(bestP.uiMapId, bestP.mx, bestP.my)) and "CAVE" or nil
            alts[#alts + 1] = {
                map = bestP.map,
                x = bestP.x,
                y = bestP.y,
                uiMapId = bestP.uiMapId,
                mx = bestP.mx,
                my = bestP.my,
                locKind = locKind,
                distPlayer = dPlayer,
            }
        end
    end

    if #alts == 0 then return nil end
    table.sort(alts, function(a, b) return a.distPlayer < b.distPlayer end)
    while #alts > maxAreas do
        alts[#alts] = nil
    end
    return alts
end

-- Extract automatic Escort Quest path from runtime QuestieDB:
-- 1) Prefers exact NPC waypoints (`npc.waypoints`) when present in QuestieDB,
-- 2) Otherwise returns Escort Start (starter NPC) -> Escort Finish (`triggerEnd` / finisher) so NavRouter traces the road!
function QuestData.GetEscortPath(questId)
    if not questId or questId <= 0 then return nil end
    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function") then return nil end
    if not (ns.NavRouter and ns.NavRouter.MapPosToWorld) then return nil end

    local okQ, qObj = pcall(QuestieDB.GetQuest, questId)
    if not okQ or type(qObj) ~= "table" then return nil end

    local starterNpcs = qObj.Starts and qObj.Starts.NPC
    local startMap, startX, startY, npcName = nil, nil, nil, nil

    if type(starterNpcs) == "table" and type(QuestieDB.GetNPC) == "function" then
        for i = 1, #starterNpcs do
            local npcId = starterNpcs[i]
            if type(npcId) == "number" and npcId > 0 then
                local okN, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
                if okN and type(npc) == "table" then
                    npcName = npcName or ns.SafeString(npc.name, "Escort NPC")
                    -- 1) Direct stored waypoint path on the escort NPC!
                    if type(npc.waypoints) == "table" then
                        local bestPts, bestCont = nil, nil
                        for areaId, paths in pairs(npc.waypoints) do
                            local uMap = AreaIdToUiMapId(areaId)
                            if uMap and uMap > 0 and type(paths) == "table" then
                                for pIdx = 1, #paths do
                                    local path = paths[pIdx]
                                    if type(path) == "table" and #path >= 2 then
                                        local wPts = {}
                                        local cont = nil
                                        for k = 1, #path do
                                            local pair = path[k]
                                            if type(pair) == "table" and pair[1] and pair[2] and pair[1] >= 0 and pair[2] >= 0 then
                                                local c, wx, wy = ns.NavRouter.MapPosToWorld(uMap, pair[1] / 100.0, pair[2] / 100.0)
                                                if c and wx and wy then
                                                    cont = cont or c
                                                    if c == cont then
                                                        wPts[#wPts + 1] = { x = wx, y = wy }
                                                    end
                                                end
                                            end
                                        end
                                        if #wPts >= 2 and (not bestPts or #wPts > #bestPts) then
                                            bestPts = wPts
                                            bestCont = cont
                                        end
                                    end
                                end
                            end
                        end
                        if bestPts and bestCont ~= nil then
                            return { kind = "WAYPOINTS", map = bestCont, points = bestPts, npcName = npcName }
                        end
                    end

                    -- Record escort start spawn coordinate as fallback
                    if not startMap and type(npc.spawns) == "table" then
                        for areaId, coords in pairs(npc.spawns) do
                            local uMap = AreaIdToUiMapId(areaId)
                            if uMap and uMap > 0 and type(coords) == "table" and coords[1] then
                                local p = coords[1]
                                if type(p) == "table" and p[1] and p[2] and p[1] >= 0 and p[2] >= 0 then
                                    local c, wx, wy = ns.NavRouter.MapPosToWorld(uMap, p[1] / 100.0, p[2] / 100.0)
                                    if c and wx and wy then
                                        startMap, startX, startY = c, wx, wy
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2) Fallback: Escort Start (starter NPC) -> Escort Finish (`triggerEnd` event coordinate)
    local endMap, endX, endY = nil, nil, nil
    if type(qObj.ObjectiveData) == "table" then
        for i = 1, #qObj.ObjectiveData do
            local od = qObj.ObjectiveData[i]
            if od and od.Type == "event" and not od.IsExtra and type(od.Coordinates) == "table" then
                for areaId, coords in pairs(od.Coordinates) do
                    local uMap = AreaIdToUiMapId(areaId)
                    if uMap and uMap > 0 and type(coords) == "table" and coords[1] then
                        local p = coords[1]
                        if type(p) == "table" and p[1] and p[2] and p[1] >= 0 and p[2] >= 0 then
                            local c, wx, wy = ns.NavRouter.MapPosToWorld(uMap, p[1] / 100.0, p[2] / 100.0)
                            if c and wx and wy then
                                endMap, endX, endY = c, wx, wy
                                break
                            end
                        end
                    end
                end
                if endMap ~= nil then break end
            end
        end
    end

    if startMap ~= nil and endMap ~= nil and startMap == endMap then
        local d2 = (endX - startX) ^ 2 + (endY - startY) ^ 2
        if d2 >= 45 * 45 then
            return {
                kind = "ENDPOINTS",
                map = startMap,
                startX = startX, startY = startY,
                endX = endX, endY = endY,
                npcName = npcName or "Escort",
            }
        end
    end
    return nil
end

-- Extract hidden intermediate step hint from QuestieDB `extraObjectives` (e.g. "Use item at altar", "Click hidden trigger")
function QuestData.GetQuestExtraStepHint(questId)
    if not questId or questId <= 0 then return nil end
    if not (QuestData.IsQuestieReady() and QuestieDB and type(QuestieDB.GetQuest) == "function") then return nil end
    local okQ, qObj = pcall(QuestieDB.GetQuest, questId)
    if not okQ or type(qObj) ~= "table" or type(qObj.ExtraObjectives) ~= "table" then return nil end
    for _, eo in pairs(qObj.ExtraObjectives) do
        if type(eo) == "table" and type(eo[3]) == "string" and eo[3] ~= "" then
            local hint = ns.SafeString(eo[3], "")
            if hint ~= "" then
                return hint
            end
        end
    end
    return nil
end

function QuestData.GetPinnedWaypoint()
    return ns.charDb and ns.charDb.pinnedWaypoint or nil
end

function QuestData.GetCompassTarget(playerPos)
    playerPos = playerPos or QuestData.GetPlayerPosition()

    -- 1) Explicit Nearby Radar Waypoint Pin (e.g. a '!' pickup NPC)
    local wp = ns.charDb and ns.charDb.pinnedWaypoint
    if wp and wp.uiMapId and wp.x and wp.y then
        -- If the player already accepted this pickup quest, auto-promote pin to the active quest!
        if wp.kind == "PICKUP" and wp.questId then
            QuestData.GetActiveQuests(false)
            if activeById[wp.questId] then
                QuestData.PinQuest(wp.questId)
                wp = nil
            end
        end
        if wp then
            local dist, bearing, sameCont = 999999, nil, false
            if playerPos then
                dist, bearing, sameCont = QuestData.ComputeVector(playerPos, wp.uiMapId, wp.x, wp.y)
            end
            return {
                title = wp.title or "Waypoint",
                subtext = wp.subtext or (wp.zoneName or ""),
                kind = wp.kind or "PICKUP",
                questId = wp.questId,
                uiMapId = wp.uiMapId,
                x = wp.x,
                y = wp.y,
                dist = dist or 999999,
                bearing = bearing,
                sameContinent = sameCont,
                isPinned = true,
                isWaypointPin = not (wp.isParty and wp.questId and wp.questId > 0),
                isParty = wp.isParty and true or false,
                isComplete = (wp.kind == "TURNIN"),
                isEscort = (wp.questId and QuestData.IsEscortQuest(wp.questId)) and true or false,
                zoneName = wp.zoneName or GetMapName(wp.uiMapId),
                loc = QuestData.GetLocationContext({
                    questId = wp.questId,
                    kind = wp.kind or "PICKUP",
                    uiMapId = wp.uiMapId,
                    x = wp.x,
                    y = wp.y,
                    extraText = wp.subtext,
                }),
            }
        end
    end

    local quests = QuestData.GetActiveQuests(false)
    if #quests == 0 then
        return nil
    end

    -- 2) Explicit Pinned Active Quest
    local pinnedId = ns.charDb and ns.charDb.pinnedQuestId
    local chosen = pinnedId and activeById[pinnedId] or nil
    local isPinned = (chosen ~= nil)

    -- 3) Auto-target closest active objective / ready turn-in
    if not chosen and ns.db and ns.db.compass and ns.db.compass.autoTarget then
        for i = 1, #quests do
            local q = quests[i]
            if q.target and q.target.uiMapId and q.target.x and q.target.y then
                chosen = q
                break
            end
        end
    end

    if not chosen or not chosen.target then
        return nil
    end

    local t = chosen.target
    local dist, bearing, sameCont = t.dist, t.bearing, t.sameContinent
    if playerPos and t.uiMapId and t.x and t.y then
        dist, bearing, sameCont = QuestData.ComputeVector(playerPos, t.uiMapId, t.x, t.y)
    end

    return {
        title = chosen.title,
        subtext = chosen.progressSummary,
        kind = chosen.isComplete and "TURNIN" or "OBJECTIVE",
        questId = chosen.questId,
        uiMapId = t.uiMapId,
        x = t.x,
        y = t.y,
        dist = dist or 999999,
        bearing = bearing,
        sameContinent = sameCont,
        isPinned = isPinned,
        isComplete = chosen.isComplete,
        isEscort = QuestData.IsEscortQuest(chosen.questId) and true or false,
        zoneName = t.zoneName or chosen.zoneName,
        loc = QuestData.GetLocationContext({
            questId = chosen.questId,
            kind = chosen.isComplete and "TURNIN" or "OBJECTIVE",
            uiMapId = t.uiMapId,
            x = t.x,
            y = t.y,
            extraText = chosen.progressSummary,
        }),
    }
end

--------------------------------------------------------------------------------
-- Nearby Radar Scanner (Tab 2: '!' Pickups, Active Objectives, '?' Turn-Ins)
--------------------------------------------------------------------------------
local function EnsureStarterAreaIndex()
    if starterAreaIndexBuilt then
        return starterAreaIndex
    end
    if not QuestData.IsQuestieReady() or not QuestieDB or type(QuestieDB.QuestPointers) ~= "table" then
        return starterAreaIndex
    end
    starterAreaIndexBuilt = true
    starterAreaIndex = {}

    local queryQuest = QuestieDB.QueryQuestSingle
    local queryNPC = QuestieDB.QueryNPCSingle
    local queryObj = QuestieDB.QueryObjectSingle
    local getParent = (ZoneDB and type(ZoneDB.GetParentZoneId) == "function") and ZoneDB.GetParentZoneId or nil

    local seenPerArea = {}
    local function AddQuestToArea(aId, qid)
        if type(aId) ~= "number" or aId <= 0 then return end
        local seen = seenPerArea[aId]
        if not seen then
            seen = {}
            seenPerArea[aId] = seen
            starterAreaIndex[aId] = {}
        end
        if not seen[qid] then
            seen[qid] = true
            table.insert(starterAreaIndex[aId], qid)
        end
        if getParent then
            local okP, pZone = pcall(getParent, ZoneDB, aId)
            if okP and type(pZone) == "number" and pZone > 0 and pZone ~= aId then
                local pSeen = seenPerArea[pZone]
                if not pSeen then
                    pSeen = {}
                    seenPerArea[pZone] = pSeen
                    starterAreaIndex[pZone] = {}
                end
                if not pSeen[qid] then
                    pSeen[qid] = true
                    table.insert(starterAreaIndex[pZone], qid)
                end
            end
        end
    end

    local npcSpawnsCache = {}
    local objSpawnsCache = {}

    for qid in pairs(QuestieDB.QuestPointers) do
        -- 1) Index by exact starter NPC & Object spawn zone(s) — catches ALL Dungeon, Class (-81 etc.), & Cross-Zone Breadcrumb quests!
        if type(queryQuest) == "function" then
            local okSB, sb = pcall(queryQuest, qid, "startedBy")
            if okSB and type(sb) == "table" then
                if type(sb[1]) == "table" and type(queryNPC) == "function" then
                    for _, npcId in pairs(sb[1]) do
                        if type(npcId) == "number" and npcId > 0 then
                            local sp = npcSpawnsCache[npcId]
                            if sp == nil then
                                local okS, raw = pcall(queryNPC, npcId, "spawns")
                                sp = (okS and type(raw) == "table") and raw or false
                                npcSpawnsCache[npcId] = sp
                            end
                            if type(sp) == "table" then
                                for sAreaId in pairs(sp) do
                                    AddQuestToArea(sAreaId, qid)
                                end
                            end
                        end
                    end
                end
                if type(sb[2]) == "table" and type(queryObj) == "function" then
                    for _, objId in pairs(sb[2]) do
                        if type(objId) == "number" and objId > 0 then
                            local sp = objSpawnsCache[objId]
                            if sp == nil then
                                local okS, raw = pcall(queryObj, objId, "spawns")
                                sp = (okS and type(raw) == "table") and raw or false
                                objSpawnsCache[objId] = sp
                            end
                            if type(sp) == "table" then
                                for sAreaId in pairs(sp) do
                                    AddQuestToArea(sAreaId, qid)
                                end
                            end
                        end
                    end
                end
            end

            -- 2) Fallback: zoneOrSort (including dungeon parent exterior zone!)
            local okZ, zos = pcall(queryQuest, qid, "zoneOrSort")
            if okZ and type(zos) == "number" and zos > 0 then
                AddQuestToArea(zos, qid)
                local dInfo = LookupDungeonByAreaId(zos)
                if dInfo and type(dInfo.parentArea) == "number" and dInfo.parentArea > 0 then
                    AddQuestToArea(dInfo.parentArea, qid)
                end
            end
        end
    end

    return starterAreaIndex
end

function QuestData.GetAreaStarterQuestIds(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return {} end
    local idx = EnsureStarterAreaIndex()
    return idx[areaId] or {}
end

local function EnsureAreaQuestIndex(areaId)
    return QuestData.GetAreaStarterQuestIds(areaId)
end

function QuestData.GetNearbyRadar(forceRefresh, filterKind)
    local now = GetTime and GetTime() or 0
    local playerPos = QuestData.GetPlayerPosition()
    local curMapId = playerPos and playerPos.uiMapId or nil

    if not forceRefresh and (now - lastRadarScan) < 2.5 and curMapId == lastRadarZoneId and #radarCache > 0 then
        if not filterKind or filterKind == "ALL" then
            return radarCache
        end
        local filtered = {}
        for i = 1, #radarCache do
            if radarCache[i].kind == filterKind then
                table.insert(filtered, radarCache[i])
            end
        end
        return filtered
    end

    local items = {}
    local quests = QuestData.GetActiveQuests(forceRefresh)

    -- A) Active Quests: Ready '?' Turn-Ins & Active Objective Spawns
    for i = 1, #quests do
        local q = quests[i]
        if q.target and q.target.uiMapId and q.target.x and q.target.y then
            local _, xp = QuestData.GetQuestXP(q.questId)
            table.insert(items, {
                kind = q.isComplete and "TURNIN" or "OBJECTIVE",
                questId = q.questId,
                title = q.title,
                level = q.level,
                xp = xp,
                subtext = q.isComplete
                    and ("Turn in: " .. ns.SafeString(q.target.targetName, "NPC"))
                    or ns.Truncate(q.progressSummary, 40),
                uiMapId = q.target.uiMapId,
                x = q.target.x,
                y = q.target.y,
                dist = q.target.dist or 999999,
                zoneName = q.target.zoneName or q.zoneName,
            })
        end
    end

    -- B) Nearby Available '!' Pickups from QuestieDB in the player's current zone
    if playerPos and QuestData.IsQuestieReady() and QuestieDB then
        local areaId = UiMapIdToAreaId(playerPos.uiMapId)
        if areaId then
            local zoneQuestIds = EnsureAreaQuestIndex(areaId)
            local playerLv = ns.SafeNumber(UnitLevel("player"), 1)
            local isDoable = QuestieDB.IsDoable
            local querySingle = QuestieDB.QueryQuestSingle

            -- Always show companion pickups for any dungeon the player currently has an active quest in!
            local activeDungeonAreas = {}
            if type(querySingle) == "function" then
                for aqid in pairs(activeById) do
                    local okAZ, azos = pcall(querySingle, aqid, "zoneOrSort")
                    if okAZ and type(azos) == "number" and azos > 0 then
                        if LookupDungeonByAreaId(azos) then
                            activeDungeonAreas[azos] = true
                        end
                    end
                end
            end

            for i = 1, #zoneQuestIds do
                local qid = zoneQuestIds[i]
                if not activeById[qid] then
                    local doable = false
                    if type(isDoable) == "function" then
                        local okD, res = pcall(isDoable, qid)
                        doable = okD and res == true
                    end
                    if doable then
                        -- Also double-check Blizzard's live completion flag
                        local alreadyDone = false
                        if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
                            alreadyDone = ns.SafeBool(C_QuestLog.IsQuestFlaggedCompleted(qid), false)
                        end
                        if not alreadyDone then
                            local okRL, reqLv = pcall(querySingle, qid, "requiredLevel")
                            local okQL, qLv = pcall(querySingle, qid, "questLevel")
                            reqLv = (okRL and type(reqLv) == "number") and reqLv or 0
                            qLv = (okQL and type(qLv) == "number") and qLv or playerLv
                            local skipLow = ns.db and ns.db.map and ns.db.map.hideLowLevel and QuestData.IsLowLevelQuest(qLv, playerLv)
                            if skipLow and next(activeDungeonAreas) ~= nil then
                                local okZ, zos = pcall(querySingle, qid, "zoneOrSort")
                                if okZ and type(zos) == "number" and activeDungeonAreas[zos] then
                                    skipLow = false
                                end
                            end
                            -- Blizzard gates live availability by requiredLevel (e.g. Cloth Quartermasters: reqLv 12/26, qLv 60!)
                            local meetsLevel = (reqLv > 0 and reqLv <= playerLv) or (reqLv <= 0 and qLv <= (playerLv + 6))
                            if not skipLow and meetsLevel then
                                local okSB, startedBy = pcall(querySingle, qid, "startedBy")
                                if okSB and type(startedBy) == "table" then
                                    local best = nil
                                    best = PickBestFromNPCList(startedBy[1], playerPos, best, true)
                                    best = PickBestFromObjectList(startedBy[2], playerPos, best)
                                    if best and best.sameContinent then
                                        local okN, qName = pcall(querySingle, qid, "name")
                                        local _, xp = QuestData.GetQuestXP(qid)
                                        table.insert(items, {
                                            kind = "PICKUP",
                                            questId = qid,
                                            title = (okN and ns.SafeString(qName, "Quest #" .. qid)) or ("Quest #" .. qid),
                                            level = qLv,
                                            xp = xp,
                                            subtext = "Pickup: " .. ns.SafeString(best.targetName, "Quest Giver"),
                                            uiMapId = best.uiMapId,
                                            x = best.x,
                                            y = best.y,
                                            dist = best.dist or 999999,
                                            zoneName = best.zoneName,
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

    table.sort(items, function(a, b)
        if a.dist ~= b.dist then
            return a.dist < b.dist
        end
        return a.title < b.title
    end)

    -- Cap radar list to 45 closest entries for super crisp controller scrolling
    while #items > 45 do
        table.remove(items)
    end

    radarCache = items
    lastRadarScan = now
    lastRadarZoneId = curMapId

    if not filterKind or filterKind == "ALL" then
        return radarCache
    end
    local filtered = {}
    for i = 1, #radarCache do
        if radarCache[i].kind == filterKind then
            table.insert(filtered, radarCache[i])
        end
    end
    return filtered
end

--------------------------------------------------------------------------------
-- Safe Quest Actions (Details, Share, Abandon â€” Zero WorldMap Taint!)
--------------------------------------------------------------------------------
function QuestData.GetQuestDetails(questId)
    local entry = QuestData.GetQuestById(questId)
    local details = {
        questId = questId,
        title = (entry and entry.title) or ("Quest #" .. tostring(questId)),
        level = (entry and entry.level) or 0,
        zoneName = (entry and entry.zoneName) or "",
        isComplete = entry and entry.isComplete or false,
        objectives = (entry and entry.objectives) or {},
        description = "",
        finisherName = (entry and entry.target and entry.target.targetName) or "",
    }

    -- Read objective/quest text safely from Blizzard C_QuestLog if available
    if C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" and type(GetQuestLogQuestText) == "function" then
        local prev = (type(C_QuestLog.GetSelectedQuest) == "function") and C_QuestLog.GetSelectedQuest() or nil
        pcall(C_QuestLog.SetSelectedQuest, questId)
        local okT, desc, objText = pcall(GetQuestLogQuestText)
        if okT then
            local cleanObj = ns.SafeString(objText, "")
            local cleanDesc = ns.SafeString(desc, "")
            if cleanObj ~= "" then
                details.description = cleanObj
            elseif cleanDesc ~= "" then
                details.description = cleanDesc
            end
        end
        if prev and prev > 0 then
            pcall(C_QuestLog.SetSelectedQuest, prev)
        end
    end

    -- Fallback description from QuestieDB (dot-call!)
    if details.description == "" and QuestData.IsQuestieReady() and QuestieDB then
        local okQ, q = pcall(QuestieDB.GetQuest, questId)
        if okQ and q and type(q.objectivesText) == "table" then
            details.description = table.concat(q.objectivesText, " ")
        end
    end
    if details.description == "" then
        details.description = "Follow the compass arrow to complete objectives and return to the quest giver."
    end
    return details
end

function QuestData.ShareQuest(questId)
    if not questId then return false end
    local inGroup = (type(IsInGroup) == "function" and IsInGroup()) or false
    if not inGroup then
        ns.Print("|cffffcc00Join a party or raid to share quests.|r")
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsPushableQuest) == "function" then
        if not C_QuestLog.IsPushableQuest(questId) then
            ns.Print("|cffffcc00This quest cannot be shared.|r")
            return false
        end
    end
    if C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
        local okOn, onQ = pcall(C_QuestLog.IsOnQuest, questId)
        if not okOn or not ns.SafeBool(onQ, false) then
            return false
        end
    end
    if C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" and type(QuestLogPushQuest) == "function" then
        local prevSel = (type(C_QuestLog.GetSelectedQuest) == "function") and select(2, pcall(C_QuestLog.GetSelectedQuest)) or nil
        local okSel = pcall(C_QuestLog.SetSelectedQuest, questId)
        if not okSel then return false end
        if type(C_QuestLog.GetSelectedQuest) == "function" then
            local okCur, curSel = pcall(C_QuestLog.GetSelectedQuest)
            if not okCur or ns.SafeNumber(curSel, 0) ~= questId then
                return false
            end
        end
        pcall(QuestLogPushQuest)
        if type(prevSel) == "number" and not ns.IsSecret(prevSel) and prevSel > 0 and prevSel ~= questId then
            pcall(C_QuestLog.SetSelectedQuest, prevSel)
        end
        ns.Print("Shared quest with your group.")
        return true
    end
    return false
end

function QuestData.AbandonQuest(questId)
    if type(questId) ~= "number" or questId <= 0 then return false end
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before abandoning a quest.|r")
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
        local okOn, onQ = pcall(C_QuestLog.IsOnQuest, questId)
        if not okOn or not ns.SafeBool(onQ, false) then
            return false
        end
    elseif C_QuestLog and type(C_QuestLog.GetLogIndexForQuestID) == "function" then
        local okIdx, logIdx = pcall(C_QuestLog.GetLogIndexForQuestID, questId)
        if not okIdx or ns.SafeNumber(logIdx, 0) <= 0 then
            return false
        end
    end
    if C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function"
        and type(C_QuestLog.SetAbandonQuest) == "function"
        and type(C_QuestLog.AbandonQuest) == "function" then
        local q = QuestData.GetQuestById(questId)
        local title = (q and q.title) or ("Quest #" .. tostring(questId))
        local prevSel = (type(C_QuestLog.GetSelectedQuest) == "function") and select(2, pcall(C_QuestLog.GetSelectedQuest)) or nil
        local okSel = pcall(C_QuestLog.SetSelectedQuest, questId)
        if not okSel then return false end
        if type(C_QuestLog.GetSelectedQuest) == "function" then
            local okCur, curSel = pcall(C_QuestLog.GetSelectedQuest)
            if not okCur or ns.SafeNumber(curSel, 0) ~= questId then
                if type(prevSel) == "number" and not ns.IsSecret(prevSel) and prevSel > 0 then
                    pcall(C_QuestLog.SetSelectedQuest, prevSel)
                end
                return false
            end
        end
        pcall(C_QuestLog.SetAbandonQuest)
        pcall(C_QuestLog.AbandonQuest)
        if ns.charDb and ns.charDb.pinnedQuestId == questId then
            ns.charDb.pinnedQuestId = nil
        end
        ns.Print("Abandoned: |cffffcc00" .. title .. "|r")
        QuestData.InvalidateCaches()
        C_Timer.After(0.25, function()
            ns.FireCallback("QUESTDATA_UPDATED")
        end)
        return true
    end
    return false
end

--------------------------------------------------------------------------------
-- Clean Questie & Blizzard Tracker Coexistence (Keeps Questie Map/Minimap Pins!)
--------------------------------------------------------------------------------
local questieBaseHooked = false
local blizzTrackerHooked = false
local pendingCoexistRestore = false

local function ShouldHideQuestieTracker()
    return ns.db and ns.db.tracker and ns.db.tracker.enabled and ns.db.coexist and ns.db.coexist.hideQuestieTracker
end

local function ShouldHideBlizzardTracker()
    return ns.db and ns.db.tracker and ns.db.tracker.enabled and ns.db.coexist and ns.db.coexist.hideBlizzardTracker
end

local function EnforceQuestieTrackerVisibility()
    local qFrame = _G["Questie_BaseFrame"]
    if not qFrame then return end

    if not questieBaseHooked then
        questieBaseHooked = true
        -- Strictly HookScript (NEVER SetScript on external frames!)
        pcall(qFrame.HookScript, qFrame, "OnShow", function(self)
            if ShouldHideQuestieTracker() then
                self:SetAlpha(0)
                if not ns.InCombat() then
                    self:Hide()
                else
                    pendingCoexistRestore = true
                end
            end
        end)
    end

    if ShouldHideQuestieTracker() then
        qFrame:SetAlpha(0)
        if not ns.InCombat() then
            qFrame:Hide()
        else
            pendingCoexistRestore = true
        end
    else
        qFrame:SetAlpha(1)
        if not ns.InCombat() then
            if Questie and Questie.db and Questie.db.profile and Questie.db.profile.trackerEnabled then
                qFrame:Show()
            end
        else
            pendingCoexistRestore = true
        end
    end
end

local didHideBlizzardTracker = false

local function EnforceBlizzardTrackerVisibility()
    local bFrame = _G["ObjectiveTrackerFrame"]
    if not bFrame then return end

    if not blizzTrackerHooked then
        blizzTrackerHooked = true
        -- Strictly HookScript (NEVER SetScript on Blizzard frames!)
        pcall(bFrame.HookScript, bFrame, "OnShow", function(self)
            if ShouldHideBlizzardTracker() then
                didHideBlizzardTracker = true
                self:SetAlpha(0)
                if not ns.InCombat() then
                    self:Hide()
                else
                    pendingCoexistRestore = true
                end
            end
        end)
    end

    if ShouldHideBlizzardTracker() then
        if ns.InCombat() then
            pendingCoexistRestore = true
            return
        end
        didHideBlizzardTracker = true
        if bFrame.GetAlpha and (bFrame:GetAlpha() or 1) > 0.01 then
            bFrame:SetAlpha(0)
        end
        if bFrame:IsShown() then
            bFrame:Hide()
        end
    elseif didHideBlizzardTracker then
        if ns.InCombat() then
            pendingCoexistRestore = true
            return
        end
        didHideBlizzardTracker = false
        if bFrame.GetAlpha and (bFrame:GetAlpha() or 0) < 0.99 then
            bFrame:SetAlpha(1)
        end
        if not bFrame:IsShown() then
            bFrame:Show()
        end
    end
end

function QuestData.ApplyTrackerCoexistence()
    EnforceQuestieTrackerVisibility()
    EnforceBlizzardTrackerVisibility()
end

--------------------------------------------------------------------------------
-- Event Wiring
--------------------------------------------------------------------------------
local function OnQuestEvent()
    QuestData.InvalidateCaches()
    QuestData.ApplyTrackerCoexistence()
    ns.FireCallback("QUESTDATA_UPDATED")
end

ns.RegisterCallback("ADDON_READY", function()
    HookQuestieReady()
end)

ns.RegisterCallback("PLAYER_LOGIN", function()
    HookQuestieReady()
    QuestData.ApplyTrackerCoexistence()
    -- Delayed re-apply after Questie builds Questie_BaseFrame
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(2.0, function()
            BindQuestieModules()
            QuestData.ApplyTrackerCoexistence()
            QuestData.InvalidateCaches()
            ns.FireCallback("QUESTDATA_UPDATED")
        end)
        C_Timer.After(5.0, function()
            QuestData.ApplyTrackerCoexistence()
        end)
    end
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if pendingCoexistRestore then
        pendingCoexistRestore = false
        QuestData.ApplyTrackerCoexistence()
    end
end)

ns.RegisterEvent("QUEST_LOG_UPDATE", OnQuestEvent)
ns.RegisterEvent("QUEST_ACCEPTED", OnQuestEvent)
ns.RegisterEvent("QUEST_REMOVED", OnQuestEvent)
ns.RegisterEvent("QUEST_WATCH_LIST_CHANGED", OnQuestEvent)
ns.RegisterEvent("PLAYER_LEVEL_UP", OnQuestEvent)
ns.RegisterEvent("SKILL_LINES_CHANGED", function()
    if QuestieDB and type(QuestieDB.InvalidateSkillCache) == "function" then
        QuestieDB.InvalidateSkillCache()
    end
    OnQuestEvent()
end)
ns.RegisterEvent("UPDATE_FACTION", OnQuestEvent)
ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
    QuestData.RecordCurrentCaveIfIndoors()
    OnQuestEvent()
end)
ns.RegisterEvent("ZONE_CHANGED", function()
    QuestData.RecordCurrentCaveIfIndoors()
end)
ns.RegisterEvent("ZONE_CHANGED_INDOORS", function()
    QuestData.RecordCurrentCaveIfIndoors()
end)
ns.RegisterEvent("SUPER_TRACKING_CHANGED", function()
    if suppressSuperTrackSync or not ns.charDb then return end
    if not (C_SuperTrack and type(C_SuperTrack.GetSuperTrackedQuestID) == "function") then return end
    local ok, stId = pcall(C_SuperTrack.GetSuperTrackedQuestID)
    if not ok or ns.IsSecret(stId) then return end
    stId = ns.SafeNumber(stId, 0)
    if stId > 0 then
        if ns.charDb.pinnedQuestId ~= stId and QuestData.GetQuestById(stId) then
            ns.charDb.pinnedQuestId = stId
            ns.charDb.pinnedWaypoint = nil
            ns.FireCallback("PIN_CHANGED")
        end
    elseif WorldMapFrame and WorldMapFrame:IsShown() and ns.charDb.pinnedQuestId then
        ns.charDb.pinnedQuestId = nil
        ns.FireCallback("PIN_CHANGED")
    end
end)
ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    OnQuestEvent()
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(1.5, function()
            QuestData.ApplyTrackerCoexistence()
            OnQuestEvent()
        end)
    end
end)
