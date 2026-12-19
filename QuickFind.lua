--------------------------------------------------------------------------------
-- QuestPad Quick Find: One-Tap Service Finder & Universal NPC/Quest/Object Search
-- Controller-first 1-tap presets (Repair, Inn, Class Trainer, Bank, AH, Flight,
-- Mailbox, Profession Trainers, Zone Rares) + M&K universal search over QuestieDB
-- & DungeonData, wired directly into QuestPad's Compass & Multimodal GPS Router.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local QuickFind = {}
ns.QuickFind = QuickFind

local serviceIndexBuilt = false
local serviceIndexFaction = nil
local serviceBuckets = {}    -- [presetKey] = { { id, kind, name, subName, uiMapId, x, y, cont, wx, wy, zoneName, rank, minLv, maxLv }, ... }
local zoneRaresCache = {}    -- [uiMapId] = { entries... }
local zoneServicesCache = {} -- [uiMapId] = { entries... }
local zoneGatherCache = {}   -- [uiMapId] = { entries... }

local PRESET_DEFS = {
    { key = "REPAIR",    label = "Repair",        color = "|cffffb84d", desc = "Nearest friendly Repair vendor" },
    { key = "INN",       label = "Innkeeper",     color = "|cff00ff96", desc = "Nearest Innkeeper (Hearthstone / Rest)" },
    { key = "CLASS",     label = "Class Trainer", color = "|cff4fd1ff", desc = "Nearest trainer for your class" },
    { key = "PROF",      label = "Prof. Trainer", color = "|cff7de2a7", desc = "Nearest Profession trainer" },
    { key = "BANK",      label = "Bank",          color = "|cffffd700", desc = "Nearest Banker" },
    { key = "AUCTION",   label = "Auction House", color = "|cffffa834", desc = "Nearest Auctioneer" },
    { key = "FLIGHT",    label = "Flight Master", color = "|cff66d9ff", desc = "Nearest Flight Master" },
    { key = "MAILBOX",   label = "Mailbox",       color = "|cffb4e8ff", desc = "Nearest Mailbox" },
    { key = "RARE",      label = "Zone Rares",    color = "|cffe28aff", desc = "Rare & Rare-Elite mobs in this zone" },
}

function QuickFind.GetPresets()
    local L = ns.L
    local out = {}
    for i = 1, #PRESET_DEFS do
        local p = PRESET_DEFS[i]
        out[i] = {
            key = p.key,
            label = L[p.label],
            color = p.color,
            desc = p.desc,
        }
    end
    return out
end

local function GetLib()
    return _G.LibQuestieDB or (_G.LibStub and _G.LibStub("LibQuestieDB-1.0", true))
end

local function GetZoneDB()
    return (ns.QuestData and ns.QuestData.GetZoneDB) and ns.QuestData.GetZoneDB() or nil
end

local function GetPlayerFactionChar()
    if type(UnitFactionGroup) == "function" then
        local f = UnitFactionGroup("player")
        if f == "Alliance" then return "A" end
        if f == "Horde" then return "H" end
    end
    return "A"
end

local function IsFriendlyToPlayer(ftf, pf)
    if type(ftf) ~= "string" or ftf == "" then return false end
    return string.find(ftf, pf, 1, true) ~= nil
end

local function HasFlag(flags, mask)
    if type(flags) ~= "number" or type(mask) ~= "number" or mask <= 0 then return false end
    return math.floor(flags / mask) % 2 == 1
end

local function ResolveWorldPos(uiMapId, nx, ny)
    if not (uiMapId and type(nx) == "number" and type(ny) == "number") then
        return nil, nil, nil
    end
    if C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and type(CreateVector2D) == "function" then
        local ok, cont, wp = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, CreateVector2D(nx, ny))
        if ok and type(cont) == "number" and not ns.IsSecret(cont) and wp and not ns.IsSecret(wp) then
            local wx, wy = ns.SafeNumber(wp.x, nil), ns.SafeNumber(wp.y, nil)
            if wx and wy then return cont, wx, wy end
        end
    end
    return nil, nil, nil
end

local function GetZoneNameSafe(uiMapId)
    if not uiMapId then return "" end
    if C_Map and type(C_Map.GetMapInfo) == "function" then
        local ok, info = pcall(C_Map.GetMapInfo, uiMapId)
        if ok and type(info) == "table" and not ns.IsSecret(info) and type(info.name) == "string" then
            return info.name
        end
    end
    return ""
end

local function PickFirstExteriorSpawn(spawns, zdb)
    if type(spawns) ~= "table" or not zdb or type(zdb.GetUiMapIdByAreaId) ~= "function" then
        return nil
    end
    for areaId, coords in pairs(spawns) do
        if type(coords) == "table" and type(coords[1]) == "table" then
            local c = coords[1]
            local x, y = tonumber(c[1]), tonumber(c[2])
            if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
                local okM, uiMapId = pcall(zdb.GetUiMapIdByAreaId, zdb, areaId)
                if okM and type(uiMapId) == "number" and uiMapId > 0 then
                    local nx, ny = x / 100.0, y / 100.0
                    local cont, wx, wy = ResolveWorldPos(uiMapId, nx, ny)
                    if cont ~= nil then
                        return uiMapId, nx, ny, cont, wx, wy
                    end
                end
            end
        end
    end
    return nil
end

local function ComputeDistanceYards(playerPos, entry)
    if not (playerPos and entry) then return 999999 end
    if playerPos.continentId ~= nil and entry.cont ~= nil and playerPos.continentId == entry.cont
        and type(playerPos.worldX) == "number" and type(playerPos.worldY) == "number"
        and type(entry.wx) == "number" and type(entry.wy) == "number" then
        local dx = entry.wx - playerPos.worldX
        local dy = entry.wy - playerPos.worldY
        return math.sqrt(dx * dx + dy * dy)
    end
    if playerPos.uiMapId and entry.uiMapId and playerPos.uiMapId == entry.uiMapId
        and type(playerPos.x) == "number" and type(playerPos.y) == "number" then
        local dx = (entry.x - playerPos.x) * 2000
        local dy = (entry.y - playerPos.y) * 1400
        return math.sqrt(dx * dx + dy * dy)
    end
    return 999999
end

local CLASS_TRAINER_PATTERNS = {
    WARRIOR = "warrior trainer",
    PALADIN = "paladin trainer",
    HUNTER  = "hunter trainer",
    ROGUE   = "rogue trainer",
    PRIEST  = "priest trainer",
    SHAMAN  = "shaman trainer",
    MAGE    = "mage trainer",
    WARLOCK = "warlock trainer",
    DRUID   = "druid trainer",
}

local PROF_TRAINER_PATTERNS = {
    "alchemy", "blacksmithing", "enchanting", "engineering", "herbalism",
    "leatherworking", "mining", "skinning", "tailoring", "cooking",
    "first aid", "fishing", "riding", "weapon master", "weapons master",
    "jewelcrafting", "inscription",
}

local HERB_PATTERNS = {
    "peacebloom", "silverleaf", "earthroot", "mageroyal", "briarthorn", "stranglekelp",
    "bruiseweed", "wild steelbloom", "grave moss", "kingsblood", "liferoot", "fadeleaf",
    "goldthorn", "khadgar's whisker", "wintersbite", "firebloom", "purple lotus",
    "arthas' tears", "sungrass", "blindweed", "ghost mushroom", "gromsblood",
    "golden sansam", "dreamfoil", "mountain silversage", "plaguebloom", "icecap", "black lotus",
}

local ORE_PATTERNS = {
    "copper vein", "tin vein", "silver vein", "iron deposit", "gold vein",
    "mithril deposit", "truesilver deposit", "dark iron deposit", "small thorium vein",
    "rich thorium vein", "ooze covered", "obsidian chunk",
}

local CHEST_PATTERNS = {
    "battered chest", "solid chest", "large iron bound chest", "large solid chest",
    "large mithril bound chest", "footlocker", "bound adamantine chest",
}

local function MatchesAnyPattern(lowerStr, patterns)
    if not lowerStr or lowerStr == "" then return false end
    for i = 1, #patterns do
        if string.find(lowerStr, patterns[i], 1, true) then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- Lazy Service & Rare Index Builder
--------------------------------------------------------------------------------
local function EnsureServiceIndex()
    local pf = GetPlayerFactionChar()
    if serviceIndexBuilt and serviceIndexFaction == pf then return true end
    local lib = GetLib()
    local zdb = GetZoneDB()
    if not (lib and lib.Npc and type(lib.Npc.GetAllIds) == "function" and zdb) then
        return false
    end

    serviceBuckets = {
        REPAIR = {}, INN = {}, CLASS = {}, PROF = {},
        BANK = {}, AUCTION = {}, FLIGHT = {}, MAILBOX = {}, RARE = {},
    }
    zoneRaresCache = {}
    zoneServicesCache = {}
    zoneGatherCache = {}

    local flagsEnum = (lib.Enum and lib.Enum.npcFlags) or {}
    local F_REPAIR  = flagsEnum.REPAIR or 16384
    local F_INN     = flagsEnum.INNKEEPER or 128
    local F_TRAINER = flagsEnum.TRAINER or 16
    local F_BANK    = flagsEnum.BANKER or 256
    local F_AUCTION = flagsEnum.AUCTIONEER or 4096
    local F_FLIGHT  = flagsEnum.FLIGHT_MASTER or 8

    local locClassName, classToken = nil, nil
    if type(UnitClass) == "function" then
        locClassName, classToken = UnitClass("player")
    end
    local classPat = classToken and CLASS_TRAINER_PATTERNS[classToken] or nil
    local locClassLow = (type(locClassName) == "string" and locClassName ~= "") and string.lower(locClassName) or nil

    local okIds, npcIds = pcall(lib.Npc.GetAllIds)
    if okIds and type(npcIds) == "table" then
        local getNpc = lib.Npc.Get
        for i = 1, #npcIds do
            local nid = npcIds[i]
            local flags = getNpc(nid, "npcFlags") or 0
            local rank = getNpc(nid, "rank") or 0
            local isRare = (rank == 2 or rank == 4) -- RARE_ELITE or RARE
            local isService = (flags > 0) and (
                HasFlag(flags, F_REPAIR) or HasFlag(flags, F_INN) or HasFlag(flags, F_TRAINER)
                or HasFlag(flags, F_BANK) or HasFlag(flags, F_AUCTION) or HasFlag(flags, F_FLIGHT)
            )

            if isService or isRare then
                local ftf = getNpc(nid, "friendlyToFaction")
                local friendly = IsFriendlyToPlayer(ftf, pf)
                if isRare or friendly then
                    local spawns = getNpc(nid, "spawns")
                    local uiMapId, nx, ny, cont, wx, wy = PickFirstExteriorSpawn(spawns, zdb)
                    if uiMapId then
                        local name = ns.SafeString(getNpc(nid, "name"), "")
                        local subName = ns.SafeString(getNpc(nid, "subName"), "")
                        if name ~= "" then
                            local entry = {
                                id = nid,
                                kind = isRare and "RARE" or "SERVICE",
                                name = name,
                                subName = subName,
                                uiMapId = uiMapId,
                                x = nx, y = ny,
                                cont = cont, wx = wx, wy = wy,
                                zoneName = GetZoneNameSafe(uiMapId),
                                rank = rank,
                                minLv = ns.SafeNumber(getNpc(nid, "minLevel"), 0),
                                maxLv = ns.SafeNumber(getNpc(nid, "maxLevel"), 0),
                                npcId = nid,
                            }

                            if isRare then
                                serviceBuckets.RARE[#serviceBuckets.RARE + 1] = entry
                                zoneRaresCache[uiMapId] = zoneRaresCache[uiMapId] or {}
                                zoneRaresCache[uiMapId][#zoneRaresCache[uiMapId] + 1] = entry
                            end

                            if isService and friendly then
                                local subLow = string.lower(subName)
                                local addedSvc = nil
                                if HasFlag(flags, F_REPAIR) then
                                    serviceBuckets.REPAIR[#serviceBuckets.REPAIR + 1] = entry
                                    addedSvc = addedSvc or "REPAIR"
                                end
                                if HasFlag(flags, F_INN) then
                                    serviceBuckets.INN[#serviceBuckets.INN + 1] = entry
                                    addedSvc = addedSvc or "INN"
                                end
                                if HasFlag(flags, F_BANK) then
                                    serviceBuckets.BANK[#serviceBuckets.BANK + 1] = entry
                                    addedSvc = addedSvc or "BANK"
                                end
                                if HasFlag(flags, F_AUCTION) then
                                    serviceBuckets.AUCTION[#serviceBuckets.AUCTION + 1] = entry
                                    addedSvc = addedSvc or "AUCTION"
                                end
                                if HasFlag(flags, F_FLIGHT) then
                                    serviceBuckets.FLIGHT[#serviceBuckets.FLIGHT + 1] = entry
                                    addedSvc = addedSvc or "FLIGHT"
                                end
                                if HasFlag(flags, F_TRAINER) then
                                    local isMyClass = (classPat and string.find(subLow, classPat, 1, true))
                                        or (locClassLow and string.find(subLow, locClassLow, 1, true))
                                    if isMyClass then
                                        serviceBuckets.CLASS[#serviceBuckets.CLASS + 1] = entry
                                        addedSvc = addedSvc or "CLASS"
                                    elseif MatchesAnyPattern(subLow, PROF_TRAINER_PATTERNS) then
                                        serviceBuckets.PROF[#serviceBuckets.PROF + 1] = entry
                                    end
                                end
                                if addedSvc then
                                    zoneServicesCache[uiMapId] = zoneServicesCache[uiMapId] or {}
                                    zoneServicesCache[uiMapId][#zoneServicesCache[uiMapId] + 1] = {
                                        entry = entry,
                                        svcType = addedSvc,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Scan ObjectDB for Mailboxes (and cache Herbs/Ores/Chests per zone on demand!)
    if lib.Object and type(lib.Object.GetAllIds) == "function" then
        local okO, objIds = pcall(lib.Object.GetAllIds)
        if okO and type(objIds) == "table" then
            local getObj = lib.Object.Get
            for i = 1, #objIds do
                local oid = objIds[i]
                local name = ns.SafeString(getObj(oid, "name"), "")
                if name ~= "" then
                    local low = string.lower(name)
                    if low == "mailbox" then
                        local spawns = getObj(oid, "spawns")
                        if type(spawns) == "table" then
                            for areaId, coords in pairs(spawns) do
                                local okM, uiMapId = pcall(zdb.GetUiMapIdByAreaId, zdb, areaId)
                                if okM and type(uiMapId) == "number" and uiMapId > 0 and type(coords) == "table" then
                                    local zName = GetZoneNameSafe(uiMapId)
                                    for ci = 1, math.min(#coords, 12) do
                                        local c = coords[ci]
                                        local x, y = tonumber(c[1]), tonumber(c[2])
                                        if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
                                            local nx, ny = x / 100.0, y / 100.0
                                            local cont, wx, wy = ResolveWorldPos(uiMapId, nx, ny)
                                            if cont ~= nil then
                                                local entry = {
                                                    id = oid,
                                                    kind = "MAILBOX",
                                                    name = "Mailbox",
                                                    subName = zName,
                                                    uiMapId = uiMapId,
                                                    x = nx, y = ny,
                                                    cont = cont, wx = wx, wy = wy,
                                                    zoneName = zName,
                                                }
                                                serviceBuckets.MAILBOX[#serviceBuckets.MAILBOX + 1] = entry
                                                zoneServicesCache[uiMapId] = zoneServicesCache[uiMapId] or {}
                                                zoneServicesCache[uiMapId][#zoneServicesCache[uiMapId] + 1] = {
                                                    entry = entry,
                                                    svcType = "MAILBOX",
                                                }
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    serviceIndexBuilt = true
    serviceIndexFaction = pf
    return true
end

--------------------------------------------------------------------------------
-- Public Preset & Universal Search APIs
--------------------------------------------------------------------------------
function QuickFind.FindByPreset(presetKey, maxResults)
    EnsureServiceIndex()
    local raw = serviceBuckets[presetKey] or {}
    local pPos = (ns.QuestData and ns.QuestData.GetPlayerPosition) and ns.QuestData.GetPlayerPosition() or nil
    local out = {}
    for i = 1, #raw do
        local e = raw[i]
        -- For "Zone Rares", prefer rares in the player's current zone first (or closest overall)
        if presetKey ~= "RARE" or not pPos or not pPos.uiMapId or e.uiMapId == pPos.uiMapId then
            local d = ComputeDistanceYards(pPos, e)
            out[#out + 1] = {
                entry = e,
                dist = d,
                sameCont = (pPos and pPos.continentId ~= nil and e.cont == pPos.continentId) and true or false,
            }
        end
    end
    -- If no rares in current zone, fall back to closest rares on the continent!
    if presetKey == "RARE" and #out == 0 then
        for i = 1, #raw do
            local e = raw[i]
            out[#out + 1] = {
                entry = e,
                dist = ComputeDistanceYards(pPos, e),
                sameCont = (pPos and pPos.continentId ~= nil and e.cont == pPos.continentId) and true or false,
            }
        end
    end

    table.sort(out, function(a, b)
        if a.sameCont ~= b.sameCont then return a.sameCont end
        return a.dist < b.dist
    end)

    local lim = maxResults or 24
    if #out > lim then
        local trimmed = {}
        for i = 1, lim do trimmed[i] = out[i] end
        return trimmed
    end
    return out
end

function QuickFind.Search(query, maxResults)
    local q = string.lower(ns.SafeString(query, ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if #q < 2 then return {} end

    local lib = GetLib()
    local zdb = GetZoneDB()
    local pPos = (ns.QuestData and ns.QuestData.GetPlayerPosition) and ns.QuestData.GetPlayerPosition() or nil
    local pf = GetPlayerFactionChar()
    local results = {}
    local lim = maxResults or 36
    local scanCap = 120 -- collect up to 120 candidates then sort by relevance + distance

    -- 1) Dungeons & Dungeon Bosses (instant!)
    if ns.DungeonData and ns.DungeonData.GetAll then
        local dList = ns.DungeonData.GetAll()
        for i = 1, #dList do
            local d = dList[i]
            if d.name and string.find(string.lower(d.name), q, 1, true) and d.entrance then
                local nx, ny = (d.entrance.x or 50) / 100.0, (d.entrance.y or 50) / 100.0
                local cont, wx, wy = ResolveWorldPos(d.entrance.uiMapId, nx, ny)
                local e = {
                    kind = "DUNGEON",
                    name = d.name,
                    subName = string.format("Dungeon Lv %d-%d • %s", d.minLv or 1, d.maxLv or 60, d.zone or ""),
                    uiMapId = d.entrance.uiMapId, x = nx, y = ny,
                    cont = cont, wx = wx, wy = wy,
                    zoneName = d.zone or "",
                    dungeon = d,
                }
                results[#results + 1] = { entry = e, dist = ComputeDistanceYards(pPos, e), prio = 1 }
            end
        end
    end

    -- 2) NPCs (Friendly Services, Vendors, Trainers, Quest Givers & Mobs)
    if lib and lib.Npc and type(lib.Npc.GetAllIds) == "function" and zdb then
        local okIds, npcIds = pcall(lib.Npc.GetAllIds)
        if okIds and type(npcIds) == "table" then
            local getNpc = lib.Npc.Get
            for i = 1, #npcIds do
                if #results >= scanCap then break end
                local nid = npcIds[i]
                local name = getNpc(nid, "name")
                local sub = getNpc(nid, "subName")
                local hit = false
                local exact = false
                if type(name) == "string" then
                    local nl = string.lower(name)
                    if nl == q then
                        hit = true; exact = true
                    elseif string.find(nl, q, 1, true) then
                        hit = true
                    end
                end
                if not hit and type(sub) == "string" and sub ~= "" then
                    if string.find(string.lower(sub), q, 1, true) then
                        hit = true
                    end
                end
                if hit then
                    local ftf = getNpc(nid, "friendlyToFaction")
                    -- Exclude opposite-faction-only friendly NPCs (keep neutral, own faction, and hostile mobs!)
                    local oppOnly = (type(ftf) == "string" and ftf ~= "" and not IsFriendlyToPlayer(ftf, pf))
                    if not oppOnly then
                        local spawns = getNpc(nid, "spawns")
                        local uiMapId, nx, ny, cont, wx, wy = PickFirstExteriorSpawn(spawns, zdb)
                        if uiMapId then
                            local rank = getNpc(nid, "rank") or 0
                            local minLv = ns.SafeNumber(getNpc(nid, "minLevel"), 0)
                            local e = {
                                id = nid,
                                npcId = nid,
                                kind = (rank == 2 or rank == 4) and "RARE" or "NPC",
                                name = name or ("NPC #" .. nid),
                                subName = (type(sub) == "string" and sub ~= "" and ("<" .. sub .. ">"))
                                    or (minLv > 0 and ("Lv " .. minLv) or "NPC"),
                                uiMapId = uiMapId, x = nx, y = ny,
                                cont = cont, wx = wx, wy = wy,
                                zoneName = GetZoneNameSafe(uiMapId),
                                rank = rank,
                            }
                            results[#results + 1] = {
                                entry = e,
                                dist = ComputeDistanceYards(pPos, e),
                                prio = exact and 1 or 2,
                            }
                        end
                    end
                end
            end
        end
    end

    -- 3) Quests by Title (routes to starter NPC!)
    if #results < scanCap and lib and lib.Quest and type(lib.Quest.GetAllIds) == "function" and zdb then
        local okQ, qIds = pcall(lib.Quest.GetAllIds)
        if okQ and type(qIds) == "table" then
            local getQ = lib.Quest.Get
            local getNpc = lib.Npc and lib.Npc.Get
            for i = 1, #qIds do
                if #results >= scanCap then break end
                local qid = qIds[i]
                local qName = getQ(qid, "name")
                if type(qName) == "string" and string.find(string.lower(qName), q, 1, true) then
                    local starts = getQ(qid, "startedBy")
                    local npcStarts = type(starts) == "table" and starts[1] or nil
                    if type(npcStarts) == "table" and getNpc then
                        for si = 1, #npcStarts do
                            local snid = npcStarts[si]
                            local ftf = getNpc(snid, "friendlyToFaction")
                            if ftf == nil or ftf == "" or IsFriendlyToPlayer(ftf, pf) then
                                local uiMapId, nx, ny, cont, wx, wy = PickFirstExteriorSpawn(getNpc(snid, "spawns"), zdb)
                                if uiMapId then
                                    local qLv = ns.SafeNumber(getQ(qid, "questLevel"), 0)
                                    local e = {
                                        id = qid,
                                        questId = qid,
                                        npcId = snid,
                                        kind = "QUEST",
                                        name = string.format("[%d] %s", qLv, qName),
                                        subName = "Quest Giver: " .. ns.SafeString(getNpc(snid, "name"), "NPC"),
                                        uiMapId = uiMapId, x = nx, y = ny,
                                        cont = cont, wx = wx, wy = wy,
                                        zoneName = GetZoneNameSafe(uiMapId),
                                    }
                                    results[#results + 1] = { entry = e, dist = ComputeDistanceYards(pPos, e), prio = 3 }
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    table.sort(results, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        return a.dist < b.dist
    end)

    if #results > lim then
        local trimmed = {}
        for i = 1, lim do trimmed[i] = results[i] end
        return trimmed
    end
    return results
end

function QuickFind.RouteToEntry(entry)
    if not entry then return end
    if entry.kind == "DUNGEON" and entry.dungeon and ns.DungeonMap and ns.DungeonMap.Open then
        -- Pin entrance AND offer quick GPS navigation
        if ns.QuestData and ns.QuestData.PinWaypoint and entry.uiMapId then
            ns.QuestData.PinWaypoint({
                title = entry.name .. " Entrance",
                subtext = entry.subName or entry.zoneName or "",
                uiMapId = entry.uiMapId, x = entry.x, y = entry.y,
                kind = "CUSTOM",
            })
        end
        ns.Print("GPS set to |cffd2a4ff" .. entry.name .. "|r (" .. (entry.zoneName or "") .. ")")
        return
    end
    if ns.QuestData and ns.QuestData.PinWaypoint and entry.uiMapId and entry.x and entry.y then
        local sub = entry.subName or ""
        if entry.zoneName and entry.zoneName ~= "" and not string.find(sub, entry.zoneName, 1, true) then
            sub = (sub ~= "" and (sub .. " • " .. entry.zoneName)) or entry.zoneName
        end
        ns.QuestData.PinWaypoint({
            title = entry.name or "Waypoint",
            subtext = sub,
            uiMapId = entry.uiMapId,
            x = entry.x,
            y = entry.y,
            kind = (entry.kind == "QUEST") and "PICKUP" or "CUSTOM",
            questId = entry.questId,
            npcId = entry.npcId,
        })
        ns.Print("GPS routed to |cff00ff96" .. (entry.name or "Target") .. "|r" .. (entry.zoneName ~= "" and (" (" .. entry.zoneName .. ")") or ""))
    end
end

function QuickFind.RouteToNearest(presetKey)
    local list = QuickFind.FindByPreset(presetKey, 1)
    if list and list[1] and list[1].entry then
        QuickFind.RouteToEntry(list[1].entry)
        return list[1].entry
    end
    ns.Print("|cffffcc00No matching " .. tostring(presetKey) .. " found in QuestieDB.|r")
    return nil
end

--------------------------------------------------------------------------------
-- Optional Map Overlay POI Layer Queries (Rares, Town Services, Gathering Nodes)
--------------------------------------------------------------------------------
function QuickFind.GetZoneRares(uiMapId)
    if not uiMapId then return nil end
    if not EnsureServiceIndex() then return nil end
    return zoneRaresCache[uiMapId]
end

function QuickFind.GetZoneServices(uiMapId)
    if not uiMapId then return nil end
    if not EnsureServiceIndex() then return nil end
    return zoneServicesCache[uiMapId]
end

function QuickFind.GetZoneGathering(uiMapId)
    if not uiMapId then return nil end
    if zoneGatherCache[uiMapId] ~= nil then
        return zoneGatherCache[uiMapId]
    end
    local lib = GetLib()
    local zdb = GetZoneDB()
    if not (lib and lib.Object and type(lib.Object.GetAllIds) == "function" and zdb
        and type(zdb.GetAreaIdByUiMapId) == "function") then
        return nil
    end

    local okA, targetAreaId = pcall(zdb.GetAreaIdByUiMapId, zdb, uiMapId)
    if not okA or type(targetAreaId) ~= "number" or targetAreaId <= 0 then
        zoneGatherCache[uiMapId] = {}
        return zoneGatherCache[uiMapId]
    end

    local out = {}
    local okO, objIds = pcall(lib.Object.GetAllIds)
    if okO and type(objIds) == "table" then
        local getObj = lib.Object.Get
        for i = 1, #objIds do
            if #out >= 140 then break end
            local oid = objIds[i]
            local spawns = getObj(oid, "spawns")
            local coords = (type(spawns) == "table") and spawns[targetAreaId] or nil
            if type(coords) == "table" and #coords > 0 then
                local name = ns.SafeString(getObj(oid, "name"), "")
                if name ~= "" then
                    local low = string.lower(name)
                    local gKind = nil
                    if MatchesAnyPattern(low, HERB_PATTERNS) then
                        gKind = "HERB"
                    elseif MatchesAnyPattern(low, ORE_PATTERNS) then
                        gKind = "ORE"
                    elseif MatchesAnyPattern(low, CHEST_PATTERNS) then
                        gKind = "CHEST"
                    end
                    if gKind then
                        -- Spread-thin dense spawns so we stay crisp and under pin caps
                        local step = math.max(1, math.floor(#coords / 14))
                        for ci = 1, #coords, step do
                            if #out >= 140 then break end
                            local c = coords[ci]
                            local x, y = tonumber(c[1]), tonumber(c[2])
                            if x and y and x > 0 and y > 0 and x <= 100 and y <= 100 then
                                out[#out + 1] = {
                                    id = oid,
                                    name = name,
                                    gatherKind = gKind,
                                    uiMapId = uiMapId,
                                    x = x / 100.0,
                                    y = y / 100.0,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    zoneGatherCache[uiMapId] = out
    return out
end

function QuickFind.Invalidate()
    serviceIndexBuilt = false
    serviceIndexFaction = nil
    zoneRaresCache = {}
    zoneServicesCache = {}
    zoneGatherCache = {}
end
