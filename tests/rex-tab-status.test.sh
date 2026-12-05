#!/usr/bin/env bash
# Tests for .config/rex/tab-status.lua: the script runs under a fake `rex`
# table in plain Lua, and each case checks the tab label it ends up setting.
set -u
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
. "$here/lib.sh"

if ! command -v lua >/dev/null 2>&1; then
  printf 'skip (no lua)\n'
  exit 0
fi

out=$(lua - "$here/../.config/rex/tab-status.lua" <<'LUA' 2>&1
local script = arg[1]
local T = "com.superlogical.terminal"
local wins, records, titles, active, handlers, sets

-- A fresh fake Rex and a fresh run of the script (as after a restart).
local function start()
  handlers, sets = {}, 0
  rex = {
    on = function(name, fn) handlers[name] = fn end,
    after = function(_, fn) fn() end,
    call = function() return { sessions = { { session_id = "s" } } } end,
    session = {
      view = function()
        local out = {}
        for _, w in ipairs(wins) do
          local blocks = {}
          for _, b in ipairs(w.blocks) do blocks[#blocks + 1] = { block_id = b, creator_name = T } end
          out[#out + 1] = { window_id = w.id, label = w.label, focused_block_id = w.blocks[1],
                            layers = { { blocks = blocks } } }
        end
        return { active_window_id = active, windows = out }
      end,
      set_window_label = function(a)
        sets = sets + 1
        for _, w in ipairs(wins) do
          if w.id == a.window_id then w.label = a.label ~= "" and a.label or w.default end
        end
        return {}
      end,
    },
    block = { call = function(_, method, a)
      if method == "title" then return { title = titles[a.block_id] or "" } end
      return { records = records[a.block_id] or {} }
    end },
  }
  dofile(script)
end

local function status(block, recs)
  records[block] = recs
  handlers["terminal.program_status_changed"]({ session_id = "s", block_id = block }, {})
end
local function focus(win)
  active = win
  handlers["session_view_changed"]({ session_id = "s" }, {})
end
local n = 0
local function eq(got, want, what)
  n = n + 1
  if got ~= want then
    io.stderr:write(("%s: expected [%s], got [%s]\n"):format(what, tostring(want), tostring(got)))
    os.exit(1)
  end
end

local function reset()
  wins = {
    { id = "w1", label = "build", default = "Window 0000aaaa", blocks = { "b1", "b1x" } },
    { id = "w2", label = "Window 0000bbbb", default = "Window 0000bbbb", blocks = { "b2" } },
  }
  records, titles, active = {}, { b2 = "⠂ Fix the login bug" }, "w2"
end

-- A tab the user named keeps its name before the glyph, and gets it back.
reset(); start()
eq(wins[1].label, "build", "nothing reported: label untouched")
eq(sets, 0, "nothing reported: no label set")
status("b1", { { state = "blocked", kind = "permission" } })
eq(wins[1].label, "build 🔐", "permission prompt")
status("b1", { { state = "blocked", kind = "question" } })
eq(wins[1].label, "build ❓", "question")
status("b1", { { state = "working" } })
eq(wins[1].label, "build", "working: no glyph")
status("b1", { { state = "error" } })
eq(wins[1].label, "build ❌", "error")
status("b1", { { state = "idle" } })
eq(wins[1].label, "build", "idle: name restored")

-- The most urgent record in the tab wins: other panes and child records count.
status("b1", { { state = "working" }, { state = "blocked", kind = "permission", id = "child" } })
eq(wins[1].label, "build 🔐", "blocked child beats working root")
status("b1", { { state = "done" } })
status("b1x", { { state = "working" } })
eq(wins[1].label, "build", "working pane beats done pane")
status("b1x", {})
eq(wins[1].label, "build ✅", "done shows once the other pane clears")

-- done goes once the tab has been looked at, and stays gone.
focus("w1")
eq(wins[1].label, "build", "done cleared when the tab is active")
focus("w2")
eq(wins[1].label, "build", "done stays cleared after leaving")
status("b1", { { state = "working" } })
status("b1", { { state = "done" } })
eq(wins[1].label, "build ✅", "a new done shows again")

-- done on the tab you are looking at never shows.
status("b2", { { state = "done" } })
eq(wins[2].label, "Window 0000bbbb", "done on the active tab: no glyph")

-- A tab Rex names itself uses its title (spinner dropped), then goes back.
status("b2", { { state = "error" } })
eq(wins[2].label, "Fix the login bug ❌", "auto tab: title + glyph")
titles.b2 = "✳ Ship it"
handlers["terminal.title_changed"]({ session_id = "s", block_id = "b2" }, {})
eq(wins[2].label, "Ship it ❌", "auto tab follows its title")
status("b2", {})
eq(wins[2].label, "Window 0000bbbb", "auto tab: back to Rex's naming")

-- Renaming a tab that shows a glyph: the new name is kept.
status("b1", { { state = "error" } })
wins[1].label = "deploy"
handlers["session_view_changed"]({ session_id = "s" }, {})
eq(wins[1].label, "deploy ❌", "rename while decorated")
status("b1", {})
eq(wins[1].label, "deploy", "renamed tab restored to the new name")

-- After a restart, glyphs left behind are cleaned up.
reset()
wins[1].label = "build ✅"
wins[2].label = "Fix the login bug ❌"
start()
eq(wins[1].label, "build", "restart: stale glyph on a named tab removed")
eq(wins[2].label, "Window 0000bbbb", "restart: stale glyph on an auto tab removed")

-- So is the hand an older version used for a permission.
reset()
wins[1].label = "build ✋"
start()
eq(wins[1].label, "build", "restart: old trailing hand removed")

-- So are the glyphs an older version put in front, the hourglass included.
reset()
wins[1].label = "✅ build"
wins[2].label = "⏳ Fix the login bug"
start()
eq(wins[1].label, "build", "restart: old leading glyph on a named tab removed")
eq(wins[2].label, "Window 0000bbbb", "restart: old hourglass on an auto tab removed")

-- A tab with no title gets the glyph alone, and it is not taken for a name.
reset(); start()
titles.b2 = ""
status("b2", { { state = "error" } })
eq(wins[2].label, "❌", "empty title: glyph alone")
handlers["session_view_changed"]({ session_id = "s" }, {})
eq(wins[2].label, "❌", "empty title: glyph not doubled")
status("b2", {})
eq(wins[2].label, "Window 0000bbbb", "empty title: back to Rex's naming")

-- Long titles are cut to fit, on a character boundary.
reset(); start()
titles.b2 = string.rep("é", 200)
status("b2", { { state = "error" } })
eq(wins[2].label, string.rep("é", 118) .. " ❌", "long title clipped to 120 characters")

print(n)
LUA
) || fail "tab-status.lua: $out"
_tests_run=$out
pass
