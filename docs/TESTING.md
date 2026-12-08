# Testing and releasing QuestLoom

Run the four commands in [Contributing](../CONTRIBUTING.md) from the project root. Tests use synthetic WoW data in isolated Lua processes. Review the headless suite before changing a behavior. The suite does not measure line coverage or emulate Blizzard’s combat restrictions, taint, map textures or changes to live server data. See the [release audit](AUDIT.md) for findings about code, privacy and the package boundary.

| Suite | Coverage |
| --- | --- |
| `tests/client.lua` | Manifest load order, native route rebuild and render callbacks, terrain paths and minimap elevation. |
| `tests/flightnetwork.lua` | Native station state and fares, QuestieDB master reconciliation, directional offers, estimated ride times, and measured arrival. |
| `tests/gear.lua` | QuestieDB indexing, objective drops, gear usability, manual slot choices, item stat totals, mutually exclusive rewards, historical auction buyouts and budgeted item loads. |
| `tests/sharing.lua` | Missing-only queue, region and dungeon matching with and without QuestieDB, saved filters, late pickup headers, filter changes between offers, native-click advancement, gamepad handoff and interruption recovery. |
| `tests/hearthstone.lua` | Observed binding and arrival, cooldown and possession, one use per route, inn detour cost, and a return flight that removes a rebind's benefit. |
| `tests/partychat.lua` | Completion transitions, matching linked and typed quests, party channels, unfinished counts, duplicate suppression and chat length. |
| `tests/inventory.lua` | Bag and bank slot counts, last-good snapshots, reloads, active and abandoned quests, no-database matching, bag icons and native bag tooltip titles for shared items. |
| `tests/questiedb.lua` | Absent/incompatible dependencies, map lookup, faction filtering, drop rates and failure of invalid support tables. |
| `tests/routing.lua` | Spawn deduplication, expected sweep volume, terrain-aware XP estimates, turn-in sequencing, and gathering route detours. |
| `tests/tracker.lua` | Tracker and party UI, menus, nearby and dungeon filters, inventory rows, quest review, route numbering, layout, and theme persistence. |
| `tests/travelplanner.lua` | Endpoint cache reuse, transfers, shared fare budget, one ready Hearthstone, cheaper alternate tickets, and discovery on the walk to board. |
| `tests/gold.lua` | Cash, payment quests, vendor choice and stack valuation, pending item data, quoted fares, and net earnings per hour. |
| `tests/xp.lua` | Per-waypoint resets, death and ghost pauses, award ordering, persistence and level forecasts. |
| `tests/test_release.py` | Exact ZIP layout, exclusion of local data, deterministic output, malformed manifest and symlink rejection, and credential-pattern checks. |

## Live WoW Forever smoke check

For each release, record the client build, QuestieDB state, and observed results. For PRs run the rows relevant to the change. If a case has not been run, mark it untested, not passed.

| Area | Check in game |
| --- | --- |
| Clean install and fallback | Install or update using the Forever ZIP. Start on a fresh character with QuestieDB disabled, then test with a compatible separately installed copy. Watch for Lua and blocked-action errors on login and `/reload`. |
| Route and maps | Accept a quest, collect an objective, and turn in. Compare the numbered stop between tracker, world map and minimap. On the world map check the yellow number next to the stock `!` or `?`. On the minimap check that the turn-in number clears the `?`, even toward the rim. Check rotated minimap, zoom, indoor floor hint, trail length 0 and 2, and terrain toggle. |
| Objective areas | Hover a world-map route number over a native objective that has a shaded area. Check the native area and tooltip, hold Shift for the route details, then release it. Toggle **Keep quest area highlights** off and on. Check the minimap tooltip and a world-map turn-in. |
| Nearby accepted objectives | In XP mode, approach a lower-rate solo objective on the way to a higher-rate one. Compare the stop numbers on both maps and the tracker, then choose a manual next stop and check it takes priority. |
| Quest difficulty | Compare the pinned title and tracker rows with the map quest log. Include a ready green turn-in near grey, a yellow objective, an unfinished red quest and a completed red quest. Check route order in XP and Completionist modes, choose a manual override, then level up and check the new colors and stop numbers. |
| Completionist | With nearby objectives and a ready delivery in another zone, enable **Sort → Completionist**. Check that the cheaper sequence stays first and hover the stop for estimated travel saved. Check the same case with a pickup hub and with an in-reach hand-in. Turn in a quest that opens nearby offers and confirm that they can appear despite another active route. Then fill the log or leave the area and verify that the temporary stop clears. Turn Completionist off to restore the original ordering. |
| Pickups along an active route | In Malden's Orchard, keep **Delivery to Silverpine Forest** ready and **Escorting Erland** eligible, with QuestieDB loaded. Approach the orchard around 57.6, 10.5 with pickup interests off. The nearby offer can become the first numbered stop ahead of the Sepulcher delivery. Walk farther away, fill the log, or accept the quest and confirm the pickup disappears when no longer eligible. Try a fixed sort and verify the relative order of accepted quests is unchanged. |
| Hearthstone | Use your Hearthstone normally, including a same-zone cast and a cast through a loading screen. Check whether the addon learns the arrival, suppresses advice on cooldown, and recommends a useful leg once ready. Change inns and verify the obsolete advice disappears. Try the inn suggestion both with and without QuestieDB. Check a return itinerary with a known flight and compare the advice with flight routing enabled and disabled. |
| Flight paths | Open a master's taxi map, run `/ql flights`, then compare the suggested departure, destination, and fare to the game's offer. Inspect the trail on the walk to board and on arrival. Select the suggested flight yourself and check the next quote for a measured time after landing. Repeat with an early landing, a one-way offer, a transfer, and a character who cannot afford the fare. |
| Discovering a station | Walk near an undiscovered station along a quest leg. Check its suggested detour, speak to the master, then confirm the discovery hint clears. With QuestieDB available, compare a database-only site with a native undiscovered point. Reload, switch characters, and check that each retains its own discoveries. |
| Party and combat | In a duo, compare the pinned quest and both players’ counts with the native quest tooltip. Finish the objectives on one character, move apart, add a third member, and take one offline. Check the party summary and named details. Scroll and filter the active row away, then override another quest at the same stop. Check the pinned title and single NOW highlight at minimum tracker width. Enter combat and change zones. Verify real tooltip availability and that showing or restoring the tracker works after combat. |
| Shared with filter | In a party with different shared quests, check multiple players in **Sort → Shared with**. Verify any/all matching, an unchanged sort label and route, and that Nearby still narrows results. Verify the menu refreshes on roster changes and that leaving party members are removed from the selection. |
| Party quest chat | In a duo with the option on for both players, finish a shared quest while the other player still has two incomplete objectives. Check the completion line and the reply against both quest logs, then hand in. Toggle the option off on one character, reload and repeat. Check a party leader’s message and a five-player instance group. |
| Party share queue | In a duo, give both characters one shared quest and leave two shareable quests exclusive to the first. Use `/ql share all`. Verify the single-quest panel, one native Share click per offer, both invitations on the other character, and no offer for the shared quest. Close mid-batch and resume, then try gamepad and combat. |
| Party share filters | Carry shareable quests for two zones and one dungeon. Choose a region in **Party sharing → Share filter**, then start a batch. Switch to the dungeon mid-batch and check the next offer. With auto-queue on, accept a matching quest and a quest elsewhere, then resume. Reload and verify the saved filter. Repeat with QuestieDB disabled and with a collapsed log heading. |
| Abandon advisor | Check that profession and class quests, including a geographically categorized quest with a skill requirement, have no abandon button. Check region and XP on two recommended quests. Click the second row, verify the quest name in Blizzard’s prompt, and cancel. Verify a stale row never opens another quest’s confirmation. |
| Gear planner | Hover both the equipped and proposed item, including a random-enchant variant. Start from equipped gear, select an item by slot and compare **Show stats** totals. Try two mutually exclusive rewards and a two-hander with a retained shield. Check the chosen source and next-stop action. Compare a quoted tradeable item with the faction AHDB scan, then repeat with both optional databases disabled. |
| Inventory and persistence | Open a bank, move a relevant item, close the bank and reload. Confirm last-seen data, no double counts, and handling of an abandoned and reaccepted quest. |
| Personal bank highlights | Split a needed item across two stacks, open the bank and check the gold borders. Hover another banked tracker item, then move the pointer into the bank. Change pages and withdraw a stack. Check that only the intended items glow and that the account bank shows no QuestLoom borders. |
| Quest item hover | Compare the icon on the left of the tracker popup with the same item in the combined backpack and in separate bags. Check that their sizes match and that the quest title and wrapped slot details fit to the right. Hover the bag item for its use text and quest title. Check an item needed by two quests, turn one in, and hover again. |
| Gold priority | Choose **Sort → Gold per hour** with two accepted quests. Expand their rows and compare the payout and time against the quest log. Include a reward choice and check the order again after moving closer to a turn-in. Reload to confirm the selection persists. |
| Ready quest rows | Finish a quest and expand and collapse its Ready summary. Bank a required item and check that its row opens and the item pulses red. Withdraw enough while leaving a spare in the bank. Check that the pulse clears and the row returns to its previous view. |
| Appearance persistence | Change a color and opacity, save a named theme, switch away, and reapply it after `/reload`. Check that a second character starts with no named themes. |
| Idle fade | Enable it in Appearance, close the settings, and move the cursor off the tracker. Confirm it fades after three seconds, restores on hover, stays visible while editing or moving it, and remembers the toggle after `/reload`. |
| XP and gathering | Verify idle, AFK, ghost and waypoint reset behavior. Gather one node and verify its marker is local, and that it survives a reload without becoming a world-map pin. |
| Distribution | On the Forever tab, install from the public repository URL in WowUp. Check that it detects the version and offers an update from an older installation. Verify the manual download independently. |

### Questie coexistence

Repeat the same smoke check on Forever with **QuestLoom alone**, **QuestLoom + QuestieDB**, and **QuestLoom + full Questie with its tracker disabled**. With the third setup, disable **Enable Tracker** in Questie's own Tracker options before testing. Do not change its settings through QuestLoom.

1. Watch a quest with a nearby objective. Note stop #1 on the tracker and both maps. Accept or advance a quest and verify that the route refreshes. Compare the numbered distance with the routed destination.
2. Switch to Blizzard's tracker with `/ql tracker off` and back with `/ql tracker on`. The route should still draw and update during the switch. With full Questie, hover one of its pins and check its tooltip before and after switching.
3. While browsing another zone's world map, trigger a route rebuild and check that the viewed map and Questie's pins remain intact. Inspect a quest and verify that opening the window doesn't change the route or add pins.

The Lua fixtures cover route changes, both overlays, and tracker ownership in the three configurations. Fixtures cannot establish live UI compatibility or taint behavior. Record actual Forever runs separately.

## Release workflow

During the `0.x` beta, use `0.MINOR.PATCH`. Bump the patch for fixes and small compatible improvements. Bump the minor for substantial features or changes to how players use the addon, and reset the patch to zero. Reserve `1.0.0` for the first stable release. Private development commits don't need their own version bump. Never reuse a published version for a different build.

```mermaid
flowchart LR
    Source[Development source] --> Checks[Luacheck and tests]
    Checks --> Build[Package from QuestLoom TOC]
    Build --> Review[Review public snapshot and ZIP]
    Review --> Release[Publish tagged release with Forever ZIP]
    Release --> WowUp[WowUp updates users]
```

Use the TOC version in the Git tag and attach the generated `QuestLoom-<version>-forever.zip` explicitly. The GitHub-generated source ZIP does not have the same install layout. Include release notes and the SHA-256 printed by the packager. The release repo may contain the audited contributor files and tagged snapshots but does not need the private development repository’s history or settings. Review both the public source contents and the actual install ZIP. Credential-pattern tests catch common accidental inclusions, but do not replace human review. The CI workflow does not publish or need a release token.
