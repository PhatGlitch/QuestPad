--------------------------------------------------------------------------------
-- QuestPad Classic + WoW: Forever (16001) Dungeon & Raid Map Atlas
-- Native client 4x3 floor tile FileDataIDs & journal boss coordinates derived from
-- OpenMap (https://github.com/openmap-world/openmap, MIT License, (c) 2026 OpenMap
-- contributors). Underlying map artwork belongs to Blizzard Entertainment, Inc.
-- Stockade classic boss coordinates, curated quest POIs, tactical hints, and live
-- QuestieDB quest matcher written for QuestPad (GPL-3.0-or-later; see CREDITS.md).
--------------------------------------------------------------------------------
local _, ns = ...

local DungeonData = {}
ns.DungeonData = DungeonData

--------------------------------------------------------------------------------
-- Classic + WoW: Forever (16001) Dungeon & Raid Map Atlas
-- Uses Blizzard's native 4x3 floor map tile FileDataIDs already in the client,
-- paired with verified boss coordinates, NPC IDs (for live 3D PreviewCard &
-- automatic QuestieDB drop matching), curated quest objects, and tactical hints.
--------------------------------------------------------------------------------
local DUNGEONS = {
    {
        id = 389, name = "Ragefire Chasm", short = "RFC", minLv = 13, maxLv = 18,
        zone = "Orgrimmar", areaIds = { 2437 },
        entrance = { uiMapId = 1454, x = 52.8, y = 49.0 },
        summary = "Cleft of Shadow, Orgrimmar. Linear lava cavern — clear left for Taragaman, then circle around to Jergosh and Bazzalan.",
        floors = {
            { name = "Ragefire Chasm", tiles = { 449736, 449740, 449741, 449742, 449743, 449744, 449745, 449746, 449747, 449737, 449738, 449739 } },
        },
        bosses = {
            { name = "Oggleflint", npcId = 11517, level = 16, floor = 1, x = 0.56, y = 0.36, hint = "Side alcove on the left near the start. Watch for patrolling Troggs." },
            { name = "Taragaman the Hungerer", npcId = 11520, level = 16, floor = 1, x = 0.42, y = 0.62, hint = "Central lava island. Tank with your back to a rock so Uppercut doesn't knock you into lava!" },
            { name = "Jergosh the Invoker", npcId = 11518, level = 16, floor = 1, x = 0.62, y = 0.77, hint = "Lower cultist camp. Interrupt or kill nearby Searing Blade casters first." },
            { name = "Bazzalan", npcId = 11519, level = 16, floor = 1, x = 0.51, y = 0.87, hint = "Final satyr boss past Jergosh. Hits hard with Sinister Strike and Poison." },
        },
        pois = {
            { name = "Maur Grimtotem's Corpse", kind = "OBJECT", floor = 1, x = 0.55, y = 0.40, keywords = { "maur", "satchel", "grimtotem" }, hint = "Loot Maur's Satchel near Oggleflint's alcove." },
        },
    },
    {
        id = 3065, name = "The Hall of Thanes", short = "HoT", minLv = 13, maxLv = 20,
        zone = "Ironforge", areaIds = { 16919 },
        entrance = { uiMapId = 1455, x = 27.6, y = 47.8 },
        summary = "Old Ironforge beneath the High Seat (take the spiderweb passage left of King Magni). Clear Faldrim's room before pulling, kill Magmatus's summoner first, and clear Durgen's vault before his Fear!",
        floors = {
            {
                name = "The Hall of Thanes",
                -- Native WoW: Forever (1.60.1) WMOMinimapTexture FileDataIDs (WMOID 20708, sorted by elevation)
                pieces = {
                    { 8113282, 0.2145, 0.0080, 0.1142, 0.1713, true },
                    { 8113286, 0.2145, 0.1793, 0.1142, 0.1713, true },
                    { 8113292, 0.2145, 0.3506, 0.1142, 0.1713, true },
                    { 8113297, 0.2145, 0.5220, 0.1142, 0.1713, true },
                    { 8113303, 0.2145, 0.6933, 0.1142, 0.1713, true },
                    { 8113309, 0.3287, 0.0080, 0.1142, 0.1713, true },
                    { 8113314, 0.3287, 0.1793, 0.1142, 0.1713, true },
                    { 8113321, 0.3287, 0.3506, 0.1142, 0.1713, true },
                    { 8113327, 0.3287, 0.5220, 0.1142, 0.1713, true },
                    { 8113333, 0.3287, 0.6933, 0.1142, 0.1713, true },
                    { 8113340, 0.4429, 0.0080, 0.1142, 0.1713, true },
                    { 8113346, 0.4429, 0.1793, 0.1142, 0.1713, true },
                    { 8113353, 0.4429, 0.3506, 0.1142, 0.1713, true },
                    { 8113359, 0.4429, 0.5220, 0.1142, 0.1713, true },
                    { 8113364, 0.4429, 0.6933, 0.1142, 0.1713, true },
                    { 8113370, 0.5571, 0.0080, 0.1142, 0.1713, true },
                    { 8113376, 0.5571, 0.1793, 0.1142, 0.1713, true },
                    { 8113380, 0.5571, 0.3506, 0.1142, 0.1713, true },
                    { 8113384, 0.5571, 0.5220, 0.1142, 0.1713, true },
                    { 8113390, 0.5571, 0.6933, 0.1142, 0.1713, true },
                    { 8113397, 0.6713, 0.0080, 0.1142, 0.1713, true },
                    { 8113403, 0.6713, 0.1793, 0.1142, 0.1713, true },
                    { 8113409, 0.6713, 0.3506, 0.1142, 0.1713, true },
                    { 8113414, 0.6713, 0.5220, 0.1142, 0.1713, true },
                    { 8113419, 0.6713, 0.6933, 0.1142, 0.1713, true },
                    { 8113448, 0.5425, 0.5378, 0.1142, 0.1713, true },
                    { 8113455, 0.5425, 0.7091, 0.1142, 0.1713, true },
                    { 8113430, 0.4762, 0.5898, 0.1142, 0.0857, true },
                    { 8113229, 0.5154, 0.6992, 0.1142, 0.1713, true },
                    { 8113241, 0.2591, 0.6991, 0.1142, 0.1713, true },
                    { 8113442, 0.3880, 0.8428, 0.0571, 0.0214, true },
                    { 8113436, 0.4534, 0.8428, 0.0571, 0.0214, true },
                    { 8113219, 0.3583, 0.7049, 0.0286, 0.1713, true },
                    { 8113251, 0.3844, 0.7186, 0.0286, 0.0214, true },
                    { 8113247, 0.3844, 0.7926, 0.0286, 0.0214, true },
                    { 8113207, 0.4727, 0.7926, 0.0286, 0.0214, true },
                    { 8113263, 0.4893, 0.7048, 0.0286, 0.1713, true },
                    { 8113223, 0.4727, 0.7186, 0.0286, 0.0214, true },
                    { 8113235, 0.3659, 0.8177, 0.0286, 0.0428, true },
                    { 8113257, 0.4857, 0.8177, 0.0286, 0.0428, true },
                    { 8113269, 0.3992, 0.5831, 0.1142, 0.1713, true },
                    { 8113201, 0.4082, 0.8207, 0.1142, 0.1713, true },
                    { 8113275, 0.3981, 0.3056, 0.1142, 0.1713, true },
                    { 8113213, 0.3991, 0.7019, 0.1142, 0.1713, true },
                    { 8113424, 0.4244, 0.4140, 0.0286, 0.0857, true },
                },
            },
        },
        bosses = {
            { name = "Faldrim Anvilmar", npcId = 261306, level = 15, floor = 1, x = 0.31, y = 0.76, hint = "Royal Crypts (west wing). Clear patrolling ghosts first; interrupt Mind Blast and decurse Anvilmar's Curse (-20% speed)." },
            { name = "Magmatus", npcId = 261316, level = 15, floor = 1, x = 0.57, y = 0.75, hint = "Magma chamber (east wing). Focus down the Dark Iron Summoner first to stop extra fire elementals, then tank Magmatus against a wall." },
            { name = "Plunder", npcId = 261311, level = 15, floor = 1, x = 0.59, y = 0.61, hint = "East digging halls. Heavy golem with Knock Away — tank with your back to a wall and cleave adds." },
            { name = "Durgen Dirgehammer", npcId = 261319, level = 16, floor = 1, x = 0.44, y = 0.36, hint = "Final boss in the northern reliquary vaults! Clear the entire room BEFORE pulling so his Fear doesn't scatter players into trash. Drops Durgen Dirgehammer's Head ([Old Ironforge Incursion])." },
        },
        pois = {
            { name = "Ghostly Attendant (Quest)", kind = "QUEST", npcId = 265002, floor = 1, x = 0.44, y = 0.77, keywords = { "grudge", "ghostly", "attendant", "anvilmar" }, hint = "Inside the entrance chamber — offers [An Ancient Grudge] to defeat Faldrim Anvilmar." },
            { name = "Dwarven Heirlooms & Crypt Spirits", kind = "OBJECT", floor = 1, x = 0.44, y = 0.64, keywords = { "heirloom", "apparition", "tormented", "restless", "treaty" }, hint = "Collect Dwarven Heirlooms from alcoves and vaults throughout the dungeon ([Important Heirlooms] from Thom Filch in Ironforge)." },
        },
    },
    {
        id = 2999, name = "Ruins of Lordaeron", short = "RoL", minLv = 15, maxLv = 22,
        zone = "Undercity", areaIds = { 16611 },
        entrance = { uiMapId = 1458, x = 72.5, y = 11.4 },
        summary = "WoW: Forever dungeon beneath the Ruins of Lordaeron & Undercity courtyard. Clear Witherfang for [The New Plague] and push deeper to Rath'mael and the Baron.",
        floors = {
            {
                name = "Ruins of Lordaeron",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (3x3 grid centered on 3:2 canvas)
                pieces = {
                    { 7255712, 0.1667, 0.0000, 0.2222, 0.3333 },
                    { 7255718, 0.3889, 0.0000, 0.2222, 0.3333 },
                    { 7255724, 0.6111, 0.0000, 0.2222, 0.3333 },
                    { 7255730, 0.1667, 0.3333, 0.2222, 0.3333 },
                    { 7255736, 0.3889, 0.3333, 0.2222, 0.3333 },
                    { 7255742, 0.6111, 0.3333, 0.2222, 0.3333 },
                    { 7255748, 0.1667, 0.6667, 0.2222, 0.3333 },
                    { 7255754, 0.3889, 0.6667, 0.2222, 0.3333 },
                    { 7255760, 0.6111, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Witherfang", npcId = 250483, level = 18, floor = 1, x = 0.42, y = 0.42, hint = "Drops Highly Toxic Strain for [The New Plague]." },
            { name = "The Abandoned", npcId = 250631, level = 19, floor = 1, x = 0.56, y = 0.44, hint = "Watch for nearby undead patrols in the courtyard." },
            { name = "Rath'mael", npcId = 250657, level = 20, floor = 1, x = 0.50, y = 0.58, hint = "Target for [The Wrath of Rath'mael]. Interrupt shadow casts." },
            { name = "Lordaeron Captain", npcId = 255699, level = 20, floor = 1, x = 0.38, y = 0.56, hint = "Armored guard captain — clear surrounding soldiers first." },
            { name = "Viktor the Vile", npcId = 256035, level = 21, floor = 1, x = 0.60, y = 0.58, hint = "Plague alchemist boss; dispel/avoid poison pools." },
            { name = "Bjork", npcId = 256097, level = 21, floor = 1, x = 0.50, y = 0.72, hint = "Heavy bruiser encounter inside the lower halls." },
        },
        pois = {
            { name = "Intact Limbs & Lordaeron Relics", kind = "OBJECT", floor = 1, x = 0.50, y = 0.48, keywords = { "limb", "baron", "crest", "insignia", "heartweaver" }, hint = "Undead throughout the ruins drop Intact Limbs ([Light's Justice]) and Bloodied Insignias." },
        },
    },
    {
        id = 36, name = "The Deadmines", short = "DM", minLv = 17, maxLv = 26,
        zone = "Westfall", areaIds = { 1581 },
        entrance = { uiMapId = 1436, x = 42.5, y = 71.7 },
        summary = "Moonbrook mines in Westfall. Don't forget to grab Defias Gunpowder from the Goblin Foundry before the locked blast door!",
        floors = {
            { name = "The Deadmines", tiles = { 449591, 449595, 449596, 449597, 449598, 449599, 449600, 449601, 449602, 449592, 449593, 449594 } },
            { name = "Ironclad Cove", tiles = { 449603, 449607, 449608, 449609, 449610, 449611, 449612, 449613, 449614, 449604, 449605, 449606 } },
        },
        bosses = {
            { name = "Rhahk'Zor", npcId = 644, level = 19, floor = 1, x = 0.365, y = 0.612, hint = "First ogre boss. Clear his two Defias Watchmen first; opens the first mine gate." },
            { name = "Sneed", npcId = 643, level = 20, floor = 1, x = 0.502, y = 0.868, hint = "Lumber Mill. Kill Sneed's Shredder first, then Sneed pops out on foot." },
            { name = "Gilnid", npcId = 1763, level = 20, floor = 2, x = 0.125, y = 0.759, hint = "Goblin Foundry. Clear patrols around the forge before pulling." },
            { name = "Mr. Smite", npcId = 646, level = 20, floor = 2, x = 0.552, y = 0.254, hint = "On the docks ramp. Stuns the entire party at 66% and 33% HP to swap weapons!" },
            { name = "Captain Greenskin", npcId = 647, level = 21, floor = 2, x = 0.608, y = 0.375, hint = "Lower ship deck. Pull his adds back down the ramp carefully." },
            { name = "Edwin VanCleef", npcId = 639, level = 21, floor = 2, x = 0.608, y = 0.449, hint = "Top of the ship. Spawns 2 stealth guards at 50% HP — keep AOE/Taunt ready! Drops Unsent Letter (bonus quest!)." },
            { name = "Cookie", npcId = 645, level = 20, floor = 2, x = 0.676, y = 0.402, hint = "Optional murloc cook on the far side of the ship deck. Interrupt his heals." },
        },
        pois = {
            { name = "Defias Gunpowder & Cannon", kind = "OBJECT", floor = 2, x = 0.25, y = 0.66, keywords = { "gunpowder", "cannon" }, hint = "Loot Defias Gunpowder near the foundry, then click the cannon to blow open the Ironclad Cove door." },
            { name = "Miner Johnson (Rare)", kind = "BOSS", npcId = 3586, floor = 1, x = 0.42, y = 0.74, keywords = { "johnson" }, hint = "Rare spawn in the Mast Room side passage." },
        },
    },
    {
        id = 43, name = "Wailing Caverns", short = "WC", minLv = 17, maxLv = 24,
        zone = "The Barrens", areaIds = { 718 },
        entrance = { uiMapId = 1413, x = 46.0, y = 36.4 },
        summary = "Kill all 4 Fanglords (Anacondra, Cobrahn, Pythas, Serpentis), then return to the Disciple of Naralex at the entrance to start the escort for Mutanus!",
        floors = {
            { name = "Wailing Caverns", tiles = { 448454, 448458, 448459, 448460, 448461, 448462, 448463, 448464, 448465, 448455, 448456, 448457 } },
        },
        bosses = {
            { name = "Lady Anacondra", npcId = 3671, level = 20, floor = 1, x = 0.306, y = 0.430, hint = "Fanglord 1/4. Patrols the upper ledges on the west/left side. Interrupt Druid's Slumber & Healing Touch." },
            { name = "Lord Cobrahn", npcId = 3669, level = 20, floor = 1, x = 0.167, y = 0.568, hint = "Fanglord 2/4. West cavern alcove. Turns into a serpent at low HP; interrupt Lightning Bolt." },
            { name = "Kresh", npcId = 3653, level = 20, floor = 1, x = 0.385, y = 0.361, hint = "Optional neutral turtle patrolling the lower water trench." },
            { name = "Lord Pythas", npcId = 3670, level = 22, floor = 1, x = 0.191, y = 0.396, hint = "Fanglord 3/4. Northwest cavern. Watch for Healing Touch and Thunderclap." },
            { name = "Skum", npcId = 3674, level = 21, floor = 1, x = 0.623, y = 0.744, hint = "Optional thunder lizard on the southeastern path toward Serpentis." },
            { name = "Lord Serpentis", npcId = 3673, level = 22, floor = 1, x = 0.616, y = 0.539, hint = "Fanglord 4/4. Top of the eastern cliff — jump the small gap on the ledge to reach him!" },
            { name = "Verdan the Everliving", npcId = 5775, level = 24, floor = 1, x = 0.555, y = 0.465, hint = "Giant treant right behind Serpentis. Hits VERY hard — keep tank topped off! Jump down into the pool behind him to shortcut back." },
            { name = "Mutanus the Devourer", npcId = 3654, level = 22, floor = 1, x = 0.346, y = 0.137, hint = "Spawned by escorting the Disciple of Naralex from the entrance after all 4 Fanglords die. Drops Glowing Shard (bonus quest!)." },
        },
        pois = {
            { name = "Disciple of Naralex (Escort)", kind = "QUEST", npcId = 3678, floor = 1, x = 0.46, y = 0.52, keywords = { "naralex", "mutanus", "fang" }, hint = "Talk to him at the entrance AFTER killing all 4 Fanglords to summon Mutanus." },
            { name = "Serpentbloom & Deviate Hides", kind = "OBJECT", floor = 1, x = 0.41, y = 0.45, keywords = { "serpentbloom", "deviate", "hide" }, hint = "Green Serpentbloom plants grow along cavern walls both outside and inside WC." },
        },
    },
    {
        id = 33, name = "Shadowfang Keep", short = "SFK", minLv = 22, maxLv = 30,
        zone = "Silverpine Forest", areaIds = { 209 },
        entrance = { uiMapId = 1421, x = 44.8, y = 67.8 },
        summary = "Free your faction's prisoner after Rethilgore to open the Courtyard door, then climb the keep towers to Archmage Arugal.",
        floors = {
            { name = "The Courtyard", tiles = { 448226, 448230, 448231, 448232, 448233, 448234, 448235, 448236, 448237, 448227, 448228, 448229 } },
            { name = "Dining Hall", tiles = { 448238, 448242, 448243, 448244, 448245, 448246, 448247, 448248, 448249, 448239, 448240, 448241 } },
            { name = "The Vacant Den", tiles = { 448250, 448254, 448255, 448256, 448257, 448258, 448259, 448260, 448261, 448251, 448252, 448253 } },
            { name = "Lower Observatory", tiles = { 448262, 448266, 448267, 448268, 448269, 448270, 448271, 448272, 448273, 448263, 448264, 448265 } },
            { name = "Upper Observatory", tiles = { 448274, 448278, 448279, 448280, 448281, 448282, 448283, 448284, 448285, 448275, 448276, 448277 } },
            { name = "Arugal's Sanctum", tiles = { 448286, 448290, 448291, 448292, 448293, 448294, 448295, 448296, 448297, 448287, 448288, 448289 } },
            { name = "The Wall Walk", tiles = { 448298, 448302, 448303, 448304, 448305, 448306, 448307, 448308, 448309, 448299, 448300, 448301 } },
        },
        bosses = {
            { name = "Rethilgore", npcId = 3914, level = 20, floor = 1, x = 0.68, y = 0.78, hint = "Cell keeper near entrance. Kill him and talk to the prisoner in the cage to unlock the Courtyard door." },
            { name = "Razorclaw the Butcher", npcId = 3886, level = 22, floor = 1, x = 0.42, y = 0.52, hint = "Inside the kitchen hall off the courtyard." },
            { name = "Baron Silverlaine", npcId = 3887, level = 24, floor = 2, x = 0.304, y = 0.774, hint = "Dining Hall tower. Applies Veil of Shadow (-75% healing); decurse if possible." },
            { name = "Commander Springvale", npcId = 4278, level = 24, floor = 1, x = 0.280, y = 0.597, hint = "Chapel off the courtyard. Clear his skeletal adds and interrupt Holy Light." },
            { name = "Odo the Blindwatcher", npcId = 4279, level = 24, floor = 3, x = 0.48, y = 0.45, hint = "Upper hallway past the banquet hall. Enrages at low HP." },
            { name = "Fenrus the Devourer", npcId = 4274, level = 25, floor = 4, x = 0.52, y = 0.54, hint = "Lower Observatory. Triggers 4 Voidwalker spawns when killed." },
            { name = "Wolf Master Nandos", npcId = 3927, level = 25, floor = 5, x = 0.46, y = 0.48, hint = "Upper Observatory. Clear the worgen room before pulling him." },
            { name = "Archmage Arugal", npcId = 4275, level = 26, floor = 6, x = 0.52, y = 0.45, hint = "Final boss! Teleports to balconies and mind-controls a party member into a Worgen (sheep/fear/kite them, don't kill them!)." },
        },
        pois = {
            { name = "Book of Ur", kind = "OBJECT", floor = 5, x = 0.58, y = 0.52, keywords = { "book of ur", "ur" }, hint = "Glowing tome on a bookshelf inside Fenrus/Nandos's room." },
            { name = "Deathstalker Adamant (Prisoner)", kind = "QUEST", npcId = 3849, floor = 1, x = 0.70, y = 0.75, keywords = { "adamant", "arugal", "prisoner" }, hint = "Talk to the freed prisoner right after Rethilgore to open the locked door." },
        },
    },
    {
        id = 48, name = "Blackfathom Deeps", short = "BFD", minLv = 24, maxLv = 32,
        zone = "Ashenvale", areaIds = { 719 },
        entrance = { uiMapId = 1440, x = 14.5, y = 14.0 },
        summary = "Zoram Strand, northwest Ashenvale. TIP: At Twilight Lord Kelris, light the 4 braziers ONE at a time — lighting all 4 at once spawns 4 waves together!",
        floors = {
            { name = "The Pool of Ask'Ar", tiles = { 447578, 447582, 447583, 447584, 447585, 447586, 447587, 447588, 447589, 447579, 447580, 447581 } },
            { name = "Moonshrine Sanctum", tiles = { 447590, 447594, 447595, 447596, 447597, 447598, 447599, 447600, 447601, 447591, 447592, 447593 } },
            { name = "The Forgotten Pool", tiles = { 447602, 447606, 447607, 447608, 447609, 447610, 447611, 447612, 447613, 447603, 447604, 447605 } },
        },
        bosses = {
            { name = "Ghamoo-ra", npcId = 4887, level = 25, floor = 1, x = 0.333, y = 0.607, hint = "Giant neutral turtle in the first flooded room. Pull her out of the water onto the dry ledge." },
            { name = "Lady Sarevess", npcId = 4831, level = 25, floor = 1, x = 0.112, y = 0.390, hint = "West naga ledge. Clear her two guards first; watch for Forked Lightning and Slow." },
            { name = "Gelihast", npcId = 6243, level = 25, floor = 1, x = 0.543, y = 0.564, hint = "Murloc shrine boss. Clear the murlocs around his room first — watch for fleeing murlocs!" },
            { name = "Old Serra'kis", npcId = 4830, level = 26, floor = 3, x = 0.587, y = 0.309, hint = "Giant thresher patrolling underwater in the Forgotten Pool. Fight near the steps so casters stay in range." },
            { name = "Twilight Lord Kelris", npcId = 4832, level = 27, floor = 2, x = 0.524, y = 0.808, hint = "Interrupt Mind Blast & Sleep! After killing him, click the 4 braziers ONE AT A TIME to open Aku'mai's door safely." },
            { name = "Aku'mai", npcId = 4829, level = 28, floor = 2, x = 0.855, y = 0.864, hint = "Final 3-headed hydra. Face him away from the party for Poison Cloud; cleanses/interrupts help hugely." },
        },
        pois = {
            { name = "Lorgalis Manuscript (Underwater Chest)", kind = "OBJECT", floor = 1, x = 0.42, y = 0.47, keywords = { "lorgalis", "manuscript", "knowledge" }, hint = "Underwater chest in the shrine pool north of Ghamoo-ra — swim down near the pillars!" },
            { name = "Fathom Core (Underwater Orb)", kind = "OBJECT", floor = 3, x = 0.55, y = 0.38, keywords = { "fathom core", "baron aquanis", "aquanis" }, hint = "Glowing blue orb underwater in the Forgotten Pool. Clicking it summons Baron Aquanis (Lv 25 Elemental)!" },
            { name = "Morridune / Argent Guard Thaelrid", kind = "QUEST", npcId = 4787, floor = 1, x = 0.48, y = 0.55, keywords = { "thaelrid", "search for thaelrid", "villainy" }, hint = "NPC near the entrance/shrine pool for [In Search of Thaelrid] / [Blackfathom Villainy]." },
        },
    },
    {
        id = 34, name = "The Stockade", short = "Stocks", minLv = 24, maxLv = 32,
        zone = "Stormwind City", areaIds = { 717 },
        entrance = { uiMapId = 1453, x = 49.0, y = 66.8 },
        summary = "Stormwind Mage/Canal border. Three wings (West, Center, East) — Defias prisoners flee at low HP, so pull mobs back into the main hall before killing!",
        floors = {
            { name = "Stormwind Stockade", tiles = { 455959, 455963, 455964, 455965, 455966, 455967, 455968, 455969, 455970, 455960, 455961, 455962 } },
        },
        bosses = {
            { name = "Targorr the Dread", npcId = 1696, level = 24, floor = 1, x = 0.29, y = 0.61, hint = "West wing, first left-side cell hall. Drops Head of Targorr ([What Comes Around...])." },
            { name = "Kam Deepfury", npcId = 1666, level = 27, floor = 1, x = 0.21, y = 0.38, hint = "Far end of the West wing. Clear his guard room carefully; drops Head of Deepfury ([The Fury Runs Deep])." },
            { name = "Hamhock", npcId = 1717, level = 28, floor = 1, x = 0.49, y = 0.34, hint = "Center-north corridor cell. Hits hard with Chain Lightning — pull out of the cell to avoid runners." },
            { name = "Dextren Ward", npcId = 1663, level = 26, floor = 1, x = 0.72, y = 0.56, hint = "East wing, south-side cell. Casts Intimidating Shout (AoE Fear) — clear nearby cells first! Drops Hand of Dextren Ward ([Crime and Punishment])." },
            { name = "Bazil Thredd", npcId = 1716, level = 29, floor = 1, x = 0.79, y = 0.33, hint = "Far end of the East wing. Final boss — drops Bazil Thredd's Head ([The Stockade Riots])." },
            { name = "Bruegal Ironknuckle (Rare)", npcId = 1720, level = 26, floor = 1, x = 0.64, y = 0.45, hint = "Rare dark iron dwarf patrolling the East wing hallway." },
        },
        pois = {
            { name = "Defias Prisoners (Red Wool Bandanas)", kind = "OBJECT", floor = 1, x = 0.49, y = 0.58, keywords = { "bandana", "wool", "color of blood", "quell", "uprising", "prisoner", "convict", "insurgent" }, hint = "All Defias mobs throughout the Stockade count for [Quell The Uprising] and drop Red Wool Bandanas for [The Color of Blood]." },
        },
    },
    {
        id = 2998, name = "Excavation Site: Wetlands", short = "ESW", minLv = 26, maxLv = 33,
        zone = "Wetlands", areaIds = { 16732 },
        entrance = { uiMapId = 1437, x = 47.8, y = 56.2 },
        summary = "WoW: Forever outdoor dungeon in central Wetlands (Whelgar's Excavation Site). Clear Dragonmaw raiders and raptors for [Highland Hides], [Changing Tastes], and [Horrors in the Highland].",
        floors = {
            {
                name = "Excavation Site: Wetlands",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (core 3x3 grid)
                pieces = {
                    { 7287260, 0.1667, 0.0000, 0.2222, 0.3333 },
                    { 7287262, 0.3889, 0.0000, 0.2222, 0.3333 },
                    { 7287264, 0.6111, 0.0000, 0.2222, 0.3333 },
                    { 7287266, 0.1667, 0.3333, 0.2222, 0.3333 },
                    { 7287268, 0.3889, 0.3333, 0.2222, 0.3333 },
                    { 7287270, 0.6111, 0.3333, 0.2222, 0.3333 },
                    { 7287272, 0.1667, 0.6667, 0.2222, 0.3333 },
                    { 7287274, 0.3889, 0.6667, 0.2222, 0.3333 },
                    { 7287276, 0.6111, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Saltspine", npcId = 260322, level = 28, floor = 1, x = 0.42, y = 0.42, hint = "Waterways/fen predator inside the excavation site." },
            { name = "Shadetooth", npcId = 260325, level = 29, floor = 1, x = 0.56, y = 0.44, hint = "Alpha raptor boss — watch for nearby Thicket Raptor packs." },
            { name = "Highland Horror", npcId = 260808, level = 30, floor = 1, x = 0.46, y = 0.58, hint = "Bog monster boss — drops the Root Core for [Horrors in the Highland]." },
            { name = "Relic Guardian", npcId = 260326, level = 31, floor = 1, x = 0.54, y = 0.68, hint = "Final titan construct guarding the inner dig site. Drops the Titan Relic quest starter!" },
        },
        pois = {
            { name = "Thicket Raptors & Dragonmaw Camp", kind = "OBJECT", floor = 1, x = 0.50, y = 0.50, keywords = { "raptor", "hide", "meat", "dragonmaw", "relic", "daewyn", "ardin" }, hint = "Thicket Raptors drop Hides ([Highland Hides]) and Meat ([Changing Tastes]). Search for Daewyn Songblade & Ardin Grassman inside!" },
        },
    },
    {
        id = 2959, name = "City of Dalaran", short = "Dal", minLv = 28, maxLv = 35,
        zone = "Alterac Mountains", areaIds = { 16544 },
        entrance = { uiMapId = 1416, x = 8.5, y = 59.3 },
        summary = "WoW: Forever dungeon inside the arcane ruins of Dalaran (western Alterac Mountains). Clear arcane constructs and undead remnants up to Atrexis the Grave Knight.",
        floors = {
            {
                name = "City of Dalaran",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (core 3x3 grid)
                pieces = {
                    { 6982326, 0.1667, 0.0000, 0.2222, 0.3333 },
                    { 6982322, 0.3889, 0.0000, 0.2222, 0.3333 },
                    { 6982391, 0.6111, 0.0000, 0.2222, 0.3333 },
                    { 6982332, 0.1667, 0.3333, 0.2222, 0.3333 },
                    { 6982328, 0.3889, 0.3333, 0.2222, 0.3333 },
                    { 6982395, 0.6111, 0.3333, 0.2222, 0.3333 },
                    { 6982439, 0.1667, 0.6667, 0.2222, 0.3333 },
                    { 6982441, 0.3889, 0.6667, 0.2222, 0.3333 },
                    { 6982489, 0.6111, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Arcane Anomaly", npcId = 245999, level = 30, floor = 1, x = 0.42, y = 0.40, hint = "Arcane elemental patrolling the outer plaza — interrupt arcane bolts." },
            { name = "Fel Ancient", npcId = 246003, level = 31, floor = 1, x = 0.58, y = 0.40, hint = "Corrupted treant; drops Fel Infused Blossom for [A Green Sample]." },
            { name = "Mana Devourer", npcId = 246008, level = 31, floor = 1, x = 0.44, y = 0.54, hint = "Drains mana — healers watch positioning and dispel." },
            { name = "Unstable Sentinel", npcId = 246017, level = 32, floor = 1, x = 0.56, y = 0.54, hint = "Arcane guardian; drops Cracked Sentry Cores ([Source of Power])." },
            { name = "Shade of the Archmage", npcId = 246020, level = 33, floor = 1, x = 0.48, y = 0.64, hint = "Interrupt heavy spell casts inside the spire courtyard." },
            { name = "Atrexis the Grave Knight", npcId = 247126, level = 34, floor = 1, x = 0.54, y = 0.74, hint = "Final boss — target for [The Grave Knight]." },
        },
        pois = {
            { name = "Arcane Mote & Founding of Dalaran", kind = "OBJECT", floor = 1, x = 0.50, y = 0.48, keywords = { "mote", "disruption", "founding", "remnant", "sentry", "blossom" }, hint = "Check the central plaza and library for the Arcane Mote ([Heart of Disruption]) and [Opportunistic Education]." },
        },
    },
    {
        id = 90, name = "Gnomeregan", short = "Gnomer", minLv = 29, maxLv = 38,
        zone = "Dun Morogh", areaIds = { 721 },
        entrance = { uiMapId = 1426, x = 24.0, y = 39.8 },
        summary = "Watch out for Dark Iron Mines & alarm bots — kill Walking Bombs/Alarm-a-bots instantly so they don't pull the whole floor! Dismiss hunter/warlock pets before jumping down!",
        floors = {
            { name = "The Hall of Gears", tiles = { 449580, 449584, 449585, 449586, 449587, 449588, 449589, 449590, 449627, 449581, 449582, 449583 } },
            { name = "The Dormitory", tiles = { 449628, 449632, 449633, 449634, 449635, 449636, 449637, 449638, 449639, 449629, 449630, 449631 } },
            { name = "Launch Bay", tiles = { 449640, 449644, 449645, 449646, 449647, 449648, 449649, 449650, 449651, 449641, 449642, 449643 } },
            { name = "Tinkers' Court", tiles = { 449652, 449656, 449657, 449658, 449659, 449660, 449661, 449662, 449663, 449653, 449654, 449655 } },
        },
        bosses = {
            { name = "Grubbis", npcId = 7361, level = 32, floor = 1, x = 0.779, y = 0.670, hint = "Triggered by talking to Blastmaster Emi Shortfuse in the Clean Zone tunnel." },
            { name = "Viscous Fallout", npcId = 7079, level = 30, floor = 2, x = 0.760, y = 0.465, hint = "Irradiated ooze patrolling the toxic pool floor." },
            { name = "Electrocutioner 6000", npcId = 6235, level = 32, floor = 2, x = 0.243, y = 0.684, hint = "Spread out for Chain Lightning. Drops the Workshop Key (back door shortcut!)." },
            { name = "Crowd Pummeler 9-60", npcId = 6229, level = 32, floor = 3, x = 0.432, y = 0.883, hint = "Optional boss in the Launch Bay. Tank with back to wall to avoid knockback." },
            { name = "Mekgineer Thermaplugg", npcId = 7800, level = 34, floor = 4, x = 0.312, y = 0.303, hint = "Final boss! Assign 1 player to click the glowing buttons on the pillars to shut off Walking Bomb dispensers." },
        },
        pois = {
            { name = "Matrix Punchograph 3005-B/C/D", kind = "OBJECT", floor = 2, x = 0.45, y = 0.55, keywords = { "punchograph", "data", "yellow", "blue", "red" }, hint = "Upgrade your Punch Card sequentially: White -> Yellow (outside) -> Blue (Dormitory) -> Red (Launch Bay) -> Prismatic (Tinkers' Court)." },
            { name = "Kernobee (Escort)", kind = "QUEST", npcId = 7850, floor = 2, x = 0.64, y = 0.62, keywords = { "kernobee", "grand betrayal" }, hint = "Crouching gnome near the back door corridor for [A Fine Mess]." },
        },
    },
    {
        id = 47, name = "Razorfen Kraul", short = "RFK", minLv = 29, maxLv = 38,
        zone = "The Barrens", areaIds = { 491 },
        entrance = { uiMapId = 1413, x = 42.2, y = 89.6 },
        summary = "Southern Barrens. Clear Aggem & Jargba to the east, save Willix the Importer near the center, then loop west to Charlga Razorflank.",
        floors = {
            { name = "Razorfen Kraul", tiles = { 448106, 448110, 448111, 448112, 448113, 448114, 448115, 448116, 448117, 448107, 448108, 448109 } },
        },
        bosses = {
            { name = "Roogug", npcId = 6168, level = 28, floor = 1, x = 0.427, y = 0.563, hint = "Mid-dungeon quilboar caster past the first bridge." },
            { name = "Aggem Thorncurse", npcId = 4424, level = 30, floor = 1, x = 0.802, y = 0.516, hint = "East branch. Summons spirit boars; focus Aggem down." },
            { name = "Death Speaker Jargba", npcId = 4428, level = 30, floor = 1, x = 0.873, y = 0.422, hint = "Far east cavern. Mind Controls a party member — sheep/CC them until it breaks!" },
            { name = "Overlord Ramtusk", npcId = 4420, level = 32, floor = 1, x = 0.571, y = 0.305, hint = "North ridge. Clear his two bodyguards first." },
            { name = "Agathelos the Raging", npcId = 4422, level = 33, floor = 1, x = 0.081, y = 0.689, hint = "Giant armored boar in the far west pit. Heavy melee damage + knockback." },
            { name = "Charlga Razorflank", npcId = 4421, level = 33, floor = 1, x = 0.217, y = 0.314, hint = "Final boss! Clear all patrols around her mound before pulling. Drops Heart of Razorflank." },
        },
        pois = {
            { name = "Willix the Importer (Escort)", kind = "QUEST", npcId = 4508, floor = 1, x = 0.50, y = 0.48, keywords = { "willix", "importer" }, hint = "Escort quest NPC near the central briar cages. Clear the path back toward the entrance first!" },
            { name = "Blueleaf Tubers", kind = "OBJECT", floor = 1, x = 0.35, y = 0.65, keywords = { "blueleaf", "tuber", "snufflenose" }, hint = "Use the Snufflenose Command Stick in the lower tunnels to dig up Blueleaf Tubers." },
        },
    },
    {
        id = 189, name = "Scarlet Monastery", short = "SM", minLv = 26, maxLv = 45,
        zone = "Tirisfal Glades", areaIds = { 796 },
        entrance = { uiMapId = 1420, x = 84.8, y = 33.4 },
        summary = "Four separate wings! Loot The Scarlet Key from Doan's Strongbox in Library to unlock Armory and Cathedral.",
        floors = {
            { name = "Graveyard", tiles = { 449760, 449764, 449765, 449766, 449767, 449768, 449769, 449770, 449771, 449761, 449762, 449763 } },
            { name = "Library", tiles = { 449772, 449776, 449777, 449778, 449779, 449780, 449781, 449782, 449783, 449773, 449774, 449775 } },
            { name = "Armory", tiles = { 449784, 449788, 449789, 449790, 449791, 449792, 449793, 449794, 449795, 449785, 449786, 449787 } },
            { name = "Cathedral", tiles = { 449796, 449800, 449801, 449802, 449803, 449804, 449805, 449806, 449807, 449797, 449798, 449799 } },
        },
        bosses = {
            { name = "Interrogator Vishas", npcId = 3983, level = 32, floor = 1, x = 0.34, y = 0.56, hint = "Graveyard wing. Torture chamber right before the graveyard courtyard." },
            { name = "Bloodmage Thalnos", npcId = 4543, level = 34, floor = 1, x = 0.66, y = 0.25, hint = "Graveyard final boss inside the crypt." },
            { name = "Houndmaster Loksey", npcId = 3974, level = 34, floor = 2, x = 0.54, y = 0.56, hint = "Library wing. Clear the kennel hounds before pulling Loksey." },
            { name = "Arcanist Doan", npcId = 6487, level = 37, floor = 2, x = 0.72, y = 0.28, hint = "Library final boss! Run behind a pillar/doorway when he yells 'Burn in righteous fire!' (huge AoE Detonation). Loot The Scarlet Key from his chest!" },
            { name = "Herod", npcId = 3975, level = 40, floor = 3, x = 0.50, y = 0.22, hint = "Armory final boss! Back away during 'Blades of Light!' (Whirlwind). Kill Scarlet Trainees that rush in after he dies." },
            { name = "High Inquisitor Fairbanks", npcId = 4542, level = 40, floor = 4, x = 0.44, y = 0.22, hint = "Hidden room behind the torch-lever wall on the right side of the Cathedral!" },
            { name = "Scarlet Commander Mograine", npcId = 3976, level = 42, floor = 4, x = 0.50, y = 0.20, hint = "Cathedral Phase 1! Pulling Mograine aggros any living mobs in the nave — clear the room first!" },
            { name = "High Inquisitor Whitemane", npcId = 3977, level = 42, floor = 4, x = 0.50, y = 0.14, hint = "Cathedral Phase 2! Runs out after Mograine falls, casts Deep Sleep, and resurrects Mograine. Interrupt her heals!" },
        },
        pois = {
            { name = "Vorrel Sengutz (Prisoner)", kind = "QUEST", npcId = 3981, floor = 1, x = 0.31, y = 0.62, keywords = { "vorrel", "revenge", "ring" }, hint = "In the torture cell near Vishas — gives [Vorrel's Revenge]." },
            { name = "Doan's Strongbox (Scarlet Key)", kind = "OBJECT", floor = 2, x = 0.76, y = 0.25, keywords = { "scarlet key", "mythology", "compendium", "codex" }, hint = "Chest behind Arcanist Doan containing The Scarlet Key (opens Armory & Cathedral)!" },
        },
    },
    {
        id = 2970, name = "The Drowned City", short = "TDC", minLv = 35, maxLv = 42,
        zone = "Stranglethorn Vale", areaIds = { 16550 },
        entrance = { uiMapId = 1434, x = 21.3, y = 27.8 },
        summary = "WoW: Forever sunken naga & pirate dungeon off northwest Stranglethorn Vale. Clear Brinescale forces through the flooded plazas up to Captain Dreadrise and Min'loth the Serpent.",
        floors = {
            {
                name = "The Drowned City",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (4x3 core grid)
                pieces = {
                    { 7557511, 0.0556, 0.0000, 0.2222, 0.3333 },
                    { 7557513, 0.2778, 0.0000, 0.2222, 0.3333 },
                    { 7557515, 0.5000, 0.0000, 0.2222, 0.3333 },
                    { 7557583, 0.7222, 0.0000, 0.2222, 0.3333 },
                    { 7557517, 0.0556, 0.3333, 0.2222, 0.3333 },
                    { 7557519, 0.2778, 0.3333, 0.2222, 0.3333 },
                    { 7557521, 0.5000, 0.3333, 0.2222, 0.3333 },
                    { 7557587, 0.7222, 0.3333, 0.2222, 0.3333 },
                    { 7557523, 0.0556, 0.6667, 0.2222, 0.3333 },
                    { 7557525, 0.2778, 0.6667, 0.2222, 0.3333 },
                    { 7557527, 0.5000, 0.6667, 0.2222, 0.3333 },
                    { 7557591, 0.7222, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Zul'Alai", npcId = 258905, level = 38, floor = 1, x = 0.34, y = 0.36, hint = "Watch for troll/naga caster adds around the sunken terrace." },
            { name = "Var'Taka", npcId = 258924, level = 39, floor = 1, x = 0.52, y = 0.34, hint = "Clear surrounding Brinescale guards before pulling." },
            { name = "Captain Dreadrise", npcId = 260042, level = 40, floor = 1, x = 0.66, y = 0.48, hint = "Undead pirate captain — cleave adds and watch for heavy melee bursts." },
            { name = "Primeval Elemental", npcId = 263886, level = 40, floor = 1, x = 0.38, y = 0.60, hint = "Water/tidal elemental boss in the flooded basin." },
            { name = "Min'loth the Serpent", npcId = 260243, level = 42, floor = 1, x = 0.54, y = 0.70, hint = "Final serpent boss — face away from party for breath/cleave mechanics." },
        },
        pois = {
            { name = "Brinescale Ruins & Relics", kind = "OBJECT", floor = 1, x = 0.48, y = 0.50, keywords = { "brinescale", "drowned", "water", "serpent" }, hint = "Check flooded courtyards for quest drops and Brinescale forces." },
        },
    },
    {
        id = 3039, name = "Krol'dok Stronghold", short = "KDS", minLv = 40, maxLv = 47,
        zone = "Riverglades", areaIds = { 16842 },
        entrance = { uiMapId = 2548, x = 37.5, y = 37.3 },
        summary = "WoW: Forever ogre & Twilight's Hammer fortress in Riverglades. Fight through Slavecrusher Grox, Twilight Commander Zarmok, and Nar'gurk to Overseer Mugg.",
        floors = {
            {
                name = "Krol'dok Stronghold",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (full 4x3 grid)
                pieces = {
                    { 7540085, 0.0556, 0.0000, 0.2222, 0.3333 },
                    { 7540087, 0.2778, 0.0000, 0.2222, 0.3333 },
                    { 7540089, 0.5000, 0.0000, 0.2222, 0.3333 },
                    { 7540091, 0.7222, 0.0000, 0.2222, 0.3333 },
                    { 7540093, 0.0556, 0.3333, 0.2222, 0.3333 },
                    { 7540095, 0.2778, 0.3333, 0.2222, 0.3333 },
                    { 7540097, 0.5000, 0.3333, 0.2222, 0.3333 },
                    { 7540099, 0.7222, 0.3333, 0.2222, 0.3333 },
                    { 7540101, 0.0556, 0.6667, 0.2222, 0.3333 },
                    { 7540103, 0.2778, 0.6667, 0.2222, 0.3333 },
                    { 7540105, 0.5000, 0.6667, 0.2222, 0.3333 },
                    { 7540107, 0.7222, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Slavecrusher Grox", npcId = 258966, level = 43, floor = 1, x = 0.36, y = 0.38, hint = "Heavy ogre bruiser — tank away from party for cleaves and knockbacks." },
            { name = "Twilight Commander Zarmok", npcId = 258972, level = 44, floor = 1, x = 0.56, y = 0.38, hint = "Twilight's Hammer leader — interrupt dark casts and clear cultist adds." },
            { name = "Handler Ashka", npcId = 0, level = 44, floor = 1, x = 0.42, y = 0.54, hint = "Beast handler boss — focus down summoned pets quickly." },
            { name = "Nar'gurk", npcId = 258964, level = 45, floor = 1, x = 0.60, y = 0.58, hint = "Stronghold warlord — watch for enrage bursts." },
            { name = "Overseer Mugg", npcId = 0, level = 46, floor = 1, x = 0.50, y = 0.72, hint = "Final boss! Drops the Eye of Mugg ([Eye of Mugg])." },
        },
        pois = {
            { name = "Tome of Twilight & Stronghold Vault", kind = "OBJECT", floor = 1, x = 0.48, y = 0.48, keywords = { "twilight", "mugg", "krol'dok", "tome" }, hint = "Watch for the Tome of Twilight and Twilight's Hammer forces throughout the stronghold." },
        },
    },
    {
        id = 129, name = "Razorfen Downs", short = "RFD", minLv = 37, maxLv = 46,
        zone = "The Barrens", areaIds = { 722 },
        entrance = { uiMapId = 1413, x = 49.0, y = 94.0 },
        summary = "Across the road from RFK in southern Barrens. Bring disease/poison removal for Amnennar and Mordresh's undead hordes!",
        floors = {
            { name = "Razorfen Downs", tiles = { 448094, 448098, 448099, 448100, 448101, 448102, 448103, 448104, 448105, 448095, 448096, 448097 } },
        },
        bosses = {
            { name = "Tuten'kash", npcId = 7355, level = 40, floor = 1, x = 0.594, y = 0.340, hint = "Hit the Gong in the spider room 3 times to summon waves, then Tuten'kash." },
            { name = "Mordresh Fire Eye", npcId = 7357, level = 39, floor = 1, x = 0.861, y = 0.467, hint = "Bone mound with dozens of non-elite skeletons — pull skeletons in packs before engaging Mordresh." },
            { name = "Glutton", npcId = 8567, level = 40, floor = 1, x = 0.343, y = 0.668, hint = "Giant abomination patrolling the lower trench." },
            { name = "Amnennar the Coldbringer", npcId = 7358, level = 41, floor = 1, x = 0.445, y = 0.605, hint = "Final lich boss. Summons Frost Spectres at 50% HP — keep tanking Amnennar while DPS burns adds." },
        },
        pois = {
            { name = "Belnistrasz (Escort Idol)", kind = "QUEST", npcId = 8516, floor = 1, x = 0.65, y = 0.55, keywords = { "belni", "extinguishing", "idol" }, hint = "Caged blood elf in the eastern chamber — escort & defend him while he extinguishes the Idol!" },
        },
    },
    {
        id = 70, name = "Uldaman", short = "Ulda", minLv = 41, maxLv = 51,
        zone = "Badlands", areaIds = { 1337 },
        entrance = { uiMapId = 1418, x = 42.8, y = 13.4 },
        summary = "Northern Badlands. Huge level jump from entrance (Lv 38) to Archaedas (Lv 47)! Grab the Staff of Prehistoria pieces to awaken Ironaya.",
        floors = {
            { name = "Hall of the Keepers", tiles = { 448430, 448434, 448435, 448436, 448437, 448438, 448439, 448440, 448441, 448431, 448432, 448433 } },
            { name = "Khaz'Goroth's Seat", tiles = { 448442, 448446, 448447, 448448, 448449, 448450, 448451, 448452, 448453, 448443, 448444, 448445 } },
        },
        bosses = {
            { name = "Revelosh", npcId = 6910, level = 40, floor = 1, x = 0.534, y = 0.725, hint = "Drops Shaft of Tsol (combine with Medallion to summon Ironaya)." },
            { name = "The Lost Dwarves", npcId = 6906, level = 40, floor = 1, x = 0.585, y = 0.920, hint = "Horde-hostile trio (Baelog, Eric, Olaf) near the front entrance." },
            { name = "Ironaya", npcId = 7228, level = 40, floor = 1, x = 0.373, y = 0.740, hint = "Use the Staff of Prehistoria on the Map Chamber pedestal to open her vault." },
            { name = "Obsidian Sentinel", npcId = 7023, level = 42, floor = 1, x = 0.289, y = 0.597, hint = "Splits into small adds as he takes damage." },
            { name = "Ancient Stone Keeper", npcId = 7206, level = 44, floor = 1, x = 0.475, y = 0.441, hint = "Clear all 4 small stone guardians in the room first before he activates." },
            { name = "Galgann Firehammer", npcId = 7291, level = 45, floor = 1, x = 0.268, y = 0.328, hint = "Dark Iron dwarf in the western mine tunnel." },
            { name = "Grimlok", npcId = 4854, level = 45, floor = 1, x = 0.220, y = 0.256, hint = "Trogg chieftain with a basilisk pet; interrupt Chain Bolt." },
            { name = "Archaedas", npcId = 2748, level = 47, floor = 2, x = 0.553, y = 0.504, hint = "Final boss! 3 party members must click the Altar together. Awakes waves of stone adds at 66% & 33% HP — stay together!" },
        },
        pois = {
            { name = "Discs of Norgannon", kind = "QUEST", floor = 2, x = 0.55, y = 0.36, keywords = { "norgannon", "disc", "platinum" }, hint = "In the vault behind Archaedas — click the Platinum Discs to complete the lore chain!" },
            { name = "Annora (Master Enchanter)", kind = "QUEST", npcId = 11073, floor = 1, x = 0.42, y = 0.58, keywords = { "annora", "enchant" }, hint = "Spawns in the scorpion cavern once all scorpions there are cleared." },
        },
    },
    {
        id = 209, name = "Zul'Farrak", short = "ZF", minLv = 44, maxLv = 54,
        zone = "Tanaris", areaIds = { 1176 },
        entrance = { uiMapId = 1446, x = 38.7, y = 20.0 },
        summary = "Northwest Tanaris. You can mount inside! Defend the pyramid stairs event, then use the Mallet of Zul'Farrak at the pool to summon Gahz'rilla.",
        floors = {
            { name = "Zul'Farrak", tiles = { 449820, 449824, 449825, 449826, 449827, 449828, 449829, 449830, 449831, 449821, 449822, 449823 } },
        },
        bosses = {
            { name = "Antu'sul", npcId = 8127, level = 48, floor = 1, x = 0.646, y = 0.277, hint = "Basilisk cave in the northeast. Interrupt his Healing Wave and focus totems." },
            { name = "Theka the Martyr", npcId = 7272, level = 46, floor = 1, x = 0.531, y = 0.262, hint = "Becomes immune to physical damage at 30% HP — casters finish him off!" },
            { name = "Witch Doctor Zum'rah", npcId = 7271, level = 46, floor = 1, x = 0.443, y = 0.176, hint = "Graveyard boss. Kill Healing Wards and AoE the risen zombies." },
            { name = "Hydromancer Velratha", npcId = 7795, level = 46, floor = 1, x = 0.336, y = 0.448, hint = "Poolside caster. Drops the Sacred Mallet / Tiara of the Deep quest item." },
            { name = "Gahz'rilla", npcId = 7273, level = 46, floor = 1, x = 0.281, y = 0.383, hint = "Summoned by banging the Gong with the Mallet of Zul'Farrak! Massive knockback — fight near the water edge." },
            { name = "Chief Ukorz Sandscalp", npcId = 7267, level = 48, floor = 1, x = 0.422, y = 0.330, hint = "Final boss behind the blast gate opened after the Pyramid event." },
        },
        pois = {
            { name = "Pyramid Stairs & Captives Event", kind = "OBJECT", floor = 1, x = 0.34, y = 0.22, keywords = { "pyramid", "bly", "weegli", "divino", "nekru" }, hint = "Free the prisoners at the top of the pyramid, survive the troll waves, and let Weegli blow open Ukorz's gate!" },
        },
    },
    {
        id = 349, name = "Maraudon", short = "Mara", minLv = 46, maxLv = 55,
        zone = "Desolace", areaIds = { 2100 },
        entrance = { uiMapId = 1443, x = 29.0, y = 62.5 },
        summary = "Two color wings (Purple & Orange) merge at Celebras! Complete [Legends of Maraudon] to craft the Scepter of Celebras and port straight to Princess!",
        floors = {
            { name = "Caverns of Maraudon", tiles = { 449676, 449680, 449681, 449682, 449683, 449684, 449685, 449686, 449687, 449677, 449678, 449679 } },
            { name = "Zaetar's Grave", tiles = { 449688, 449692, 449693, 449694, 449695, 449696, 449697, 449698, 449699, 449689, 449690, 449691 } },
        },
        bosses = {
            { name = "Noxxion", npcId = 13282, level = 48, floor = 1, x = 0.362, y = 0.098, hint = "Orange wing. Splits into 5 Noxxion's Spawns — AoE them fast." },
            { name = "Razorlash", npcId = 12258, level = 48, floor = 1, x = 0.167, y = 0.344, hint = "Orange wing giant lasher. Drops Celebrian Rod (part 1 of Scepter)." },
            { name = "Lord Vyletongue", npcId = 12236, level = 47, floor = 1, x = 0.378, y = 0.705, hint = "Purple wing satyr. Drops Celebrian Diamond (part 2 of Scepter)." },
            { name = "Celebras the Cursed", npcId = 12225, level = 49, floor = 2, x = 0.246, y = 0.143, hint = "After killing him, talk to Redeemed Celebras to forge the Scepter of Celebras!" },
            { name = "Tinkerer Gizlock", npcId = 13601, level = 50, floor = 1, x = 0.510, y = 0.531, hint = "Goblin on the waterfall bridge. Watch for Bomb AoE." },
            { name = "Landslide", npcId = 12203, level = 50, floor = 2, x = 0.409, y = 0.488, hint = "Giant stone elemental. Stuns tank and drops threat — DPS watch aggro!" },
            { name = "Rotgrip", npcId = 13596, level = 50, floor = 2, x = 0.414, y = 0.818, hint = "Underwater crocolisk below the falls." },
            { name = "Princess Theradras", npcId = 12201, level = 51, floor = 2, x = 0.258, y = 0.789, hint = "Final boss! Dust Field knocks everyone back and resets aggro — ranged stay at max distance, melee dodge Repulsive Gaze." },
        },
        pois = {},
    },
    {
        id = 2994, name = "Alcaz Prison", short = "AP", minLv = 48, maxLv = 55,
        zone = "Dustwallow Marsh", areaIds = { 16620 },
        entrance = { uiMapId = 1445, x = 75.3, y = 14.1 },
        summary = "WoW: Forever island fortress dungeon on Alcaz Island (northeast Dustwallow Marsh). Clear naga, jailers, and Overseer Wrex up to Blazeroar.",
        floors = {
            {
                name = "Alcaz Prison",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataID
                pieces = {
                    { 7250238, 0.1667, 0.0000, 0.6667, 1.0000 },
                },
            },
        },
        bosses = {
            { name = "Overseer Wrex", npcId = 255391, level = 51, floor = 1, x = 0.42, y = 0.38, hint = "Prison warden overseeing the outer cellblocks." },
            { name = "Tidemistress Ca'zass", npcId = 255997, level = 52, floor = 1, x = 0.58, y = 0.40, hint = "Naga caster boss — interrupt Frost/Lightning casts." },
            { name = "Katerina the Cleaner", npcId = 257016, level = 52, floor = 1, x = 0.40, y = 0.56, hint = "Deadly assassin encounter — keep heals ready on target swaps." },
            { name = "The Questioner", npcId = 256236, level = 53, floor = 1, x = 0.58, y = 0.58, hint = "Interrogation chamber boss — dispel debuffs and watch for fear/CC." },
            { name = "Blazeroar", npcId = 255702, level = 54, floor = 1, x = 0.50, y = 0.72, hint = "Final fiery beast boss — face away from party for fire breath!" },
        },
        pois = {
            { name = "Prison Cellblocks & Captives", kind = "OBJECT", floor = 1, x = 0.50, y = 0.48, keywords = { "prison", "captive", "orc", "secret", "alcaz" }, hint = "Check the prison cells for captives and quest items ([The Secret Prison] / [No Orc Left Behind])." },
        },
    },
    {
        id = 109, name = "Sunken Temple", short = "ST", minLv = 50, maxLv = 56,
        zone = "Swamp of Sorrows", areaIds = { 1477 },
        entrance = { uiMapId = 1435, x = 70.0, y = 54.0 },
        summary = "Kill the 6 Troll Mini-Bosses on the upper ring to break Jammal'an's barrier. Click the 6 basement Statues in order (South -> North -> SW -> SE -> NW -> NE) to summon Atal'alarion!",
        floors = {
            { name = "Temple of Atal'Hakkar", tiles = { 452514, 452518, 452519, 452520, 452521, 452522, 452523, 452524, 452525, 452515, 452516, 452517 } },
        },
        bosses = {
            { name = "Avatar of Hakkar", npcId = 8443, level = 52, floor = 1, x = 0.243, y = 0.459, hint = "West wing summoning event (requires Egg of Hakkar from Yeh'kinya's quest)." },
            { name = "Jammal'an the Prophet", npcId = 5710, level = 54, floor = 1, x = 0.761, y = 0.459, hint = "East wing (barrier drops after killing the 6 ring trolls). Kill Ogom first and destroy Healing Wards!" },
            { name = "Shade of Eranikus", npcId = 5709, level = 55, floor = 1, x = 0.671, y = 0.877, hint = "Final green dragon! Clear ALL green dragonkin in the room first or they all aggro on pull. Sleeps the tank — bring an off-tank!" },
        },
        pois = {
            { name = "Essence Font (Turn-in)", kind = "QUEST", floor = 1, x = 0.67, y = 0.80, keywords = { "essence", "eranikus", "chained" }, hint = "Turn in Chained Essence of Eranikus at the Essence Font right behind Eranikus." },
        },
    },
    {
        id = 230, name = "Blackrock Depths", short = "BRD", minLv = 52, maxLv = 60,
        zone = "Blackrock Mountain", areaIds = { 1584 },
        entrance = { uiMapId = 1428, x = 35.0, y = 84.5 },
        summary = "Massive endgame city! Get the Shadowforge Key (talk to Franclorn Forgewright while dead in BRM) and the Molten Core attunement fragment near the MC portal.",
        floors = {
            { name = "Detention Block", tiles = { 447638, 447642, 447643, 447644, 447645, 447646, 447647, 447648, 447649, 447639, 447640, 447641 } },
            { name = "Shadowforge City", tiles = { 447650, 447654, 447655, 447656, 447657, 447658, 447659, 447660, 447661, 447651, 447652, 447653 } },
        },
        bosses = {
            { name = "High Interrogator Gerstahn", npcId = 9018, level = 52, floor = 1, x = 0.474, y = 0.922, hint = "Prison wing. Drops Prison Cell Key (needed for Marshal Windsor & Kharan Mighthammer)." },
            { name = "Lord Roccor", npcId = 9025, level = 51, floor = 1, x = 0.556, y = 0.670, hint = "Patrols near the Ring of Law hallway." },
            { name = "Houndmaster Grebmar", npcId = 9319, level = 52, floor = 1, x = 0.535, y = 0.574, hint = "Clear the hound kennels first." },
            { name = "Ring of Law", npcId = 9027, level = 52, floor = 1, x = 0.498, y = 0.646, hint = "Arena gauntlet — survive waves then defeat a random gladiator boss!" },
            { name = "Bael'Gar", npcId = 9016, level = 56, floor = 1, x = 0.251, y = 0.535, hint = "Giant molten giant on the western Highway." },
            { name = "Lord Incendius", npcId = 9017, level = 56, floor = 1, x = 0.564, y = 0.312, hint = "Black Anvil boss. Watch for knockback into the lava!" },
            { name = "Fineous Darkvire", npcId = 9056, level = 54, floor = 1, x = 0.635, y = 0.211, hint = "Drops Ironfel for the Shadowforge Key quest." },
            { name = "Pyromancer Loregrain", npcId = 9024, level = 52, floor = 2, x = 0.549, y = 0.949, hint = "Shrine of Thaurissan. Kill his Molten Totems." },
            { name = "Warder Stilgiss", npcId = 9041, level = 56, floor = 2, x = 0.603, y = 0.660, hint = "Guards the Vault — opens Dark Coffer relics." },
            { name = "General Angerforge", npcId = 9033, level = 57, floor = 2, x = 0.363, y = 0.824, hint = "Summons waves of reserve guards at 40% HP — AoE/tank ready!" },
            { name = "Golem Lord Argelmach", npcId = 8983, level = 58, floor = 2, x = 0.365, y = 0.652, hint = "Clear the golem workshop before pulling him." },
            { name = "Hurley Blackbreath", npcId = 9537, level = 55, floor = 2, x = 0.506, y = 0.705, hint = "Grim Guzzler tavern. Smash the kegs to summon him." },
            { name = "Plugger Spazzring", npcId = 9499, level = 55, floor = 2, x = 0.477, y = 0.657, hint = "Grim Guzzler bartender. Killing/stealing his ale triggers the bar brawl!" },
            { name = "Phalanx", npcId = 9502, level = 56, floor = 2, x = 0.458, y = 0.565, hint = "Guards the Grim Guzzler exit door." },
            { name = "Ambassador Flamelash", npcId = 9156, level = 57, floor = 2, x = 0.538, y = 0.486, hint = "Kill the small Burning Spirits before they reach him and buff his damage." },
            { name = "The Seven", npcId = 9039, level = 57, floor = 2, x = 0.538, y = 0.248, hint = "Talk to Doom'rel to start the 7-ghost gauntlet. Loot the Chest of the Seven after!" },
            { name = "Magmus", npcId = 9938, level = 57, floor = 2, x = 0.796, y = 0.119, hint = "Guards the Throne Room. Dodge the wall flame statues!" },
            { name = "Emperor Dagran Thaurissan", npcId = 9019, level = 59, floor = 2, x = 0.910, y = 0.119, hint = "Final boss! Keep Princess Moira ALIVE if anyone is on [The Princess Saved?] — interrupt her heals instead of killing her!" },
        },
        pois = {
            { name = "Core Fragment (MC Attunement)", kind = "OBJECT", floor = 2, x = 0.65, y = 0.32, keywords = { "attunement", "core fragment", "molten core" }, hint = "Glowing crystal right beside the Molten Core portal after The Seven!" },
        },
    },
    {
        id = 229, name = "Blackrock Spire", short = "LBRS/UBRS", minLv = 55, maxLv = 60,
        zone = "Blackrock Mountain", areaIds = { 1583 },
        entrance = { uiMapId = 1428, x = 35.0, y = 84.5 },
        summary = "Lower (5-man, Floors 1–6) and Upper (10-man, Floor 7 — requires Seal of Ascension!). Collect the 3 Gems in LBRS from Omokk, Vosh'gajin, and Wyrmthalak.",
        floors = {
            { name = "LBRS: Tazz'Alor", tiles = { 447662, 447666, 447667, 447668, 447669, 447670, 447671, 447672, 447673, 447663, 447664, 447665 } },
            { name = "LBRS: Skitterweb Tunnels", tiles = { 447674, 447678, 447679, 447680, 447681, 447682, 447683, 447684, 447685, 447675, 447676, 447677 } },
            { name = "LBRS: Hordemar City", tiles = { 447686, 447690, 447691, 447692, 447693, 447694, 447695, 447696, 447697, 447687, 447688, 447689 } },
            { name = "LBRS: Hall of Blackhand", tiles = { 447698, 447702, 447703, 447704, 447705, 447706, 447707, 447708, 447709, 447699, 447700, 447701 } },
            { name = "LBRS: Halycon's Lair", tiles = { 447710, 447714, 447715, 447716, 447717, 447718, 447719, 447720, 447721, 447711, 447712, 447713 } },
            { name = "LBRS: Chamber of Battle", tiles = { 447722, 447726, 447727, 447728, 447729, 447730, 447731, 447732, 447733, 447723, 447724, 447725 } },
            { name = "Upper Blackrock Spire", tiles = { 447734, 447738, 447739, 447740, 447741, 447742, 447743, 447744, 447745, 447735, 447736, 447737 } },
        },
        bosses = {
            { name = "War Master Voone", npcId = 9237, level = 59, floor = 1, x = 0.525, y = 0.545, hint = "Troll wing boss in LBRS." },
            { name = "Shadow Hunter Vosh'gajin", npcId = 9236, level = 58, floor = 2, x = 0.553, y = 0.693, hint = "Drops Gemstone of Smolderthorn (for Seal of Ascension)." },
            { name = "Mother Smolderweb", npcId = 10596, level = 59, floor = 2, x = 0.621, y = 0.741, hint = "Spider cavern boss. Cleanse poisons." },
            { name = "Highlord Omokk", npcId = 9196, level = 58, floor = 3, x = 0.387, y = 0.590, hint = "Drops Gemstone of Spirestone. Knockback — watch ledge!" },
            { name = "Urok Doomhowl", npcId = 10584, level = 60, floor = 4, x = 0.455, y = 0.557, hint = "Summoned by placing Omokk's Head on the Roughshod Pike." },
            { name = "Quartermaster Zigris", npcId = 9736, level = 59, floor = 5, x = 0.540, y = 0.844, hint = "Orc camp near Halycon's Den." },
            { name = "Halycon", npcId = 10220, level = 59, floor = 5, x = 0.380, y = 0.840, hint = "Giant worg — killing her summons Gizrul the Slavener!" },
            { name = "Overlord Wyrmthalak", npcId = 9568, level = 60, floor = 6, x = 0.575, y = 0.600, hint = "LBRS final boss! Drops Gemstone of Bloodaxe." },
            { name = "Pyroguard Emberseer", npcId = 9816, level = 60, floor = 7, x = 0.303, y = 0.266, hint = "UBRS entry boss (click altar to free him). Unlocks the rest of UBRS." },
            { name = "Warchief Rend Blackhand", npcId = 10429, level = 62, floor = 7, x = 0.46, y = 0.42, hint = "UBRS Stadium event. Survive dragonkin waves, then kill Gyth & Rend." },
            { name = "The Beast", npcId = 10430, level = 62, floor = 7, x = 0.62, y = 0.55, hint = "UBRS giant core hound. Huge AoE fear & knockback." },
            { name = "General Drakkisath", npcId = 10363, level = 62, floor = 7, x = 0.76, y = 0.68, hint = "UBRS final boss! Kite Drakkisath while burning his two guards, then bring him back. Loot Orb of Command behind him for BWL attunement!" },
        },
        pois = {},
    },
    {
        id = 429, name = "Dire Maul", short = "DM (E/W/N)", minLv = 55, maxLv = 60,
        zone = "Feralas", areaIds = { 2557 },
        entrance = { uiMapId = 1444, x = 59.0, y = 44.0 },
        summary = "Three wings: East (Crescent Key from Pusillin!), West (Immol'thar & Library), and North (Tribute Run — skip Guards for King Gordok's Tribute Chest!).",
        floors = {
            { name = "North: Gordok Commons", tiles = { 449508, 449512, 449513, 449514, 449515, 449516, 449517, 449518, 449519, 449509, 449510, 449511 } },
            { name = "West: Capital Gardens", tiles = { 449520, 449524, 449525, 449526, 449527, 449528, 449529, 449530, 449531, 449521, 449522, 449523 } },
            { name = "West: Court of the Highborne", tiles = { 449532, 449536, 449537, 449538, 449539, 449540, 449541, 449542, 449543, 449533, 449534, 449535 } },
            { name = "West: Prison of Immol'thar", tiles = { 449544, 449548, 449549, 449550, 449551, 449552, 449553, 449554, 449555, 449545, 449546, 449547 } },
            { name = "East: Warpwood Quarter", tiles = { 449556, 449560, 449561, 449562, 449563, 449564, 449565, 449566, 449567, 449557, 449558, 449559 } },
            { name = "East: Shrine of Eldretharr", tiles = { 449568, 449572, 449573, 449574, 449575, 449576, 449577, 449578, 449579, 449569, 449570, 449571 } },
        },
        bosses = {
            { name = "Guard Mol'dar", npcId = 14326, level = 59, floor = 1, x = 0.695, y = 0.760, hint = "DM North — skip for Tribute Run!" },
            { name = "Stomper Kreeg", npcId = 14322, level = 59, floor = 1, x = 0.612, y = 0.693, hint = "DM North — becomes friendly vendor after becoming King!" },
            { name = "Guard Fengus", npcId = 14321, level = 59, floor = 1, x = 0.495, y = 0.781, hint = "DM North — skip for Tribute Run (steal Gordok Inner Door Key from chest)." },
            { name = "Guard Slip'kik", npcId = 14323, level = 59, floor = 1, x = 0.266, y = 0.572, hint = "DM North — freeze him with the Frost Trap to keep him alive for Tribute!" },
            { name = "Captain Kromcrush", npcId = 14325, level = 60, floor = 1, x = 0.318, y = 0.506, hint = "DM North — wear Gordok Ogre Suit to send him away peacefully for Tribute!" },
            { name = "King Gordok", npcId = 11501, level = 62, floor = 1, x = 0.320, y = 0.230, hint = "DM North final boss! Keep Cho'Rush alive for maximum Tribute loot." },
            { name = "Tendris Warpwood", npcId = 11489, level = 60, floor = 2, x = 0.336, y = 0.537, hint = "DM West — clear all Protectors in the courtyard first." },
            { name = "Illyanna Ravenoak", npcId = 11488, level = 60, floor = 2, x = 0.204, y = 0.777, hint = "DM West — kill her bear pet Ferra first or CC it." },
            { name = "Magister Kalendris", npcId = 11487, level = 60, floor = 3, x = 0.339, y = 0.451, hint = "DM West — watch for Mind Control & Shadow Word: Pain." },
            { name = "Immol'thar", npcId = 11496, level = 61, floor = 4, x = 0.350, y = 0.576, hint = "DM West — deactivate all 5 crystal pylons to drop his forcefield. Burn Eyes of Immol'thar immediately!" },
            { name = "Prince Tortheldrin", npcId = 11486, level = 61, floor = 4, x = 0.623, y = 0.232, hint = "DM West final boss in the Library." },
            { name = "Lethtendris", npcId = 14327, level = 57, floor = 5, x = 0.439, y = 0.482, hint = "DM East — kill her imp Pimgib first and interrupt casts." },
            { name = "Hydrospawn", npcId = 13280, level = 57, floor = 6, x = 0.537, y = 0.715, hint = "DM East water elemental. Watch knockback." },
            { name = "Zevrim Thornhoof", npcId = 11490, level = 57, floor = 6, x = 0.575, y = 0.744, hint = "DM East satyr — teleports a player to the altar to sacrifice them; interrupt/heal!" },
            { name = "Alzzin the Wildshaper", npcId = 11492, level = 58, floor = 6, x = 0.567, y = 0.289, hint = "DM East final boss! Opens the secret Rich Thorium tunnel behind him at 50% HP." },
        },
        pois = {},
    },
    {
        id = 2974, name = "Blackmaw Hold", short = "BMH", minLv = 55, maxLv = 60,
        zone = "Azshara", areaIds = { 16554 },
        entrance = { uiMapId = 1447, x = 38.6, y = 33.2 },
        summary = "WoW: Forever level 60 furbolg & corrupted grove dungeon in northern Azshara. Battle through Withermaw, Elder Shaman Bloodmane, and Varrox Bleakhoof to Blackmaw Behemoth.",
        floors = {
            {
                name = "Blackmaw Hold",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (core 3x3 grid)
                pieces = {
                    { 7011763, 0.1667, 0.0000, 0.2222, 0.3333 },
                    { 7011769, 0.3889, 0.0000, 0.2222, 0.3333 },
                    { 7011775, 0.6111, 0.0000, 0.2222, 0.3333 },
                    { 7011793, 0.1667, 0.3333, 0.2222, 0.3333 },
                    { 7011799, 0.3889, 0.3333, 0.2222, 0.3333 },
                    { 7011805, 0.6111, 0.3333, 0.2222, 0.3333 },
                    { 7011823, 0.1667, 0.6667, 0.2222, 0.3333 },
                    { 7011829, 0.3889, 0.6667, 0.2222, 0.3333 },
                    { 7011835, 0.6111, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Withermaw", npcId = 247195, level = 57, floor = 1, x = 0.38, y = 0.34, hint = "Corrupted furbolg guardian near the outer grove." },
            { name = "Impaan the Imprisoner", npcId = 247206, level = 58, floor = 1, x = 0.58, y = 0.34, hint = "Interrupt shadow/imprisonment casts and break CC quickly." },
            { name = "Elder Shaman Bloodmane", npcId = 247209, level = 58, floor = 1, x = 0.36, y = 0.50, hint = "Destroy totems immediately and interrupt Healing Wave / Chain Lightning." },
            { name = "Bonesnout the Unbroken", npcId = 247198, level = 59, floor = 1, x = 0.54, y = 0.50, hint = "Armored furbolg brute — heavy physical hits and cleave." },
            { name = "Varrox Bleakhoof", npcId = 247234, level = 59, floor = 1, x = 0.64, y = 0.62, hint = "Demonic lieutenant in the lower depths." },
            { name = "Blackmaw Behemoth", npcId = 247207, level = 60, floor = 1, x = 0.46, y = 0.68, hint = "Massive furbolg/corruption boss — watch positioning and tank cooldowns!" },
            { name = "Unbound Spirit", npcId = 247231, level = 60, floor = 1, x = 0.56, y = 0.76, hint = "Arcane/spirit encounter in the forbidden magic depths." },
        },
        pois = {
            { name = "Blackmaw Shrines & Twin Bears", kind = "OBJECT", floor = 1, x = 0.50, y = 0.44, keywords = { "blackmaw", "reclamation", "bear", "feeding", "furbolg" }, hint = "Check the corrupted burrows for [Blackmaw Reclamation] and [The Twin Bears] objectives." },
        },
    },
    {
        id = 3001, name = "The Shaper's Terrace", short = "TST", minLv = 58, maxLv = 60,
        zone = "Un'Goro Crater", areaIds = { 16985 },
        entrance = { uiMapId = 1449, x = 48.1, y = 6.1 },
        summary = "WoW: Forever level 60 primal titan-shaper terrace in northern Un'Goro Crater. Confront apex prehistoric beasts including Titanosaur, Direhorn Matriarch, King Op, and Nanaya.",
        floors = {
            {
                name = "The Shaper's Terrace",
                -- Native WoW: Forever (1.60.1) ADT terrain minimap FileDataIDs (core 3x3 grid)
                pieces = {
                    { 7352814, 0.1667, 0.0000, 0.2222, 0.3333 },
                    { 7352816, 0.3889, 0.0000, 0.2222, 0.3333 },
                    { 7352818, 0.6111, 0.0000, 0.2222, 0.3333 },
                    { 7352820, 0.1667, 0.3333, 0.2222, 0.3333 },
                    { 7352822, 0.3889, 0.3333, 0.2222, 0.3333 },
                    { 7352824, 0.6111, 0.3333, 0.2222, 0.3333 },
                    { 7352826, 0.1667, 0.6667, 0.2222, 0.3333 },
                    { 7352828, 0.3889, 0.6667, 0.2222, 0.3333 },
                    { 7352830, 0.6111, 0.6667, 0.2222, 0.3333 },
                },
            },
        },
        bosses = {
            { name = "Titanosaur", npcId = 253201, level = 60, floor = 1, x = 0.36, y = 0.32, hint = "Colossal terrace beast — watch for stomps and ground slams." },
            { name = "Thunderhoof", npcId = 261812, level = 60, floor = 1, x = 0.56, y = 0.32, hint = "Stampede/charge mechanics — spread out slightly." },
            { name = "Venomridge", npcId = 261813, level = 60, floor = 1, x = 0.34, y = 0.48, hint = "Poison spit & venom debuffs — cleanse poison quickly." },
            { name = "Direhorn Matriarch", npcId = 262127, level = 60, floor = 1, x = 0.52, y = 0.46, hint = "Reflective shell/charge — stop casting during reflect if active." },
            { name = "Cinder", npcId = 261974, level = 60, floor = 1, x = 0.64, y = 0.48, hint = "Fiery elemental/beast — dodge fire zones." },
            { name = "King Op", npcId = 261993, level = 60, floor = 1, x = 0.38, y = 0.64, hint = "Apex primal rare boss." },
            { name = "Snowtalon", npcId = 262297, level = 60, floor = 1, x = 0.50, y = 0.64, hint = "Swift raptor predator — watch aggro and bleeds." },
            { name = "Bolt", npcId = 262081, level = 60, floor = 1, x = 0.62, y = 0.64, hint = "Lightning/storm beast encounter." },
            { name = "Vitrix", npcId = 272561, level = 60, floor = 1, x = 0.44, y = 0.76, hint = "Crystalline guardian inside the Prismatic Talus." },
            { name = "Nanaya", npcId = 261809, level = 60, floor = 1, x = 0.58, y = 0.76, hint = "Final boss of The Shaper's Terrace!" },
        },
        pois = {
            { name = "Shaper's Digsite & Research", kind = "OBJECT", floor = 1, x = 0.50, y = 0.40, keywords = { "digsite", "research", "mapping", "shaper", "terrace" }, hint = "Objectives for [Digestible Research], [Panic at the Digsite], and [Mapping the Way Forward]." },
        },
    },
    {
        id = 289, name = "Scholomance", short = "Scholo", minLv = 58, maxLv = 60,
        zone = "Western Plaguelands", areaIds = { 2057 },
        entrance = { uiMapId = 1422, x = 69.0, y = 73.0 },
        summary = "Caer Darrow island, Western Plaguelands (requires Skeleton Key). Clear the 6 professor rooms around Darkmaster Gandling's chamber to summon him!",
        floors = {
            { name = "The Reliquary", tiles = { 448178, 448182, 448183, 448184, 448185, 448186, 448187, 448188, 448189, 448179, 448180, 448181 } },
            { name = "Chamber of Summoning", tiles = { 448190, 448194, 448195, 448196, 448197, 448198, 448199, 448200, 448201, 448191, 448192, 448193 } },
            { name = "The Upper Study", tiles = { 448202, 448206, 448207, 448208, 448209, 448210, 448211, 448212, 448213, 448203, 448204, 448205 } },
            { name = "Headmaster's Study", tiles = { 448214, 448218, 448219, 448220, 448221, 448222, 448223, 448224, 448225, 448215, 448216, 448217 } },
        },
        bosses = {
            { name = "Kirtonos the Herald", npcId = 10506, level = 60, floor = 1, x = 0.25, y = 0.56, hint = "Optional boss — place Blood of Innocents on the balcony brazier." },
            { name = "Jandice Barov", npcId = 10503, level = 61, floor = 2, x = 0.42, y = 0.62, hint = "Spawns illusions — real Jandice takes normal damage; AoE reveals her." },
            { name = "Rattlegore", npcId = 11622, level = 61, floor = 2, x = 0.64, y = 0.72, hint = "Drops Viewing Room Key needed to reach Ras Frostwhisper & Gandling!" },
            { name = "Ras Frostwhisper", npcId = 10508, level = 62, floor = 3, x = 0.62, y = 0.38, hint = "Lich boss in the Alchemy Lab (can also craft Flasks at the Alchemy Lab here!)." },
            { name = "Darkmaster Gandling", npcId = 1853, level = 61, floor = 4, x = 0.52, y = 0.52, hint = "Final boss! Spawns after all 6 mini-bosses in his study wings die. Teleports players into side rooms — clear them to escape." },
        },
        pois = {},
    },
    {
        id = 329, name = "Stratholme", short = "Strat", minLv = 58, maxLv = 60,
        zone = "Eastern Plaguelands", areaIds = { 2017 },
        entrance = { uiMapId = 1423, x = 31.2, y = 15.8 },
        summary = "Two sides: Live (Scarlet Bastion -> Balnazzar) and Undead (Service Gate -> Baron Rivendare; destroy all 3 Ziggurats to unlock the Slaughterhouse!).",
        floors = {
            { name = "Live: Crusader's Square", tiles = { 448322, 448326, 448327, 448328, 448329, 448330, 448331, 448332, 448333, 448323, 448324, 448325 } },
            { name = "Undead: The Gauntlet", tiles = { 448334, 448338, 448339, 448340, 448341, 448342, 448343, 448344, 448345, 448335, 448336, 448337 } },
        },
        bosses = {
            { name = "The Unforgiven", npcId = 10516, level = 59, floor = 1, x = 0.735, y = 0.205, hint = "Banshee ambush near the Main Gate crossroads." },
            { name = "Hearthsinger Forresten", npcId = 10558, level = 59, floor = 1, x = 0.605, y = 0.314, hint = "Rare-ish musical ghost patrolling Live side." },
            { name = "Timmy the Cruel", npcId = 10808, level = 60, floor = 1, x = 0.500, y = 0.178, hint = "Spawns in Scarlet Square once the square is cleared." },
            { name = "Postmaster Malown", npcId = 11143, level = 60, floor = 1, x = 0.558, y = 0.684, hint = "Open 3 Postboxes with Postbox Keys to summon him." },
            { name = "Balnazzar", npcId = 10813, level = 62, floor = 1, x = 0.205, y = 0.822, hint = "Live Side final boss! Starts disguised as Grand Crusader Dathrohan. Heavy Mind Control + Sleep." },
            { name = "Baroness Anastari", npcId = 10436, level = 60, floor = 2, x = 0.746, y = 0.469, hint = "Ziggurat 1/3. Possesses a player — DPS them down to 50% to break it!" },
            { name = "Nerub'enkan", npcId = 10437, level = 60, floor = 2, x = 0.572, y = 0.461, hint = "Ziggurat 2/3. Crypt Fiend; watch for Raise Undead Scarabs." },
            { name = "Maleki the Pallid", npcId = 10438, level = 60, floor = 2, x = 0.675, y = 0.228, hint = "Ziggurat 3/3. Ice Tomb freezes a player briefly." },
            { name = "Magistrate Barthilas", npcId = 10435, level = 60, floor = 2, x = 0.567, y = 0.162, hint = "Runs toward Slaughter Square if entered from Service Gate." },
            { name = "Ramstein the Gorger", npcId = 10439, level = 61, floor = 2, x = 0.456, y = 0.199, hint = "Spawns after clearing all Abominations in Slaughter Square. Kill his mindless undead wave after!" },
            { name = "Baron Rivendare", npcId = 10440, level = 62, floor = 2, x = 0.40, y = 0.15, hint = "Undead Side final boss! Kill summoned Skeletons quickly so he can't heal off them!" },
        },
        pois = {},
    },
    {
        id = 249, name = "Onyxia's Lair", short = "Ony", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Dustwallow Marsh", areaIds = { 2159 },
        entrance = { uiMapId = 1445, x = 52.0, y = 76.0 },
        summary = "40-man Raid (Drakefire Amulet required). Phase 1: Tank north, no tail/cleave. Phase 2: Burn whelps & dodge Deep Breath. Phase 3: Fear Ward + tank swap!",
        floors = {
            { name = "Onyxia's Lair", tiles = { 448070, 448074, 448075, 448076, 448077, 448078, 448079, 448080, 448081, 448071, 448072, 448073 } },
        },
        bosses = {
            { name = "Onyxia", npcId = 10184, level = 63, floor = 1, x = 0.672, y = 0.310, hint = "Drops Head of Onyxia (start of major capital buff quest!)." },
        },
        pois = {},
    },
    {
        id = 409, name = "Molten Core", short = "MC", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Blackrock Mountain", areaIds = { 2717 },
        entrance = { uiMapId = 1428, x = 35.0, y = 84.5 },
        summary = "40-man Raid. Bring Aqual Quintessence to douse the 7 Runes and summon Majordomo Executus & Ragnaros!",
        floors = {
            { name = "Molten Core", tiles = { 448058, 448062, 448063, 448064, 448065, 448066, 448067, 448068, 448069, 448059, 448060, 448061 } },
        },
        bosses = {
            { name = "Lucifron", npcId = 12118, level = 63, floor = 1, x = 0.659, y = 0.375, hint = "Decurse Impending Doom & dispel Mind Control." },
            { name = "Magmadar", npcId = 11982, level = 63, floor = 1, x = 0.694, y = 0.237, hint = "Tranquilizing Shot Frenzy; dodge Lava Bombs." },
            { name = "Gehennas", npcId = 12259, level = 63, floor = 1, x = 0.331, y = 0.485, hint = "Decurse Gehennas' Curse (-75% healing); move out of Rain of Fire." },
            { name = "Garr", npcId = 12057, level = 63, floor = 1, x = 0.315, y = 0.690, hint = "Banish/tank his 8 Firesworn adds; watch for explosion." },
            { name = "Baron Geddon", npcId = 12056, level = 63, floor = 1, x = 0.524, y = 0.776, hint = "Living Bomb runs AWAY from the raid immediately!" },
            { name = "Shazzrah", npcId = 12264, level = 63, floor = 1, x = 0.558, y = 0.853, hint = "Spread out; dispel Deaden Magic & Shazzrah's Curse." },
            { name = "Sulfuron Harbinger", npcId = 12098, level = 63, floor = 1, x = 0.828, y = 0.826, hint = "Separate his 4 Flamewaker Priests and interrupt Dark Mending." },
            { name = "Golemagg the Incinerator", npcId = 11988, level = 63, floor = 1, x = 0.689, y = 0.576, hint = "Off-tank his two Core Ragers away from Golemagg." },
            { name = "Majordomo Executus", npcId = 12018, level = 63, floor = 1, x = 0.842, y = 0.653, hint = "Sheep 4 Healers, kill 4 Elites, then Healers." },
            { name = "Ragnaros", npcId = 11502, level = 63, floor = 1, x = 0.562, y = 0.534, hint = "Fire Resistance gear for tanks! Melee backs out before Wrath of Ragnaros knockback." },
        },
        pois = {},
    },
    {
        id = 309, name = "Zul'Gurub", short = "ZG", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Stranglethorn Vale", areaIds = { 1977 },
        entrance = { uiMapId = 1434, x = 53.5, y = 17.5 },
        summary = "20-man Raid in northern Stranglethorn Vale. Kill the 5 High Priests to weaken Hakkar the Soulflayer!",
        floors = {
            { name = "Zul'Gurub", tiles = { 515607, 515611, 515612, 515613, 515614, 515615, 515616, 515617, 515618, 515608, 515609, 515610 } },
        },
        bosses = {
            { name = "High Priest Venoxis", npcId = 14507, level = 63, floor = 1, x = 0.510, y = 0.537, hint = "Snake priest — move out of Poison Clouds and interrupt Renew." },
            { name = "Bloodlord Mandokir", npcId = 11382, level = 63, floor = 1, x = 0.605, y = 0.799, hint = "STOP ALL ACTIONS when he watches you with Threatening Gaze!" },
            { name = "Hakkar the Soulflayer", npcId = 14834, level = 63, floor = 1, x = 0.54, y = 0.42, hint = "Final boss! Infect the raid with Corrupted Blood from Sons of Hakkar right before Blood Siphon." },
        },
        pois = {},
    },
    {
        id = 469, name = "Blackwing Lair", short = "BWL", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Blackrock Mountain", areaIds = { 2677 },
        entrance = { uiMapId = 1428, x = 35.0, y = 84.5 },
        summary = "40-man Raid. Bring Onyxia Scale Cloaks for Nefarian's Shadow Flame!",
        floors = {
            { name = "Dragonmaw Garrison", tiles = { 447770, 447774, 447775, 447776, 447777, 447778, 447779, 447780, 447781, 447771, 447772, 447773 } },
            { name = "Halls of Strife", tiles = { 447782, 447786, 447787, 447788, 447789, 447790, 447791, 447792, 447793, 447783, 447784, 447785 } },
            { name = "Crimson Laboratories", tiles = { 447794, 447798, 447799, 447800, 447801, 447802, 447803, 447804, 447805, 447795, 447796, 447797 } },
            { name = "Nefarian's Lair", tiles = { 447806, 447810, 447811, 447812, 447813, 447814, 447815, 447816, 447817, 447807, 447808, 447809 } },
        },
        bosses = {
            { name = "Razorgore the Untamed", npcId = 12435, level = 63, floor = 1, x = 0.419, y = 0.602, hint = "Mind-control Razorgore via the Orb to destroy all eggs before killing him." },
            { name = "Vaelastrasz the Corrupt", npcId = 13020, level = 63, floor = 1, x = 0.333, y = 0.275, hint = "Infinite mana/rage/energy sprint! Watch threat and run out with Burning Adrenaline." },
            { name = "Broodlord Lashlayer", npcId = 12017, level = 63, floor = 3, x = 0.506, y = 0.618, hint = "Suppression Room boss — rogue disarms traps; Blast Wave cuts threat." },
            { name = "Firemaw", npcId = 11983, level = 63, floor = 3, x = 0.464, y = 0.430, hint = "LoS behind the doorframe to drop Flame Buffet stacks." },
            { name = "Ebonroc", npcId = 14601, level = 63, floor = 3, x = 0.349, y = 0.210, hint = "Taunt swap immediately on Shadow of Ebonroc so he doesn't heal!" },
            { name = "Flamegor", npcId = 11981, level = 63, floor = 4, x = 0.355, y = 0.371, hint = "Hunters rotate Tranquilizing Shot on Frenzy." },
            { name = "Chromaggus", npcId = 14020, level = 63, floor = 4, x = 0.394, y = 0.727, hint = "LoS breaths and cleanse all 5 Brood Afflictions immediately." },
            { name = "Nefarian", npcId = 11583, level = 63, floor = 4, x = 0.704, y = 0.725, hint = "Equip Onyxia Scale Cloak! Handle Class Calls cleanly." },
        },
        pois = {},
    },
    {
        id = 509, name = "Ruins of Ahn'Qiraj", short = "AQ20", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Silithus", areaIds = { 3429 },
        entrance = { uiMapId = 1451, x = 29.0, y = 92.0 },
        summary = "20-man Raid in southern Silithus. Open-air desert ruins — you can mount inside!",
        floors = {
            { name = "Ruins of Ahn'Qiraj", tiles = { 449748, 449752, 449753, 449754, 449755, 449756, 449757, 449758, 449759, 449749, 449750, 449751 } },
        },
        bosses = {
            { name = "Kurinnaxx", npcId = 15348, level = 63, floor = 1, x = 0.564, y = 0.357, hint = "Tank swap on Mortal Wound; dodge Sand Traps." },
            { name = "General Rajaxx", npcId = 15341, level = 63, floor = 1, x = 0.584, y = 0.491, hint = "Talk to Lieutenant General Andorov to start 7 waves before Rajaxx." },
            { name = "Moam", npcId = 15340, level = 63, floor = 1, x = 0.329, y = 0.361, hint = "Drain his mana so he doesn't Arcane Erupt!" },
            { name = "Buru the Gorger", npcId = 15370, level = 63, floor = 1, x = 0.698, y = 0.621, hint = "Kite Buru over glowing Eggs and break them under him!" },
            { name = "Ayamiss the Hunter", npcId = 15369, level = 63, floor = 1, x = 0.617, y = 0.905, hint = "Kill the Larva rushing toward the sacrificed player on the altar!" },
            { name = "Ossirian the Unscarred", npcId = 15339, level = 63, floor = 1, x = 0.429, y = 0.696, hint = "Kite Ossirian from Crystal to Crystal to keep him weakened!" },
        },
        pois = {},
    },
    {
        id = 531, name = "Temple of Ahn'Qiraj", short = "AQ40", minLv = 60, maxLv = 60, isRaid = true,
        zone = "Silithus", areaIds = { 3428 },
        entrance = { uiMapId = 1451, x = 29.0, y = 92.0 },
        summary = "40-man Raid. Bring Nature Resistance for Princess Huhuran and Frost wands/weapons for Viscidus!",
        floors = {
            { name = "The Hive Undergrounds", tiles = { 450110, 450114, 450115, 450116, 450117, 450118, 450119, 450120, 450121, 450111, 450112, 450113 } },
            { name = "The Temple Gates", tiles = { 450122, 450126, 450127, 450128, 450129, 450130, 450131, 450132, 450133, 450123, 450124, 450125 } },
            { name = "Vault of C'Thun", tiles = { 450134, 450138, 450139, 450140, 450141, 450142, 450143, 450144, 450145, 450135, 450136, 450137 } },
        },
        bosses = {
            { name = "The Prophet Skeram", npcId = 15263, level = 63, floor = 2, x = 0.458, y = 0.522, hint = "Interrupt Arcane Explosion; sheep Mind-Controlled allies." },
            { name = "Silithid Royalty", npcId = 15511, level = 63, floor = 1, x = 0.285, y = 0.497, hint = "Separate Kri, Yauj, and Vem; last one alive drops unique loot." },
            { name = "Battleguard Sartura", npcId = 15516, level = 63, floor = 1, x = 0.446, y = 0.336, hint = "Stun-lock her and her Royal Guards during Whirlwind." },
            { name = "Fankriss the Unyielding", npcId = 15510, level = 63, floor = 1, x = 0.623, y = 0.219, hint = "Burn Spawn of Fankriss worms IMMEDIATELY before they enrage!" },
            { name = "Viscidus", npcId = 15299, level = 63, floor = 1, x = 0.722, y = 0.179, hint = "Freeze with Frost hits, shatter with fast melee, AoE globs." },
            { name = "Princess Huhuran", npcId = 15509, level = 63, floor = 1, x = 0.435, y = 0.504, hint = "Nature Resistance soakers stand closest at 30% berserk!" },
            { name = "Ouro", npcId = 15517, level = 63, floor = 1, x = 0.302, y = 0.819, hint = "Dodge Sand Blast cone and submerge mounds." },
            { name = "C'Thun", npcId = 15727, level = 63, floor = 3, x = 0.571, y = 0.625, hint = "Spread 10 yards apart on entry so Eye Beam doesn't chain! Kill tentacles in Stomach to weaken C'Thun." },
        },
        pois = {},
    },
}

--------------------------------------------------------------------------------
-- Fast Lookup Indexes
--------------------------------------------------------------------------------
local byInstanceId = {}
local byAreaId = {}
local byNameLower = {}

local function NormName(s)
    if type(s) ~= "string" then return "" end
    local clean = string.lower(s)
    clean = string.gsub(clean, "^the%s+", "")
    clean = string.gsub(clean, "[^%w%s]", " ")
    clean = string.gsub(clean, "%s+", " ")
    clean = string.gsub(clean, "^%s+", "")
    clean = string.gsub(clean, "%s+$", "")
    return clean
end

for i = 1, #DUNGEONS do
    local d = DUNGEONS[i]
    d.index = i
    byInstanceId[d.id] = d
    byNameLower[NormName(d.name)] = d
    byNameLower[NormName(d.short)] = d
    if type(d.areaIds) == "table" then
        for j = 1, #d.areaIds do
            byAreaId[d.areaIds[j]] = d
        end
    end
end

-- Common player shorthand aliases
byNameLower["stockade"] = byInstanceId[34]
byNameLower["stockades"] = byInstanceId[34]
byNameLower["stormwind stockade"] = byInstanceId[34]
byNameLower["deadmines"] = byInstanceId[36]
byNameLower["vc"] = byInstanceId[36]
byNameLower["bfd"] = byInstanceId[48]
byNameLower["blackfathom"] = byInstanceId[48]
byNameLower["sfk"] = byInstanceId[33]
byNameLower["wc"] = byInstanceId[43]
byNameLower["rfc"] = byInstanceId[389]
byNameLower["rfk"] = byInstanceId[47]
byNameLower["rfd"] = byInstanceId[129]
byNameLower["gnomer"] = byInstanceId[90]
byNameLower["sm"] = byInstanceId[189]
byNameLower["scarlet"] = byInstanceId[189]
byNameLower["ulda"] = byInstanceId[70]
byNameLower["zf"] = byInstanceId[209]
byNameLower["mara"] = byInstanceId[349]
byNameLower["st"] = byInstanceId[109]
byNameLower["sunken"] = byInstanceId[109]
byNameLower["temple of atal hakkar"] = byInstanceId[109]
byNameLower["brd"] = byInstanceId[230]
byNameLower["lbrs"] = byInstanceId[229]
byNameLower["ubrs"] = byInstanceId[229]
byNameLower["brs"] = byInstanceId[229]
byNameLower["scholo"] = byInstanceId[289]
byNameLower["strat"] = byInstanceId[329]
byNameLower["dire maul"] = byInstanceId[429]
byNameLower["ony"] = byInstanceId[249]
byNameLower["onyxia"] = byInstanceId[249]
byNameLower["mc"] = byInstanceId[409]
byNameLower["zg"] = byInstanceId[309]
byNameLower["bwl"] = byInstanceId[469]
byNameLower["aq20"] = byInstanceId[509]
byNameLower["aq40"] = byInstanceId[531]

function DungeonData.GetAll()
    return DUNGEONS
end

function DungeonData.GetByInstanceId(instanceId)
    if type(instanceId) ~= "number" then return nil end
    return byInstanceId[instanceId]
end

function DungeonData.GetByAreaId(areaId)
    if type(areaId) ~= "number" then return nil end
    return byAreaId[areaId]
end

function DungeonData.FindByName(query)
    if type(query) ~= "string" or query == "" then return nil end
    local norm = NormName(query)
    if norm == "" then return nil end
    if byNameLower[norm] then return byNameLower[norm] end
    for i = 1, #DUNGEONS do
        local d = DUNGEONS[i]
        if string.find(NormName(d.name), norm, 1, true)
            or string.find(norm, NormName(d.name), 1, true)
            or string.find(NormName(d.short), norm, 1, true) then
            return d
        end
    end
    return nil
end

function DungeonData.GetCurrentInstanceDungeon()
    if type(GetInstanceInfo) == "function" then
        local ok, name, instType, _, _, _, _, _, instMapId = pcall(GetInstanceInfo)
        if ok then
            -- 1) Direct instanceMapID match FIRST (works for all Classic + WoW: Forever instances regardless of instType!)
            local mapId = ns.SafeNumber(instMapId, 0)
            if mapId > 0 and byInstanceId[mapId] then
                return byInstanceId[mapId]
            end
            local iType = ns.SafeString(instType, "")
            if iType == "party" or iType == "raid" or iType == "scenario" then
                local cleanName = ns.SafeString(name, "")
                if cleanName ~= "" then
                    local found = DungeonData.FindByName(cleanName)
                    if found then return found end
                end
            end
        end
    end
    -- 2) Fallback: check real zone text when inside an instance
    if type(IsInInstance) == "function" then
        local okI, inInst = pcall(IsInInstance)
        if okI and ns.SafeBool(inInst, false) and type(GetRealZoneText) == "function" then
            local zn = ns.SafeString(GetRealZoneText(), "")
            if zn ~= "" then
                return DungeonData.FindByName(zn)
            end
        end
    end
    return nil
end

function DungeonData.GetDungeonForQuest(questId)
    if not questId or not ns.QuestData then return nil end
    local db = ns.QuestData.GetDB and ns.QuestData.GetDB()
    if db and type(db.GetQuest) == "function" then
        local ok, q = pcall(db.GetQuest, questId)
        if ok and q then
            local zos = ns.SafeNumber(q.zoneOrSort, 0)
            if zos > 0 and byAreaId[zos] then
                return byAreaId[zos]
            end
        end
    end
    if ns.QuestData.GetLocationContext then
        local loc = ns.QuestData.GetLocationContext({ questId = questId })
        if loc and (loc.kind == "DUNGEON" or loc.kind == "RAID") then
            if loc.areaId and byAreaId[loc.areaId] then
                return byAreaId[loc.areaId]
            end
            if loc.name and loc.name ~= "" then
                return DungeonData.FindByName(loc.name)
            end
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Live Quest-to-Dungeon & Boss/POI Matcher (Powered by QuestieDB)
--------------------------------------------------------------------------------
local dungeonAvailableIndex = nil

local function BuildDungeonAvailableIndex()
    if dungeonAvailableIndex then return dungeonAvailableIndex end
    local db = ns.QuestData and ns.QuestData.GetDB and ns.QuestData.GetDB()
    if not db or type(db.GetQuest) ~= "function" then return {} end

    local index = {}
    -- Scan LibQuestieDB / QuestieDB quest IDs once and bucket dungeon quests by instanceId
    local rawIds = nil
    local lib = _G.LibQuestieDB or (_G.LibStub and _G.LibStub("LibQuestieDB-1.0", true))
    if lib and lib.Quest and type(lib.Quest.GetAllIds) == "function" then
        local ok, ids = pcall(lib.Quest.GetAllIds)
        if ok and type(ids) == "table" then rawIds = ids end
    end
    if not rawIds and type(db.QuestPointers) == "table" then
        rawIds = {}
        for qid in pairs(db.QuestPointers) do
            rawIds[#rawIds + 1] = qid
        end
    end
    if not rawIds and type(db.QueryQuestSingle) == "function" and type(db.questData) == "table" then
        rawIds = {}
        for qid in pairs(db.questData) do
            rawIds[#rawIds + 1] = qid
        end
    end
    if not rawIds or #rawIds == 0 then
        return index
    end

    local querySingle = (type(db.QueryQuestSingle) == "function") and db.QueryQuestSingle
        or (lib and lib.Quest and type(lib.Quest.Get) == "function" and lib.Quest.Get) or nil

    for i = 1, #rawIds do
        local qid = rawIds[i]
        local zos = 0
        if querySingle then
            local ok, rawZ = pcall(querySingle, qid, "zoneOrSort")
            if ok then zos = ns.SafeNumber(rawZ, 0) end
        else
            local ok, q = pcall(db.GetQuest, qid)
            if ok and type(q) == "table" and q.name then
                zos = ns.SafeNumber(q.zoneOrSort, 0)
            end
        end
        local dung = (zos > 0) and byAreaId[zos] or nil
        if dung then
            index[dung.id] = index[dung.id] or {}
            index[dung.id][#index[dung.id] + 1] = qid
        end
    end
    dungeonAvailableIndex = index
    return dungeonAvailableIndex
end

local function IsQuestCompletedSafe(qid)
    if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, qid)
        if ok and ns.SafeBool(done, false) then return true end
    end
    return false
end

local function GetPlayerFactionBit()
    local fac = (type(UnitFactionGroup) == "function") and ns.SafeString(UnitFactionGroup("player"), "") or ""
    if fac == "Alliance" then return "A"
    elseif fac == "Horde" then return "H" end
    return nil
end

local function ResolveNpcExteriorSpawn(npcId, db, zdb, dungeonAreaSet)
    if not npcId or not db or type(db.GetNPC) ~= "function" then return nil end
    local ok, npc = pcall(db.GetNPC, db, npcId)
    if not ok or not npc then return nil end
    if npc.friendly == false then return nil end

    local bestZoneName = nil
    local bestUiMapId = nil
    local bestX, bestY = nil, nil
    local insideDungeon = false

    if type(npc.spawns) == "table" then
        for areaId, coords in pairs(npc.spawns) do
            if type(coords) == "table" and coords[1] then
                if dungeonAreaSet[areaId] then
                    insideDungeon = true
                else
                    local uiMapId = nil
                    if zdb and type(zdb.GetUiMapIdByAreaId) == "function" then
                        local okM, m = pcall(zdb.GetUiMapIdByAreaId, zdb, areaId)
                        if okM and type(m) == "number" and m > 0 then uiMapId = m end
                    end
                    local cx = ns.SafeNumber(coords[1][1], 0)
                    local cy = ns.SafeNumber(coords[1][2], 0)
                    if uiMapId and cx > 0 and cy > 0 then
                        bestUiMapId = uiMapId
                        bestX, bestY = cx, cy
                        if C_Map and type(C_Map.GetMapInfo) == "function" then
                            local okI, info = pcall(C_Map.GetMapInfo, uiMapId)
                            if okI and info and info.name then bestZoneName = info.name end
                        end
                        break
                    end
                end
            end
        end
    end

    return {
        npcId = npcId,
        name = ns.SafeString(npc.name, "Quest NPC"),
        zoneName = bestZoneName,
        uiMapId = bestUiMapId,
        x = bestX,
        y = bestY,
        insideDungeon = insideDungeon and (not bestUiMapId),
    }
end

local function TextMatchesBossOrPoi(haystack, bossOrPoi)
    if type(haystack) ~= "string" or haystack == "" then return false end
    local low = string.lower(haystack)
    local nameLow = string.lower(bossOrPoi.name or "")
    -- Strip "(Rare)" etc.
    nameLow = string.gsub(nameLow, "%s*%b()", "")
    nameLow = string.gsub(nameLow, "^%s+", "")
    nameLow = string.gsub(nameLow, "%s+$", "")

    if nameLow ~= "" and string.find(low, nameLow, 1, true) then
        return true
    end
    -- Also match significant words of boss name (e.g., "Targorr", "Dextren", "Deepfury", "Kelris", "VanCleef", "Thredd")
    for word in string.gmatch(nameLow, "[%a']+") do
        if #word >= 5 and word ~= "lord" and word ~= "lady" and word ~= "captain"
            and word ~= "master" and word ~= "high" and word ~= "dark"
            and word ~= "guard" and word ~= "chief" and word ~= "general"
            and word ~= "prince" and word ~= "princess" and word ~= "commander"
            and word ~= "baron" and word ~= "overlord" and word ~= "archmage"
            and word ~= "witch" and word ~= "doctor" and word ~= "blood"
            and word ~= "shadow" and word ~= "stone" and word ~= "ancient"
            and word ~= "speaker" and word ~= "death" and word ~= "scarlet"
            and word ~= "inquisitor" and word ~= "dread" and word ~= "great" then
            if string.find(low, word, 1, true) then
                return true
            end
        end
    end
    if type(bossOrPoi.keywords) == "table" then
        for i = 1, #bossOrPoi.keywords do
            local kw = string.lower(bossOrPoi.keywords[i])
            if kw ~= "" and string.find(low, kw, 1, true) then
                return true
            end
        end
    end
    return false
end

local function CollectQuestTargetNpcIds(qObj, db)
    local npcSet = {}
    if not qObj then return npcSet end
    if type(qObj.ObjectiveData) == "table" then
        for i = 1, #qObj.ObjectiveData do
            local o = qObj.ObjectiveData[i]
            if o then
                if o.Type == "monster" and o.Id then
                    npcSet[o.Id] = true
                elseif o.Type == "killcredit" and type(o.IdList) == "table" then
                    for j = 1, #o.IdList do
                        npcSet[o.IdList[j]] = true
                    end
                elseif o.Type == "item" and o.Id and db and type(db.GetItem) == "function" then
                    local okI, item = pcall(db.GetItem, db, o.Id)
                    if okI and item and type(item.npcDrops) == "table" then
                        for j = 1, #item.npcDrops do
                            npcSet[item.npcDrops[j]] = true
                        end
                    end
                end
            end
        end
    end
    return npcSet
end

function DungeonData.BuildDungeonSnapshot(dungeon, opts)
    local snap = {
        dungeon = dungeon,
        active = {},
        available = {},
        turnins = {},
        bossQuests = {},     -- [bossIndex] = { { questId, title, level, status, objText }, ... }
        poiQuests = {},      -- [poiIndex] = { ... }
        floorCounts = {},    -- [floorIndex] = count of active quest matches on that floor
    }
    if not dungeon then return snap end

    local db = ns.QuestData and ns.QuestData.GetDB and ns.QuestData.GetDB()
    local zdb = ns.QuestData and ns.QuestData.GetZoneDB and ns.QuestData.GetZoneDB()
    local areaSet = {}
    for i = 1, #(dungeon.areaIds or {}) do
        areaSet[dungeon.areaIds[i]] = true
    end

    local bossByNpc = {}
    for bi = 1, #(dungeon.bosses or {}) do
        local b = dungeon.bosses[bi]
        if type(b.npcId) == "number" and b.npcId > 0 then bossByNpc[b.npcId] = bi end
    end
    local poiByNpc = {}
    for pi = 1, #(dungeon.pois or {}) do
        local p = dungeon.pois[pi]
        if type(p.npcId) == "number" and p.npcId > 0 then poiByNpc[p.npcId] = pi end
    end

    local activeSet = {}
    local activeList = (ns.QuestData and ns.QuestData.GetActiveQuests) and ns.QuestData.GetActiveQuests(false) or {}

    -- 1) Active Quests & Ready Turn-ins belonging to this dungeon
    for i = 1, #activeList do
        local aq = activeList[i]
        if aq and aq.questId then
            activeSet[aq.questId] = true
            local qDB = nil
            if db and type(db.GetQuest) == "function" then
                local okQ, qRes = pcall(db.GetQuest, aq.questId)
                if okQ and type(qRes) == "table" then qDB = qRes end
            end
            local zos = qDB and ns.SafeNumber(qDB.zoneOrSort, 0) or 0
            local matched = areaSet[zos] and true or false

            local targetNpcs = CollectQuestTargetNpcIds(qDB, db)
            if not matched then
                for npcId in pairs(targetNpcs) do
                    if bossByNpc[npcId] or poiByNpc[npcId] then
                        matched = true
                        break
                    end
                end
            end
            if not matched and ns.QuestData.GetLocationContext then
                local loc = ns.QuestData.GetLocationContext({ questId = aq.questId })
                if loc and (loc.kind == "DUNGEON" or loc.kind == "RAID") then
                    if (loc.areaId and areaSet[loc.areaId])
                        or (loc.name and NormName(loc.name) == NormName(dungeon.name)) then
                        matched = true
                    end
                end
            end

            if matched then
                local matchedFloors = {}
                local matchedBossNames = {}
                local matchedPinCount = 0

                -- Build combined objective text for name matching
                local incompleteLines = {}
                if type(aq.objectives) == "table" then
                    for oi = 1, #aq.objectives do
                        local o = aq.objectives[oi]
                        if o and not o.finished and o.text then
                            incompleteLines[#incompleteLines + 1] = o.text
                        end
                    end
                end
                local searchText = table.concat(incompleteLines, " | ") .. " | " .. (aq.title or "")

                if not aq.isComplete then
                    -- Match bosses by NPC ID or objective text
                    for bi = 1, #(dungeon.bosses or {}) do
                        local b = dungeon.bosses[bi]
                        local hit = (type(b.npcId) == "number" and b.npcId > 0 and targetNpcs[b.npcId]) or TextMatchesBossOrPoi(searchText, b)
                        if hit then
                            snap.bossQuests[bi] = snap.bossQuests[bi] or {}
                            snap.bossQuests[bi][#snap.bossQuests[bi] + 1] = {
                                questId = aq.questId,
                                title = aq.title,
                                level = aq.level,
                                status = "ACTIVE",
                                objText = incompleteLines[1] or aq.title,
                            }
                            matchedFloors[b.floor or 1] = true
                            matchedBossNames[#matchedBossNames + 1] = b.name
                            matchedPinCount = matchedPinCount + 1
                        end
                    end
                    -- Match curated POIs (objects, trash drops, escorts)
                    for pi = 1, #(dungeon.pois or {}) do
                        local p = dungeon.pois[pi]
                        local hit = (type(p.npcId) == "number" and p.npcId > 0 and targetNpcs[p.npcId]) or TextMatchesBossOrPoi(searchText, p)
                        if hit then
                            snap.poiQuests[pi] = snap.poiQuests[pi] or {}
                            snap.poiQuests[pi][#snap.poiQuests[pi] + 1] = {
                                questId = aq.questId,
                                title = aq.title,
                                level = aq.level,
                                status = "ACTIVE",
                                objText = incompleteLines[1] or aq.title,
                            }
                            matchedFloors[p.floor or 1] = true
                            matchedPinCount = matchedPinCount + 1
                        end
                    end
                end

                for fl in pairs(matchedFloors) do
                    snap.floorCounts[fl] = (snap.floorCounts[fl] or 0) + 1
                end

                -- Resolve turn-in NPC if quest is complete (loops all finishers for dual-faction / multi-NPC quests)
                local turnInInfo = nil
                if aq.isComplete and qDB and qDB.Finisher and type(qDB.Finisher.NPC) == "table" then
                    for fi = 1, #qDB.Finisher.NPC do
                        local info = ResolveNpcExteriorSpawn(qDB.Finisher.NPC[fi], db, zdb, areaSet)
                        if info then
                            turnInInfo = info
                            break
                        end
                    end
                end

                local entry = {
                    questId = aq.questId,
                    title = aq.title,
                    level = aq.level,
                    isComplete = aq.isComplete,
                    objectives = aq.objectives,
                    matchedBosses = matchedBossNames,
                    matchedFloors = matchedFloors,
                    turnIn = turnInInfo,
                }
                if aq.isComplete then
                    snap.turnins[#snap.turnins + 1] = entry
                else
                    snap.active[#snap.active + 1] = entry
                end
            end
        end
    end

    -- 2) Available (!) Quests for this dungeon that the player does NOT have yet
    if not (opts and opts.skipAvailable) then
    local idx = BuildDungeonAvailableIndex()
    local candIds = idx and idx[dungeon.id] or nil
    local playerLv = (type(UnitLevel) == "function") and ns.SafeNumber(UnitLevel("player"), 60) or 60
    local playerClassMask = nil
    if type(UnitClass) == "function" then
        local _, _, classId = UnitClass("player")
        if type(classId) == "number" and classId > 0 then
            playerClassMask = 2 ^ (classId - 1)
        end
    end

    if type(candIds) == "table" and db then
        local lib = _G.LibQuestieDB or (_G.LibStub and _G.LibStub("LibQuestieDB-1.0", true))
        local isDoable = db.IsDoable
        for i = 1, #candIds do
            local qid = candIds[i]
            if not activeSet[qid] and not IsQuestCompletedSafe(qid) then
                local okQ, q = pcall(db.GetQuest, qid)
                if okQ and q and q.name then
                    local okAvail = true
                    if type(isDoable) == "function" then
                        local okD, res = pcall(isDoable, qid, { allowAheadLevels = 6 })
                        if okD and res == false then
                            okAvail = false
                        end
                    end
                    local reqLv = ns.SafeNumber(q.requiredLevel, 0)
                    if okAvail and reqLv > playerLv + 6 then
                        okAvail = false
                    end
                    -- Check class requirement if available in LibQuestieDB
                    if okAvail and playerClassMask and lib and lib.Quest and type(lib.Quest.Get) == "function" then
                        local reqClasses = lib.Quest.Get(qid, "requiredClasses")
                        if type(reqClasses) == "number" and reqClasses > 0 then
                            if math.floor(reqClasses / playerClassMask) % 2 == 0 then
                                okAvail = false
                            end
                        end
                    end
                    -- Check race/faction via starter NPC friendliness
                    local starterInfo = nil
                    if okAvail and q.Starts and type(q.Starts.NPC) == "table" and #q.Starts.NPC > 0 then
                        for si = 1, #q.Starts.NPC do
                            local info = ResolveNpcExteriorSpawn(q.Starts.NPC[si], db, zdb, areaSet)
                            if info then
                                starterInfo = info
                                break
                            end
                        end
                        if not starterInfo then
                            -- Opposite faction starter NPC!
                            okAvail = false
                        end
                    elseif okAvail and q.Starts and type(q.Starts.Item) == "table" and q.Starts.Item[1] then
                        local itemObj = nil
                        if type(db.GetItem) == "function" then
                            local okI, iRes = pcall(db.GetItem, db, q.Starts.Item[1])
                            if okI and type(iRes) == "table" then itemObj = iRes end
                        end
                        starterInfo = {
                            name = (itemObj and itemObj.name) and ("Drop: " .. itemObj.name) or "Quest Drop Item",
                            zoneName = dungeon.name,
                            insideDungeon = true,
                        }
                    end

                    -- Pre-quest check
                    if okAvail and type(q.preQuestSingle) == "table" and #q.preQuestSingle > 0 then
                        local anyDone = false
                        for pi = 1, #q.preQuestSingle do
                            if IsQuestCompletedSafe(q.preQuestSingle[pi]) then
                                anyDone = true
                                break
                            end
                        end
                        if not anyDone then okAvail = false end
                    end
                    if okAvail and type(q.preQuestGroup) == "table" and #q.preQuestGroup > 0 then
                        for pi = 1, #q.preQuestGroup do
                            if not IsQuestCompletedSafe(q.preQuestGroup[pi]) then
                                okAvail = false
                                break
                            end
                        end
                    end

                    if okAvail and starterInfo then
                        local xp = 0
                        if ns.QuestData and ns.QuestData.GetQuestXP then
                            local _, scaled = ns.QuestData.GetQuestXP(qid)
                            xp = scaled or 0
                        end
                        snap.available[#snap.available + 1] = {
                            questId = qid,
                            title = q.name,
                            level = ns.SafeNumber(q.level, dungeon.minLv),
                            requiredLevel = reqLv,
                            xp = xp,
                            starter = starterInfo,
                            tooHigh = (reqLv > playerLv),
                        }
                    end
                end
            end
        end
    end
    end

    table.sort(snap.active, function(a, b) return (a.level or 0) < (b.level or 0) end)
    table.sort(snap.turnins, function(a, b) return (a.level or 0) < (b.level or 0) end)
    table.sort(snap.available, function(a, b)
        if (a.tooHigh and not b.tooHigh) then return false end
        if (b.tooHigh and not a.tooHigh) then return true end
        return (a.level or 0) < (b.level or 0)
    end)

    return snap
end

--------------------------------------------------------------------------------
-- Boss Loot & Drop Rate Lookup (Native Encounter Journal + QuestieDB Merge)
--------------------------------------------------------------------------------
local ejInstanceCache = nil
local ejLootCache = {}     -- [dungeonId] = { byBossNorm = { [normName] = { items... } }, all = { items... } }
local npcDropCache = nil   -- Lazy reverse index: [npcId] = { { itemId, dropPct }, ... }

local function BuildEJInstanceIndex()
    if ejInstanceCache then return ejInstanceCache end
    ejInstanceCache = {}
    if type(EJ_GetNumTiers) ~= "function" or type(EJ_SelectTier) ~= "function"
        or type(EJ_GetInstanceByIndex) ~= "function" then
        return ejInstanceCache
    end
    local prevTier = (type(EJ_GetCurrentTier) == "function") and select(2, pcall(EJ_GetCurrentTier)) or nil
    local okT, numTiers = pcall(EJ_GetNumTiers)
    numTiers = (okT and type(numTiers) == "number" and not ns.IsSecret(numTiers)) and numTiers or 0
    for tier = 1, numTiers do
        pcall(EJ_SelectTier, tier)
        for isRaid = 0, 1 do
            local raidFlag = (isRaid == 1)
            local idx = 1
            while idx <= 60 do
                local okI, instId, name = pcall(EJ_GetInstanceByIndex, idx, raidFlag)
                if not okI or not instId or ns.IsSecret(instId) or type(name) ~= "string" or name == "" then
                    break
                end
                local nk = NormName(name)
                if nk ~= "" and not ejInstanceCache[nk] then
                    ejInstanceCache[nk] = { instId = instId, tier = tier, isRaid = raidFlag }
                end
                idx = idx + 1
            end
        end
    end
    if type(prevTier) == "number" and prevTier > 0 then
        pcall(EJ_SelectTier, prevTier)
    end
    return ejInstanceCache
end

local function EnsureQuestieNpcDropIndex()
    if npcDropCache then return npcDropCache end
    npcDropCache = {}
    local lib = _G.LibQuestieDB or (_G.LibStub and _G.LibStub("LibQuestieDB-1.0", true))
    if not (lib and lib.Item and type(lib.Item.GetAllIds) == "function" and type(lib.Item.Get) == "function") then
        return npcDropCache
    end

    -- Collect only our 34 dungeons' boss NPC IDs so the reverse lookup stays tiny and instant!
    local bossSet = {}
    for di = 1, #DUNGEONS do
        local bosses = DUNGEONS[di].bosses
        if type(bosses) == "table" then
            for bi = 1, #bosses do
                local nid = bosses[bi].npcId
                if type(nid) == "number" and nid > 0 then
                    bossSet[nid] = true
                end
            end
        end
    end

    local okIds, allItems = pcall(lib.Item.GetAllIds)
    if not okIds or type(allItems) ~= "table" then return npcDropCache end

    local getRate = ns.QuestData and ns.QuestData.GetItemDropRate
    for i = 1, #allItems do
        local itemId = allItems[i]
        local drops = lib.Item.Get(itemId, "npcDrops")
        if type(drops) == "table" then
            for di = 1, #drops do
                local nid = drops[di]
                if bossSet[nid] then
                    local list = npcDropCache[nid]
                    if not list then
                        list = {}
                        npcDropCache[nid] = list
                    end
                    local pct = (type(getRate) == "function") and getRate(itemId, nid) or nil
                    list[#list + 1] = { itemId = itemId, dropPct = pct }
                end
            end
        end
    end
    return npcDropCache
end

local function QueryEJInstanceLoot(dungeon)
    if not dungeon then return nil end
    if ejLootCache[dungeon.id] then return ejLootCache[dungeon.id] end

    local res = { byBossNorm = {}, all = {} }
    ejLootCache[dungeon.id] = res

    if type(EJ_SelectInstance) ~= "function" or type(EJ_GetNumLoot) ~= "function" then
        return res
    end
    local idx = BuildEJInstanceIndex()
    local info = idx[NormName(dungeon.name)]
    if not info then return res end

    local prevTier = (type(EJ_GetCurrentTier) == "function") and select(2, pcall(EJ_GetCurrentTier)) or nil
    pcall(EJ_SelectTier, info.tier)
    pcall(EJ_SelectInstance, info.instId)
    if type(EJ_SetLootFilter) == "function" then
        pcall(EJ_SetLootFilter, 0, 0) -- All classes / specs so full boss loot table is visible
    end

    -- Map encounterID -> boss name
    local encNameById = {}
    if type(EJ_GetEncounterInfoByIndex) == "function" then
        local ei = 1
        while ei <= 40 do
            local okE, eName, _, encId = pcall(EJ_GetEncounterInfoByIndex, ei, info.instId)
            if not okE or not encId or ns.IsSecret(encId) then break end
            if type(eName) == "string" and not ns.IsSecret(eName) then
                encNameById[encId] = eName
            end
            ei = ei + 1
        end
    end

    local okN, numLoot = pcall(EJ_GetNumLoot)
    numLoot = (okN and type(numLoot) == "number" and not ns.IsSecret(numLoot)) and numLoot or 0
    local getLoot = (C_EncounterJournal and type(C_EncounterJournal.GetLootInfoByIndex) == "function")
        and C_EncounterJournal.GetLootInfoByIndex or nil

    local seen = {}
    for li = 1, math.min(numLoot, 300) do
        local itemId, encId, name, icon, slot, armorType, link
        if getLoot then
            local okL, lInfo = pcall(getLoot, li)
            if okL and type(lInfo) == "table" and not ns.IsSecret(lInfo) then
                itemId = ns.SafeNumber(lInfo.itemID, 0)
                encId = ns.SafeNumber(lInfo.encounterID, 0)
                name = ns.SafeString(lInfo.name, "")
                icon = lInfo.icon
                slot = ns.SafeString(lInfo.slot, "")
                armorType = ns.SafeString(lInfo.armorType, "")
                link = ns.SafeString(lInfo.link, "")
            end
        elseif type(EJ_GetLootInfoByIndex) == "function" then
            local okL, a, b, c, d, e, f, g = pcall(EJ_GetLootInfoByIndex, li)
            if okL then
                itemId = ns.SafeNumber(a, 0)
                encId = ns.SafeNumber(b, 0)
                name = ns.SafeString(c, "")
                icon = d
                slot = ns.SafeString(e, "")
                armorType = ns.SafeString(f, "")
                link = ns.SafeString(g, "")
            end
        end

        if itemId and itemId > 0 then
            local bossName = encNameById[encId] or "Trash / Chest"
            local bKey = NormName(bossName)
            local dedupKey = tostring(itemId) .. ":" .. bKey
            if not seen[dedupKey] then
                seen[dedupKey] = true
                local entry = {
                    itemId = itemId,
                    name = name,
                    icon = icon,
                    slot = slot,
                    armorType = armorType,
                    link = (link ~= "" and link) or ("item:" .. itemId),
                    bossName = bossName,
                    source = "EJ",
                }
                res.all[#res.all + 1] = entry
                res.byBossNorm[bKey] = res.byBossNorm[bKey] or {}
                res.byBossNorm[bKey][#res.byBossNorm[bKey] + 1] = entry
            end
        end
    end

    if type(prevTier) == "number" and prevTier > 0 then
        pcall(EJ_SelectTier, prevTier)
    end
    return res
end

local function EnrichLootItem(rawItem, npcId)
    local itemId = rawItem.itemId
    if not itemId or itemId <= 0 then return nil end

    local name = rawItem.name
    local link = rawItem.link or ("item:" .. itemId)
    local quality = rawItem.quality or 1
    local iLvl = rawItem.iLvl or 0
    local icon = rawItem.icon
    local slot = rawItem.slot or ""
    local subType = rawItem.armorType or ""

    if C_Item and type(C_Item.GetItemInfo) == "function" then
        local ok, n, l, q, il, _, _, st, _, eqLoc, tex = pcall(C_Item.GetItemInfo, itemId)
        if ok and type(n) == "string" and not ns.IsSecret(n) and n ~= "" then
            name = n
            if type(l) == "string" and not ns.IsSecret(l) and l ~= "" then link = l end
            quality = ns.SafeNumber(q, quality)
            iLvl = ns.SafeNumber(il, iLvl)
            if tex and not ns.IsSecret(tex) then icon = tex end
            if type(st) == "string" and not ns.IsSecret(st) and st ~= "" and subType == "" then subType = st end
            if type(eqLoc) == "string" and not ns.IsSecret(eqLoc) and eqLoc ~= "" and slot == "" then
                slot = (_G and type(_G[eqLoc]) == "string" and _G[eqLoc]) or ""
            end
        else
            -- Request async load from WoW server cache so tooltip & upgrade score populate cleanly
            if type(C_Item.RequestLoadItemDataByID) == "function" then
                pcall(C_Item.RequestLoadItemDataByID, itemId)
            end
        end
    end

    if (not name or name == "") and _G.LibQuestieDB and _G.LibQuestieDB.Item then
        local qn = _G.LibQuestieDB.Item.Get(itemId, "name")
        if type(qn) == "string" and qn ~= "" then name = qn end
    end

    local dropPct = rawItem.dropPct
    if not dropPct and type(npcId) == "number" and npcId > 0 and ns.QuestData and ns.QuestData.GetItemDropRate then
        dropPct = ns.QuestData.GetItemDropRate(itemId, npcId)
    end

    local up = (ns.AutoQuest and ns.AutoQuest.EvaluateItemUpgrade) and ns.AutoQuest.EvaluateItemUpgrade(link) or nil

    return {
        itemId = itemId,
        name = (name and name ~= "") and name or ("Item #" .. itemId),
        link = link,
        quality = quality,
        iLvl = iLvl,
        icon = icon,
        slot = slot,
        subType = subType,
        bossName = rawItem.bossName or "",
        dropPct = dropPct,
        isUpgrade = (up and up.isUpgrade) and true or false,
        upgradeBadge = up and up.badge or nil,
        upgradePct = up and up.diffPct or 0,
        isTank = (up and up.isTank) and true or false,
    }
end

local function SortLootList(list)
    table.sort(list, function(a, b)
        if a.isUpgrade ~= b.isUpgrade then return a.isUpgrade end
        if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
        if (a.iLvl or 0) ~= (b.iLvl or 0) then return (a.iLvl or 0) > (b.iLvl or 0) end
        return (a.name or "") < (b.name or "")
    end)
end

function DungeonData.GetBossLoot(dungeon, boss)
    if not dungeon or not boss then return {} end
    local out = {}
    local seen = {}
    local bNorm = NormName(boss.name)

    -- 1) Native WoW: Forever Encounter Journal loot for this boss
    local ej = QueryEJInstanceLoot(dungeon)
    if ej and ej.byBossNorm then
        local matches = ej.byBossNorm[bNorm]
        if not matches and bNorm ~= "" then
            for k, arr in pairs(ej.byBossNorm) do
                if string.find(k, bNorm, 1, true) or string.find(bNorm, k, 1, true) then
                    matches = arr
                    break
                end
            end
        end
        if type(matches) == "table" then
            for i = 1, #matches do
                local m = matches[i]
                if m.itemId and not seen[m.itemId] then
                    seen[m.itemId] = true
                    local item = EnrichLootItem(m, boss.npcId)
                    if item then out[#out + 1] = item end
                end
            end
        end
    end

    -- 2) QuestieDB drop supplement/fallback (covers quest drops + bosses missing from EJ)
    if type(boss.npcId) == "number" and boss.npcId > 0 then
        local qDrops = EnsureQuestieNpcDropIndex()[boss.npcId]
        if type(qDrops) == "table" then
            for i = 1, #qDrops do
                local qd = qDrops[i]
                if qd.itemId and not seen[qd.itemId] then
                    seen[qd.itemId] = true
                    local item = EnrichLootItem({
                        itemId = qd.itemId,
                        bossName = boss.name,
                        dropPct = qd.dropPct,
                    }, boss.npcId)
                    if item then out[#out + 1] = item end
                end
            end
        end
    end

    SortLootList(out)
    return out
end

function DungeonData.GetDungeonLoot(dungeon)
    if not dungeon then return {} end
    local out = {}
    local seen = {}

    -- Map boss normName -> boss.npcId so EJ items also get drop rates when known
    local npcByNorm = {}
    for bi = 1, #(dungeon.bosses or {}) do
        local b = dungeon.bosses[bi]
        if b and b.name and type(b.npcId) == "number" and b.npcId > 0 then
            npcByNorm[NormName(b.name)] = b.npcId
        end
    end

    -- 1) Native Encounter Journal full dungeon loot
    local ej = QueryEJInstanceLoot(dungeon)
    if ej and type(ej.all) == "table" then
        for i = 1, #ej.all do
            local m = ej.all[i]
            if m.itemId and not seen[m.itemId] then
                seen[m.itemId] = true
                local nid = npcByNorm[NormName(m.bossName)]
                local item = EnrichLootItem(m, nid)
                if item then out[#out + 1] = item end
            end
        end
    end

    -- 2) QuestieDB boss drops for every boss in this dungeon
    local qIdx = EnsureQuestieNpcDropIndex()
    for bi = 1, #(dungeon.bosses or {}) do
        local b = dungeon.bosses[bi]
        local qDrops = (b and type(b.npcId) == "number" and b.npcId > 0) and qIdx[b.npcId] or nil
        if type(qDrops) == "table" then
            for i = 1, #qDrops do
                local qd = qDrops[i]
                if qd.itemId and not seen[qd.itemId] then
                    seen[qd.itemId] = true
                    local item = EnrichLootItem({
                        itemId = qd.itemId,
                        bossName = b.name,
                        dropPct = qd.dropPct,
                    }, b.npcId)
                    if item then out[#out + 1] = item end
                end
            end
        end
    end

    SortLootList(out)
    return out
end
