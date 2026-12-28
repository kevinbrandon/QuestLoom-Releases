# Level 60 talent builds

QuestLoom includes these read-only PvE targets from the Icy Veins WoW Forever guides, checked in December 2026. The numbers follow the three tree headings from left to right. The source guides supply the finished builds. QuestLoom suggests a leveling order based on those targets. It starts with the tree that has the most points, prioritizes the deepest available talents and resolves ties in catalog order. This is a path to the chosen PvE build, independent of your spent points.

Each preview opens at your current character level. Drag the level slider or use the minus and plus buttons to step through the build. The first point is at level 10. The cyan border marks the selected level’s point and the next suggestion appears beside it. **List** highlights the same talent. At level 60 the preview matches the full guide.

In **Characters**, choose **Inspect talents**, select **Primary** or **Secondary**, then choose **Icy Veins**. Hover over a talent to compare the shared rank with the target. **List** shows both ranks for a whole tree. Choose **Primary** or **Secondary** to return to the character's build.

When a character has no shared ranks, **Icy Veins builds** opens the class guides directly. QuestLoom never applies points or sends the chosen guide to other players.

| Class | Icy Veins guide and variant | Points |
| --- | --- | --- |
| Warrior | [Arms · Two-handed](https://www.icy-veins.com/wow-forever/arms-warrior-melee-dps-pve-spec-builds-talents) | 32 / 17 / 2 |
| Warrior | [Fury · Dual wield](https://www.icy-veins.com/wow-forever/fury-warrior-melee-dps-pve-spec-builds-talents) | 18 / 33 / 0 |
| Warrior | [Protection · Raids](https://www.icy-veins.com/wow-forever/protection-warrior-tank-pve-spec-builds-talents) | 5 / 15 / 31 |
| Paladin | [Holy · Healing](https://www.icy-veins.com/wow-forever/holy-paladin-healer-pve-spec-builds-talents) | 31 / 8 / 12 |
| Paladin | [Protection · Holy hybrid](https://www.icy-veins.com/wow-forever/protection-paladin-tank-pve-spec-builds-talents) | 23 / 28 / 0 |
| Paladin | [Retribution · Shockadin](https://www.icy-veins.com/wow-forever/retribution-paladin-melee-dps-pve-spec-builds-talents) | 21 / 0 / 30 |
| Hunter | [Beast Mastery](https://www.icy-veins.com/wow-forever/beast-mastery-hunter-ranged-dps-pve-spec-builds-talents) | 31 / 20 / 0 |
| Hunter | [Marksmanship · Pet](https://www.icy-veins.com/wow-forever/marksmanship-hunter-ranged-dps-pve-spec-builds-talents) | 16 / 31 / 4 |
| Hunter | [Survival · Melee weaving](https://www.icy-veins.com/wow-forever/survival-hunter-melee-dps-pve-spec-builds-talents) | 0 / 20 / 31 |
| Rogue | [Combat · Sinister Strike](https://www.icy-veins.com/wow-forever/combat-rogue-melee-dps-pve-spec-builds-talents) | 16 / 35 / 0 |
| Rogue | [Subtlety · Bleed](https://www.icy-veins.com/wow-forever/subtlety-rogue-melee-dps-pve-spec-builds-talents) | 15 / 5 / 31 |
| Priest | [Discipline](https://www.icy-veins.com/wow-forever/discipline-priest-healer-pve-spec-builds-talents) | 31 / 20 / 0 |
| Priest | [Holy](https://www.icy-veins.com/wow-forever/holy-priest-healer-pve-spec-builds-talents) | 17 / 34 / 0 |
| Priest | [Shadow](https://www.icy-veins.com/wow-forever/shadow-priest-ranged-dps-pve-spec-builds-talents) | 15 / 3 / 33 |
| Shaman | [Enhancement](https://www.icy-veins.com/wow-forever/enhancement-shaman-melee-dps-pve-spec-builds-talents) | 17 / 34 / 0 |
| Shaman | [Enhancement · Dungeons](https://www.icy-veins.com/wow-forever/enhancement-shaman-melee-dps-pve-spec-builds-talents) | 9 / 34 / 8 |
| Shaman | [Restoration](https://www.icy-veins.com/wow-forever/restoration-shaman-healer-pve-spec-builds-talents) | 0 / 10 / 41 |
| Mage | [Arcane · Fire](https://www.icy-veins.com/wow-forever/arcane-mage-ranged-dps-pve-spec-builds-talents) | 32 / 16 / 3 |
| Mage | [Fire · Arcane](https://www.icy-veins.com/wow-forever/fire-mage-ranged-dps-pve-spec-builds-talents) | 16 / 32 / 3 |
| Mage | [Frost · AoE](https://www.icy-veins.com/wow-forever/frost-mage-ranged-dps-pve-spec-builds-talents) | 18 / 0 / 33 |
| Warlock | [Affliction](https://www.icy-veins.com/wow-forever/affliction-warlock-ranged-dps-pve-spec-builds-talents) | 35 / 11 / 5 |
| Warlock | [Demonology · Succubus](https://www.icy-veins.com/wow-forever/demonology-warlock-ranged-dps-pve-spec-builds-talents) | 2 / 31 / 18 |
| Druid | [Restoration](https://www.icy-veins.com/wow-forever/restoration-druid-healer-pve-spec-builds-talents) | 18 / 0 / 33 |

## Updating the targets

Match each talent by name to its class and tree in the pinned Forever catalog. Record one digit per node in catalog order in `GuildTalentGuides.lua`. Check every tree total against the guide and add its source above. QuestLoom checks the node count, rank limits, tier requirements, prerequisites and 51-point total before offering a build. Run `lua5.1 tests/guildui.lua` after updating the expected coverage.
