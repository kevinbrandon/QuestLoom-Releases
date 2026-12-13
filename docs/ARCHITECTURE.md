# QuestLoom architecture

QuestLoom reads the local WoW Forever client and renders guidance in game. Players control quest interactions and movement. Optional completion messages use the game’s party chat. The manifest defines load order. Lua files receive a shared private addon table from WoW. The global `QuestLoomDB` is declared to WoW as per-character SavedVariables.

```mermaid
flowchart LR
    WoW[WoW client APIs] --> Core[QuestLoom event loop]
    QDB[Optional QuestieDB] --> Adapter[QuestieLocations provider]
    Adapter --> Core
    WoW --> Items[QuestItems]
    WoW --> Party[PartyProgress]
    Core --> Router[Router and XP estimates]
    Terrain[Terrain] --> Router
    WoW --> Taxi[FlightNetwork]
    Adapter --> Taxi
    Taxi --> Travel[TravelPlanner]
    Travel --> Router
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
| `Profiler.lua`, `ProfilerDashboard.lua` | Opt-in elapsed timings at fixed scope boundaries. Aggregates self and inclusive times, exact maxima and bounded percentile histograms. A per-scope 60-slot ring feeds average and peak series. Only the visible recording dashboard redraws its charts. Timers are measured one slice at a time, excluding time spent waiting for the next timer. |
| `SettingsPanel.lua` | Round movable minimap launcher and native QuestLoom Config category for setup preferences and the profiler. Tabs wrap to fit the Settings canvas. Quick route and tracker settings use the tracker’s own Options menu. |
| `WindowMover.lua` | The opt-in window mover uses Ctrl-only title overlays that leave native hit targets alone when idle. Out-of-combat placement verifies the requested anchor before saving per-character offsets. Bags and the bank rely on Blizzard's open, close and layout notifications instead of individual frame hooks. Pooled bag and confirmation frames have distinct identities. |
| `InventoryFavorites.lua` | Renders Alt-click star buttons in the stock bag slots and stores exact item GUIDs. Holds its own native item locks and adds mouse guards at the merchant and Auction House. The native Clean Up Bags button's `PreClick` releases QuestLoom's locks and enables slot guards during sorting. After bag updates settle, stack counts identify growing stacks that can contain merged favorite items, then locks are reapplied by GUID. Matches destroy confirmations by item GUID and the Sell All Junk confirmation by callback. Favorite bag items skip auction sparkles. [Forever Clean Up Bags button](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml#L360) |
| `BagAuctionHighlights.lua` | Compares stack totals for unbound items in visible bags and personal bank slots using AuctionDB and the native vendor price. Estimates the sale cut and one listing deposit using Forever rates and the saved listing duration. Checks thin quotes against the middle daily minimum and median for the same item key and auction house, using prior priced days. Coalesces inventory, bank page, item-load and price updates without hooking bank panel scripts or item clicks. Reuses decorative textures without doubling the tracker’s quest withdrawal border. Does not read bank snapshots or store price history. |
| `MinimapServices.lua` | Optional pins for inns, flight masters and town services. Reuses native and database locations, deduplicates matching services, and caches projected locations by map and enabled categories. |
| `QuestLoom.lua` | Owns the event loop, coalesces route rebuilds, keeps observed offers, controls the ticker and prepares route state for the tracker and maps. The world map clips each visible leg to the map and spaces its dots by projected distance across terrain bends. With `options.danceOnLevelUp` enabled, `PLAYER_LEVEL_UP` calls the native dance emote outside chat lockdown, battlegrounds, and arenas. |
| `Router.lua` | Quest difficulty and turn-in urgency, route distances, turn-in weights, bounded route refinement, candidate pickup insertion, encounter sweeps and shared timing for XP and gold rates. |
| `GearPlanner.lua` | Builds an in-memory equipment projection when the gear panel opens. Joins quest rewards and objective NPCs against time-sliced QuestieDB indexes. Checks native usability, stats and set membership, then respects hand, unique-category and quest-choice constraints. Recommendations and grey quest upgrade checks preserve worn multi-piece sets. An explicit set-swap preview compares item stats and set counts without scoring set effects or routing the swaps. Optional AuctionDB supplies historical base-item prices. |
| `QuestLootDrawer.lua` | Docks beside the tracker and lazily follows the selected quest at route stop #1 or the live five-player instance. In the open world, target, mouseover, and nameplate updates supply nearby rare and elite creatures with readable NPC IDs. QuestieDB supplies objective sources and recorded loot and rates. The class filter uses native item types and tooltip restrictions. Item requests and restriction checks share a bounded queue while the drawer is open. Dungeon and drop lookups are time-sliced and cancelled when their context changes or the drawer closes. Nearby loot results are cached separately while the drawer is open in the zone. |
| `QuestGold.lua` | Values quest cash and reward stacks in copper using the native quest and item APIs. The router caches fully priced rewards on each candidate for the route pass and retries partial values on the next sort refresh. |
| `QuestieLocations.lua` | Checks the Forever provider contract, maps database coordinates to WoW maps, filters eligible pickups and contributes optional turn-in, quest-chain, mob and drop data. |
| `Terrain.lua` | Chooses an outdoor terrain path, a known bridge or a directional path from sampled movement. |
| `GroundPaths.lua`, `GroundTiles.lua` | Searches packed outdoor walkability masks using the live zone-to-world projection. Shares solved legs with map trails and travel estimates. |
| `Gathering.lua` | Tracks personal manual and observed gathering points and inserts optional detours without reordering quest stops. |
| `MinimapOverlay.lua` | Projects world positions into minimap space, clips legs, keeps pin density low and renders known elevation hints. |
| `Hearthstone.lua` | Learns actual binds and nearby inn confirmations, checks item readiness, and scores candidate inns on request using the route's ground and flight estimates. |
| `FlightNetwork.lua` | Indexes native stations by node ID and bookable tickets by departure and destination. Captures fares at taxi offices and times completed rides. Supplies a versioned snapshot and separate QuestieDB discovery candidates. |
| `TravelPlanner.lua` | Prices directed flights between quest stops, budgets fares across the itinerary, and compares transport with a single ready Hearthstone. Reuses the cached ground walk from the final landing station in its advice. |
| `QuestTracker.lua` | Replacement tracker, options, filters, layouts, themes and display of route and XP state. It masks the stock tracker's opacity while selected, without attempting native Show or Hide during combat. Masking is visual during lockdown and does not alter native mouse controls or quest watches. Releasing the mask restores only opacity QuestLoom changed. Area headings share the numbered stop's map or use the waypoint, a read-only snapshot of the viewed quest POIs, or a single area shared by the remaining QuestieDB objectives or hand-in before falling back to quest categories. Item rows share a dedicated hover tooltip that sizes its left icon from the stock backpack slot at the current UI scale. Coalesced quest log updates detect newly ready quests and pass three-second pulses to the idle fade handler. |
| `PartyProgress.lua` | Reads native quest-party tooltip and quest-log APIs. Distinguishes confirmed shared quests from unavailable details. Does not broadcast party data. |
| `PartyQuestChat.lua` | Registers party chat and quest events when enabled. Tracks each active quest’s ready state in memory, announces transitions, and reads current objective counts for replies. |
| `QuestCompletionVoice.lua` | Watches the local quest log for new ready quests and formats regular or humorous lines for `/say` and native chat narration. Where automatic Say is restricted, it keeps a session queue for a player action. `options.questCompletionVoice` stores the character’s mode. |
| `PartyShare.lua` | Applies the character's share filter to log scans, new pickups and queued offers. Saves a region map ID or dungeon key in `options.partyShareFilter`. Queues missing quests with their log headings and observes native Share clicks to advance. The abandon advisor uses Blizzard's per-quest confirmation and falls back to quest details when needed. |
| `QuestItems.lua` | Scans bags and the open personal bank, preserves a last-good bank snapshot, and tracks items for observed abandonments. Indexes active quest titles by item ID on inventory or quest updates. The native bag tooltip reads that index when the player hovers an item. [Forever tooltip handler](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua) |
| `XPMonitor.lua` | Measures earned XP and active time per waypoint, compares completed quests against estimates and forecasts the next level. |

The party sharing menu uses the tracker's dungeon catalog and matcher. Region matching reads the quest's assigned area from QuestieDB when available, then tries the localized log heading and the native quest map or waypoint. A session-local index maps unambiguous zone headings to map IDs. The region menu scans the current quest log when opened. A filter change retains matching queue entries and invalidates pending callbacks from the previous batch.

The route and tracker use the same effective dungeon filter. The core reads the current five-player instance on world entry and zone changes and keeps automatic focus and any in-dungeon override in memory. On exit, it uses the saved manual selection again. Party sharing keeps its separate filter.

A route rebuild reads the player level and inclusive green range once. Candidates use the cached client quest-specific difficulty when available, with suggested levels from the log, client or QuestieDB as fallback. A linear pass groups accepted stops by turn-in urgency and objective difficulty before geographic merging and route optimization. Each group starts at the previous group’s exit. Moving-player reorders reuse the recorded bands, and the tracker reads the same per-quest entries even when multiple quests share a stop. [Forever quest difficulty API](https://wowaddons.gg/forever-api/C_PlayerInfo#GetContentDifficultyQuestForPlayer) and [quest log API](https://wowaddons.gg/forever-api/C_QuestLog).

XP ordering starts with the best individual rates within each difficulty tier and requotes the approach from each previous quest. A second pass compares up to five quests with known work, rewards, and hand-in locations. It includes the first two ranked quests and fills the window with nearby candidates. An immediate hand-in takes priority. Difficulty tiers and a stop with unavailable estimates bound the search.

The planner scores the same accepted quests in each order. Finishing an objective earns its modeled kill XP and makes its estimated hand-in available for the comparison. The hand-in earns the quest reward. The score is the time to finish and rejoin the next stop plus half the XP-weighted average time at which those rewards arrive. The payout delay keeps a small travel saving from blocking a large, quick reward. Memoization keys the remaining work by each quest's stage and the last exit. It reuses directed terrain and flight quotes and requires a five-second score improvement before replacing the initial sequence. The live route draws hand-ins when the quest log confirms that they are ready.

The abandon advisor indexes quest categories, class masks, skills, specialization and rank requirements by quest ID. It checks outgoing unlocks and explicit chain ancestry, then rechecks the live log header and quest tag on each click. Rows use the quest’s area name or a known quest map.

## Route and coordinate contracts

- A position carries a WoW `mapID` and normalized `x`/`y` in `[0,1]`. When available it also has `continentID`, `worldX`, and `worldY` in yards. QuestieDB uses map percentages, converted in the provider adapter. Do not mix these units.
- Native quest data drives active quests. Game-confirmed offers are stronger evidence than database suggestions. Missing coordinates are handled as unknown rather than fabricated. World and minimap markers share stop order but have different projection and clipping rules.
- A route stop can group several quest IDs. One objective can have a sweep entry, exit and path. Estimates are planning heuristics, not promises about live spawns, drop outcomes, travel time or player performance.
- Accepted quests and suggested pickups share a grey-quest eligibility pass. Class and profession quests, direct unowned wearable reward upgrades, and positive prerequisite paths to known non-grey quests qualify. The cycle-safe unlock index excludes breadcrumbs and active-only links. The gear check prefers active quest rewards from the client and falls back to the shared QuestieDB reward index. Indexes build in timer batches and routing caches decisions and equipment comparisons for the pass.
- The offline compiler `scripts/build_ground_map.py` reads local Forever terrain tiles for the two original continents using CascLib and NumPy. It checks the four surface triangles in each roughly 4.17-yard quad against a 45-degree slope and masks terrain holes and surface water. Only run-length encoded walkability bits ship in the addon. The client decodes up to 96 tiles on demand.
- For displayed route legs, eight-neighbor A* uses a binary heap, an octile distance heuristic and a 96-pop timer slice. The search rejects diagonal corner cuts. It checks line of sight against the grid before collapsing bends or rejoining the path as the player moves. The planner bounds each search to 8,000 expanded cells, queues up to 12 jobs and caches 256 results. Unsolved legs can use recorded paths or the direct estimate. All route candidates can reuse solved legs without issuing new searches.
- Pickup candidates come from current-zone map starts, observed offers, and an optional per-zone QuestieDB index. The route compares each candidate against existing legs using cached travel times per pass. It greedily inserts a bounded number of low-cost pickups while preserving accepted quest order, reserving quest-log space, and respecting manual and at-hand hand-ins. Candidate discovery refreshes on quest changes and after moving across the zone, not on every rendered frame.
- Profession pickup checks cache native skill ranks and recipe knowledge for a route pass. Skill and spell events compare watched requirements, clear stale giver observations when eligibility changes, and use the normal rebuild debounce. Skill gains that don't pass a requirement don't rebuild the route.
- A QuestieDB integration change belongs in the provider boundary where possible. Its map and drop payloads are documented Lua table strings and are compiled with an empty global environment. This is defense in depth, not isolation from another installed addon, which already runs in the client.

## Travel planning

A taxi edge is one ticket the game offered from a specific master. A single ticket can cover several native taxi segments. The edge stores its fare and either an elapsed time from a completed ride or an estimate from its itinerary geometry. Routing requires both stations to be learned and a usable time and fare. Reopening the master's map refreshes its outgoing tickets. QuestieDB adds faction-compatible minimap markers, but neither those nor native undiscovered stations are used for routing. The client's discovery state takes precedence where the sources overlap.

For each planning pass, the planner groups stations by continent, indexes incoming tickets by destination, and caches the walking costs to and from stations. For a new quest destination, a reverse, multi-source Dijkstra search starts from the possible landing stations with the walk to the quest already priced. A binary heap orders stations by elapsed time. The resulting table prices several origins against the same destination. When the fastest connection exceeds the character's funds, a second search keeps alternatives that save copper at the cost of a longer trip. Separate tickets at the same station can be chained, with boarding time and fare charged for each.

For advice, a dynamic program compares the next eight already-ordered route legs. It tracks cumulative seconds and copper in two sets of states, one with the Hearthstone available and one with it used. A cheaper, equally fast state supersedes a more expensive one. Exceptional fare/time trade-offs are capped at 64 alternatives per station or route state set. The walk to a flight master and the walk after landing use the same ground-cost function as the quest route.

An XP recommendation for the next accepted quest can carry through a taxi ride. The native ticket selection must match the recommended departure and destination. Route rebuilds wait for the observed ride to finish. A confirmed landing keeps the same quest action at the head and starts pricing the remaining steps from its exit. An early or unmatched landing, changed action, changed sort, or explicit route override clears that in-memory intent.

Quest order, transit times, and bind advice are estimates. The fare and Hearthstone budget applies across the advice horizon. Route comparisons outside that horizon use leg estimates. The system can only quote recorded tickets, and the bounded search can skip alternatives on very large networks. Missing world coordinates, transport between continents, unobserved flight offers, and live terrain conditions limit the comparisons it can make.

## Saved data and privacy

| Per-character key | What is kept locally |
| --- | --- |
| `options`, `skipped` | Settings, tracker layout, active colors and named local theme copies, optional minimap pin groups and button position, movable window offsets, auction highlight preferences including threshold and listing duration, loot drawer class override, and skipped quest IDs. |
| `questGiverElevations`, `gatheringSpawns`, `terrainPaths` | Observed NPC height samples, gathering spots, and outdoor movement samples used for routing. |
| `hearthstone` | Confirmed bind coordinates and up to 48 game-observed inn locations. Possible QuestieDB sites are queried in memory. |
| `flightNetwork` | Native station coordinates, character unlock state, outgoing ticket fares and itineraries, and estimated or measured ride times. QuestieDB master candidates remain in memory. |
| `questInventory` | Last successful personal-bank snapshot (including item counts, slots and available icon IDs), remembered quest IDs and observed abandonments. Current bag scans and tooltip quest titles are held in memory. |
| `inventoryFavorites` | GUIDs of the item copies and stacks starred on this character. Ownership of native locks lasts for the current UI session. |
| `xpRun` | Last completed comparison between the route estimate and actual XP/time. |

The client holds current party names and quest progress for display. With quest chat enabled, QuestLoom posts the local character’s quest completion or unfinished objectives to the party. The completion and reply state lasts for the session. Neither the addon ZIP nor the source snapshot should contain SavedVariables, account files, credentials, or game captures.
