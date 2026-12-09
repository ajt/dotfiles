-- ~/.config/rex/init.lua — the prefix chords of ~/.tmux.conf, for Rex.
--
-- Rex tabs, panes and sessions stand in for tmux windows, panes and sessions.
-- tmux itself doesn't run inside Rex: both use ctrl+b, and the shell refuses to
-- start it here (.functions). prefix i stands in for valvonta's issue list;
-- tmux's other extras (worktree notice b, y) have no Rex version. Agent
-- state on the tabs: Claude Code reports its own state to Rex
-- (Program Status Protocol, OSC 7501), and Rex shows it as a dot on the tab,
-- in the session picker (prefix s) and in the Activity sidebar (prefix a).
-- tab-status.lua, started at the bottom of this file, adds a glyph to the tab
-- name so the state is as easy to see as it was in tmux.
-- Apply an edit with `prefix r` or
-- `rex config reload`; Rex does not watch this file. `rex config check` lists
-- mistakes and `rex keymap` shows what the server loaded.
--
-- Keys are written unshifted: `_` is shift+-, `|` is shift+\, `%` is shift+5.

local terminal = "com.superlogical.terminal"
local shell    = "com.superlogical.terminal.shell"

-- -- prefix -------------------------------------------------------------------

-- ctrl+b starts every sequence below, so it no longer reaches the terminal by
-- itself. Press it twice to send one (tmux: bind C-b send-prefix).
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

-- reload config
rex.bind("ctrl+b>r", "client.config.reload")

-- edit config, then reload it
rex.action{
  name  = "edit_config",
  title = "Edit Rex Config",
  run   = function(ctx, args)
    local _, err = rex.session.new_window{
      window_label = "init.lua",
      layout = rex.layout.block{
        flavor  = shell,
        options = {
          command = {
            "sh", "-c",
            '${EDITOR:-vim} "$HOME/.config/rex/init.lua" && rex config reload',
          },
        },
      },
    }
    if err ~= nil then error(err, 0) end
  end,
}
rex.bind("ctrl+b>e", "edit_config")

-- -- sessions -----------------------------------------------------------------

rex.bind("ctrl+b>ctrl+c", "session.new")
rex.bind("ctrl+b>ctrl+f", "session.switch")
rex.bind("ctrl+b>s", "session.switch")
rex.bind("ctrl+b>shift+4", "session.rename")      -- $
rex.bind("ctrl+b>a", "client.sidebar.activity.toggle")  -- every tab that needs you

-- -- tabs (tmux windows) ------------------------------------------------------

-- New tabs open in one known directory on every machine: $HOME by default.
-- Override with REX_NEW_TAB_DIR, or the TMUX_NEW_WINDOW_DIR you may already
-- export. Either must be in the Rex server's environment, which a shell's
-- ~/.extra does not reach.
rex.action{
  name  = "new_tab_home",
  title = "New Tab in Home Directory",
  run   = function(ctx, args)
    local dir = os.getenv("REX_NEW_TAB_DIR")
      or os.getenv("TMUX_NEW_WINDOW_DIR")
      or os.getenv("HOME")
    local made, err = rex.session.new_window{
      layout = rex.layout.block{ flavor = shell, options = { cwd = dir } },
    }
    if err ~= nil then error(err, 0) end
    -- The server makes the new tab the session's active one, but the app
    -- keeps showing the tab it was on, so ask it to show the new one. Run
    -- from the CLI (`rex do new_tab_home`) there may be no app to ask, so a
    -- refusal only counts for a key or the palette.
    local session = ctx.session_id or rex.session_id
    if made ~= nil and made.window_id ~= nil and session ~= nil then
      local ok, why = pcall(rex.client.queue, "session.select",
        { session_id = session, window_id = made.window_id })
      if not ok and (ctx.origin == "key" or ctx.origin == "palette") then
        error("new tab opened, but the app could not show it: " .. tostring(why), 0)
      end
    end
  end,
}
rex.bind("ctrl+b>c", "new_tab_home")

rex.bind("ctrl+b>tab", "client.navigate.back")    -- last-window, nearest match
rex.bind("ctrl+b>ctrl+h", "client.tab.previous")
rex.bind("ctrl+b>ctrl+l", "client.tab.next")
rex.bind("ctrl+b>p", "client.tab.previous")
rex.bind("ctrl+b>n", "client.tab.next")
rex.bind("ctrl+b>,", "client.tab.rename")
rex.bind("ctrl+b>shift+7", "client.tab.close")    -- &

-- tabs count from 1, like base-index 1
for i = 1, 9 do
  rex.bind("ctrl+b>" .. i, "client.tab.goto", { index = i })
end

-- -- panes --------------------------------------------------------------------

-- splits
rex.bind("ctrl+b>-", "pane.split", { direction = "down" })
rex.bind("ctrl+b>shift+-", "pane.split", { direction = "right" })    -- _
rex.bind("ctrl+b>shift+\\", "pane.split", { direction = "right" })   -- |
rex.bind("ctrl+b>shift+'", "pane.split", { direction = "down" })     -- "
rex.bind("ctrl+b>shift+5", "pane.split", { direction = "right" })    -- %

-- navigation (vim-style)
rex.bind("ctrl+b>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+b>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+b>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+b>l", "pane.focus", { direction = "right" })

-- resizing: one step per chord. A sequence does not repeat the way tmux's
-- `bind -r` does, so the step is larger than tmux's two cells. `amount` is a
-- percentage of the split.
rex.bind("ctrl+b>shift+h", "pane.resize", { direction = "left", amount = 5 })
rex.bind("ctrl+b>shift+j", "pane.resize", { direction = "down", amount = 5 })
rex.bind("ctrl+b>shift+k", "pane.resize", { direction = "up", amount = 5 })
rex.bind("ctrl+b>shift+l", "pane.resize", { direction = "right", amount = 5 })

-- moving: Rex moves a pane in a direction where tmux swaps it with its
-- neighbour (swap-pane -U / -D)
rex.bind("ctrl+b>shift+,", "pane.move", { direction = "up" })        -- <
rex.bind("ctrl+b>shift+.", "pane.move", { direction = "down" })      -- >

rex.bind("ctrl+b>z", "pane.zoom")
rex.bind("ctrl+b>x", "pane.close")

-- copy mode
rex.bind("ctrl+b>enter", "pane.copy_mode.enter")
rex.bind("ctrl+b>[", "pane.copy_mode.enter")

-- -- reader view ----------------------------------------------------------------

-- prefix R: open the last reply of the Claude Code or Codex session in the
-- focused pane as a reader page in the browser. tmux finds the transcript
-- through @agent_transcript, which the agent hooks stamp on the window; here
-- the session id comes from the record Rex keeps to resume the pane's agent,
-- and ~/bin/reader-session finds the transcript and renders it. This file
-- runs on the machine the app is on, so for a pane of a session on another
-- host (ctx.server names it) reader-session first copies the transcript here.
-- Only the machine the app is on needs these dotfiles; it needs this version
-- of them, though, whichever machine the session is on.

-- The agent in the pane: its program, its session id and the environment
-- reader-session needs to find its transcript. nil and a reason when the
-- pane has none.
local function pane_agent(ctx)
  local res, err = rex.block.call(terminal, "program_resume_records",
    { block_id = ctx.block_id })
  if res == nil then return nil, tostring(err) end
  local rec   -- the record Rex chose to resume, else the latest
  for _, r in ipairs(res.records or {}) do
    if rec == nil or not rec.chosen then rec = r end
  end
  if rec == nil then   -- Rex drops the record once the agent exits
    return nil, "no Claude Code or Codex session running in this pane"
  end
  local id
  for _, word in ipairs(rec.command or {}) do
    if word:match("^%x+%-%x+%-%x+%-%x+%-%x+$") then id = word end
  end
  if id == nil then
    return nil, "no session id for " .. tostring(rec.program)
  end
  -- An agent started with CLAUDE_CONFIG_DIR or CODEX_HOME keeps its
  -- transcripts there. The Rex server doesn't have the pane's environment,
  -- but a trusted record lists those variables as NAME=value entries.
  local env = {}
  for _, kv in ipairs(rec.env or {}) do
    local name, value = kv:match("^([%w_]+)=(.*)$")
    if (name == "CLAUDE_CONFIG_DIR" or name == "CODEX_HOME") and value ~= "" then
      if value:sub(1, 1) ~= "/" and rec.cwd then value = rec.cwd .. "/" .. value end
      env[name] = value
    end
  end
  return { program = rec.program, id = id, env = env }
end

-- reader-session [-c] [-s SERVER] [PROGRAM ID], agent being pane_agent's
-- result or nil.
local function reader_session(ctx, agent, clipboard)
  local argv = { os.getenv("HOME") .. "/bin/reader-session" }
  if clipboard then argv[#argv + 1] = "-c" end
  if ctx.server ~= nil then
    argv[#argv + 1] = "-s"
    argv[#argv + 1] = ctx.server
  end
  if agent ~= nil then
    argv[#argv + 1] = agent.program
    argv[#argv + 1] = agent.id
  end
  local out, xerr = rex.exec(argv,
    { timeout = 60, env = agent ~= nil and agent.env or {} })
  if out == nil then error("reader: " .. tostring(xerr), 0) end
  if not out.ok then
    error(out.stderr:match("[^\n]+") or "reader: failed", 0)
  end
end

rex.action{
  name  = "reader_view",
  title = "Open Agent Reply in Reader",
  run   = function(ctx, args)
    if ctx.block_id == nil then error("reader: no focused pane", 0) end
    local agent, why = pane_agent(ctx)
    if agent == nil then error("reader: " .. why, 0) end
    reader_session(ctx, agent, false)
  end,
}
rex.bind("ctrl+b>shift+r", "reader_view")

-- prefix C-r: open what you copied as a reader page (tmux: clip-reader). The
-- clipboard is this machine's wherever the pane is, but the text copied out
-- of an agent's TUI has lost its Markdown, and the transcript that still has
-- it is on the pane's host. So the focused pane's agent goes along, and
-- reader-session -c has its transcript searched first. A pane with no agent
-- is fine: the copy is then looked up in this machine's transcripts only.
rex.action{
  name  = "reader_clipboard",
  title = "Open Clipboard in Reader",
  run   = function(ctx, args)
    local agent
    if ctx.block_id ~= nil then agent = pane_agent(ctx) end
    reader_session(ctx, agent, true)
  end,
}
rex.bind("ctrl+b>ctrl+r", "reader_clipboard")

-- -- start work on an issue -----------------------------------------------------

-- prefix i: pick an open issue from any repo in your repos folder (~/Projects,
-- or the path in the per-machine ~/.config/cwork/repos-dir; see
-- bin/cwork-issues), then a kickoff prompt: none, one from the cwork library
-- (`cprompt names`), or your own line.
-- cwork then opens a tab in the repo's Rex session (focus stays here), makes
-- the worktree there and starts Claude in it; any failure stays in that tab.
-- An action may only run for 30 seconds, which is why the work happens in the
-- tab (CWORK_LAUNCH=rex-tab) rather than here.
local function last_line(text)
  local last
  for line in (text or ""):gmatch("[^\n]+") do
    if line:match("%S") then last = line end
  end
  return last
end

local function run_bin(name, args, opts)
  local argv = { os.getenv("HOME") .. "/bin/" .. name }
  for _, a in ipairs(args) do argv[#argv + 1] = a end
  local out, err = rex.exec(argv, opts)
  if out == nil then error(name .. ": " .. tostring(err), 0) end
  if not out.ok then
    error(last_line(out.stderr) or (name .. ": exit " .. tostring(out.code)), 0)
  end
  return out
end

rex.action{
  name  = "start_work",
  title = "Start Work on Issue…",
  run   = function(ctx, args)
    local found = run_bin("cwork-issues", {}, { timeout = 20 })
    local issues = rex.json.decode(found.stdout)
    if issues == nil or #issues == 0 then error("start work: no open issues", 0) end
    local skipped = {}   -- repos gh couldn't read, named in the filter's hint
    for repo in found.stderr:gmatch("cwork%-issues: ([^:\n]+):") do
      skipped[#skipped + 1] = repo
    end

    local items, by_id = {}, {}
    for i, issue in ipairs(issues) do
      local sub = issue.repo .. " #" .. tostring(issue.number)
      if #(issue.labels or {}) > 0 then
        sub = sub .. " · " .. table.concat(issue.labels, ", ")
      end
      by_id[tostring(i)] = issue
      items[#items + 1] = {
        id = tostring(i), title = issue.title, subtitle = sub,
        icon = issue.in_progress and "branch" or "document",
        detail = issue.in_progress and "in progress" or nil,
      }
    end
    local hint = "Filter issues"
    if #skipped > 0 then hint = hint .. " (couldn't read " .. table.concat(skipped, ", ") .. ")" end
    local picked = rex.ui.pick{ title = "Start work on…", placeholder = hint, items = items }
    if picked == nil then return end
    local issue = by_id[picked]
    local label = "#" .. tostring(issue.number) .. " " .. issue.title

    local prompts = { { id = "none", title = "(none)", subtitle = "Claude starts with no prompt" } }
    local names = run_bin("cprompt", { "names" }, { cwd = issue.path, timeout = 10 }).stdout
    for name in names:gmatch("[^\n]+") do
      prompts[#prompts + 1] = { id = "t:" .. name, title = name, icon = "document" }
    end
    prompts[#prompts + 1] = { id = "own", title = "Write your own…", icon = "plus" }
    local choice = rex.ui.pick{ title = "Prompt for " .. label, items = prompts }
    if choice == nil then return end

    local cwork_args = { "-y" }
    local text
    if choice == "own" then
      text = rex.ui.input{ title = "Prompt for " .. label,
                           placeholder = "What should Claude do?", confirm = "Start" }
      if text == nil then return end
    elseif choice:sub(1, 2) == "t:" then
      cwork_args[#cwork_args + 1] = "-t"
      cwork_args[#cwork_args + 1] = choice:sub(3)
    end
    cwork_args[#cwork_args + 1] = tostring(issue.number)
    if text ~= nil and text:match("%S") then cwork_args[#cwork_args + 1] = text end
    run_bin("cwork", cwork_args,
      { cwd = issue.path, env = { CWORK_LAUNCH = "rex-tab" }, timeout = 20 })
  end,
}
rex.bind("ctrl+b>i", "start_work")

-- clear screen + scrollback: drop the scrollback here, then return false so
-- ctrl+l still reaches the program and it redraws. The terminal ignores the
-- clear while a full-screen program, such as an editor, is running.
rex.bind("ctrl+l", function(ctx, ev)
  if ctx.block_id ~= nil then
    rex.block.call(terminal, "clear", { block_id = ctx.block_id })
  end
  return false
end)

-- tab-status.lua puts each program's state after its tab name. Rex sends
-- no events to this file, so it runs as a script of its own, restarted on
-- every load so `prefix r` picks up an edit to it. --autostart=false: at
-- server start, wait for this server rather than start another. The rex CLI
-- is not on PATH on every machine, so fall back to the copy
-- inside the app's server bundle.
rex.exec.start({ "/bin/sh", "-c", [[
  f="$HOME/.config/rex/tab-status.lua"
  [ -f "$f" ] || exit 0
  PATH="$HOME/.local/bin:$PATH"
  rex=$(command -v rex) ||
    rex="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  [ -x "$rex" ] || exit 0
  pkill -f 'rex .*do --all .*/tab-status[.]lua' 2>/dev/null  # [.]: can't match this sh
  sleep 2
  exec "$rex" --autostart=false do --all "$f"
]] }, { detach = true, stdout = false, stderr = false })

-- -- this machine's own config ------------------------------------------------

-- ~/.config/rex-local/init.lua, when it exists, runs last: bindings for
-- private or per-machine tools go there, not in this file. It lives outside
-- ~/.config/rex because that directory is a link into the dotfiles repo.
local machine = os.getenv("HOME") .. "/.config/rex-local/init.lua"
local probe = io.open(machine, "r")
if probe ~= nil then
  probe:close()
  dofile(machine)
end
