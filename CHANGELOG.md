# Changelog

## 1.1.0 (2026-12-22)

- In a group, a line under the NPC of a step that has you accept quests says whether they can be shared: one of
  you picks them up and shares them, or everyone has to go there. Steps with shareable and unshareable quests list
  them by kind; the tooltip shows each quest and where the answer comes from. Escort-style quests show "Group
  quest" (the others nearby are asked to accept too).
- The answer comes from the game for quests your characters have had in their quest log (remembered account-wide),
  then from ForeverDungeonJournal's checked list, then from Questie's Classic quest flags (marked "(Questie)" when
  it says not shareable, since Forever made some of those shareable). Forever's own quests are "unknown" until seen
  in the game.
- "Not in your quest log" lines add "or have it shared" when the quest can be shared.
- `/rxph share` switches the line between only in a group (default), always and off; `/rxph status` shows how many
  quests' answers are known.

## 1.0.1 (2026-12-19)

- The lines no longer cover RestedXP's steps when the window sits near the top of the screen: RestedXP then hangs its
  current steps below the window, and the lines now go under the steps (or over the window when there is no room
  below).
- The panel grows wider than the RestedXP window when a line needs it (up to 520 px), instead of cutting the line off.

## 1.0.0 (2026-12-19)

- Lines under the RestedXP window show the NPC of each current step with zone and coordinates (from the guide, or
  from Questie when the guide has none, the dungeon entrance for NPCs inside a dungeon, "walks around" for NPCs on a
  route). Left-click routes there with Shortest Path Forever, right-click sets a map pin and opens the world map.
- When Questie's position for the NPC differs from the guide's, a second line shows Questie's.
- A quest whose pre-quest you don't have shows "Missing pre-quest" with where the chain starts, the whole chain on
  hover, and a Skip button. Quests the guide wants you to turn in that are not in your quest log are shown the same
  way.
- `/rxph autoskip` (off by default) skips quests with a missing pre-quest automatically, after 3 seconds.
- "Arrow lost" line when Shortest Path Forever stopped following the guide; one click resumes it.
- Repairs RestedXP's own "Missing pre-requisites" warning, which Questie 12's plain-function `GetQuest`/`IsDoable`
  had silently switched off.
- `/rxph where <name>` finds an NPC in Questie and routes there.
