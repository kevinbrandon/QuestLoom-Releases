# QuestLoom

QuestLoom is an independent quest-routing addon for WoW Forever. It reduces backtracking between quest objectives, ready turn-ins, and known pickups. It reads the character's live quest list, asks the game for each quest's next waypoint, and groups nearby stops. The ordered route appears as QuestLoom pins and animated dotted trails on the world map and minimap.

## Install

**WowUp (recommended)**. Select **WoW Forever → Get Addons → Install from URL**, then paste this repository URL:

```text
https://github.com/kevinbrandon/QuestLoom-Releases
```

For future updates, right-click QuestLoom in **My Addons** and enable **Auto Update**.

**Manual install**. Download the `-forever.zip` asset and extract the `QuestLoom` folder into `World of Warcraft/_forever_/Interface/AddOns/`. Use the named release asset, not GitHub's source archive. [Latest download](https://github.com/kevinbrandon/QuestLoom-Releases/releases/latest)

Enable **QuestLoom** on the character-select AddOns screen. The tracker appears on the right and starts routing automatically. QuestieDB is optional. [Report a bug](https://github.com/kevinbrandon/QuestLoom-Releases/issues)

### Using Questie alongside QuestLoom

- **QuestLoom alone** uses the game's quest markers and confirmed offers. Questie and QuestieDB are not required.
- **QuestLoom with QuestieDB** adds database-assisted locations, possible pickups, and known quest links. Install the Forever QuestieDB addon separately.
- **QuestLoom with full Questie** uses QuestLoom for the tracker and numbered route while Questie supplies its own map pins and tooltips. In **Questie Options → Tracker**, turn off **Enable Tracker** and let its UI reload. Leave Questie's map icons and tooltips on if you use them. QuestLoom does not change any Questie settings. If the minimap feels busy, turn off **Show quest pickup and turn-in pins** and any gathering pins you don't need in QuestLoom Options. The numbered route and trail will still draw. [Questie's Tracker settings](https://github.com/Questie/Questie/blob/master/Modules/Options/TrackerTab/QuestieOptionsTracker.lua)

`/ql tracker off` restores Blizzard's tracker without stopping QuestLoom's route. Click the **QuestLoom** return button or use `/ql tracker on` to switch back.

## How routing works

It is class- and race-independent: it uses the quests your character actually has rather than a fixed route for one starting zone. Profession quests are included automatically whenever they are in your quest log and expose a game-provided waypoint; there is no separate profession toggle. Numbered QuestLoom pins and animated dotted route trails appear on the world map and minimap. The route panel names the next stop.

**Route order** balances straight-line travel with getting ready turn-ins done sooner. QuestLoom remembers offers shown by quest givers for 20 minutes and adds pickups that fit along the route when your quest log has room. Hover over the next stop to see the quests grouped there. Turning in or accepting a quest triggers a rebuild, and follow-ups enter the route as the game reveals them. Terrain, travel services, and XP rewards are outside the distance calculation.

Pickup routing favors stops that offer several quests for a similar detour. With no active waypoints, QuestLoom can link several nearby quest givers into a short pickup route and update it as you move.

Route order puts the closest ready turn-in within 30 yards first and updates as you approach one. Pickups and turn-ins share a stop only when their waypoints are within 8 yards.

With QuestieDB enabled, **Route order** and **XP per minute** look for nearby groups of normal mobs that count toward unfinished kill objectives or drop a required item. They compare the time to reach and sweep each pocket, accounting for combat against mobs of different levels and for repeat passes if there aren't enough recorded locations nearby. Nearby or overlapping records count as one potential encounter per pass. A route pin marks the start of a sweep and its animated trail shows a few bends, not a pin for each recorded spawn. When a sweep isn't supported, the original lower-level mob and native waypoint fallbacks still apply.

The standalone [QuestieDB addon for Forever](https://github.com/Questie/QuestieDB/releases) is optional. When enabled, it supplies ready turn-in locations if the game has no usable waypoint. For elite targets, the game's waypoint takes precedence over historical sightings. **Route order** and **XP per minute** can suggest pickups in the current zone using known level, faction, class, and quest-chain requirements. **Possible pickup** means the database suggests the quest and the game has yet to confirm the offer. Confirmed offers take priority. QuestLoom focuses database suggestions on ordinary zone quests and omits offers with special requirements it can't verify.

Database suggestions include quests up to four levels above your character. Item hand-ins can also appear when you already carry the required item. In Undercity, bringing a book to its librarian is suggested only while you carry it. Library milestone rewards appear after the game offers them. These filters update when you level or gain or lose a relevant item. Confirmed offers and accepted quests use the game’s availability.

## Controls

- `/ql start` — start routing quests
- `/ql stop` — pause routing and hide QuestLoom route pins and trails until you resume
- `/ql rebuild` — clear skipped stops and recalculate
- `/ql next` — skip the current stop
- `/ql party` — open the tracker to see shared quest progress
- `/ql share`, `/ql share all` — open the next queued quest to share or queue your shareable active quests
- `/ql items` — view quest items in your bags and personal bank
- `/ql review` — review candidates to abandon and see what protects the other quests
- `/ql xp reset` — reset the waypoint XP meter and clear its last estimate check
- `/ql tracker on`, `/ql tracker off` — switch between QuestLoom and Blizzard's tracker
- `/ql reset-skips` — allow previously skipped quest stops again
- `/ql show`, `/ql hide`, `/ql` — expand, collapse, or toggle the tracker

Open **Options → Route & map** to include dungeon quests or toggle nearby quest pickups and turn-ins on the minimap. The minimap shows up to six extra quest pins, favoring turn-ins over pickups and confirmed pickups over possible ones. Gold plus signs are confirmed pickups, lavender plus signs are possible pickups, and green question marks are turn-ins. Numbered pins and animated trails mark the route. QuestieDB spawn locations still help plan the route but aren't drawn as separate pins. Hover over a marker for details. Both settings are saved per character.

Click the padlock to unlock the tracker. Drag the title bar to move it, or drag either bottom corner to resize it. QuestLoom remembers the position and size per character. Lock it again to prevent accidental changes. The minus button collapses the tracker. The arrow icons recalculate the route or skip its next stop. Click a quest name to open the game's quest details. Hover over it or its **With** line for detailed party progress. The cyan bar marks the next route stop. If you switch to the game's tracker with `/ql tracker off`, the **QuestLoom** button beside the tracker area switches back. Tracker visibility changes that WoW blocks during combat apply when combat ends.

Open **Options → Appearance** to pick a tracker theme. **QuestLoom** keeps the transparent background, **Hearthlight** uses warm copper and parchment tones, and **Moonlit** uses cool blues and lilac. Click any swatch to change the background, accent and next stop, quest titles, main or secondary text, completed objectives, or pickup colors. The opacity slider affects only the background. Changes preview immediately and are saved per character. To keep a named copy of the current colors and opacity, enter a name and click **Save theme**. Reapply it from the **Theme** menu, or remove it with **Remove saved theme**. Later edits don't change saved copies. If you switch from a custom palette to a preset, **Restore custom theme** brings your palette back. **Reset to default** restores the original transparent theme without deleting saved themes. Class and profession colors still identify their respective players and gathering stops.

Enable **Fade tracker when not hovered** to dim the entire tracker to 25% after three seconds away. Hover over it to restore full visibility. This setting is off by default and saved per character, separately from themes and background opacity.

The list normally shows watched quests and active quests you share with your party. Shared quests show a small portrait beside each teammate's class-colored name. WoW may only expose progress for nearby teammates. The **Sort** menu orders both the list and the route's waypoints. **Route order** uses QuestLoom's optimizer and includes eligible pickups. Quest log order, distance, quest name, and number of teammates order active quests by the chosen priority. **Nearby** shows all active quests within your chosen radius, even if unwatched. Set it under **Options → Nearby range**. The default is 1,000 yards, and it filters the list without changing the route. Local dungeon quests can still appear if their distance is unknown. Sort, range, and filter preferences are saved per character.

Open the **Sort** dropdown, then **Shared with** to check one or more current party members. By default, a quest is shown if it's confirmed for any selected teammate. Turn on **Require all selected** to see only quests everyone you checked shares with you. The filter works with Nearby and dungeon filters without changing your sort, route, or map numbers. Click the active filter above the list or choose **Clear selection** to reset it. Members are removed from the selection when they leave, and a reload clears the entire selection.

Turn on **Sort → Completionist** to put ready turn-ins first, then quests with recorded objective progress, then other accepted quests. Your selected sort still orders each group. If a hand-in is near two or more eligible pickups, QuestLoom can send you to an isolated hand-in first when it takes roughly the same time to reach. Before crossing into a pickup hub's zone, it can also slot in a nearby solo objective in the zone you're leaving when the detour is small. It checks recent game-confirmed offers and possible QuestieDB offers, including in other zones. Hover the route for the reason. A hub hand-in already within reach still goes first if it leads your selected sort.

The tracker follows the resulting route numbers. While there are accepted quests with waypoints in the route, new pickup stops and gathering detours wait. Map interests still follow your display settings. Dungeon focus, list filters, and **Make next stop** work as before. The option is off by default and saved per character.

Under **Options → Quest tools → Party sharing**, enable **Auto-queue newly accepted quests** to queue shareable quests you pick up while in a party. Use **Queue active quests** for quests you already have. **Open next to share** or `/ql share` hands off one quest at a time. Click Blizzard's **Share** button in the quest log to send the offer. On gamepad, the command names the quest so you can open it yourself. The queue clears when you leave the party or reload. QuestLoom never sends the offer or accepts incoming quests for you.

The number before a quest title matches its stop on the world map and minimap, even when the list is sorted differently. Quests at a shared stop use the same number and distance. A numbered row shows straight-line distance to the routed stop, not to Blizzard's quest marker. Hover the quest for the game-marker distance when it differs. **Nearby** and the distance sort still use the game distance first, with a waypoint fallback. The next-stop header gives one short routing reason. Hover it for the quest list and any XP, terrain or route tradeoffs.

Right-click a quest row to **Inspect quest**. It shows the routed target, its source, alternatives with usable coordinates, and known QuestieDB prerequisite links when available. A historical mob sighting is not a live spawn. **Prefer game marker** saves a per-character preference for that quest and uses the game's marker whenever available. **Make next stop** moves the current stop to the front without changing your sort or filter. Both buttons turn into clear actions. The next-stop override also clears if you skip it, pause the route, or the quest's current action drops out of the route. Opening the inspector does not change the route or add map pins.

Routed quest offers also appear in the list with their waypoint number and a **Pick up quest** description. Pickup-only pins have a stock **!** on the world map and a **+** next to the number on the minimap. **Possible pickup** means the offer comes from QuestieDB and hasn't been confirmed in game. If you're standing at the pickup, its minimap number sits beside your player arrow so it stays visible.

A numbered **+** can also mark a required item interaction for a quest you already have. On the minimap, its dark badge sits beside the target so Blizzard's marker doesn't cover it. The trail still points to the interaction itself. For **Proving Allegiance**, QuestLoom routes to the Crate of Candles before the fight, then to Lillith's table once the candle is in your bags.

On the minimap, **↑** or **↓** beside a quest pin means the destination is at least four yards above or below you. **2F** means the quest giver is known to be upstairs, but QuestLoom cannot compare heights. Hover over the pin for details. QuestLoom can record heights during quest-giver interactions, but most database waypoints are 2D. Unknown heights stay unmarked. The indicator does not route you to stairs.

**Options → Route & map → Trail length** controls how far the animated trail goes on both maps. The default shows the next two legs, from you to stop 1 and then to stop 2. Choose **No trail**, any count from 1 to 10, or **All legs**. Terrain bends and spawn sweeps stay with their leg. Numbered pins and route order are unchanged.

On the world map, the game's **?** marks a routed turn-in with its yellow stop number alongside. World-map symbols and numbers stay compact when you zoom in. On the minimap, the yellow turn-in number is offset so it doesn't cover the game's icon. Cross-zone legs draw up to the map edge, even when the other stop is outside the zone you're viewing. Choose **All legs** to preview later stops. The trail is an approach guide and may not follow roads, stairways, or elevators.

**Options → Dungeon filter** focuses the tracker, quest route and quest minimap pins on one five-player dungeon. The list includes matching unwatched quests and quests without waypoints. Dungeon focus overrides **Nearby** and the general **Include dungeon quests** setting without changing those preferences. It also leaves gathering detours out of the quest route. When inside a dungeon, **Current dungeon** selects it. Click the dungeon name above the list and choose **All quests** to clear the filter. Dungeon selection is saved per character.

**XP per minute** orders active stops by expected quest and kill XP divided by estimated time from where you are. It can put two tightly clustered quest givers ahead of the active route when you have room in your quest log. It favors confirmed offers, multiple pickups at the same stop, and pickups that use the same targets as upcoming quests. Different known givers have separate stops, even when they overlap on the 2D map. Known indoor locations can include directions such as the upstairs giver in Brill. Database-only offers are labeled **Possible pickup**. A ready turn-in within 30 yards can take priority. Individual estimates don't include XP from unaccepted quests, and accepting one recalculates the route.

When a ready turn-in leads the XP route, QuestLoom also checks nearby solo objectives that hand in around the same spot. It compares going to town now and coming back out with finishing up to two nearby quests and making one trip to town, using the same quest work and terrain-aware travel in both orders. A ready hand-in within reach still comes first. The tracker shows **Shared hand-ins** when the combined trip wins. Hover over it or its route pins to see both time estimates. Future hand-ins are used for comparison but aren't put on the map until the objectives are complete.

A confirmed local delivery or a likely quick delivery unlocked by that turn-in can make town first worthwhile. QuestLoom checks the earlier payout and prices the time to get back to the nearby objectives too. It only uses those deliveries when it knows both NPC locations, the eligibility checks pass, and the reward estimate is available. Hover over **Quick follow-up** to see why it takes priority. A possible unlock isn't drawn as an available quest or included in the individual quest estimates.

In the **XP per minute** view, the **Actual** line shows earned XP per minute and active time for the current waypoint. XP and time start at zero when the next waypoint changes, including when you move from a quest objective to its turn-in. The rate starts after 15 active seconds. The clock pauses while you're dead or running back as a ghost. It also excludes long idle stretches, AFK, and loading time. Use **Options → XP tracking** to pause or reset the meter without stopping the route.

The line below **Actual** estimates how much active play is left until your next level at your current measured pace. It shows XP remaining while a new waypoint is warming up or the measured rate is zero. The forecast is not a real-world countdown, and it stays frozen while the meter is paused.

Hover over **Actual** to compare the last measured quest run with its original estimate. The last completed check is saved per character and stays available when the waypoint resets. QuestLoom checks rated quests followed as the next stop through turn-in. If you switch to another quest or turn in another quest first, it drops that comparison. Actual XP includes any kill bonuses, exploration, or other incidental XP gained during the run. These checks show how the estimate did without changing route priorities.

Hover over the next active quest stop or a route pin to see the expected kills, drops per first pass, and the quest/kill XP split. The sweep model uses QuestieDB's historical or corrected drop rates when available and labels an assumed 25% rate when no estimate is provided. Recorded locations indicate where mobs can be, not what's currently alive. Combat pace, repeat-pass delays, and level-based kill XP are approximate. Party kill XP uses a simple per-player split. The model doesn't account for rested XP, other bonuses, unmapped terrain, or competing players. Ready turn-ins only need travel and hand-in time. Group and dungeon work do not use the solo sweep model, and stops with no usable route or turn-in remain unranked.

Under **Options → Route & map**, QuestLoom can use mapped and recorded ground paths for the route and XP-per-minute travel estimates. Hillsbrad Foothills has one starter crossing traced from the in-game map, the bridge southeast of Tarren Mill. The crossing and river outline are approximate. While routing, QuestLoom also learns from normal outdoor ground travel, in the direction you actually went. It skips swimming, flight, taxis, falling, indoor areas, instances, and gaps that look like a teleport. Learned paths stay in this character’s saved data. Turn off **Learn from my ground travel** to stop recording without losing existing paths, or turn off **Use known ground paths** to use direct lines.

Hover over a stop to see whether its incoming leg uses the mapped bridge, a recorded ground path, or a direct-line estimate. Individual quest sweeps stay on the same side of the mapped river where possible. Ground paths can still have short unverified approaches, and QuestLoom does not yet know the full road network, cliff edges, or cave entrances. Unknown areas keep the direct estimate.

**Options → Quest tools → Review quest log** checks active quests, including unwatched ones, against the Forever QuestieDB chain data. It protects known class, dungeon and raid quests, and follows prerequisites and breadcrumbs to name the protected quest ahead. It also holds quests with progress, items already collected, or links that warrant a manual check. It lists verified quests with no known follow-ups or recorded progress as candidates, lowest reward XP first. Unknown quests aren't recommended, and nothing is abandoned automatically. The review can't verify requirements or rewards missing from the database.

Recognized items appear under their quests with bag and bank counts. Hover an item for the exact bag or bank slot. Visit a banker to capture your first bank scan. When an active quest needs something in the bank, QuestLoom shows how many to take after counting what you already carry. Click **Bank** to show only quests with pickups, including unwatched or distant quests. Click **Back** to restore your previous list or **Nearby** to switch directly to nearby quests. This filter doesn't change the route. Bank locations are marked **last seen** in the tooltip when the bank is closed. Use `/ql items` or **Options → Quest tools → Quest items in bags and bank** to check all recognized items, including quest starters that don't belong to an active quest. QuestLoom doesn't withdraw anything for you.

**Abandoned quest items** is a collapsible section below the quest list. Jump there from **Options → Quest tools → Abandoned quest items**. It groups leftover items by quests QuestLoom observed you abandoning, shows their bag and bank counts, and marks any item also used by an active quest. Older abandonments are not inferred from your inventory. Re-accepting a quest removes its abandonment record.

**Options → Gathering** controls your character’s own gathering spots on the minimap. QuestLoom records your approximate position when you successfully gather herbs or ore. To save a spot by hand, stand where you want the pin and choose **Mark herb here**, **Mark vein here**, or **Mark fishing spot here**. The profession filters apply to pins and detours. Spots are saved per character and can be empty on a return visit.

Enable **Add gathering detours** to add up to three gathering stops near the upcoming quest route. Herbalism is green, mining is orange, fishing is violet, and quest legs are cyan. Quest stops keep their existing order and a nearby ready turn-in stays first. Reaching a gathering waypoint advances the route. Use Skip to bypass a node or turn off detours to restore the direct route. QuestLoom estimates detours using straight-line distance.

QuestLoom reads quest and map state and can open the game's UI on request. It does not send quest offers, accept or turn in quests, move the character, or cast abilities. The addon targets WoW Forever's interface `16001`.

## Development

See [Contributing](CONTRIBUTING.md) for local checks and pull request guidelines, [Architecture](docs/ARCHITECTURE.md) for how the addon works, and [Testing](docs/TESTING.md) for the headless suites and live-client checks. These contributor files are in the source repository, not the install ZIP.

## Branding

If you distribute a modified fork, please use your own name and logo so players can tell your build apart from QuestLoom. This is a branding request, not a condition of the GPL.

## License

Copyright © 2026 QuestLoom contributors.

QuestLoom is free to download and is licensed under the [GNU General Public License v3.0 only](LICENSE) (`GPL-3.0-only`). The downloadable addon includes its readable Lua source.

[QuestieDB](https://github.com/Questie/QuestieDB) is an optional, separately installed addon with its own licensing terms. QuestLoom reads its public Lua API at runtime and does not redistribute QuestieDB or its database.
