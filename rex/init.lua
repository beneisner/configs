-- Rex config: tmux muscle memory from .tmux.conf, on both prefixes (C-b default, C-a prefix2).

local SHELL = "com.superlogical.terminal.shell"

-- The server that owns the focused pane: this one, or a remote host's.
local function api_for(ctx)
  return ctx.server and rex.server(ctx.server) or rex
end

-- Where the focused pane's program actually is. A shell reports its directory,
-- but Claude Code and most programs don't, so ask the process first.
local function pane_cwd(api, ctx)
  local function method(name)
    return api.call("block.method", {
      session_id = ctx.session_id, block_id = ctx.block_id, method = name, args = {},
    })
  end
  local p = method("process")
  local fg = p and p.foreground
  if fg and fg.cwd and fg.cwd ~= "" then return fg.cwd end
  local w = method("pwd")
  return w and (w.path or w.pwd or w.cwd)
end

local function shell_block(cwd, command, label)
  return rex.layout.block{
    flavor = SHELL, label = label, options = { cwd = cwd, command = command },
  }
end

local function check(result, err)
  if result == nil then error(err, 0) end
  return result
end

-- Splits and new tabs open where the focused pane's program is (e.g. a Claude worktree).
local function split_here(direction)
  return function(ctx)
    local api = api_for(ctx)
    check(api.call("session.new_split", {
      session_id = ctx.session_id, anchor_id = ctx.block_id, direction = direction,
      side = "after", focus = true, layout = shell_block(pane_cwd(api, ctx)),
    }))
  end
end
rex.action{ name = "split_right_here", title = "Split Right in This Directory", run = split_here("horizontal") }
rex.action{ name = "split_down_here", title = "Split Down in This Directory", run = split_here("vertical") }
rex.action{
  name = "tab_here", title = "New Tab in This Directory",
  run = function(ctx)
    local api = api_for(ctx)
    check(api.call("session.new_window", {
      session_id = ctx.session_id, layout = shell_block(pane_cwd(api, ctx)),
    }))
  end,
}

-- Claude worktrees. Create through the repo's .claude/hooks/create-worktree.sh when it
-- has one (submodules, pixi env, stubs), else plain `git worktree add`; then run Claude there.
local NEW_WORKTREE = [=[
cd "$1" && common=$(git rev-parse --path-format=absolute --git-common-dir) || { echo "Not in a git repo: $1"; exec zsh -i; }
main=$(dirname "$common")
hook="$main/.claude/hooks/create-worktree.sh"
if [ -f "$hook" ]; then
  wt=$(printf '{"name":"%s"}' "$2" | bash "$hook" | tail -n 1)
else
  wt="$main/.claude/worktrees/$2"
  git -C "$main" worktree add "$wt" >&2 || wt=
fi
[ -d "$wt" ] || { echo "Worktree creation failed."; exec zsh -i; }
cd "$wt" && exec claude
]=]

local function worktree_tab(api, ctx, name, cwd, script)
  check(api.call("session.new_window", {
    session_id = ctx.session_id, window_label = name,
    layout = shell_block(cwd, { "zsh", "-ic", script, "worktree", cwd, name }, "claude"),
  }))
end

rex.action{
  name = "worktree_new", title = "New Claude Worktree…", category = "Git",
  keywords = "worktree claude branch",
  run = function(ctx)
    local api = api_for(ctx)
    local cwd = pane_cwd(api, ctx)
    local name = rex.ui.input{
      title = "New Claude worktree", placeholder = "name (letters, digits, - _ .)",
      confirm = "Create worktree and start Claude",
    }
    if name == nil or name == "" then return end
    if not name:match("^[%w._-]+$") then error("worktree name may only use letters, digits, - _ .", 0) end
    worktree_tab(api, ctx, name, cwd, NEW_WORKTREE)
  end,
}

rex.action{
  name = "worktree_open", title = "Open Claude Worktree…", category = "Git",
  keywords = "worktree claude switch",
  run = function(ctx)
    local api = api_for(ctx)
    local cwd = pane_cwd(api, ctx) or ""
    -- The main checkout: above .claude/worktrees/<name> if we're in one, else this dir or a parent.
    local roots = { cwd:match("^(.*)/%.claude/worktrees/[^/]+") }
    local d = cwd
    for _ = 1, 5 do
      if d == "" or d == "/" then break end
      roots[#roots + 1] = d
      d = d:match("^(.*)/[^/]*$") or ""
    end
    local root, entries
    for _, r in ipairs(roots) do
      local res = api.call("block.method", {
        session_id = ctx.session_id, block_id = ctx.block_id, method = "list_dir",
        args = { path = r .. "/.claude/worktrees" },
      })
      if res and res.status == "ok" and res.entries and #res.entries > 0 then
        root, entries = r, res.entries
        break
      end
    end
    if not root then error("no .claude/worktrees found above " .. cwd, 0) end

    local items = {}
    for _, e in ipairs(entries) do
      items[#items + 1] = { id = e.name, title = e.name, subtitle = root .. "/.claude/worktrees/" .. e.name, icon = "branch" }
    end
    local name = rex.ui.pick{ title = "Open Claude worktree", placeholder = "Filter worktrees", items = items }
    if name == nil then return end

    -- Switch to its tab if one is open; otherwise open one with Claude's last conversation there.
    local view = api.call("session.view", { session_id = ctx.session_id })
    for _, w in ipairs(view and view.windows or {}) do
      if w.label == name then
        check(api.call("session.focus_window", { session_id = ctx.session_id, window_id = w.window_id }))
        return
      end
    end
    local path = root .. "/.claude/worktrees/" .. name
    worktree_tab(api, ctx, name, path, 'cd "$1" && { claude --continue || exec claude; }')
  end,
}

for _, p in ipairs({ "ctrl+b", "ctrl+a" }) do
  local function bind(key, action, args) rex.bind(p .. ">" .. key, action, args) end

  bind(p, "pane.send_key", { key = p }) -- prefix twice sends it through

  -- Tabs (tmux windows)
  bind("c", "tab_here")
  bind("ctrl+h", "client.tab.previous")
  bind("ctrl+l", "client.tab.next")
  bind(",", "client.tab.rename")
  bind("shift+7", "client.tab.close") -- &
  for i = 1, 9 do bind(tostring(i), "client.tab.goto", { index = i }) end

  -- Panes
  bind("shift+\\", "split_right_here") -- |
  bind("-", "split_down_here")
  bind("shift+5", "split_right_here") -- %
  bind("shift+'", "split_down_here") -- "
  bind("z", "pane.zoom")
  bind("x", "pane.close")
  bind("o", "pane.focus_next")
  bind("space", "pane.balance")
  bind("[", "pane.copy_mode.enter")

  -- Claude worktrees
  bind("w", "worktree_new")
  bind("shift+w", "worktree_open")

  -- Sessions
  bind("ctrl+c", "session.new")
  bind("ctrl+f", "session.switch")
  bind("s", "session.switch")
  bind("shift+4", "session.rename") -- $
  bind("shift+9", "session.previous") -- (
  bind("shift+0", "session.next") -- )

  bind("r", "client.config.reload")
end

-- Cmd+Shift+V pastes a clipboard image as a path, uploading it to remote panes.
-- Mac only: clone github.com/pablasso/rex-image-paste into ~/.config/rex/. Skipped where missing.
local has_paste, image_paste = pcall(require, "rex-image-paste")
if has_paste then
  image_paste.setup()
  rex.bind("cmd+shift+v", "image_paste")
end

-- M-arrows move between panes, no prefix.
rex.bind("alt+left", "pane.focus.left")
rex.bind("alt+right", "pane.focus.right")
rex.bind("alt+up", "pane.focus.up")
rex.bind("alt+down", "pane.focus.down")
