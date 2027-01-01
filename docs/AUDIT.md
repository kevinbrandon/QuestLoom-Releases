# Release audit

This is a source and package audit of QuestLoom, not a review of the WoW client, WowUp, or the separate QuestieDB addon. The live checks in [Testing](TESTING.md) are distinct from the automated checks.

## Security and privacy

- No API tokens, private keys, password strings, user-specific file paths, fixed player names, or fixed player GUIDs were found in the reviewed release inputs. Public game IDs and coordinates are not tied to a character. Eligibility and party lookups use the currently logged-in player and current party.
- Players can opt into party-chat updates and a shared route over WoW's addon-message channel. QuestLoom accepts bounded quest proposals from the current roster and checks that plan and route setting updates come from the leader. Packets carry quest destinations, unfinished objective indexes, roster slots and the leader's route selections. Inventory snapshots, movement observations, personal preferences and pairing report history are stored locally. See [Architecture](ARCHITECTURE.md#saved-data-and-privacy) for the stored fields.
- Players can opt into Guild Info profiles over WoW's guild addon channel. Updates carry class, a zone map, level, XP, and profession ranks, with optional BattleTag and active quest goals. Quest updates are bounded and applied after all parts arrive. Alt snapshots refer to characters on the same guild roster. Each player saves their own opted-in character snapshots locally, and received live profiles stay in memory for the receiving session.
- Separate character sharing uses guild discovery and targeted addon whispers. On first verified login without saved choices, a character defaults to direct retained sharing with online guildmates. This includes exact gear and sampled character progress (wallet balance, XP and profession ranks). Progress also defaults to retained on upgrade for characters using the previous full defaults. Account totals and guild bank balances stay local. Live item checks are session only. Private Dressing Room sets require a separate choice. Recipients may save eligible profiles for 7, 30 or 90 days, subject to earlier expiry. Experimental forwarding starts off and covers only permitted hints. Exact equipment and Dressing Room sets remain direct. No guild note edits are required. See the [sharing guide](GUILD_MATCH_MAKER.md).
- The package is assembled from an explicit manifest plus the README and license. A test verifies exclusion of SavedVariables, account directories, environment files and Git metadata. The packager rejects symlinks and checks for common credential patterns without printing matched values.
- QuestieDB is optional and installed separately. QuestLoom limits the two documented Lua-text data readers to table-returning chunks in an empty global environment and fails conservatively on missing or invalid text. This narrows accidental access to game globals, but it does not sandbox an installed addon or guarantee that arbitrary inputs cannot consume resources.

## 0.59.0 Forever beta

The party channel carries shared pins and live dungeon coordinates during paired routing. Strategy and farming destination requests from paired members require an unlocked route. The join waypoint stays local. Guild dungeon coordinates use the existing optional map sharing setting. Search uses local inventory and mail snapshots. Message history stores the last 100 opened or sent letters with text per character, including the correspondent and subject. These copies stay in local SavedVariables until cleared or displaced.

Automated checks cover map modes, dungeon runs, party requests, combat restrictions, mail history, item search, quest pickups and bank withdrawals. In-game layout, multiplayer timing, mail events, audio playback and WowUp installation still need live verification.

## 0.58.2 Forever beta

On quests with several objectives, a party joke can play when the selected speaker finishes one objective. The addon sends the objective number with the existing completion message. Listeners check the speaker, ticket, timestamp and objective range before playing a local recording. The change adds no saved settings.

Automated checks cover A Recipe for Death, duplicate updates, simultaneous objectives, delayed quest readiness and retaining the eligible speaker. Live Forever party timing, audio playback and WowUp installation remain untested.

## 0.58.1 Forever beta

The HUD uses the local floor data for matching party stops and checks the walking grid before looking ahead along a mapped road. Floor measurements stay local. Return buffs require a click and recheck the caster. Party joke withdrawals identify the sender’s own ticket and quest. They carry no audio, joke text or player coordinates.

Automated checks cover stair directions across facing changes, blocked approaches, spell ranks, delayed caster selection and voice eligibility. Live Forever navigation, protected clicks, multiplayer timing and WowUp installation still need verification.

## 0.58.0 Forever beta

The tracker can place personal waypoints on terrain and services. These pins stay in memory and are added after the party proposal. The optional HUD arrow uses the route already calculated for the map. The release includes generated walking data and excludes the separate Voices pack and its updater.

Paired party members exchange eligibility checks for up to 20 quest IDs per message. Replies contain a flag per quest. The player clicks Share to send an invitation. Suggested loot mail prefills an editable note and preserves existing player text.

Automated checks cover map clicks, city floors and departures, route priorities, settings, party sharing, mail and narration timing. Live Forever navigation, party interactions, audio and WowUp installation still need verification.

## 0.57.0 Forever beta

The main addon supports a separate Voices preview. Narration stays local. With Party Route and party completion jokes enabled, the party addon channel carries quest IDs, draw tickets, withdrawals, speaker selection, objective indices, take numbers and completion timestamps. Recipients check roster membership and the selected speaker. Playback uses local files. The public QuestLoom snapshot excludes the voice pack, recordings, local voice tools and tests that load them.

Debuff positions use the existing account-wide window settings. Reagent suggestions use available character and guild data locally. The player still chooses what to send. The auction download dialog starts hidden and remains independent of sharing permissions.

Automated checks cover objective routing, corpse recovery, party messages, voice timing, item suggestions, auction history and window movement. Live Forever audio, protected frames, party coordination and WowUp installation still need verification.

## 0.56.0 Forever beta

Fishing and Cheetah reactions now pass a known joke directly to the optional QuestLoom Voices companion. The main addon sends no emote, message or chat draft for these reactions. A missing, disabled or incompatible pack leaves them silent. The quest completion picker continues to handle quest announcements independently. The main release excludes recordings, the companion and its development tools.

Mock tests cover character matching, repeated triggers, combat counting, missing companions, and disabled playback. Live audio and WowUp installation still need verification.

## 0.55.3 Forever beta

A listener can retry an unanswered page request after eight seconds. An updated sender can replay gaps larger than 16 pages, yielding to the live stream every eight replayed pages. Both use the existing auction channel and byte budget. Local diagnostics add request timing and replay counts. Only contiguous pages advance the saved position, and the full snapshot still needs verification. Sharing permissions and storage are unchanged.

The optional Voices settings appear in Social only when the companion is loaded and exposes its menu. The main package and source snapshot exclude the voice pack, audio, and renderer.

Simulated peers cover a lost request, a long gap at page 147, an uninterrupted second listener and recovery on the following poll. The tracker tests cover optional menu discovery. Live multiplayer transfers, in-game layout and WowUp updating still need verification.

## 0.55.2 Forever beta

Auction downloads reuse the existing request for missing pages. A sender can repeat up to 16 recent pages per repair under the shared bandwidth limit. The receiver accepts pages in order and checks the entire snapshot before publishing prices. Paused progress uses the existing saved page and entry counts. This update adds no new sharing permissions or saved fields.

Simulated clients cover a dropped page 138, a lost final page, a second listener, panel dismissal, reload and rediscovery. Live multiplayer recovery, panel layout and WowUp updating still need verification.

## 0.55.1 Forever beta

**Request scan debug** uses a private addon whisper between compatible online guildmates. The existing **Auto-reply to guild requests** setting defaults on and now covers auction diagnostics. The reply includes scan timings, transfer progress and aggregate peer counts. Item lists, peer names and trust scores stay out of the report. The receiver checks the sender, session, request ID and report format. Reports expire after ten minutes and bypass saved profiles and relays.

Three simulated clients cover recipient isolation, older clients, opt-out, cancellation, cooldowns, expiry and concurrent local recordings. Live multiplayer delivery, layout and WowUp updating still need verification.

## 0.55.0 Forever beta

Recipe hover reads the crafted item, yield and materials locally. The display can show provisional prices. Profit uses the existing trading checks. The download panel keeps session counters and saves its display preference and position locally. Page pacing uses the existing guild transport budget. This update adds no new message types or sharing permissions.

The supplied game screenshots show recipe prices and coin icons. Synthetic clients cover profit and loss, interrupted and resumed transfers, the progress display and bandwidth limits. The new profit lines, panel placement, multiplayer timing and WowUp update path still need live verification.

## 0.54.0 Forever beta

The Auction Network requires explicit participation under Auction, including for upgrades. The new prefix isolates legacy clients. Native scans, auction keys, summaries, session numbers and transfer controls use guild and home party or raid addon messages. The network stores sender names, transfer state, price evidence and private scores locally. Sample checks use the auction catalog. Pinning a graph requests that item. Optional one-hop responses require a separate opt-in and are graph-only. The receiving client cannot prove account independence or authenticate the truth of a quote. Checksums detect inconsistent transfers. Live bandwidth, timing, display and interactions with other addons still need multiplayer testing.

## 0.53.0 Forever beta

The native auction scanner stores aggregate prices and quantities by market. It skips owner and bidder fields. Sharing starts enabled for the guild and home group. Messages contain market scope, scan time, transfer metadata and item prices with quantities. A pinned graph can request its item ID, variant and missing dates. Ordinary hover sends no request. QuestLoom stores the sender name, completed observations and resumable progress by market in the account’s peer journal. Current prices expire after 24 hours. The graph can fill gaps across 30 UTC days with labeled peer prices. It excludes temporary browse prices. Turning off sharing in **QuestLoom Config → Auction** removes received auction data across the account. QuestLoom never forwards its peer journal.

The native scanner makes one automatic attempt per eligible visit. A player search takes priority over optional browse checks. Full prices require the replicated listings. Tests cover simulated cooldowns, combat, empty updates, large transfers, malformed packets, recovery across reloads, price variants, historical patches and expiry. Server timing, live multiplayer synchronization and WowUp installation still need in-game or desktop verification.

## 0.52.0 Forever beta

The native auction scanner stores aggregate prices and quantities by market. It skips owner and bidder fields. Sharing starts enabled for the guild and home group. Messages contain market scope, scan time, transfer metadata and item prices with quantities. Only complete, recent transfers are used, and received snapshots stay in memory. Players can turn off sharing in **QuestLoom Config → Auction**. Item graphs read the selected provider’s daily prices and exclude QuestLoom peer quotes and temporary browse prices.

ForeverDB and QuestieDB remain optional. QuestLoom reads available quest and loot records and leaves contributions and consent to ForeverDB Collector. The bundled Orgrimmar navigation extract derives from ForeverDB Nav under GPLv3. Route calculations and `/ql path` diagnostics run locally.

Synthetic tests cover daily graph rendering and missing dates, scan progress and interruption, recovery, peer transfers, database fallbacks, portraits and mapped Orgrimmar trails. The copyable scan report records session timings and counters locally. A player screenshot confirmed full scan completion and cooldown display. The item graphs, detailed timings, live transfers, walking routes and WowUp installation still need live verification.

## 0.51.3 Forever beta

Reagent suggestions use local profession scans and existing guild material requests and skill-up reports. The Stranglekelp fallback can recover materials from learned recipes for the existing sharing setting. Potential recipes and rescan reminders stay local. Mail suggestions fill an empty recipient field and leave sending to the player. The new routing defaults preserve valid saved priorities.

Lua fixtures cover bag tooltip rebuilds, delayed recipe ingredients, alt and guild priorities, mail drafts and routing defaults. Live bag tooltips, mailbox behavior, route settings and WowUp installation remain unverified.

## 0.51.2 Forever beta

When weapon restoration is enabled, QuestLoom saves the pole and original hand item IDs as exact item GUIDs on that character while the pole is equipped. The cast location stays in memory. The map refresh changes reuse player positions and tracking pins and build gathering indexes on demand. Neither change adds shared messages.

Lua fixtures cover delayed equipment updates, duplicate weapons, shields, reloads, manual changes and map refreshes. Live equipment swaps, outdoor joke prompts, map performance and WowUp installation remain unverified.

## 0.51.1 Forever beta

The header checks subzone names and the north gate courtyard when elevation is zero or unavailable. These checks use local map data and add no saved fields or shared messages.

Lua fixtures cover the courtyard, adjacent underground rooms, localized ruins names and cached service pins. Live elevator transitions and WowUp installation remain unverified.

## 0.51.0 Forever beta

The new direct guild report covers consumable needs and skill-up materials. It defaults to retained sharing for new and previously fully shared profiles, expires within one day and excludes bag counts. Tests cover permission changes, older clients, malformed reports and the mailbox recipient checks. Craft requests create editable drafts and leave sending to the player.

The map shortcut has no default key. Weapon restoration, vendor sparkles and both social reactions are optional. The package includes the keybinding definition alongside the existing manifest assets. Local fixtures exercise map controls, quest pickups, crafting prices and sources, equipment changes and mail drafts. Live key assignment, combat restrictions, mail delivery, map rendering and WowUp remain unverified.

## 0.50.1 Forever beta

Manual panning on the outdoor header map uses the bounds of the widest available map. The view stays local to the open map and adds no saved fields or shared messages.

Lua 5.1 fixtures check the Orgrimmar gate, zoom after dragging, world corners, region changes, delayed centering of a visible portrait and uninterrupted browsing with the portrait offscreen. Live rendering, frame timing and WowUp installation remain unverified.

## 0.50.0 Forever beta

The header and dungeon guide assemble visible map layers locally. The new mask trims their decorative edges. Pausing waypoint advice uses the existing character setting and stops route sharing. Gathering highlights use game markers and short-lived observations from matching minimap tooltips. These changes add no new shared data.

Lua 5.1 fixtures cover zoom and pin placement, the Orgrimmar approach, waypoint controls and gathering sightings. Actual terrain rendering, live minimap tooltips, QuestieDB integration, combat behavior, frame timing and WowUp installation still need in-game or client checks.

## 0.49.0 Forever beta

The tracker uses local map markers and world coordinates to follow zone changes. Minimap tracking checks available game markers and matching mouseovers. Mail autofill uses existing eligibility data and leaves sending to the player. The new quest item strategy ranks carried deliveries on the leader’s shared route. Personal bank visits and item counts stay local.

Lua 5.1 fixtures cover city gates, map closure, minimap visibility, buff placement, resource tracking, mail preferences and item routing. The live client build, QuestieDB integration in game, combat behavior, frame timing and WowUp installation remain untested for this release.

## 0.48.0 Forever beta

Current Region filters destinations locally before planning. Predicted chain pickups stay on personal routes. The guild gear comparison reads the equipped slots it needs locally and uses existing guild data. It adds no shared fields or saved gear records.

The local review used Lua 5.1 fixtures and selected Barrens records from QuestieDB 1.1.17. Live client build, gameplay, combat UI and WowUp installation remain untested for this release.

## Maintainability

Luacheck checks production Lua and fixtures. The router now lives on the private addon table, and lint found a dead waypoint helper and several shadowed locals that have been cleaned up. GitHub CI runs lint, the isolated Lua 5.1 suite, and package tests with a read-only checkout and no release secrets.

`QuestLoom.lua` and `QuestTracker.lua` remain the largest modules. A useful next refactor would separate the map drawing adapter from the route event controller and split tracker panels by ownership. Keep such changes separate from routing behavior changes and use the existing tests to protect observable behavior. The frame fixtures exercise UI callbacks but cannot measure real client layout or taint.
