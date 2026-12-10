local _, ns = ...

local QuestItemHelper = {}
ns.QuestItemHelper = QuestItemHelper

local MACRO_NAME = "QPAD_ITEM"
local PARTY_MACRO_NAME = "QPAD_PARTY"
local partyShortcutAutoSlot = nil
local frame = nil
local secureBtn = nil
local iconTex = nil
local titleFS = nil
local subFS = nil
local cdFrame = nil

local activeItem = nil -- { itemId, name, icon, questTitle }
local pendingSecureUpdate = false
local pendingInit = false
local pendingDragStop = false
local LAST_MACRO_UNSET = {}
local lastMacroItemId = LAST_MACRO_UNSET
local cachedMacroBindLabel = nil
local cachedMacroOnBar = false

--------------------------------------------------------------------------------
-- Live Action Bar & Controller Keybind Scanner for QPAD_ITEM Macro
--------------------------------------------------------------------------------
local function PickBestBindingKey(cmd)
    if type(cmd) ~= "string" or cmd == "" or type(GetBindingKey) ~= "function" then return nil end
    local ok, k1, k2 = pcall(GetBindingKey, cmd)
    if not ok then return nil end
    local keys = {}
    if type(k1) == "string" and not ns.IsSecret(k1) and k1 ~= "" then table.insert(keys, k1) end
    if type(k2) == "string" and not ns.IsSecret(k2) and k2 ~= "" then table.insert(keys, k2) end
    if #keys == 0 then return nil end

    local wantPad = ns.IsGamepadActive()
    for i = 1, #keys do
        local isPad = ns.IsGamepadBindingKey(keys[i])
        if (wantPad and isPad) or (not wantPad and not isPad) then
            return keys[i]
        end
    end
    return keys[1]
end

local function ActionSlotToBindingCommand(slot)
    if type(slot) ~= "number" or slot < 1 then return nil end
    if slot <= 12 then
        return "ACTIONBUTTON" .. slot
    elseif slot <= 24 then
        return "ACTIONBUTTON" .. (slot - 12)
    elseif slot <= 36 then
        return "MULTIACTIONBAR3BUTTON" .. (slot - 24)
    elseif slot <= 48 then
        return "MULTIACTIONBAR4BUTTON" .. (slot - 36)
    elseif slot <= 60 then
        return "MULTIACTIONBAR2BUTTON" .. (slot - 48)
    elseif slot <= 72 then
        return "MULTIACTIONBAR1BUTTON" .. (slot - 60)
    elseif slot <= 132 then
        -- Bonus / Stance / Form / Stealth bars (Warriors, Rogues, Druids, etc.)
        return "ACTIONBUTTON" .. (((slot - 1) % 12) + 1)
    elseif slot >= 145 and slot <= 156 then
        return "MULTIACTIONBAR5BUTTON" .. (slot - 144)
    elseif slot >= 157 and slot <= 168 then
        return "MULTIACTIONBAR6BUTTON" .. (slot - 156)
    elseif slot >= 169 and slot <= 180 then
        return "MULTIACTIONBAR7BUTTON" .. (slot - 168)
    end
    return nil
end

local function IsSlotOurMacro(slot, macroIdx)
    if type(slot) ~= "number" or slot < 1 or type(GetActionInfo) ~= "function" then return false end
    local ok, aType, aId = pcall(GetActionInfo, slot)
    if not ok or aType ~= "macro" then return false end
    if macroIdx and macroIdx > 0 and aId == macroIdx then
        return true
    end
    if type(GetActionText) == "function" then
        local okT, aText = pcall(GetActionText, slot)
        if okT and type(aText) == "string" and not ns.IsSecret(aText) and aText == MACRO_NAME then
            return true
        end
    end
    return false
end

local function ExtractBindingFromButton(btn)
    if type(btn) ~= "table" then return nil end
    -- 1) Explicit commandName / bindingAction on button
    local cmd = ns.SafeString(btn.commandName or btn.bindingAction, "")
    if cmd == "" and type(btn.GetAttribute) == "function" then
        local okA, attr = pcall(btn.GetAttribute, btn, "binding")
        if okA and type(attr) == "string" and not ns.IsSecret(attr) then cmd = attr end
    end
    if cmd ~= "" then
        local k = PickBestBindingKey(cmd)
        if k then return ns.FormatKeybind(k, 16) end
    end
    -- 2) Direct CLICK binding on button's global name (used by Blizzard Gamepad Action Bars & custom bars!)
    local bName = (type(btn.GetName) == "function") and ns.SafeString(btn:GetName(), "") or ""
    if bName ~= "" then
        local k = PickBestBindingKey("CLICK " .. bName .. ":LeftButton")
        if k then return ns.FormatKeybind(k, 16) end
    end
    -- 3) Action slot -> standard binding command
    local slot = ns.SafeNumber(btn.action, 0)
    if slot > 0 then
        local slotCmd = ActionSlotToBindingCommand(slot)
        local k = slotCmd and PickBestBindingKey(slotCmd) or nil
        if k then return ns.FormatKeybind(k, 16) end
    end
    -- 4) Visible HotKey FontString on button (fallback for custom bar addons / Forever Gamepad bars)
    if btn.HotKey and type(btn.HotKey.GetText) == "function" then
        local okH, hk = pcall(btn.HotKey.GetText, btn.HotKey)
        if okH and type(hk) == "string" and not ns.IsSecret(hk) then
            local clean = hk:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
            if clean ~= "" and clean ~= "●" and clean ~= (RANGE_INDICATOR or "●") then
                return clean
            end
        end
    end
    return nil
end

local function ScanButtonTreeForMacro(root, macroIdx, depth)
    if type(root) ~= "table" or depth > 4 then return nil, false end
    if root.IsForbidden and root:IsForbidden() then return nil, false end
    local foundOnBar = false

    -- Check if this frame itself is an action button holding QPAD_ITEM
    local slot = ns.SafeNumber(root.action, 0)
    if slot <= 0 and type(root.GetAttribute) == "function" then
        local okA, a = pcall(root.GetAttribute, root, "action")
        if okA then slot = ns.SafeNumber(a, 0) end
    end
    if slot > 0 and IsSlotOurMacro(slot, macroIdx) then
        foundOnBar = true
        local lbl = ExtractBindingFromButton(root)
        if lbl then return lbl, true end
    end

    if type(root.GetChildren) == "function" then
        local okC, children = pcall(function() return { root:GetChildren() } end)
        if okC and type(children) == "table" then
            for i = 1, #children do
                local lbl, onBar = ScanButtonTreeForMacro(children[i], macroIdx, depth + 1)
                if lbl then return lbl, true end
                if onBar then foundOnBar = true end
            end
        end
    end
    return nil, foundOnBar
end

local function ResolveMacroBinding()
    if ns.InCombat() then
        return cachedMacroBindLabel, cachedMacroOnBar
    end
    local macroIdx = (type(GetMacroIndexByName) == "function") and ns.SafeNumber(GetMacroIndexByName(MACRO_NAME), 0) or 0
    if macroIdx <= 0 then
        return nil, false
    end

    local fallbackOnBar = false

    -- 1) Check Blizzard's Forever 16001 Gamepad Action Bars first when Gamepad UI is active
    local gpRoot = _G["GamepadMainActionBarFrame"]
    if gpRoot then
        local lbl, onBar = ScanButtonTreeForMacro(gpRoot, macroIdx, 0)
        if lbl then return lbl, true end
        if onBar then fallbackOnBar = true end
    end

    -- 2) Check visible standard Blizzard action bar button frames directly (respects current Warrior stance / page!)
    local barPrefixes = {
        "ActionButton",
        "MultiBarBottomLeftButton",
        "MultiBarBottomRightButton",
        "MultiBarRightButton",
        "MultiBarLeftButton",
        "MultiBar5Button",
        "MultiBar6Button",
        "MultiBar7Button",
    }
    for p = 1, #barPrefixes do
        local pref = barPrefixes[p]
        for i = 1, 12 do
            local btn = _G[pref .. i]
            if btn then
                local slot = ns.SafeNumber(btn.action, 0)
                if slot > 0 and IsSlotOurMacro(slot, macroIdx) then
                    fallbackOnBar = true
                    local lbl = ExtractBindingFromButton(btn)
                    if lbl then return lbl, true end
                end
            end
        end
    end

    -- 3) Full 1..180 action slot scan (prioritize currently active bonus/stance bar page first!)
    local bonusOffset = (type(GetBonusBarOffset) == "function") and ns.SafeNumber(GetBonusBarOffset(), 0) or 0
    local page = (type(GetActionBarPage) == "function") and ns.SafeNumber(GetActionBarPage(), 1) or 1
    local activeStart = (bonusOffset > 0) and ((6 + bonusOffset - 1) * 12 + 1) or ((page - 1) * 12 + 1)
    local activeEnd = activeStart + 11

    local matchedSlot = nil
    for slot = activeStart, activeEnd do
        if IsSlotOurMacro(slot, macroIdx) then
            matchedSlot = slot
            break
        end
    end
    if not matchedSlot then
        for slot = 1, 180 do
            if IsSlotOurMacro(slot, macroIdx) then
                matchedSlot = slot
                break
            end
        end
    end

    if matchedSlot then
        local cmd = ActionSlotToBindingCommand(matchedSlot)
        local key = cmd and PickBestBindingKey(cmd) or nil
        if key then
            return ns.FormatKeybind(key, 16), true
        end
        return nil, true
    end

    return nil, fallbackOnBar
end

--------------------------------------------------------------------------------
-- Bag & Active Quest Usable Item Scanner (C_Container + C_Item + QuestieDB)
--------------------------------------------------------------------------------
local function GetItemSpellName(itemIdOrLink)
    if C_Item and type(C_Item.GetItemSpell) == "function" then
        local ok, spellName = pcall(C_Item.GetItemSpell, itemIdOrLink)
        if ok and type(spellName) == "string" and not ns.IsSecret(spellName) and spellName ~= "" then
            return spellName
        end
    elseif type(GetItemSpell) == "function" then
        local ok, spellName = pcall(GetItemSpell, itemIdOrLink)
        if ok and type(spellName) == "string" and not ns.IsSecret(spellName) and spellName ~= "" then
            return spellName
        end
    end
    return nil
end

local function GetBagItemMap()
    local bagItems = {}
    if not (C_Container and type(C_Container.GetContainerNumSlots) == "function" and type(C_Container.GetContainerItemInfo) == "function") then
        return bagItems
    end
    for bag = 0, 4 do
        local slots = ns.SafeNumber(C_Container.GetContainerNumSlots(bag), 0)
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and not ns.IsSecret(info) and info.itemID and not ns.IsSecret(info.itemID) then
                local id = info.itemID
                if not bagItems[id] then
                    bagItems[id] = {
                        itemId = id,
                        link = ns.SafeString(info.hyperlink, nil),
                        icon = ns.SafeValue(info.iconFileID, nil),
                        bag = bag,
                        slot = slot,
                    }
                end
            end
        end
    end
    return bagItems
end

local function GetCurrentActiveQuestId(questsById)
    -- 1) Explicitly pinned quest
    local pinnedId = ns.QuestData and ns.QuestData.GetPinnedQuestId and ns.QuestData.GetPinnedQuestId() or nil
    if pinnedId then
        return pinnedId
    end

    -- 2) If a custom waypoint (e.g. pickup ! or party quest) is pinned, only match if it links to an active personal quest
    local pwp = ns.QuestData and ns.QuestData.GetPinnedWaypoint and ns.QuestData.GetPinnedWaypoint() or nil
    if pwp then
        if pwp.questId and questsById[pwp.questId] then
            return pwp.questId
        end
        return nil
    end

    -- 3) Current compass auto-target quest
    if ns.QuestData and ns.QuestData.GetCompassTarget then
        local target = ns.QuestData.GetCompassTarget()
        if target and not target.isParty and target.questId and questsById[target.questId] then
            return target.questId
        end
    end

    -- 4) Fallback for instances/dungeons where world coordinates are unavailable: Blizzard super-tracked quest
    if C_SuperTrack and type(C_SuperTrack.GetSuperTrackedQuestID) == "function" then
        local okS, stId = pcall(C_SuperTrack.GetSuperTrackedQuestID)
        if okS and type(stId) == "number" and not ns.IsSecret(stId) and stId > 0 and questsById[stId] then
            return stId
        end
    end

    return nil
end

local function FindUsableQuestItem()
    local quests = ns.QuestData and ns.QuestData.GetActiveQuests(false) or {}
    if #quests == 0 then return nil end

    -- Only consider active, incomplete, non-failed quests in the player's quest log
    local incompleteById = {}
    local incompleteList = {}
    for i = 1, #quests do
        local q = quests[i]
        if q and q.questId and not q.isComplete and not q.isFailed then
            incompleteById[q.questId] = q
            table.insert(incompleteList, q)
        end
    end
    if #incompleteList == 0 then return nil end

    local activeQuestId = GetCurrentActiveQuestId(incompleteById)
    local onlyActive = not (ns.db and ns.db.itemHelper and ns.db.itemHelper.onlyActiveQuest == false)

    local ordered = {}
    local orderedById = {}
    if activeQuestId and incompleteById[activeQuestId] then
        local aq = incompleteById[activeQuestId]
        table.insert(ordered, aq)
        orderedById[aq.questId] = aq
    end
    if not onlyActive then
        for i = 1, #incompleteList do
            local q = incompleteList[i]
            if not orderedById[q.questId] then
                table.insert(ordered, q)
                orderedById[q.questId] = q
            end
        end
    end
    if #ordered == 0 then return nil end

    local bagMap = GetBagItemMap()

    -- 1) Blizzard native GetQuestLogSpecialItemInfo for candidate active quest(s)
    if type(GetQuestLogSpecialItemInfo) == "function" then
        for i = 1, #ordered do
            local q = ordered[i]
            if q.logIndex then
                local ok, link, icon = pcall(GetQuestLogSpecialItemInfo, q.logIndex)
                if ok and type(link) == "string" and not ns.IsSecret(link) then
                    local id = tonumber(string.match(link, "item:(%d+)"))
                    if id and bagMap[id] then
                        local name = (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(id))) or ("Quest Item #" .. id)
                        return {
                            itemId = id,
                            name = ns.SafeString(name, "Quest Item"),
                            icon = icon or bagMap[id].icon or 134400,
                            questTitle = q.title,
                            questId = q.questId,
                        }
                    end
                end
            end
        end
    end

    -- 2) QuestieDB Quest -> Item links (SpellItemId, sourceItemId, requiredSourceItems, ObjectiveData)
    if ns.QuestData and ns.QuestData.IsQuestieReady() and ns.QuestData.GetDB then
        local qdb = ns.QuestData.GetDB()
        if qdb and type(qdb.GetQuest) == "function" then
            for i = 1, #ordered do
                local q = ordered[i]
                local okQ, qObj = pcall(qdb.GetQuest, q.questId)
                if okQ and qObj then
                    local candidates = {}
                    local seen = {}
                    local function AddCand(itemId)
                        if type(itemId) == "number" and itemId > 0 and not seen[itemId] then
                            seen[itemId] = true
                            table.insert(candidates, itemId)
                        end
                    end
                    AddCand(qObj.SpellItemId)
                    AddCand(qObj.sourceItemId)
                    if type(qObj.requiredSourceItems) == "table" then
                        for _, id in pairs(qObj.requiredSourceItems) do
                            AddCand(id)
                        end
                    end
                    if type(qObj.ObjectiveData) == "table" then
                        for o = 1, #qObj.ObjectiveData do
                            local od = qObj.ObjectiveData[o]
                            if od then
                                if od.ItemSourceId then AddCand(od.ItemSourceId) end
                                if od.Type == "item" and od.Id then AddCand(od.Id) end
                            end
                        end
                    end
                    for c = 1, #candidates do
                        local id = candidates[c]
                        if id and bagMap[id] and GetItemSpellName(bagMap[id].link or id) then
                            local name, _, _, _, _, _, _, _, _, tex = C_Item.GetItemInfo(id)
                            return {
                                itemId = id,
                                name = ns.SafeString(name, "Quest Item"),
                                icon = tex or bagMap[id].icon or 134400,
                                questTitle = q.title,
                                questId = q.questId,
                            }
                        end
                    end
                end
            end
        end

        -- 3) QuestieDB Item -> Quest reverse link (strictly verified against candidate active quest(s))
        if qdb and type(qdb.GetItem) == "function" then
            for id, b in pairs(bagMap) do
                if GetItemSpellName(b.link or id) then
                    local okI, itemObj = pcall(qdb.GetItem, qdb, id)
                    if okI and type(itemObj) == "table" then
                        local matchedQuest = nil
                        if type(itemObj.relatedQuests) == "table" then
                            for _, qid in pairs(itemObj.relatedQuests) do
                                if orderedById[qid] then
                                    matchedQuest = orderedById[qid]
                                    break
                                end
                            end
                        end
                        if matchedQuest then
                            local name, _, _, _, _, _, _, _, _, tex = C_Item.GetItemInfo(b.link or id)
                            return {
                                itemId = id,
                                name = ns.SafeString(name or itemObj.name, "Quest Item"),
                                icon = tex or b.icon or 134400,
                                questTitle = matchedQuest.title,
                                questId = matchedQuest.questId,
                            }
                        end
                    end
                end
            end
        end
    end

    return nil
end

--------------------------------------------------------------------------------
-- Synced Blizzard Macro (QPAD_ITEM) for 1-Button Controller Execution
--------------------------------------------------------------------------------
local function SyncItemMacro(itemId, forceCreate)
    if not forceCreate and not (ns.db and ns.db.itemHelper and ns.db.itemHelper.syncMacro) then return end
    if ns.InCombat() then
        pendingSecureUpdate = true
        return
    end
    if not (type(GetMacroIndexByName) == "function" and type(EditMacro) == "function" and type(CreateMacro) == "function") then
        return
    end
    local idx = GetMacroIndexByName(MACRO_NAME)
    if not forceCreate and idx and idx > 0 and itemId == lastMacroItemId then
        return
    end

    local body = itemId and ("#showtooltip\n/use item:" .. tostring(itemId)) or "#showtooltip\n/qpad"
    if idx and idx > 0 then
        pcall(EditMacro, idx, MACRO_NAME, "INV_MISC_QUESTIONMARK", body)
        lastMacroItemId = itemId
    else
        local numGlobal = (type(GetNumMacros) == "function") and ns.SafeNumber(select(1, GetNumMacros()), 120) or 120
        if numGlobal < 120 then
            local ok = pcall(CreateMacro, MACRO_NAME, "INV_MISC_QUESTIONMARK", body, false)
            if ok then
                lastMacroItemId = itemId
            end
        end
    end
end

function QuestItemHelper.GrabMacro()
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before grabbing the quest item macro.|r")
        return
    end
    SyncItemMacro(activeItem and activeItem.itemId or nil, true)
    if type(GetMacroIndexByName) == "function" and type(PickupMacro) == "function" then
        local idx = GetMacroIndexByName(MACRO_NAME)
        if idx and idx > 0 then
            PickupMacro(idx)
            ns.Print("Picked up macro |cff4fd1ff" .. MACRO_NAME .. "|r — drop it onto any Controller action slot!")
            return
        end
    end
    ns.Print("|cffffcc00Could not create macro (check if global macro slots are full).|r")
end

-- 1-Button Controller Hotbar Macro to open/toggle QuestPad Hub (no keyboard needed!)
function QuestItemHelper.GrabHubMacro()
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before grabbing the Hub macro.|r")
        return
    end
    if not (type(GetMacroIndexByName) == "function" and type(CreateMacro) == "function" and type(PickupMacro) == "function") then
        return
    end
    local hubMacro = "QPAD_HUB"
    local idx = GetMacroIndexByName(hubMacro)
    if not idx or idx == 0 then
        local numGlobal = (type(GetNumMacros) == "function") and ns.SafeNumber(select(1, GetNumMacros()), 120) or 120
        if numGlobal < 120 then
            pcall(CreateMacro, hubMacro, "INV_Misc_Map_01", "#showtooltip\n/qpad", false)
            idx = GetMacroIndexByName(hubMacro)
        end
    end
    if idx and idx > 0 then
        PickupMacro(idx)
        ns.Print("Picked up macro |cff4fd1ff" .. hubMacro .. "|r — drop it onto any Controller action slot to open QuestPad!")
    else
        ns.Print("|cffffcc00Could not create macro (check if global macro slots are full).|r")
    end
end

--------------------------------------------------------------------------------
-- Auto-Map QPAD_PARTY Macro onto Forever's Empty L1+R1+Cross (PAD1) Shortcut Slot!
--------------------------------------------------------------------------------
local function EnsurePartyMacro()
    if ns.InCombat() then return 0 end
    if not (type(GetMacroIndexByName) == "function" and type(CreateMacro) == "function") then
        return 0
    end
    local body = "#showtooltip\n/qpad focusparty"
    local icon = "INV_Misc_GroupLooking"
    local idx = GetMacroIndexByName(PARTY_MACRO_NAME) or 0
    if idx > 0 then
        if type(EditMacro) == "function" then
            pcall(EditMacro, idx, PARTY_MACRO_NAME, icon, body)
        end
        return idx
    end
    local numGlobal = (type(GetNumMacros) == "function") and ns.SafeNumber(select(1, GetNumMacros()), 120) or 120
    if numGlobal < 120 then
        pcall(CreateMacro, PARTY_MACRO_NAME, icon, body, false)
        return GetMacroIndexByName(PARTY_MACRO_NAME) or 0
    end
    return 0
end

local function CollectActionButtons(root, out, depth)
    if type(root) ~= "table" or depth > 4 then return end
    if root.IsForbidden and root:IsForbidden() then return end
    local slot = ns.SafeNumber(root.action, 0)
    if slot <= 0 and type(root.GetAttribute) == "function" then
        local okA, a = pcall(root.GetAttribute, root, "action")
        if okA then slot = ns.SafeNumber(a, 0) end
    end
    if slot > 0 then
        table.insert(out, { btn = root, slot = slot })
    end
    if type(root.GetChildren) == "function" then
        local okC, children = pcall(function() return { root:GetChildren() } end)
        if okC and type(children) == "table" then
            for i = 1, #children do
                CollectActionButtons(children[i], out, depth + 1)
            end
        end
    end
end

local function IsSlotPartyMacro(slot, macroIdx)
    if type(slot) ~= "number" or slot < 1 or type(GetActionInfo) ~= "function" then return false end
    local ok, aType, aId = pcall(GetActionInfo, slot)
    if not ok or aType ~= "macro" then return false end
    if macroIdx and macroIdx > 0 and aId == macroIdx then return true end
    if type(GetActionText) == "function" then
        local okT, aText = pcall(GetActionText, slot)
        if okT and type(aText) == "string" and not ns.IsSecret(aText) and aText == PARTY_MACRO_NAME then
            return true
        end
    end
    return false
end

function QuestItemHelper.IsPartyMacroOnShortcutsBar()
    if partyShortcutAutoSlot and type(GetMacroIndexByName) == "function" then
        local idx = GetMacroIndexByName(PARTY_MACRO_NAME) or 0
        if idx > 0 and IsSlotPartyMacro(partyShortcutAutoSlot, idx) then
            return true
        end
    end
    return false
end

function QuestItemHelper.AutoMapPartyShortcut(verbose)
    if ns.InCombat() then
        if verbose then ns.Print("|cffff5555Leave combat before auto-mapping shortcuts.|r") end
        return false
    end
    if not (type(HasAction) == "function" and type(PlaceAction) == "function" and type(PickupMacro) == "function") then
        return false
    end

    local bar = _G["GamepadMainActionBarFramePageUnitShortcutsActionBar"]
    if not bar then
        if verbose then ns.Print("|cffffcc00Blizzard's L1+R1 Shortcuts Bar isn't active yet — drop macro |cff4fd1ffQPAD_PARTY|r onto any slot (/qpad partymacro).|r") end
        return false
    end

    local btns = {}
    CollectActionButtons(bar, btns, 0)
    if #btns == 0 then
        if verbose then
            ns.Print("|cffffcc00Blizzard's L1+R1 Shortcuts Bar doesn't accept macros — no mapping needed! Just hold |cff00ff96L1+R1+Cross|r directly, or bind |cff4fd1ffFocus HUD Party Quests|r in Keybindings -> QuestPad (or |cff4fd1ff/qpad partymacro|r for a normal bar slot).|r")
        end
        return false
    end

    local macroIdx = EnsurePartyMacro()
    if macroIdx <= 0 then
        if verbose then ns.Print("|cffffcc00Could not create QPAD_PARTY macro (global macro slots full).|r") end
        return false
    end

    -- 1) Already placed on Shortcuts Bar?
    for i = 1, #btns do
        if IsSlotPartyMacro(btns[i].slot, macroIdx) then
            partyShortcutAutoSlot = btns[i].slot
            if verbose then ns.Print("|cff00ff96QPAD_PARTY is already mapped on your L1+R1 Shortcuts Bar!|r") end
            return true
        end
    end

    -- 2) Find the exact empty PAD1 / Cross (bottom-right) slot on ShortcutsActionBar (NEVER overwrite a filled slot!)
    local emptyBtns = {}
    local sumX, countX = 0, 0
    for i = 1, #btns do
        local b = btns[i]
        local cx, cy = nil, nil
        if type(b.btn.GetCenter) == "function" then
            local okC, x, y = pcall(b.btn.GetCenter, b.btn)
            if okC and type(x) == "number" and type(y) == "number" then
                cx, cy = x, y
                sumX = sumX + x
                countX = countX + 1
            end
        end
        b.cx, b.cy = cx, cy
        local okH, has = pcall(HasAction, b.slot)
        if okH and not has then
            table.insert(emptyBtns, b)
        end
    end

    if #emptyBtns == 0 then
        if verbose then ns.Print("|cffffcc00No empty slot left on L1+R1 Shortcuts Bar (didn't overwrite your existing shortcuts).|r") end
        return false
    end

    local chosen = nil
    -- Priority A: Explicitly named/bound PAD1 / Cross slot
    for i = 1, #emptyBtns do
        local b = emptyBtns[i]
        local nm = (type(b.btn.GetName) == "function") and ns.SafeString(b.btn:GetName(), "") or ""
        local bk = ns.SafeString(b.btn.gamepadKey or b.btn.bindingAction or b.btn.commandName, "")
        local up = string.upper(nm .. " " .. bk)
        if string.find(up, "PAD1", 1, true) or string.find(up, "CROSS", 1, true) then
            chosen = b
            break
        end
    end

    -- Priority B: Only 1 empty slot on the whole bar (exact match for the empty X circle!)
    if not chosen and #emptyBtns == 1 then
        chosen = emptyBtns[1]
    end

    -- Priority C: Lowest Y button on the right cluster (bottom of the 4 face buttons = X/Cross!)
    if not chosen then
        local avgX = (countX > 0) and (sumX / countX) or 0
        for i = 1, #emptyBtns do
            local b = emptyBtns[i]
            if b.cx and b.cy and b.cx >= avgX then
                if not chosen or b.cy < chosen.cy then
                    chosen = b
                end
            end
        end
    end
    chosen = chosen or emptyBtns[1]

    if chosen and chosen.slot then
        if type(ClearCursor) == "function" then pcall(ClearCursor) end
        pcall(PickupMacro, macroIdx)
        pcall(PlaceAction, chosen.slot)
        if type(ClearCursor) == "function" then pcall(ClearCursor) end
        if IsSlotPartyMacro(chosen.slot, macroIdx) then
            partyShortcutAutoSlot = chosen.slot
            ns.Print("Auto-mapped |cffb49bffParty Quests Focus|r (|cff4fd1ffQPAD_PARTY|r) onto your empty |cff00ff96L1 + R1 + Cross|r shortcut slot!")
            return true
        end
    end
    return false
end

function QuestItemHelper.GrabPartyMacro()
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before grabbing the Party Quests macro.|r")
        return
    end
    local idx = EnsurePartyMacro()
    if idx > 0 and type(PickupMacro) == "function" then
        PickupMacro(idx)
        ns.Print("Picked up macro |cffb49bff" .. PARTY_MACRO_NAME .. "|r — drop it onto your |cff00ff96L1 + R1 + Cross|r slot!")
    else
        ns.Print("|cffffcc00Could not create macro (check if global macro slots are full).|r")
    end
end

--------------------------------------------------------------------------------
-- Out-of-Combat Floating Quest Item Card (SecureActionButton Guarded by Combat!)
--------------------------------------------------------------------------------
local function UpdateCooldown()
    if not cdFrame or not activeItem then return end
    if C_Container and type(C_Container.GetItemCooldown) == "function" then
        local start, dur, enable = C_Container.GetItemCooldown(activeItem.itemId)
        start = ns.SafeNumber(start, 0)
        dur = ns.SafeNumber(dur, 0)
        local enOk = (not ns.IsSecret(enable)) and enable and enable ~= 0
        if start > 0 and dur > 0 and enOk then
            cdFrame:SetCooldown(start, dur)
        else
            cdFrame:Clear()
        end
    end
end

local function CreateItemHelperFrame()
    if frame then return frame end

    local f = CreateFrame("Frame", "QuestPadItemHelperFrame", UIParent, "BackdropTemplate")
    f:SetSize(236, 46)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetScript("OnDragStart", function(self)
        if ns.db and ns.db.itemHelper and not ns.db.itemHelper.locked and not ns.InCombat() then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if ns.InCombat() then
            pendingDragStop = true
            pendingSecureUpdate = true
            return
        end
        pendingDragStop = false
        self:StopMovingOrSizing()
        local pt, _, relPt, x, y = self:GetPoint()
        if ns.db and ns.db.itemHelper then
            ns.db.itemHelper.point = ns.SafePoint(pt, "TOPRIGHT")
            ns.db.itemHelper.relPoint = ns.SafePoint(relPt, ns.db.itemHelper.point)
            ns.db.itemHelper.x = math.floor(ns.SafeNumber(x, -294) + 0.5)
            ns.db.itemHelper.y = math.floor(ns.SafeNumber(y, -304) + 0.5)
        end
    end)

    local stripe = f:CreateTexture(nil, "ARTWORK")
    stripe:SetSize(3, 46)
    stripe:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    stripe:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    stripe:SetColorTexture(1.0, 0.83, 0.28, 0.95)

    -- SecureActionButton on the left icon (ONLY mutated outside InCombatLockdown!)
    local btn = CreateFrame("Button", "QuestPadQuestItemSecureBtn", f, "SecureActionButtonTemplate")
    btn:SetSize(34, 34)
    btn:SetPoint("LEFT", f, "LEFT", 8, 0)
    btn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")

    iconTex = btn:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints(btn)
    iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(1, 1, 1, 0.22)

    cdFrame = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cdFrame:SetAllPoints(btn)

    btn:SetScript("OnEnter", function(self)
        if not GameTooltip or not activeItem then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetItemByID(activeItem.itemId)
        GameTooltip:AddLine(" ", 1, 1, 1)
        if activeItem.questTitle and activeItem.questTitle ~= "" then
            GameTooltip:AddLine("|cffffd448Linked Quest:|r " .. activeItem.questTitle, 0.95, 0.95, 0.95)
        end
        if cachedMacroBindLabel then
            GameTooltip:AddLine("|cff4fd1ffPress:|r " .. cachedMacroBindLabel .. "  |cff8899aa(Macro: " .. MACRO_NAME .. ")|r", 0.85, 0.92, 1.0)
        elseif ns.IsGamepadActive() then
            local pad = ns.GetPadIcons(18)
            GameTooltip:AddLine(pad.A .. " |cff4fd1ffUse Quest Item|r  |cff8899aa(or bind macro |cffffd448" .. MACRO_NAME .. "|r)|r", 0.85, 0.92, 1.0)
        else
            GameTooltip:AddLine("|cff4fd1ffClick:|r Use Quest Item (or bind macro |cffffd448" .. MACRO_NAME .. "|r)", 0.85, 0.92, 1.0)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    titleFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetPoint("TOPLEFT", btn, "TOPRIGHT", 8, -2)
    titleFS:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    titleFS:SetJustifyH("LEFT")
    ns.ClampFontString(titleFS, true)

    subFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetPoint("TOPLEFT", titleFS, "BOTTOMLEFT", 0, -4)
    subFS:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    subFS:SetJustifyH("LEFT")
    subFS:SetTextColor(0.75, 0.82, 0.88, 1.0)
    ns.ClampFontString(subFS, true)

    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            QuestItemHelper.GrabMacro()
        end
    end)

    f:Hide()
    frame = f
    secureBtn = btn
    return f
end

function QuestItemHelper.Refresh()
    if not frame or not (ns.db and ns.db.itemHelper) then return end
    if ns.InCombat() then
        -- Strictly Out-of-Combat helper: hide/defer all secure updates while in combat!
        pendingSecureUpdate = true
        return
    end

    if not ns.db.itemHelper.enabled then
        frame:Hide()
        return
    end

    activeItem = FindUsableQuestItem()
    if not activeItem then
        SyncItemMacro(nil)
        frame:Hide()
        return
    end

    secureBtn:SetAttribute("type", "item")
    secureBtn:SetAttribute("item", "item:" .. tostring(activeItem.itemId))
    iconTex:SetTexture(activeItem.icon or 134400)

    local bindLabel, onBar = ResolveMacroBinding()
    cachedMacroBindLabel = bindLabel
    cachedMacroOnBar = onBar

    titleFS:SetText("|cffffd448" .. activeItem.name .. "|r")
    if bindLabel then
        subFS:SetText("Press |cff4fd1ff" .. bindLabel .. "|r")
    elseif onBar then
        subFS:SetText("|cff4fd1ff" .. MACRO_NAME .. "|r |cff8899aa(No keybind)|r")
    elseif ns.IsGamepadActive() then
        subFS:SetText("|cff8899aaPut|r |cff4fd1ff" .. MACRO_NAME .. "|r |cff8899aaon action bar|r")
    else
        subFS:SetText("Click icon  |cff8899aa(R-Click: Macro)|r")
    end

    UpdateCooldown()
    SyncItemMacro(activeItem.itemId)
    frame:Show()
end

function QuestItemHelper.ApplySettings()
    if not frame or not (ns.db and ns.db.itemHelper) then return end
    local cfg = ns.db.itemHelper
    local a = ns.ClampAlpha(cfg.alpha, 0.25)
    local bgA = (a >= 0.99) and 1.0 or math.max(0.90, a)
    ns.ApplyBackdropStyle(frame, ns.BACKDROP_CLASSIC_CARD, 0.05, 0.06, 0.09, bgA, 1.0, 0.83, 0.28, 0.85)
    frame:SetAlpha(a)
    if not ns.InCombat() then
        local pt = ns.SafePoint(cfg.point, "TOPRIGHT")
        local relPt = ns.SafePoint(cfg.relPoint, pt)
        frame:SetScale(ns.ClampScale(cfg.scale))
        frame:ClearAllPoints()
        frame:SetPoint(pt, UIParent, relPt, ns.SafeNumber(cfg.x, -294), ns.SafeNumber(cfg.y, -304))
    else
        pendingSecureUpdate = true
    end
    QuestItemHelper.Refresh()
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    if ns.InCombat() then
        pendingInit = true
        pendingSecureUpdate = true
        return
    end
    CreateItemHelperFrame()
    QuestItemHelper.ApplySettings()
end)

ns.RegisterCallback("PLAYER_REGEN_DISABLED", function()
    -- Hide out-of-combat prompt cleanly? No, don't touch secure frame visibility during combat lockdown;
    -- wait until combat ends for any attribute/visibility changes!
    if frame and frame:IsShown() then
        frame:SetAlpha(0.35)
    end
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if pendingInit then
        pendingInit = false
        CreateItemHelperFrame()
    end
    if pendingDragStop and frame then
        pendingDragStop = false
        pcall(frame.StopMovingOrSizing, frame)
        local okP, pt, _, relPt, x, y = pcall(frame.GetPoint, frame)
        if okP and ns.db and ns.db.itemHelper then
            ns.db.itemHelper.point = ns.SafePoint(pt, "TOPRIGHT")
            ns.db.itemHelper.relPoint = ns.SafePoint(relPt, ns.db.itemHelper.point)
            ns.db.itemHelper.x = math.floor(ns.SafeNumber(x, -294) + 0.5)
            ns.db.itemHelper.y = math.floor(ns.SafeNumber(y, -304) + 0.5)
        end
    end
    if frame and ns.db and ns.db.itemHelper then
        frame:SetAlpha(ns.ClampAlpha(ns.db.itemHelper.alpha, 0.25))
    end
    if pendingSecureUpdate then
        pendingSecureUpdate = false
        QuestItemHelper.ApplySettings()
    end
end)

ns.RegisterCallback("QUESTDATA_UPDATED", function()
    QuestItemHelper.Refresh()
end)

ns.RegisterCallback("PIN_CHANGED", function()
    QuestItemHelper.Refresh()
end)

ns.RegisterCallback("COMPASS_TARGET_CHANGED", function()
    QuestItemHelper.Refresh()
end)

ns.RegisterEvent("SUPER_TRACKING_CHANGED", function()
    QuestItemHelper.Refresh()
end)

ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
    QuestItemHelper.Refresh()
end)

ns.RegisterEvent("BAG_UPDATE_COOLDOWN", function()
    UpdateCooldown()
end)

local function RefreshMacroPromptOnly()
    if ns.InCombat() or not frame or not frame:IsShown() or not activeItem then return end
    local bindLabel, onBar = ResolveMacroBinding()
    cachedMacroBindLabel = bindLabel
    cachedMacroOnBar = onBar
    if bindLabel then
        subFS:SetText("Press |cff4fd1ff" .. bindLabel .. "|r")
    elseif onBar then
        subFS:SetText("|cff4fd1ff" .. MACRO_NAME .. "|r |cff8899aa(No keybind)|r")
    elseif ns.IsGamepadActive() then
        subFS:SetText("|cff8899aaPut|r |cff4fd1ff" .. MACRO_NAME .. "|r |cff8899aaon action bar|r")
    else
        subFS:SetText("Click icon  |cff8899aa(R-Click: Macro)|r")
    end
end

ns.RegisterEvent("ACTIONBAR_SLOT_CHANGED", RefreshMacroPromptOnly)
ns.RegisterEvent("UPDATE_BINDINGS", RefreshMacroPromptOnly)
ns.RegisterEvent("ACTIONBAR_PAGE_CHANGED", RefreshMacroPromptOnly)
ns.RegisterEvent("UPDATE_BONUS_ACTIONBAR", RefreshMacroPromptOnly)
ns.RegisterEvent("UPDATE_SHAPESHIFT_FORM", RefreshMacroPromptOnly)
ns.RegisterCallback("GAMEPAD_STATE_CHANGED", RefreshMacroPromptOnly)
