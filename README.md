# Dungeon Upgrades

A World of Warcraft: Forever addon. It ranks every dungeon by how much a run is likely to upgrade your gear, for the specs you follow in [Cheap Upgrades](https://www.curseforge.com/wow/addons/cheap-upgrades), and lists the drops and quest rewards behind each score.

It needs two other addons, installed separately. It only reads them while the game runs and ships none of their code or data:

- **Cheap Upgrades** scores every item, with its own stat weights, for each spec you tick in its settings.
- **Dungeon Journal** (ForeverDungeonJournal, `/dj`) provides the bosses, boss levels, loot and dungeon quests.

## Use

`/dup` (or the addon compartment button) opens the window. `/dup status` prints what it found and how long loading took.

### The overview

One row per dungeon, on a level axis from 10 to 60:

- The grey box is the journal's level range.
- The gold bar is where DPS and tanks can run it: from 2 below the hardest boss up to the top of the range. Forever's miss chance jumps when a target is 3 or more levels above you.
- The teal bar is the healer window: the journal's whole range.
- The white line is your level. A bar is bright when you are inside it.

**Open now** ranks the dungeons a followed spec can run at your level, then lists the ones that open within 3 levels ("at 58"). **All** shows every dungeon, outlevelled ones dimmed. Click a spec's column head to sort by its score, or Dungeon to sort by level.

### The score

One score per followed spec: the expected upgrade per run, in percent. For each gear slot, take the drop with the highest chance x upgrade %, then add the slots up. Rings and trinkets have two slots, so the best two count there. Example: Dire Nail drops 29% of the time and is a 9% upgrade, so it adds 2.6.

- **Items** "5 of 9": 9 upgrades drop there, 5 count (the best per slot).
- **Quest**: the best reward still to collect. A quest is done once, so it stays out of the per-run score.
- **Best drops**: the three drops worth the most, with their share of the score.
- "so far" means items are still loading and the score is still growing.

### Drop chances

The chances come from Wowhead Forever's kill counts per boss, shipped in `Data/DropChances.lua`. A drop with no figure is estimated as 1 of the items on its boss (`~11%`, grey), a trash drop as 1%. A score gets `~` when more than a third of it rests on estimates. If the file is missing, an orange strip says so and every chance is an estimate.

### The detail

Click a row: the bosses in journal order, then trash and quest rewards. Each item shows its upgrade for every followed spec and its drop chance. Bright green counts in the score; dark green is an upgrade that a better drop for the same slot already covers. Choose-one quest rewards are joined by a gold line. Hover an item for the game tooltip, with Cheap Upgrades' block on it; click it to open its boss in the Dungeon Journal.

### Loading

The window opens at once: names, bars and the filter need no item data. Items are loaded and scored a few per frame, at most about 3 ms of each frame, open dungeons first. Scoring starts 5 seconds after login, or when you open the window, whichever comes first, and again whenever Cheap Upgrades re-evaluates (gear, level or followed specs changed).

### Outside the game

At logout the top five dungeons per spec are written to `DungeonUpgradesDB.summary` in the SavedVariables file, with the score, "N of M" and the top drops.

## Troubleshooting

If either addon is missing, the window names it and says what to enable. If an addon changed the functions or tables this one reads, the window and `/dup status` name the function or table.

## Regenerating the drop chances

`tools/gen_drops.py` and `tools/collect_drops.js` rebuild `Data/DropChances.lua` from Wowhead Forever's NPC pages; the steps are at the top of `tools/gen_drops.py`. Neither ships with the addon.

## Licence

MIT. Cheap Upgrades and the Dungeon Journal belong to their authors and are not part of this addon. Drop chances are derived from Wowhead's published kill counts.
