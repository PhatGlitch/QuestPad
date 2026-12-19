--------------------------------------------------------------------------------
-- QuestPad Localization Engine (Auto Client Locale + Optional Override)
-- Loaded FIRST in QuestPad.toc so every module (including keybindings in
-- Core.lua) has instant access to ns.L and format-safe ns.LF.
-- Licensed under GNU General Public License v3.0 or later (see LICENSE).
--------------------------------------------------------------------------------
local _, ns = ...

local LocaleTables = {}
ns.LocaleTables = LocaleTables

local LOCALE_ALIASES = {
    enGB = "enUS",
    esMX = "esES",
}

ns.SUPPORTED_LOCALES = {
    { code = "AUTO", label = "Auto (Client)", short = "Auto" },
    { code = "enUS", label = "English",       short = "EN" },
    { code = "zhCN", label = "简体中文",        short = "简中" },
    { code = "zhTW", label = "繁體中文",        short = "繁中" },
    { code = "deDE", label = "Deutsch",       short = "DE" },
    { code = "frFR", label = "Français",      short = "FR" },
    { code = "esES", label = "Español",       short = "ES" },
    { code = "ruRU", label = "Русский",       short = "RU" },
    { code = "koKR", label = "한국어",          short = "KR" },
    { code = "ptBR", label = "Português",     short = "PT" },
}

local function NormalizeLocaleCode(code)
    if type(code) ~= "string" or code == "" then
        return "enUS"
    end
    return LOCALE_ALIASES[code] or code
end

local clientLocale = NormalizeLocaleCode((type(GetLocale) == "function") and GetLocale() or "enUS")
local activeCode = clientLocale
local activeTable = nil

function ns.RegisterLocale(code, tbl)
    if type(code) ~= "string" or type(tbl) ~= "table" then return end
    LocaleTables[code] = tbl
    if code == activeCode then
        activeTable = tbl
    end
end

function ns.GetClientLocale()
    return clientLocale
end

function ns.GetActiveLocale()
    return activeCode
end

function ns.GetLocaleDisplayName(code)
    local target = (type(code) == "string" and code ~= "") and code or "AUTO"
    for i = 1, #ns.SUPPORTED_LOCALES do
        if ns.SUPPORTED_LOCALES[i].code == target then
            return ns.SUPPORTED_LOCALES[i].label
        end
    end
    return target
end

-- Apply user override ("AUTO" follows GetLocale(), or explicit code like "zhCN", "enUS", "deDE")
function ns.ApplyLocale(overrideCode)
    local resolved
    if type(overrideCode) == "string" and overrideCode ~= "" and overrideCode ~= "AUTO" then
        resolved = NormalizeLocaleCode(overrideCode)
    else
        resolved = clientLocale
    end
    activeCode = resolved
    activeTable = LocaleTables[resolved] or nil
    return activeCode
end

-- Zero-overhead metatable: returns translation if present, otherwise falls back cleanly to English key
ns.L = setmetatable({}, {
    __index = function(_, key)
        if activeTable then
            local v = activeTable[key]
            if v ~= nil then
                return v
            end
        end
        return key
    end,
})

-- Format-safe localization helper: guarantees a mismatched %s/%d in any community translation
-- can NEVER cause a Lua runtime error (falls back cleanly to English string.format).
function ns.LF(key, ...)
    local fmt = ns.L[key]
    local ok, res = pcall(string.format, fmt, ...)
    if ok and type(res) == "string" then
        return res
    end
    local ok2, res2 = pcall(string.format, key, ...)
    if ok2 and type(res2) == "string" then
        return res2
    end
    return tostring(key or "")
end
