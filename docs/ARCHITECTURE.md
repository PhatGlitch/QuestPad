# QuestPad — Architecture, Performance & Human Debugging Guide

This document is written for **human maintainers** who need to understand, profile, or fix QuestPad cleanly across future WoW: Forever patches.

---

## 1. Module Load Order & Dependency Graph (`QuestPad.toc`)

All modules share one private addon namespace (`local _, ns = ...`) and keep every helper strictly `local` to avoid polluting `_G`.

| Layer | Modules | Responsibility |
| --- | --- | --- |
| **1. Localization & Core** | `Locale.lua`, `Locales/*.lua`, `Core.lua` | Auto-locale (`GetLocale()`) + override (`ns.L` / format-safe `ns.LF`, 9 languages), SavedVariables (`QuestPadDB` / `QuestPadCharDB`), secret-value guards (`ns.IsSecret`, `ns.SafeNumber`, `ns.SafeString`), UTF-8 safe truncation, combat-safe gamepad helpers, callback bus, and `/qpad` slash commands. |
| **2. Quest & Search Data** | `QuestData.lua`, `QuickFind.lua` | Runtime `LibQuestieDB-1.0` queries + `C_QuestLog` fallback, 40 Hz reused `GetPlayerPosition()` cache, permanent `uiMapId -> name` cache, and 1-tap town/NPC/rare search. |
| **3. Navigation Engine** | `NavTransitData.lua`, `NavRoadData.lua`, `NavTerrainEK.lua`, `NavTerrainKal.lua`, `NavTerrain.lua`, `QuestNavGuides.lua`, `NavRouter.lua`, `QuestTour.lua` | Unified road graph + lazy-decompressed 8-yard 3D Recast/Detour cliff/slope navmesh (48-tile LRU cache, ~240 KB RAM) + multimodal A\* (`Safe` vs `Fast`, strict head-to-head walk-vs-transit verification) + 2-opt TSP Zone Tour. |
| **4. HUD & Tooltips** | `PreviewCard.lua`, `Tooltips.lua`, `Compass.lua`, `Tracker.lua`, `PartyQuests.lua` | 3D mob/NPC preview card, gamepad-aware tooltips, smooth floating compass arrow, D-Pad focusable Quest Tracker & Party Quest HUD, and addon-channel (`QuestPad`) party sync. |
| **5. Maps & Atlas** | `MapReveal.lua`, `MapTerrain.lua`, `MapOverlay.lua`, `DungeonData.lua`, `DungeonMap.lua` | Transparent unexplored fog reveal, native satellite terrain map + coastline-masked World/Continent view, pooled World/Minimap GPS & POI overlays, and 34-instance Dungeon & Boss Loot Atlas. |
| **6. QoL & Settings UI** | `AutoQuest.lua`, `QuestItemHelper.lua`, `Hub.lua` | Auto-accept/turn-in + gear upgrade scorer (with optional `HumanTankEasyMode` tank scoring), context quest item helper (`QPAD_ITEM`), and main 5-tab Hub UI. |

---

## 2. Hard Taint & Engine Rules (WoW: Forever / Interface `16001`)

1. **Zero `SetScript` on Blizzard frames** — only `HookScript` or `hooksecurefunc`, and zero custom fields written onto Blizzard frame objects (`WorldMapFrame`, `Minimap`, `GameTooltip`, etc.).
2. **Zero `COMBAT_LOG_EVENT_UNFILTERED`** — QuestPad never touches restricted combat log streams.
3. **Secret-value safe** — every restricted or combat-adjacent API return passes through `ns.IsSecret()` / `ns.SafeNumber()` / `ns.SafeString()` / `ns.SafeBool()`.
4. **Combat-safe gamepad capture** — all temporary override bindings (`MapTerrain`, `Hub`) live on `SecureHandlerStateTemplate` owners with `_onstate-combat` `self:ClearBindings()` so Blizzard's secure state driver strips bindings instantaneously when combat starts.
5. **Lua 5.1 compliance** — no Lua 5.2+ syntax (`goto`, `//`, `bit32`), and every file stays well under Lua 5.1's 200 top-level local limit.

---

## 3. Runtime Performance Budgets & `OnUpdate` Inventory

Every frame pool in QuestPad is **strictly reused** (zero frame/texture creation during gameplay ticks). All `OnUpdate` loops are either hidden-paused by WoW or throttled:

| Module | Handler | Active Rate | Idle / Hidden Behavior |
| --- | --- | --- | --- |
| `Compass.lua` | `QuestPadCompassDriver` | Arrow rotates smoothly only while moving/turning (40 Hz cached `GetPlayerPosition()`); target/route check `4.5 Hz` (`0.22s`) only when moved (`> 1.5 yd`) or dirtied by quest/zone/pin events. | Fast-skips all math when stationary & settled; wakes on `ZONE_CHANGED_NEW_AREA`/`PLAYER_ENTERING_WORLD` (0.5 Hz fallback when hidden). |
| `MapOverlay.lua` | `QuestPadMinimapOverlay` | `12.5 Hz` (`0.08s`) while moving; hoisted renderer + zero-allocation `GetMinimapPolyline`. | Fast-skips full redraw when player is stationary (`< 0.35 yd`) & zoom/route unchanged. |
| `MapOverlay.lua` | `QuestPadWorldMapOverlay` | GPS refresh `~3 Hz` only when route changed or moved (`> 2.5 yd`); Blizzard pin sweep stops after `1.5s`; gamepad crosshair `20 Hz`. | Automatically paused by WoW when `WorldMapFrame` is closed. |
| `MapTerrain.lua` | `Terrain` pill & Coords bar | Binding sync `10 Hz` (`0.10s`); coords `8 Hz` (`0.12s`), skipping `SetText` when unchanged. | Automatically paused by WoW when `WorldMapFrame` is closed. |
| `Tracker.lua` | `QuestPadTrackerFrame` | Distance refresh `0.83 Hz` (`1.2s`) only when moved (`> 3 yd`) or map changed (quests/pins are event-driven); `SmartNavigation` auto-scroll `16 Hz` (gamepad-only). | Zero `Tracker.Refresh()` when standing still; zero `SmartNavigation` polling on M&K. |
| `PartyQuests.lua` | `QuestPadPartyQuestsFrame` | Sync refresh `0.4 Hz` (`2.5s`) while in party; `SmartNavigation` + chord `16 Hz` (gamepad-only). | Hidden (0 CPU) when solo; zero gamepad polling on M&K. |
| `DungeonMap.lua` | Standalone `L1+R1+R3` watcher | `20 Hz` (`0.05s`) when gamepad active; pin highlight uses one-shot `C_Timer.After` (zero `OnUpdate` on `DungeonMapFrame`). | Hidden (`w:Hide()`, **0 CPU**) on Mouse & Keyboard; wakes on `GAMEPAD_STATE_CHANGED`. |
| `Hub.lua` | Modal binding guard | `10 Hz` (`0.10s`) while Hub is open. | Automatically paused by WoW when Hub is closed. |
| `PreviewCard.lua` | 3D turntable & overlap guard | Turntable rotates only while preview card is visible; overlap check `16 Hz` (`0.06s`). | Automatically paused by WoW when PreviewCard is hidden. |

---

## 4. Live In-Game Debugging Playbook (60-Second Triage)

| Command | What It Diagnoses |
| --- | --- |
| `/qpad status` | Addon version, active Quest DB source (`LibQuestieDB` vs `C_QuestLog`), Gamepad mode & icon pack, live map/coords, Terrain opacity, GPS mode, Tour step, Taint status, and 3D Navmesh status. |
| `/qpad perf` | Live RAM usage (`KB`/`MB`), CPU usage (`ms` when `/console scriptProfile 1` is enabled), `GetPlayerPosition` cache hit rate, last & peak GPS route compute time (`ms`), 3D Navmesh LRU cache stats, and `MapOverlay` object pool sizes. |
| `/qpad debugtaint` | Toggles verbose taint-block logging and prints the last `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` event if any occurred. |
| `/qpad flights` | Lists faction/class profile, ready class teleports & Hearthstone bind coordinates, and synced Flight Masters per continent. |
| `/qpad gps safe` / `fast` | Switches routing mode immediately and invalidates cached routes. |
| `/qpad lang [code]` | Shows active locale or switches UI language (`auto`, `enUS`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `ruRU`, `koKR`, `ptBR`). |
| `/qpad reset` | Resets all movable QuestPad HUD frames back to default positions. |
