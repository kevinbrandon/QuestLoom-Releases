# QuestLoom

QuestLoom is an independent quest-routing addon for WoW Forever. It reduces backtracking between quest objectives, ready turn-ins, and known pickups. It reads the character's live quest list, asks the game for each quest's next waypoint, and groups nearby stops. The ordered route appears as QuestLoom pins and animated dotted trails on the world map and minimap.

## Install

**WowUp (recommended)**. Select **WoW Forever → Get Addons → Install from URL**, then paste this repository URL:

```text
https://github.com/kevinbrandon/QuestLoom-Releases
```

For future updates, right-click QuestLoom in **My Addons** and enable **Auto Update**.

**Manual install**. Download the `-forever.zip` asset and extract the `QuestLoom` folder into `World of Warcraft/_forever_/Interface/AddOns/`. Use the named release asset, not GitHub's source archive. [Latest download](https://github.com/kevinbrandon/QuestLoom-Releases/releases/latest)

On the character-select AddOns screen, look for the gold thread question mark and enable **QuestLoom**. The tracker appears on the right and starts routing automatically. QuestieDB is optional. [Report a bug](https://github.com/kevinbrandon/QuestLoom-Releases/issues)

### Using Questie alongside QuestLoom

- **QuestLoom alone** uses the game's quest markers and confirmed offers. Questie and QuestieDB are not required.
- **QuestLoom with QuestieDB** adds database-assisted locations, possible pickups, and known quest links. Install the Forever QuestieDB addon separately.
- **QuestLoom with full Questie** uses QuestLoom for the tracker and numbered route while Questie supplies its own map pins and tooltips. In **Questie Options → Tracker**, turn off **Enable Tracker** and let its UI reload. Leave Questie's map icons and tooltips on if you use them. QuestLoom does not change any Questie settings. If the minimap feels busy, turn off **Show quest pickup and turn-in pins** and any gathering pins you don't need in **QuestLoom Config → Minimap**. The numbered route and trail will still draw. [Questie's Tracker settings](https://github.com/Questie/Questie/blob/master/Modules/Options/TrackerTab/QuestieOptionsTracker.lua)

`/ql tracker off` restores Blizzard's tracker without stopping QuestLoom's route. Click the **QuestLoom** return button or use `/ql tracker on` to switch back.

## How routing works

It is class- and race-independent: it uses the quests your character actually has rather than a fixed route for one starting zone. Profession quests are included automatically whenever they are in your quest log and expose a game-provided waypoint; there is no separate profession toggle. Numbered QuestLoom pins and animated dotted route trails appear on the world map and minimap. The route panel names the next stop.

**Route order** balances travel with getting ready turn-ins done sooner. QuestLoom remembers offers shown by quest givers for 20 minutes and adds pickups that fit along the route when your quest log has room. Hover over the next stop to see the quests grouped there. Turning in or accepting a quest triggers a rebuild, and follow-ups enter the route as the game reveals them. Travel estimates can use known ground paths and affordable flight paths.

Pickup routing favors stops that offer several quests for a similar detour. With no active waypoints, QuestLoom can link several nearby quest givers into a short pickup route and update it as you move.

When your general-purpose bags are full or likely to fill during the next five stops, QuestLoom can add a vendor to the route. It estimates new stacks from remaining kills, quest items and gathering stops, then compares how much travel each usable vendor would add. QuestieDB supplies vendor locations, and QuestLoom remembers merchants you open in game. Favorite items and active quest items are excluded when checking whether a sale can free a slot. The route updates when you make room in your bags.

**QuestLoom Config → Travel → Vendor stops for bag space** is on by default. The vendor appears in the tracker and on both maps. You choose which items to sell. Use the tracker's **Next** button or `/ql next` to skip the vendor.

Under **Options → Professions**, check the professions you want to route to recipe vendors for. Use the character checkboxes to include same-realm alts or exclude the character you’re playing. Open each character’s profession windows once to scan their recipe lists. In **Characters bank and inventories → View recipes**, hover a recipe for its result, materials per craft, and known requirements. The tooltip compares material quantities with the selected character’s saved bags and bank. Search by recipe or profession name.

QuestLoom puts nearby recipe vendors on your route when they sell a missing recipe for one of the selected characters’ professions. A short visit can come before a distant turn-in or Hearthstone trip. It checks learned recipes and saved copies in bags and personal banks. The map pin lists the recipes and who needs them. Catalog locations may need a stock check, and opening a merchant records its own listings and prices. You buy recipes from the merchant yourself. Click **Next** to skip that merchant or use `/ql reset-skips` to reconsider it.

With a ready Hearthstone, **XP/min** and **Route** can combine selling and nearby ready turn-ins into one trip to your bind. QuestLoom compares the travel time, including any known return to the same town for upcoming objectives. With QuestieDB, both sorts can also account for up to two successive follow-ups with known locations and satisfied prerequisites. The game still confirms each offer and marks it on the route once available. **XP/min** can bring a short accepted objective forward when you already pass it on the way to a later stop.

Route order puts the closest ready turn-in within 30 yards first and updates as you approach one. Pickups and turn-ins share a stop only when their waypoints are within 8 yards.

**Nearest first** orders accepted quests using the waypoint QuestLoom routes to when its distance is available. The game's marker can point to a different location, so its distance appears separately in the quest tooltip when it differs.

The tracker groups quests and pickups by the region or dungeon of their next waypoint. Without a usable waypoint it tries the game's visible objective marker, or a single destination for the remaining objectives or ready hand-in from QuestieDB, before falling back to the quest's assigned area. Use **Area** to check one or more locations. Choose **All areas** or uncheck the last selection to clear the filter. Choices come from the quests and pickups already in your tracker view. The filter combines with **Nearby** and party filters, and the route keeps its original stop numbers. Within each header, the selected sort still applies. An area that leaves the list drops out of the selection.

With QuestieDB enabled, **Route order**, **XP per minute** and **Gold per hour** look for nearby groups of normal mobs that count toward unfinished kill objectives or drop a required item. They compare the time to reach and sweep each pocket, accounting for combat against mobs of different levels and for repeat passes if there aren't enough recorded locations nearby. Nearby or overlapping records count as one potential encounter per pass. A route pin marks the start of a sweep and its animated trail shows a few bends, not a pin for each recorded spawn. When a sweep isn't supported, the original lower-level mob and native waypoint fallbacks still apply.

The standalone [QuestieDB addon for Forever](https://github.com/Questie/QuestieDB/releases) is optional. When enabled, it supplies ready turn-in locations if the game has no usable waypoint. For elite targets, the game's waypoint takes precedence over historical sightings. Every sort considers pickups in your current zone and zones with planned stops. QuestLoom uses offers you've seen, quest starts the game exposes on the map, and eligible QuestieDB entries. **Possible pickup** means the database suggests the quest and the game has yet to confirm the offer. A stock minimap **!** isn't necessarily exposed as a quest start with coordinates. With **Automatic** difficulty, grey quests stay in the tracker when watched. They qualify for route stops or pickup suggestions if they unlock a known non-grey quest, directly reward a wearable item-level upgrade, or are class or profession quests. The quest inspector explains why an accepted grey quest was kept or left off.

Database suggestions include quests up to four levels above your character. Item hand-ins can also appear when you already carry the required item. In Undercity, bringing a book to its librarian is suggested only while you carry it. Library milestone rewards appear after the game offers them. These filters update when you level or gain or lose a relevant item. Confirmed offers and accepted quests use the game’s availability.

Profession and Camping pickups use your learned skills and the quest’s recorded prerequisites. Learning or unlearning a profession, reaching a required skill level, or learning a relevant recipe refreshes nearby suggestions without a reload.

## Controls

- `/ql options` — open the tracker’s quick settings menu
- `/ql config` — open the native QuestLoom Config panel
- `/ql windows` — enable Ctrl-drag for supported game windows
- `/ql start` — start routing quests
- `/ql stop` — pause routing and hide QuestLoom route pins and trails until you resume
- `/ql rebuild` — clear skipped stops and recalculate
- `/ql next` — skip the current stop
- `/ql guild` — find guildmates by shared BattleTag, profession, zone, or XP progress
- `/ql party` — open the tracker to see shared quest progress
- `/ql party debug` — copy the recent party proposals and the leader's itinerary
- `/ql share`, `/ql share all` — resume sharing or check all quests matching your party share filter
- `/ql say` — open the queued sayings in Funny mode or post the next Standard completion
- `/ql items` — view quest items in your bags and personal bank
- `/ql abandon` or `/ql review` — see candidates to drop, the reasons to keep other quests, and open a candidate’s quest details
- `/ql gear` — compare a hypothetical loadout and choose a quest for an upgrade
- `/ql hearth` — suggest an inn for the current route
- `/ql flights` — list the learned flight paths recorded for this character
- `/ql xp reset` — reset the waypoint XP meter and clear its last estimate check
- `/ql profile start`, `/ql profile stop` — time addon work and open a copyable report
- `/ql errors` — copy or clear the latest blocked UI actions that WoW attributed to QuestLoom
- `/ql tracker on`, `/ql tracker off` — switch between QuestLoom and Blizzard's tracker
- `/ql reset-skips` — allow previously skipped quest stops again
- `/ql show`, `/ql hide`, `/ql` — expand, collapse, or toggle the tracker

Click **Options** on the QuestLoom tracker to change nearby range, dungeon focus, trail length, or other settings you use while questing.

Click the round QuestLoom button on the minimap to open **QuestLoom Config** inside WoW’s AddOns settings. Use Config for minimap pins, appearance, travel preferences, gathering professions, and the profiler. Drag the button around the minimap rim to move it. You can hide it in the **Minimap** tab and still open Config with `/ql config`.

Turn on **QuestLoom Config → Windows → Enable movable windows**, Ctrl-click the QuestLoom minimap button, or type `/ql windows`. Outside combat, **Ctrl-drag the title bar** of your bags, windowed world map, or another supported dialog. Right-clicking the minimap button also enables window moving. Disable **Enable movable windows** to temporarily restore Blizzard's layout, or use **Reset window positions** to forget your placements. The full-screen map is not moved. If a window won't move, run `/ql windows status` with it open.

**Inventory favorites**. Open Blizzard's bags, hold **Alt**, and click the star in an item's upper-left corner. The gold star marks that copy or stack and is saved per character. Use favorites normally from the action bar or right-click them in your bags while shopping windows are closed. QuestLoom guards pickup, delete confirmations, and Blizzard's merchant and Auction House sale controls. **Clean Up Bags** can sort starred items, and protection follows moved items and stacks that absorb favorite items. Hold **Alt** and click the gold star again for manual movement or sale. If you favorite a vendorable gray item, **Sell All Junk** is blocked while you carry it, and you can still sell other items individually. [WoW mouse click passthrough](https://warcraft.wiki.gg/wiki/API_ScriptRegion_SetPassThroughButtons)

Open **Options → Quest tools → Characters bank and inventories** or type `/ql inventory`. Each character tab shows their last scanned personal bank and bags, including item icons, stack sizes and favorites. Hover an item for its tooltip and available AuctionDB prices. Items in the snapshot can also sparkle under the same auction rules as your bags. Log in to each character to record their bags and open their personal bank once to record it. Quest item counts and bag-space routing use the character you’re playing.

When a sale is blocked, QuestLoom plays WoW's **“It's locked”** voice cue and briefly shows the unlock hint on screen. [Forever error speech API](https://warcraft.wiki.gg/wiki/API_C_Sound.PlayVocalErrorSound)

With [AuctionDB](https://github.com/mooreatv/AuctionDB) enabled, items in your bags and the open personal bank get gold sparkles when auctioning the stack looks better than vendoring it. QuestLoom compares the AH median for that quantity with the vendor price for the same quantity. It subtracts the sale cut and reserves one estimated posting deposit in case the first listing expires. The game returns the deposit on a successful sale. Bound items and items without a usable price aren't highlighted. Random-suffix gear uses the exact variant's median when available and the median across all suffixes when the variant is unrecorded. If AHDB shows only one unit of the exact variant, the estimate uses the lower of the two medians and requires both prices. A bank item marked for a quest withdrawal keeps its quest border and can still sparkle.

By default, qualifying stacks get one faint sparkle below 1 silver in estimated profit, four from 1 silver, and nine from 1 gold. The sparkle count uses AuctionDB’s lowest observed buyout for the whole stack after the sale cut, one reserved deposit, and the vendor value. These rules also apply to saved bags and banks in **Characters bank and inventories**.

On a scan with 20 or fewer units listed, the sparkle is suppressed if both the unit minimum and median are over ten times their usual values. QuestLoom compares the same item or suffix at the same auction house and needs at least three priced days in the past 30 days. The day of the quote is excluded because its daily history can already contain the spike.

Under **QuestLoom Config → Auction House**, choose the sparkle count for **1 silver+ profit** and **1 gold+ profit**. A stack uses the highest profit tier it reaches. Each tier offers up to nine sparkles or **Glow only**. **Sparkle intensity** adjusts brightness and size from 25% to 150%, with 100% as the default. These choices are saved per character. Use **Sparkle when auction beats vendor** to turn the effect off. **Minimum above vendor** and **Listing duration** control eligibility in bags, the personal bank, and saved inventories. The defaults are 50% above vendor and a 24-hour listing, with 2- and 8-hour estimates also available. Set the actual auction price and duration in WoW’s Sell tab. [Forever auction fee estimates](https://wowfah.com/guides/wow-forever-auction-house-cut-and-deposit)

Use the **Minimap** tab to show nearby flight masters, inns, banks, repair vendors, and auction houses. These service pins are individually opt-in and work even when quest routing is paused. The game supplies learned and undiscovered flight paths, and QuestLoom can show inns it has recorded in game. Optional QuestieDB adds locations for innkeepers, flight masters, and town services. Up to six service pins appear within the visible minimap. Quest and active travel markers take priority when space is tight.

The **Minimap** tab also controls nearby quest and gathering pins. Include or exclude dungeon quests in the tracker’s **Options → Route & map** menu. The minimap shows up to six extra quest pins, favoring turn-ins over pickups and confirmed pickups over possible ones. Gold plus signs are confirmed pickups, lavender plus signs are possible pickups, and green question marks are turn-ins. Numbered pins and animated trails mark the route. QuestieDB spawn locations still help plan the route but aren't drawn as separate pins. Hover over a marker for details. Both settings are saved per character.

**Ctrl-drag the tracker title** to move it, or hold Ctrl and drag either bottom corner to resize it. The resize grips appear while you hold Ctrl. QuestLoom remembers the position and size per character. The minus button collapses the tracker. The arrow icons recalculate the route or skip its next stop. Click a quest name to open the game's quest details. Quest titles use the map’s grey, green, yellow, orange and red difficulty colors. The **Current quest** header stays above the scrolling list and shows the quest title and action. Look for **NOW** and the shaded row to find that quest in the list. If several quests share the first stop, **Make next stop** selects which one gets the highlight. If you switch to the game's tracker with `/ql tracker off`, the **QuestLoom** button beside the tracker area switches back. Tracker visibility changes that WoW blocks during combat apply when combat ends.

Open **QuestLoom Config → Appearance** to pick a tracker theme. **QuestLoom** uses a transparent background, gold accents, and bright green completed objectives. **Hearthlight** uses warm copper and parchment tones, and **Moonlit** uses cool blues and lilac. Click any swatch to change the background, accent and next stop, fallback quest title color, main or secondary text, completed objectives, or pickup colors. The opacity slider affects only the background. Changes preview immediately and are saved per character. To keep a named copy of the current colors and opacity, enter a name and click **Save theme**. Reapply it from the **Theme** menu, or remove it with **Remove saved theme**. Later edits don't change saved copies. If you switch from a custom palette to a preset, **Restore custom theme** brings your palette back. **Reset to default** reapplies the QuestLoom preset and enables idle fade. Class and profession colors still identify their respective players and gathering stops.

QuestLoom stays in its saved position in combat. While QuestLoom is selected, **All Objectives** is hidden. If WoW temporarily shows its tracker during combat, QuestLoom masks its display without changing the tracked quests. Use `/ql tracker off` to return to the game's tracker.

**Fade tracker when not hovered** dims the entire tracker to 25% after three seconds away. It's on by default and saved per character separately from themes and background opacity. Hover to restore full visibility. When a quest becomes ready to turn in, the tracker returns to full visibility and the new **Ready** text pulses for three seconds before fading can resume.

Hover over a folded quest to preview its details until you move off the row. Click **+** to keep the details open and **−** to fold them. An unfinished quest opens automatically within 100 m of its next waypoint (about 109 yd), even across a zone boundary. Automatically opened rows outside that range fold after three seconds away from the tracker, even with fading disabled. Change the distance under **Options → Auto-open quests**, or choose **Manual only**. Unknown distances do not auto-open. When a quest becomes ready to turn in, its row folds automatically. The quest title, route number, and any ready-to-turn-in indicator stay visible. Bank view keeps its own disclosure choices so you can still see what to withdraw.

Click the **bag icon** beside the QuestLoom title to open the loot drawer for the zone you’re in. Expand a recorded creature or object to see its drops, or search for a creature or item. **Current quest** shows objectives and sources for the next route quest, with **[Quest]** marking required items. In a dungeon, the drawer opens to that dungeon’s recorded creatures and drops. **Nearby rares and elites** includes creatures the client can see through your target, mouseover, or active nameplates. Each source appears once. Item names use the game’s quality colors, and hovering an item opens its tooltip. QuestieDB for Forever supplies the area loot tables. The game provides quest objectives and nearby creature sightings on its own.

The **Class** menu defaults to **My class** and filters armor, weapons, and class-restricted drops such as runes. Required quest items and unrestricted materials remain visible. Pick another class to look for drops for an alt, or choose **All classes** to see every drop. Your choice is saved per character and combines with **Rarity** and search in the area, quest, and dungeon views.

Drops are grouped under their creature or object, with the estimated chance at the right of each item. A dash means QuestieDB has no rate. Hover the item to see its source and whether the rate is a Classic reference.

Use **Rarity** to narrow recorded drops by item quality or creature rank. Choose **Rare or better** for blue drops and above. Both filters work together and with text search. Remaining quest objectives are unaffected when filtering by rarity.

The list normally shows watched quests and active quests you share with your party. Shared quests show each teammate’s portrait, name, and reported progress. In a duo, the pinned header compares your objective count or turn-in status with your teammate’s. In a larger party it summarizes how many are ready, working, offline, or missing progress. Hover over that summary for the individual details. **On quest** confirms membership when a count is unavailable. **Objectives done** means every reported objective is satisfied. **Ready to turn in** requires a quest completion signal. The **Sort** menu orders both the list and the route's waypoints. **Route order** uses QuestLoom's optimizer and includes eligible pickups. Quest log order, distance, quest name, and number of teammates order active quests by the chosen priority. **Nearby** shows all active quests within your chosen radius, even if unwatched. Set it under **Options → Nearby range**. The default is 1,000 yards, and it filters the list without changing the route. Local dungeon quests can still appear if their distance is unknown. Sort, range, and filter preferences are saved per character.

Open the **Sort** dropdown, then **Shared with** to check one or more current party members. By default, a quest is shown if it's confirmed for any selected teammate. Turn on **Require all selected** to see only quests everyone you checked shares with you. The filter works with Nearby and dungeon filters without changing your sort, route, or map numbers. Click the active filter above the list or choose **Clear selection** to reset it. Members are removed from the selection when they leave, and a reload clears the entire selection.

All route sorts account for quest difficulty. Ready green turn-ins at the grey cutoff come first, followed by ready turn-ins one quest level inside that cutoff. These rows say **Near grey**. The route then schedules ordinary work before unfinished orange objectives, with red objectives last. A finished orange or red quest can be handed in alongside ordinary work. Your selected sort applies within each group, and **Make next stop** takes precedence. Leveling up recalculates the colors and route. QuestLoom uses the client’s XP reward when available and skips the green deadline at the level cap or for a confirmed zero-XP reward.

Use **Options → Quest difficulty** to set a maximum for tracker quests, route objectives, turn-ins and pickups. **Up to yellow** includes eligible grey, green and yellow quests. A color limit includes quests once their difficulty is known. Choose **Automatic** to restore the default routing rules for grey quests. The choice is saved per character. In party pairing, the leader sets the shared limit and evaluates the party itinerary against their own quest colors. Followers use the shared limit with their own colors when viewing personal quests and proposing stops.

Turn on **Sort → Completionist** to favor ready turn-ins, then quests with recorded objective progress, then other accepted quests within each difficulty group. QuestLoom uses your selected sort within each group and checks for faster ways to do the same work. In **XP per minute**, it favors early XP and compares the time to finish several quests together. A ready hand-in can wait while you finish nearby work if that saves a return trip. Hover a promoted stop to see the estimated travel saved.

The tracker follows the resulting route numbers. Gathering detours wait while accepted quests have waypoints. With room in your quest log, Completionist adds inexpensive quest pickups along the way without reordering the accepted quests. For pickups near your next hand-in, it generally schedules the hand-in first unless you're already close to the giver. It rechecks detours as you move. Right after a hand-in it also checks for nearby follow-up offers. That extra follow-up preference expires when you leave or after 90 seconds. Dungeon focus, list filters, and **Make next stop** still apply. Completionist is off by default and saved per character.

**Flight paths** are enabled under **QuestLoom Config → Travel**. Open a flight master's map to teach QuestLoom the destinations and fares that master offers your character. When a trip saves at least 20 estimated seconds, the tracker names the flight to take and says if you'll need to walk afterward or transfer. It can use an unlocked station in a nearby zone if there's no usable flight into the quest's zone. The boarding pin names the ticket destination, and a labeled boot marks where the remaining walk starts. Hover over the tracker advice for the fare and estimated walk. Flights start with estimated times when the game supplies usable route geometry. Completing the ride gives QuestLoom a measured time. You choose and pay for each ticket in the game's taxi window.

Only learned stations with game-confirmed tickets are used in the route. Undiscovered flight masters can still appear as optional minimap pins. If only a nearby station is reachable, the route labels the remaining trip as walking.

**Hearthstone** advice compares the next eight route legs using walking, available flights, and one use of your ready regular Hearthstone. It includes cast and loading time and can recommend saving the stone for a later leg or hearthing to reach a flight master. Use the stone normally once, or set your bind at an innkeeper, so QuestLoom can learn its coordinates. Changing binds invalidates the old point. When Hearthstone is suggested for stop 1, look for its icon beside your arrow and the destination label on the world map. The tracker also names the flight if one follows. Walking dots begin at your bind point, and the route refreshes after arrival.

Enable **Options → Route & map → Suggest an inn to bind at** to mark the recommended inn with a pulsing Hearthstone on both maps. Hover over it to see where to fit the bind into the route, which stop benefits from the return, and the estimated savings after the detour. QuestLoom compares inns you've encountered through the game's bind prompt and, optionally, innkeepers reported by QuestieDB. The checkbox is off by default. Use `/ql hearth` for a one-time recommendation in chat.

### Find guildmates to play with

Open **Options → Guild Match Maker** or type `/ql guild`. **Overview** shows gear that needs review, groups, loot and your own characters. Drag the title bar to move the window. At smaller scales, pick a view from **Section**. Use **Back to results** to return from details while keeping your search and scroll position.

Use **Find Group** to choose a party size, activity, role and level range. Ready groups use the declared roles and access for the selected dungeon. Planning and switching views show characters who would need to switch or come online. Use the party icon after forming a group to coordinate the route.

Open **Characters** to search the guild roster by name, class, profession, zone, level or shared BattleTag. **My Characters** uses your own scans to show XP, rested XP, bag space and hearth destination. Pick an alt to open its existing bank, inventory or recipe view.

Under **Loot → Dressing Room**, paste a custom set from WoW to preview or save your look. Sharing an appearance is optional and separate from sharing equipment scores or exact items. Select a guildmate in **Characters** to preview a shared look.

Turn on **Share my guild profile** to send class, level, zone, XP, profession ranks, and active quests to the guild while online. **Share active quests** controls whether quests are included. If you enabled profile sharing in an older version, turn on **Share active quests** to include them. QuestLoom remembers your own last-known XP and shared quest goals across character switches. **Share my BattleTag** groups shared characters under your BattleTag. With both enabled, **Link my guild alts** sends the saved XP and quest goals for known characters on this guild’s roster. Open **My guild alts** in **Characters** to see your saved profiles and last scanned profession ranks.

Guildmates who receive your profile through WoW’s guild addon channel can see the last shared update in **Characters** for the rest of their session after you log off. After forming a group, use the party icon to coordinate the route.

Open **Loot** and paste or Shift-click the exact item link, or choose a copy from your bags. A retained shared profile can supply last-known gear while their entire account is offline. **Equipped** explains every slot and offers a rescan. **Quests** distinguishes active goals, shared completion, and recovery pins. **Crafting** checks recipes and missing ingredients. **Materials** and **Reputation** let you manage requests and faction targets by name.

In **Sharing → Character data**, choose a character. Click a category button to cycle through **Private → Session only → Retained → Private**. **All categories** changes the selected character’s settings together. Adjust individual rows, then click **Apply changes** once or **Undo** to discard your edits. Nothing is sent while you cycle.

For offline loot checks, set **Level and class** and **Both equipment scores** to **Retained** and apply your changes. Repeat for each alt you want to share. Scan each outfit by switching builds manually. Guildmates who receive the scans can compare gear after you log off. New categories start private. **Settings** controls retention and experimental relay, which starts off. QuestLoom uses the guild club ID when WoW omits the realm name. If roster verification stalls, **Retry** checks the local roster immediately. **Copy report** provides the reason and roster counts without character names or IDs. See [Guild Match Maker](docs/GUILD_MATCH_MAKER.md) for privacy, withdrawal and troubleshooting.

### Coordinate a party route

Click the gold party icon beside **QuestLoom** on each participating client, including the leader. The icon appears when you are in a party. QuestLoom combines up to eight upcoming objectives, ready turn-ins, and confirmed pickups. The leader sets the route order and the shared route options. Followers can see the selected values in the tracker, **Options**, and **Config**, with those controls greyed out. Click the icon again to restore your own settings.

On both maps and along the left edge of matching tracker rows, a stop needed by one player uses that player's color. Shared stops use the usual quest trail color. Hover a pin or row to see who needs it, or open **Options → Party route** for the itinerary with portraits. Two players with the same unfinished objectives on the same map can share a stop even when their clients chose different starting points. Players at different steps can still have separate stops.

The tracker lists every party stop in route order, including objectives, pickups, and turn-ins for teammates. Area and Nearby filters apply to the personal quests below the itinerary. QuestLoom prioritizes earlier steps needed by a teammate, including earlier quests in the chain when the leader has QuestieDB. Later steps wait behind available catch-up work and move as players turn in quests and pick up their follow-ups.

The shared itinerary uses quest destinations in the leader's current map space. Each player draws walking directions from their own location. Update QuestLoom on both clients to share route settings and match unfinished objectives. To report a routing issue, open **Options → Party route → Copy pairing debug** or type `/ql party debug`. The leader's report includes the proposals it received and the selected stops. The report keeps the latest 12 changes across reloads and has a Clear button.

To post quest updates in party chat, turn on **Options → Quest tools → Party sharing → Announce completions and reply with progress**. This is off by default for each character. When a quest becomes ready to turn in, your party sees `QL: [Quest name]<COMPLETED>`. If a teammate announces the same quest while you are still working on it, QuestLoom replies with your unfinished objectives, for example `QL: [Quest name] 3/5 foo, 2/6 bar needed.` The counts show your progress so far. Joining a party or enabling the option starts silently.

Open **QuestLoom Config → Social** and enable **Dance on level up** to use the native dance emote when you gain a level. The setting is off by default and saved per character.

Use **Social → Completion voice** or **Options → Quest tools → Completion voice** to announce new ready quests in `/say`. With the optional **Lore & Disorder** companion installed, **Funny** mode opens five written sayings beside your player portrait for covered quests. Other quests and installations without the catalogue queue a plain completion line for `/ql say`. Click a saying to post it with the quest title, or click **Skip** to move on. Completions queue in order. Use `/ql say` to open waiting choices or **Try the sayings picker** for a preview. WoW reads the line aloud when its Text to Speech settings include **Say** and your own messages. Nearby players can see the chat line.

**Social → Sayings picker fade** sets how long the picker stays open while the mouse is away. It defaults to 15 seconds. Hover to restore full opacity and get the full delay again when you leave. Choose **Never** to keep the picker open, or use `/ql say` to reopen a pending choice after it fades.

**Standard** announces the quest title and status automatically inside instances where WoW permits it. Outdoors, the local chat reminder displays the queued line for **Options → Say quest completion** or `/ql say`. When addon chat is restricted, the selected line opens as a `/say` draft that you can send with Enter. Completion voice is per character and defaults to **Off**. Quests already ready when you enable it start silently.

Open **Options → Quest tools → Party sharing → Share filter** to check regions and dungeons in a scrollable flyout. A quest can match any checked choice. Check **All quests** to clear the selections. The region list includes your current zone and the known regions of shareable quests in your log. You can check a dungeon before arriving. QuestLoom remembers your choices per character and uses them for **Auto-queue newly accepted quests**. Changing the filter keeps queued quests that still match.

Type `/ql share all` to check your log for matching quests an online party member is missing. You can also start sharing from the same menu. Click Blizzard's **Share** in each quest's detail panel to advance. Closing the panel leaves the current quest queued. Use `/ql share` to resume. On gamepad the addon names the quest to select. The game handles eligibility and recipients for each offer. Leaving the party or reloading clears the queue.

The number before a quest title matches its stop on the world map and minimap, even when the list is sorted differently. Quests at a shared stop use the same number and distance. A numbered row shows straight-line distance to the routed stop, not to Blizzard's quest marker. Hover the quest for the game-marker distance when it differs. **Nearby** and the distance sort still use the game distance first, with a waypoint fallback. The next-stop header gives one short routing reason. Hover it for the quest list and any XP, terrain or route tradeoffs.

Right-click a quest row to **Inspect quest**. It shows the routed target, its source, alternatives with usable coordinates, and known QuestieDB prerequisite links when available. A historical mob sighting is not a live spawn. **Prefer game marker** saves a per-character preference for that quest and uses the game's marker whenever available. **Make next stop** moves the current stop to the front without changing your sort or filter. Both buttons turn into clear actions. The next-stop override also clears if you skip it, pause the route, or the quest's current action drops out of the route. Opening the inspector does not change the route or add map pins.

Routed quest offers also appear in the list with their waypoint number and a **Pick up quest** description. Pickup-only pins have a stock **!** on the world map and a **+** next to the number on the minimap. **Possible pickup** means the offer comes from QuestieDB and hasn't been confirmed in game. If you're standing at the pickup, its minimap number sits beside your player arrow so it stays visible.

A numbered **+** can also mark a required item interaction for a quest you already have. On the minimap, its dark badge sits beside the target so Blizzard's marker doesn't cover it. The trail still points to the interaction itself. For **Proving Allegiance**, QuestLoom routes to the Crate of Candles before the fight, then to Lillith's table once the candle is in your bags.

On the minimap, **↑** or **↓** beside a quest pin means the destination is at least four yards above or below you. **2F** means the quest giver is known to be upstairs, but QuestLoom cannot compare heights. Hover over the pin for details. QuestLoom can record heights during quest-giver interactions, but most database waypoints are 2D. Unknown heights stay unmarked. The indicator does not route you to stairs.

**Options → Route & map → Trail length** controls how far the animated trail goes on both maps. The default shows the next two legs, from you to stop 1 and then to stop 2. Choose **No trail**, any count from 1 to 10, or **All legs**. Numbered pins for later stops remain visible beyond the end of the trail. World-map dots cross unexplored parchment and follow terrain bends and spawn sweeps within the selected legs.

Automatic routing starts with quests whose waypoints can be mapped from your current position. This includes other zones on the same continent and known active quests under collapsed quest-log headings. If the game doesn't give a usable waypoint, any sort can use QuestieDB's recorded location for a remaining objective. When the database identifies the objective's zone, QuestLoom checks again for that zone's game marker before using the recorded location. Quests without a usable objective or turn-in location stay unnumbered. A ready hand-in on another continent stays on the list while you work through mappable stops. If you choose the remote quest with **Make next stop**, or it is the only work left, the tracker names the destination zone when known. The walking trail resumes when you reach its map space.

The world map draws the dotted trail beneath quest waypoints and places a yellow route number beside each marker. Ready turn-ins use **?** and pickups use **!**. For an unfinished objective, the number sits beside a nearby visible Blizzard marker for that quest. A standalone objective uses **…**. Symbols and numbers stay compact as you zoom. On the minimap, the yellow turn-in number is offset so it doesn't cover the game's icon. Cross-zone legs draw up to the map edge, even when the other stop is outside the zone you're viewing. Choose **All legs** to preview later stops. The trail is an approach guide and may not follow roads, stairways, or elevators.

Hover a route number for the quest, target, estimated reward and time. Hold **Shift** for the full breakdown, including XP rate, route comparison and spawn estimates where available. **Options → Route & map → Keep quest area highlights** is on by default. Hover the game’s objective marker for its tooltip and shaded area. Hold **Shift** to inspect QuestLoom objective markers that share the map’s hover area, or turn the option off to show their summaries on hover.

**Options → Dungeon filter** focuses the tracker, quest route and quest minimap pins on one five-player dungeon. The filter switches to the current dungeon on entry and restores your previous filter on exit. Click the dungeon name above the list to choose **All quests** or a different dungeon for the rest of the visit. Turn off **Automatically focus current dungeon** to keep using your manual selection everywhere.

The dungeon list includes matching unwatched quests and quests without waypoints. Dungeon focus overrides **Nearby** and **Include dungeon quests** while active and leaves gathering detours out of the quest route. The automatic setting and your manual filter are saved per character.

**Gold per hour** ranks active quests by estimated net earnings over the time to finish and hand in. It adds cash, the vendor value of all guaranteed reward items and the most valuable single reward choice, then deducts required quest payments and quoted flight fares. The estimate assumes you sell those items. Random loot and auction-house prices are excluded. While item prices load, **At least** shows the known minimum. Difficulty and Completionist still apply.

**XP per minute** starts with estimated quest and kill XP, remaining work, travel time, and the time to hand in. It compares routes for up to five upcoming accepted quests within a difficulty group. It can finish several nearby objectives before making a trip to their quest givers, even when another quest offers a higher individual rate. The comparison includes the end of each mob sweep, reward locations and the trip to the next stop. Larger XP rewards carry more weight when a route collects them sooner. When the comparison changes the plan, the detailed tooltip shows the combined XP, estimated finish time and travel savings.

A ready hand-in within 30 yards can take priority. Future hand-ins factor into the plan and become numbered waypoints when the quest log reports them ready. Known, affordable flights count when they make the trip faster. The first-stop tooltip also shows the time and XP estimate for that individual quest.

The route can visit up to two tightly clustered quest givers ahead of accepted work when you have room in your log. It favors confirmed offers, multiple pickups at the same stop, and pickups that use the same targets as upcoming quests. Different known givers have separate stops, even when they overlap on the 2D map. Known indoor locations can include directions such as the upstairs giver in Brill. Database-only offers are labeled **Possible pickup**. Accepting a quest recalculates the route.

An accepted solo objective within 80 yards can move to the front of the gold route when doing it now avoids a later return trip. QuestLoom accounts for where a mob sweep ends and where the route goes afterward. The tracker shows **Nearby objective · avoids backtracking** when this changes the next stop.

If you take the flight suggested for the next accepted quest in XP mode, QuestLoom keeps that quest first after it confirms the landing and recalculates the rest of the route from there. This continues while the quest is still at the same stage and in the same area. Choose a different next quest, skip the stop, or use `/ql rebuild` to start fresh.

A confirmed local delivery or a likely quick delivery unlocked by that turn-in can make town first worthwhile. QuestLoom checks the earlier payout and prices the time to get back to the nearby objectives too. It only uses those deliveries when it knows both NPC locations, the eligibility checks pass, and the reward estimate is available. Hover over **Quick follow-up** to see why it takes priority. A possible unlock isn't drawn as an available quest or included in the individual quest estimates.

In the **XP per minute** view, the **Actual** line shows earned XP per minute and active time for the current waypoint. XP and time start at zero when the next waypoint changes, including when you move from a quest objective to its turn-in. The rate starts after 15 active seconds. The clock pauses while you're dead or running back as a ghost. It also excludes long idle stretches, AFK, and loading time. Use **Options → XP tracking** to pause or reset the meter without stopping the route.

The line below **Actual** estimates how much active play is left until your next level at your current measured pace. It shows XP remaining while a new waypoint is warming up or the measured rate is zero. The forecast is not a real-world countdown, and it stays frozen while the meter is paused.

Hover over **Actual** to compare the last measured quest run with its original estimate. The last completed check is saved per character and stays available when the waypoint resets. QuestLoom checks rated quests followed as the next stop through turn-in. If you switch to another quest or turn in another quest first, it drops that comparison. Actual XP includes any kill bonuses, exploration, or other incidental XP gained during the run. These checks show how the estimate did without changing route priorities.

Hover over the next active quest stop or a route pin to see the expected kills, drops per first pass, and the quest/kill XP split. The sweep model uses QuestieDB's historical or corrected drop rates when available and labels an assumed 25% rate when no estimate is provided. Recorded locations indicate where mobs can be, not what's currently alive. Combat pace, repeat-pass delays, and level-based kill XP are approximate. Party kill XP uses a simple per-player split. The model doesn't account for rested XP, other bonuses, unmapped terrain, or competing players. Ready turn-ins only need travel and hand-in time. Group and dungeon work do not use the solo sweep model, and stops with no usable route or turn-in remain unranked.

**QuestLoom Config → Travel → Use mapped and learned ground paths** lets the dotted trail and travel estimates use outdoor terrain on Kalimdor and the Eastern Kingdoms, including on your first visit. QuestLoom looks for a walkable way around steep slopes, ground holes and surface water. Hover a route stop to see **Estimated outdoor terrain path** when it finds one. Buildings, trees, caves and bridges can differ from the terrain surface.

Click the map icon beside the tracker’s route buttons to toggle **Stick to roads**. The same setting is under **QuestLoom Config → Travel**. Ground routes strongly favor mapped roads and paths, with short off-road approaches when needed. The preference also uses recorded walks where road coverage is sparse. QuestLoom uses its normal terrain estimates when it cannot find a usable road route. The preference is saved per character.

The known Hillsbrad bridge crossing and your previously walked paths can also supply directions. **Learn from my ground travel** controls recording independently, so you can use the terrain map with recording off. When QuestLoom lacks a usable path, the tooltip identifies the direct-line estimate.

Open **Options → Quest tools → Abandon advisor** or type `/ql abandon` when you need room. Each recommendation shows the quest, its region and its reward XP. Quests with no recorded progress or known follow-ups appear in ascending XP order. **Abandon…** beside a quest opens Blizzard’s confirmation for that quest. You can cancel and continue reviewing the list. Class and profession quests, including Camping and their known quest lines, belong in **Keep or check manually**. The advisor also protects shared quests, collected quest items, ready hand-ins, manually selected stops and dungeon chains. Unverified quests stay in manual review. If the quest area and map are both unavailable, the row shows **Region unknown**.

Open **Gear planner** in the same menu or type `/ql gear`. The item list shows only upgrades over your equipped gear for the selected comparison. It skips unchanged slots, ties and downgrades. Hover an item name to inspect its tooltip, including the variant you have equipped. **Loadout…** lets you start from equipped or suggested gear, choose a different upgrade, keep your current item, or leave a slot empty in the stat preview. **Show stats** compares the contributions from equipped and planned items, with a gain or loss for each changed stat. The preview enforces hand, unique-item and quest-reward restrictions. Picks last for the current session. Buffs, procs and set bonuses are outside the item totals.

**Compare by…** ranks quest gear by item level or a primary attribute. Each suggested change shows its quest or creature source. **Make quest next…** prioritizes a selected item's source when that quest is on the route. QuestieDB supplies objective mob drops and possible rewards. With QuestieDB disabled, the planner still checks rewards loaded by the quest log.

Gear Planner keeps equipped sets together when you're wearing two or more pieces. A higher item level or primary stat alone isn't enough to recommend breaking a set. To compare a group of replacements, use **Loadout… → Preview set swaps (item stats only)**, then **Show stats**. The preview reports the change in piece count for each affected set. It doesn't value set effects or offer a next-quest action. Choose **Keep equipped sets** or close the planner to leave the preview.

With **Auction House DataBase (AHDB)** enabled, tradeable suggestions show the last observed base-item unit buyout for your faction’s auction house, its age and whether you can afford it. A recent affordable price breaks ties between otherwise equal upgrades. The scan may be older than the current listings, and individual random enchants can sell for different prices.

Matched collection items show their icon beside the objective's progress, with any bank withdrawal on the same line. Other quest items appear below with their bag and bank counts. Hover an item icon or separate item row to see the quest title, bag slots and bank containers. Hover the same item in your backpack to see which active quests use it alongside the game's item description.

Items the game marks for use during a quest get a full-size icon on the right, even when the row is folded. Hover it for the item tooltip. Use the item from your bags or action bar. Collection and delivery items stay in the compact list.

Open your personal bank to see a pulsing gold border around quest items you need to withdraw. Hover a banked item in the tracker to highlight just its stacks on the current bank page. Move the pointer into the bank to see all needed pickups again. The highlights follow the items as you change pages or move stacks.

Visit a banker to capture your first bank scan. When an active quest needs something in the bank, QuestLoom shows how many to take after counting what you already carry. Click **Bank** to show only quests with pickups, including unwatched or distant quests. Click **Back** to restore your previous list or **Nearby** to switch directly to nearby quests. This filter doesn't change the route. Bank locations are marked **last seen** in the tooltip when the bank is closed. Use `/ql items` or **Current quest items** in the character inventory window to check all recognized items, including quest starters that don't belong to an active quest. QuestLoom doesn't withdraw anything for you.

When your quest is ready to turn in, its row folds down to a **Ready** summary. Click **+** beside the title to see party progress, XP and items. Click **−** to fold it again. If a teammate is still working on an objective, the summary says **Party in progress**. When you need an item from your bank, the row opens automatically and the item name pulses red. After withdrawal, the row returns to the view you chose.

**Abandoned quest items** is a collapsible section below the quest list. Jump there from **Options → Quest tools → Abandoned quest items**. It groups leftover items by quests QuestLoom observed you abandoning, shows their bag and bank counts, and marks any item also used by an active quest. Older abandonments are not inferred from your inventory. Re-accepting a quest removes its abandonment record.

Use **QuestLoom Config → Gathering** to choose which professions are tracked, and **QuestLoom Config → Minimap** to toggle pins. Use the tracker’s **Options → Gathering** for route detours and to mark a spot. QuestLoom records your approximate position when you successfully gather herbs or ore. To save a spot by hand, stand where you want the pin and choose **Mark herb here**, **Mark vein here**, or **Mark fishing spot here**. The profession filters apply to pins and detours. Spots are saved per character and can be empty on a return visit.

Enable **Add gathering detours** to add up to three gathering stops near the upcoming quest route. Herbalism is green, mining is orange, fishing is violet, and quest legs are cyan. Quest stops keep their existing order and a nearby ready turn-in stays first. Reaching a gathering waypoint advances the route. Use Skip to bypass a node or turn off detours to restore the direct route. QuestLoom estimates detours using straight-line distance.

QuestLoom reads quest and map state and can open the game's UI on request. It does not send quest offers, accept or turn in quests, move the character, or cast abilities. The addon targets WoW Forever's interface `16001`.

## Development

Open **QuestLoom Config → Profiler** and click **Start capture**. You can close Config while playing and reopen it to click **Stop**. Click any scope to chart average and peak call times in one-second buckets over the last 60 seconds. The table is sorted by **Self** time, which excludes measured subcalls. **p90** and **p95** are estimated percentiles. **p100** is the exact maximum measured call. These are elapsed addon timings, not FPS measurements. **Copy report** opens a selectable text summary. `/ql profile start`, `/ql profile stop`, `/ql profile report`, and `/ql profile reset` still work. Captures start off and stay in memory until reload.

Select **Memory view** before starting a capture to record timing and memory together. The rows rank scopes by observed Lua heap growth in KiB, excluding measured subcalls. **Drops** measures heap decreases, **Net** is growth minus drops, and **Peak** is the largest observed growth in one call. The chart shows average and peak growth over the last 60 seconds. Drops can reflect garbage collection, and the shared heap counters cannot measure exact allocations or identify leaks on their own. The capture also shows QuestLoom's addon memory at start and stop when the client provides it. **Copy report** includes both sets of measurements, and `/ql profile memory` starts the same capture from chat.

See [Contributing](CONTRIBUTING.md) for local checks and pull request guidelines, [Architecture](docs/ARCHITECTURE.md) for how the addon works, and [Testing](docs/TESTING.md) for the headless suites and live-client checks. These contributor files are in the source repository, not the install ZIP.

## Branding

If you distribute a modified fork, please use your own name and logo so players can tell your build apart from QuestLoom. This is a branding request, not a condition of the GPL.

## License

Copyright © 2026 QuestLoom contributors.

QuestLoom is free to download and is licensed under the [GNU General Public License v3.0 only](LICENSE) (`GPL-3.0-only`). The downloadable addon includes its readable Lua source.

[QuestieDB](https://github.com/Questie/QuestieDB) is an optional, separately installed addon with its own licensing terms. QuestLoom reads its public Lua API at runtime and does not redistribute QuestieDB or its database.
