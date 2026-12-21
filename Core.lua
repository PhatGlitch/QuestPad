local addonName, ns = ...

_G.QuestPad = ns
ns.addonName = addonName
ns.displayName = "|cff4fd1ffQuestPad|r"
ns.version = "1.1.5"

-- WoW Keybinding / Gamepad Binding Labels (Bindings.xml)
function ns.RefreshBindingLabels()
    local L = ns.L
    BINDING_HEADER_QUESTPAD = L["QuestPad (Gamepad Companion)"]
    BINDING_NAME_QUESTPAD_FOCUS_TRACKER = L["Focus HUD Quest Tracker (D-Pad Scroll & Pin)"]
    BINDING_NAME_QUESTPAD_FOCUS_PARTY = L["Focus HUD Party Quests (D-Pad Scroll & Pin)"]
    BINDING_NAME_QUESTPAD_TOGGLE_HUB = L["Toggle QuestPad Hub"]
    BINDING_NAME_QUESTPAD_OPEN_PARTY = L["Open Party Quests Tab"]
    BINDING_NAME_QUESTPAD_OPEN_RADAR = L["Open Nearby Radar Tab"]
    BINDING_NAME_QUESTPAD_OPEN_DUNGEON = L["Toggle Classic Dungeon Atlas"]
    BINDING_NAME_QUESTPAD_CYCLE_PIN = L["Cycle Pinned Quest (Next Closest)"]
    BINDING_NAME_QUESTPAD_CLEAR_PIN = L["Clear Pin (Auto-Closest Objective)"]
end
ns.RefreshBindingLabels()

--------------------------------------------------------------------------------
-- WoW: Forever (Interface 16001) Secret-Value & Type Safety Helpers
--------------------------------------------------------------------------------
function ns.IsSecret(val)
    if type(issecretvalue) == "function" and issecretvalue(val) then
        return true
    end
    if type(val) == "table" and type(issecrettable) == "function" and issecrettable(val) then
        return true
    end
    return false
end

function ns.SafeValue(val, fallback)
    if val == nil or ns.IsSecret(val) then
        return fallback
    end
    return val
end

function ns.SafeString(val, ...)
    if type(val) ~= "string" or ns.IsSecret(val) then
        if select("#", ...) >= 1 then return (...) end
        return ""
    end
    return val
end

function ns.SafeNumber(val, ...)
    if type(val) ~= "number" or ns.IsSecret(val) or val ~= val then
        if select("#", ...) >= 1 then return (...) end
        return 0
    end
    return val
end

function ns.SafeBool(val, ...)
    if type(val) ~= "boolean" or ns.IsSecret(val) then
        if select("#", ...) >= 1 then return (...) end
        return false
    end
    return val
end

local VALID_ANCHOR_POINTS = {
    TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true,
    TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true,
}

function ns.SafePoint(val, fallback)
    if type(val) == "string" and not ns.IsSecret(val) and VALID_ANCHOR_POINTS[val] then
        return val
    end
    return (type(fallback) == "string" and VALID_ANCHOR_POINTS[fallback]) and fallback or "CENTER"
end

function ns.InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

function ns.IsAddonLoaded(folderName)
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, folderName)
        if ok and loaded then
            return true
        end
    end
    return false
end

function ns.Print(msg)
    local text = ns.displayName .. " " .. tostring(msg)
    if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    else
        print(text)
    end
end

function ns.PlayClickSound(on)
    if type(PlaySound) ~= "function" or not SOUNDKIT then
        return
    end
    if on == false then
        if SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        end
    else
        if SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
    end
end

-- UTF-8 safe truncation: never splits multibyte CJK/Cyrillic/accented characters mid-sequence
function ns.Truncate(str, maxChars)
    str = ns.SafeString(str, "")
    if not maxChars or maxChars <= 3 then
        return str
    end
    local len = #str
    if len <= maxChars then
        return str
    end
    local units = 0
    local cutByte = 0
    local i = 1
    local limit = maxChars - 2
    while i <= len do
        local b = string.byte(str, i)
        local charBytes = 1
        local weight = 1
        if b >= 240 then
            charBytes = 4
            weight = 1.75
        elseif b >= 224 then
            charBytes = 3
            weight = 1.75
        elseif b >= 192 then
            charBytes = 2
            weight = 1
        end
        if units + weight > maxChars then
            return string.sub(str, 1, cutByte) .. ".."
        end
        units = units + weight
        if units <= limit then
            cutByte = math.min(len, i + charBytes - 1)
        end
        i = i + charBytes
    end
    return str
end

function ns.FormatYards(yards)
    if type(yards) ~= "number" or yards >= 900000 then
        return "--"
    end
    if yards < 1000 then
        return string.format("%d yd", math.floor(yards + 0.5))
    end
    return string.format("%.1fk yd", yards / 1000)
end

function ns.FormatCopper(copper)
    copper = ns.SafeNumber(copper, 0)
    if copper <= 0 then
        return "0c"
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return string.format("|cffffd700%dg|r |cffc7c7cf%ds|r", g, s)
    elseif s > 0 then
        return string.format("|cffc7c7cf%ds|r |cffeda55f%dc|r", s, c)
    end
    return string.format("|cffeda55f%dc|r", c)
end

function ns.Clamp(v, lo, hi)
    if type(v) ~= "number" or v ~= v then return lo end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function ns.ClampAlpha(val, minAlpha)
    local lo = minAlpha or 0.20
    local a = tonumber(val) or 1.0
    if a > 1.0 then
        a = a / 100.0
    end
    a = ns.Clamp(a, lo, 1.0)
    return math.floor(a * 100 + 0.5) / 100
end

function ns.ClampScale(val)
    local s = tonumber(val) or 1.0
    s = ns.Clamp(s, 0.70, 1.50)
    return math.floor(s * 100 + 0.5) / 100
end

--------------------------------------------------------------------------------
-- Native Gamepad Detection & Crisp 64x64 PlayStation / Xbox Icons
--------------------------------------------------------------------------------
function ns.IsClientGamepadEnabled()
    if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" then
        local ok, enabled = pcall(InputUtil.IsGamepadUIEnabled)
        if ok and not ns.IsSecret(enabled) and enabled == true then
            return true
        end
    end
    if C_GamePad and type(C_GamePad.IsEnabled) == "function" then
        local ok, enabled = pcall(C_GamePad.IsEnabled)
        if ok and not ns.IsSecret(enabled) and enabled then
            return true
        end
    end
    if C_CVar and type(C_CVar.GetCVarBool) == "function" then
        local ok, val = pcall(C_CVar.GetCVarBool, "GamePadEnable")
        if ok and not ns.IsSecret(val) and val then
            return true
        end
    end
    return false
end

-- Safe Forever 16001 controller button state reader (native IsKeyDown + C_GamePad mapped device fallback)
function ns.IsControllerButtonDown(key)
    if type(key) ~= "string" or ns.IsSecret(key) or key == "" then return false end
    if type(IsKeyDown) == "function" then
        local ok, down = pcall(IsKeyDown, key)
        if ok and not ns.IsSecret(down) and down == true then
            return true
        end
    end
    if C_GamePad and type(C_GamePad.ButtonBindingToIndex) == "function" and type(C_GamePad.GetDeviceMappedState) == "function" then
        local okIdx, idx = pcall(C_GamePad.ButtonBindingToIndex, key)
        if okIdx and type(idx) == "number" and not ns.IsSecret(idx) and idx >= 0 then
            local function CheckDeviceState(state)
                if type(state) == "table" and not ns.IsSecret(state) and type(state.buttons) == "table" and not ns.IsSecret(state.buttons) then
                    local val = state.buttons[idx + 1]
                    if not ns.IsSecret(val) and (val == true or (type(val) == "number" and val > 0.5)) then
                        return true
                    end
                end
                return false
            end
            local devId = (type(C_GamePad.GetActiveDeviceID) == "function") and select(2, pcall(C_GamePad.GetActiveDeviceID)) or nil
            if type(devId) == "number" and not ns.IsSecret(devId) then
                local okS, state = pcall(C_GamePad.GetDeviceMappedState, devId)
                if okS and CheckDeviceState(state) then return true end
            end
            local okS2, state2 = pcall(C_GamePad.GetDeviceMappedState)
            if okS2 and CheckDeviceState(state2) then return true end
            if type(C_GamePad.GetAllDeviceIDs) == "function" then
                local okIds, ids = pcall(C_GamePad.GetAllDeviceIDs)
                if okIds and type(ids) == "table" and not ns.IsSecret(ids) then
                    for i = 1, #ids do
                        local id = ids[i]
                        if type(id) == "number" and not ns.IsSecret(id) and id ~= devId then
                            local okDi, st = pcall(C_GamePad.GetDeviceMappedState, id)
                            if okDi and CheckDeviceState(st) then return true end
                        end
                    end
                end
            end
        end
    end
    return false
end

function ns.IsGamepadActive()
    local mode = (ns.db and ns.db.gamepad and ns.db.gamepad.mode) or "AUTO"
    if mode == "ON" then
        return true
    elseif mode == "OFF" then
        return false
    end
    return ns.IsClientGamepadEnabled()
end

--------------------------------------------------------------------------------
-- Zero-Taint Gamepad Button Capture Manager (Secure Combat Auto-Release!)
--------------------------------------------------------------------------------
-- NOTE: Calling SetScript("OnGamePadButtonDown", ...) in WoW IMPLICITLY turns on
-- EnableGamePadButton(true) on that frame! Every frame MUST be registered here so
-- it starts disabled (zero interference with Loot All / Action Bars / Popups) and
-- Gamepad Capture Registry & Safe Combat Release:
-- Tracks all QuestPad gamepad-capture frames so combat entry immediately releases
-- EnableGamePadButton(false) on unprotected frames and lazy frames created during
-- combat defer OnGamePadButtonDown attachment until PLAYER_REGEN_ENABLED.
local gpCaptureFrames = {}
local gpPendingHandlers = {}

local function CanSafelyReleaseGamepad(frame)
    if not frame or type(frame.EnableGamePadButton) ~= "function" then return false end
    if type(frame.IsForbidden) == "function" and frame:IsForbidden() then return false end
    if ns.InCombat() and type(frame.IsProtected) == "function" and frame:IsProtected() then
        return false
    end
    return true
end

function ns.RegisterGamepadCaptureFrame(frame)
    if not frame then return end
    gpCaptureFrames[frame] = true
    if CanSafelyReleaseGamepad(frame) then
        pcall(frame.EnableGamePadButton, frame, false)
    end
    if not ns.InCombat() and type(frame.SetPropagateKeyboardInput) == "function" then
        pcall(frame.SetPropagateKeyboardInput, frame, true)
    end
end

function ns.AttachGamepadButtonHandler(frame, handler)
    if not frame or type(handler) ~= "function" then return end
    if ns.InCombat() then
        gpPendingHandlers[frame] = handler
        gpCaptureFrames[frame] = true
        return
    end
    gpPendingHandlers[frame] = nil
    frame:SetScript("OnGamePadButtonDown", handler)
    ns.RegisterGamepadCaptureFrame(frame)
end

function ns.SetGamepadCapture(frame, enable)
    if not frame or type(frame.EnableGamePadButton) ~= "function" then return end
    if enable then
        if ns.InCombat() then return end
        frame:EnableGamePadButton(true)
        return
    end
    if CanSafelyReleaseGamepad(frame) then
        pcall(frame.EnableGamePadButton, frame, false)
    end
    if not ns.InCombat() and type(frame.SetPropagateKeyboardInput) == "function" then
        pcall(frame.SetPropagateKeyboardInput, frame, true)
    end
end

function ns.ReleaseAllGamepadCaptureOnCombat()
    for f in pairs(gpCaptureFrames) do
        if CanSafelyReleaseGamepad(f) then
            pcall(f.EnableGamePadButton, f, false)
        end
    end
end

function ns.FlushPendingGamepadRegs()
    if ns.InCombat() then return end
    for f, handler in pairs(gpPendingHandlers) do
        gpPendingHandlers[f] = nil
        if f and type(f.SetScript) == "function" then
            f:SetScript("OnGamePadButtonDown", handler)
            ns.RegisterGamepadCaptureFrame(f)
        end
    end
    for f in pairs(gpCaptureFrames) do
        if f and type(f.IsShown) == "function" and not f:IsShown() then
            ns.SetGamepadCapture(f, false)
        end
    end
end

function ns.GetPadLabels(styleOverride)
    local style = styleOverride or (ns.db and ns.db.gamepad and ns.db.gamepad.iconStyle) or "PLAYSTATION"
    if style == "PLAYSTATION" then
        return {
            A = "Cross", B = "Circle", X = "Square", Y = "Triangle",
            LB = "L1", RB = "R1", LT = "L2", RT = "R2",
        }
    end
    return {
        A = "A", B = "B", X = "X", Y = "Y",
        LB = "LB", RB = "RB", LT = "LT", RT = "RT",
    }
end

local COLORED_BLIZZ_ATLASES = {
    PLAYSTATION = {
        PAD1         = { "Gamepad_Shp_1_64", "Gamepad_Shp_1_32", "Gamepad_Shp_Cross_64", "Gamepad_PS_Cross_64", "Gamepad_PS_1_64", "Gamepad_Gen_1_64", "Gamepad_Gen_1_32" },
        PAD2         = { "Gamepad_Shp_2_64", "Gamepad_Shp_2_32", "Gamepad_Shp_Circle_64", "Gamepad_PS_Circle_64", "Gamepad_PS_2_64", "Gamepad_Gen_2_64", "Gamepad_Gen_2_32" },
        PAD3         = { "Gamepad_Shp_3_64", "Gamepad_Shp_3_32", "Gamepad_Shp_Square_64", "Gamepad_PS_Square_64", "Gamepad_PS_3_64", "Gamepad_Gen_3_64", "Gamepad_Gen_3_32" },
        PAD4         = { "Gamepad_Shp_4_64", "Gamepad_Shp_4_32", "Gamepad_Shp_Triangle_64", "Gamepad_PS_Triangle_64", "Gamepad_PS_4_64", "Gamepad_Gen_4_64", "Gamepad_Gen_4_32" },
        PADLSHOULDER = { "Gamepad_Shp_LShoulder_64", "Gamepad_Shp_LShoulder_32", "Gamepad_Shp_L1_64", "Gamepad_PS_L1_64", "Gamepad_Gen_LShoulder_64", "Gamepad_Gen_LShoulder_32" },
        PADRSHOULDER = { "Gamepad_Shp_RShoulder_64", "Gamepad_Shp_RShoulder_32", "Gamepad_Shp_R1_64", "Gamepad_PS_R1_64", "Gamepad_Gen_RShoulder_64", "Gamepad_Gen_RShoulder_32" },
        PADLTRIGGER  = { "Gamepad_Shp_LTrigger_64", "Gamepad_Shp_LTrigger_32", "Gamepad_Shp_L2_64", "Gamepad_PS_L2_64", "Gamepad_Gen_LTrigger_64", "Gamepad_Gen_LTrigger_32" },
        PADRTRIGGER  = { "Gamepad_Shp_RTrigger_64", "Gamepad_Shp_RTrigger_32", "Gamepad_Shp_R2_64", "Gamepad_PS_R2_64", "Gamepad_Gen_RTrigger_64", "Gamepad_Gen_RTrigger_32" },
        PADDUP       = { "Gamepad_Shp_Up_64", "Gamepad_Gen_Up_64", "Gamepad_Gen_Up_32", "Gamepad_Shp_DUp_64", "Gamepad_Gen_DUp_64", "Gamepad_Gen_DPadUp_64" },
        PADDDOWN     = { "Gamepad_Shp_Down_64", "Gamepad_Gen_Down_64", "Gamepad_Gen_Down_32", "Gamepad_Shp_DDown_64", "Gamepad_Gen_DDown_64", "Gamepad_Gen_DPadDown_64" },
        PADDLEFT     = { "Gamepad_Shp_Left_64", "Gamepad_Gen_Left_64", "Gamepad_Gen_Left_32", "Gamepad_Shp_DLeft_64", "Gamepad_Gen_DLeft_64", "Gamepad_Gen_DPadLeft_64" },
        PADDRIGHT    = { "Gamepad_Shp_Right_64", "Gamepad_Gen_Right_64", "Gamepad_Gen_Right_32", "Gamepad_Shp_DRight_64", "Gamepad_Gen_DRight_64", "Gamepad_Gen_DPadRight_64" },
        PADLSTICK    = { "Gamepad_Shp_LStickIn_64", "Gamepad_Gen_LStickIn_64", "Gamepad_Gen_LStickIn_32", "Gamepad_Shp_L3_64" },
        PADRSTICK    = { "Gamepad_Shp_RStickIn_64", "Gamepad_Gen_RStickIn_64", "Gamepad_Gen_RStickIn_32", "Gamepad_Shp_R3_64" },
        PADBACK      = { "Gamepad_Shp_Back_64", "Gamepad_Gen_Back_64", "Gamepad_Gen_Back_32", "Gamepad_Shp_Share_64" },
        PADFORWARD   = { "Gamepad_Shp_Forward_64", "Gamepad_Gen_Forward_64", "Gamepad_Gen_Forward_32", "Gamepad_Shp_Options_64" },
    },
    XBOX = {
        PAD1         = { "Gamepad_Ltr_1_64", "Gamepad_Ltr_1_32", "Gamepad_Ltr_A_64", "Gamepad_Xbox_A_64", "Gamepad_Gen_1_64", "Gamepad_Gen_1_32" },
        PAD2         = { "Gamepad_Ltr_2_64", "Gamepad_Ltr_2_32", "Gamepad_Ltr_B_64", "Gamepad_Xbox_B_64", "Gamepad_Gen_2_64", "Gamepad_Gen_2_32" },
        PAD3         = { "Gamepad_Ltr_3_64", "Gamepad_Ltr_3_32", "Gamepad_Ltr_X_64", "Gamepad_Xbox_X_64", "Gamepad_Gen_3_64", "Gamepad_Gen_3_32" },
        PAD4         = { "Gamepad_Ltr_4_64", "Gamepad_Ltr_4_32", "Gamepad_Ltr_Y_64", "Gamepad_Xbox_Y_64", "Gamepad_Gen_4_64", "Gamepad_Gen_4_32" },
        PADLSHOULDER = { "Gamepad_Ltr_LShoulder_64", "Gamepad_Ltr_LShoulder_32", "Gamepad_Ltr_LB_64", "Gamepad_Gen_LShoulder_64", "Gamepad_Gen_LShoulder_32" },
        PADRSHOULDER = { "Gamepad_Ltr_RShoulder_64", "Gamepad_Ltr_RShoulder_32", "Gamepad_Ltr_RB_64", "Gamepad_Gen_RShoulder_64", "Gamepad_Gen_RShoulder_32" },
        PADLTRIGGER  = { "Gamepad_Ltr_LTrigger_64", "Gamepad_Ltr_LTrigger_32", "Gamepad_Ltr_LT_64", "Gamepad_Gen_LTrigger_64", "Gamepad_Gen_LTrigger_32" },
        PADRTRIGGER  = { "Gamepad_Ltr_RTrigger_64", "Gamepad_Ltr_RTrigger_32", "Gamepad_Ltr_RT_64", "Gamepad_Gen_RTrigger_64", "Gamepad_Gen_RTrigger_32" },
        PADDUP       = { "Gamepad_Ltr_Up_64", "Gamepad_Gen_Up_64", "Gamepad_Gen_Up_32", "Gamepad_Gen_DUp_64", "Gamepad_Gen_DPadUp_64" },
        PADDDOWN     = { "Gamepad_Ltr_Down_64", "Gamepad_Gen_Down_64", "Gamepad_Gen_Down_32", "Gamepad_Gen_DDown_64", "Gamepad_Gen_DPadDown_64" },
        PADDLEFT     = { "Gamepad_Ltr_Left_64", "Gamepad_Gen_Left_64", "Gamepad_Gen_Left_32", "Gamepad_Gen_DLeft_64", "Gamepad_Gen_DPadLeft_64" },
        PADDRIGHT    = { "Gamepad_Ltr_Right_64", "Gamepad_Gen_Right_64", "Gamepad_Gen_Right_32", "Gamepad_Gen_DRight_64", "Gamepad_Gen_DPadRight_64" },
        PADLSTICK    = { "Gamepad_Ltr_LStickIn_64", "Gamepad_Gen_LStickIn_64", "Gamepad_Gen_LStickIn_32" },
        PADRSTICK    = { "Gamepad_Ltr_RStickIn_64", "Gamepad_Gen_RStickIn_64", "Gamepad_Gen_RStickIn_32" },
        PADBACK      = { "Gamepad_Ltr_Back_64", "Gamepad_Gen_Back_64", "Gamepad_Gen_Back_32" },
        PADFORWARD   = { "Gamepad_Ltr_Forward_64", "Gamepad_Gen_Forward_64", "Gamepad_Gen_Forward_32" },
    },
}

local coloredAtlasCache = {}

local function ProbeAtlasInfoSafe(aName)
    if type(aName) ~= "string" or aName == "" then return nil end
    if C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
        local ok, info = pcall(C_Texture.GetAtlasInfo, aName)
        if ok and type(info) == "table" and not ns.IsSecret(info) then
            local w = (type(info.width) == "number" and not ns.IsSecret(info.width) and info.width > 0) and info.width or 1
            local h = (type(info.height) == "number" and not ns.IsSecret(info.height) and info.height > 0) and info.height or 1
            return { atlas = aName, aspect = w / h }
        end
    end
    return nil
end

local function ExtractLiveClientAtlas(padKey, style)
    local sources = {}
    if type(GetBindingText) == "function" then
        local ok, txt = pcall(GetBindingText, padKey)
        if ok and type(txt) == "string" and not ns.IsSecret(txt) and txt ~= "" then table.insert(sources, txt) end
        local ok2, txt2 = pcall(GetBindingText, padKey, "KEY_")
        if ok2 and type(txt2) == "string" and not ns.IsSecret(txt2) and txt2 ~= "" then table.insert(sources, txt2) end
    end
    local gStr = _G and _G["KEY_" .. padKey]
    if type(gStr) == "string" and not ns.IsSecret(gStr) and gStr ~= "" then table.insert(sources, gStr) end

    for i = 1, #sources do
        local aName = string.match(sources[i], "|A:([^:|]+)")
        if aName and aName ~= "" then
            local swapped = nil
            if style == "PLAYSTATION" then
                if string.find(aName, "_Ltr_", 1, true) then swapped = string.gsub(aName, "_Ltr_", "_Shp_")
                elseif string.find(aName, "_Rev_", 1, true) then swapped = string.gsub(aName, "_Rev_", "_Shp_")
                elseif string.find(aName, "Xbox", 1, true) then swapped = string.gsub(aName, "Xbox", "PS") end
            else
                if string.find(aName, "_Shp_", 1, true) then swapped = string.gsub(aName, "_Shp_", "_Ltr_")
                elseif string.find(aName, "_Rev_", 1, true) then swapped = string.gsub(aName, "_Rev_", "_Ltr_")
                elseif string.find(aName, "_PS_", 1, true) then swapped = string.gsub(aName, "_PS_", "_Xbox_") end
            end
            if swapped then
                local hitSwap = ProbeAtlasInfoSafe(swapped)
                if hitSwap then return hitSwap end
            end
            local hitLive = ProbeAtlasInfoSafe(aName)
            if hitLive then return hitLive end
        end
    end
    return nil
end

local function ResolveColoredBlizzAtlas(padKey, style)
    style = (style == "XBOX") and "XBOX" or "PLAYSTATION"
    coloredAtlasCache[style] = coloredAtlasCache[style] or {}
    local cached = coloredAtlasCache[style][padKey]
    if cached ~= nil then
        return (cached.atlas ~= false) and cached or nil
    end
    local list = COLORED_BLIZZ_ATLASES[style] and COLORED_BLIZZ_ATLASES[style][padKey]
    if list then
        for i = 1, #list do
            local hit = ProbeAtlasInfoSafe(list[i])
            if hit then
                coloredAtlasCache[style][padKey] = hit
                return hit
            end
        end
    end
    local live = ExtractLiveClientAtlas(padKey, style)
    if live then
        coloredAtlasCache[style][padKey] = live
        return live
    end
    coloredAtlasCache[style][padKey] = { atlas = false, aspect = 1 }
    return nil
end

function ns.GetNativePadIcon(padKey, visualSize, styleOverride)
    if type(padKey) ~= "string" or padKey == "" then return nil end
    local style = styleOverride or (ns.db and ns.db.gamepad and ns.db.gamepad.iconStyle) or "PLAYSTATION"
    style = (style == "XBOX") and "XBOX" or "PLAYSTATION"
    local h = math.floor(ns.Clamp(visualSize or 16, 14, 28) + 0.5)

    -- 1) Blizzard's built-in Colored Controller Atlases (matches HumanTankEasyMode!)
    local colored = ResolveColoredBlizzAtlas(padKey, style)
    if colored and colored.atlas then
        local w = math.max(h, math.floor((h * (colored.aspect or 1)) + 0.5))
        return string.format("|A:%s:%d:%d:0:0|a", colored.atlas, h, w)
    end

    -- 2) Fallback: Forever's InputIconTextureSetUtility (if available for this key)
    local utility = _G["InputIconTextureSetUtility"]
    if utility and type(utility.GetNormalActiveInputIconButtonTexture) == "function"
        and C_Texture and type(C_Texture.GetAtlasInfo) == "function"
        and type(CreateAtlasMarkup) == "function" then
        local okA, atlas = pcall(utility.GetNormalActiveInputIconButtonTexture, padKey)
        if okA and type(atlas) == "string" and not ns.IsSecret(atlas) and atlas ~= "" then
            local okI, info = pcall(C_Texture.GetAtlasInfo, atlas)
            if okI and info then
                local sz = math.floor(ns.Clamp(h * 1.9, 20, 38) + 0.5)
                local okM, markup = pcall(CreateAtlasMarkup, atlas, sz, sz, 0, -2)
                if okM and type(markup) == "string" and markup ~= "" then
                    return markup
                end
            end
        end
    end
    return nil
end

function ns.GetPadIcons(size, styleOverride)
    size = size or 16
    local style = styleOverride or (ns.db and ns.db.gamepad and ns.db.gamepad.iconStyle) or "PLAYSTATION"
    local isPS = (style ~= "XBOX")
    local base = "Interface\\AddOns\\QuestPad\\Icons\\"
    local function tag(file)
        return string.format("|T%s%s:%d:%d:0:0|t", base, file, size, size)
    end
    local function nativeOrFile(padKey, fallbackFile)
        local nat = ns.GetNativePadIcon(padKey, size, style)
        if nat then return nat end
        return tag(fallbackFile)
    end
    local function nativeOrText(padKey, fallbackText)
        local nat = ns.GetNativePadIcon(padKey, size, style)
        if nat then return nat end
        return fallbackText
    end
    return {
        A     = nativeOrFile("PAD1", isPS and "ps_x.tga" or "xb_a.tga"),
        B     = nativeOrFile("PAD2", isPS and "ps_circle.tga" or "xb_b.tga"),
        X     = nativeOrFile("PAD3", isPS and "ps_square.tga" or "xb_x.tga"),
        Y     = nativeOrFile("PAD4", isPS and "ps_triangle.tga" or "xb_y.tga"),
        LB    = nativeOrText("PADLSHOULDER", isPS and "L1" or "LB"),
        RB    = nativeOrText("PADRSHOULDER", isPS and "R1" or "RB"),
        LT    = nativeOrText("PADLTRIGGER",  isPS and "L2" or "LT"),
        RT    = nativeOrText("PADRTRIGGER",  isPS and "R2" or "RT"),
        UP    = nativeOrText("PADDUP",       "D-Up"),
        DOWN  = nativeOrText("PADDDOWN",     "D-Down"),
        LEFT  = nativeOrText("PADDLEFT",     "D-Left"),
        RIGHT = nativeOrText("PADDRIGHT",    "D-Right"),
        LS    = nativeOrText("PADLSTICK",    isPS and "L3" or "LS"),
        RS    = nativeOrText("PADRSTICK",    isPS and "R3" or "RS"),
        START = nativeOrText("PADFORWARD",   isPS and "Options" or "Menu"),
        BACK  = nativeOrText("PADBACK",      isPS and "Share" or "View"),
    }
end

local function FormatSingleKeyToken(tok, pad, isPS, iconSize)
    if not tok or tok == "" then return "" end
    local up = string.upper(tok)
    if up == "PAD1" then return pad.A
    elseif up == "PAD2" then return pad.B
    elseif up == "PAD3" then return pad.X
    elseif up == "PAD4" then return pad.Y
    elseif up == "PADLSHOULDER" then return pad.LB
    elseif up == "PADRSHOULDER" then return pad.RB
    elseif up == "PADLTRIGGER" then return pad.LT
    elseif up == "PADRTRIGGER" then return pad.RT
    elseif up == "PADDUP" then return pad.UP
    elseif up == "PADDDOWN" then return pad.DOWN
    elseif up == "PADDLEFT" then return pad.LEFT
    elseif up == "PADDRIGHT" then return pad.RIGHT
    elseif up == "PADLSTICK" then return pad.LS
    elseif up == "PADRSTICK" then return pad.RS
    elseif up == "PADFORWARD" then return pad.START
    elseif up == "PADBACK" then return pad.BACK
    elseif string.sub(up, 1, 3) == "PAD" then
        local nat = ns.GetNativePadIcon(up, iconSize or 16)
        if nat then return nat end
        if up == "PADSYSTEM" then return isPS and "PS" or "Guide"
        elseif up == "PADSOCIAL" then return isPS and "Touchpad" or "Share"
        elseif string.sub(up, 1, 9) == "PADPADDLE" then return "P" .. string.sub(up, 10)
        end
    elseif up == "SHIFT" then return "Shift"
    elseif up == "CTRL" then return "Ctrl"
    elseif up == "ALT" then return "Alt"
    elseif up == "SPACE" then return "Space"
    elseif up == "MOUSEWHEELUP" then return "MWUp"
    elseif up == "MOUSEWHEELDOWN" then return "MWDn"
    elseif string.sub(up, 1, 6) == "NUMPAD" then return "Num" .. string.sub(up, 7)
    elseif string.sub(up, 1, 6) == "BUTTON" then return "M" .. string.sub(up, 7)
    end
    if type(GetBindingText) == "function" then
        local ok, txt = pcall(GetBindingText, tok, "KEY_", true)
        if ok and type(txt) == "string" and not ns.IsSecret(txt) and txt ~= "" then
            return txt
        end
    end
    return tok
end

local function GetGamepadEmulatedModButton(modUpper)
    local cvarName = (modUpper == "SHIFT" and "GamePadEmulateShift")
        or (modUpper == "CTRL" and "GamePadEmulateCtrl")
        or (modUpper == "ALT" and "GamePadEmulateAlt")
        or nil
    if not cvarName then return nil end
    local val = nil
    if C_CVar and type(C_CVar.GetCVar) == "function" then
        local ok, v = pcall(C_CVar.GetCVar, cvarName)
        if ok and type(v) == "string" and not ns.IsSecret(v) then val = v end
    elseif type(GetCVar) == "function" then
        local ok, v = pcall(GetCVar, cvarName)
        if ok and type(v) == "string" and not ns.IsSecret(v) then val = v end
    end
    if val and val ~= "" and string.upper(val) ~= "NONE" and string.find(string.upper(val), "^PAD") then
        return string.upper(val)
    end
    return nil
end

function ns.IsGamepadBindingKey(keyStr)
    if type(keyStr) ~= "string" or ns.IsSecret(keyStr) or keyStr == "" then return false end
    local up = string.upper(keyStr)
    -- Match token-bounded PAD* (e.g. "PAD1", "CTRL-PAD3") without matching keyboard "NUMPAD*" keys!
    return (string.find(up, "^PAD") ~= nil) or (string.find(up, "%-PAD") ~= nil)
end

function ns.FormatKeybind(keyStr, iconSize)
    if type(keyStr) ~= "string" or ns.IsSecret(keyStr) or keyStr == "" then return nil end
    local sz = iconSize or 16
    local pad = ns.GetPadIcons(sz)
    local isPS = not (ns.db and ns.db.gamepad and ns.db.gamepad.iconStyle == "XBOX")
    local hasPadKey = ns.IsGamepadBindingKey(keyStr)
    local usePadMods = hasPadKey or ns.IsGamepadActive()

    local tokens = {}
    if keyStr == "-" then
        tokens[1] = "-"
    elseif string.sub(keyStr, -2) == "--" then
        for tok in string.gmatch(string.sub(keyStr, 1, -2), "[^%-]+") do
            tokens[#tokens + 1] = tok
        end
        tokens[#tokens + 1] = "-"
    else
        for tok in string.gmatch(keyStr, "[^%-]+") do
            tokens[#tokens + 1] = tok
        end
    end

    local parts = {}
    for i = 1, #tokens do
        local tok = tokens[i]
        local up = string.upper(tok)
        if usePadMods and (up == "SHIFT" or up == "CTRL" or up == "ALT") then
            local emu = GetGamepadEmulatedModButton(up)
            if emu then
                table.insert(parts, FormatSingleKeyToken(emu, pad, isPS, sz))
            else
                table.insert(parts, FormatSingleKeyToken(tok, pad, isPS, sz))
            end
        else
            table.insert(parts, FormatSingleKeyToken(tok, pad, isPS, sz))
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " + ")
end

local function ReadPadCursorCVar(cvarName)
    local val = nil
    if C_CVar and type(C_CVar.GetCVar) == "function" then
        local ok, v = pcall(C_CVar.GetCVar, cvarName)
        if ok and type(v) == "string" and not ns.IsSecret(v) then val = v end
    elseif type(GetCVar) == "function" then
        local ok, v = pcall(GetCVar, cvarName)
        if ok and type(v) == "string" and not ns.IsSecret(v) then val = v end
    end
    if val and val ~= "" and string.upper(val) ~= "NONE" and ns.IsGamepadBindingKey(val) then
        return string.upper(val)
    end
    return nil
end

function ns.GetCursorClickIcons(iconSize)
    local sz = iconSize or 18
    local pad = ns.GetPadIcons(sz)
    local lKey = ReadPadCursorCVar("GamePadCursorLeftClick")
    local rKey = ReadPadCursorCVar("GamePadCursorRightClick")
    local lIcon = (lKey and ns.FormatKeybind(lKey, sz)) or pad.A
    local rIcon = (rKey and ns.FormatKeybind(rKey, sz)) or nil
    return {
        left = lIcon,
        right = rIcon or pad.X,
        hasCursorRight = (rIcon ~= nil),
    }
end

function ns.SetGamepadIconStyle(style, silent)
    if not (ns.db and ns.db.gamepad) then return end
    local target
    if not style or style == "" then
        target = (ns.db.gamepad.iconStyle == "XBOX") and "PLAYSTATION" or "XBOX"
    else
        local up = string.upper(tostring(style))
        if up == "PS" or up == "PS4" or up == "PS5" or up == "PLAYSTATION" or up == "SONY" then
            target = "PLAYSTATION"
        else
            target = "XBOX"
        end
    end
    ns.db.gamepad.iconStyle = target
    ns.ApplyAllStyles()
    if ns.Hub and ns.Hub.RefreshAll then
        ns.Hub.RefreshAll()
    end
    if not silent then
        local pad = ns.GetPadIcons(16, target)
        local label = (target == "PLAYSTATION")
            and ("PlayStation " .. pad.X .. pad.Y .. pad.B .. pad.A)
            or ("Xbox " .. pad.X .. pad.Y .. pad.B .. pad.A)
        ns.Print("Controller icons set to: |cff4fd1ff" .. label .. "|r")
    end
end

--------------------------------------------------------------------------------
-- Shared Flat Borderless / Classic Bordered UI Styling
--------------------------------------------------------------------------------
ns.BACKDROP_BORDERLESS = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    tile = false,
    edgeSize = 0,
    insets = { left = 0, right = 0, top = 0, bottom = 0 },
}

ns.BACKDROP_CLASSIC_FRAME = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

ns.BACKDROP_CLASSIC_CARD = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 12, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
}

function ns.IsBorderlessUI()
    return not (ns.db and ns.db.style and ns.db.style.borderless == false)
end

function ns.ApplyBackdropStyle(frame, borderedDef, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    if not frame or type(frame.SetBackdrop) ~= "function" then
        return
    end
    local borderless = ns.IsBorderlessUI()
    local targetDef = borderless and ns.BACKDROP_BORDERLESS or (borderedDef or ns.BACKDROP_CLASSIC_CARD)
    if targetDef and (not ns.InCombat() or not frame._qpadBackdropInit) then
        frame:SetBackdrop(targetDef)
        frame._qpadBackdropInit = true
    end
    if bgR then
        frame:SetBackdropColor(bgR, bgG, bgB, bgA or 0.90)
    end
    if type(frame.SetBackdropBorderColor) == "function" then
        if borderless then
            frame:SetBackdropBorderColor(0, 0, 0, 0)
        elseif brR then
            frame:SetBackdropBorderColor(brR, brG, brB, brA or 0.90)
        end
    end
end

function ns.ClampFontString(fs, singleLine)
    if not fs then return fs end
    if singleLine then
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        if fs.SetMaxLines then fs:SetMaxLines(1) end
    end
    return fs
end

function ns.ClampButtonText(btn, pad)
    if not btn then return btn end
    local fs = (type(btn.GetFontString) == "function" and btn:GetFontString()) or btn.Text
    if fs then
        local p = pad or 6
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", btn, "LEFT", p, 0)
        fs:SetPoint("RIGHT", btn, "RIGHT", -p, 0)
        fs:SetJustifyH("CENTER")
        ns.ClampFontString(fs, true)
    end
    return btn
end

function ns.ApplyAllStyles()
    if ns.Compass and ns.Compass.ApplySettings then ns.Compass.ApplySettings() end
    if ns.Tracker and ns.Tracker.ApplySettings then ns.Tracker.ApplySettings() end
    if ns.PartyQuests and ns.PartyQuests.ApplySettings then ns.PartyQuests.ApplySettings() end
    if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
    if ns.QuestItemHelper and ns.QuestItemHelper.ApplySettings then ns.QuestItemHelper.ApplySettings() end
    if ns.Hub and ns.Hub.ApplyStyle then ns.Hub.ApplyStyle() end
    if ns.Hub and ns.Hub.ApplyAlpha then ns.Hub.ApplyAlpha() end
end

--------------------------------------------------------------------------------
-- Defaults & SavedVariables Initialization
--------------------------------------------------------------------------------
ns.DEFAULT_DB = {
    locale = "AUTO",              -- "AUTO" (follows client GetLocale()) or explicit code: "enUS", "zhCN", "zhTW", "deDE", "frFR", "esES", "ruRU", "koKR", "ptBR"
    gamepad = {
        mode = "AUTO",            -- "AUTO", "ON", "OFF"
        iconStyle = "PLAYSTATION", -- "PLAYSTATION" or "XBOX"
        enableGUINav = true,
    },
    style = {
        borderless = true,
        show3DPreview = true,
        lootSparkles = true,
        movableBlizzFrames = true,
    },
    compass = {
        enabled = true,
        locked = false,
        scale = 1.0,
        alpha = 0.92,
        autoTarget = true,
        hideInInstances = true,
        point = "TOP",
        x = 0,
        y = -18,
    },
    tracker = {
        enabled = true,
        locked = false,
        collapsed = false,
        autoCollapseInInstances = false,
        scale = 1.0,
        alpha = 0.88,
        maxQuests = 6,
        showDistance = true,
        showObjectives = true,
        point = "TOPRIGHT",
        x = -14,
        y = -304,
    },
    party = {
        enabled = true,
        locked = false,
        collapsed = false,
        snapUnderTracker = true,
        scale = 1.0,
        alpha = 0.88,
        maxPerMember = 4,
        point = "TOPLEFT",
        x = 16,
        y = -24,
    },
    map = {
        enabled = true,
        showWorldMap = true,
        showMinimap = true,
        showAvailable = true,
        hideLowLevel = true,
        showKillXP = true,
        showWinOdds = true,
        showAreas = true,
        showPatrols = true,
        replaceBlizzardIcons = true,
        revealFog = true,
        fogRevealAlpha = 0.40,
        fogTint = true,
        terrainMap = true,
        terrainAlpha = 0.90,
        showCoords = true,
        showRares = false,
        showServices = false,
        showGathering = false,
        autoDungeonMap = true,
        dungeonMapAlpha = 0.95,
        dungeonMapCompact = false,
        dungeonMapPoint = nil,
        dungeonMapX = nil,
        dungeonMapY = nil,
        iconScale = 1.0,
    },
    gps = {
        enabled = true,
        mode = "SAFE", -- "SAFE" (Safest / Common-Sense) or "FAST" (Shortest / Fastest)
        showMinimapLine = true,
        showWorldMapLine = true,
        lineAlpha = 0.70, -- Slightly transparent by default (0.20..1.00)
        onlyKnownFlights = true,
        useClassTeleports = true, -- Mage Teleports & Druid Teleport: Moonglade (checks spell known + reagent)
    },
    hub = {
        alpha = 0.96,
        scale = 1.0,
        lastTab = 1,
        point = "CENTER",
        x = 0,
        y = 0,
    },
    autoQuest = {
        autoAccept = false,
        autoTurnIn = false,
        skipShiftHold = true,
        smartRewards = true,
        tankPriority = true,
    },
    itemHelper = {
        enabled = true,
        onlyActiveQuest = true,
        locked = false,
        scale = 1.0,
        alpha = 0.92,
        syncMacro = true,
        point = "TOPRIGHT",
        x = -294,
        y = -304,
    },
    coexist = {
        hideQuestieTracker = true,
        hideBlizzardTracker = true,
        integrateHumanTank = true,
    },
    layoutVersion = 5,
    minimap = {
        show = true,
        angle = 245,
    },
}

ns.DEFAULT_CHAR_DB = {
    pinnedQuestId = nil,
    pinnedWaypoint = nil, -- { uiMapId, x, y, title, subtext, kind, questId }
    partyQuestsCache = {},
    knownTaxiNodes = {},
}

local function CopyDefaults(dst, src)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(dst[k], v)
        elseif dst[k] == nil or type(dst[k]) ~= type(v) or (type(dst[k]) == "number" and dst[k] ~= dst[k]) then
            dst[k] = v
        end
    end
    return dst
end

--------------------------------------------------------------------------------
-- Internal Callback & WoW Event Dispatcher
--------------------------------------------------------------------------------
local callbacks = {}
local eventFrame = CreateFrame("Frame", "QuestPadEventFrame")

function ns.RegisterCallback(name, fn)
    if type(name) ~= "string" or type(fn) ~= "function" then return end
    callbacks[name] = callbacks[name] or {}
    table.insert(callbacks[name], fn)
end

function ns.FireCallback(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            ns.Print("|cffff5555Error in " .. tostring(name) .. ":|r " .. tostring(err))
        end
    end
end

function ns.RegisterEvent(eventName, fn)
    if type(eventName) ~= "string" then return end
    pcall(eventFrame.RegisterEvent, eventFrame, eventName)
    if type(fn) == "function" then
        ns.RegisterCallback(eventName, fn)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        local loadedName = ...
        if loadedName == addonName then
            local prevLayout = ns.SafeNumber(type(QuestPadDB) == "table" and QuestPadDB.layoutVersion or nil, 1)
            QuestPadDB = CopyDefaults(QuestPadDB, ns.DEFAULT_DB)
            QuestPadCharDB = CopyDefaults(QuestPadCharDB, ns.DEFAULT_CHAR_DB)
            ns.db = QuestPadDB
            ns.charDb = QuestPadCharDB
            if ns.ApplyLocale then
                ns.ApplyLocale(ns.db.locale)
            end
            if ns.RefreshBindingLabels then
                ns.RefreshBindingLabels()
            end
            -- Automatic layout migration to clear Minimap + coordinates cleanly at 65% UI scale
            if prevLayout < 3 then
                ns.db.compass.point, ns.db.compass.x, ns.db.compass.y = "TOP", 0, -18
                ns.db.tracker.point, ns.db.tracker.x, ns.db.tracker.y = "TOPRIGHT", -14, -304
                ns.db.itemHelper.point, ns.db.itemHelper.x, ns.db.itemHelper.y = "TOPRIGHT", -294, -304
                ns.db.party.point, ns.db.party.x, ns.db.party.y = "TOPLEFT", 16, -24
                ns.db.coexist.hideQuestieTracker = true
                ns.db.coexist.hideBlizzardTracker = true
                ns.db.layoutVersion = 3
            end
            if prevLayout < 4 then
                local fogA = ns.db.map and ns.SafeNumber(ns.db.map.fogRevealAlpha, 0.62) or 0.62
                if ns.db.map and math.abs(fogA - 0.62) < 0.01 then
                    ns.db.map.fogRevealAlpha = 0.40
                end
                ns.db.layoutVersion = 4
            end
            if prevLayout < 5 then
                if ns.db.map then
                    ns.db.map.terrainMap = true
                end
                ns.db.layoutVersion = 5
            end
            ns.FireCallback("ADDON_READY")
        end
        ns.FireCallback("ADDON_LOADED", ...)
    elseif event == "PLAYER_LOGIN" then
        ns.FireCallback("PLAYER_LOGIN")
        local pad = ns.GetPadIcons(16)
        ns.Print(string.format("v%s ready! Type |cff4fd1ff/qpad|r or |cff4fd1ff/qpilot|r (%s/%s icons).",
            ns.version, pad.A, pad.B))
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(1.8, function()
                if ns.QuestData and not ns.QuestData.IsQuestieReady() and not ns.IsAddonLoaded("Questie") then
                    local hasDBAddon = false
                    if C_AddOns and type(C_AddOns.DoesAddOnExist) == "function" then
                        local okE, exists = pcall(C_AddOns.DoesAddOnExist, "QuestieDB")
                        hasDBAddon = okE and exists == true
                    elseif C_AddOns and type(C_AddOns.GetAddOnInfo) == "function" then
                        local okI, name = pcall(C_AddOns.GetAddOnInfo, "QuestieDB")
                        hasDBAddon = okI and type(name) == "string" and name ~= ""
                    end
                    if hasDBAddon then
                        ns.Print("|cffffcc00QuestieDB is disabled!|r Type |cff00ff96/qpad enabledb|r to enable the database (keeps Questie off) for ALL exact mob spawn dots & drawn quest areas.")
                    end
                end
            end)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if ns.ReleaseAllGamepadCaptureOnCombat then ns.ReleaseAllGamepadCaptureOnCombat() end
        ns.FireCallback(event, ...)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ns.FlushPendingGamepadRegs then ns.FlushPendingGamepadRegs() end
        ns.FireCallback(event, ...)
    elseif event == "GAME_PAD_ACTIVE_CHANGED" or event == "GAME_PAD_CONNECTED" or event == "GAME_PAD_DISCONNECTED" then
        ns.FireCallback(event, ...)
        ns.FireCallback("GAMEPAD_STATE_CHANGED", event, ...)
    else
        ns.FireCallback(event, ...)
    end
end)

pcall(eventFrame.RegisterEvent, eventFrame, "ADDON_LOADED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_LOGIN")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_DISABLED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
pcall(eventFrame.RegisterEvent, eventFrame, "GAME_PAD_ACTIVE_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "GAME_PAD_CONNECTED")
pcall(eventFrame.RegisterEvent, eventFrame, "GAME_PAD_DISCONNECTED")

ns._debugTaint = false
ns._lastTaintReport = nil
local lastTaintPrintAt = 0
local taintPrintCount = 0

local function ExtractTaintCaller()
    if type(debugstack) ~= "function" then return "" end
    local ok, stk = pcall(debugstack, 2, 12, 0)
    if not ok or type(stk) ~= "string" or ns.IsSecret(stk) then return "" end
    local fallback = nil
    for line in string.gmatch(stk, "([^\r\n]+)") do
        local isCore = string.find(line, "QuestPad\\Core.lua", 1, true)
            or string.find(line, "QuestPad/Core.lua", 1, true)
        if not isCore and not string.find(line, "[C]:", 1, true) then
            local qpHit = string.match(line, "QuestPad[\\/]([^:%s]+:%d+)")
            if qpHit then
                return " @ QuestPad\\" .. qpHit
            end
            if not fallback then
                local clean = line:gsub("^.*Interface[\\/]", ""):gsub("^%s+", "")
                if clean ~= "" then
                    fallback = " @ " .. ns.Truncate(clean, 72)
                end
            end
        end
    end
    return fallback or ""
end

local function OnAddonActionBlocked(eventName, addon, method)
    if addon ~= addonName then return end
    local mStr = ns.SafeString(method, "unknown")
    local caller = ExtractTaintCaller()
    ns._lastTaintReport = eventName .. ": " .. mStr .. caller
    local now = (type(GetTime) == "function") and GetTime() or 0
    if ns._debugTaint or (taintPrintCount < 3 and (now - lastTaintPrintAt) >= 8.0) then
        lastTaintPrintAt = now
        taintPrintCount = taintPrintCount + 1
        local tag = (eventName == "ADDON_ACTION_FORBIDDEN") and "Forbidden action:" or "Blocked action:"
        ns.Print("|cffff5555" .. tag .. "|r " .. mStr .. "|cff8899aa" .. caller .. "|r")
    end
end

ns.RegisterEvent("ADDON_ACTION_BLOCKED", function(addon, method)
    OnAddonActionBlocked("ADDON_ACTION_BLOCKED", addon, method)
end)
ns.RegisterEvent("ADDON_ACTION_FORBIDDEN", function(addon, method)
    OnAddonActionBlocked("ADDON_ACTION_FORBIDDEN", addon, method)
end)

--------------------------------------------------------------------------------
-- Zero-Taint Movable Blizzard Windows (QuestPad-Owned Titlebar Drag Handles)
-- Never calls SetScript on any Blizzard frame; strictly out-of-combat + pcall.
--------------------------------------------------------------------------------
-- Excludes combat-critical / secure UIPanel frames (GameMenuFrame, SettingsPanel,
-- SpellBookFrame, PlayerSpellsFrame, PVEFrame, TalentFrame, KeyBindingFrame, MacroFrame)
-- to avoid UIPanel layout taint during combat.
local MOVABLE_BLIZZ_SPECS = {
    { "WorldMapFrame",      46, 212, 22 }, -- Leaves top-left icon, purple Dungeon Map btn & close/max uncovered
    { "QuestFrame",         26,  34, 24 },
    { "GossipFrame",        26,  34, 24 },
    { "MerchantFrame",      26,  34, 24 },
    { "MailFrame",          26,  34, 24 },
    { "TaxiFrame",          26,  34, 24 },
    { "TradeFrame",         26,  34, 24 },
    { "CharacterFrame",     26,  34, 24 },
    { "FriendsFrame",       26,  34, 24 },
    { "DressUpFrame",       26,  34, 24 },
    { "LootFrame",          22,  32, 22 },
    { "BankFrame",          26,  34, 24 },
    { "CommunitiesFrame",   26,  34, 24 },
    { "AddonList",          26,  34, 24 },
    { "HelpFrame",          26,  34, 24 },
    { "QuestLogFrame",      26,  34, 24 },
    { "AuctionHouseFrame",  26,  34, 24 },
    { "AuctionFrame",       26,  34, 24 },
    { "ClassTrainerFrame",  26,  34, 24 },
    { "TradeSkillFrame",    26,  34, 24 },
    { "CraftFrame",         26,  34, 24 },
    { "ProfessionsFrame",   26,  34, 24 },
    { "InspectFrame",       26,  34, 24 },
}

local blizzDragHandles = {}
local blizzHandlesByFrame = {}
local pendingBlizzDragApply = false
local pendingStopMovingFrames = {}

local function AttachBlizzWindowDragHandle(frameName, leftPad, rightPad, height)
    if ns.InCombat() then
        pendingBlizzDragApply = true
        return
    end
    local frame = _G[frameName]
    if type(frame) ~= "table" or ns.IsSecret(frame) or blizzHandlesByFrame[frame] then return end
    if type(frame.IsForbidden) == "function" and frame:IsForbidden() then return end
    if type(frame.IsProtected) == "function" and frame:IsProtected() then return end
    if type(frame.StartMoving) ~= "function" or type(frame.HookScript) ~= "function" then return end

    local h = CreateFrame("Frame", nil, frame)
    h:SetPoint("TOPLEFT", frame, "TOPLEFT", leftPad or 26, -2)
    h:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(rightPad or 34), -2)
    h:SetHeight(height or 24)
    local baseLvl = (type(frame.GetFrameLevel) == "function") and ns.SafeNumber(frame:GetFrameLevel(), 10) or 10
    h:SetFrameLevel(baseLvl + 6)
    h:EnableMouse(true)
    h:RegisterForDrag("LeftButton")

    local isDragging = false
    local function FinishDrag()
        if not isDragging then return end
        isDragging = false
        if ns.InCombat() then
            pendingStopMovingFrames[frame] = true
        else
            pendingStopMovingFrames[frame] = nil
            pcall(frame.StopMovingOrSizing, frame)
        end
    end
    h:SetScript("OnDragStart", function()
        if ns.InCombat() or not (ns.db and ns.db.style and ns.db.style.movableBlizzFrames ~= false) then return end
        isDragging = true
        pendingStopMovingFrames[frame] = nil
        pcall(frame.SetMovable, frame, true)
        pcall(frame.SetClampedToScreen, frame, true)
        pcall(frame.StartMoving, frame)
    end)
    h:SetScript("OnDragStop", FinishDrag)
    frame:HookScript("OnHide", FinishDrag)

    blizzHandlesByFrame[frame] = h
    blizzDragHandles[#blizzDragHandles + 1] = h
end

function ns.ApplyMovableBlizzFrames()
    if ns.InCombat() then
        pendingBlizzDragApply = true
        return
    end
    pendingBlizzDragApply = false
    local enabled = not (ns.db and ns.db.style and ns.db.style.movableBlizzFrames == false)
    if enabled then
        for i = 1, #MOVABLE_BLIZZ_SPECS do
            local sp = MOVABLE_BLIZZ_SPECS[i]
            AttachBlizzWindowDragHandle(sp[1], sp[2], sp[3], sp[4])
        end
    end
    for i = 1, #blizzDragHandles do
        local h = blizzDragHandles[i]
        if h and type(h.EnableMouse) == "function" then
            h:EnableMouse(enabled)
        end
    end
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    ns.ApplyMovableBlizzFrames()
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    for f in pairs(pendingStopMovingFrames) do
        pendingStopMovingFrames[f] = nil
        if f and type(f.StopMovingOrSizing) == "function" then
            pcall(f.StopMovingOrSizing, f)
        end
    end
    if pendingBlizzDragApply then
        ns.ApplyMovableBlizzFrames()
    end
end)

ns.RegisterEvent("ADDON_LOADED", function()
    if ns.db and ns.db.style and ns.db.style.movableBlizzFrames ~= false then
        ns.ApplyMovableBlizzFrames()
    end
end)

--------------------------------------------------------------------------------
-- Built-In Quest Loot Sparkles (CVar persistence inspired by Forever Loot Sparkles
-- by Ashtar Senior, GPL-3.0-or-later; see CREDITS.md — Zero Taint!)
--------------------------------------------------------------------------------
local SPARKLE_CVAR = "outlineModeShowLootEffectWhenDisabled"
local SPARKLE_WATCHED = {
    graphicsquality = true,
    raidgraphicsquality = true,
    outlinemodeshowlooteffectwhendisabled = true,
}
local applyingSparkles = false
local pendingSparklesApply = false
local sparklesWereOn = false
local sparklesTimerScheduled = false

function ns.ApplyLootSparkles(explicitToggle)
    if not (ns.db and ns.db.style) then return end
    if not (C_CVar and type(C_CVar.GetCVar) == "function" and type(C_CVar.SetCVar) == "function") then return end
    local enabled = (ns.db.style.lootSparkles ~= false)
    if ns.InCombat() then
        pendingSparklesApply = true
        return
    end
    local targetVal = enabled and "1" or "0"
    local okG, cur = pcall(C_CVar.GetCVar, SPARKLE_CVAR)
    if okG and cur ~= nil and not ns.IsSecret(cur) and tostring(cur) ~= targetVal then
        applyingSparkles = true
        pcall(C_CVar.SetCVar, SPARKLE_CVAR, targetVal)
        applyingSparkles = false
    end
    if enabled then
        sparklesWereOn = true
    elseif explicitToggle and sparklesWereOn then
        ns.Print("Quest Loot Sparkles set to |cffffcc00OFF|r — restart the game client to fully remove sparkles (/reload is not enough).")
    end
end

local function ScheduleSparklesApply(delay)
    if sparklesTimerScheduled or not (C_Timer and type(C_Timer.After) == "function") then return end
    sparklesTimerScheduled = true
    C_Timer.After(delay or 1.0, function()
        sparklesTimerScheduled = false
        if ns.db and ns.db.style and ns.db.style.lootSparkles ~= false then
            ns.ApplyLootSparkles(false)
        end
    end)
end

ns.RegisterCallback("PLAYER_LOGIN", function()
    if ns.db and ns.db.style and ns.db.style.lootSparkles ~= false then
        sparklesWereOn = true
        ns.ApplyLootSparkles(false)
        ScheduleSparklesApply(5.0)
    end
end)

ns.RegisterCallback("PLAYER_REGEN_ENABLED", function()
    if pendingSparklesApply then
        pendingSparklesApply = false
        ns.ApplyLootSparkles(false)
    end
end)

ns.RegisterEvent("CVAR_UPDATE", function(cvarName)
    if applyingSparkles or type(cvarName) ~= "string" or ns.IsSecret(cvarName) then return end
    if ns.db and ns.db.style and ns.db.style.lootSparkles ~= false then
        if SPARKLE_WATCHED[string.lower(cvarName)] then
            ScheduleSparklesApply(1.0)
        end
    end
end)

function ns.EnableQuestieDB()
    if ns.InCombat() then
        ns.Print("|cffff5555Leave combat before enabling QuestieDB.|r")
        return false
    end
    if C_AddOns and type(C_AddOns.EnableAddOn) == "function" then
        local ok = pcall(C_AddOns.EnableAddOn, "QuestieDB")
        if ok then
            ns.Print("|cff00ff96Enabled QuestieDB!|r Reloading UI now so QuestPad gets ALL exact mob spawns, drop rates & drawn areas...")
            if type(ReloadUI) == "function" then
                C_Timer.After(0.4, ReloadUI)
            end
            return true
        end
    end
    ns.Print("|cffffcc00Could not auto-enable QuestieDB — please check QuestieDB in Esc -> AddOns.|r")
    return false
end

--------------------------------------------------------------------------------
-- Position Reset Helper
--------------------------------------------------------------------------------
function ns.ResetPositions()
    if not ns.db then return end
    ns.db.compass.point, ns.db.compass.relPoint, ns.db.compass.x, ns.db.compass.y = "TOP", "TOP", 0, -18
    ns.db.tracker.point, ns.db.tracker.relPoint, ns.db.tracker.x, ns.db.tracker.y = "TOPRIGHT", "TOPRIGHT", -14, -304
    ns.db.itemHelper.point, ns.db.itemHelper.relPoint, ns.db.itemHelper.x, ns.db.itemHelper.y = "TOPRIGHT", "TOPRIGHT", -294, -304
    ns.db.party.point, ns.db.party.relPoint, ns.db.party.x, ns.db.party.y = "TOPLEFT", "TOPLEFT", 16, -24
    ns.db.hub.point, ns.db.hub.relPoint, ns.db.hub.x, ns.db.hub.y = "CENTER", "CENTER", 0, 0
    if ns.db.map then
        ns.db.map.dungeonMapPoint, ns.db.map.dungeonMapRelPoint, ns.db.map.dungeonMapX, ns.db.map.dungeonMapY = nil, nil, nil, nil
    end
    ns.ApplyAllStyles()
    if ns.Hub and ns.Hub.ResetPosition then ns.Hub.ResetPosition() end
    if ns.DungeonMap and ns.DungeonMap.ResetPosition then ns.DungeonMap.ResetPosition() end
    ns.Print("All QuestPad HUD & menu positions reset to defaults.")
end

--------------------------------------------------------------------------------
-- Addon Compartment & Slash Commands (/qpad, /questpad, /qpilot, /qp)
--------------------------------------------------------------------------------
function QuestPad_OnCompartmentClick()
    if ns.Hub and ns.Hub.Toggle then
        ns.Hub.Toggle()
    end
end

SLASH_QUESTPAD1 = "/qpad"
SLASH_QUESTPAD2 = "/questpad"
SLASH_QUESTPAD3 = "/qpilot"
SLASH_QUESTPAD4 = "/qp"

SlashCmdList["QUESTPAD"] = function(msg)
    if not ns.db then return end
    local raw = ns.SafeString(msg, "")
    raw = string.gsub(raw, "^%s+", "")
    raw = string.gsub(raw, "%s+$", "")
    local low = string.lower(raw)
    local cmd, rest = string.match(low, "^(%S+)%s*(.*)$")
    cmd = cmd or ""
    rest = rest or ""
    local arg, arg2 = string.match(rest, "^(%S*)%s*(%S*)")
    arg = arg or ""
    arg2 = arg2 or ""

    if cmd == "" or cmd == "hub" or cmd == "open" or cmd == "menu" then
        if ns.Hub and ns.Hub.Toggle then ns.Hub.Toggle() end
    elseif cmd == "focus" or cmd == "select" then
        if ns.Tracker and ns.Tracker.ToggleFocus then ns.Tracker.ToggleFocus() end
    elseif cmd == "quests" or cmd == "active" then
        if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(1) end
    elseif cmd == "partyhub" or cmd == "group" then
        if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(2) end
    elseif cmd == "focusparty" or cmd == "partypad" then
        if ns.PartyQuests and ns.PartyQuests.ToggleFocus then
            ns.PartyQuests.ToggleFocus(true)
        end
    elseif cmd == "automap" then
        if ns.QuestItemHelper and ns.QuestItemHelper.AutoMapPartyShortcut then
            ns.QuestItemHelper.AutoMapPartyShortcut(true)
        end
    elseif cmd == "partymacro" then
        if ns.QuestItemHelper and ns.QuestItemHelper.GrabPartyMacro then
            ns.QuestItemHelper.GrabPartyMacro()
        end
    elseif cmd == "radar" or cmd == "nearby" then
        if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(3) end
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        if ns.Hub and ns.Hub.OpenToTab then ns.Hub.OpenToTab(4) end
    elseif cmd == "ps" or cmd == "ps4" or cmd == "ps5" or cmd == "playstation" then
        ns.SetGamepadIconStyle("PLAYSTATION")
    elseif cmd == "xbox" or cmd == "xb" then
        ns.SetGamepadIconStyle("XBOX")
    elseif cmd == "gamepad" or cmd == "pad" then
        if arg == "ps" or arg == "playstation" or arg == "xbox" or arg == "xb" then
            ns.SetGamepadIconStyle(arg)
        else
            local nxt = { AUTO = "ON", ON = "OFF", OFF = "AUTO" }
            ns.db.gamepad.mode = nxt[ns.db.gamepad.mode or "AUTO"] or "AUTO"
            ns.ApplyAllStyles()
            if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
            ns.Print("Gamepad Mode: |cff4fd1ff" .. ns.db.gamepad.mode .. "|r (Active: " .. (ns.IsGamepadActive() and "|cff00ff96YES|r" or "|cffaaaaaaNO|r") .. ")")
        end
    elseif cmd == "compass" or cmd == "arrow" then
        if arg == "lock" then
            ns.db.compass.locked = not ns.db.compass.locked
            ns.ApplyAllStyles()
            ns.Print("Compass Arrow: " .. (ns.db.compass.locked and "|cffffcc00Locked|r" or "|cff4fd1ffUnlocked (Drag to Move)|r"))
        else
            ns.db.compass.enabled = not ns.db.compass.enabled
            ns.ApplyAllStyles()
            ns.Print("Compass Arrow: " .. (ns.db.compass.enabled and "|cff00ff96Shown|r" or "|cffff5555Hidden|r"))
        end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    elseif cmd == "tracker" then
        if arg == "lock" then
            ns.db.tracker.locked = not ns.db.tracker.locked
            ns.ApplyAllStyles()
            ns.Print("Quest Tracker: " .. (ns.db.tracker.locked and "|cffffcc00Locked|r" or "|cff4fd1ffUnlocked (Drag to Move)|r"))
        elseif arg == "min" or arg == "minimize" or arg == "collapse" or arg == "toggle" then
            if ns.Tracker and ns.Tracker.ToggleCollapsed then
                ns.Tracker.ToggleCollapsed()
            end
            ns.Print("Quest Tracker: " .. (ns.db.tracker.collapsed and "|cffffcc00Minimized|r" or "|cff00ff96Expanded|r"))
        elseif arg == "dungeon" or arg == "dungeons" or arg == "instance" or arg == "instances" or arg == "automin" then
            ns.db.tracker.autoCollapseInInstances = not ns.db.tracker.autoCollapseInInstances
            if ns.Tracker and ns.Tracker.SyncInstanceCollapse then
                ns.Tracker.SyncInstanceCollapse(true)
            end
            ns.Print("Auto-Minimize Tracker in Dungeons: " .. (ns.db.tracker.autoCollapseInInstances and "|cff00ff96ON|r" or "|cffffcc00OFF|r"))
        else
            ns.db.tracker.enabled = not ns.db.tracker.enabled
            ns.ApplyAllStyles()
            if ns.QuestData and ns.QuestData.ApplyTrackerCoexistence then
                ns.QuestData.ApplyTrackerCoexistence()
            end
            ns.Print("Quest Tracker: " .. (ns.db.tracker.enabled and "|cff00ff96Shown|r" or "|cffff5555Hidden|r"))
        end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    elseif cmd == "party" then
        if arg == "lock" then
            ns.db.party.locked = not ns.db.party.locked
            ns.ApplyAllStyles()
            ns.Print("Party Quests Box: " .. (ns.db.party.locked and "|cffffcc00Locked|r" or "|cff4fd1ffUnlocked (Drag to Move)|r"))
        elseif arg == "snap" or arg == "dock" then
            ns.db.party.snapUnderTracker = not ns.db.party.snapUnderTracker
            ns.ApplyAllStyles()
            ns.Print("Party Quests Snap Under Tracker: " .. (ns.db.party.snapUnderTracker and "|cff00ff96Snapped|r" or "|cffffcc00Free-Floating|r"))
        else
            ns.db.party.enabled = not ns.db.party.enabled
            ns.ApplyAllStyles()
            ns.Print("Party Quests Box: " .. (ns.db.party.enabled and "|cff00ff96Shown (when in group)|r" or "|cffff5555Hidden|r"))
        end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    elseif cmd == "map" or cmd == "pins" then
        ns.db.map.enabled = not ns.db.map.enabled
        if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("World Map & Minimap Overlay: " .. (ns.db.map.enabled and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "patrols" or cmd == "paths" then
        ns.db.map.showPatrols = not ns.db.map.showPatrols
        if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Quest NPC Patrol Paths: " .. (ns.db.map.showPatrols and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "areas" then
        ns.db.map.showAreas = not ns.db.map.showAreas
        if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Quest Objective Spawn Areas: " .. (ns.db.map.showAreas and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "lowlevel" or cmd == "trivial" or cmd == "gray" or cmd == "grey" then
        ns.db.map.hideLowLevel = not ns.db.map.hideLowLevel
        if ns.MapOverlay and ns.MapOverlay.SyncBlizzardLowLevelTracking then
            ns.MapOverlay.SyncBlizzardLowLevelTracking(not ns.db.map.hideLowLevel)
        end
        if ns.QuestData and ns.QuestData.InvalidateCaches then ns.QuestData.InvalidateCaches() end
        if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Hide Low-Level (!) Quests: " .. (ns.db.map.hideLowLevel and "|cff00ff96ON (Hiding trivial/grey quests)|r" or "|cffffcc00OFF (Showing all levels + 3D NPC icons!)|r"))
    elseif cmd == "killxp" or cmd == "xp" then
        ns.db.map.showKillXP = not ns.db.map.showKillXP
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Estimated Mob Kill XP (Solo & Party): " .. (ns.db.map.showKillXP and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "odds" or cmd == "winodds" then
        ns.db.map.showWinOdds = (ns.db.map.showWinOdds == false)
        if ns.Tooltips and ns.Tooltips.RefreshTargetOdds then ns.Tooltips.RefreshTargetOdds() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Estimated Fight Win Odds: " .. (ns.db.map.showWinOdds and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "preview" or cmd == "3d" then
        ns.db.style.show3DPreview = (ns.db.style.show3DPreview == false)
        if not ns.db.style.show3DPreview and ns.PreviewCard and ns.PreviewCard.Hide then
            ns.PreviewCard.Hide()
        end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("3D Quest Mob/NPC Previews: " .. (ns.db.style.show3DPreview and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "sparkles" or cmd == "sparkle" or cmd == "lootsparkles" then
        ns.db.style.lootSparkles = (ns.db.style.lootSparkles == false)
        ns.ApplyLootSparkles(true)
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Quest Loot Sparkles: " .. (ns.db.style.lootSparkles and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
    elseif cmd == "blizzicons" then
        ns.db.map.replaceBlizzardIcons = not ns.db.map.replaceBlizzardIcons
        if ns.MapOverlay and ns.MapOverlay.ApplySettings then ns.MapOverlay.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Replace Blizzard Quest Icons: " .. (ns.db.map.replaceBlizzardIcons and "|cff00ff96ON|r" or "|cffffcc00OFF|r"))
    elseif cmd == "fog" or cmd == "reveal" or cmd == "mapfog" then
        local pct = tonumber(arg)
        if pct then
            if pct > 1 then pct = pct / 100.0 end
            ns.db.map.revealFog = true
            ns.db.map.fogRevealAlpha = ns.Clamp(pct, 0.25, 1.00)
        else
            ns.db.map.revealFog = (ns.db.map.revealFog == false)
        end
        if ns.MapReveal and ns.MapReveal.ApplySettings then ns.MapReveal.ApplySettings() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print(string.format("Transparent Map Fog: %s  (|cff4fd1ff%d%% visibility|r)",
            ns.db.map.revealFog and "|cff00ff96ON|r" or "|cffff5555OFF|r",
            math.floor((ns.db.map.fogRevealAlpha or 0.40) * 100 + 0.5)))
    elseif cmd == "terrain" or cmd == "sat" or cmd == "satellite" then
        local pct = tonumber(arg)
        if pct then
            if pct > 1 then pct = pct / 100.0 end
            ns.db.map.terrainMap = true
            ns.db.map.terrainAlpha = ns.Clamp(pct, 0.35, 1.00)
            if ns.MapTerrain and ns.MapTerrain.ApplySettings then ns.MapTerrain.ApplySettings() end
            if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        elseif ns.MapTerrain and ns.MapTerrain.Toggle then
            ns.MapTerrain.Toggle()
        else
            ns.db.map.terrainMap = not (ns.db.map.terrainMap == true)
        end
        ns.Print(string.format("Satellite Terrain Map: %s  (|cff4fd1ff%d%% blend|r)",
            ns.db.map.terrainMap and "|cff00ff96ON|r" or "|cffff5555OFF|r",
            math.floor((ns.db.map.terrainAlpha or 0.90) * 100 + 0.5)))
    elseif cmd == "tour" or cmd == "loop" or cmd == "autopilot" then
        local sub = string.lower(tostring(arg or ""))
        if sub == "next" or sub == "skip" then
            if ns.QuestTour and ns.QuestTour.NextStop then ns.QuestTour.NextStop() end
        elseif sub == "prev" or sub == "back" then
            if ns.QuestTour and ns.QuestTour.PrevStop then ns.QuestTour.PrevStop() end
        elseif sub == "stop" or sub == "off" or sub == "clear" then
            if ns.QuestTour and ns.QuestTour.Stop then ns.QuestTour.Stop(false) end
        elseif sub == "start" or sub == "on" then
            if ns.QuestTour and ns.QuestTour.Start then ns.QuestTour.Start() end
        else
            if ns.QuestTour and ns.QuestTour.Toggle then ns.QuestTour.Toggle() end
        end
    elseif cmd == "find" or cmd == "search" or cmd == "npc" then
        if ns.Hub and ns.Hub.OpenQuickFind then
            ns.Hub.OpenQuickFind(rest)
        elseif ns.Hub and ns.Hub.OpenToTab then
            ns.Hub.OpenToTab(5)
        end
    elseif cmd == "repair" or cmd == "inn" or cmd == "innkeeper" or cmd == "trainer"
        or cmd == "bank" or cmd == "ah" or cmd == "auction" or cmd == "mail" or cmd == "mailbox"
        or cmd == "rares" or cmd == "rare" then
        local mapKey = {
            repair = "REPAIR", inn = "INN", innkeeper = "INN", trainer = "CLASS",
            bank = "BANK", ah = "AUCTION", auction = "AUCTION",
            mail = "MAILBOX", mailbox = "MAILBOX", rares = "RARE", rare = "RARE",
        }
        if ns.QuickFind and ns.QuickFind.RouteToNearest then
            ns.QuickFind.RouteToNearest(mapKey[cmd])
        end
    elseif cmd == "dungeon" or cmd == "dungeons" or cmd == "dung" or cmd == "dmap" then
        local query = rest
        if ns.DungeonMap and ns.DungeonMap.Toggle then
            ns.DungeonMap.Toggle(query)
        end
    elseif cmd == "dalpha" or cmd == "dopacity" then
        local pct = tonumber(arg)
        if pct then
            if pct > 1 then pct = pct / 100.0 end
            if ns.DungeonMap and ns.DungeonMap.SetAlpha then
                ns.DungeonMap.SetAlpha(pct)
            else
                ns.db.map.dungeonMapAlpha = ns.Clamp(pct, 0.25, 1.0)
            end
            ns.Print(string.format("Dungeon Map Opacity set to |cff4fd1ff%d%%|r.",
                math.floor((ns.db.map.dungeonMapAlpha or 0.95) * 100 + 0.5)))
        else
            ns.Print("Usage: |cff4fd1ff/qpad dalpha 60|r (25–100%)")
        end
    elseif cmd == "doverlay" or cmd == "dcompact" then
        if ns.DungeonMap and ns.DungeonMap.ToggleCompact then
            ns.DungeonMap.ToggleCompact()
        end
    elseif cmd == "gps" or cmd == "nav" or cmd == "route" then
        local sub = string.lower(tostring(arg or ""))
        local pct = tonumber(arg2) or tonumber(arg)
        if sub == "safe" or sub == "safest" or sub == "common" then
            ns.db.gps.enabled = true
            if ns.NavRouter and ns.NavRouter.SetMode then ns.NavRouter.SetMode("SAFE") end
        elseif sub == "fast" or sub == "fastest" or sub == "short" or sub == "shortest" then
            ns.db.gps.enabled = true
            if ns.NavRouter and ns.NavRouter.SetMode then ns.NavRouter.SetMode("FAST") end
        elseif (sub == "alpha" or sub == "opacity" or tonumber(arg)) and pct then
            if pct > 1 then pct = pct / 100.0 end
            ns.db.gps.lineAlpha = ns.Clamp(pct, 0.20, 1.00)
            ns.Print(string.format("GPS Navigation Line Opacity: |cff00ff96%d%%|r",
                math.floor(ns.db.gps.lineAlpha * 100 + 0.5)))
        elseif sub == "flights" or sub == "fp" or sub == "taxi" then
            if ns.NavRouter and ns.NavRouter.PrintKnownFlights then
                ns.NavRouter.PrintKnownFlights()
            end
        elseif sub == "on" then
            ns.db.gps.enabled = true
            if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
            ns.Print("GPS Road & Transit Navigation: |cff00ff96ON|r")
        elseif sub == "off" then
            ns.db.gps.enabled = false
            if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
            ns.Print("GPS Road & Transit Navigation: |cffff5555OFF|r")
        else
            ns.db.gps.enabled = not (ns.db.gps.enabled ~= false)
            if ns.NavRouter and ns.NavRouter.Invalidate then ns.NavRouter.Invalidate() end
            ns.Print("GPS Road & Transit Navigation: " .. (ns.db.gps.enabled and "|cff00ff96ON|r" or "|cffff5555OFF|r"))
        end
        if ns.Compass and ns.Compass.ForceRefresh then ns.Compass.ForceRefresh() end
        if ns.MapOverlay and ns.MapOverlay.RefreshAll then ns.MapOverlay.RefreshAll() end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
    elseif cmd == "way" or cmd == "waypoint" or cmd == "pin" or cmd == "mark" then
        local sub = string.lower(tostring(arg or ""))
        if sub == "clear" or sub == "off" or sub == "remove" or sub == "none" then
            if ns.QuestData and ns.QuestData.ClearPin then
                ns.QuestData.ClearPin()
                ns.Print("Custom Map Pin cleared — resuming quest navigation.")
            end
        else
            local xNum = tonumber((tostring(arg or ""):gsub(",", "")))
            local yNum = tonumber((tostring(arg2 or ""):gsub(",", "")))
            if xNum and yNum then
                local label = string.match(raw, "^%S+%s+%S+%s+%S+%s+(.+)$")
                local mapId = nil
                if WorldMapFrame and WorldMapFrame:IsShown() and type(WorldMapFrame.GetMapID) == "function" then
                    local okM, mid = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
                    if okM and type(mid) == "number" and mid > 0 then mapId = mid end
                end
                if not mapId and ns.QuestData and ns.QuestData.GetPlayerPosition then
                    local p = ns.QuestData.GetPlayerPosition()
                    mapId = p and p.uiMapId or nil
                end
                if mapId and ns.QuestData and ns.QuestData.SetCustomMapPin then
                    ns.QuestData.SetCustomMapPin(mapId, xNum, yNum, label)
                else
                    ns.Print("|cffff5555Could not determine map zone for waypoint.|r Open a zone map first.")
                end
            else
                ns.Print("Usage: |cff4fd1ff/qpad way <x> <y> [label]|r (e.g. |cff00ff96/qpad way 49.4 12.9 Stonewrought Dam|r) or |cff4fd1ff/qpad way clear|r. You can also |cff00ff96Ctrl+Click|r / |cff00ff96Alt+Click|r or tap |cff00ff96R1/RB|r on the World Map!")
            end
        end
    elseif cmd == "borderless" or cmd == "borders" or cmd == "border" then
        ns.db.style.borderless = not ns.IsBorderlessUI()
        ns.ApplyAllStyles()
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Borderless UI: " .. (ns.IsBorderlessUI() and "|cff00ff96ON|r" or "|cffffcc00OFF (Classic Borders)|r"))
    elseif cmd == "alpha" or cmd == "opacity" then
        local num = tonumber(arg2) or tonumber(arg)
        if arg == "compass" and tonumber(arg2) then
            ns.db.compass.alpha = ns.ClampAlpha(tonumber(arg2), 0.25)
        elseif arg == "tracker" and tonumber(arg2) then
            ns.db.tracker.alpha = ns.ClampAlpha(tonumber(arg2), 0.25)
        elseif (arg == "hub" or arg == "menu") and tonumber(arg2) then
            ns.db.hub.alpha = ns.ClampAlpha(tonumber(arg2), 0.35)
        elseif (arg == "item" or arg == "items") and tonumber(arg2) then
            ns.db.itemHelper.alpha = ns.ClampAlpha(tonumber(arg2), 0.25)
        elseif num then
            ns.db.compass.alpha = ns.ClampAlpha(num, 0.25)
            ns.db.tracker.alpha = ns.ClampAlpha(num, 0.25)
            ns.db.party.alpha = ns.ClampAlpha(num, 0.25)
            ns.db.hub.alpha = ns.ClampAlpha(num, 0.35)
            ns.db.itemHelper.alpha = ns.ClampAlpha(num, 0.25)
        end
        ns.ApplyAllStyles()
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print(string.format("Opacity — Compass: |cff00ff96%d%%|r | Tracker: |cff00ff96%d%%|r | Item: |cff00ff96%d%%|r | Hub: |cff00ff96%d%%|r",
            math.floor(ns.SafeNumber(ns.db.compass.alpha, 0.90) * 100 + 0.5),
            math.floor(ns.SafeNumber(ns.db.tracker.alpha, 0.85) * 100 + 0.5),
            math.floor(ns.SafeNumber(ns.db.itemHelper.alpha, 0.90) * 100 + 0.5),
            math.floor(ns.SafeNumber(ns.db.hub.alpha, 0.95) * 100 + 0.5)))
    elseif cmd == "questie" then
        ns.db.coexist.hideQuestieTracker = not ns.db.coexist.hideQuestieTracker
        if ns.QuestData and ns.QuestData.ApplyTrackerCoexistence then
            ns.QuestData.ApplyTrackerCoexistence()
        end
        if ns.Hub and ns.Hub.RefreshAll then ns.Hub.RefreshAll() end
        ns.Print("Hide Questie Tracker (keep Map/Minimap pins): " .. (ns.db.coexist.hideQuestieTracker and "|cff00ff96ON|r" or "|cffffcc00OFF|r"))
    elseif cmd == "unpin" or cmd == "clear" then
        if ns.QuestData and ns.QuestData.ClearPin then
            ns.QuestData.ClearPin()
        end
        ns.Print("Pinned target cleared — Compass switched to closest active objective.")
    elseif cmd == "item" or cmd == "macro" then
        if ns.QuestItemHelper and ns.QuestItemHelper.GrabMacro then
            ns.QuestItemHelper.GrabMacro()
        end
    elseif cmd == "enabledb" or cmd == "questiedb" then
        ns.EnableQuestieDB()
    elseif cmd == "debugtaint" or cmd == "taint" then
        ns._debugTaint = not ns._debugTaint
        ns.Print("Taint debug logging: " .. (ns._debugTaint and "|cff00ff96ON|r" or "|cffffcc00OFF|r")
            .. (ns._lastTaintReport and ("  |cff8899aaLast: " .. ns._lastTaintReport .. "|r") or "  |cff8899aa(No blocked actions this session)|r"))
    elseif cmd == "status" or cmd == "diag" or cmd == "debug" then
        local dbSrc = (ns.QuestData and ns.QuestData.GetDataSourceLabel) and ns.QuestData.GetDataSourceLabel() or "Unknown"
        local padOn = ns.IsGamepadActive()
        local padStyle = (ns.db and ns.db.gamepad and ns.db.gamepad.iconStyle) or "PLAYSTATION"
        local tOn = not (ns.db and ns.db.map and ns.db.map.terrainMap == false)
        local tPct = math.floor(((ns.db and ns.db.map and tonumber(ns.db.map.terrainAlpha)) or 0.90) * 100 + 0.5)
        local gpsMode = (ns.db and ns.db.gps and ns.db.gps.mode) or "SAFE"
        local tourSt = (ns.QuestTour and ns.QuestTour.GetState) and ns.QuestTour.GetState() or nil
        local pos = (ns.QuestData and ns.QuestData.GetPlayerPosition) and ns.QuestData.GetPlayerPosition() or nil
        local mapTxt = pos and string.format("%s (#%d, %.1f, %.1f)", pos.mapName or "?", pos.uiMapId or 0, (pos.x or 0) * 100, (pos.y or 0) * 100) or "Instance/Unknown"
        local locActive = ns.GetActiveLocale and ns.GetActiveLocale() or "enUS"
        local locSetting = (ns.db and ns.db.locale) or "AUTO"
        ns.Print(string.format("v%s | Lang: |cff4fd1ff%s|r (%s) | DB: %s | Pad: %s (%s) | Map: |cffffffff%s|r",
            ns.version, locActive, locSetting, dbSrc, padOn and "|cff00ff96ON|r" or "|cff8899aaOFF|r", padStyle, mapTxt))
        local navSt = (ns.NavTerrain and ns.NavTerrain.GetStats) and ns.NavTerrain.GetStats() or nil
        ns.Print(string.format("Terrain: %s (%d%%) | GPS: |cff4fd1ff%s|r | Tour: %s | Taint: %s",
            tOn and "|cff00ff96ON|r" or "|cffff5555OFF|r", tPct, gpsMode,
            tourSt and string.format("|cff00ff96%d/%d|r", tourSt.index or 1, tourSt.total or 1) or "|cff8899aaOFF|r",
            ns._lastTaintReport or "|cff00ff96Clean|r"))
        if navSt then
            ns.Print(string.format("3D Navmesh: %s | Cached Tiles: |cff4fd1ff%d|r (decodes=%d) | LineChecks: %d | Hill Detours: %d/%d",
                navSt.available and "|cff00ff96ACTIVE|r" or "|cffff5555OFF|r",
                navSt.cachedTiles or 0, navSt.totalDecodes or 0,
                navSt.lineChecks or 0, navSt.astarHits or 0, navSt.astarCalls or 0))
        end
    elseif cmd == "perf" or cmd == "cpu" or cmd == "mem" or cmd == "bench" then
        local memKB, cpuMs = nil, nil
        if type(UpdateAddOnMemoryUsage) == "function" and type(GetAddOnMemoryUsage) == "function" then
            pcall(UpdateAddOnMemoryUsage)
            local okM, kb = pcall(GetAddOnMemoryUsage, "QuestPad")
            if okM and type(kb) == "number" and not ns.IsSecret(kb) then memKB = kb end
        end
        if type(UpdateAddOnCPUUsage) == "function" and type(GetAddOnCPUUsage) == "function" then
            pcall(UpdateAddOnCPUUsage)
            local okC, ms = pcall(GetAddOnCPUUsage, "QuestPad")
            if okC and type(ms) == "number" and not ns.IsSecret(ms) and ms > 0 then cpuMs = ms end
        end
        local memTxt = memKB and string.format("|cff00ff96%.1f KB|r (%.2f MB)", memKB, memKB / 1024) or "|cff8899aaN/A|r"
        local cpuTxt = cpuMs and string.format("|cff4fd1ff%.1f ms|r total", cpuMs) or "|cff8899aaoff (/console scriptProfile 1)|r"
        ns.Print(string.format("Perf | RAM: %s | CPU: %s | Taint: %s",
            memTxt, cpuTxt, ns._lastTaintReport or "|cff00ff96Clean|r"))

        if ns.QuestData and ns.QuestData.GetPositionCacheStats then
            local hits, misses = ns.QuestData.GetPositionCacheStats()
            local total = hits + misses
            local pct = (total > 0) and (hits / total * 100) or 0
            ns.Print(string.format("PosCache: |cff00ff96%.0f%%|r hit rate (%d hits / %d misses)", pct, hits, misses))
        end
        if ns.NavRouter and ns.NavRouter.GetPerfStats then
            local rp = ns.NavRouter.GetPerfStats()
            ns.Print(string.format("GPS Router: |cff4fd1ff%d|r routes | Last: %.2f ms | Peak: %.2f ms",
                rp.routes or 0, rp.lastMs or 0, rp.maxMs or 0))
        end
        if ns.NavTerrain and ns.NavTerrain.GetStats then
            local ts = ns.NavTerrain.GetStats()
            ns.Print(string.format("3D Navmesh: %d/48 tiles cached (%d decodes, %d cache hits) | A*: %d/%d",
                ts.cachedTiles or 0, ts.totalDecodes or 0, ts.cacheHits or 0, ts.astarHits or 0, ts.astarCalls or 0))
        end
        if ns.MapOverlay and ns.MapOverlay.GetPoolStats then
            local ps = ns.MapOverlay.GetPoolStats()
            ns.Print(string.format("Pools (reused, zero leaks): WM=%d pins/%d lines | MM=%d pins/%d areas/%d spawns/%d lines",
                ps.wmPins or 0, ps.wmGpsLines or 0, ps.mmPins or 0, ps.mmAreas or 0, ps.mmSpawns or 0, ps.mmGpsLines or 0))
        end
    elseif cmd == "lang" or cmd == "language" or cmd == "locale" then
        local target = string.gsub(rest or "", "^%s*(.-)%s*$", "%1")
        if target == "" then
            local curCode = (ns.db and ns.db.locale) or "AUTO"
            local active = ns.GetActiveLocale and ns.GetActiveLocale() or "enUS"
            ns.Print(string.format("Language: |cff00ff96%s|r (active: |cff4fd1ff%s|r). Usage: |cff4fd1ff/qpad lang <auto|enUS|zhCN|zhTW|deDE|frFR|esES|ruRU|koKR|ptBR>|r",
                ns.GetLocaleDisplayName and ns.GetLocaleDisplayName(curCode) or curCode, active))
        else
            local matched = nil
            local lowTarget = string.lower(target)
            for i = 1, #(ns.SUPPORTED_LOCALES or {}) do
                local entry = ns.SUPPORTED_LOCALES[i]
                if string.lower(entry.code) == lowTarget or string.lower(entry.short) == lowTarget then
                    matched = entry
                    break
                end
            end
            if not matched and (lowTarget == "cn" or lowTarget == "zh" or lowTarget == "chinese") then
                matched = { code = "zhCN", label = "简体中文" }
            elseif not matched and (lowTarget == "tw" or lowTarget == "traditional") then
                matched = { code = "zhTW", label = "繁體中文" }
            elseif not matched and (lowTarget == "en" or lowTarget == "english") then
                matched = { code = "enUS", label = "English" }
            elseif not matched and (lowTarget == "de" or lowTarget == "german") then
                matched = { code = "deDE", label = "Deutsch" }
            elseif not matched and (lowTarget == "fr" or lowTarget == "french") then
                matched = { code = "frFR", label = "Français" }
            elseif not matched and (lowTarget == "es" or lowTarget == "esmx" or lowTarget == "spanish") then
                matched = { code = "esES", label = "Español" }
            elseif not matched and (lowTarget == "ru" or lowTarget == "russian") then
                matched = { code = "ruRU", label = "Русский" }
            elseif not matched and (lowTarget == "kr" or lowTarget == "ko" or lowTarget == "korean") then
                matched = { code = "koKR", label = "한국어" }
            elseif not matched and (lowTarget == "pt" or lowTarget == "br" or lowTarget == "portuguese") then
                matched = { code = "ptBR", label = "Português" }
            end
            if matched then
                ns.db.locale = matched.code
                if ns.ApplyLocale then ns.ApplyLocale(matched.code) end
                if ns.RefreshBindingLabels then ns.RefreshBindingLabels() end
                ns.FireCallback("SETTINGS_CHANGED")
                ns.Print(ns.LF("Language set to %s. Type /reload to refresh all labels.", "|cff00ff96" .. matched.label .. "|r"))
            else
                ns.Print("Unknown language. Options: |cff4fd1ffauto, enUS, zhCN, zhTW, deDE, frFR, esES, ruRU, koKR, ptBR|r")
            end
        end
    elseif cmd == "reset" then
        ns.ResetPositions()
    else
        ns.Print("Commands: |cff4fd1ff/qpad|r, |cff4fd1fflang [code]|r, |cff4fd1ffterrain [35-100]|r, |cff4fd1fftour|r, |cff4fd1fffind [query]|r, |cff4fd1ffrepair/inn/trainer/bank/ah/mail/rares|r, |cff4fd1ffdungeon [name]|r, |cff4fd1fffog|r, |cff4fd1ffgps [safe|fast]|r, |cff4fd1ffway <x> <y>|r, |cff4fd1ffps/xbox|r, |cff4fd1ffstatus|r, |cff4fd1ffperf|r, |cff4fd1ffreset|r.")
    end
end
