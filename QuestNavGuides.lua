--------------------------------------------------------------------------------
-- QuestPad Curated Quest-Aware Navigation Guides (Parkour, Hidden Trails & Forever Chains)
-- Provides ordered step-by-step waypoints + live Compass callouts for tricky quests
-- whose terrain tricks (wall climbs, dam drops, gap jumps, hidden trails) cannot be
-- inferred from flat start/end coordinates alone.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local QuestNavGuides = {}
ns.QuestNavGuides = QuestNavGuides

local function NormTitle(s)
    if type(s) ~= "string" then return "" end
    local c = string.lower(s)
    c = string.gsub(c, "[^%w%s]", "")
    c = string.gsub(c, "%s+", " ")
    c = string.gsub(c, "^%s+", "")
    c = string.gsub(c, "%s+$", "")
    return c
end

--------------------------------------------------------------------------------
-- Curated Guide Registry
-- Each guide entry may match by:
--   ids = { questId, ... }      (optional exact quest IDs)
--   titles = { "Quest Name" }   (normalized title match — resilient across Classic/SoD/Forever!)
--   faction = "Alliance"|"Horde"|nil
--   steps = {
--     { map = uiMapId, x = 0..100, y = 0..100, kind = "TRAIL"|"CLIMB"|"JUMP"|"INTERACT", tip = "Short Compass tip" },
--     ...
--   }
--------------------------------------------------------------------------------
local GUIDES = {
    -- =========================================================================
    -- COZY SLEEPING BAG QUESTLINE (WoW: Forever / Season of Discovery)
    -- =========================================================================
    {
        ids = { 79008 },
        titles = { "...and that note you found", "and that note you found" },
        faction = "Alliance",
        chain = "Cozy Sleeping Bag (1/6)",
        steps = {
            { map = 1413, x = 46.1, y = 74.3, kind = "INTERACT", tip = "Inspect Burned-Out Remains south of Camp Taurajo" },
        },
    },
    {
        ids = { 79007 },
        titles = { "...and that note you found", "and that note you found" },
        faction = "Horde",
        chain = "Cozy Sleeping Bag (1/6)",
        steps = {
            { map = 1436, x = 37.1, y = 50.1, kind = "INTERACT", tip = "Inspect Burned-Out Remains at Alexston Farmstead" },
        },
    },
    {
        ids = { 79192 },
        titles = { "Stepping Stones" },
        chain = "Cozy Sleeping Bag (2/6)",
        steps = {
            { map = 1442, x = 50.9, y = 52.3, kind = "TRAIL",    tip = "Take narrow mountain trail NE out of Sun Rock Retreat" },
            { map = 1442, x = 46.2, y = 51.8, kind = "TRAIL",    tip = "Follow upper ridge path west to abandoned camp" },
            { map = 1442, x = 40.6, y = 52.4, kind = "INTERACT", tip = "Click Pocket Litter at the abandoned camp" },
        },
    },
    {
        ids = { 79974 },
        titles = { "Scramble" },
        chain = "Cozy Sleeping Bag (3/6)",
        steps = {
            { map = 1442, x = 40.4, y = 51.6, kind = "CLIMB",    tip = "Climb north up the ridge above the camp" },
            { map = 1442, x = 39.9, y = 50.5, kind = "JUMP",     tip = "Jump across the ridge gap toward the Mound of Dirt" },
            { map = 1442, x = 39.6, y = 49.8, kind = "INTERACT", tip = "Click the Mound of Dirt across the gap" },
        },
    },
    {
        ids = { 79975 },
        titles = { "Wet Job" },
        chain = "Cozy Sleeping Bag (4/6)",
        steps = {
            { map = 1432, x = 49.4, y = 14.2, kind = "TRAIL",    tip = "Walk onto top center of Stonewrought Dam" },
            { map = 1432, x = 49.4, y = 13.3, kind = "JUMP",     tip = "Drop carefully onto north dam ledge (carved stone faces)" },
            { map = 1432, x = 49.4, y = 12.9, kind = "INTERACT", tip = "Click Carved Eagle Figurine on the dam ledge" },
        },
    },
    {
        ids = { 79976 },
        titles = { "Eagle's Fist", "Eagles Fist" },
        chain = "Cozy Sleeping Bag (5/6)",
        steps = {
            { map = 1424, x = 87.3, y = 49.6, kind = "CLIMB",    tip = "Climb angled wooden cart onto Thoradin's Wall (Hillsbrad side)" },
            { map = 1417, x = 21.4, y = 24.4, kind = "TRAIL",    tip = "Walk along top of Thoradin's Wall into broken tower" },
            { map = 1417, x = 22.4, y = 24.2, kind = "INTERACT", tip = "Click hanging Messenger Bag inside Thoradin's Wall" },
        },
    },
    {
        ids = { 79980 },
        titles = { "This Must Be The Place" },
        chain = "Cozy Sleeping Bag (6/6)",
        steps = {
            { map = 1424, x = 87.3, y = 49.6, kind = "CLIMB",    tip = "Climb wooden cart onto Thoradin's Wall (if not already up)" },
            { map = 1417, x = 22.4, y = 24.2, kind = "INTERACT", tip = "Click Hastily Rolled-Up Satchel under Messenger Bag" },
        },
    },

    -- =========================================================================
    -- ICONIC CLASSIC TRICKY-TERRAIN & HIDDEN-PATH QUESTS
    -- =========================================================================
    {
        ids = { 1264, 1265 },
        titles = { "The Missing Diplomat" },
        faction = "Alliance",
        chain = "Sentry Point Approach",
        steps = {
            { map = 1445, x = 59.7, y = 41.1, kind = "TRAIL",    tip = "Follow north road out of Theramore toward Sentry Point" },
            { map = 1445, x = 59.7, y = 41.1, kind = "INTERACT", tip = "Approach Sentry Point tower to trigger Archmage Tervosh" },
        },
        onlyWhenMap = 1445,
    },
    {
        ids = { 2936, 2937 },
        titles = { "The Spider God", "Summoning Shadra" },
        chain = "Shadra'Alor Altar Climb",
        steps = {
            { map = 1425, x = 35.1, y = 66.2, kind = "TRAIL",    tip = "Enter Shadra'Alor ruins from the northern road" },
            { map = 1425, x = 34.7, y = 72.6, kind = "CLIMB",    tip = "Climb stone stairs up to the high altar platform" },
        },
        onlyWhenMap = 1425,
    },
    {
        ids = { 2782, 2877, 2990 },
        titles = { "Rin'ji's Secret", "Rinjis Secret" },
        chain = "Jinth'Alor Cliff Ascent",
        steps = {
            { map = 1425, x = 58.6, y = 68.4, kind = "TRAIL",    tip = "Take the main sloped ramp at base of Jintha'Alor" },
            { map = 1425, x = 63.5, y = 72.2, kind = "CLIMB",    tip = "Follow winding tier stairs to the upper cliff plateau" },
        },
        onlyWhenMap = 1425,
    },
}

local byId = {}
local byTitle = {}

for i = 1, #GUIDES do
    local g = GUIDES[i]
    if g.ids then
        for _, qid in ipairs(g.ids) do
            byId[qid] = byId[qid] or {}
            table.insert(byId[qid], g)
        end
    end
    if g.titles then
        for _, t in ipairs(g.titles) do
            local nt = NormTitle(t)
            if nt ~= "" then
                byTitle[nt] = byTitle[nt] or {}
                table.insert(byTitle[nt], g)
            end
        end
    end
end

local function PickMatchingGuide(list, playerFaction, targetUiMapId)
    if not list then return nil end
    for i = 1, #list do
        local g = list[i]
        local facOk = (not g.faction) or (not playerFaction) or (g.faction == playerFaction)
        local mapOk = (not g.onlyWhenMap) or (targetUiMapId == g.onlyWhenMap)
        if facOk and mapOk then
            return g
        end
    end
    return nil
end

function QuestNavGuides.GetGuide(questId, questTitle, playerFaction, targetUiMapId)
    if questId and byId[questId] then
        local g = PickMatchingGuide(byId[questId], playerFaction, targetUiMapId)
        if g then return g end
    end
    if questTitle and questTitle ~= "" then
        local nt = NormTitle(questTitle)
        if nt ~= "" and byTitle[nt] then
            local g = PickMatchingGuide(byTitle[nt], playerFaction, targetUiMapId)
            if g then return g end
        end
    end
    return nil
end

-- Helper to register additional custom guides at runtime or from future expansions
function QuestNavGuides.RegisterGuide(def)
    if type(def) ~= "table" or type(def.steps) ~= "table" or #def.steps == 0 then return end
    table.insert(GUIDES, def)
    if def.ids then
        for _, qid in ipairs(def.ids) do
            byId[qid] = byId[qid] or {}
            table.insert(byId[qid], def)
        end
    end
    if def.titles then
        for _, t in ipairs(def.titles) do
            local nt = NormTitle(t)
            if nt ~= "" then
                byTitle[nt] = byTitle[nt] or {}
                table.insert(byTitle[nt], def)
            end
        end
    end
end
