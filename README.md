# QuestPad (Gamepad Questing & GPS Companion)

**QuestPad** is a controller-first questing, multimodal GPS navigation, and Classic dungeon atlas addon built for **World of Warcraft: Forever (Interface 16001)**.

## Key Features

- **Multimodal Turn-by-Turn GPS Navigation (`Safe` vs. `Fast` Modes)**
  - Routes along real Azeroth paved roads, city streets, Flight Masters (Gryphons / Wind Riders), Boats, Zeppelins, the Deeprun Tram, and Portals.
  - **Safest / Common-Sense Mode**: Sticks to paved roads, avoids zones higher than your character's level, avoids opposite-faction towns/guards, and prefers safe transit.
  - **Shortest / Fastest Mode**: Minimizes raw travel time across roads and transit.
  - Draws a glowing GPS route line directly on your **Minimap** (clipped cleanly inside the circular rim) and **World Map**, with live turn-by-turn directions on your **Compass**.
  - Automatically syncs your character's unlocked Flight Masters whenever you visit a Flight Master.
- **Classic Dungeon Atlas with Bosses, Quest Markers & Hints**
  - All 21 Classic dungeons and raids using Blizzard's native floor maps.
  - Highlights bosses tied to your active quests, displays live 3D boss previews on hover, shows tactical fight hints, and lists missing exterior `!` dungeon pickups with 1-tap Compass pinning.
- **Transparent World Map Fog Reveal**
  - Reveals unexplored zone terrain through a configurable translucent mist veil (`25%`–`100%`) while keeping explored areas crisp and bright.
- **Gamepad-First UI (PlayStation & Xbox Support, Zero Combat Taint)**
  - Full D-Pad / bumper / face-button navigation across the Quest Tracker, Party Quests box, QuestPad Hub, and Dungeon Atlas — secured with `SecureHandlerStateTemplate` combat auto-release so it never blocks Loot All or action bars in combat.
  - 3D rotating mob/NPC preview cards, kill XP & fight win-odds estimates, underground cave & dungeon/PvP badges, quest loot sparkles, and smart quest-item helper.

## Slash Commands

| Command | Action |
|---|---|
| `/qpad` (or `/qp`) | Toggle QuestPad Hub |
| `/qpad gps [safe\|fast\|on\|off]` | Toggle GPS routing or switch between Safest and Fastest mode |
| `/qpad dungeon [name]` | Open Dungeon Map Atlas (e.g., `/qpad dungeon stockade`, `/qpad dungeon bfd`) |
| `/qpad fog [25-100]` | Toggle transparent World Map fog or set visibility percentage |
| `/qpad ps` / `/qpad xbox` | Switch controller button icon style |
| `/qpad sparkles` | Toggle quest loot sparkles |
| `/qpad unpin` | Clear pinned waypoint and return to auto-closest objective |
| `/qpad reset` | Reset HUD window positions |

## Installation

1. Copy the **`QuestPad`** folder into your WoW AddOns directory:
   `World of Warcraft\_forever_\Interface\AddOns\QuestPad`
2. *(Strongly Recommended)* Install and enable **[QuestieDB](https://github.com/Questie/QuestieDB)** (or **[Questie](https://github.com/Questie/Questie)**) for exact mob/object spawn dots, drop rates, patrol paths, and available `!` quest pickups. QuestPad queries `LibQuestieDB-1.0` at runtime and does not bundle any QuestieDB files.

## Credits & Acknowledgments

QuestPad builds upon and integrates cleanly with the work of the WoW Classic / WoW: Forever open-source addon community:

- **[Questie & QuestieDB](https://github.com/Questie/Questie)** (Questie Team) — Optional runtime quest database (`LibQuestieDB-1.0`, never bundled).
- **[Shortest Path Forever](https://github.com/cjber/shortest-path-forever)** (Cillian Berragan / `cjber`, `GPL-3.0-or-later`) — Azeroth road texture graph, flight master network, boat/zeppelin schedules, portals, and zone safety ranges.
- **[Polestar](https://github.com/fitzforge/polestar)** (Fitz, `GPL-3.0-or-later`) — Capital city walking trails (via Shortest Path Forever).
- **[InFlight](https://github.com/LudiusMaximus/InFlight)** (TotalPackage, Deranjata, LudiusMaximus, `MIT`) — Measured Classic flight durations (via Shortest Path Forever).
- **[OpenMap](https://github.com/openmap-world/openmap)** (OpenMap contributors, `MIT`) — WoW: Forever 1.60.1 native client `FileDataID` overlay & dungeon floor tile indices and journal boss coordinates.
- **[Forever Loot Sparkles](https://www.curseforge.com/wow/addons/forever-loot-sparkles)** (Ashtar Senior, `GPL-3.0-or-later`) — Inspiration for persistent Quest Loot Sparkles CVar handling.
- **[CMaNGOS](https://github.com/cmangos/classic-db)** (`GPL-3.0` / `GPL-2.0-or-later`) — Transport periods & portal reference data (via Shortest Path Forever).
- **Blizzard Entertainment** — World of Warcraft game client assets, `FileDataID` map textures, and tables.

## License

QuestPad is licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**.
See [LICENSE](LICENSE) and [CREDITS.md](CREDITS.md) for full license texts and detailed third-party notices.
