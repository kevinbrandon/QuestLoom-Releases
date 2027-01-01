# Guild Info

Click the **Guild Info** tabard on the minimap or type `/ql guild`. Drag the tabard around the minimap to reposition it. Turn off **QuestLoom Config → Minimap → Show Guild Info on the minimap** to move the shortcut back to the tracker header. The ordinary roster works with sharing off. WoW delivers addon messages in game. There is no Discord service, chat transcript, central database or requirement to change guild text. Party itinerary and progress still use their own party exchange.

**Character data is shared by default** once WoW verifies your character in the guild roster. If you have no saved choices for that character in this guild, most categories start at **Retained**. **Pet and demon training** starts private, so Hunters and Warlocks may see **Mixed**. Enable it to share a one-day snapshot of the active companion’s abilities and observed training needs directly with compatible guildmates. Online guildmates running QuestLoom can keep scans including exact gear, talents, quest history, recipes and reputation for up to 90 days. Active goals and material requests expire within one day. Live item checks are **Session only**. Privately saved Dressing Room sets stay private until you choose to share them.

**Consumables and skill-up materials** starts at **Retained** for new characters and previous full-sharing profiles. Direct reports expire within a day. They include bandage and potion needs, plus material IDs and the profession each can help level. Bag and bank counts stay local. Select **Private** under **Sharing → Character data** to opt out.

**Character progress** shares up to 12 timestamped readings per chart directly with compatible guildmates. These include wallet balances down to copper, XP and profession ranks. Account totals and guild bank balances stay local. Progress starts at **Retained** for new profiles and for characters using the previous full sharing defaults. To stop sharing these graphs, choose **Private** under **Sharing → Character data → Character progress**. Choose **Session only** for temporary sharing.

To stop sharing character data, shift-click **All categories** under **Sharing → Character data**. You can also choose an unconfigured alt and shift-click **All categories** before its first login to keep it private. Use **Withdraw all shared characters** to stop across your account in this guild, including future defaults. Recipients may still have earlier copies. Live profile, BattleTag, linked alts and forwarding have separate controls.

**Profiler and auction diagnostics** also have a separate control. With guild sync active, QuestLoom automatically answers a guildmate’s request for a 10-second performance sample or a snapshot of `/ql scan debug`. The snapshot includes scan and peer transfer statistics and omits player names, trust scores and item lists. Only the requester receives the report. It clears from QuestLoom after ten minutes, though the requester can copy it. Turn off **QuestLoom Config → Profiler → Auto-reply to guild requests** to opt out for this character in this guild.

## Start with an offline loot check

1. On each character, open **Overview → Check a drop → Equipped**. Wait for item data. Use **Rescan** after changing gear. Switch builds manually and equip the intended outfit before scanning again. Each build has its own observation time. A single observed outfit supplies no evidence for the second one.
2. From any character in the same guild, go to **Sharing → Character data → Choose character**. Select your scanned character or same-guild alt. Check that **Level and class** and **Both equipment scores** show **Retained**. Logging in on an alt lets it share its own data. Enabling an alt’s categories from another character shows recipients the link between the two. You can share without a BattleTag.
3. Leave the two players online together long enough to sync. The recipient can keep the window closed. Check **QuestLoom Config → Guild** for transfer status. A clean logout or `/reload` saves eligible records. A crash may lose changes.
4. The recipient can now open **Overview → Check a drop** and choose a bag item, paste a link or Shift-click it. Look at the exact copy, its trade status, build, slot, source, scan age and reason. Include offline characters. Review future levels separately. A score increase is an estimate. Use a local reminder or contact the owner yourself. **Check live** asks a selected online owner about that specific item after confirmation. The owner can disable replies under **Answer live item checks**.
5. If you see only roster information, check membership, scope, consent on the sending character, retention on the receiver, observation age and whether the clients overlapped. **Sync now** retries discovery within the same traffic limits. Refresh keeps retained data. **Copy report** provides diagnostic counters without names, links or profile contents.

## Find a recipient from your bags

Hover over an unbound item with Guild Info closed or open. QuestLoom checks the exact roll against each character’s class, level and last active build. It uses shared equipment scores or the matching exact gear scan when available. Hovering sends no comparison requests.

**Best guild upgrade** favors the largest gain over the top of the equipped score range. If only possible upgrades remain, **Possible guild upgrade** shows the largest potential gain. Ordinary leveling armor missing from the catalog can use the client’s armor type and stats for a possible match. Check special restrictions and effects before trading. Newer scans break ties.

QuestLoom compares the same roll with your current equipment locally. **Upgrade for you** replaces the guild suggestion when your score gain is higher, and mail autofill leaves the recipient blank. **Check a drop** excludes smaller gains. Equal gains or unreadable personal gear still allow guild suggestions.

Bound copies, outdated builds, unverified profiles and unknown slots produce no suggestion. **Overview → Check a drop** also lets you inspect alternate builds and future levels. Disable **Show guild loot suggestions in item tooltips** under **QuestLoom Config → Guild** to hide recommendations.

## If character sharing is waiting

The live profile can be sent before QuestLoom identifies your character in the roster. Open **Sharing → Character data** or **Audience preview**. **Retry** immediately checks the roster WoW has loaded. During the 20-second request cooldown it still checks locally. It never asks guildmates to send profiles. The view also rechecks incomplete identification as the roster loads.

If WoW omits the realm name, QuestLoom can use the guild club ID automatically. “Club self marker” means WoW identified your character in the guild roster. No action is needed for that message.

If the issue persists, **Copy report** selects a short diagnostic with the reason, roster counts and request status. It omits guild and character names, BattleTags, IDs and profile contents. Conflicting entries keep character sharing unavailable until WoW supplies a unique match.

## Preview and share a look

1. Open **Overview → Check a drop → Dressing Room**. **View character** shows a rotatable model when the client supports it. **Open Dressing Room** opens WoW’s own window using an equipped item. You can also Ctrl-click an equipped item.
2. Use **Reset** for your current look. Choose **Link Custom Set → Copy to Clipboard**. Return to **Overview → Check a drop → Dressing Room → Paste custom set**, paste the complete `/customset v1` command and choose **Review set**.
3. Choose **Preview set** to try it on your character. If the native command handler is unavailable, QuestLoom selects the command for you to copy and paste into WoW chat yourself. **Copy set** lets you share the same command manually. QuestLoom never posts it to chat.
4. **Save privately** keeps one appearance for this character and guild. **Set sharing** lets you confirm direct session or retained sharing with compatible guildmates. Each replacement starts private. Use **Private · withdraw** or **Remove set** to withdraw permission for this character’s look across your account in this guild. Earlier copies can survive withdrawal.
5. Under **Characters**, select a guildmate with a shared set to preview or copy it. **View character** can show a nearby target, focus or party member whose character ID matches. Offline characters can share a look without a live model. If exact gear links were shared, **Try primary gear** or **Try secondary gear** overlays known visible items on your character. Missing items and custom appearances can change the result.

The set records a look at import time. Import again after changing it. Appearance IDs cannot establish stats, ownership, enchantments or upgrade scores. Exact items and gear scores remain separate sharing choices.

## Set several permissions at once

In **Sharing → Character data**, click the button beside **All categories** or a single row. Each click cycles through **Private → Session only → Retained → Private**. When categories differ, the button shows **Mixed** and the first click selects **Session only**. You can override individual rows after a bulk change.

**All categories** covers the selected character, including exact gear, future scans of unscanned categories and a valid saved Dressing Room set. Live item checks can only be private or session-only. Missing or expired looks are skipped. Bulk changes replace forwarding with the selected direct or private setting. They leave your live profile and other characters alone.

Each click saves your choice for the selected character across your account in this guild. You can switch characters right away. QuestLoom waits half a second before sharing a newly enabled category. Shift-click a category or **All categories** to go straight to **Private**. If you pause on **Retained**, guildmates may keep a copy. Choosing **Private** takes effect immediately.

The selected character can send its own shared data. Enabling sharing for an alt also lets your current character send that category. Guildmates can see this link. Simply viewing an alt’s settings leaves it unlinked. Use **Share from here** and confirm **Link and share** to send its saved direct categories from another character. **Audience preview** shows what the logged-in character has ready to send.

When upgrading, log in first on the character where you previously set permissions. The first saved permissions QuestLoom finds for each character in this guild seed its account settings. Older saves loaded later cannot override your choices.

## Who can see what

- **Share my map position** under **Sharing → Live profile** starts off. Enabling it sends this character’s map ID and coordinates to the guild every five seconds while moving and every fifteen seconds while stationary. QuestLoom keeps only the latest position in memory and stops displaying it after 25 seconds without updates. Turn off this switch separately to stop sending coordinates. Viewing guildmates on the map does not enable sharing.

- **Live profile** keeps the older session exchange. Check active quests, BattleTag and linked alts separately. These settings do not enable persistent sharing. Stop live sharing separately when withdrawing richer profiles.
- **Session only** allows online guildmates to see the chosen category for the session. **Retained** permits a saved copy. Neither allows forwarding. Presence and live checks are temporary. Your bags, bank and personal route remain local.
- **Remember shared guild profiles** starts on for authorized records. Choose 7, 30 (default) or 90 days from observation. Ordinary scans become stale after seven days. Active quest snapshots and material requests last at most one day. Earlier sender deadlines win. Reconnecting or receiving another copy does not refresh a scan.
- **Private** revokes a category. You can also withdraw one character or all shared characters in this guild across your account. Each previous sender processes withdrawals when you next log in on that character. Offline recipients can miss a withdrawal until contact or expiry. Modified clients may keep copies. Review the audience preview before sharing.
- Forget a character or an owner and alts in the directory. **Clear guild cache** allows future sync. Ignore a character to block it persistently. Turn off remembering to clear received records and stop background relay. **Pause profile sync** leaves the older live controls separate. Personal scans remain available.

### Optional relay trial

The safest rollout starts with direct sharing. Every experimental relay switch starts off. **Verified relay unavailable** means this build has no approved signing and trusted-key system. Guildmates cannot independently authenticate a forwarded claim on first contact. Hints can help planning. Confirm directly before relying on them.

For consenting test players A, B and C, use these settings.

1. In **QuestLoom Config → Guild → Show relay options**, A enables **Offer guild-wide sharing** and **Allow my unverified hints**. Under **Sharing → Character data → Guild-wide hints**, check the summaries you want to forward. Only level and class, coarse zone, equipment scores, talent totals, profession ranks and roles or interests qualify.
2. B enables remembering and **Relay for guildmates**. B receives directly from A. Wait for the desired profiles before A leaves.
3. C enables remembering, **Accept indirect profiles** and **Show unverified hints**. Connect B and C. Allow several minutes for peer rotation and transfers. Look for **Via guildmate · unverified** and A’s original scan time. C also needs forwarding enabled to pass the hint on. An indirect copy expires no later than seven days after the original grant. No overlap before expiry means no delivery.
4. To roll back, **Pause relay** on participating clients. Disable forwarding, accepting and offering as appropriate. Turning off the offer withdraws those grants. Regrant Direct explicitly if wanted. Clear received data separately if desired. There is no reason to downgrade the addon or discard personal data.

Individual talent ranks, recipe lists, completed quests, reputation and materials can be shared directly. Forwarding those categories requires verified provenance and is unavailable. Exact gear, active objectives, recovery pins and comparison requests stay direct. The optional legacy BattleTag never enters the relay.

## Finding controls

The left sidebar groups questing, loot and professions, and account controls. Use **Filters** to narrow results or clear filters. The count shows how many options are active in the folded row. Hover to see those choices. A gold bar marks selected controls. Hover over equipped gear to see why a score is unavailable.

**Sharing** separates **Live profile**, **Character data** and **Audience preview**. In **QuestLoom Config → Guild**, use **Show relay options** for experimental relay or **Show sync details** for diagnostics. **Copy sync report** stays available with the details folded. You can also open this tab from **Audience preview → Sync settings**.

## Other views

- **Overview** highlights unresolved gear, party ideas, loot and personal characters. Drag the title bar. On narrow screens use **Section** and **Back to results**. **Characters** searches roster facts and shared information. Offline, owner online and ready are different states. XP bars use local scans or shared XP. Choose **My alts** to see all your saved characters and open their inventories and recipes.
- **Quests** separates shared goals, catch-up, recovery and pinned interests. Include grey quests and widen filters when needed. Pin a recovery target and review the route. History records observed events, including abandonment even without leftover items. A missing log entry proves neither abandonment nor eligibility. Pre-install abandonment is unknown. Optional QuestieDB can improve quest explanations.
- **Crafting** searches your recipes or finds a crafter. Open each profession to scan it. Skill alone cannot establish a recipe. Ingredient details depend on available recipe data. Choose a quantity, check accessible stock and review the shopping delta. **Materials** uses explicit requests. Remote location is approximate.

## Upgrade and storage

At initialization `GuildProfile.Migrate` preserves existing live preferences, personal character records, inventory, recipes, shopping and planner choices. It removes obsolete jobs and the old detail cache. Saved backup text from previous receipts, attempts, manual saves and validation stays inert under `QuestLoomDB.options.localRecovery`. This text is excluded from messages, reports and automatic restore. The old settings key is removed so a second initialization is harmless. Prior publication evidence can trigger a one-time explanation. Existing server text is untouched and can be managed manually in WoW.

Personal `guildScan` records and received `QuestLoomAccount.guildProfileCache` version 2 are separate. Character data permissions live under `QuestLoomAccount.guildSharing` by guild and character. Sender records and personal guild settings live under `QuestLoomDB.options.guildProfiles`. Only current guild members are eligible. Confirmed departures remove data. Partial rosters defer removal. The cache targets 1,000 subjects per guild and 5 MiB estimated payload across guilds. Expired and least recently used optional data go first. The limit does not bound the Lua heap.

See the [wire protocol and score model](GUILD_PROTOCOL.md) and [test results, captures and live checklist](GUILD_MATCH_MAKER_UI.md).

## Class macros

Open **Guild Info → Macros** to see your class and four general shortcuts. Choose **All classes** to browse everything. Filter by use or search for a spell, a command like `/petfollow`, or a targeting term like `@focus` and press Enter. Selecting a macro shows the exact commands.

1. Click **Copy macro**, press **Ctrl+C** while the text is highlighted, then press Escape.
2. Type `/macro` in chat. Choose your character’s tab for class abilities or **General** for shared shortcuts. Click **New**, name the macro and use the question mark for an automatic spell icon. Choose your own icon for commands without a spell.
3. Paste with **Ctrl+V**. Compare the lines with the preview. Drag the icon to your action bar and test the binding somewhere safe.

The library uses English spell names. Check your spellbook for abilities, talents and localized names. Each press uses the first matching condition. A mouseover that matches but is out of range can block the fallback. If Shift changes action bars or fires another ability, move the macro to a key with a free Shift combination. The [Forever Handbook](https://wowforeverhandbook.com/macros) covers the editor and character limit. [SenseOS](https://senseos.gg/guides/wow-forever/macros/) explains stance numbers and conditional targeting.

### First bindings to try

| Class | Example | What to check |
| --- | --- | --- |
| [Warrior](https://foreverdb.net/macros/warrior) | Shield Bash or Pummel | Equip a shield in Battle or Defensive Stance. Berserker Stance selects Pummel. The macro leaves your equipment alone. |
| [Paladin](https://foreverdb.net/macros/paladin) | Might or Wisdom | Hover a friendly frame and use Shift for Wisdom. Check which blessing you would replace. |
| [Hunter](https://foreverdb.net/macros/hunter) | Send or recall pet | Target an enemy to send the pet. Hold Shift to call it back before the next pull. |
| [Rogue](https://foreverdb.net/macros/rogue) | Kick | Set the caster as your focus. Hold Shift to interrupt it in melee range while keeping your current target. |
| [Priest](https://foreverdb.net/macros/priest) | Power Word: Fortitude | Hover a friendly player to return a buff. Move the pointer away to use the selected ally, or hold Shift for yourself. |
| [Shaman](https://foreverdb.net/macros/shaman) | Earth Shock | Set a caster as focus and keep your shock cooldown free for its next cast. |
| [Mage](https://foreverdb.net/macros/mage) | Polymorph | Use the General focus shortcut on your control target. Hold Shift to refresh Polymorph without swapping targets. |
| [Warlock](https://foreverdb.net/macros/warlock) | Spell Lock | Check the active Felhunter’s abilities and distance to the caster. |
| [Druid](https://foreverdb.net/macros/druid) | Growl | In bear form, hover an enemy attacking your healer to taunt it while keeping your main target. |

Macro text stays local. QuestLoom leaves your macro slots, keybindings and action bars under your control.
