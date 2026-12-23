# Guild Info validation

WoW Forever interface 16001. See the [player guide and rollback](GUILD_MATCH_MAKER.md) and [schema 2 specification](GUILD_PROTOCOL.md). The results below come from isolated Lua 5.1 fixtures and Python tests. No changes were made to a live guild.

## Headless evidence

| Area | Evidence |
| --- | --- |
| Removal | `guildmigration.lua` repeats initialization with old backup, job, planner and live preference fields. `guildfinder.lua` installs throwing API traps and checks the call count. `test_guild_talents.py` checks runtime files in TOC order for forbidden symbols. |
| Offline comparison | `guildexchange.lua` runs direct discovery with the window closed, owner and two alts, paged history, profile reload, a same-guild alt, lost packets, permission changes in flight and expiry. A cloned account table simulates saved data. |
| Experimental relay | The same suite takes A offline before C joins B. It checks original observation time, indirect source after reload, onward delivery to D, sensitive-section exclusion, direct-only operation, untrusted hints, delayed withdrawal and replay. The verifier fixture accepts a previously bound exact byte sequence and rejects changes. No production cryptography is enabled. |
| Identity and transport | Roster and exchange tests exercise incomplete membership, identity ambiguity, guild change, corrupted saves, retention, manual clearing, damaged and missing fragments, unsupported schema, delayed packets, competing traffic and throttle backoff. |
| Equipment and talents | `guildgear.lua` checks suffix-dependent stats, copy binding, interval endpoints, weaker rings, unique constraints, two-hand tradeoffs and hidden stats. `guilduxevidence.lua` checks loading, scoring and privacy. `guildui.lua` exercises active-group currency reads and a manual build switch. Rank validation covers all nine class dictionaries. |
| Party and quests | `guildgroups.lua` compares the 16-state dungeon assignment against brute force across 200 generated cases. Weights for quests, loot, level, interest, travel, talents and rested XP start at 25, 20, 15, 15, 10, 10 and 5 percent. `guildparties.lua`, `guildquests.lua` and party suites cover ownership, partial groups, recovery, evidence gaps, party plans and route handoff. |
| Services and UI | `guildservices.lua` and `guildui.lua` cover recipe evidence, changing bank access, repeated shopping additions, all 10 sections, navigation, dragging, layout bounds, scroll retention, popup dismissal and automatic permission changes. `settings.lua` exercises the separate Guild tab in Config. Existing route, tracker, auction, inventory, planner, profession and travel tests also run. |

### Mage regression

The screenshot alone cannot establish the live state of each slot. The reproducible level 33 Mage fixture reports two empty slots (neck and off-hand) and fifteen confirmed IDs awaiting readable data. The robe in slot 5 becomes scorable when its exact item data arrives. The other synthetic IDs deliberately lack matching evidence. An unreadable call, missing link, unsupported suffix or missing model remains unresolved. A separate privacy state prevents disclosure. Compare the equipped rows before and after Rescan to diagnose a particular client.

The class specialization label can be Mage even when the first tree is Arcane. The synthetic active combat config differs from the generic active config and returns currencies in a different order. Matching by trait group recovers Arcane 22, Fire 0 and Frost 2. The second spec has its own timestamp. Missing individual ranks cannot be inferred from totals. Staged changes need to be applied in game.

### Dressing Room and navigation

The UI fixture exercises collapsed and expanded filters, navigation selection, late roster initialization, privacy tabs, preview dismissal, direct permission confirmation and private replacement. The set example includes a repeated ID, zeroes and a negative sentinel. Tests reject missing, extra, overflowing and noncanonical values, text injection and unknown versions. The exchange fixture checks compatible and older peers, direct transfers, changed alt content and withdrawal.

On a live Forever client, verify these actions with consenting players.

1. Check sidebar icons, active highlights, row recycling, compact search and filter wrapping, focus and modal dismissal. Compare character portraits in range, out of range and after changing target.
2. Open the native Dressing Room, reset the outfit, copy a custom set and test an import. Compare appearance, both shoulders and hidden slots. Check native command availability and the copy fallback. Ensure the action opens no public message and changes no equipment.
3. Drag a model to rotate it. Test missing model APIs, cold item caches, partial gear links, switching targets, character changes and combat restrictions.
4. Verify that a saved private look stays local. Confirm direct session and retained sharing separately on two clients. Check preview after reconnect, withdrawal, replacement and an older client without outfit support.

### Synthetic captures

These images render exported window models with approximate styling. They can be reproduced without game data. They do not establish actual Blizzard font metrics, hardware input behavior or protected API access.

[Overview](fixtures/guild-overview-comparison.png) · [Dressing Room](fixtures/guild-outfit.png) · [Compact equipment](fixtures/guild-equipped-compact.png) · [Characters](fixtures/guild-characters.png) · [Sharing](fixtures/guild-sharing.png) · [Character data](fixtures/guild-settings.png)

Frame bounds exercised at 1024×768 (scale 1 and 1.8), 1280×720 (1.38) and 1920×1080 (1). Capture export also exercises 1.15 and 1.25 scales, long Unicode names and narrow equipment details.

## Reproduction

Run from the repository root. The renderer additionally uses Pillow and DejaVu Sans. Use a temporary directory for generated evidence.

```sh
set -e
out=$(mktemp -d)
luacheck --no-color --quiet *.lua tests
LUA_BIN=lua5.1 ./tests/run.sh
python3 -m unittest discover -s tests -p 'test_*.py'
python3 scripts/package_release.py --addon QuestLoom --output-dir "$out"
unzip -t "$out"/*.zip
QUESTLOOM_GUILD_FIXTURE="$out/models.tsv" lua5.1 tests/guildui.lua
python3 scripts/render_guildui_fixture.py "$out/models.tsv" "$out/images"
lua5.1 scripts/benchmark_guild_sync.lua
lua5.1 scripts/benchmark_guild_gear.lua > "$out/gear.csv"
lua5.1 scripts/build_guild_gear_cardinality.lua > "$out/cardinality.lua"
cmp GuildGearCardinality.lua "$out/cardinality.lua"
python3 scripts/build_guild_talents.py "$TREES" "$out/talents.lua"
cmp GuildTalentCatalog.lua "$out/talents.lua"
```

The 0.28.0 public snapshot has 38 Lua suites and 12 Python tests. The temporary ZIP passed integrity checks. Both regenerated tables matched byte-for-byte. The final two commands require the pinned nine-class JSON tree directory in TREES. The existing gear input catalog was reused. The six-bit base stratum of the synthetic gear benchmark had 22,848 samples, 529 modeled gains, 494 clear calls, zero false clear calls and zero missed gains. This checks classification against the same scoring model. It cannot validate a player’s real upgrade.

## Sync profile

One synthetic publisher grants basic, two-build equipment and zone to one empty receiver for N characters. Each client has the provisional queue budget. A virtual clock advances in 250 ms increments. Cold and revision bytes sum both directions excluding transport overhead. Idle is one second following an unchanged publish, shorter than a heartbeat. Sparse updates change the zone on the ceiling of 1% of subjects. Dense updates refresh the zone across the roster. First match uses an actual synthetic chest comparison. Hash iteration order and CPU times vary.

| N | Serialized B | Heap Δ KiB | Peak tick ms | Serialize ms | Cold B | Idle B | Sparse B | Dense B | First match s | Peak queue | Assemblies | Retries | Initial publish ms |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
50 | 76201 | 251 | 0.60 | 1.77 | 45984 | 0 | 312 | 15664 | 10.25 | 88 | 2 | 0 | 3.91
100 | 152277 | 524 | 0.64 | 3.39 | 91836 | 0 | 312 | 31416 | 4.00 | 188 | 2 | 0 | 8.28
250 | 381078 | 1195 | 0.90 | 9.31 | 229945 | 0 | 939 | 78818 | 9.00 | 488 | 2 | 0 | 16.52
500 | 763102 | 2457 | 1.43 | 23.62 | 460810 | 0 | 1567 | 157839 | 15.50 | 988 | 2 | 0 | 36.15
1000 | 1527078 | 4912 | 2.52 | 44.94 | 922486 | 0 | 3137 | 316099 | 18.50 | 1988 | 2 | 0 | 77.59

Peak tick measures CPU for the two protocol pumps and delivery. Heap is the collected process change after initial publication through cold sync. Serialized bytes and time use a compact Lua table writer on the receiving account as a logout proxy. Creating 3,000 local sections in one call took about 78 ms. That synthetic single-owner extreme can exceed a frame. Real guilds distribute scans among owners. Measure the UI, concurrent senders, saved-file writes and actual frame cost separately before increasing limits. The separate reconnect test queues 120 jobs against competing bandwidth and checks bounded sends. No throughput or universal offline delivery guarantee follows from this fixture.

## Live gates still open

1. In a consenting test guild on WoW Forever, check roster club IDs, GUIDs, realm fallback, incomplete responses, guild changes and secret values. Confirm existing guild text stays untouched, the transition notice appears once where appropriate and old clients retain their live behavior.
2. Recheck the Mage’s actual config, currency and rank APIs, both outfits, staged changes, icon and prerequisite tooltips, hidden slots, real links, scaling, binding, randomized suffixes, set effects, weapon training and cache events. Check optional QuestieDB and AuctionDB present and absent, gated quests, localized names, craft yields, changing bank access and manual travel actions.
3. Run two independent clients, leave the viewer closed, share two alts and verify the intended addon whisper recipients, no visible chat, 255-byte budget, blocked distribution, competing addons, throttling and party responsiveness. Log out the owner. Reload, restart and switch the receiver’s character. Check original ages, absence of live actions, gear comparisons, withdrawal, ignore, guild exit and actual SavedVariables serialization. An interrupted logout may lose the last session.
4. Run staggered A → B → C with no A/C overlap and repeat with forwarding disabled, offline revocation and a fourth client. Check indirect ages and warnings. Measure journal recovery, simultaneous invitations, burst behavior, client memory, frame and logout costs. Never enable verified relay until a reviewed implementation, key generation, storage, independent binding, rotation, recovery and frame cost pass review.
5. Capture actual screens at the listed sizes and additional UI scales. Check mouse, keyboard, gamepad where supported, focus order, Escape, long translations, clipping, recycled rows, search drafts, drag bounds and other addons. The fixture renderer is a visual reference only.

## 0.28.0 catalog checks

The equipment generator checked the database, tooltip and MIT license hashes against the pinned WoWSims Forever inputs. The talent generator verified the nine class trees from the same revision `bac973f933a7a1e6d1fddf366788516a19efa668`. Both catalogs, the gear cardinality table and the quest catalog reproduced byte for byte. The two WoWSims catalogs include their attribution and license. QuestieDB remains optional and separate.

The equipment model uses scaling option 0. Of 7,852 catalog entries, 6,508 also appeared in the Forever items comparison at revision `8e94d55230cbf164f2bb2ade8d8d49ce1040c7ca`. Among those, 487 item levels differed and 26 binding values differed or lacked evidence after normalizing text labels. The comparison file stays outside the release. Transfer checks use the game’s item information and the selected copy’s binding state. Equipment scores use readable client stats. Unsupported scores and weapon damage mismatches still need review. These checks cannot certify live-client item data.
