"""RXP Step Helper tests: the addon runs in embedded Lua 5.1 (lupa) against stand-ins for the WoW client,
RestedXP, Questie and Shortest Path Forever (tests/mock.lua).

    pip install lupa
    python -I tests/test.py
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ADDON = os.path.join(ROOT, "StepHelper_RXP")
if len(sys.argv) > 1 and sys.argv[1]:
    sys.path.insert(0, sys.argv[1])
from lupa import lua51  # noqa: E402

FAILS = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def read(path):
    return open(path, encoding="utf-8").read()


def toc_files():
    out = []
    for line in open(os.path.join(ADDON, "StepHelper_RXP.toc"), encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line)
    return out


COLOR = re.compile(r"\|c[0-9a-fA-F]{8}|\|r|\|A:[^|]*\|a ?")


def plain(text):
    return COLOR.sub("", text or "")


class Client:
    def __init__(self, setup=None):
        self.lua = lua51.LuaRuntime(unpack_returned_tuples=True)
        self.load = self.lua.eval("function(code, name, ...) local f, err = loadstring(code, '@' .. name); "
                                  "if not f then error(err) end; return f(...) end")
        self.load(read(os.path.join(HERE, "mock.lua")), "mock.lua")
        self.M = self.lua.globals().MOCK
        if setup:
            self.run(setup)
        self.ns = self.lua.table()
        for f in toc_files():
            self.load(read(os.path.join(ADDON, f)), f, "StepHelper_RXP", self.ns)
        self.M.Fire("ADDON_LOADED", "StepHelper_RXP")
        self.M.Fire("PLAYER_LOGIN")

    def run(self, code):
        return self.load(code, "test")

    def tick(self, sec=0.5):
        self.M.Advance(sec)

    def rows(self):
        rows = self.ns.UI.rows
        out = []
        if rows is None:
            return out
        for i in range(1, len(rows) + 1):
            r = rows[i]
            out.append({"kind": r.kind, "text": plain(r.text), "loc": r.loc, "skip": r.skip, "row": r})
        return out

    def ui_row(self, i):
        return self.ns.UI.frame and self.lua.eval("function(i) return MOCK.frames end")(i)

    def prints(self):
        p = self.M.prints
        out = [p[i] for i in range(1, len(p) + 1)]
        self.M.prints = self.lua.table()
        return out

    def slash(self, msg):
        self.lua.globals().SlashCmdList.STEPHELPERRXP(msg)


def kinds(rows):
    return [r["kind"] for r in rows]


# ---------------------------------------------------------------------------
print("== syntax")
for f in toc_files():
    lua = lua51.LuaRuntime()
    ok = lua.eval("function(code, name) local f, err = loadstring(code, '@' .. name); return f ~= nil, err end")(
        read(os.path.join(ADDON, f)), f)
    check(ok[0], f"{f} compiles ({ok[1]})")

# ---------------------------------------------------------------------------
print("== Fix A: RestedXP's colon calls")
c = Client()
c.tick()
check(c.ns.Shim.IsActive(), "fix installed after the probe (Questie 12 style)")
r = c.run("""
local DB = MOCK.QuestieDB
local viaColon = DB:GetQuest(101)
local viaPlain = DB.GetQuest(101)
return viaColon and viaColon.name, viaPlain and viaPlain.name, DB:IsDoable(101), DB.IsDoable(101)
""")
check(r[0] == "Grove Remembrance", "db:GetQuest(id) answers like RestedXP expects")
check(r[1] == "Grove Remembrance", "QuestieDB.GetQuest(id) unchanged")
check(r[2] is True and r[3] is True, "db:IsDoable(id) and QuestieDB.IsDoable(id) both work")
r = c.run("""
local DB = MOCK.QuestieDB
local q = DB:GetQuest(402)
local ids = {}
for _, id in ipairs(q.preQuestGroup) do ids[#ids + 1] = id end
return table.concat(ids, ","), q.name, DB.GetQuest(402).preQuestGroup[2]
""")
check(r[0] == "400,401", f"unknown pre-quest dropped and -401 made positive for RestedXP ({r[0]})")
check(r[1] == "Group Finale", "the safe copy still reads the quest's other fields")
check(r[2] == -401, "Questie's own quest object is not changed")
c.run("""
MOCK.quests[500] = { name = "Item Hunt", ObjectiveData = { { Type = "item", Id = 5000 }, { Type = "item", Id = 6666 } } }
""")
r = c.run("local q = MOCK.QuestieDB:GetQuest(500); return q.ObjectiveData[1].Type, q.ObjectiveData[2].Type, q.ObjectiveData[2].Text")
check(r[0] == "item" and r[1] == "unknown" and r[2] is None, "unknown objective item hidden from RestedXP's .name read")
r = c.run("return MOCK.QuestieDB:IsDoable(424242)")
check(r is True, "a failing IsDoable via colon call answers true (no wrong warning)")

c2 = Client("MOCK.colonStyle = true")
c2.tick()
check(not c2.ns.Shim.IsActive(), "a colon-style Questie is left alone")
check("not needed" in c2.ns.Shim.status, f"status says so ({c2.ns.Shim.status})")

# ---------------------------------------------------------------------------
print("== where is the NPC")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(5, {
    { tag = "goto", zone = 1413, x = 45.1, y = 58.2 },
    { tag = "target", targets = { "Aldric Stone" } },
    { tag = "turnin", questId = 100 },
}) })
M.onQuest[100] = true
""")
c.tick()
rows = c.rows()
check(kinds(rows) == ["loc"], f"one location line ({kinds(rows)})")
check(rows and "Aldric Stone" in rows[0]["text"] and "The Barrens 45.1, 58.2" in rows[0]["text"],
      f"name, zone and guide coordinates ({rows and rows[0]['text']})")
check(rows and "(Questie)" not in rows[0]["text"], "guide position is not marked as Questie's")
check(rows and "walks around" not in rows[0]["text"], "standing NPC not flagged")
c.run("MOCK.ns_row = nil")
rows[0]["row"]  # keep
# click the row in the panel
click = c.lua.eval("""function(ns)
    for _, f in ipairs(MOCK.frames) do
        if f.kind == "Button" and f.data and f.data.kind == "loc" and f.shown then f:Click("LeftButton") return true end
    end
end""")
check(click(c.ns), "panel row found")
nav = c.M.navigations
check(len(nav) == 1 and nav[1].map == 1413 and abs(nav[1].x - 0.451) < 1e-9 and nav[1].owner == "RXP Step Helper",
      "left-click routes there with Shortest Path Forever (0-1 coordinates)")
panel = c.lua.globals().StepHelperRXPFrame
check(panel.shown, "panel shown under the RestedXP window")
check(panel.w == 240 or panel.w == 300, f"short lines: panel as wide as the RestedXP window ({panel.w})")
c.run("""MOCK.SetSteps({ MOCK.Step(5, { { tag = "goto", zone = 1413, x = 45.1, y = 58.2 },
    { tag = "target", targets = { "Aldric Stone of the Very Long Name Who Needs A Much Wider Panel Than Usual" } } }) })""")
c.tick()
check(panel.w > 300 and panel.w <= 520, f"long line: panel wider, capped at 520 ({panel.w})")

print("== panel placement follows RestedXP's step frame")
anchor_of = c.lua.eval("""function()
    local f = StepHelperRXPFrame
    local p = f.points[1]
    local guide, steps = RXP.RXPFrame, RXP.RXPFrame.CurrentStepFrame
    local rel = p[2] == guide and "guide" or (p[2] == steps and "steps" or "?")
    return p[1] .. ">" .. rel .. ":" .. p[3] .. ":" .. tostring(p[4])
end""")
c.run('MOCK.StepsAt("TOP", 500, 560, 120)')
c.tick()
check(anchor_of() == "TOPLEFT>guide:BOTTOMLEFT:0", f"steps above the window: lines under the window ({anchor_of()})")
c.run('MOCK.StepsAt("BOTTOM", 700, 760, 140)')
c.tick()
check(anchor_of() == "TOPLEFT>steps:BOTTOMLEFT:-3",
      f"steps hanging below the window: lines under the steps, left edge on the window ({anchor_of()})")
c.run('MOCK.StepsAt("TOP", 10, 70, 120)')
c.tick()
check(anchor_of() == "BOTTOMLEFT>steps:TOPLEFT:-3", f"no room below: lines over the steps ({anchor_of()})")
c.run('MOCK.StepsAt("BOTTOM", 150, 210, 140)')
c.tick()
check(anchor_of() == "BOTTOMLEFT>guide:TOPLEFT:0", f"steps below and no room under them: over the window ({anchor_of()})")

print("== no goto: position from Questie by the target's name")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(7, {
    { tag = "target", targets = { "Gann Wanderer" } },
    { tag = "accept", questId = 300 },
}) })
""")
c.tick()
rows = c.rows()
check(rows and "Gann Wanderer" in rows[0]["text"] and "The Barrens 47.0, 62.0" in rows[0]["text"]
      and "(Questie)" in rows[0]["text"], f"Questie position used and marked ({rows and rows[0]['text']})")
check(rows and "walks around" in rows[0]["text"], "patrolling NPC flagged")
tip = c.lua.eval("function(ns) local r = ns.UI.rows[1] return r.tooltip[#r.tooltip] end")(c.ns)
check(tip == "Right-click: map pin + world map", f"tooltip complete with the patrol line ({tip})")

print("== Questie's position differs from the guide")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(9, {
    { tag = "goto", zone = 1413, x = 30.0, y = 30.0 },
    { tag = "target", targets = { "Bren Harrow" } },
}) })
""")
c.tick()
rows = c.rows()
check(kinds(rows) == ["loc", "alt"], f"guide line plus Questie line ({kinds(rows)})")
check(len(rows) > 1 and "The Barrens 60.0, 30.0" in rows[1]["text"], "Questie line shows Questie's spot")
c.slash("alt")
c.tick()
check(kinds(c.rows()) == ["loc"], "/rxph alt hides it")

print("== NPC inside a dungeon")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(3, { { tag = "target", targets = { "Dorin Ash" } }, { tag = "accept", questId = 300 } }) })
""")
c.tick()
rows = c.rows()
check(rows and "Shadowfang Keep (entrance in Silverpine Forest 44.8, 67.8)" in rows[0]["text"],
      f"dungeon entrance shown ({rows and rows[0]['text']})")

# ---------------------------------------------------------------------------
print("== missing pre-quest")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(11, {
    { tag = "goto", zone = 1440, x = 12.0, y = 80.0 },
    { tag = "target", targets = { "Mirelle Dawn" } },
    { tag = "accept", questId = 202 },
}) })
""")
c.tick()
rows = c.rows()
check(kinds(rows) == ["loc", "prereq", "start"], f"location, missing pre-quest, where to start ({kinds(rows)})")
check(len(rows) > 2 and "Missing pre-quest: Tilly's Second Letter" in rows[1]["text"], "names the direct pre-quest")
check(len(rows) > 2 and "Start: Tilly's First Letter at Tilly Brook Orgrimmar 52.0, 41.0" in rows[2]["text"],
      f"walks the chain back to the first quest ({len(rows) > 2 and rows[2]['text']})")
check(rows[1]["skip"] is not None, "skip button on the pre-quest line")
skip = c.lua.eval("""function()
    for _, f in ipairs(MOCK.frames) do
        if f.kind == "Button" and f.data and f.data.kind == "prereq" and f.shown then
            for _, g in ipairs(MOCK.frames) do
                if g.parent == f then g:Click() return true end
            end
        end
    end
end""")
check(skip(), "skip button clicked")
el = c.run("return RXP.RXPFrame.activeSteps[1].elements[3].skip")
check(el is True and c.M.updateMaps >= 1, "skip ticks the element like RestedXP's checkbox (+ UpdateMap)")

print("== pre-quest in the log (turn in + follow-up in one step): no warning")
c = Client()
c.run("""
local M = MOCK
M.onQuest[100] = true
M.SetSteps({ M.Step(12, {
    { tag = "goto", zone = 1413, x = 45.0, y = 58.0 },
    { tag = "target", targets = { "Aldric Stone" } },
    { tag = "turnin", questId = 100 },
    { tag = "accept", questId = 101 },
}) })
""")
c.tick()
check(kinds(c.rows()) == ["loc"], f"only the location ({kinds(c.rows())})")

print("== just turned in: no warning, no auto-skip")
c = Client()
c.slash("autoskip")
c.run("""
local M = MOCK
M.SetSteps({ M.Step(13, { { tag = "target", targets = { "Aldric Stone" } }, { tag = "accept", questId = 101 } }) })
""")
c.M.Fire("QUEST_TURNED_IN", 100, 0, 0)
c.tick()
c.tick(5)
check(kinds(c.rows()) == ["loc"], "fresh turn-in counts as done")
check(c.run("return RXP.RXPFrame.activeSteps[1].elements[2].skip") is None, "nothing skipped")

print("== auto-skip waits 3 seconds")
c = Client()
c.slash("autoskip")
c.prints()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(14, { { tag = "target", targets = { "Mirelle Dawn" } }, { tag = "accept", questId = 202 } }) })
""")
c.tick()
check(c.run("return RXP.RXPFrame.activeSteps[1].elements[2].skip") is None, "not skipped at once")
c.tick(1)
c.tick(2.5)
check(c.run("return RXP.RXPFrame.activeSteps[1].elements[2].skip") is True, "skipped after 3 s")
check(any("auto-skipped Tilly's Last Letter" in p for p in c.prints()), "chat says what was skipped")

print("== auto-skip off by default")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(14, { { tag = "accept", questId = 202 } }) })
""")
c.tick()
c.tick(10)
check(c.run("return RXP.RXPFrame.activeSteps[1].elements[1].skip") is None, "nothing skipped")

print("== pre-quest group")
c = Client()
c.run("""
local M = MOCK
M.completed[400] = true
M.questieComplete[400] = true
M.SetSteps({ M.Step(15, { { tag = "accept", questId = 402 } }) })
""")
c.tick()
rows = c.rows()
check(any("Missing pre-quest: Group Part B" in r["text"] for r in rows), f"group: the open part named ({[r['text'] for r in rows]})")

print("== quest not in the log")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(16, { { tag = "goto", zone = 1413, x = 60.0, y = 30.0 }, { tag = "turnin", questId = 101 } }) })
M.completed[100] = true
""")
c.tick()
rows = c.rows()
check(kinds(rows) == ["loc", "notinlog", "start"], f"not in log + where to pick it up ({kinds(rows)})")
check(len(rows) > 2 and "Pick up at Aldric Stone The Barrens 45.0, 58.0" in rows[2]["text"], "pick-up NPC shown")
check(len(rows) > 0 and "Bren Harrow" in rows[0]["text"], "location line names the turn-in NPC from Questie")

c = Client()
c.run("""
local M = MOCK
M.completed[100] = true
M.SetSteps({
    M.Step(17, { { tag = "accept", questId = 101 } }, { completewith = "next" }),
    M.Step(18, { { tag = "complete", questId = 101 } }),
})
""")
c.tick()
check("notinlog" not in kinds(c.rows()), "no 'not in log' while an active step accepts it")

c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(19, { { tag = "turnin", questId = 101, skipIfMissing = true } }) })
""")
c.tick()
check("notinlog" not in kinds(c.rows()), "optional turn-in (.turnin -id) ignored")

# ---------------------------------------------------------------------------
print("== sharing")


STEP_INDEX = [100]


def accept_step(c, *ids):
    # a new step index each time, as RestedXP has when the step changes
    STEP_INDEX[0] += 1
    els = '{ tag = "target", targets = { "Aldric Stone" } }, ' + ", ".join(
        '{ tag = "accept", questId = %d }' % i for i in ids)
    c.run("MOCK.SetSteps({ MOCK.Step(%d, { %s }) })" % (STEP_INDEX[0], els))
    c.tick()
    return c.rows()


def share_texts(rows):
    return [r["text"] for r in rows if r["kind"] == "share"]


c = Client()
rows = accept_step(c, 600)
check(kinds(rows) == ["loc"], f"solo: no share line by default ({kinds(rows)})")
c.M.inGroup = True
c.tick()
rows = c.rows()
check(kinds(rows) == ["loc", "share"], f"in a group: share line under the NPC ({kinds(rows)})")
check(share_texts(rows) == ["Shareable - one of you picks it up and shares it"], f"flag 8: shareable ({share_texts(rows)})")
tip = c.lua.eval("function(ns) local r = ns.UI.rows[2] return r.tooltip[2] end")(c.ns)
check("Shared Hunt: shareable (Questie)" in plain(tip), f"tooltip names quest and source ({plain(tip)})")

rows = accept_step(c, 600, 603)
check(share_texts(rows) == ["All 2 shareable - one of you picks them up and shares them"], f"two shareable ({share_texts(rows)})")

rows = accept_step(c, 601)
check(share_texts(rows) == ["Not shareable - everyone picks it up (Questie)"],
      f"Classic quest without flags: Questie's guess, marked ({share_texts(rows)})")
rows = accept_step(c, 604)
check(share_texts(rows) == ["Not shareable - everyone picks it up (Questie)"], f"flags without 8: not shareable ({share_texts(rows)})")

rows = accept_step(c, 602)
check(share_texts(rows) == ["Group quest - when one of you accepts, the others nearby are asked too"],
      f"flag 2: party accept ({share_texts(rows)})")

rows = accept_step(c, 90001)
check(share_texts(rows) == ["Shareable: unknown - try sharing it"], f"Forever quest without data: unknown ({share_texts(rows)})")

rows = accept_step(c, 600, 601, 90001)
check(share_texts(rows) == ["Shareable: Shared Hunt", "Everyone picks up: Lonely Errand (Questie)",
                            "Shareable unknown: Riverbank Trouble"], f"mixed step: one line per kind ({share_texts(rows)})")

print("== sharing: DungeonJournal's list and what the game said")
c.run("ForeverDungeonJournal_NS = { QUEST_SHAREABILITY_AUDIT = { [601] = true, [90001] = false } }")
rows = accept_step(c, 601)
check(share_texts(rows) == ["Shareable - one of you picks it up and shares it"], f"journal beats Questie ({share_texts(rows)})")
rows = accept_step(c, 90001)
check(share_texts(rows) == ["Not shareable - everyone picks it up"], f"journal 'no' is sure: no (Questie) mark ({share_texts(rows)})")

c.M.inGroup = False
c.run("MOCK.log = { 604 }")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
check(c.run("return StepHelper_RXPDB.share[604]") is None, "solo: 'not shareable' never stored")
c.M.inGroup = True
c.run("MOCK.log = { 90001, 604 }; MOCK.pushable[90001] = true")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(1)
check(c.run("return StepHelper_RXPDB.share[90001]") is True, "shareable quest in the log remembered at once")
check(c.run("return StepHelper_RXPDB.share[604]") is None, "a 'not shareable' is not stored at once")
rows = accept_step(c, 90001)
check(share_texts(rows) == ["Shareable - one of you picks it up and shares it"], f"the game beats the journal ({share_texts(rows)})")
c.tick(1.5)
c.tick(1.5)
c.tick(1)
check(c.run("return StepHelper_RXPDB.share[604]") is False, "'not shareable' stored after 3 s, without a new event")
c.run("MOCK.pushable[90001] = false")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
check(c.run("return StepHelper_RXPDB.share[90001]") is True, "a remembered 'shareable' never turns into 'no'")
c.run("MOCK.log = { 601 }")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(1)
c.run("MOCK.log = {}")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
check(c.run("return StepHelper_RXPDB.share[601]") is None, "a quest that left the log within 3 s is not stored as 'no'")
c.run("MOCK.log = { 601 }; MOCK.pushable = setmetatable({}, { __index = function() return nil end })")
c.run("C_QuestLog.IsPushableQuest = function() return nil end")
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
c.M.Fire("QUEST_LOG_UPDATE")
c.tick(5)
check(c.run("return StepHelper_RXPDB.share[601]") is None, "an answer that is not true/false is ignored")

print("== sharing: blocked quests, done quests, the pick-up line")
c = Client("MOCK.inGroup = true")
rows = accept_step(c, 605)
check(kinds(rows) == ["loc", "prereq", "start"], f"missing pre-quest: no share line ({kinds(rows)})")
c.run("MOCK.completed[600] = true")
rows = accept_step(c, 605)
check("share" in kinds(rows), "pre-quest done: share line back")
c.run("MOCK.onQuest[605] = true")
rows = accept_step(c, 605)
check("share" not in kinds(rows), "quest already in the log: no share line")
c.run("""
MOCK.onQuest[605] = nil
MOCK.SetSteps({ MOCK.Step(31, { { tag = "goto", zone = 1413, x = 60.0, y = 30.0 }, { tag = "turnin", questId = 605 } }) })
""")
c.tick()
rows = c.rows()
pick = [r["text"] for r in rows if r["kind"] == "start"]
check(pick and pick[0].endswith("- or have it shared"), f"not in your log + shareable: 'or have it shared' ({pick})")

print("== sharing: /rxph share")
c = Client()
accept_step(c, 600)
c.prints()
c.slash("share")
check(c.run("return StepHelper_RXPDB.shareInfo") == "always", "group -> always")
c.tick()
check("share" in kinds(c.rows()), "always: shown solo too")
c.slash("share")
c.tick()
check(c.run("return StepHelper_RXPDB.shareInfo") == "off" and "share" not in kinds(c.rows()), "always -> off: hidden")
c.M.inGroup = True
c.tick()
check("share" not in kinds(c.rows()), "off: hidden in a group too")
c.slash("share group")
c.tick()
check("share" in kinds(c.rows()), "/rxph share group: back in the group")
c.prints()
c.slash("share sometimes")
check(any("usage: /rxph share" in p for p in c.prints()), "unknown mode explained")
c.slash("status")
check(any("share line: only in a group" in plain(p) for p in c.prints()), "status shows the share setting")

# ---------------------------------------------------------------------------
print("== arrow lost")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(20, { { tag = "goto", zone = 1413, x = 45.0, y = 58.0 }, { tag = "target", targets = { "Aldric Stone" } } }) })
M.spfOwner = "Shortest Path Forever"
""")
c.tick()
check("resume" not in kinds(c.rows()), "not at once (SPF replans after each step)")
c.tick(1)
c.tick(2.5)
rows = c.rows()
check(rows and rows[0]["kind"] == "resume", f"resume line after 3 s ({kinds(rows)})")
click = c.lua.eval("""function()
    for _, f in ipairs(MOCK.frames) do
        if f.kind == "Button" and f.data and f.data.kind == "resume" and f.shown then f:Click() return true end
    end
end""")
click()
check(c.M.resumes == 1, "click calls Resume RestedXP guide")
c.tick()
check("resume" not in kinds(c.rows()), "line gone once SPF follows the guide")

c.run("MOCK.spfOwner = 'x'; MOCK.resumeFails = true")
c.tick()
c.tick(4)
check("resume" in kinds(c.rows()), "resume line back after another lost route")
click()
check(c.M.resumes == 2, "second resume attempted")
c.tick(4)
check("resume" not in kinds(c.rows()), "a resume that fails hides the line for this step")

# ---------------------------------------------------------------------------
print("== robustness")
c = Client()
c.run("""
local M = MOCK
M.SetSteps({ M.Step(21, { { tag = "target", targets = { "Aldric Stone" } }, { tag = "accept", questId = 202 } }) })
M.questieBroken = true
""")
c.tick()
check(True, "a throwing Questie does not break the tick")
c.run("MOCK.questieBroken = false")
c.M.combat = True
c.run("""
MOCK.SetSteps({ MOCK.Step(22, { { tag = "goto", zone = 1413, x = 45.0, y = 58.0 }, { tag = "target", targets = { "Aldric Stone" } } }) })
""")
c.tick()
c.prints()
click = c.lua.eval("""function()
    for _, f in ipairs(MOCK.frames) do
        if f.kind == "Button" and f.data and f.data.kind == "loc" and f.shown then f:Click() return true end
    end
end""")
click()
check(any("combat" in p for p in c.prints()), "no route in combat, says so")
c.M.combat = False

c.run("RXP.isHidden = true")
c.tick()
check(not c.lua.globals().StepHelperRXPFrame.shown, "panel hidden with the guide")

# ---------------------------------------------------------------------------
print("== slash")
c = Client()
c.tick()
c.prints()
c.slash("status")
out = c.prints()
check(any("pre-quest warning fix: active" in p for p in out), "status shows the fix")
c.slash("where Tilly Brook")
check(c.M.navigations and c.M.navigations[1].map == 1454, "/rxph where routes to the NPC")
c.prints()
c.slash("where Nobody Here")
check(any("no NPC called" in p for p in c.prints()), "unknown name explained")
c.slash("")
check(any("/rxph autoskip" in p for p in c.prints()), "help lists commands")

print()
if FAILS:
    print(f"{len(FAILS)} FAILED")
    for f in FAILS:
        print("  -", f)
    sys.exit(1)
print("all passed")
