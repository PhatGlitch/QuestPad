<p align="center">
  <img src="https://raw.githubusercontent.com/PhatGlitch/QuestPad/main/docs/showcase/01_hero_banner.png" alt="QuestPad — Satellite Maps, Real Azeroth GPS, Auto-Pilot Tours, 34 Dungeon Loot Maps & 1-Tap Quick Find" width="100%" />
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/questpad"><img src="https://img.shields.io/badge/CurseForge-Install%20QuestPad-F16436?style=for-the-badge&logo=curseforge&logoColor=white" alt="Install on CurseForge" /></a>
  <a href="https://github.com/PhatGlitch/QuestPad/releases/latest"><img src="https://img.shields.io/badge/WoW%3A%20Forever-1.60.1%20(16001)-2B6CB0?style=for-the-badge" alt="WoW Forever 1.60.1" /></a>
  <img src="https://img.shields.io/badge/Input-PlayStation%20%7C%20Xbox%20%7C%20M%26K-0EA5A4?style=for-the-badge" alt="Controller & M&K" />
  <img src="https://img.shields.io/badge/Combat%20Taint-Zero%20Taint-16A34A?style=for-the-badge" alt="Zero Combat Taint" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL%20v3.0-CA8A04?style=for-the-badge" alt="GPL-3.0-or-later" /></a>
</p>

**QuestPad** transforms Classic questing into a modern open-world RPG experience for **World of Warcraft: Forever (`1.60.1` / Interface `16001`)** — uniting **High-Detail Satellite Terrain Maps**, **Real Turn-by-Turn Azeroth GPS**, **Auto-Pilot Multi-Quest Zone Tours**, a **34-Instance Classic & Forever Dungeon Loot Atlas**, **1-Tap Quick Find**, and **Party Quest Routing** in one lightweight, **zero-taint**, **100% free & open-source** addon.

Built **controller-first** (native PlayStation & Xbox icons + combat-safe gamepad navigation) with **instant Mouse & Keyboard adaptation** — every tooltip, button legend, and window switches seamlessly the moment you touch your controller or mouse.

---

## Install in 30 Seconds

### Recommended: CurseForge App (1-Click Install & Auto-Updates)
1. Open **[QuestPad on CurseForge](https://www.curseforge.com/wow/addons/questpad)** and click **Install**.
   - Automatically installs the required standalone **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** database *(no full Questie addon required!)* and keeps QuestPad updated automatically.
2. Log in to **WoW: Forever** and **talk to any Flight Master once per continent** so QuestPad syncs your character's exact unlocked flight paths.

<details>
<summary><strong>Alternative: Manual ZIP Install (GitHub Releases)</strong></summary>

1. Download the latest release ZIP: **[QuestPad-v1.1.0-forever.zip](https://github.com/PhatGlitch/QuestPad/releases/latest/download/QuestPad-v1.1.0-forever.zip)** *(or browse [GitHub Releases](https://github.com/PhatGlitch/QuestPad/releases/latest))*.
2. Extract into `World of Warcraft\_forever_\Interface\AddOns\QuestPad\QuestPad.toc`.
3. Install standalone **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** *(QuestPad queries `LibQuestieDB-1.0` at runtime and never bundles QuestieDB files)*.
4. Log in and **talk to any Flight Master once per continent** to sync your unlocked flight paths.

</details>

---

## Core Features

### 1. Native Satellite Terrain Maps & World/Continent Views
- **World, Continent & Zone Satellite Terrain (ON by default):** Renders WoW: Forever's crisp native satellite terrain tiles directly beneath your GPS ribbons and quest pins — zero extracted Blizzard art shipped.
- **Coastline-Masked World & Continent Maps:** 100% opaque continents framed by luminous turquoise coastal shallows and original hand-painted Maelstrom ocean artwork — zero grey tile boxes, zero grid lines, zero ocean bleed-through.
- **549 Classic & Forever Sub-Zone Labels + Live Coordinates:** Displays all Azeroth & WoW: Forever sub-zones, outdoor capital districts, flight hubs, and a live `You / Map` coordinate bar (tracks both mouse cursor and controller crosshair).
- **1-Tap Controls:** Toggle Terrain anytime with **`L1`** (or the World Map `Terrain` pill), cycle opacity (`100% / 85% / 65%`) with **`L2 + L1`** (or Right-Click), and automatically fall back to clean interior maps for underground cities (**Ironforge**, **Undercity**).
- **Transparent Unexplored Fog Reveal:** See roads and terrain through unexplored map fog (`40%` translucent veil by default, adjustable `25%–100%`).

### 2. Real-Time Multimodal Azeroth GPS (`Safe` vs. `Fast`)
- **15,760+ Road Nodes & 36,770+ Road Edges:** Routes along real paved Azeroth roads, 3D height-validated wall-free capital city streets, **Gryphons / Wind Riders**, **Boats**, **Zeppelins**, the **Deeprun Tram**, and **World Portals** — with anti-aliased vector ribbons on Minimap, Zone, Continent, and World maps.
- **`Safe` vs. `Fast` + Route Comparison:** Hover the Compass to compare **Active Route ETA & Flight Copper Cost** vs. **Walk-Only (Free)** vs. **Hearthstone / Mage / Druid / Shaman Shortcuts** (level, reagent & cooldown verified).
- **IRL-GPS Danger Zone Stripes:** High-level or hostile enemy guard stretches automatically switch to diagonal **Amber (Caution)** or **Crimson (High Danger / Skull)** hazard stripes with live Compass warnings.
- **Per-Character Flight Path Sync & Glowing Flight Map Ring:** Syncs unlocked Flight Masters automatically, never routes to locked flight paths, and pulses a glowing **`GPS: Fly Here (ETA)`** ring on the exact Flight Map node to click.
- **Quest-Aware Intelligence:** Multi-area branching lines to alternate spawn camps, cave/dungeon/PvP/indoor color fades, automatic **Escort Quest paths**, curated parkour/hidden-trail guides (including the full 6-step WoW: Forever **Cozy Sleeping Bag** chain), and custom map pins anywhere (**`R1`** on controller, **`Ctrl+Click`** on mouse, or `/qpad way x y`).

### 3. Auto-Pilot Multi-Quest Zone Tour (Solo & Party-Aware)
- Tap **`Tour`** on the Tracker (or **`L2`** in Tracker Focus / `/qpad tour`) to compute an optimal **2-opt TSP quest loop** across all active objectives & turn-ins in your zone.
- Draws a **numbered World Map tour loop (`1 → 2 → 3 → …`)**, automatically advances as objectives finish, and appends newly completed turn-ins cleanly to your route.

### 4. All 34 Classic & WoW: Forever Dungeons + Live Boss Loot Upgrades
- Complete multi-floor maps for **all 25 Classic instances + all 9 WoW: Forever dungeons** (*The Hall of Thanes*, *Ruins of Lordaeron*, *Excavation Site: Wetlands*, *City of Dalaran*, *The Drowned City*, *Krol'dok Stronghold*, *Alcaz Prison*, *Blackmaw Hold*, and *The Shaper's Terrace*).
- **Boss Loot Sidebar + Live Upgrade Badges:** Switch between **`Quests & Bosses`** and **`Boss Loot`** (`Triangle` / `Y` on controller) to inspect every boss drop table with real-time **`+UP`** (equipped upgrade) and **`TANK+`** (`HumanTankEasyMode`-aware) badges plus side-by-side item comparison tooltips.
- **Standalone Floating Window & Compact Combat-Safe Overlay:** Open anytime separate from the World Map (`L1 + R1 + R3` or `R3` on World Map/Hub), adjust transparency (`25%–100%`), or pop into compact HUD Overlay mode while clearing trash.

### 5. 1-Tap Quick Find & Optional World Map POI Layers
- **Zero-Typing Controller Service Finder (Hub Tab 5):** 9 instant 1-tap presets — **Repair**, **Innkeeper**, **Class Trainer**, **Profession Trainer**, **Bank**, **Auction House**, **Flight Master**, **Mailbox**, and **Zone Rares** — plus universal live search across NPCs, Quests, and Dungeons with 3D previews and instant GPS routing.
- **Optional Map Layers (OFF by default):** Independently toggle **Zone Rares**, **Town Services**, and **Herbs / Ore Veins / Chests** on your World Map in Settings.

### 6. First-Class Party Quests, 3D Previews & Zero-Taint Gamepad Polish
- **Party Quests HUD & Hub Tab:** Track shared and teammate-only quests and pin any teammate's quest for full GPS routing (with live teammate fallback if a quest has no database spawns).
- **Zero Combat Taint:** Every gamepad capture & override binding uses Blizzard's `SecureHandlerStateTemplate` to auto-release the instant combat begins — never blocks Loot All, action bars, or combat clicks.
- **Smart QoL Extras:** Rotating 3D Mob/NPC Preview Cards, estimated Kill XP & Fight Win Odds, persistent **Quest Loot Sparkles**, combat-safe **Quest Item Helper** (`QPAD_ITEM` macro), **Auto-Accept / Auto-Turn-In** (hold `Shift` to pause), **Smart Reward Picker**, and mouse-draggable Blizzard windows.

---

## Quick Controls Reference

| Action | PlayStation | Xbox | Mouse & Keyboard |
|---|---|---|---|
| **Open QuestPad Hub** | `△` *(in Tracker Focus)* | `Y` *(in Tracker Focus)* | Click Minimap Icon / `/qpad` |
| **Focus HUD Quest Tracker** | `L1 + R1 + D-Up` | `LB + RB + D-Up` | Click `Pad` pill |
| **Focus HUD Party Quests** | `L1 + R1 + X` | `LB + RB + A` | Click Party box |
| **Toggle Satellite Terrain** *(World Map)* | `L1` *(Opacity: `L2 + L1`)* | `LB` *(Opacity: `LT + LB`)* | Click `Terrain` pill *(Right-Click: Opacity)* |
| **Drop / Clear Custom GPS Pin** *(World Map)* | `R1` *(hover pin to clear)* | `RB` *(hover pin to clear)* | `Ctrl + Click` / `Alt + Click` |
| **Toggle Dungeon Atlas** | `L1 + R1 + R3` *(or `R3` on Map/Hub)* | `LB + RB + RS` *(or `RS` on Map/Hub)* | Click `Dungeon Map` pill / `/qpad dmap` |
| **Start / Next Auto-Pilot Tour** | `L2` / `R2` *(in Tracker Focus)* | `LT` / `RT` *(in Tracker Focus)* | Click `Tour` pill / `/qpad tour` |

---

## Slash Commands

| Command | Action |
|---|---|
| `/qpad` *(or `/qp`, `/qpilot`)* | Toggle the QuestPad Hub |
| `/qpad terrain [35-100]` | Toggle Satellite Terrain Map or set opacity % |
| `/qpad tour [start\|next\|prev\|stop]` | Start, advance, or stop the Auto-Pilot Zone Tour |
| `/qpad find [query]` | Open Quick Find (or search NPC / Quest / Dungeon) |
| `/qpad repair` / `inn` / `trainer` / `bank` / `ah` / `mail` / `rares` | Instantly GPS-route to the nearest service or zone rare |
| `/qpad gps [safe\|fast\|on\|off\|alpha <20-100>\|flights]` | Control GPS mode, ribbon opacity, or inspect synced flight paths |
| `/qpad way <x> <y> [label]` / `/qpad way clear` | Drop or clear a custom GPS waypoint |
| `/qpad dungeon [name]` / `/qpad dalpha <25-100>` / `/qpad doverlay` | Open Dungeon Atlas, set opacity, or toggle compact HUD overlay |
| `/qpad fog [25-100]` | Toggle transparent World Map fog or set see-through % |
| `/qpad ps` / `/qpad xbox` | Switch controller button icon style |
| `/qpad sparkles` | Toggle persistent Quest Loot Sparkles |
| `/qpad status` | Print live version, DB, gamepad, terrain, GPS & taint diagnostics |
| `/qpad reset` | Reset HUD window positions |

---

## Coexistence & Credits

- **Required Dependency:** **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** (`LibQuestieDB-1.0` runtime query only — never bundled).
- **Optional Coexistence:** Plays cleanly alongside **Questie** (optionally hides Questie's tracker while keeping its pins) and **HumanTankEasyMode** (unlocks tank gear reward & dungeon loot upgrade priority).
- **Open-Source Credits:** Built with gratitude upon **[Shortest Path Forever](https://github.com/cjber/shortest-path-forever)** (`GPL-3.0-or-later`), **[Polestar](https://github.com/fitzforge/polestar)** (`GPL-3.0-or-later`), **[InFlight](https://github.com/LudiusMaximus/InFlight)** (`MIT`), **[OpenMap](https://github.com/openmap-world/openmap)** (`MIT`), **[Forever Loot Sparkles](https://www.curseforge.com/wow/addons/forever-loot-sparkles)** (`GPL-3.0-or-later`), **[CMaNGOS](https://github.com/cmangos/classic-db)** (`GPL-3.0` / `GPL-2.0-or-later`), and Blizzard Entertainment's native WoW: Forever client assets.

## License

QuestPad is free and open-source software licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**. See [LICENSE](LICENSE) and [CREDITS.md](CREDITS.md) for full notices.
