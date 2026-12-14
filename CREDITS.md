# Credits, Licensing & Third-Party Notices

**QuestPad** is free and open-source software licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**. See [LICENSE](LICENSE) for the full license text.

This document lists every third-party project, data source, inspiration, and optional runtime integration referenced by QuestPad, along with its authors, upstream URL, and exact license.

---

## 1. Bundled Derived Data & Compatible Open-Source Components

### Shortest Path Forever (`cjber/shortest-path-forever`)
- **Author:** Cillian Berragan (`cjber`)
- **Repository:** https://github.com/cjber/shortest-path-forever
- **Pinned Upstream Commit:** `387c31a8cf524d0dc924f21691169460cd368643`
- **License:** GNU General Public License v3.0 or later (`GPL-3.0-or-later`)
- **Used in QuestPad:**
  - `NavRoadData.lua` — compiled Azeroth road waypoint graph derived from `Data/RoadCells.lua` (ADT road texture coverage), `tools/RoadTrails.lua` (capital city walking trails), and `Nav/Nav0`–`Nav/Nav1` (cliff-edge cleanup & zone-pass connectivity).
  - `NavTerrainEK.lua`, `NavTerrainKal.lua`, & `NavTerrain.lua` — lazy-loaded 8-yard (`67×67` per ADT tile) directed 3D walkability & cliff/slope navmesh grid derived from `Nav/Nav0` (Eastern Kingdoms), `Nav/Nav1` (Kalimdor), and `Nav/Nav2991` (Zephras Isle), baked from WoW: Forever 1.60.1 via TrinityCore (GPL-2.0) Recast/Detour.
  - `NavTransitData.lua` — flight master nodes, directed flight durations, boat & zeppelin dock coordinates and schedules, portals/tram coordinates, and zone level ranges derived from `Data/Taxi.lua`, `Data/Routes.lua`, `Data/Portals.lua`, and `Data/Zones.lua`.

### Polestar (`fitzforge/polestar`)
- **Author:** Fitz (`fitzforge`)
- **Repository:** https://github.com/fitzforge/polestar
- **License:** GNU General Public License v3.0 or later (`GPL-3.0-or-later`)
- **Used in QuestPad:** Player-recorded capital city walking trails (`addon/Polestar_Nav/Trails/Trails.lua`, included via `cjber/shortest-path-forever`'s `tools/RoadTrails.lua`), compiled into `NavRoadData.lua`.

### OpenMap (`openmap-world/openmap`)
- **Author:** OpenMap contributors
- **Repository:** https://github.com/openmap-world/openmap (v0.8.14, CurseForge Project ID `1735937`)
- **License:** MIT License (code & generated lookup tables; underlying map art is Blizzard Entertainment's)
- **Used in QuestPad:**
  - `MapReveal.lua` — WoW: Forever (1.60.1) `UiMapArtID` native client `FileDataID` overlay index derived from `Data/Forever/Reveal.lua`.
  - `MapTerrain.lua` — WoW: Forever (1.60.1) outdoor minimap terrain tile `FileDataID` index and sub-zone label centers derived from `Data/Forever/Minimap.lua` and `Data/Forever/Explore.lua`.
  - `DungeonData.lua` — WoW: Forever (1.60.1) native client 4×3 dungeon floor tile `FileDataID`s and journal boss `(floor, x, y)` coordinates derived from `Data/Forever/DungeonMaps.lua` and `Data/Forever/DungeonBosses.lua`.

```text
MIT License

Copyright (c) 2026 OpenMap contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### InFlight (`LudiusMaximus/InFlight`)
- **Authors:** TotalPackage, Deranjata, LudiusMaximus
- **Repository:** https://github.com/LudiusMaximus/InFlight
- **License:** MIT License
- **Used in QuestPad:** Measured Classic flight path durations in `NavTransitData.lua` (via `cjber/shortest-path-forever`'s `Data/Taxi.lua`).

```text
MIT License

Copyright (c) 2009-2024 TotalPackage, 2022 Deranjata, 2025-2026 LudiusMaximus

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### CMaNGOS (`classic-db` & `mangos-classic`)
- **Repositories:** https://github.com/cmangos/classic-db and https://github.com/cmangos/mangos-classic
- **License:** GPL-3.0 (`classic-db`) / GPL-2.0-or-later (`mangos-classic`)
- **Used in QuestPad:** Transport loop periods, portal destinations, and flight speed reference values in `NavTransitData.lua` (via `cjber/shortest-path-forever`).

### Forever Loot Sparkles
- **Author:** Ashtar Senior (v2.1.0, CurseForge Project ID `1729017`)
- **License:** GNU General Public License v3.0 or later (`GPL-3.0-or-later`)
- **Used in QuestPad:** Inspiration and CVar persistence approach (`Outline` / `graphicsOutlineMode` re-applied across graphics preset changes) for QuestPad's built-in Quest Loot Sparkles toggle in `Core.lua`.

---

## 2. Optional Runtime Integrations (Never Bundled or Copied)

QuestPad **never bundles, copies, or redistributes** any code, database files, or artwork from the following addons. If the user chooses to install and enable them separately, QuestPad reads only their public runtime APIs inside World of Warcraft:

### QuestieDB & Questie
- **Authors:** Questie Team (Logonz, Muehe, TheCrux/BreakBB, Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium, and the Questie contributors)
- **Repositories:** https://github.com/Questie/Questie and https://github.com/Questie/QuestieDB
- **How QuestPad interacts with them:** Required runtime database dependency (`## RequiredDeps: QuestieDB`) and optional Questie coexistence (`## OptionalDeps: Questie`). When installed by the user, QuestPad queries `LibQuestieDB-1.0` (or Questie's public `QuestieLoader` database API) at runtime for quest giver locations, objective mob/object spawns, patrol waypoints, NPC service flags, drop rates, and quest metadata. **No Questie or QuestieDB code, data tables, or icons are bundled in QuestPad.** Questie's name and logo remain the property of the Questie team.

### HumanTankEasyMode
- **How QuestPad interacts with it:** Optional runtime coexistence check (`## OptionalDeps: HumanTankEasyMode`) when both addons are installed.

---

## 3. Original Artwork (`Icons/`)

All `.tga` icon and artwork files inside `QuestPad/Icons/` (compass arrow, map pins, spawn dots, area clouds, dungeon/PvP/cave corner badges, PlayStation/Xbox fallback button glyphs, the `map_ocean_v2.tga` World/Continent ocean & Maelstrom backdrop, and the `map_mask_*_v2.tga` / `map_glow_*_v2.tga` coastline masks and shallow-water shoreline glow textures) are original artwork created specifically for QuestPad and licensed under `GPL-3.0-or-later`. No third-party addon icons or extracted Blizzard image files are bundled.

---

## 4. Blizzard Entertainment Notice

World of Warcraft, WoW: Forever, and all referenced native in-game textures, controller atlases, `FileDataID` numeric map/terrain/dungeon tile references (`MapReveal.lua`, `MapTerrain.lua`, `DungeonData.lua`), zone/area IDs, and game client tables are the property of **Blizzard Entertainment, Inc.** QuestPad ships no extracted Blizzard media files; it references native textures already present inside the user's own World of Warcraft client.
