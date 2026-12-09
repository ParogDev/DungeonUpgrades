# Dungeon Upgrades

A World of Warcraft: Forever addon. It lists the dungeon boss drops and dungeon quest rewards that are upgrades for the specs you follow in [Cheap Upgrades](https://www.curseforge.com/wow/addons/cheap-upgrades), limited to the dungeons your level is right for.

It needs two other addons, installed separately. It only reads them while the game runs and ships none of their code or data:

- **Cheap Upgrades** scores every item, with its own stat weights, for each spec you tick in its settings.
- **Dungeon Journal** (ForeverDungeonJournal, `/dj`) provides the bosses, boss levels, loot and dungeon quests.

## Use

`/dup` (or the addon compartment button) opens the window. `/dup status` prints what it found.

- One column per followed spec: `+N%` is Cheap Upgrades' verdict for that spec, `-` means no upgrade.
- Items you can't equip yet say "at level N" in orange.
- Choose-one quest rewards are joined by a gold line.
- Hover a row for the game tooltip, with Cheap Upgrades' block on it. Click it to open its boss in the Dungeon Journal.

## Which dungeons show

Each dungeon has a level window per spec:

- **DPS and tanks**: from 2 below the hardest boss up to the top of the journal's range. Forever's miss chance jumps when a target is 3 or more levels above you.
- **Healers**: the journal's whole range.
- Without boss levels, the journal's range for everyone.

A dungeon shows when your level is inside the window of at least one followed spec. A spec whose window you haven't reached yet shows "opens at N" in its column; its verdicts stay visible but dimmed and don't count as upgrades. Dungeons you have outlevelled are hidden and counted in the footer.

The **level window** slider (±0 to ±10) widens both ends of every window. It resets when you log out.

## Troubleshooting

If either addon is missing, the window names it and says what to enable. If an addon changed the functions or tables this one reads, the window and `/dup status` name the function or table.

## Licence

MIT. Cheap Upgrades and the Dungeon Journal belong to their authors and are not part of this addon.
