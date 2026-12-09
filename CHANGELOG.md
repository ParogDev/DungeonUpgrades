# Changelog

## 0.2.0

- An overview of every dungeon replaces the single list. One row per dungeon on a shared level axis from 10 to 60: a grey box for the journal's range, a gold bar for the DPS and tank window, a teal bar for the healer window, a line at your level. A bar is bright when you are inside it.
- Each dungeon gets a score per followed spec: the expected upgrade per run. For each gear slot, the best drop's chance times its upgrade percentage, added up over the slots (the best two for rings and trinkets). The row also shows how many upgrades count ("5 of 9") and the top three drops.
- Drop chances come from Wowhead Forever's kill counts, shipped in `Data/DropChances.lua`. A drop without a figure counts as 1 in N of its boss's loot list (1% for trash) and shows with `~`. A score gets `~` when more than a third of it rests on such estimates. Without the file, everything runs on estimates under an orange warning.
- Quest rewards have their own Quest column and stay out of the per-run score.
- The slider is gone. **Open now** ranks the dungeons a followed spec can run and lists the ones opening within 3 levels; **All** shows every dungeon, outlevelled ones dimmed. Click a spec column to sort by its score, or Dungeon to sort by level.
- Click a row for the dungeon detail: bosses, trash and quest rewards, each item with its upgrade per spec and its drop chance. Bright green counts in the score; dark green is an upgrade a better drop already covers.
- No more loading stutter: items are loaded and scored a few per frame (at most about 3 ms per frame), open dungeons first, starting 5 seconds after login or when the window opens, whichever comes first. A thin gold bar and the footer show progress; rows re-sort at most twice a second. `/dup status` and the selftest report the load time and the worst frame.
- At logout the ranked summary per spec is saved in `DungeonUpgradesDB.summary`.

## 0.1.0

- First version: dungeon boss drops and quest rewards that Cheap Upgrades scores as upgrades for your followed specs, filtered by a per-role level window with a ±N slider. `/dup` and the addon compartment open the window.
