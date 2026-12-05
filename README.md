# QuestPad — Real-Time Azeroth GPS, Quest Companion & Dungeon Atlas

[![Install on CurseForge](https://img.shields.io/badge/CurseForge-Install%20QuestPad-F16436?style=for-the-badge&logo=curseforge&logoColor=white)](https://www.curseforge.com/wow/addons/questpad)
[![WoW: Forever 1.60.1](https://img.shields.io/badge/WoW%3A%20Forever-1.60.1-2B6CB0?style=for-the-badge)](https://github.com/PhatGlitch/QuestPad/releases/latest)

> **Built for World of Warcraft: Forever (`1.60.1` / Interface `16001`)**  
> **Controller-First (PlayStation & Xbox) • Full Mouse & Keyboard Support • Zero Combat Taint**

**QuestPad** transforms Classic questing into a modern open-world RPG experience — combining a **real-life-style turn-by-turn Azeroth GPS**, **quest-aware routing**, **party quest navigation**, **transparent unexplored map fog**, **3D mob/NPC previews**, and a **full 34-instance Classic & WoW: Forever Dungeon Atlas** in one lightweight, zero-taint addon.

Whether you're playing from the couch with a **DualSense / Xbox controller** or running **Mouse & Keyboard**, QuestPad automatically detects your input mode in real time and adapts every tooltip, legend, and control seamlessly.

---

## Install

### Recommended: CurseForge App (1-Click Install & Auto-Updates)

1. Open [**QuestPad on CurseForge**](https://www.curseforge.com/wow/addons/questpad) and click **Install** (with the CurseForge App).
   - Automatically installs the required standalone **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** database *(no full Questie addon needed!)* and keeps QuestPad updated automatically.
2. Log in to **WoW: Forever** and **talk to any Flight Master once per continent** so QuestPad can sync your character's exact unlocked flight paths!

<details>
<summary><strong>Alternative: Manual ZIP Install (GitHub Releases)</strong></summary>

1. Download the latest ready-to-extract release ZIP: [**QuestPad-v1.0.2-forever.zip**](https://github.com/PhatGlitch/QuestPad/releases/latest/download/QuestPad-v1.0.2-forever.zip) *(or browse [GitHub Releases](https://github.com/PhatGlitch/QuestPad/releases/latest))*.
2. Extract into your WoW: Forever AddOns folder so the path is:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\QuestPad\QuestPad.toc
   ```
3. Install standalone **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** *(database only — QuestPad queries `LibQuestieDB-1.0` at runtime and never bundles QuestieDB files)*:
   - **CurseForge:** [Download QuestieDB](https://www.curseforge.com/wow/addons/questiedb)
   - **Direct ZIP (WoW: Forever):** [QuestieDB-1.1.7-Forever.zip](https://github.com/Questie/QuestieDB/releases/download/v1.1.7/QuestieDB-1.1.7-Forever.zip) *(or grab the newest `*-Forever.zip` from [QuestieDB Releases](https://github.com/Questie/QuestieDB/releases/latest) — do **not** download GitHub's "Source code" archive)*.
4. Log in and **talk to any Flight Master once per continent** to sync your unlocked flight paths.

</details>

---

## Highlights at a Glance

### 1. Real-Time Multimodal Azeroth GPS (`Safe` vs. `Fast`)
Forget straight-line arrows pointing you straight into cliffs, oceans, or skull-level zones. QuestPad computes real paths across **15,760+ road nodes & 36,770+ road edges** (including 3D height-validated, wall-free capital city street trails and smooth multi-floor navigation) covering Eastern Kingdoms, Kalimdor, and Zephras Isle, chained seamlessly with every public transit network:

- **Follows Real Roads & Transit:** Routes smoothly down paved Azeroth roads, capital city streets, **Gryphons / Wind Riders**, **Boats**, **Zeppelins**, the **Deeprun Tram**, and **World Portals** — with live **anti-aliased vector ribbons** on your **Minimap**, **Zone Map**, **Continent Map**, and even **cross-ocean Boat/Zeppelin lines across the full Azeroth World Map**.
- **`Safe` vs. `Fast` Modes (1-Click Compass Pill):**
  - **`Safe` (Common-Sense):** Sticks to paved roads, avoids zones above your level, routes around hostile enemy capitals & town guards, and prefers safe transit.
  - **`Fast` (Shortest):** Raw fastest travel time across roads and transit.
- **IRL-GPS Construction / Danger Zone Stripes:** Any stretch of road crossing a zone too high level for your character or guarded by hostile enemy NPCs automatically switches to **diagonal striped Amber-Orange (Caution) or Crimson-Red (High Danger / Skull / Hostile Guards)** hazard stripes on both maps, plus live `[Lv30+!]` / `[Hostile!]` Compass warnings so you know to stay glued to the road!
- **Live Speed-Aware ETA:** Displays real-time estimated travel time right on the Compass (`~1m 12s`) that dynamically adapts the instant you mount up, pop Sprint, Ghost Wolf, Travel Form, or Aspect of the Cheetah — and even counts down live mid-flight!
- **Per-Character Unlocked Flight Master Sync & Glowing Flight Map Highlight:**
  - Automatically syncs your character's **exact unlocked Flight Masters** (`CURRENT` / `REACHABLE`) the moment you talk to any Flight Master — and auto-detects brand-new discoveries live (`"New flight path discovered!"`).
  - Never tells you to fly to a locked Flight Master; instead flies you to your closest unlocked Flight Master and draws the road the rest of the way.
  - When you open the Flight Master map, QuestPad lights up the exact button to click with a **pulsing glowing ring + `GPS: Fly Here (ETA)` badge**!
- **Hoverable Transit, Escort & Guide Pins:** Hover any Flight, Boat, Zeppelin, Tram, Portal, Escort, or Quest Guide dot on the World Map (with either Mouse or Controller Crosshair) to see exact boarding/landing details and travel times.
- **Strict Alliance / Horde & Class Awareness:** Automatically detects your character's faction, class, and level — enforcing Alliance vs. Horde transit, Druid-only Moonglade Flight Masters, and hostile town guard avoidance.
- **Party-Safe Alternate Shortcut Suggestions:** Your primary route always stays universal so you never ditch party members — while a sleek optional **`Alt:`** row & tooltip alerts you whenever a level/reagent/cooldown-verified **Mage Teleport**, **Mage Party Portal (when grouped!)**, **Druid Teleport: Moonglade**, **Shaman Astral Recall**, or your auto-detected **Hearthstone Home** saves major time!
- **Adjustable Line Transparency:** Slightly transparent by default (`70%`) so roads and map labels stay readable underneath, with a smooth **`Nav Line Opacity` (`20%–100%`)** slider in Settings.

---

### 2. Quest-Aware Navigation, Multi-Area Branches & Custom Map Pins
QuestPad's GPS doesn't just know the map — it understands your quests:

- **Multi-Area Branching Paths:** When quest mobs or objects spawn in multiple camps or mines, QuestPad draws your bright primary ribbon to the closest area and forks **softer translucent branch lines** cleanly off the road to up to 2 alternate camps — zero overlapping clutter!
- **Cave, Dungeon, PvP & Indoor Color Fades:** As your route approaches or enters a cave/mine, dungeon entrance, PvP area, or exits indoors, the ribbon smoothly fades to match QuestPad's exact location palette:
  - **Warm Cave Amber** (`[Cave]` / `Enter Cave / Below`)
  - **Arcane Dungeon Purple** (`[Dungeon]` / `[Raid]`)
  - **PvP Crimson** (`[PvP]`)
  - **Sky-Cyan** (`Exit Outside`)
- **Automatic Escort Quest Paths:** Whenever you track an escort quest, QuestPad automatically traces the escort NPC's route in warm **Escort Gold-Orange** on both the World Map and Minimap (using runtime QuestieDB `npc.waypoints` or escort start → finish routing).
- **Curated Parkour & Tricky-Terrain Quest Guides (`QuestNavGuides.lua`):** Step-by-step custom waypoints & live Compass callouts (`Climb`, `Jump`, `Click`, `Trail`) for non-obvious terrain tricks — including the **entire 6-step WoW: Forever Cozy Sleeping Bag chain** (Alliance & Horde starts, Stonetalon ridge jump, Stonewrought Dam ledge drop, Thoradin's Wall wooden cart climb!) plus QuestieDB `extraObjectives` hidden intermediate step support.
- **Drop Custom GPS Map Pins Anywhere:**
  - **Controller:** Aim the World Map joystick crosshair anywhere (even on zoomed-out Continent maps!) and tap **`R1` / `RB`** to drop a custom GPS pin; tap **`L1` / `LB`** to clear.
  - **Mouse:** **`Ctrl + Left-Click`** (syncs natively with Blizzard Map Pins!) or **`Alt + Left-Click`** anywhere on the map; **`Alt + Right-Click`** or Right-Click the pin to clear.
  - **Chat:** `/qpad way 49.4 12.9 Stonewrought Dam` (and `/qpad way clear`).
  - **Auto-Clears on Arrival** within 15 yards so quest navigation seamlessly resumes!

---

### 3. First-Class Party Quest Tracking & Navigation
- Dedicated borderless **Party Quests HUD** and **Hub Party Tab** showing shared and teammate-only quests.
- Click or select **any party member's quest** to get **full GPS routing** — roads, flights, multi-area branches, escort paths, curated guides, and even live fallback routing to your party member's current position if a quest has no database spawns yet!

---

### 4. Classic & WoW: Forever Dungeon Atlas (All 34 Dungeons & Raids)
- Native Blizzard multi-floor & WMO/minimap maps for **all 25 Classic instances + all 9 WoW: Forever dungeons** (*The Hall of Thanes*, *Ruins of Lordaeron*, *Excavation Site: Wetlands*, *City of Dalaran*, *The Drowned City*, *Krol'dok Stronghold*, *Alcaz Prison*, *Blackmaw Hold*, and *The Shaper's Terrace*).
- **Standalone Floating Window & Compact HUD Overlay:** Open anytime separate from the World Map via **`L1 + R1 + R3`** on controller, **`R3`** on the World Map/Hub, `/qpad dmap`, or auto-opening on entering any dungeon — with live **opacity controls (`25%–100%`)**, **`Overlay` mode** (combat-safe compact map you can keep floating while fighting), saved screen position, live 3D boss previews, tactical hints, and missing exterior `!` pickup pinning.

---

### 5. Transparent World Map Fog Reveal
- Reveals unexplored sub-zones on the World Map through a clean translucent mist veil (**default `40%`**, adjustable `25%–100%` in Settings or `/qpad fog [25-100]`) using native WoW: Forever client overlay textures — see roads, rivers, and quest areas clearly while still knowing at a glance what you haven't explored yet.

---

### 6. Gamepad-First & Mouse/Keyboard-Friendly Polish
- **Zero Combat Taint:** Every gamepad capture frame uses Blizzard's `SecureHandlerStateTemplate` to auto-release bindings the instant combat begins — never breaks Loot All, action bars, or combat clicks.
- **PlayStation & Xbox Native Button Icons:** Switch cleanly between PlayStation (`✕ ○ □ △`) and Xbox (`A B X Y`) icons, or toggle **Pad: AUTO / ON / OFF**.
- **3D Rotating Mob & NPC Preview Cards:** Hover map pins, spawn dots, tooltips, or dungeon bosses to see live 3D models.
- **Combat & Leveling Intel:** Estimated **Solo/Party Kill XP**, **Fight Win Odds**, **Underground Cave / Dungeon / PvP Badges**, **Quest Loot Sparkles** (survives graphic preset resets), **Smart Quest-Item Helper** (combat-safe clickable button), and **AutoQuest + Smart Reward Picker** (hold `Shift` to pause).

---

## Slash Commands

| Command | Action |
|---|---|
| `/qpad` *(or `/qp`, `/qpilot`)* | Toggle the QuestPad Hub |
| `/qpad gps [safe\|fast\|on\|off]` | Toggle GPS routing or switch between **Safe** and **Fast** mode |
| `/qpad gps alpha <20-100>` | Adjust GPS navigation ribbon opacity |
| `/qpad gps flights` | Show your detected Faction, Class, Hearthstone Home, Ready Teleports & Synced Flight Masters |
| `/qpad way <x> <y> [label]` | Drop a custom GPS waypoint on the open/current map (`/qpad way clear` to remove) |
| `/qpad dungeon [name]` | Open the Classic Dungeon Atlas (e.g., `/qpad dungeon stockade`, `/qpad dungeon deadmines`) |
| `/qpad fog [25-100]` | Toggle transparent World Map fog or set see-through visibility % |
| `/qpad ps` / `/qpad xbox` | Switch controller button icon style |
| `/qpad sparkles` | Toggle persistent Quest Loot Sparkles |
| `/qpad unpin` | Clear pinned quest/waypoint and return to auto-closest objective |
| `/qpad reset` | Reset HUD window positions |

---

## Credits & Acknowledgments

QuestPad builds upon and integrates cleanly with the work of the WoW Classic / WoW: Forever open-source addon community:

- **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb) / [Questie](https://github.com/Questie/Questie)** (Questie Team) — Required runtime quest database (`LibQuestieDB-1.0`, never bundled).
- **[Shortest Path Forever](https://github.com/cjber/shortest-path-forever)** (Cillian Berragan / `cjber`, `GPL-3.0-or-later`) — Azeroth road texture graph, flight master network, boat/zeppelin schedules, portals, teleport landing coords, and zone safety ranges.
- **[Polestar](https://github.com/fitzforge/polestar)** (Fitz, `GPL-3.0-or-later`) — Capital city walking trails (via Shortest Path Forever).
- **[InFlight](https://github.com/LudiusMaximus/InFlight)** (TotalPackage, Deranjata, LudiusMaximus, `MIT`) — Measured Classic flight durations (via Shortest Path Forever).
- **[OpenMap](https://github.com/openmap-world/openmap)** (OpenMap contributors, `MIT`) — WoW: Forever 1.60.1 native client `FileDataID` overlay & dungeon floor tile indices and journal boss coordinates.
- **[Forever Loot Sparkles](https://www.curseforge.com/wow/addons/forever-loot-sparkles)** (Ashtar Senior, `GPL-3.0-or-later`) — Inspiration for persistent Quest Loot Sparkles CVar handling.
- **[CMaNGOS](https://github.com/cmangos/classic-db)** (`GPL-3.0` / `GPL-2.0-or-later`) — Transport periods & portal reference data (via Shortest Path Forever).
- **Blizzard Entertainment** — World of Warcraft game client assets, `FileDataID` map textures, and tables.

## License

QuestPad is licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**.  
See [LICENSE](LICENSE) and [CREDITS.md](CREDITS.md) for full license texts and detailed third-party notices.
