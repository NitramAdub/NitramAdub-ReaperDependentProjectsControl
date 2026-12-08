-- The ReaImGui window with one tab per workflow step. It holds no logic of its own:
-- tabs only display state and call into logic modules.
--
-- Besides the host, the UI modules are the only ones that touch REAPER (ReaImGui and
-- reaper.defer). They are not unit-tested.

local session_tab = require("ReaperControl.ui.session_tab")
local channel_list_tab = require("ReaperControl.ui.channel_list_tab")
local songs_tab = require("ReaperControl.ui.songs_tab")
local push_tab = require("ReaperControl.ui.push_tab")
local drift_tab = require("ReaperControl.ui.drift_tab")

local window = {}

window.TITLE = "ReaperControl"

local function placeholder(name)
  return {
    draw = function(ImGui, ctx)
      ImGui.TextDisabled(ctx, name .. ": nothing here yet.")
    end,
  }
end

window.TABS = {
  { name = "Session", tab = session_tab },
  { name = "Channel List", tab = channel_list_tab },
  { name = "Songs", tab = songs_tab },
  { name = "Push", tab = push_tab },
  { name = "Drift", tab = drift_tab },
  { name = "Render", tab = placeholder("Render") },
}

-- Opens the window and keeps it running via reaper.defer until it is closed.
function window.run(host)
  package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua;" .. package.path
  local ImGui = require("imgui")("0.9")

  -- State shared by all tabs.
  local app = { host = host }
  for _, entry in ipairs(window.TABS) do
    if entry.tab.init then
      entry.tab.init(app)
    end
  end

  local ctx = ImGui.CreateContext(window.TITLE)

  local function frame()
    ImGui.SetNextWindowSize(ctx, 820, 680, ImGui.Cond_FirstUseEver)
    local visible, open = ImGui.Begin(ctx, window.TITLE, true)
    if visible then
      if ImGui.BeginTabBar(ctx, "steps") then
        for _, entry in ipairs(window.TABS) do
          if ImGui.BeginTabItem(ctx, entry.name) then
            -- A tab may refresh its state when it is brought to the front (on_show).
            if app.shown_tab ~= entry.name then
              app.shown_tab = entry.name
              if entry.tab.on_show then
                entry.tab.on_show(app)
              end
            end
            entry.tab.draw(ImGui, ctx, app)
            ImGui.EndTabItem(ctx)
          end
        end
        ImGui.EndTabBar(ctx)
      end
      ImGui.End(ctx)
    end
    if open then
      reaper.defer(frame)
    end
  end

  reaper.defer(frame)
end

return window
