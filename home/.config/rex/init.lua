-- Rex config. "Herdr:" notes below record the key each binding was carried over from.
-- Prefix is ctrl+a. Everything not listed here uses Rex's defaults.

-- Herdr: split_vertical = "prefix+|", split_horizontal = "prefix+minus"
rex.bind("ctrl+a>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+a>-", "pane.split", { direction = "down" })

-- Herdr: rename_tab = "prefix+comma"; defaults next_tab = "prefix+n", previous_tab = "prefix+p".
-- client.tab.next/previous walk every session's tabs in the sidebar, so these
-- cycle within the current session only (wrapping at the ends).
rex.bind("ctrl+a>,", "client.tab.rename")
-- The Mac app tracks its shown tab separately from the server's active window,
-- so after moving the server side we also tell the client which window to show.
local function cycle_tab(ctx, step)
  local v = rex.session.view{}
  local n = #v.windows
  if n < 2 then return end
  local cur = 1
  for i, w in ipairs(v.windows) do
    if w.window_id == v.active_window_id then cur = i end
  end
  local target = v.windows[((cur - 1 + step) % n) + 1].window_id
  rex.session.focus_window{ window_id = target }
  rex.client.queue("session.select", { session_id = ctx.session_id, window_id = target })
end
rex.action{ name = "tab_next", title = "Next Tab (this session)", category = "Tabs",
  run = function(ctx) cycle_tab(ctx, 1) end }
rex.action{ name = "tab_prev", title = "Previous Tab (this session)", category = "Tabs",
  run = function(ctx) cycle_tab(ctx, -1) end }
rex.bind("ctrl+a>n", "tab_next")
rex.bind("ctrl+a>p", "tab_prev")

-- Herdr default: prefix+b toggles the sidebar. cmd+/ (Rex default) still works too.
rex.bind("ctrl+a>b", "client.sidebar.toggle")
-- Fold every other session in the sidebar; the current one stays open.
rex.bind("ctrl+a>o", "session.collapse_others")

-- Herdr: zoom = "prefix+m" (maximize / restore the focused pane)
rex.bind("ctrl+a>m", "pane.zoom")

-- tmux-style copy mode on prefix+v (Rex default: shift+cmd+c).
rex.bind("ctrl+a>v", "pane.copy_mode.enter")
-- Open the Go to Anything picker on its Activity tab (no Rex default).
-- cmd+. replaces Rex's default (client.sidebar.activity.toggle); the sidebar
-- Activity view is still reachable from the eye button or the palette.
rex.bind("cmd+.", "pane.view_activity")

-- Herdr: vim-herdr-navigation on ctrl+h/j/k/l.
-- ctrl+h/j/k/l focus the neighbouring pane, unless the focused terminal is running
-- one of the programs below, which then receives the key itself (nvim moves between
-- its own splits; fzf uses ctrl+j/k to move the cursor).
local passthrough = { nvim = true, vim = true, vi = true, fzf = true }
local vim_key = { left = "ctrl+h", down = "ctrl+j", up = "ctrl+k", right = "ctrl+l" }

rex.action{
  name = "vim_focus",
  title = "Focus Pane (vim-aware)",
  category = "Panes",
  args = { direction = "string" },
  run = function(ctx, args)
    local p = rex.block.call("com.superlogical.terminal", "process", {})
    local fg = p and p.foreground
    if fg and passthrough[fg.name] then
      rex.client.queue("pane.send_key", { key = vim_key[args.direction] })
    else
      rex.client.queue("pane.focus", { direction = args.direction })
    end
  end,
}

rex.bind("ctrl+h", "vim_focus", { direction = "left" })
rex.bind("ctrl+j", "vim_focus", { direction = "down" })
rex.bind("ctrl+k", "vim_focus", { direction = "up" })
rex.bind("ctrl+l", "vim_focus", { direction = "right" })

-- rextrace (~/Development/rex-tool-trace): the tool-call pane floats minimized
-- in the agent's tab. The actions live in the repo's rex/rextrace.lua and work
-- from the agent's pane or the tool-call pane itself. Skipped on machines without
-- the repo: a failed require aborts init.lua and drops every action defined above.
local home = os.getenv("HOME")
package.path = home .. "/Development/rex-tool-trace/rex/?.lua;" .. package.path
local has_rextrace, rextrace = pcall(require, "rextrace")
if has_rextrace then
  rextrace.setup{ bin = home .. "/.local/bin/rextrace" }
  rex.bind("ctrl+a>t", "rextrace_show")   -- show the pane; Esc inside it minimizes it
  rex.bind("ctrl+a>y", "rextrace_copy")   -- pick a call in the palette, copy its command
end

-- Floating lazygit in the focused pane's directory; prefix+g again
-- minimizes/restores it, quitting lazygit closes it.
local LAZYGIT_LABEL = "lazygit"
local LAZYGIT_BOUNDS = { 0.03, 0.03, 0.94, 0.94 }

local function focused_cwd()
  local p = rex.block.call("com.superlogical.terminal", "process", {})
  local proc = p and (p.foreground or p.child)
  if proc and proc.cwd then return proc.cwd end
  local r = rex.block.call("com.superlogical.terminal", "pwd", {})
  local pwd = r and r.pwd
  if pwd == nil then return nil end
  return pwd:match("^file://[^/]*(/.*)$") or pwd
end

rex.action{
  name = "lazygit_toggle",
  title = "Toggle Floating Lazygit",
  description = "Show, hide, or open lazygit in a floating pane over this tab",
  category = "Panes",
  keywords = "lazygit git diff float popup",
  run = function(ctx)
    local v = rex.session.view{}
    local window
    for _, w in ipairs(v.windows) do
      for _, l in ipairs(w.layers or {}) do
        for _, b in ipairs(l.blocks or {}) do
          if b.block_id == ctx.block_id then window = w end
        end
      end
    end
    if window == nil then
      for _, w in ipairs(v.windows) do
        if w.window_id == v.active_window_id then window = w end
      end
    end
    if window == nil then error("no window to open lazygit in", 0) end

    for _, l in ipairs(window.layers or {}) do
      for _, b in ipairs(l.blocks or {}) do
        if b.label == LAZYGIT_LABEL then
          if l.kind == "tiled" then
            rex.session.focus_block{ block_id = b.block_id }
          elseif l.state ~= "minimized" and ctx.block_id == b.block_id then
            rex.session.set_layer_state{ layer_id = l.layer_id, state = "minimized" }
          else
            rex.session.set_layer_state{ layer_id = l.layer_id, state = "normal", focus = true }
          end
          return
        end
      end
    end

    local made, err = rex.session.new_layer{
      window_id = window.window_id,
      bounds = LAZYGIT_BOUNDS,
      focus = true,
      layout = { block = {
        flavor = "com.superlogical.terminal.shell",
        label = LAZYGIT_LABEL,
        -- No shell (skips .zshrc); supply PATH and config ourselves.
        options = {
          shell = "none",
          path_prepend = { home .. "/.local/share/mise/installs/lazygit/latest", "/opt/homebrew/bin" },
          command = { "/usr/bin/env",
            "LG_CONFIG_FILE=" .. home .. "/.config/lazygit/config.yml,"
              .. home .. "/.config/lazygit/float.yml",
            "lazygit" },
          cwd = focused_cwd(),
        },
      } },
    }
    if made == nil then error("lazygit: " .. tostring(err), 0) end
  end,
}
rex.bind("ctrl+a>g", "lazygit_toggle")

-- Resume OMP after a server restart.
rex.set("resume.trust.omp", {
  command = {
    home .. "/.bun/bin/omp",
    "--restore",
    rex.match.under("~/.omp/agent/sessions"),
  },
})
