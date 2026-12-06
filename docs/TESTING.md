# Testing and releasing QuestLoom

Run the four commands in [Contributing](../CONTRIBUTING.md) from the project root. Tests use synthetic WoW data in isolated Lua processes. Review the headless suite before changing a behavior. The suite does not measure line coverage or emulate Blizzard’s combat restrictions, taint, map textures or changes to live server data. See the [release audit](AUDIT.md) for findings about code, privacy and the package boundary.

| Suite | Coverage |
| --- | --- |
| `tests/client.lua` | Manifest load order, native route rebuild and render callbacks, terrain paths and minimap elevation. |
| `tests/inventory.lua` | Bag and bank slot counts, last-good snapshots, reloads, active and abandoned quests, and no-database matching. |
| `tests/questiedb.lua` | Absent/incompatible dependencies, map lookup, faction filtering, drop rates and failure of invalid support tables. |
| `tests/routing.lua` | Spawn deduplication, expected sweep volume, terrain-aware XP estimates, turn-in sequencing, and gathering route detours. |
| `tests/tracker.lua` | Tracker and party UI, menus, nearby and dungeon filters, inventory rows, quest review, route numbering, layout, and theme persistence. |
| `tests/xp.lua` | Per-waypoint resets, death and ghost pauses, award ordering, persistence and level forecasts. |
| `tests/test_release.py` | Exact ZIP layout, exclusion of local data, deterministic output, malformed manifest and symlink rejection, and credential-pattern checks. |

## Live WoW Forever smoke check

For each release, record the client build, QuestieDB state, and observed results. For PRs run the rows relevant to the change. If a case has not been run, mark it untested, not passed.

| Area | Check in game |
| --- | --- |
| Clean install and fallback | Install or update using the Forever ZIP. Start on a fresh character with QuestieDB disabled, then test with a compatible separately installed copy. Watch for Lua and blocked-action errors on login and `/reload`. |
| Route and maps | Accept a quest, collect an objective, and turn in. Compare the numbered stop between tracker, world map and minimap. On the world map check the yellow number next to the stock `!` or `?`. On the minimap check that the turn-in number clears the `?`, even toward the rim. Check rotated minimap, zoom, indoor floor hint, trail length 0 and 2, and terrain toggle. |
| Completionist | With a ready turn-in, a started objective, and an untouched quest, enable **Sort → Completionist**. Check the route and list order, change Sort, and confirm that new pickups and gathering detours wait. Compare a hand-in near several eligible pickups with an isolated hand-in in another zone at a similar distance. Check the tooltip evidence and that a hand-in already within reach still leads if Sort puts it first. Turn the option off to restore the original ordering. |
| Party and combat | Group with another character on the same quest. Check names, portraits and progress at close range and after moving away. Enter combat and change zones. Verify real tooltip availability and that showing or restoring the tracker works after combat. |
| Shared with filter | In a party with different shared quests, check multiple players in **Sort → Shared with**. Verify any/all matching, an unchanged sort label and route, and that Nearby still narrows results. Verify the menu refreshes on roster changes and that leaving party members are removed from the selection. |
| Party share queue | Enable auto-queue, accept a shareable quest while in a party, and check that no invitation appears until you click Blizzard's **Share**. Try **Open next to share** out of combat with keyboard/mouse and verify the selected quest, then check the manual gamepad handoff and that leaving the party clears the queue. |
| Inventory and persistence | Open a bank, move a relevant item, close the bank and reload. Confirm last-seen data, no double counts, and handling of an abandoned and reaccepted quest. |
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
