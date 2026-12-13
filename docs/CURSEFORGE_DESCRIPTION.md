# CurseForge Page Setup Kit — QuestPad v1.1.0

Use the settings and Markdown below in your **CurseForge Author Dashboard → QuestPad → Edit Project**:

---

## 1. Project Metadata & Visual Uploads

- **Project Avatar / Logo:** Upload `docs/showcase/questpad_logo_400.png` (`400x400` PNG)
- **Gallery Image #1 (Hero Slide):** Upload `docs/showcase/01_hero_banner.png` (`1600x900` PNG) — set Title: `Explore Azeroth in Satellite Detail + Real GPS`
- **One-Line Summary (shows in search results & CurseForge App):**
  ```text
  Satellite Terrain Maps, Turn-by-Turn Azeroth GPS, Auto-Pilot Zone Tours, 34-Dungeon Loot Atlas & 1-Tap Quick Find — Controller-First & Mouse/Keyboard Ready for WoW: Forever.
  ```
- **Categories:**
  - Primary: `Quests & Leveling`
  - Secondary: `Map & Minimap`, `Interface Enhancements`

---

## 2. Copy-Paste CurseForge Description (Markdown)

> Copy everything below the line and paste straight into CurseForge's **Description** box (Markdown mode).

---

![QuestPad — Satellite Maps, Real Azeroth GPS, Auto-Pilot Tours, 34 Dungeon Loot Maps & 1-Tap Quick Find](https://raw.githubusercontent.com/PhatGlitch/QuestPad/main/docs/showcase/01_hero_banner.png)

> **World of Warcraft: Forever (`1.60.1` / Interface `16001`)**  
> **Controller-First (PlayStation & Xbox) • Seamless Mouse & Keyboard • Zero Combat Taint • 100% Free & Open Source (`GPL-3.0`)**

**QuestPad** turns Classic questing into a modern open-world RPG experience — combining **Native Satellite Terrain Maps**, **Real Turn-by-Turn Azeroth GPS**, **Auto-Pilot Multi-Quest Zone Tours**, a **34-Instance Classic & Forever Dungeon Loot Atlas**, **1-Tap Quick Find**, and **Party Quest Routing** in one fast, zero-taint addon.

Play from the couch with a **DualSense / Xbox controller** or on **Mouse & Keyboard** — QuestPad detects your active input automatically and adapts every glyph, tooltip, and menu in real time.

---

### Quick Install
1. Click **Install** in the CurseForge App *(automatically installs the required standalone **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** database — full Questie is NOT required)*.
2. Log in to **WoW: Forever** and **talk to any Flight Master once per continent** so QuestPad syncs your character's exact unlocked flight paths.

---

### Satellite Terrain Maps (World, Continent & Zone)
- **High-Detail Native Satellite Terrain (ON by default):** Renders WoW: Forever's crisp satellite terrain directly beneath your GPS ribbons, quest pins, and markers.
- **Coastline-Masked World & Continent Views:** 100% opaque continents framed by glowing turquoise coastal shallows and original hand-painted Maelstrom ocean art — zero grey boxes or grid lines.
- **549 Classic & Forever Sub-Zone Labels + Live Coords:** Shows sub-zone names, capital districts, flight hubs, and live `You / Map` coordinates (tracks both mouse cursor and controller crosshair).
- **1-Tap Controls:** Press **`L1`** (or click the **Terrain** pill) to toggle, **`L2 + L1`** (or Right-Click) to cycle opacity (`100% / 85% / 65%`), with automatic interior fallback for **Ironforge** and **Undercity**.
- **Transparent Unexplored Fog:** See roads and terrain through a clean translucent mist veil (`40%` default, adjustable `25%–100%`).

---

### Real Turn-by-Turn Azeroth GPS (`Safe` vs. `Fast`)
- **15,760+ Road Nodes & 36,770+ Edges:** Routes along real paved roads, wall-free capital city streets, **Gryphons / Wind Riders**, **Boats**, **Zeppelins**, the **Deeprun Tram**, and **World Portals** on Minimap, Zone, Continent, and World maps.
- **Live ETA & Cost Comparison:** Hover the Compass to compare **Active ETA & Flight Cost** vs. **Walk-Only (Free)** vs. **Hearthstone / Mage / Druid / Shaman Shortcuts** (level, reagent & cooldown verified).
- **IRL-GPS Danger Zone Stripes:** High-level zones and hostile enemy towns automatically draw diagonal **Amber (Caution)** or **Crimson (High Danger / Skull)** hazard stripes with live Compass warnings.
- **Glowing Flight Master Ring:** Syncs your exact unlocked flight paths and pulses a **`GPS: Fly Here (ETA)`** ring on the exact Flight Map node to click.
- **Quest-Aware Routing:** Multi-area camp branches, cave/dungeon/PvP color fades, automatic **Escort Quest paths**, curated parkour guides (including the 6-step **Cozy Sleeping Bag** chain), and custom GPS pins anywhere (**`R1`** on controller / **`Ctrl+Click`** on mouse).

---

### Auto-Pilot Multi-Quest Zone Tour
- Click **`Tour`** on the Tracker (or press **`L2`** in Tracker Focus / `/qpad tour`) to compute an optimal **2-opt TSP loop** across all active quests in your zone.
- Draws a **numbered World Map loop (`1 → 2 → 3 → …`)**, supports solo & party-shared quests, auto-advances on completion, and queues newly ready turn-ins automatically.

---

### All 34 Classic & WoW: Forever Dungeons + Live Upgrade Loot
- Full multi-floor maps for **all 25 Classic instances + all 9 WoW: Forever dungeons** (*The Hall of Thanes*, *Ruins of Lordaeron*, *Excavation Site: Wetlands*, *City of Dalaran*, *The Drowned City*, *Krol'dok Stronghold*, *Alcaz Prison*, *Blackmaw Hold*, and *The Shaper's Terrace*).
- **Boss Loot Sidebar + Live Upgrade Badges:** Flip to **Boss Loot** (`Triangle` / `Y` on controller) to inspect every boss drop table with **`+UP`** (live equipped upgrade) and **`TANK+`** badges plus full comparison tooltips.
- **Standalone Window & Combat-Safe Compact Overlay:** Open anytime separate from the World Map (`L1 + R1 + R3` or `R3` on Map/Hub) with live opacity control (`25%–100%`).

---

### 1-Tap Quick Find & Optional World Map POI Layers
- **Zero-Typing Controller Service Finder:** 9 instant 1-tap presets (**Repair**, **Innkeeper**, **Class Trainer**, **Prof. Trainer**, **Bank**, **Auction House**, **Flight Master**, **Mailbox**, **Zone Rares**) plus universal NPC/Quest/Dungeon search with 3D previews and 1-click GPS routing.
- **Optional World Map Layers (OFF by default):** Toggle **Zone Rares**, **Town Services**, and **Herbs / Ore Veins / Chests** right in Settings.

---

### Party Quests, 3D Previews & Zero-Taint Polish
- **Party Quests HUD & Hub Tab:** Pin any teammate's quest for full GPS routing (even quests you don't have!).
- **Zero Combat Taint:** Every gamepad capture & override binding uses Blizzard's `SecureHandlerStateTemplate` to auto-release the instant combat begins.
- **Built-In QoL:** 3D rotating Mob/NPC Previews, Kill XP & Fight Win Odds, persistent **Quest Loot Sparkles**, combat-safe **Quest Item Helper**, **Auto-Accept / Auto-Turn-In** (hold `Shift` to pause), **Smart Reward Picker**, and mouse-draggable Blizzard windows.

---

### Quick Controls

| Action | PlayStation | Xbox | Mouse & Keyboard |
|---|---|---|---|
| **Open QuestPad Hub** | `Triangle` *(in Tracker Focus)* | `Y` *(in Tracker Focus)* | Minimap Icon / `/qpad` |
| **Focus Quest Tracker** | `L1 + R1 + D-Up` | `LB + RB + D-Up` | Click `Pad` pill |
| **Focus Party Quests** | `L1 + R1 + Cross` | `LB + RB + A` | Click Party box |
| **Toggle Satellite Terrain** *(Map)* | `L1` *(Opacity: `L2 + L1`)* | `LB` *(Opacity: `LT + LB`)* | `Terrain` pill *(Right-Click: Opacity)* |
| **Drop / Clear Custom Pin** *(Map)* | `R1` | `RB` | `Ctrl + Click` / `Alt + Click` |
| **Toggle Dungeon Atlas** | `L1 + R1 + R3` *(or `R3` on Map/Hub)* | `LB + RB + RS` *(or `RS` on Map/Hub)* | `Dungeon Map` pill / `/qpad dmap` |
| **Auto-Pilot Tour / Next Stop** | `L2` / `R2` *(in Tracker Focus)* | `LT` / `RT` *(in Tracker Focus)* | `Tour` pill / `/qpad tour` |

---

### Popular Slash Commands
- `/qpad` — Open QuestPad Hub
- `/qpad terrain [35-100]` — Toggle Satellite Terrain Map or set opacity
- `/qpad tour` — Toggle Auto-Pilot Zone Tour
- `/qpad find [name]` — Open Quick Find & search NPCs, Quests, or Dungeons
- `/qpad repair` / `inn` / `trainer` / `bank` / `ah` / `mail` / `rares` — Instant GPS to nearest service
- `/qpad dungeon [name]` — Open the 34-Instance Dungeon Atlas
- `/qpad gps [safe|fast|flights]` — Switch GPS mode or inspect synced Flight Masters
- `/qpad way <x> <y> [label]` — Drop a custom GPS pin (`/qpad way clear` to remove)
- `/qpad ps` / `/qpad xbox` — Switch controller icons
- `/qpad status` — Print live addon diagnostics

---

### Coexistence, Source & License
- **Coexists cleanly** with **Questie** and **HumanTankEasyMode** (automatically highlights tank gear quest rewards & dungeon loot upgrades when loaded).
- **100% Free & Open Source (`GPL-3.0-or-later`):** Full source code, issue tracker, and third-party credits at **[GitHub — PhatGlitch/QuestPad](https://github.com/PhatGlitch/QuestPad)**.
