-- Rex config: tmux muscle memory from .tmux.conf, on both prefixes (C-b default, C-a prefix2).
for _, p in ipairs({ "ctrl+b", "ctrl+a" }) do
  local function bind(key, action, args) rex.bind(p .. ">" .. key, action, args) end

  bind(p, "pane.send_key", { key = p }) -- prefix twice sends it through

  -- Tabs (tmux windows)
  bind("c", "client.tab.new")
  bind("ctrl+h", "client.tab.previous")
  bind("ctrl+l", "client.tab.next")
  bind(",", "client.tab.rename")
  bind("shift+7", "client.tab.close") -- &
  for i = 1, 9 do bind(tostring(i), "client.tab.goto", { index = i }) end

  -- Panes
  bind("shift+\\", "pane.split", { direction = "right" }) -- |
  bind("-", "pane.split", { direction = "down" })
  bind("shift+5", "pane.split", { direction = "right" }) -- %
  bind("shift+'", "pane.split", { direction = "down" }) -- "
  bind("z", "pane.zoom")
  bind("x", "pane.close")
  bind("o", "pane.focus_next")
  bind("space", "pane.balance")
  bind("[", "pane.copy_mode.enter")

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
