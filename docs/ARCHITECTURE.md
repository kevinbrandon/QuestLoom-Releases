# QuestLoom architecture

QuestLoom reads the local WoW Forever client and renders guidance in game. It does not accept, abandon, or turn in quests, move the character, or send player data elsewhere. The manifest defines load order. Lua files receive a shared private addon table from WoW. The global `QuestLoomDB` is declared to WoW as per-character SavedVariables.

```mermaid
flowchart LR
    WoW[WoW client APIs] --> Core[QuestLoom event loop]
    QDB[Optional QuestieDB] --> Adapter[QuestieLocations provider]
    Adapter --> Core
    WoW --> Items[QuestItems]
    WoW --> Party[PartyProgress]
    Core --> Router[Router and XP estimates]
    Terrain[Terrain] --> Router
    Gather[Gathering] --> Core
    Core --> XP[XPMonitor]
    XP --> UI[QuestTracker]
    Core --> UI
    Core --> Maps[World map and MinimapOverlay]
    Party --> UI
    Items --> UI
    Core --- Store[(Local per-character state)]
```

| File | Responsibility |
| --- | --- |
| `QuestLoom.lua` | Owns the event loop, coalesces route rebuilds, keeps observed offers, controls the ticker and prepares route state for the tracker and maps. |
| `Router.lua` | Route distances, turn-in weights, bounded route refinement, candidate pickup insertion, encounter sweeps and XP/time estimates. |
| `QuestieLocations.lua` | Checks the Forever provider contract, maps database coordinates to WoW maps, filters eligible pickups and contributes optional turn-in, quest-chain, mob and drop data. |
| `Terrain.lua` | Learns directional outdoor ground paths from sampled movement and plans optional terrain-aware legs. |
| `Gathering.lua` | Tracks personal manual and observed gathering points and inserts optional detours without reordering quest stops. |
| `MinimapOverlay.lua` | Projects world positions into minimap space, clips legs, keeps pin density low and renders known elevation hints. |
| `QuestTracker.lua` | Replacement tracker, options, filters, layouts, themes and display of route and XP state. |
| `PartyProgress.lua` | Reads native quest-party tooltip and quest-log APIs. Distinguishes confirmed shared quests from unavailable details. Does not broadcast party data. |
| `PartyShare.lua` | Queues eligible quest IDs in memory and hands off the selected quest to Blizzard's UI. Does not push offers or accept quests. |
| `QuestItems.lua` | Scans bags and the open personal bank, preserves a last-good bank snapshot, and tracks items for observed abandonments. It only hooks the game's abandon action to observe it. |
| `XPMonitor.lua` | Measures earned XP and active time per waypoint, compares completed quests against estimates and forecasts the next level. |

## Route and coordinate contracts

- A position carries a WoW `mapID` and normalized `x`/`y` in `[0,1]`. When available it also has `continentID`, `worldX`, and `worldY` in yards. QuestieDB uses map percentages, converted in the provider adapter. Do not mix these units.
- Native quest data drives active quests. Game-confirmed offers are stronger evidence than database suggestions. Missing coordinates are handled as unknown rather than fabricated. World and minimap markers share stop order but have different projection and clipping rules.
- A route stop can group several quest IDs. One objective can have a sweep entry, exit and path. Estimates are planning heuristics, not promises about live spawns, drop outcomes, travel time or player performance.
- A QuestieDB integration change belongs in the provider boundary where possible. Its map and drop payloads are documented Lua table strings and are compiled with an empty global environment. This is defense in depth, not isolation from another installed addon, which already runs in the client.

## Saved data and privacy

| Per-character key | What is kept locally |
| --- | --- |
| `options`, `skipped` | Settings, tracker layout, active colors and named local theme copies, and skipped quest IDs. |
| `questGiverElevations`, `gatheringSpawns`, `terrainPaths` | Observed NPC height samples, gathering spots, and outdoor movement samples used for routing. |
| `questInventory` | Last successful personal-bank snapshot (including item counts and slots), remembered quest IDs and observed abandonments. Current bag scan data is held in memory. |
| `xpRun` | Last completed comparison between the route estimate and actual XP/time. |

The client holds current party names and quest progress for display. They are not stored as a party history or sent by QuestLoom. Neither the addon ZIP nor the source snapshot should contain SavedVariables, account files, credentials, or game captures.
