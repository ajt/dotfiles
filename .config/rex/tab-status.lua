-- ~/.config/rex/tab-status.lua — put a program's state after its tab name.
--
-- Rex already marks a tab whose program is working, waiting, done or failed
-- with a small dot. This makes the states that need you as loud as the tmux
-- tabs were: the tab's name gets a glyph at its end, next to Rex's own mark,
-- for the most urgent state of the programs in it.
--
--   🔐 waiting on a permission    ❓ waiting on an answer
--   ❌ error                      ✅ done, until you look at the tab
--
-- Working gets no glyph: Rex's animated dots already show it.
--
-- The states come from the Program Status Protocol (OSC 7501), which Claude
-- Code speaks itself, so this reads them and reports nothing. It only ever
-- sets tab labels. A tab you named keeps its name before the glyph; a tab Rex
-- names after its terminal title follows that title while it has a glyph, and
-- goes back to Rex's naming when the glyph goes.
--
-- Rex sends no events to init.lua, so this is a script of its own. init.lua
-- starts it when the config loads:  rex do --all ~/.config/rex/tab-status.lua

local terminal = "com.superlogical.terminal"

local GLYPH = { permission = "🔐", question = "❓", error = "❌", done = "✅" }
-- Earlier versions put the glyph in front, had one for working, and used a
-- hand, then a plain padlock, for a permission. Still recognised, so a label an older run left
-- behind is cleaned up.
local OLD_PREFIX = { "⏳", "✋", "❓", "❌", "✅" }
local OLD_SUFFIX = { "✋", "🔒" }
local RANK = { blocked = 4, error = 3, working = 2, done = 1 }
local AUTO = {}        -- marks a tab Rex names itself
local MAX_LABEL = 120  -- Rex allows 128 characters

local base = {}     -- window_id -> AUTO, or the name the user gave the tab
local applied = {}  -- window_id -> the label this script last set
local seen = {}     -- window_id -> true once a done tab has been looked at
local owner = {}    -- block_id -> window_id, from the last view of its session

-- split("build ✅") -> "✅", "build". nil when the label has none of our glyphs.
-- A glyph alone counts: that is the label of a tab with an empty title.
local function split(label)
  local ends = { GLYPH.permission, GLYPH.question, GLYPH.error, GLYPH.done }
  for _, g in ipairs(OLD_SUFFIX) do ends[#ends + 1] = g end
  for _, g in ipairs(ends) do
    if label == g then return g, "" end
    if #label > #g and label:sub(-(#g + 1)) == " " .. g then
      return g, label:sub(1, -(#g + 2))
    end
  end
  for _, g in ipairs(OLD_PREFIX) do
    if label == g then return g, "" end
    if label:sub(1, #g + 1) == g .. " " then return g, label:sub(#g + 2) end
  end
end

-- Cut to max characters without splitting a UTF-8 sequence.
local function clip(s, max)
  local n, i = 0, 1
  while i <= #s do
    local b = s:byte(i)
    local len = b < 0x80 and 1 or b < 0xE0 and 2 or b < 0xF0 and 3 or 4
    n = n + 1
    if n > max then return s:sub(1, i - 1) end
    i = i + len
  end
  return s
end

-- Agents put a spinner in front of their title and animate it. Drop a leading
-- run of non-ASCII symbols so the label doesn't change on every frame.
local function plain_title(title)
  local rest = title:gsub("^[\128-\255]+%s+", "")
  return rest ~= "" and rest or title
end

local function terminal_blocks(win)
  local out = {}
  for _, layer in ipairs(win.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      if b.creator_name == terminal then out[#out + 1] = b.block_id end
    end
  end
  return out
end

-- The glyph for the most urgent record of every program in the tab, or nil.
local function glyph_for(sid, win)
  local top, kind = 0, nil
  for _, block_id in ipairs(terminal_blocks(win)) do
    local res = rex.block.call(terminal, "program_status", { session_id = sid, block_id = block_id })
    for _, rec in ipairs(res and res.records or {}) do
      local r = RANK[rec.state] or 0
      if r > top then top, kind = r, rec.kind end
    end
  end
  if top == 4 then return kind == "question" and GLYPH.question or GLYPH.permission end
  if top == 3 then return GLYPH.error end
  if top == 2 then return nil end  -- working: outranks done, shows nothing
  if top == 1 then return GLYPH.done end
end

local function title_of(sid, win)
  local res = rex.block.call(terminal, "title", { session_id = sid, block_id = win.focused_block_id })
  local title = res and res.title or ""
  return plain_title(title)
end

local function refresh(sid, win, active)
  local id, cur = win.window_id, win.label or ""
  local had, rest = split(cur)
  if not had then
    -- Not ours: either Rex's default ("Window 1a2b3c4d") or the user's name.
    base[id] = cur:match("^Window %x+$") and AUTO or cur
  elseif cur ~= applied[id] then
    -- A glyph this run didn't set: the script restarted, or the user renamed
    -- the tab and kept the glyph. Keep the text unless it is just the title.
    base[id] = rest == title_of(sid, win) and AUTO or rest
  end

  local glyph = glyph_for(sid, win)
  if glyph ~= GLYPH.done then
    seen[id] = nil
  elseif active or seen[id] then
    seen[id] = true
    glyph = nil
  end

  local want
  if glyph then
    local text = base[id] == AUTO and title_of(sid, win) or base[id]
    want = text ~= "" and clip(text, MAX_LABEL - 2) .. " " .. glyph or glyph
  else
    want = base[id] == AUTO and "" or base[id]
  end

  applied[id] = glyph and want or nil
  if want == cur or (want == "" and not had) then return end
  rex.session.set_window_label{ session_id = sid, window_id = id, label = want }
end

-- Refresh one tab of a session, or all of them when only_window is nil.
local function refresh_session(sid, only_window)
  local view = rex.session.view{ session_id = sid }
  if not view then return end
  for _, win in ipairs(view.windows or {}) do
    for _, block_id in ipairs(terminal_blocks(win)) do owner[block_id] = win.window_id end
  end
  for _, win in ipairs(view.windows or {}) do
    if only_window == nil or only_window == win.window_id then
      refresh(sid, win, win.window_id == view.active_window_id)
    end
  end
end

local function on_block(ctx)
  local win = owner[ctx.block_id]
  if win == nil then
    refresh_session(ctx.session_id)  -- a pane this script hasn't seen yet
  else
    refresh_session(ctx.session_id, win)
  end
end

rex.on("terminal.program_status_changed", on_block)
rex.on("terminal.program_status_removed", on_block)

-- A title only matters to a tab that is showing a glyph after it.
rex.on("terminal.title_changed", function(ctx)
  local win = owner[ctx.block_id]
  if win and applied[win] and base[win] == AUTO then refresh_session(ctx.session_id, win) end
end)

-- Focus moved, a pane changed tabs, or a tab was renamed.
rex.on("session_view_changed", function(ctx)
  refresh_session(ctx.session_id)
end)

-- Pick up what was already running when this started. From a timer, because
-- the script is attached to the sessions only once its top level has run;
-- before that, a call into a session is refused.
rex.after(1, function()
  local list = rex.call("session.list")
  for _, s in ipairs(list and list.sessions or {}) do
    refresh_session(s.session_id)
  end
end)
