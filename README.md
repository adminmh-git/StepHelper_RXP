# RXP Step Helper

A small WoW: Forever addon for RestedXP Guides. It adds a few lines
under the RestedXP window that answer two questions the guide leaves open:

- **"Talk to Gann" — where is he?** The NPC's name, zone and coordinates. Click the line and
  Shortest Path Forever routes you there.
- **Why can't I accept this quest?** When a quest needs a pre-quest you don't have, it says which one, where the
  chain starts, and offers a **Skip** button.
- **Do we all have to go there?** In a group, whether the quest to accept can be shared, so that one of you picks it
  up and shares it with the others.

It also repairs RestedXP's own "Missing pre-requisites" warning, which current Questie versions silently switched off.

Needs RestedXP Guides. Questie is needed for everything except the guide's own coordinates. Shortest Path Forever is
optional: without it a click sets Blizzard's map pin instead.

## What you see

```
⌖ Gann Stonespire  The Barrens 45.9, 77.0  walks around
⌖ Mirelle Dawn  Ashenvale 12.0, 80.0
    Shareable - one of you picks it up and shares it
Missing pre-quest: Tilly's Second Letter                      [Skip]
    Start: Tilly's First Letter at Tilly Brook Orgrimmar 52.0, 41.0
Not in your quest log: Grove Remembrance                      [Skip]
    Pick up at Aldric Stone The Barrens 45.0, 58.0
Arrow lost - click to follow the RestedXP route again
```

- **NPC line:** for each current step with someone to talk to (a `.target`, or the NPC that starts or ends the
  step's quest). The position is the guide's own; when the guide has none, it comes from Questie and says
  `(Questie)`. NPCs inside a dungeon show the dungeon entrance. **Left-click** routes there, **right-click** sets a map
  pin and opens the world map.
- **"Questie has … at":** shown under the NPC line when Questie's position for the NPC is somewhere else than the
  guide's, for example when Forever moved the NPC. Click it to route there instead. `/rxph alt` turns it off.
- **Missing pre-quest:** the guide wants you to accept a quest whose pre-quest is neither done nor in your quest log.
  The line below shows where to go: the first quest of the chain you can pick up, or the one in your log you have to
  turn in first. Hover it for the whole chain. **Skip** skips the quest in the guide, the same as ticking its box in the
  RestedXP window.
- **Not in your quest log:** the guide wants you to turn in or do a quest you don't have (abandoned, or never picked
  up), with where to pick it up.
- **Questie: …:** the guide wants you to accept a quest Questie says you can't take right now for another reason
  (reputation, class, an exclusive quest already done, …).
- **Shareable / Not shareable:** under the NPC line of a step that has you accept quests, whether one of the group
  can pick them up and share them (`/rxph share`: only in a group, the default; always; off). A step with
  shareable and unshareable quests lists them by kind; hover the line for each quest and where the answer comes
  from. `Group quest` means that when one of you accepts, the others nearby are asked to accept too (escort-style
  quests). "Not in your quest log" lines add `- or have it shared` when the quest can be shared. See
  [Where the share answer comes from](#where-the-share-answer-comes-from).
- **Arrow lost:** Shortest Path Forever stops following the guide after you click the map, use Nearby or focus a quest.
  Click the line to hand it back to the guide (the same as its "Resume RestedXP guide").

A pre-quest that is in your quest log is not reported as missing: guides often have you turn it in and take the
follow-up at the same NPC.

### Auto-skip

`/rxph autoskip` turns on skipping quests whose pre-quest you don't have. It is off by default, because Questie's
data for new Forever quests can be wrong. It only acts on pre-quests that are neither done nor in your quest log, and
only after the quest has stayed blocked for 3 seconds (a fresh turn-in takes a moment to count as done). Each skip is
reported in chat.

### Where the share answer comes from

1. **The game.** For every quest in your quest log, the addon asks the client whether it can be shared
   (`C_QuestLog.IsPushableQuest`) and remembers the answer for all characters of the account. "Shareable" is stored at
   once; "not shareable" only while you are in a group and after the quest has been in your log for 3 seconds.
2. **DungeonJournal's list**, when ForeverDungeonJournal is loaded: about 470 hand-checked dungeon quests.
3. **Questie's quest flags.** These come from Classic. Checked against DungeonJournal's list, every quest Questie
   calls shareable was shareable; about one in ten it calls not shareable is shareable on Forever, so those lines
   say `(Questie)`. Questie has no flags for Forever's own quests: they show `Shareable: unknown` until one of your
   characters has had them in the quest log.

Sharing only reaches the others if they meet the quest's requirements too (level, pre-quests).

## The RestedXP fix

RestedXP checks pre-quests with Questie through `db:GetQuest(id)` and `db:IsDoable(id)`. Questie 12 defines these as
plain functions, so the colon call passes Questie's own table as the quest id, Questie answers nothing, and RestedXP's
red "Missing pre-requisites" icon and tooltip never show. RXP Step Helper wraps the two functions so that a colon call
works again; normal calls are passed through unchanged. Questie's answers to RestedXP leave out pre-quests and
objective items Questie doesn't know, because RestedXP reads their names without checking. The fix is only installed
after a test call has shown that Questie really uses plain functions. `/rxph status` shows whether it is active.

## Commands

| Command | What it does |
| --- | --- |
| `/rxph` | List the commands. |
| `/rxph on` / `off` | Show or hide the helper lines. |
| `/rxph autoskip` | Turn auto-skip for missing pre-quests on or off. |
| `/rxph alt` | Turn the "Questie has … at" line on or off. |
| `/rxph share [group\|always\|off]` | When to show whether quests can be shared; without a word it cycles through the three. |
| `/rxph where <name>` | Find an NPC in Questie by its exact name and route there. |
| `/rxph resume` | Shortest Path Forever follows the RestedXP guide again. |
| `/rxph unlock` / `lock` / `reset` | Move the panel freely, or attach it to the RestedXP window again. |
| `/rxph status` | What is loaded, whether the RestedXP fix is active, and how many quests' share answers are known. |

## Install

Unzip the release into `World of Warcraft\_forever_\Interface\AddOns`, so that you have
`AddOns\StepHelper_RXP\StepHelper_RXP.toc`. Restart the game: a new addon folder is not picked up by `/reload`.

## Development

`python -I tests/test.py` runs the addon in embedded Lua 5.1 ([lupa](https://pypi.org/project/lupa/)) against
stand-ins for the client, RestedXP, Questie and Shortest Path Forever (`tests/mock.lua`). `python -I install.py`
builds the zip into `dist/` and installs it; `--release` also makes a GitHub release.

## License

GPL-3.0, see [LICENSE](LICENSE).
